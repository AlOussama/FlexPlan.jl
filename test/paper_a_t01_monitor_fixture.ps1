$ErrorActionPreference = 'Stop'

# Extract the preflight function without executing the launcher's main script.
$root = Split-Path -Parent $PSScriptRoot
$script = Join-Path $root 'scripts/paper_a/Measure-SeriesBPlusRun.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$node = $ast.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Assert-T01MonitorPreflight' }, $false)
if (!$node) { throw 'T01 monitor preflight missing' }
. ([scriptblock]::Create($node.Extent.Text))

$parent = 'E:\<CONTROLLED_LOCAL_CUSTODY_09>'
$monitor = "$parent\monitor"
$evidence = "$parent\evidence"
$gate = [pscustomobject]@{
    mode='T01_ATTACH_UPDATE_READBACK_ONLY'
    position='P-Q70-D24-DCP-C-G0-A2-PSD-EXACT_PSD'
    route='unscaled_edge'
    custody_drive='E'
    allow_optimize=$false
    allow_presolve=$false
    productive_admission=$false
    output=$evidence
    resources=[pscustomobject]@{ running_margin_bytes=1; stages=[pscustomobject]@{ build=[pscustomobject]@{
        peak_additional_bytes=8; margin_bytes=2
    } } }
}
function Expect-Rejection([scriptblock]$Action, [string]$Expected) {
    try { & $Action } catch {
        if ($_.Exception.Message -like "*$Expected*") { return }
        throw
    }
    throw "Synthetic invalid admission passed: $Expected"
}
Assert-T01MonitorPreflight $gate $monitor $evidence (8GB+10) $true
Expect-Rejection { Assert-T01MonitorPreflight $gate $monitor $evidence (8GB-1) $true } 'headroom'
Expect-Rejection { Assert-T01MonitorPreflight $gate $monitor $evidence (8GB+9) $true } 'headroom'
Expect-Rejection { Assert-T01MonitorPreflight $gate $monitor $evidence (8GB+10) $false } 'namespace'
Expect-Rejection { Assert-T01MonitorPreflight $gate ($monitor -replace '^E:', 'D:') $evidence (8GB+10) $true } 'namespace'
Expect-Rejection { Assert-T01MonitorPreflight $gate $monitor "$parent\historical" (8GB+10) $true } 'namespace'
$gate.custody_drive = 'D'
$gate.output = $evidence -replace '^E:', 'D:'
Assert-T01MonitorPreflight $gate ($monitor -replace '^E:', 'D:') $gate.output (8GB+10) $true
$gate.custody_drive = 'E'
$gate.output = $evidence
$gate.allow_optimize = $true
Expect-Rejection { Assert-T01MonitorPreflight $gate $monitor $evidence (8GB+10) $true } 'namespace'
$gate.allow_optimize = $false
$gate | Add-Member -NotePropertyName 'attempt_id' -NotePropertyValue $null
Expect-Rejection { Assert-T01MonitorPreflight $gate $monitor $evidence (8GB+10) $true } 'namespace'
Write-Output 'SYNTHETIC_T01_MONITOR_PREFLIGHT: 9 checks passed. No child launched.'
