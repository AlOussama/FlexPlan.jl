param(
    [Parameter(Mandatory)][string]$Julia,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string[]]$JuliaArguments
)

$ErrorActionPreference = 'Stop'

function Read-BPlusUtc([object]$Value) {
    if ($Value -is [DateTime]) {
        if ($Value.Kind -eq [DateTimeKind]::Unspecified) {
            $Value = [DateTime]::SpecifyKind($Value, [DateTimeKind]::Utc)
        }
        return ([DateTimeOffset]$Value).ToUniversalTime()
    }
    return [DateTimeOffset]::Parse([string]$Value, [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::AssumeUniversal).ToUniversalTime()
}

function Get-BPlusPhasePeak($Samples, $Start, $Stop) {
    if (!$Start -or !$Stop) { return @{ availability='NO_COMPLETED_PHASE'; count=0; peak=$null } }
    $startUTC = Read-BPlusUtc $Start
    $stopUTC = Read-BPlusUtc $Stop
    if ($stopUTC -lt $startUTC) { throw 'B+ phase timestamps are out of sequence' }
    $observations = @($Samples | Where-Object {
        $stamp = Read-BPlusUtc $_.utc
        $stamp -ge $startUTC -and $stamp -le $stopUTC
    })
    $peak = if ($observations.Count -gt 0) {
        ($observations | ForEach-Object { [int64]$_.rss_bytes } | Measure-Object -Maximum).Maximum
    } else { $null }
    $status = if ($observations.Count -gt 0) { 'SAMPLED_RESIDENT_SET' } else { 'NO_SAMPLES_IN_PHASE' }
    return @{ availability=$status; count=$observations.Count; peak=$peak }
}

$out = (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath
$accounts = @(
    'D:\ResearchResults\FlexPlan_UC_GSCR\M2A_S3_S4_BPLUS_669D01D_20261205\',
    'E:\ResearchResults\FlexPlan_UC_GSCR\M2A_S3_S4_BPLUS_REDUCED_20261211\'
)
if (!($accounts | Where-Object { $out.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) })) {
    throw 'Output is outside the authorized B+ custody roots'
}
$drive = [IO.Path]::GetPathRoot($out)[0]
$volume = Get-Volume -DriveLetter $drive
if ($volume.SizeRemaining -lt 8GB) { throw 'Production drive free space is below the B+ headroom floor' }
$paths = @('resource_samples.csv','process_observation.json','julia.stdout.log','julia.stderr.log','measured_phases.json','monitor_session.json')
foreach ($name in $paths) {
    if (Test-Path -LiteralPath (Join-Path $out $name)) { throw "Evidence already exists: $name" }
}

$os = Get-CimInstance Win32_OperatingSystem
$summary = [ordered]@{
    schema = 'paper_a.series_bplus.process_observation.v1'
    source = 'Windows Get-Process WorkingSet64, PeakWorkingSet64 and PrivateMemorySize64'
    units = 'bytes'
    process_scope = 'Root Julia process including loaded native solver. Observed direct children recorded individually.'
    sample_wait_ms = 1000
    phase_clock = 'UTC timestamps joined to phase receipts. Elapsed sample clock is Stopwatch.'
    host_available_at_start_bytes = 1024L * $os.FreePhysicalMemory
    host_total_visible_bytes = 1024L * $os.TotalVisibleMemorySize
    start_utc = [DateTime]::UtcNow.ToString('o')
    status = 'STARTING'
}
$clock = [Diagnostics.Stopwatch]::StartNew()
$samplePath = Join-Path $out 'resource_samples.csv'
$writer = [IO.StreamWriter]::new($samplePath, $false, [Text.UTF8Encoding]::new($false))
$proc = $null
$samples = 0
$nativePeak = 0L
$observedPeak = 0L
$firstRSS = $null
$lastRSS = $null
$lastCPU = $null
$missingSamples = 0
$measureKey = 'PAPER_A_BPLUS_MEASURED_OUTPUT'
$priorMeasureValue = [Environment]::GetEnvironmentVariable($measureKey, 'Process')
try {
    $writer.WriteLine('utc,elapsed_ticks,pid,scope,rss_bytes,os_peak_rss_bytes,private_bytes,cpu_ms')
    # Production arguments are exact paths or registered IDs. Start-Process joins the argument list.
    $quoted = foreach ($arg in $JuliaArguments) {
        if ($arg.Contains('"') -or $arg.EndsWith('\')) { throw 'Unexpected Julia argument characters' }
        '"' + $arg + '"'
    }
    [Environment]::SetEnvironmentVariable($measureKey, $out, 'Process')
    $proc = Start-Process -FilePath $Julia -ArgumentList $quoted -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $out 'julia.stdout.log') `
        -RedirectStandardError (Join-Path $out 'julia.stderr.log')
    $summary.root_pid = $proc.Id
    $sessionPath=Join-Path $out 'monitor_session.json'
    $session = [ordered]@{
        schema='paper_a.series_bplus.monitor_session.v1'
        root_pid=$proc.Id
        observer_pid=$PID
        start_utc=$summary.start_utc
    }
    [IO.File]::WriteAllText($sessionPath, ($session | ConvertTo-Json -Compress), [Text.UTF8Encoding]::new($false))
    $summary.status = 'MONITORING'
    while (!$proc.HasExited) {
        try {
            $stamp = [DateTime]::UtcNow.ToString('o')
            $ticks = $clock.ElapsedTicks
            $rootProcess = Get-Process -Id $proc.Id -ErrorAction Stop
            $rss = $rootProcess.WorkingSet64
            $peak = $rootProcess.PeakWorkingSet64
            $cpuMs = [int64]$rootProcess.TotalProcessorTime.TotalMilliseconds
            $writer.WriteLine("$stamp,$ticks,$($rootProcess.Id),ROOT,$rss,$peak,$($rootProcess.PrivateMemorySize64),$cpuMs")
            if ($samples -eq 0) { $firstRSS = $rss }
            $lastRSS = $rss
            $lastCPU = $cpuMs
            $observedPeak = [Math]::Max($observedPeak,$rss)
            $nativePeak = [Math]::Max($nativePeak,$peak)
            $samples++
            $children = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($proc.Id)"
            foreach ($child in $children) {
                $p = Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue
                if ($null -ne $p) {
                    $writer.WriteLine("$stamp,$ticks,$($p.Id),DIRECT_CHILD,$($p.WorkingSet64),$($p.PeakWorkingSet64),$($p.PrivateMemorySize64),$([int64]$p.TotalProcessorTime.TotalMilliseconds)")
                }
            }
        }
        catch {
            $missingSamples++
            $summary.last_sample_error = $_.Exception.Message
        }
        $writer.Flush()
        $null = $proc.WaitForExit(1000)
    }
    $proc.WaitForExit()
    $summary.exit_code = $proc.ExitCode
    $summary.status = 'PROCESS_EXITED'
}
catch {
    $summary.status = 'MONITOR_ERROR'
    $summary.error = $_.Exception.Message
    throw
}
finally {
    if ($null -ne $proc -and !$proc.HasExited) { $proc.WaitForExit() }
    [Environment]::SetEnvironmentVariable($measureKey, $priorMeasureValue, 'Process')
    $writer.Dispose()
    $summary.stop_utc = [DateTime]::UtcNow.ToString('o')
    $summary.stopwatch_frequency = [Diagnostics.Stopwatch]::Frequency
    $summary.wall_s = $clock.Elapsed.TotalSeconds
    $summary.root_samples = $samples
    $summary.sample_errors = $missingSamples
    $summary.root_first_sampled_rss_bytes = $firstRSS
    $summary.root_last_sampled_rss_bytes = $lastRSS
    $summary.root_last_sampled_cpu_ms = $lastCPU
    $summary.root_highest_sampled_rss_bytes = if ($samples -gt 0) { $observedPeak } else { $null }
    $summary.root_os_peak_at_last_observation_bytes = if ($samples -gt 0) { $nativePeak } else { $null }
    $summary.sample_sha256 = (Get-FileHash -LiteralPath $samplePath -Algorithm SHA256).Hash.ToLowerInvariant()
    foreach ($name in @('monitor_session.json','julia.stdout.log','julia.stderr.log')) {
        $file = Join-Path $out $name
        if (Test-Path -LiteralPath $file) {
            $summary["$name.sha256"] = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }
    $phasePath = Join-Path $out 'measured_phases.json'
    if (Test-Path -LiteralPath $phasePath) {
        $phase = Get-Content -LiteralPath $phasePath -Raw | ConvertFrom-Json
        $series = @(Import-Csv -LiteralPath $samplePath | Where-Object scope -eq 'ROOT')
        $summary.phase_sha256 = (Get-FileHash -LiteralPath $phasePath -Algorithm SHA256).Hash.ToLowerInvariant()
        foreach ($name in @('build','optimizer')) {
            $peak = Get-BPlusPhasePeak $series $phase.("${name}_start_utc") $phase.("${name}_end_utc")
            $summary["${name}_peak_availability"] = $peak.availability
            $summary["${name}_root_peak_sampled_rss_bytes"] = $peak.peak
            $summary["${name}_root_samples"] = $peak.count
        }
    } else {
        $summary.phase_peak_availability = 'NO_COMPLETED_PHASE_RECEIPT'
    }
    $summary | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $out 'process_observation.json') -Encoding UTF8
}
exit $proc.ExitCode
