param(
    [Parameter(Mandatory)][string]$Julia,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string[]]$JuliaArguments,
    [int]$WallLimitMilliseconds,
    [int]$TerminationReserveMilliseconds,
    [long]$RegisteredFreeBytes,
    [switch]$T01TechnicalOnly,
    [switch]$T01Production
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

function Write-T01ResearchTerminal($Claim, $End, $Summary) {
    $root = $Claim.directory
    $preflight = Join-Path $root 'research_run_manifest_preflight.json'
    if ((Get-FileHash -LiteralPath $preflight -Algorithm SHA256).Hash -ine $Claim.preflight_sha256) {
        throw 'T01 v2 preflight bytes changed after the claim'
    }
    $roles = [ordered]@{
        't01_integrated_terminal.json'='ORIGINAL_NATIVE_AND_FULL_ARTIFACT_INVENTORY'
        'monitor/wall_guard_terminal.json'='GUARDED_TERMINAL'
        'monitor/t01_local_persistence.json'='DURABLE_OUTPUT'
        'monitor/process_observation.json'='PROCESS_OBSERVATION'
    }
    $artifacts = @(
        foreach ($name in $roles.Keys) {
            $path = Join-Path $root $name
            if (Test-Path -LiteralPath $path -PathType Leaf) {
                [ordered]@{path=$name; role=$roles[$name]; bytes=(Get-Item -LiteralPath $path).Length
                    sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
                    encoding='JSON'; rights='CONTROLLED_T01'}
            }
        }
    )
    $partial = $null -eq $End.t01_partial_retained -or $End.t01_partial_retained -or $Summary.exit_code -ne 0
    $terminal = [ordered]@{
        attempt_id=$Claim.attempt_id
        outcome=$(if ($partial) {'PARTIAL_EVIDENCE_PRESERVED'} else {'PENDING_INDEPENDENT_K03'})
        guard_state=$End.state
        original_dual='BLOCKED'
        new_original_L=$null
        output_scope='LOCAL_DURABLE_OR_RETAINED_PENDING'
    }
    $path = Join-Path $root 'research_run_manifest_terminal.json'
    Write-BPlusGuardReceipt $path ([ordered]@{
        schema='paper_a.research_run_manifest.v1'; phase='terminal'; recorded_utc=[DateTime]::UtcNow.ToString('o')
        links=@{preflight=$Claim.preflight_sha256}
        sections=@{terminal=$terminal}; artifacts=$artifacts
    })
    return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Read-T01AccountObservation($Claim, $Guard, [long]$Wall) {
    $elapsed = $Guard.ElapsedMilliseconds
    $setup = $Guard.ArmedBootMilliseconds - $Claim.claimed_boot_ms
    if ($setup -lt 0 -or $elapsed -lt 0) { throw 'T01 account clock is inconsistent' }
    $debit = $elapsed + $setup
    return [ordered]@{
        guarded_elapsed_ms=$elapsed; claim_setup_ms=$setup; whole_job_debit_ms=$debit
        hardwall_ms=$Wall; available_account_ms=$Claim.available_account_ms
        overrun_ms=[Math]::Max(0L,($elapsed-$Wall))
        account_overrun_ms=[Math]::Max(0L,($debit-$Claim.available_account_ms))
    }
}

function Test-T01AccountObservation($Claim, $Summary, $Observation, [string]$Monitor, [string]$Checkpoint) {
    if ($Observation.overrun_ms -eq 0 -and $Observation.account_overrun_ms -eq 0) { return $true }
    $Summary.exit_code=124
    Write-BPlusGuardReceipt (Join-Path $Monitor 't01_deadline_miss.json') ([ordered]@{
        schema='paper_a.t01.research_account_exception.v1'; attempt_id=$Claim.attempt_id
        settlement_sha256=(Get-FileHash -LiteralPath (Join-Path $Claim.directory 't01_settlement.json')).Hash.ToLowerInvariant()
        checkpoint=$Checkpoint; observation=$Observation
        status='DEADLINE_OR_ACCOUNT_EXCEPTION_LOCK_RETAINED'
    })
    return $false
}

function Complete-T01ResearchSettlement($Claim, $End, $Summary, $Guard, [string]$Monitor, [long]$Wall) {
    $terminalSha = Write-T01ResearchTerminal $Claim $End $Summary
    if (!$Guard -or $null -eq $End.job_empty_ms) { return $false }
    Write-BPlusGuardReceipt (Join-Path $Claim.directory 't01_settlement.json') ([ordered]@{
        schema='paper_a.t01.research_settlement.v1'; attempt_id=$Claim.attempt_id
        decision_sha256=$Claim.gate_sha256; resource_account=$Claim.resources.resource_account
        terminal_sha256=$terminalSha
        claim_sha256=(Get-FileHash -LiteralPath (Join-Path $Claim.directory 't01_single_claim.json')).Hash.ToLowerInvariant()
        observation=(Read-T01AccountObservation $Claim $Guard $Wall)
    })
    return (Test-T01AccountObservation $Claim $Summary (Read-T01AccountObservation $Claim $Guard $Wall) $Monitor 'AFTER_SETTLEMENT_FLUSH')
}

function Confirm-T01ResearchRelease($Claim, $Summary, $Guard, [string]$Monitor, [long]$Wall) {
    $settlementSha = (Get-FileHash -LiteralPath (Join-Path $Claim.directory 't01_settlement.json')).Hash.ToLowerInvariant()
    $observation = Read-T01AccountObservation $Claim $Guard $Wall
    if (!(Test-T01AccountObservation $Claim $Summary $observation $Monitor 'BEFORE_SLOT_RELEASE')) { return $false }
    Write-BPlusGuardReceipt (Join-Path $Claim.directory 't01_account_close.json') ([ordered]@{
        schema='paper_a.t01.research_account_close.v1'; attempt_id=$Claim.attempt_id
        settlement_sha256=$settlementSha
        observation=$observation
    })
    return (Test-T01AccountObservation $Claim $Summary (Read-T01AccountObservation $Claim $Guard $Wall) $Monitor 'AFTER_ACCOUNT_CLOSE_FLUSH')
}

function Assert-T01MonitorPreflight($Gate, [string]$Output, [string]$Evidence, [long]$FreeBytes, [bool]$Guarded) {
    if ($Gate.custody_drive -cnotin @('E','D')) { throw 'T01 requires an explicitly qualified custody drive' }
    $technicalRoot = $Gate.custody_drive + ':\ResearchResults\FlexPlan_UC_GSCR\M2A_MACRO2_5D2D0AE\T01_TECHNICAL'
    $parent = Split-Path -Parent $Output
    if (!$Guarded -or $Gate.mode -cne 'T01_ATTACH_UPDATE_READBACK_ONLY' -or
        $Gate.position -cne 'P-Q70-D24-DCP-C-G0-A2-PSD-EXACT_PSD' -or
        $Gate.route -cne 'unscaled_edge' -or $Gate.allow_optimize -isnot [bool] -or $Gate.allow_optimize -or
        $Gate.allow_presolve -isnot [bool] -or $Gate.allow_presolve -or
        $Gate.productive_admission -isnot [bool] -or $Gate.productive_admission -or
        $Gate.PSObject.Properties['attempt_id'] -or $Gate.PSObject.Properties['resource_account'] -or
        (Split-Path -Leaf $Output) -cne 'monitor' -or (Split-Path -Leaf $parent) -cnotmatch '^QUAL_[A-Z0-9_]+$' -or
        (Split-Path -Parent $parent) -ine $technicalRoot -or $Evidence -ine (Join-Path $parent 'evidence') -or
        $Gate.output -ine $Evidence) {
        throw 'T01 technical monitor requires the bound namespace, guarded clock and nonproduction manifest'
    }
    $stage = $Gate.resources.stages.build
    $integer = @([int], [long])
    if ($null -eq $stage.peak_additional_bytes -or $null -eq $stage.margin_bytes -or
        $stage.peak_additional_bytes.GetType() -notin $integer -or $stage.margin_bytes.GetType() -notin $integer -or
        $stage.peak_additional_bytes -le 0 -or $stage.margin_bytes -lt 0 -or $FreeBytes -lt 8GB -or
        $stage.peak_additional_bytes -gt ($FreeBytes - 8GB) -or
        $stage.margin_bytes -gt ($FreeBytes - 8GB - $stage.peak_additional_bytes)) {
        throw 'T01 qualified-volume headroom is below 8 GiB plus the bound stage peak and margin'
    }
    $runningMargin = $Gate.resources.running_margin_bytes
    if ($null -eq $runningMargin -or $runningMargin.GetType() -notin $integer -or $runningMargin -le 0 -or
        $runningMargin -gt $stage.margin_bytes) { throw 'T01 running margin must fit the bound stage margin' }
}

$guarded = $PSBoundParameters.ContainsKey('WallLimitMilliseconds') -or
    $PSBoundParameters.ContainsKey('TerminationReserveMilliseconds')
$wallCapMs = if ($T01Production -and $JuliaArguments.Length -eq 10 -and
    $JuliaArguments[4] -ceq '--t01-v2-production') { 2100000 } else { 1800000 }
if ($guarded -and !($TerminationReserveMilliseconds -gt 0 -and
    $TerminationReserveMilliseconds -lt $WallLimitMilliseconds -and $WallLimitMilliseconds -le $wallCapMs)) {
    throw 'Wall limit or termination reserve exceeds the monitor mode ceiling'
}

if (!$T01Production -and ($JuliaArguments | Where-Object { $_ -cin @('--t01-production','--t01-check','--t01-claim',
        '--t01-v2-production','--t01-v2-check','--t01-v2-claim') })) {
    throw 'T01 production entry points require the exact T01 monitor mode'
}
$t01 = $null
$t01Research = $false
$t01Followup = $false
if ($T01Production) {
    $runner = Join-Path $PSScriptRoot 'run_registered_d24.jl'
    $repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    if ($T01TechnicalOnly -or !$guarded -or $JuliaArguments.Length -ne 10 -or
        $JuliaArguments[0] -cne '--startup-file=no' -or
        $JuliaArguments[1] -cne '--compiled-modules=existing' -or $JuliaArguments[2] -ine "--project=$repo" -or
        $JuliaArguments[3] -ine $runner -or $JuliaArguments[4] -cnotin @('--t01-production','--t01-v2-production') -or
        $JuliaArguments[9] -ine $OutputDirectory -or
        (Get-FileHash -LiteralPath $Julia -Algorithm SHA256).Hash -ine '93b23a2e6b38fbd179c6ffa4bf80f0a820b3ee0a919ac253bba183f356a1364a' -or
        ($JuliaArguments | Where-Object { $_.Contains('"') -or $_.EndsWith([string][char]92) })) {
        throw 'Invalid T01 production runner argv or executable'
    }
    $t01Research = $JuliaArguments[4] -ceq '--t01-v2-production'
    $checkArgv = [string[]]$JuliaArguments.Clone()
    $checkArgv[4] = if ($t01Research) {'--t01-v2-check'} else {'--t01-check'}
    $candidate = & $Julia @checkArgv
    if ($LASTEXITCODE -ne 0) { throw 'T01 independent authorization/preflight rejected' }
    $preflight = $candidate | ConvertFrom-Json
    if ($preflight.monitor -ine $OutputDirectory -or
        $preflight.resources.external_wall_ms -ne $WallLimitMilliseconds -or
        $preflight.resources.termination_reserve_ms -ne $TerminationReserveMilliseconds) {
        throw 'T01 monitor wall or custody differs from the signed authorization'
    }
    $t01Followup = $t01Research -and $preflight.attempt_id -ceq 'T01-07A04-R0972-A000002'
    if ($WallLimitMilliseconds -gt 1800000 -and !$t01Followup) {
        throw 'Extended wall limit requires the signed T01 A000002 decision'
    }
    $guardSource = Join-Path $PSScriptRoot 'SeriesBPlusWallGuard.cs'
    $guardSourceSha = (Get-FileHash -LiteralPath $guardSource).Hash.ToLowerInvariant()
    if ('SeriesBPlusWallGuard' -as [type]) { throw 'Use a fresh T01 monitor process' }
    Add-Type -Path $guardSource
    if ((Get-FileHash -LiteralPath $guardSource).Hash.ToLowerInvariant() -ne $guardSourceSha) {
        throw 'T01 wall guard source changed while loading'
    }
    $checkArgv[4] = if ($t01Research) {'--t01-v2-claim'} else {'--t01-claim'}
    $claimArgv = @($checkArgv) + @([string]$PID)
    if ($t01Research) { $claimArgv += [string]$preflight.gate_sha256 }
    $claimed = & $Julia @claimArgv
    if ($LASTEXITCODE -ne 0) { throw 'T01 single-claim step rejected or ambiguous' }
    $t01 = $claimed | ConvertFrom-Json
    if ($t01.gate_sha256 -cne $preflight.gate_sha256 -or $t01.attempt_id -cne $preflight.attempt_id) {
        throw 'T01 claim differs from preflight'
    }
    if ($t01Research -and $t01.preflight_sha256 -cnotmatch '^[a-f0-9]{64}$') {
        throw 'T01 v2 missing immutable preflight receipt'
    }
}
$out = (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath
$accounts = @(
    'D:\ResearchResults\FlexPlan_UC_GSCR\M2A_S3_S4_BPLUS_669D01D_20261205\',
    'E:\ResearchResults\FlexPlan_UC_GSCR\M2A_S3_S4_BPLUS_REDUCED_20261211\'
)
$t02Root = 'D:\ResearchResults\FlexPlan_UC_GSCR\T02_OPERATIONAL_CLOSEOUT_20261214\'
$r1aRoots = @(
    'D:\<CONTROLLED_LOCAL_CUSTODY_01>\',
    'E:\<CONTROLLED_LOCAL_CUSTODY_02>\',
    'D:\<CONTROLLED_LOCAL_CUSTODY_03>\',
    'E:\<CONTROLLED_LOCAL_CUSTODY_04>\'
)
$accounts += @($t02Root) + $r1aRoots
if ($T01TechnicalOnly) {
    # Bind the complete child argv. No additional entry point, -e, or startup code.
    $runner = Join-Path $PSScriptRoot 'run_registered_d24.jl'
    $repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    if ($JuliaArguments.Length -ne 11 -or $JuliaArguments[0] -cne '--startup-file=no' -or
        $JuliaArguments[1] -cne '--compiled-modules=existing' -or $JuliaArguments[2] -ine "--project=$repo" -or
        $JuliaArguments[3] -ine $runner -or $JuliaArguments[4] -cne '--t01-technical' -or
        (Get-FileHash -LiteralPath $Julia -Algorithm SHA256).Hash -ine '93b23a2e6b38fbd179c6ffa4bf80f0a820b3ee0a919ac253bba183f356a1364a' -or
        (Get-FileHash -LiteralPath $JuliaArguments[5] -Algorithm SHA256).Hash -ine $JuliaArguments[6]) {
        throw 'Invalid T01 technical child command or manifest digest'
    }
    $technicalManifest = Get-Content -LiteralPath $JuliaArguments[5] -Raw | ConvertFrom-Json
    Assert-T01MonitorPreflight $technicalManifest $out $JuliaArguments[10] ([IO.DriveInfo]::new([string]$out[0]).AvailableFreeSpace) $guarded
}
if (!$T01TechnicalOnly -and !$T01Production -and !($accounts | Where-Object { $out.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) })) {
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
        if (!$T01Production -and ('SeriesBPlusWallGuard' -as [type])) { throw 'Start the guarded run in a fresh PowerShell process' }
        $guardSourceSha = (Get-FileHash -LiteralPath $guardSource).Hash.ToLowerInvariant()
        if (!$T01Production) { Add-Type -Path $guardSource }
        if ((Get-FileHash -LiteralPath $guardSource).Hash.ToLowerInvariant() -ne $guardSourceSha) {
            throw 'Wall guard source changed while loading'
        }
        if ($T01Production) {
            $guard = [SeriesBPlusWallGuard]::new($WallLimitMilliseconds,$TerminationReserveMilliseconds,
                [long]$t01.resources.process_tree_memory_budget_bytes,$t01Followup)
            if ($t01Research -and ($t01.claimed_boot_ms -le 0 -or
                ($guard.ArmedBootMilliseconds - $t01.claimed_boot_ms) -lt 0 -or
                ($guard.ArmedBootMilliseconds - $t01.claimed_boot_ms) -gt $t01.claim_setup_budget_ms)) {
                throw 'T01 v2 claim-to-guard setup exceeds its signed budget'
            }
        }
        $checkpoint = Join-Path $out 'wall_guard_pending.json'
        $checkpointData = [ordered]@{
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
        }
        if ($T01Production) {
            $checkpointData['t01_gate_sha256'] = $t01.gate_sha256
            $checkpointData['armed_boot_ms'] = $guard.ArmedBootMilliseconds
            $checkpointData['job_memory_commit_limit_bytes'] = $t01.resources.process_tree_memory_budget_bytes
        }
        Write-BPlusGuardReceipt $checkpoint $checkpointData
        $guardCheckpointSha = (Get-FileHash -LiteralPath $checkpoint).Hash.ToLowerInvariant()
        if (!$T01Production) { $guard = [SeriesBPlusWallGuard]::new($WallLimitMilliseconds, $TerminationReserveMilliseconds) }
    }
    $launch = @{}
    if ($T01TechnicalOnly -or $T01Production) { $launch.WorkingDirectory = $out }
    if ($t01Research) {
        $priorTemp = [Environment]::GetEnvironmentVariable('TEMP','Process')
        $priorTmp = [Environment]::GetEnvironmentVariable('TMP','Process')
        $solverTemp = Join-Path $out 'solver_temp'
        if (Test-Path -LiteralPath $solverTemp) { throw 'T01 v2 solver scratch already exists' }
        $null = [IO.Directory]::CreateDirectory($solverTemp)
        [Environment]::SetEnvironmentVariable('TEMP',$solverTemp,'Process')
        [Environment]::SetEnvironmentVariable('TMP',$solverTemp,'Process')
    }
    try {
        $proc = Start-Process @launch -FilePath $Julia -ArgumentList $quoted -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput (Join-Path $out 'julia.stdout.log') `
            -RedirectStandardError (Join-Path $out 'julia.stderr.log')
    } finally {
        if ($t01Research) {
            [Environment]::SetEnvironmentVariable('TEMP',$priorTemp,'Process')
            [Environment]::SetEnvironmentVariable('TMP',$priorTmp,'Process')
        }
    }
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
        if ($T01TechnicalOnly) { $session.t01_manifest_sha256 = $JuliaArguments[6] }
        if ($T01Production) {
            $session.t01_gate_sha256 = $t01.gate_sha256
            $session.t01_attempt_id = $t01.attempt_id
            $session.t01_job_attached = $guardAttached
        }
        Write-BPlusGuardReceipt $sessionPath $session
    } else {
        [IO.File]::WriteAllText($sessionPath, ($session | ConvertTo-Json -Compress), [Text.UTF8Encoding]::new($false))
    }
    $summary.status = 'MONITORING'
    while (!$proc.HasExited) {
        if ($T01Production) {
            $phaseName = 'pre'
            foreach ($stage in @('native','export','persistence')) {
                if (Test-Path -LiteralPath (Join-Path $t01.directory "phase_$stage.json")) { $phaseName = $stage }
            }
            $used = (Get-ChildItem -LiteralPath $t01.directory -File -Recurse | Measure-Object -Property Length -Sum).Sum
            if ($used -gt $t01.resources.stage_peak_budget_bytes.$phaseName -or
                [IO.DriveInfo]::new([string]$drive).AvailableFreeSpace -lt
                    ($t01.resources.free_floor_bytes + $t01.resources.additional_margin_bytes)) {
                $guard.Abort('T01_STAGE_RESOURCE_STOP_PARTIAL_RETAINED')
            }
        }
        if ($T01TechnicalOnly -and [IO.DriveInfo]::new([string]$drive).AvailableFreeSpace -lt (8GB + $technicalManifest.resources.running_margin_bytes)) {
            $guard.Abort('T01_STORAGE_RESERVE_STOP')
        }
        if ($T01TechnicalOnly) {
            $packageBytes = (Get-ChildItem -LiteralPath (Split-Path -Parent $out) -File -Recurse |
                Measure-Object -Property Length -Sum).Sum
            if ($packageBytes -gt $technicalManifest.resources.package_byte_limit) {
                $guard.Abort('T01_TECHNICAL_PACKAGE_LIMIT')
            }
        }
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
                if ($T01Production) {
                    $nativeTerminal = Join-Path $t01.directory 't01_integrated_terminal.json'
                    $entry = Join-Path $t01.directory 'optimizer_entry.json'
                    $end['t01_job_peak_commit_bytes'] = $guard.PeakJobCommitBytes
                    $end['t01_gate_sha256'] = $t01.gate_sha256
                    $end['t01_attempt_id'] = $t01.attempt_id
                    $end['t01_entry_marker'] = Test-Path -LiteralPath $entry
                    $end['t01_integrated_terminal_sha256'] = $null
                    $end['t01_integrated_evidence_status'] = $null
                    $terminalComplete = $false
                    if (Test-Path -LiteralPath $nativeTerminal -PathType Leaf) {
                        try {
                            $terminalBytes = [IO.File]::ReadAllBytes($nativeTerminal)
                            $sha = [Security.Cryptography.SHA256]::Create()
                            try {
                                $end['t01_integrated_terminal_sha256'] = ([BitConverter]::ToString($sha.ComputeHash($terminalBytes))).Replace('-','').ToLowerInvariant()
                            } finally { $sha.Dispose() }
                            $terminal = [Text.Encoding]::UTF8.GetString($terminalBytes) | ConvertFrom-Json -ErrorAction Stop
                            $end['t01_integrated_evidence_status'] = $terminal.evidence_status
                            $terminalComplete = ($terminal.evidence_status -ceq 'PENDING_INDEPENDENT_K03' -and
                                $null -ne $terminal.failures -and @($terminal.failures.PSObject.Properties).Count -eq 0)
                        } catch {
                            $end['t01_integrated_terminal_readback_error'] = $_.Exception.Message
                        }
                    }
                    $end['t01_partial_retained'] = !$terminalComplete -or [bool]$guard.StopReason -or $summary.exit_code -ne 0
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
    if ($T01Production) {
        foreach ($name in @('resource_samples.csv','julia.stdout.log','julia.stderr.log')) {
            $logPath = Join-Path $out $name
            if (Test-Path -LiteralPath $logPath -PathType Leaf) {
                $flushStream = [IO.File]::Open($logPath,[IO.FileMode]::Open,[IO.FileAccess]::Write,[IO.FileShare]::Read)
                try { $flushStream.Flush($true) } finally { $flushStream.Dispose() }
            }
        }
        Write-BPlusGuardReceipt (Join-Path $out 'process_observation.json') $summary
        if ($guard) {
            $localElapsed = $guard.ElapsedMilliseconds
            Write-BPlusGuardReceipt (Join-Path $out 't01_local_persistence.json') ([ordered]@{
                gate_sha256=$t01.gate_sha256
                attempt_id=$t01.attempt_id
                observed_job_empty_ms=$end.job_empty_ms
                before_final_flush_ms=$localElapsed
                process_observation_sha256=(Get-FileHash -LiteralPath (Join-Path $out 'process_observation.json')).Hash.ToLowerInvariant()
                wall_guard_terminal_sha256=(Get-FileHash -LiteralPath (Join-Path $out 'wall_guard_terminal.json')).Hash.ToLowerInvariant()
                scope='LOCAL_TERMINAL_PENDING_INDEPENDENT_TIMING_AND_K03'
            })
            if ($guard.ElapsedMilliseconds -gt $WallLimitMilliseconds) { $summary.exit_code=124 }
        }
        $v2CanRelease = $false
        if ($t01Research) {
            $v2CanRelease = Complete-T01ResearchSettlement $t01 $end $summary $guard $out $WallLimitMilliseconds
        }
        # The owned lock is removed only after main evidence flush and confirmed job exit.
        if ($guard -and (($t01Research -and $v2CanRelease) -or (!$t01Research -and
            $end.job_ended_within_deadline -and $summary.wall_guard_receipt_within_deadline -and
            $guard.ElapsedMilliseconds -le $WallLimitMilliseconds))) {
            $t01Lock='E:\<CONTROLLED_LOCAL_CUSTODY_05>'
            $ownerFile=Join-Path $t01Lock 't01_owner.json'
            $owned=Get-Content -LiteralPath $ownerFile -Raw | ConvertFrom-Json
            if ($owned.supervisor_pid -ne $PID -or $owned.gate_sha256 -cne $t01.gate_sha256 -or
                $owned.attempt_id -cne $t01.attempt_id) { throw 'T01 lock ownership changed' }
            $canRelease = $end.job_ended_within_deadline -and $summary.wall_guard_receipt_within_deadline
            if ($canRelease -and $t01Research) {
                $canRelease = Confirm-T01ResearchRelease $t01 $summary $guard $out $WallLimitMilliseconds
            }
            if ($canRelease) {
                [IO.File]::Delete($ownerFile)
                [IO.Directory]::Delete($t01Lock,$false)
            }
        }
    } else {
        $summary | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $out 'process_observation.json') -Encoding UTF8
    }
}
exit $summary.exit_code
