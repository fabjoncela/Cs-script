#Requires -Version 5.1
param(
    [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedUserSid,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$InstallerSha,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherSha
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$p=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $p.SessionId -eq 0 -or $id.IsSystem -or $id.User.Value -cne $ExpectedUserSid -or
       $id.Name -cnotmatch '\\CafeTest[a-f0-9]{10}\z' -or
       ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
       throw 'No verified disposable non-admin interactive account; installer not started.'
    }
}finally{$p.Dispose();$id.Dispose()}
if([IO.Path]::GetFileName($PSScriptRoot) -cnotmatch '\ACafeInstallerAcceptance-[a-f0-9]{32}\z'){
    throw 'Not a fixed disposable acceptance directory.'
}
$local=[Environment]::GetFolderPath('LocalApplicationData')
$desktop=[Environment]::GetFolderPath('DesktopDirectory')
$profile=[Environment]::GetFolderPath('UserProfile')
if(-not $profile -or -not $local -or -not $desktop -or $env:LOCALAPPDATA -ine $local -or
   -not $local.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase) -or
   -not $desktop.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase) -or
   -not (Test-Path -LiteralPath $desktop -PathType Container)){
    throw 'No fresh local Windows profile/Desktop; installer not started.'
}
$parent=Join-Path $local 'CafeLauncher'
$link=Join-Path $desktop 'Cafe.lnk'
if((Test-Path -LiteralPath $parent) -or (Test-Path -LiteralPath $link)){throw 'Fixture profile is not fresh; installer not started.'}
$artifact=Join-Path $PSScriptRoot 'CafeManagedSetup.exe'
$held=[IO.FileStream]::new($artifact,'Open','Read','Read')
try{
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($hash.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
    finally{$hash.Dispose()}
    if($actual -cne $InstallerSha){throw 'Installer changed before process start.'}
    $native=Start-Process -FilePath $artifact -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -PassThru
    try{
        if(-not $native.WaitForExit(95000)){throw 'Native installer did not complete in time; no retry.'}
        if($native.ExitCode -ne 0){throw ('Native installer did not finish with shortcut success. Exact exit: '+$native.ExitCode)}
    }finally{$native.Dispose()}
}finally{$held.Dispose()}
$root=Join-Path $parent 'Managed'
if(-not (Test-Path -LiteralPath $link -PathType Leaf)){throw 'Cafe shortcut missing.'}
$publisher=Join-Path $root 'publisher-key.xml'
if((Get-FileHash -LiteralPath $publisher -Algorithm SHA256).Hash.ToLowerInvariant() -cne $PublisherSha){
    throw 'Managed runtime publisher pin did not match independently approved key.'
}
if(-not (Test-Path -LiteralPath (Join-Path $root 'shared-launch.json') -PathType Leaf)){throw 'Managed activation marker missing.'}
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$current=& $m {param($mroot) Get-CafeManagedCurrent -Root $mroot -CoreOnly} $root
if($current.Status -cne 'Active' -or -not $current.Confirmed -or $current.Version -cne '2026.12.19.14'){
    throw 'Managed core was not active, verified, confirmed .14 after setup.'
}
$shell=New-Object -ComObject WScript.Shell
if(-not $shell){throw 'Native shortcut reader unavailable.'}
try{
    $shortcut=$shell.CreateShortcut($link)
    try{
        $target=Join-Path $root 'entry\cafe.bat'
        if($shortcut.TargetPath -ine $target -or $shortcut.WorkingDirectory -ine (Split-Path -Parent $target) -or
           $shortcut.Description -cne 'Cafe managed launcher' -or $shortcut.Arguments -or
           -not (Test-Path -LiteralPath $target -PathType Leaf)){
            throw 'Cafe shortcut did not point to the verified per-user entry.'
        }
    }finally{[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shortcut)}
}finally{[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)}
if((Test-Path -LiteralPath (Join-Path $parent 'HomeRemote')) -or
   (Test-Path -LiteralPath (Join-Path $root 'migration.json')) -or
   @(Get-ChildItem -LiteralPath $root -Filter HomeRemote.ps1 -Recurse -File).Count){
    throw 'Unexpected Home Agent state after Internet Cafe install.'
}
'PASS: native .14 installer, independently verified core store and per-user Cafe.lnk.'
