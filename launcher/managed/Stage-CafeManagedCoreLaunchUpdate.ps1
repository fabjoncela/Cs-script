#Requires -Version 5.1
# Fixed stage-only child of the authenticated managed Internet Cafe launch
# controller. This script cannot switch current.json, launch Cafe or persist.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
try{
    if(-not [Environment]::UserInteractive -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
       $env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){exit 2}
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.IsSystem -or $id.User.Value -cne $OwnerSid -or $self.SessionId -eq 0 -or
           ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){exit 2}
    }finally{$self.Dispose();$id.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local -or (Get-Process -Name cs2 -ErrorAction SilentlyContinue)){exit 2}
    $root=Join-Path $local 'CafeLauncher\Managed'
    $worker=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCoreUpdate.psm1') -DisableNameChecking -PassThru
    $ok=& $worker {param($r,$p) Test-CoreUpdateApproval $r $p} $root $IndependentPublisherPin
    if($ok -isnot [bool] -or -not $ok){exit 2}
    $feed=Import-Module (Join-Path $PSScriptRoot '..\..\home-remote\managed\CafeManagedGitHub.psm1') -DisableNameChecking -PassThru
    $r=& $feed {param($path) Invoke-CafeManagedGitHubStage -Root $path -CoreOnly} $root
    $status=[string]$r.Status;$version=[string]$r.Version
    if($status -cnotmatch '\A[A-Za-z][A-Za-z0-9]{0,48}\z'){exit 2}
    if($version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z'){$version=''}
    [Console]::WriteLine($status+'|'+$version)
    exit 0
}catch{exit 2}
