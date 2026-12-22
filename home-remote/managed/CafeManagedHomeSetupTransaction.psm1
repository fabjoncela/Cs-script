#Requires -Version 5.1
# Only the independently authenticated local controller owns all trust values
# and adapters. None of these parameters may be bound to network input.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -PassThru
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Finalizer=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeRouteFinalization.psm1') -DisableNameChecking -PassThru
$script:Lifecycle=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$script:Supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -PassThru

function New-CafeHomeTransactionResult([string]$Status,[string]$Version,[bool]$Committed=$false) {
    [pscustomobject]@{Status=$Status;Version=$Version;Committed=$Committed}
}
function Assert-CafeHomeTransactionCallbacks($Adapter,[string[]]$Names) {
    if($Adapter -isnot [hashtable] -or $Adapter.Count -ne $Names.Count){throw 'Unexpected local adapter fields.'}
    foreach($name in $Names){
        if($name -cnotin $Adapter.Keys -or $Adapter[$name] -isnot [scriptblock]){throw 'Missing reviewed local callback.'}
    }
}
function Enter-CafeHomeTransactionLegacy([string]$Path,[string]$Pin){
    $safe=& $script:Migration {param($p) Get-MigrationPath $p} $Path
    $h=[IO.FileStream]::new($safe,'Open','Read','Read')
    $transfer=$false
    try{
        if($h.Length -lt 1 -or $h.Length -gt 4MB){throw 'Unexpected legacy launcher size.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($h)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($actual -cne $Pin){throw 'Legacy launcher did not match the approved copy.'}
        $transfer=$true
        return $h
    }finally{if(-not $transfer){$h.Dispose()}}
}

function Assert-CafeHomeTransactionCandidate($Policy,$Candidate,[switch]$ProvisionBootstrap){
    if($Candidate.Version -cne $Policy.Version){throw 'Unapproved Home release version.'}
    $signed=& $script:Core {
        param($r,$version)
        $pending=Get-CafeManagedCurrent -Root $r
        if($pending.Status -cne 'Active' -or $pending.Confirmed -or $pending.Version -cne $version){throw 'No exact pending candidate.'}
        $bat=Read-CafeManagedBytes $pending.LauncherPath 4MB
        $agent=Read-CafeManagedBytes $pending.AgentPath 2MB
        $digest=Get-CafeManagedSHA $agent
        $agentCode=[Text.UTF8Encoding]::new($false,$true).GetString($agent)
        if($agentCode -cnotmatch '(?m)^# CAFE_HOME_OWNER_WORKER_GATE_V1\r?$'){throw 'Signed Home candidate lacks the owner-wide worker gate.'}
        if((Get-CafeManagedSHA $bat) -cne $pending.LauncherSha256){throw 'Candidate launcher changed.'}
        return @{Launcher=$pending.LauncherPath;Agent=$pending.AgentPath;AgentHash=$digest;BatBytes=$bat;AgentBytes=$agent}
    } $Policy.Root $Policy.Version
    if($signed.Launcher -cne $Candidate.LauncherPath -or $signed.Agent -cne $Candidate.AgentPath -or
       $signed.AgentHash -cne $Candidate.AgentSha256){throw 'Candidate changed since release verification.'}
    & $script:Provision {
        param($policy,$signed,$install)
        $key=Read-Artifact (Join-Path $policy.Root 'publisher-key.xml') 8192
        $approved=Read-BootstrapBundle $policy.Bootstrap $key $policy.Pin
        if($approved.Metadata.profile -cnotin @('base','open-cafe') -or $approved.Digest -cne $policy.BootstrapManifestPin){
            throw 'Wrong independently approved Home bootstrap.'
        }
        $hashes=@{}
        foreach($item in $approved.Metadata.files){$hashes[$item.name]=$item.sha256}
        Assert-SourcePins $signed.BatBytes $signed.AgentBytes $hashes $approved.Metadata.profile
        if($install){
            $installed=Install-CafeBootstrapAtRoot $policy.Root $policy.Bootstrap $policy.Pin
            if($installed.Status -cnotin @('Provisioned','AlreadyProvisioned')){throw 'Home bootstrap could not provision.'}
        }
        $exact=Read-BootstrapBundle (Join-Path $policy.Root 'bootstrap') $key $policy.Pin
        if($exact.Digest -cne $approved.Digest){throw 'Installed Home bootstrap differs.'}
    } $Policy $signed $ProvisionBootstrap.IsPresent
}
function Invoke-CafeHomeSetupAtRoot($Policy,[hashtable]$Local,[hashtable]$Routes,[scriptblock]$CandidateFactory,[bool]$Consent){
    if(-not $Consent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return (New-CafeHomeTransactionResult 'NotApproved' $null)}
    $state=@{Fence=$null;Snapshot=$null;ParkAttempted=$false;CandidateAttempted=$false;Candidate=$null;Rejected=$false;Committed=$false;Version=$null}
    $legacyFile=$null
    try{
        Assert-CafeHomeTransactionCallbacks $Local @('IsEligible','IsIdle','CaptureLegacy','ParkLegacy','RestoreLegacy')
        Assert-CafeHomeTransactionCallbacks $Routes @('ReadRoute','PlanRoute','CompareAndSetRoute')
        $legacyFile=Enter-CafeHomeTransactionLegacy $Policy.Legacy $Policy.LegacyPin
        $check=& $Local.IsEligible $Policy.Root $Policy.Legacy
        if($check -isnot [bool] -or -not $check){return (New-CafeHomeTransactionResult 'NotEligible' $null)}
        # Independently approved Home bootstrap before even staging a release.
        $verified=& $script:Provision {
            param($p)
            $key=Read-Artifact $p.Key 8192
            $b=Read-BootstrapBundle $p.Bootstrap $key $p.Pin
            return ($b.Digest -ceq $p.BootstrapManifestPin -and $b.Metadata.profile -cin @('base','open-cafe'))
        } $Policy
        if(-not $verified){return (New-CafeHomeTransactionResult 'VerificationFailed' $null)}

        $module=$ExecutionContext.SessionState.Module
        $supervisor=$script:Supervisor
        $finalizer=$script:Finalizer
        $core=$script:Core
        $intentBytes=$Policy.ApprovedIntent.Clone()
        $signature=$Policy.ApprovalSignature.Clone()
        $intentDigest=& $core {param($b) Get-CafeManagedSHA $b} $intentBytes
        $safety=$Policy.Safety.Clone()
        Assert-CafeHomeTransactionCallbacks $safety @('ConfirmCommittedIntent','ProveExclusiveOwner','ProveManagedSignInAuthority')
        $safety.IsIdle={
            $eligible=& $Local.IsEligible $Policy.Root $Policy.Legacy
            $quiet=& $Local.IsIdle $Policy.Root
            return ($eligible -is [bool] -and $eligible -and $quiet -is [bool] -and $quiet)
        }.GetNewClosure()
        $idle={
            $answer=& $Local.IsIdle $Policy.Root
            return ($answer -is [bool] -and $answer)
        }.GetNewClosure()
        $hostAdapter=@{
            IsEligible={
                param($old)
                if($old -ine $Policy.Legacy -or -not $legacyFile.CanRead){return $false}
                $answer=& $Local.IsEligible $Policy.Root $old
                return ($answer -is [bool] -and $answer)
            }.GetNewClosure()
            TryEnterFence={
                param($r)
                if($r -ine $Policy.Root){return}
                $state.Fence=& $supervisor {param($r) Enter-CafeManagedActivityFence -Root $r} $r
                return $state.Fence
            }.GetNewClosure()
            IsIdle=$idle
            StartCandidate={
                param($candidate)
                try{
                    & $module {param($p,$x) Assert-CafeHomeTransactionCandidate $p $x -ProvisionBootstrap} $Policy $candidate
                    # Reject a different account, task policy or release before parking.
                    $intent=& $finalizer {
                        param($bytes,$sig,$p) Read-HomeFinalizationIntent $bytes $sig $p
                    } $intentBytes $signature $Policy
                    $current=& $core {param($r) Get-CafeManagedCurrent -Root $r} $Policy.Root
                    if($intent.agentSha256 -cne $candidate.AgentSha256 -or
                       $intent.launcherSha256 -cne $current.LauncherSha256 -or
                       $intent.bootstrapManifestSha256 -cne $Policy.BootstrapManifestPin){throw 'Home approval mismatched.'}
                    $state.Intent=$intent
                }catch{$state.Rejected=$true;return}
                $factory=& $CandidateFactory $Policy $state.Fence $idle
                & $module {param($f) Assert-CafeHomeTransactionCallbacks $f @('StartCandidate','ReadCandidateHealth','StopCandidate')} $factory
                $state.Candidate=$factory
                # Capture pre-state before a callback that could partially stop
                # the old worker and then throw. No pairing or task edits here.
                $snapshot=& $Local.CaptureLegacy $Policy.Root $Policy.Legacy
                if($null -eq $snapshot){return}
                $state.Snapshot=$snapshot
                $state.ParkAttempted=$true
                try{$parked=& $Local.ParkLegacy $snapshot}
                catch{return}
                if($parked -isnot [bool] -or -not $parked){return}
                $state.CandidateAttempted=$true
                return (& $state.Candidate.StartCandidate $candidate)
            }.GetNewClosure()
            ReadCandidateHealth={
                param($candidate,$identity)
                if($null -eq $state.Candidate){return}
                return (& $state.Candidate.ReadCandidateHealth $candidate $identity)
            }.GetNewClosure()
            PrepareRoutes={
                param($old,$candidate)
                if($old -ine $Policy.Legacy){return $false}
                try{& $module {param($p,$x) Assert-CafeHomeTransactionCandidate $p $x} $Policy $candidate}
                catch{return $false}
                # No route writer is reachable during preparation. Plan from the
                # observed routes and compare both with the signed snapshots.
                if([IO.File]::Exists((Join-Path $Policy.Root 'setup-routes.json'))){return $false}
                foreach($item in $state.Intent.routes){
                    $before=& $Routes.ReadRoute $item.Name
                    if(-not [object]::Equals($before,$item.Before)){return $false}
                    if($item.Name -ceq 'SignIn' -and $null -eq $before){continue}
                    $after=& $Routes.PlanRoute $item.Name $before
                    if(-not [object]::Equals($after,$item.After)){return $false}
                }
                try{
                    & $finalizer {param($p,$b,$s,$lock) Write-HomePreparedRouteApproval $p $b $s $lock} $Policy $intentBytes $signature $state.Fence
                    & $finalizer {param($p,$h,$lock) Write-HomePreparedRouteWitness $p $h $lock} $Policy $intentDigest $state.Fence
                }catch{return $false}
                return $true
            }.GetNewClosure()
            RestoreLegacy={
                param($old,$candidate)
                if($old -ine $Policy.Legacy){return $false}
                $stopped=$true
                if($state.CandidateAttempted -and $null -ne $state.Candidate){
                    try{$answer=& $state.Candidate.StopCandidate;$stopped=$answer -is [bool] -and $answer}
                    catch{$stopped=$false}
                }
                # The original task and shortcut are still in place. Never
                # resume a previous worker while candidate exit is uncertain.
                if(-not $stopped){return $false}
                if(-not $state.ParkAttempted){return $true}
                $answer=& $Local.RestoreLegacy $state.Snapshot
                return ($answer -is [bool] -and $answer)
            }.GetNewClosure()
        }
        $result=& $script:Migration {
            param($p,$a,$digest)
            $params=@{Root=$p.Root;LegacyLauncherPath=$p.Legacy;SourceLauncherPath=$p.Legacy;PublisherKeyPath=$p.Key
                PublisherKeySha256=$p.Pin;ReleaseDirectory=$p.Release;HostAdapter=$a;ExplicitConsent=$true
                HealthTimeoutSeconds=$p.HealthTimeout;HomeRouteIntentSha256=$digest}
            Invoke-CafeManagedMigration @params
        } $Policy $hostAdapter $intentDigest
        if($result.Status -cne 'Migrated'){
            if($state.Rejected -and $result.Status -cne 'RestoreRequired'){return (New-CafeHomeTransactionResult 'VerificationFailed' $result.Version)}
            return (New-CafeHomeTransactionResult $result.Status $result.Version)
        }
        $state.Committed=$true
        $state.Version=$result.Version
        # The marker alone conveys no authority to rebind. Reacquire the
        # activity fence in the same verifier used for interrupted retries.
        $writers=@{ReadRoute=$Routes.ReadRoute;CompareAndSetRoute=$Routes.CompareAndSetRoute}
        $finish=& $finalizer {
            param($p,$bytes,$sig,$routes,$checks)
            Invoke-HomeFinalizationAtRoot $p $bytes $sig $routes $checks
        } $Policy $intentBytes $signature $writers $safety
        if($finish -cne 'RoutesVerified'){
            return (New-CafeHomeTransactionResult 'MigratedNeedsRouteReview' $result.Version $true)
        }
        return (New-CafeHomeTransactionResult 'Migrated' $result.Version $true)
    }catch{
        if($state.Committed){return (New-CafeHomeTransactionResult 'MigratedNeedsRouteReview' $state.Version $true)}
        return (New-CafeHomeTransactionResult 'VerificationFailed' $null)
    }finally{if($legacyFile){$legacyFile.Dispose()}}
}

function Invoke-CafeManagedHomeSetupTransaction {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][string]$LegacyLauncherPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$LegacyLauncherSha256,
        [Parameter(Mandatory)][string]$PublisherKeyPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ExpectedVersion,
        [Parameter(Mandatory)][string]$HomeBootstrapDirectory,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentBootstrapManifestPin,
        [Parameter(Mandatory)][hashtable]$LegacyAdapter,
        [Parameter(Mandatory)][hashtable]$RouteAdapter,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][ValidateCount(1,710000)][byte[]]$ApprovedIntent,
        [Parameter(Mandatory)][ValidateCount(384,512)][byte[]]$ApprovalSignature,
        [Parameter(Mandatory)][hashtable]$RouteSafety,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
        $env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1' -or
        -not [Environment]::UserInteractive){return (New-CafeHomeTransactionResult 'NotApproved' $null)}
    try{
        $id=[Security.Principal.WindowsIdentity]::GetCurrent()
        $proc=[Diagnostics.Process]::GetCurrentProcess()
        try{
            if($id.IsSystem -or $id.User.Value -cne $OwnerSid -or $proc.SessionId -eq 0 -or
                ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
                return (New-CafeHomeTransactionResult 'NotEligible' $null)
            }
        }finally{$proc.Dispose();$id.Dispose()}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){return (New-CafeHomeTransactionResult 'NotEligible' $null)}
        $profile=Join-Path $local 'CafeLauncher'
        $root=Join-Path $profile 'Managed'
        Assert-CafeHomeTransactionCallbacks $LegacyAdapter @('IsEligible','IsIdle','CaptureLegacy','ParkLegacy','RestoreLegacy')
        $migration=$script:Migration
        $eligible=$LegacyAdapter.IsEligible
        $guarded=@{}
        foreach($name in $LegacyAdapter.Keys){$guarded[$name]=$LegacyAdapter[$name]}
        $guarded.IsEligible={
            param($r,$old)
            if($r -ine $root){return $false}
            $homeReady=& $migration {
                param($profile)
                try{
                    $p=Join-Path $profile 'HomeRemote'
                    $null=Get-MigrationPath (Join-Path $p 'Device.json')
                    if(Test-MigrationItem (Join-Path $p 'UnpairPending')){return $false}
                    $mode=[Text.UTF8Encoding]::new($false,$true).GetString((Read-MigrationFile (Join-Path $profile 'DeviceSettings.json') 1MB))|ConvertFrom-Json
                    return ($mode.Environment -ceq 'HomePC')
                }catch{return $false}
            } $profile
            if(-not $homeReady){return $false}
            return (& $eligible $r $old)
        }.GetNewClosure()
        $idle=$LegacyAdapter.IsIdle
        $guarded.IsIdle={
            param($r)
            if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return $false}
            return (& $idle $r)
        }.GetNewClosure()
        if(-not $PSCmdlet.ShouldProcess('This paired Windows account','Verify and switch the existing Home launcher and agent, preserving pairing and startup preference')){
            return (New-CafeHomeTransactionResult 'NotApproved' $null)
        }
        $policy=[pscustomobject]@{OwnerSid=$OwnerSid;Controller=$AuthenticatedControllerSha256
            ApprovedIntent=$ApprovedIntent;ApprovalSignature=$ApprovalSignature;Safety=$RouteSafety
            Root=$root;Legacy=$LegacyLauncherPath;LegacyPin=$LegacyLauncherSha256
            Key=$PublisherKeyPath;Pin=$IndependentPublisherPin;Release=$ReleaseDirectory;Version=$ExpectedVersion
            Bootstrap=$HomeBootstrapDirectory;BootstrapManifestPin=$IndependentBootstrapManifestPin;HealthTimeout=60}
        $native=$script:Lifecycle
        $factory={
            param($p,$f,$idleCheck)
            & $native {
                param($r,$f,$pin,$idleCheck)
                New-CafeManagedWindowsMigrationCandidate -Root $r -ActivityFence $f -IndependentPublisherPin $pin -InteractiveIdleCheck $idleCheck
            } $p.Root $f $p.Pin $idleCheck
        }.GetNewClosure()
        return (Invoke-CafeHomeSetupAtRoot $policy $guarded $RouteAdapter $factory $true)
    }catch{return (New-CafeHomeTransactionResult 'VerificationFailed' $null)}
}
Export-ModuleMember -Function Invoke-CafeManagedHomeSetupTransaction
