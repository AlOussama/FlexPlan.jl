param(
    [Parameter(Mandatory)][ValidateSet('Authority','Host','Supervisor')][string]$Mode,
    [string]$Root,
    [string]$Ledger
)
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
$writer = $identity.User.Value
$admin = 'S-1-5-32-544'
$system = 'S-1-5-18'
$trustedInstaller = 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'
$trusted = @($admin,$system,$trustedInstaller)
$write = [int64]([Security.AccessControl.FileSystemRights]::Write -bor
    [Security.AccessControl.FileSystemRights]::Delete -bor
    [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
    [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
    [Security.AccessControl.FileSystemRights]::TakeOwnership)
function Assert-PlainItem([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.FullName -ine $Path) {
        throw 'T01 controlled path substitution'
    }
    return $item
}
function Test-ACL([string]$Path, [bool]$Control) {
    $acl = Get-Acl -LiteralPath $Path
    $owner = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($owner -notin $trusted) { throw 'T01 path owner outside independent control' }
    $rights = $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])
    $writerModify = $false
    foreach ($rule in $rights) {
        if ($rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { continue }
        $sid = $rule.IdentityReference.Value
        $mask = [int64]$rule.FileSystemRights
        if (($mask -band $write) -and $sid -notin $trusted) {
            if ($Control -or $sid -cne $writer -or
                ($mask -band [int64]([Security.AccessControl.FileSystemRights]::ChangePermissions -bor
                    [Security.AccessControl.FileSystemRights]::TakeOwnership))) {
                throw 'T01 control/production path writable outside approved identities'
            }
            if (($mask -band [int64][Security.AccessControl.FileSystemRights]::Modify) -eq
                [int64][Security.AccessControl.FileSystemRights]::Modify) { $writerModify = $true }
        }
    }
    if (!$Control -and !$writerModify) { throw 'T01 current writer lacks explicit Modify grant' }
}
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or $writer -in $trusted) {
    throw 'T01 producer must run without authority-administration rights'
}
if ($Mode -eq 'Supervisor') {
    $childPid = [int]$Root
    $supervisorPid = [int]$Ledger
    $child = Get-CimInstance Win32_Process -Filter "ProcessId=$childPid"
    $supervisor = Get-CimInstance Win32_Process -Filter "ProcessId=$supervisorPid"
    $monitor = [regex]::Escape((Join-Path $PSScriptRoot 'Measure-SeriesBPlusRun.ps1'))
    if ($null -eq $child -or $null -eq $supervisor -or $child.ParentProcessId -ne $supervisorPid -or
        $supervisor.Name -notin @('powershell.exe','pwsh.exe') -or
        $supervisor.CommandLine -notmatch $monitor -or $supervisor.CommandLine -notmatch '(?i)\s-T01Production(?:\s|$)') {
        throw 'T01 independently controlled claim requires the actual monitor process'
    }
    'BOUND'
    return
}
if ($Mode -eq 'Authority') {
    # These bytes are installed/changed only by the independent authority custodian.
    $paths = @('C:\Program Files','C:\Program Files\PaperA','C:\Program Files\PaperA\SGOV',
        'C:\Program Files\PaperA\SGOV\T01-current-authority.json')
    foreach ($path in $paths) {
        $null = Assert-PlainItem $path
        Test-ACL $path $true
    }
    if ((Get-Item -LiteralPath $paths[-1]).PSIsContainer) { throw 'T01 authority must be a regular file' }
    $stream = [IO.File]::Open($paths[-1],[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
        if ($stream.Length -le 0 -or $stream.Length -gt 65536) { throw 'T01 invalid authority file length' }
        $memory = [IO.MemoryStream]::new()
        try {
            $stream.CopyTo($memory)
            [Convert]::ToBase64String($memory.ToArray())
        } finally { $memory.Dispose() }
    } finally { $stream.Dispose() }
    return
}
foreach ($path in @($Root,$Ledger)) {
    if (!(Assert-PlainItem $path).PSIsContainer) { throw 'T01 production path must be a directory' }
    Test-ACL $path $false
}
$volume = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='D:'"
if ($null -eq $volume -or $volume.FileSystem -cne 'NTFS' -or
    $volume.VolumeSerialNumber -cnotmatch '^[0-9A-Fa-f]{8}$') { throw 'T01 designated NTFS volume not found' }
[ordered]@{
    volume_id = ('NTFS-' + $volume.VolumeSerialNumber.ToUpperInvariant())
    sid = $writer
    host_id = [Environment]::MachineName
} | ConvertTo-Json -Compress
