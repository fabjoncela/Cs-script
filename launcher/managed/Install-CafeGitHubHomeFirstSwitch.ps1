#Requires -Version 5.1
# Run only from the independently authenticated installer checkout.
# Never run a script that came in the runtime or controller download.
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
param(
    [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedUserSid,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$MinimumVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
    [Parameter(Mandatory)][string]$RuntimeDirectory,
    [Parameter(Mandatory)][string]$ControllerPath,
    [Parameter(Mandatory)][string]$ControllerProofPath,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyArgumentsSha256,
    [Parameter(Mandatory)][switch]$ExplicitConsent,
    [switch]$ActivateAfterLocalQuit,
    [switch]$AllowAutomaticHomeUpdates
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(-not $ExplicitConsent -or -not [Environment]::UserInteractive -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
$actor=[Security.Principal.WindowsIdentity]::GetCurrent()
$proc=[Diagnostics.Process]::GetCurrentProcess()
try{
    if($proc.SessionId -eq 0 -or -not $actor.IsAuthenticated -or $actor.IsSystem -or $actor.User.Value -cne $PairedUserSid -or
       ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        return 'NotAuthorized'
    }
}finally{$proc.Dispose();$actor.Dispose()}
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'NotAuthorized'}
$root=Join-Path $local 'CafeLauncher'
$core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
try{
    $homeEligible=& $core {
        param($r)
        $null=Get-CafeManagedRoot $r
        $bytes=Read-CafeManagedBytes (Join-Path $r 'DeviceSettings.json') 64KB
        $mode=([Text.UTF8Encoding]::new($false,$true).GetString($bytes)|ConvertFrom-Json).Environment
        if($mode -cne 'HomePC'){return $false}
        $remote=Join-Path $r 'HomeRemote'
        Assert-CafeManagedPath (Join-Path $remote 'Device.json')
        $revoke=Join-Path $remote 'UnpairPending'
        Assert-CafeManagedPath $revoke -MayBeMissing
        return (-not [IO.File]::Exists($revoke))
    } $root
    if($homeEligible -isnot [bool] -or -not $homeEligible){return 'NotEligible'}
}catch{return 'NotEligible'}
$operation=if($ActivateAfterLocalQuit){'Verify and switch the paired Windows startup and set up the official Cafe Desktop shortcut'}else{'Stage verified Home setup only'}
if(-not $PSCmdlet.ShouldProcess('The paired Windows account',$operation)){return 'NotAuthorized'}
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeControllerInstall.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -DisableNameChecking
$pinArgs=@{Version=$Version;ApprovedSourceSha=$ApprovedSourceSha;IndependentVerifierSha256=$IndependentVerifierSha256;
    IndependentRootSha256=$IndependentRootSha256;ExplicitConsent=$true;Confirm=$false}
$runtime=Save-CafeGitHubHomeFirstInstallRuntime @pinArgs -MinimumVersion $MinimumVersion -ReleaseDirectory $RuntimeDirectory
if($runtime -is [string] -or $runtime.Status -cne 'FirstInstallRuntimeStagedNotActivated'){return 'RuntimeNotStaged'}
$controller=Install-CafeGitHubHomeController @pinArgs -ControllerPath $ControllerPath -ProofPath $ControllerProofPath
if($controller -is [string] -or $controller.Status -cnotin @('ControllerStagedNotActivated','ControllerAlreadyStaged')){
    return 'ControllerNotStaged'
}
if(-not $ActivateAfterLocalQuit){return 'HomeSetupStagedNotActivated'}
Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking
$trust=Join-Path $root 'GitHubTrust\Home'
$policy=@{PairedUserSid=$PairedUserSid;Version=$Version;MinimumVersion=$MinimumVersion;ApprovedSourceSha=$ApprovedSourceSha;
    VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl')
    IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256;
    ApprovedLegacyArgumentsSha256=$ApprovedLegacyArgumentsSha256;AuthenticatedControllerSha256=$controller.ControllerSha256;AllowAutomaticHomeUpdates=[bool]$AllowAutomaticHomeUpdates}
Invoke-CafePublishedHomeSwitchAfterLocalQuit -Policy $policy -ExplicitConsent -Confirm:$false
