#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubReleaseLocator.psm1') -Force -DisableNameChecking -PassThru | ForEach-Object {$locator=$_}
# All API inputs are inert fixtures, no network or installed state.
& $locator {
    $script:FixtureCommit='b'*40;$script:ExpectedControllerTag='cafe-github-home-controller-v2026.12.24.15'
    $tag=$script:ExpectedControllerTag
    $asset=@(
        [pscustomobject]@{name='CafeManagedUpdateHost.exe';state='uploaded';digest=('sha256:'+('d'*64));size=1024;browser_download_url=("https://github.com/fabjoncela/Cs-script/releases/download/$tag/CafeManagedUpdateHost.exe")},
        [pscustomobject]@{name='controller-proof.jsonl';state='uploaded';digest=('sha256:'+('e'*64));size=256;browser_download_url=("https://github.com/fabjoncela/Cs-script/releases/download/$tag/controller-proof.jsonl")})
    $script:ReleaseFixture=[pscustomobject]@{tag_name=$tag;immutable=$true;draft=$false;published_at='fixture';assets=$asset}
    $script:OtherBuildCommit=$script:FixtureCommit
    function script:Get-CafeImmutableGitHubJson([string]$Relative){
        if($Relative -ceq 'releases?per_page=25'){
            return ,@([pscustomobject]@{tag_name='cafe-github-home-v2026.12.24.999';immutable=$true;draft=$false;published_at='fixture'},$script:ReleaseFixture)
        }
        if($Relative -ceq ('releases/tags/'+$script:ExpectedControllerTag)){return $script:ReleaseFixture}
        if($Relative -ceq ('git/ref/tags/'+$script:ExpectedControllerTag)){
            return @{ref=('refs/tags/'+$script:ExpectedControllerTag);object=@{sha=$script:FixtureCommit;type='commit'}}
        }
        if($Relative -ceq 'git/ref/tags/cafe-github-home-v2026.12.24.15'){
            return @{ref='refs/tags/cafe-github-home-v2026.12.24.15';object=@{sha=$script:OtherBuildCommit;type='commit'}}
        }
        throw 'Unexpected fake API route.'
    }
    $located=Find-CafeImmutableGitHubHomeControllerUpdate '2026.12.24.13'
    if($located.Status -cne 'ControllerReleaseLocatedNotVerified' -or $located.Version -cne '2026.12.24.15' -or $located.SourceSha -cne $script:FixtureCommit){
        throw 'Controller candidate was not separated from runtime family.'
    }
    foreach($kind in @('draft','mutable','wrong-ref','extra-asset','wrong-url','same-floor')){
        $restore=$script:ReleaseFixture|ConvertTo-Json -Depth 8 -Compress|ConvertFrom-Json
        $script:OtherBuildCommit=$script:FixtureCommit
        $floor='2026.12.24.13'
        switch($kind){
            draft{$script:ReleaseFixture.draft=$true}
            mutable{$script:ReleaseFixture.immutable=$false}
            'wrong-ref'{$script:OtherBuildCommit='f'*40}
            'extra-asset'{$script:ReleaseFixture.assets+=@($script:ReleaseFixture.assets[0])}
            'wrong-url'{$script:ReleaseFixture.assets[0].browser_download_url='https://fixture.invalid/arbitrary'}
            'same-floor'{$floor='2026.12.24.15'}
        }
        $denied=$false
        try{$null=Resolve-CafeImmutableGitHubHomeController -Version '2026.12.24.15' -MinimumControllerVersion $floor}catch{$denied=$true}
        if(-not $denied){throw ('Unsafe controller locator accepted '+$kind)}
        $script:ReleaseFixture=$restore
    }
    $script:OtherBuildCommit=$script:FixtureCommit
    foreach($name in @('CafeHomeControllerMaintenanceHelper.exe','controller-maintenance-helper-proof.jsonl')){
        $script:ReleaseFixture.assets+=@([pscustomobject]@{name=$name;state='uploaded';digest=('sha256:'+('f'*64));size=128;browser_download_url=('https://github.com/fabjoncela/Cs-script/releases/download/'+$tag+'/'+$name)})
    }
    $withHelper=Find-CafeImmutableGitHubHomeControllerUpdate '2026.12.24.13' -WithMaintenanceHelper
    if($withHelper.Assets.Count -ne 4){throw 'Exact helper distribution not recognized.'}
    $denied=$false
    try{$null=Find-CafeImmutableGitHubHomeControllerUpdate '2026.12.24.13'}catch{$denied=$true}
    if(-not $denied){throw 'Unexpected additional helper assets accepted on two-asset path.'}
}
Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoUpdatePlan.psm1') -Force -DisableNameChecking
$owner='S-1-5-21-1-2-3-1001';$pair='a'*64;$image='b'*64;$source='c'*40;$nextImage='d'*64;$nextSource='e'*40
$snapshot=@{Owner=$owner;Pair=$pair;ControllerSha=$image;SessionId=[int]1;Mode='HomePC';RouteDigest=('f'*64);SelectionDigest=('1'*64)}
foreach($guard in @('OwnerAndPairVerified','StandingConsentVerified','RouteVerified','SingleInteractiveSession','AgentReady','JobIdle',
    'DesktopIdle','CS2Idle','NoRetirementOrOffPending','NoRecoveryPending')){$snapshot[$guard]=$true}
