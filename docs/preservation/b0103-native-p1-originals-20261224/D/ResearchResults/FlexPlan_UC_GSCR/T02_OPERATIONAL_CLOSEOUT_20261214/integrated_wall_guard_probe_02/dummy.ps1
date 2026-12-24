param([string]$Mode)
$ErrorActionPreference='Stop'
$dir=$env:PAPER_A_BPLUS_MEASURED_OUTPUT
$session=Join-Path $dir 'monitor_session.json'
$wait=[Diagnostics.Stopwatch]::StartNew()
while (!(Test-Path -LiteralPath $session) -and $wait.ElapsedMilliseconds -lt 5000) { Start-Sleep -Milliseconds 20 }
if (!(Test-Path -LiteralPath $session)) { exit 19 }
if ($Mode -eq 'normal') { exit 0 }
if ($Mode -eq 'early_failure') { exit 17 }
$proc=Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -ArgumentList '-NoProfile','-Command','Start-Sleep -Seconds 20' -WindowStyle Hidden -PassThru
[IO.File]::WriteAllText((Join-Path $dir 'dummy_child.pid'),[string]$proc.Id)
if ($Mode -eq 'root_exit') { exit 0 }
Start-Sleep -Seconds 20
