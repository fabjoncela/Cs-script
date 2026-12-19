#Requires -Version 5.1
# Read-only observation to compose inside the independently authenticated Home controller.
# Do not substitute for the post-commit witness, worker fence, fresh sign-in proof, or finalizer.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Finalization=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeRouteFinalization.psm1') -DisableNameChecking -PassThru
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:SignIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInTaskRoute.psm1') -DisableNameChecking -PassThru
$script:Desktop=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopShortcutRoute.psm1') -DisableNameChecking -PassThru
$script:Publisher='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function New-HomeNativeRouteEvidence([string]$Status,[string]$Desktop,[string]$SignIn){
    return [pscustomobject]@{Status=$Status;Desktop=$Desktop;SignIn=$SignIn;ActivationAuthorized=$false}
}

function Get-HomeNativeSignedRouteObservations($Policy,[byte[]]$Intent,[byte[]]$Signature,[scriptblock]$ReadDesktop,[scriptblock]$ReadSignIn){
    # Existing finalizer owns strict signatures, exact schema and signed route
    # bindings. This path never passes through its side-effectful finalizer.
    $approved=& $script:Finalization {param($b,$s,$p) Read-HomeFinalizationIntent $b $s $p} $Intent $Signature $Policy
    $first=@{}
    foreach($round in 1,2){
        foreach($route in $approved.routes){
            $read=if($route.Name -ceq 'Desktop'){$ReadDesktop}elseif($route.Name -ceq 'SignIn'){$ReadSignIn}else{throw 'Unexpected signed route.'}
            $observed=& $read $route.Name
            if($null -ne $observed -and $observed -isnot [string]){
                return (New-HomeNativeRouteEvidence 'Unverified' 'Unknown' 'Unknown')
            }
            if($round -eq 1){$first.Add($route.Name,$observed)}
            elseif(($null -eq $observed) -ne ($null -eq $first[$route.Name]) -or $observed -cne $first[$route.Name]){
                return (New-HomeNativeRouteEvidence 'RouteChangedDuringRead' 'Unknown' 'Unknown')
            }
        }
    }
    $state=@{}
    foreach($route in $approved.routes){
        $bytes=$first[$route.Name]
        $before=(($null -eq $bytes) -eq ($null -eq $route.Before)) -and $bytes -ceq $route.Before
        $after=(($null -eq $bytes) -eq ($null -eq $route.After)) -and $bytes -ceq $route.After
        $state[$route.Name]=if($before -and $after){'Unchanged'}elseif($before){'Before'}elseif($after){'After'}else{'Conflict'}
    }
    $status=if($state.Values -ccontains 'Conflict'){'RouteConflict'}
        elseif($state.Values -ccontains 'Before' -and $state.Values -ccontains 'After'){'SignedPartialObserved'}
        elseif($state.Values -ccontains 'Before'){'SignedBeforeObserved'}else{'SignedAfterObserved'}
    return (New-HomeNativeRouteEvidence $status $state.Desktop $state.SignIn)
}

function Test-HomeNativeRouteOwner([string]$OwnerSid) {
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return $false}
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        return ($actor.IsAuthenticated -and -not $actor.IsSystem -and $actor.User.Value -ceq $OwnerSid -and $self.SessionId -gt 0 -and
            -not ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
    }finally{$self.Dispose();$actor.Dispose()}
}
function Get-CafeManagedHomeNativeRouteEvidence {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyArgumentsSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ExpectedVersion,
        [Parameter(Mandatory)][ValidateCount(1,710000)][byte[]]$ApprovedIntent,
        [Parameter(Mandatory)][ValidateCount(384,512)][byte[]]$ApprovalSignature,
        [Parameter(Mandatory)][switch]$ExplicitLocalConsent
    )
    if(-not $ExplicitLocalConsent -or -not (Test-HomeNativeRouteOwner $OwnerSid)){
        return (New-HomeNativeRouteEvidence 'Unverified' 'Unknown' 'Unknown')
    }
    $held=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){throw 'Invalid Home profile.'}
        $cafeRoot=Join-Path $local 'CafeLauncher'
        $managed=Join-Path $cafeRoot 'Managed'
        $exe=Join-Path $managed 'entry\CafeManagedUpdateHost.exe'
        $homeRemote=Join-Path $cafeRoot 'HomeRemote'
        & $script:Provision {
            param($c,$hr,$hostPath,$utf)
            $null=Resolve-Artifact $hostPath $false
            $null=Resolve-Artifact (Join-Path $hr 'Device.json') $false
            if(Test-ArtifactExists (Join-Path $hr 'UnpairPending')){throw 'Home pairing is no longer eligible.'}
            $settings=Read-Artifact (Join-Path $c 'DeviceSettings.json') 1MB
            if(($utf.GetString($settings)|ConvertFrom-Json).Environment -cne 'HomePC'){throw 'Home mode is not active.'}
        } $cafeRoot $homeRemote $exe $script:Utf8
        $held=[IO.FileStream]::new($exe,'Open','Read','Read')
        if(-not [CafeBootstrapIdentity]::SingleRegular($held.SafeFileHandle) -or $held.Length -lt 128 -or $held.Length -gt 32MB){throw 'Invalid Home controller file.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($digest -cne $AuthenticatedControllerSha256){throw 'The exact locally authenticated Home controller is not installed.'}
        $policy=@{Root=$managed;OwnerSid=$OwnerSid;Pin=$script:Publisher;Controller=$AuthenticatedControllerSha256;Version=$ExpectedVersion}
        # Compose the actual Windows APIs but transfer only their read callbacks.
        # In particular Desktop.PlanRoute would write a local DPAPI proof.
        $desktop=& $script:Desktop {param($s,$d) New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid $s -AuthenticatedControllerSha256 $d -ExplicitConsent} $OwnerSid $AuthenticatedControllerSha256
        $signIn=& $script:SignIn {param($s,$pin,$d) New-CafeManagedHomeSignInTaskRoute -PairedUserSid $s -ApprovedLegacyArgumentsSha256 $pin -AuthenticatedControllerSha256 $d -ExplicitConsent} $OwnerSid $ApprovedLegacyArgumentsSha256 $AuthenticatedControllerSha256
        return (Get-HomeNativeSignedRouteObservations $policy ($ApprovedIntent.Clone()) ($ApprovalSignature.Clone()) $desktop.ReadRoute $signIn.ReadRoute)
    }catch{return (New-HomeNativeRouteEvidence 'Unverified' 'Unknown' 'Unknown')}
    finally{if($held){$held.Dispose()}}
}
Export-ModuleMember -Function Get-CafeManagedHomeNativeRouteEvidence