$selection=@{Authenticated=$true;Schema=1;Pending='';Owner=$owner;Pair=$pair;Digest=$image;Version='2026.12.24.13';SourceSha=$source;High='2026.12.24.14'}
$candidate=@{Status='ControllerReleaseLocatedNotVerified';Family='HomeController';Version='2026.12.24.15';
    Tag='cafe-github-home-controller-v2026.12.24.15';BuildRef='refs/tags/cafe-github-home-v2026.12.24.15';SourceSha=$nextSource;
    Assets=@{'CafeManagedUpdateHost.exe'=@{Sha256=$nextImage;Bytes=[long]128};'controller-proof.jsonl'=@{Sha256=('1'*64);Bytes=[long]64};'CafeHomeControllerMaintenanceHelper.exe'=@{Sha256=('2'*64);Bytes=[long]128};'controller-maintenance-helper-proof.jsonl'=@{Sha256=('3'*64);Bytes=[long]64}}}
$proof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;Auto49CapabilityVerified=$true;Version=$candidate.Version;SourceSha=$nextSource;ControllerSha256=$nextImage;ControllerProofSha256=('1'*64);HelperSha256=('2'*64);HelperProofSha256=('3'*64)}
$clock=[DateTime]::UtcNow.Ticks
$plan=New-CafeHomeControllerAutoPlan $snapshot $selection $candidate $proof $clock
if($plan.Status -cne 'LocalHandoffPlanOnly'){throw 'Exact pure plan did not validate.'}
# Higher runtime metadata is irrelevant to the independently protected controller floor.
$snapshot.RuntimeVersion='2026.12.26.99';$snapshot.RuntimeHigh='2026.12.26.100'
if((New-CafeHomeControllerAutoPlan $snapshot $selection $candidate $proof $clock).Status -cne 'LocalHandoffPlanOnly'){throw 'Runtime floor substituted for controller floor.'}
$wrong=$candidate.Clone();$wrong.Family='Home';if((New-CafeHomeControllerAutoPlan $snapshot $selection $wrong $proof $clock).Status -cne 'ControllerCandidateRejected'){throw 'Home runtime admitted as controller.'}
$wrong=$candidate.Clone();$wrong.Assets=$candidate.Assets.Clone();$wrong.Assets.Remove('controller-maintenance-helper-proof.jsonl')
if((New-CafeHomeControllerAutoPlan $snapshot $selection $wrong $proof $clock).Status -cne 'ControllerCandidateRejected'){throw 'Incomplete helper inventory admitted.'}
foreach($name in 'ControllerProofSha256','HelperSha256','HelperProofSha256','Auto49CapabilityVerified'){
    $wrong=$proof.Clone();$wrong[$name]=if($name -ceq 'Auto49CapabilityVerified'){$false}else{'0'*64}
    if((New-CafeHomeControllerAutoPlan $snapshot $selection $candidate $wrong $clock).Status -cne 'ControllerProofRequired'){throw ('Unverified exact candidate input admitted: '+$name)}
}
$equal=$candidate.Clone();$equal.Assets=$candidate.Assets.Clone();$equal.Assets['CafeManagedUpdateHost.exe']=@{Sha256=$image;Bytes=[long]128}
$equalProof=$proof.Clone();$equalProof.ControllerSha256=$image
if((New-CafeHomeControllerAutoPlan $snapshot $selection $equal $equalProof $clock).Status -cne 'ControllerProofRequired'){throw 'Higher distribution with identical installed controller bytes caused unnecessary swap.'}

