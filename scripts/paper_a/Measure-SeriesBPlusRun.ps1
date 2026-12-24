param(
    [Parameter(Mandatory)][string]$Julia,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string[]]$JuliaArguments,
    [int]$WallLimitMilliseconds,
    [int]$TerminationReserveMilliseconds,
    [long]$RegisteredFreeBytes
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

function Write-BPlusGuardReceipt($Path, $Value) {
    $bytes = [Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Compress -Depth 4))
    $temporary = $Path + '.pending'
    $stream = [IO.FileStream]::new($temporary, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
    [IO.File]::Move($temporary, $Path)
}

$guarded = $PSBoundParameters.ContainsKey('WallLimitMilliseconds') -or
    $PSBoundParameters.ContainsKey('TerminationReserveMilliseconds')
if ($guarded -and !($TerminationReserveMilliseconds -gt 0 -and
    $TerminationReserveMilliseconds -lt $WallLimitMilliseconds -and $WallLimitMilliseconds -le 1800000)) {
    throw 'Require 0 < termination reserve < wall limit <= 1800000 ms'
}

$out = (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath
$accounts = @(
    'D:\ResearchResults\FlexPlan_UC_GSCR\M2A_S3_S4_BPLUS_669D01D_20261205\',
    'E:\ResearchResults\FlexPlan_UC_GSCR\M2A_S3_S4_BPLUS_REDUCED_20261211\'
)
$t02Root = 'D:\ResearchResults\FlexPlan_UC_GSCR\T02_OPERATIONAL_CLOSEOUT_20261214\'
$r1aRoots = @(
    'D:\ResearchResults\FlexPlan_UC_GSCR\T02_R1A_PRODUCTION\',
    'E:\ResearchResults\FlexPlan_UC_GSCR\T02_R1A_PRODUCTION\',
    'D:\ResearchResults\FlexPlan_UC_GSCR\T02_R1B_PRODUCTION\',
    'E:\ResearchResults\FlexPlan_UC_GSCR\T02_R1B_PRODUCTION\'
)
$accounts += @($t02Root) + $r1aRoots
if (!($accounts | Where-Object { $out.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) })) {
    throw 'Output is outside the authorized B+ custody roots'
}
$drive = [IO.Path]::GetPathRoot($out)[0]
$t02Output = $out.StartsWith($t02Root, [StringComparison]::OrdinalIgnoreCase)
$r1aOutput = [bool]($r1aRoots | Where-Object { $out.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) })
if ($r1aOutput -and $RegisteredFreeBytes -le 0) { throw 'R1A requires the registered free-space amount' }
$minimumFree = if ($r1aOutput) { $RegisteredFreeBytes } elseif ($t02Output) { 32GB } else { 8GB }
$freeBytes = if ($guarded -or $t02Output -or $r1aOutput) { [IO.DriveInfo]::new([string]$drive).AvailableFreeSpace } else {
    (Get-Volume -DriveLetter $drive).SizeRemaining
}
if ($freeBytes -lt $minimumFree) {
    throw 'Production drive free space is below the applicable retention and headroom floor'
}
$paths = @('resource_samples.csv','process_observation.json','julia.stdout.log','julia.stderr.log','measured_phases.json','monitor_session.json')
if ($guarded) {
    $paths += @('wall_guard_pending.json','wall_guard_pending.json.pending','wall_guard_terminal.json',
        'wall_guard_terminal.json.pending','monitor_session.json.pending')
}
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
$utf8 = [Text.UTF8Encoding]::new($false)
$writer = if ($guarded) {
    $stream = [IO.FileStream]::new($samplePath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    [IO.StreamWriter]::new($stream, $utf8)
} else {
    [IO.StreamWriter]::new($samplePath, $false, $utf8)
}
$proc = $null
$guard = $null
$guardAttached = $false
$guardCheckpointSha = $null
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
    if ($guarded) {
        $guardSource = Join-Path $PSScriptRoot 'SeriesBPlusWallGuard.cs'
        if ('SeriesBPlusWallGuard' -as [type]) { throw 'Start the guarded run in a fresh PowerShell process' }
        $guardSourceSha = (Get-FileHash -LiteralPath $guardSource).Hash.ToLowerInvariant()
        Add-Type -Path $guardSource
        if ((Get-FileHash -LiteralPath $guardSource).Hash.ToLowerInvariant() -ne $guardSourceSha) {
            throw 'Wall guard source changed while loading'
        }
        $checkpoint = Join-Path $out 'wall_guard_pending.json'
        Write-BPlusGuardReceipt $checkpoint ([ordered]@{
            state='PRE_LAUNCH'
            monitor_sha256=(Get-FileHash -LiteralPath $PSCommandPath).Hash.ToLowerInvariant()
            guard_source_sha256=$guardSourceSha
            deadline_ms=$WallLimitMilliseconds
            termination_reserve_ms=$TerminationReserveMilliseconds
            clock='GetTickCount64 includes suspended time; QueryUnbiasedInterruptTime counts awake time'
            clock_origin='Armed before launching the root process'
            scope='Whole invocation, including build and export'
            suspend_protection='Transient SystemRequired request on AC; explicit suspend is not prevented'
            suspend_admission_proven=$false
        })
        $guardCheckpointSha = (Get-FileHash -LiteralPath $checkpoint).Hash.ToLowerInvariant()
        $guard = [SeriesBPlusWallGuard]::new($WallLimitMilliseconds, $TerminationReserveMilliseconds)
    }
    $proc = Start-Process -FilePath $Julia -ArgumentList $quoted -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $out 'julia.stdout.log') `
        -RedirectStandardError (Join-Path $out 'julia.stderr.log')
    if ($guarded) {
        $guard.Attach($proc)
        $guardAttached = $true
    }
    $summary.root_pid = $proc.Id
    $sessionPath=Join-Path $out 'monitor_session.json'
    $session = [ordered]@{
        schema='paper_a.series_bplus.monitor_session.v1'
        root_pid=$proc.Id
        observer_pid=$PID
        start_utc=$summary.start_utc
    }
    if ($r1aOutput) {
        $session.registered_free_bytes = $RegisteredFreeBytes
    }
    if ($guarded) {
        $session.wall_guard_checkpoint_sha256 = $guardCheckpointSha
        Write-BPlusGuardReceipt $sessionPath $session
    } else {
        [IO.File]::WriteAllText($sessionPath, ($session | ConvertTo-Json -Compress), [Text.UTF8Encoding]::new($false))
    }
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
    if ($guard) {
        $guard.Abort('MONITOR_ERROR')
        # A failed job assignment cannot be followed by publishing a runner session.
        if (!$guardAttached -and $proc -and !$proc.HasExited) { $proc.Kill($true) }
    }
    throw
}
finally {
    if ($guarded) {
        $end = [ordered]@{
            state='WALL_GUARD_START_FAILED'
            deadline_ms=$WallLimitMilliseconds
            termination_reserve_ms=$TerminationReserveMilliseconds
            job_assigned=$guardAttached
            suspend_admission_proven=$false
            monitor_error=$summary.error
            checkpoint_sha256=$guardCheckpointSha
            root_exit_code=$summary.exit_code
            native_result_availability='READ_SEPARATE_NATIVE_TERMINAL_IF_PRESENT'
        }
        if ($guard) {
            try {
                $guard.Finish()
                $end.state = if ($guard.StopReason) { $guard.StopReason } else { 'JOB_ENDED' }
                $end.termination_requested_ms = $guard.TerminationRequestedMilliseconds
                $end.job_empty_ms = $guard.TreeEmptyMilliseconds
                $end.job_ended_within_deadline = $null -ne $end.job_empty_ms -and $end.job_empty_ms -le $WallLimitMilliseconds
                if (!$guard.StopReason -and !$end.job_ended_within_deadline) {
                    $end.state = 'JOB_END_WITHIN_WALL_LIMIT_UNVERIFIED'
                }
                $end.observed_sleep_ms = $guard.ObservedSleepMilliseconds
                $end.initial_ac_status = $guard.InitialAcStatus
                $end.idle_sleep_requests_acquired = $true
                $end.execution_request_acquired = $guard.ExecutionRequestAcquired
                $end.execution_request_error = $guard.ExecutionRequestError
                $end.native_error = $guard.NativeError
                $end.elapsed_before_receipt_ms = $guard.ElapsedMilliseconds
                if ($guard.StopReason -or !$end.job_ended_within_deadline) {
                    $summary.status = $end.state
                    $summary.exit_code = 124
                }
                Write-BPlusGuardReceipt (Join-Path $out 'wall_guard_terminal.json') $end
                $summary.wall_guard_receipt_flushed_ms = $guard.ElapsedMilliseconds
                $summary.wall_guard_receipt_within_deadline = $summary.wall_guard_receipt_flushed_ms -le $WallLimitMilliseconds
                if (!$summary.wall_guard_receipt_within_deadline) {
                    $summary.status = 'WALL_GUARD_RECEIPT_AFTER_DEADLINE'
                    $summary.exit_code = 124
                }
            }
            finally { $guard.Dispose() }
            $summary.wall_guard_power_requests_released = $guard.PowerRequestsReleased
        } else {
            Write-BPlusGuardReceipt (Join-Path $out 'wall_guard_terminal.json') $end
        }
    } elseif ($null -ne $proc -and !$proc.HasExited) { $proc.WaitForExit() }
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
exit $summary.exit_code
