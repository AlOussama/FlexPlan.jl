param([string]$Scratch, [string]$MonitorScript)

$ErrorActionPreference = 'Stop'
$tokens=$null; $errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($MonitorScript,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach ($name in @('Write-BPlusGuardReceipt','Write-T01ResearchTerminal','Read-T01AccountObservation',
    'Test-T01AccountObservation','Complete-T01ResearchSettlement','Confirm-T01ResearchRelease')) {
    $definition=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if (!$definition) { throw "Missing v2 settlement function $name" }
    . ([ScriptBlock]::Create($definition.Extent.Text))
}

foreach ($row in @(
    @{Name='normal'; Times=@(150,155,160,161); Account=180; Complete=$true; Empty=135; Release=$true},
    @{Name='cutoff'; Times=@(179,191); Account=185; Complete=$true; Empty=135; Release=$false;
        Checkpoint='AFTER_SETTLEMENT_FLUSH'; Debit=196; WallOverrun=11; AccountOverrun=11},
    @{Name='account'; Times=@(150,177); Account=180; Complete=$true; Empty=135; Release=$false;
        Checkpoint='AFTER_SETTLEMENT_FLUSH'; Debit=182; WallOverrun=0; AccountOverrun=2},
    @{Name='release'; Times=@(150,175,181); Account=190; Complete=$true; Empty=135; Release=$false;
        Checkpoint='BEFORE_SLOT_RELEASE'; Debit=186; WallOverrun=1; AccountOverrun=0},
    @{Name='close_flush'; Times=@(150,165,180,185); Account=185; Complete=$true; Empty=135; Release=$false;
        Checkpoint='AFTER_ACCOUNT_CLOSE_FLUSH'; Debit=190; WallOverrun=5; AccountOverrun=5},
    @{Name='unknown_end'; Times=@(); Account=280; Complete=$false; Empty=$null; Release=$false}
)) {
    $root = Join-Path $Scratch $row.Name
    $monitor = Join-Path $root 'monitor'
    $null = [IO.Directory]::CreateDirectory($monitor)
    $claimPath=Join-Path $root 't01_single_claim.json'
    $decision='a'*64
    Write-BPlusGuardReceipt $claimPath @{attempt_id=$row.Name; gate_sha256=$decision; resource_account='ISOLATED'}
    $preflight=Join-Path $root 'research_run_manifest_preflight.json'
    Write-BPlusGuardReceipt $preflight @{
        schema='paper_a.research_run_manifest.v1'; phase='preflight'; recorded_utc='2026-12-25T01:00:00Z'; links=@{}
        artifacts=@(@{path='t01_single_claim.json';role='ATOMIC_CLAIM';bytes=(Get-Item -LiteralPath $claimPath).Length
            sha256=(Get-FileHash -LiteralPath $claimPath).Hash.ToLowerInvariant();encoding='JSON';rights='CONTROLLED_T01'})
        sections=@{identity=@{attempt_id=$row.Name};authorization=@{decision_sha256=$decision;resource_account='ISOLATED'}
            inputs_model=@{};execution_freeze=@{};resources_preflight=@{budget=@{external_wall_ms=180};available_account_ms=$row.Account}}
    }
    $sha=(Get-FileHash -LiteralPath $preflight -Algorithm SHA256).Hash.ToLowerInvariant()
    $claim=@{directory=$root; attempt_id=$row.Name; gate_sha256=('a'*64); preflight_sha256=$sha
        claimed_boot_ms=1000; available_account_ms=$row.Account; resources=@{resource_account='ISOLATED'}}
    $end=@{state=$(if ($row.Complete) {'JOB_ENDED'} else {'SUSPEND_TIME_OBSERVED'})
        t01_partial_retained=!$row.Complete; job_empty_ms=$row.Empty}
    Write-BPlusGuardReceipt (Join-Path $monitor 'wall_guard_terminal.json') $end
    $summary=@{exit_code=$(if ($row.Complete) {0} else {124})}
    $times=[Collections.Generic.Queue[long]]::new()
    foreach ($time in $row.Times) { $times.Enqueue($time) }
    $guard=[pscustomobject]@{Times=$times; ArmedBootMilliseconds=1005}
    $guard | Add-Member -MemberType ScriptProperty -Name ElapsedMilliseconds -Value { $this.Times.Dequeue() }
    $release = Complete-T01ResearchSettlement $claim $end $summary $guard $monitor 180
    if ($release) { $release = Confirm-T01ResearchRelease $claim $summary $guard $monitor 180 }
    if ($release -cne $row.Release) { throw "Incorrect fixture lock disposition: $($row.Name)" }
    if ($row.Checkpoint) {
        $late = Get-Content -LiteralPath (Join-Path $monitor 't01_deadline_miss.json') -Raw | ConvertFrom-Json
        $settlementSha=(Get-FileHash -LiteralPath (Join-Path $root 't01_settlement.json')).Hash.ToLowerInvariant()
        if ($summary.exit_code -ne 124 -or $late.checkpoint -cne $row.Checkpoint -or
            $late.settlement_sha256 -cne $settlementSha -or $late.observation.whole_job_debit_ms -ne $row.Debit -or
            $late.observation.overrun_ms -ne $row.WallOverrun -or $late.observation.account_overrun_ms -ne $row.AccountOverrun) {
            throw "Incorrect typed deadline/account disposition: $($row.Name)"
        }
    }
}
'ISOLATED_V2_SETTLEMENT_PASS'