foreach($guard in @('StandingConsentVerified','OwnerAndPairVerified','RouteVerified','JobIdle','DesktopIdle','CS2Idle','NoRetirementOrOffPending','NoRecoveryPending')){
    $bad=$snapshot.Clone();$bad[$guard]=$false
    if((New-CafeHomeControllerAutoPlan $bad $selection $candidate $proof $clock).Status -ceq 'LocalHandoffPlanOnly'){throw ('Ignored gate '+$guard)}
}
if((New-CafeHomeControllerAutoPlan $snapshot $null $candidate $proof $clock).Status -cne 'ControllerSelectionReceiptRequired'){throw 'Runtime baseline substituted for missing controller receipt.'}
$replay=$selection.Clone();$replay.High=$candidate.Version
if((New-CafeHomeControllerAutoPlan $snapshot $replay $candidate $proof $clock).Status -cne 'ControllerAlreadyAttempted'){throw 'Known failed/equal controller trial could be replayed.'}
$wrong=$proof.Clone();$wrong.ControllerSha256='0'*64
if((New-CafeHomeControllerAutoPlan $snapshot $selection $candidate $wrong $clock).Status -cne 'ControllerProofRequired'){throw 'Substituted proof applied.'}
$parked=$snapshot.Clone()
foreach($guard in @('OriginalProcessExited','ExactTaskReady','CandidateStillProofVerified','IntentUnconsumed','ControllerSelectionStillAuthenticated')){$parked[$guard]=$true}
$parked.ControllerVersion=$selection.Version;$parked.ControllerSource=$selection.SourceSha;$parked.ControllerHigh=$selection.High
$parked.CandidateVersion=$candidate.Version;$parked.CandidateSource=$nextSource;$parked.CandidateSha=$nextImage
if(-not (Test-CafeHomeControllerAutoHandoffPlan $plan $parked $clock)){throw 'Verified quiescent handoff comparison was rejected.'}
foreach($guard in @('OriginalProcessExited','ExactTaskReady','StandingConsentVerified','NoRetirementOrOffPending','IntentUnconsumed','ControllerSelectionStillAuthenticated')){
    $bad=$parked.Clone();$bad[$guard]=$false
    if(Test-CafeHomeControllerAutoHandoffPlan $plan $bad $clock){throw ('Unsafe handoff accepted '+$guard)}
}
foreach($change in @(@('Pair',('0'*64)),@('SelectionDigest',('0'*64)),@('CandidateSha',('0'*64)),@('SessionId',2),@('ControllerSource',('0'*40)))){
    $bad=$parked.Clone();$bad[$change[0]]=$change[1]
    if(Test-CafeHomeControllerAutoHandoffPlan $plan $bad $clock){throw ('Handoff change was accepted: '+$change[0])}
}
if(Test-CafeHomeControllerAutoHandoffPlan $plan $parked ($clock+[TimeSpan]::FromMinutes(6).Ticks)){throw 'Expired maintenance plan was accepted.'}
'PASS: inert exact Controller release locator and separate floor, pure handoff gates, changed state/retirement/replay/expiry rejection; no install or task.'
