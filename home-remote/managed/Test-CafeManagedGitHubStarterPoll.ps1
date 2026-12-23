
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterPoll.psm1') -PassThru -DisableNameChecking -Force
function Assert([bool]$Ok,[string]$Label){if(-not $Ok){throw $Label}}
$authority=@{Status='ManagedStarterLocalAuthorizationHeld';PairTag=('c'*64);Origin='https://fixture.example-tailnet.ts.net'}
$grant='a'*43
$run=@{Posts=0;Spent=$false;Launches=0;Payload=[pscustomobject]@{start=$grant};Ready=$true}
$local=@{}
$token=ConvertTo-SecureString ('t'*43) -AsPlainText -Force
$token.MakeReadOnly()
try{
    $probe={
        [pscustomobject]@{pairTag=$authority.PairTag;epoch=('b'*32);localHomeAllowed=$true;eligibleWindowsSession=$true;
            workerState='StoppedVerified';noCS2OrJob=$run.Ready;exactSignedLocalStart=$true}
    }.GetNewClosure()
    $transport={
        param($origin,$scope,$ready)
        if($origin -cne $authority.Origin -or $scope -ne $token){throw 'Unexpected transport identity'}
        $run.Posts++
        if($ready){return $run.Payload}
        return [pscustomobject]@{start=$null}
    }.GetNewClosure()
    $record={
        param($id)
        if($id -cne $grant){throw 'Accepted different remote command'}
        if($run.Spent){return 'Duplicate'}
        $run.Spent=$true
        return 'Recorded'
    }.GetNewClosure()
    $task={
        param($id)
        if($id -cne $grant -or -not $run.Spent){throw 'Fixed Task invoked without its one-use grant'}
        $run.Launches++
        return 'LaunchRequestedAwaitAgent'
    }.GetNewClosure()
    function Poll($o){
        & $m {param($a,$t,$l,$p,$f,$c,$r) Invoke-CafeManagedStarterOnePollCore $a $t $l $p $f $c $r} $o $token $local $probe $transport $record $task
    }
    $wrong=$authority.Clone();$wrong.Status='DormantSeedProofVerifiedHeld'
    Assert ((Poll $wrong) -ceq 'NotAuthorized' -and $run.Posts -eq 0) 'Dormant component attempted networking.'
    Assert ((Poll $authority) -ceq 'BarrierConfirmed' -and $run.Launches -eq 0) 'Initial readiness barrier went missing.'
    $run.Payload=[pscustomobject]@{start=$grant;command='untrusted extra'}
    Assert ((Poll $authority) -ceq 'InvalidReply' -and $run.Launches -eq 0) 'A remote payload gained extra command fields.'
    $run.Payload=[pscustomobject]@{start=$grant}
    Assert ((Poll $authority) -ceq 'LaunchRequestedAwaitAgent' -and $run.Launches -eq 1) 'Validated start grant did not reach the fixed task adapter.'
    Assert ((Poll $authority) -ceq 'DuplicateDoNotLaunch' -and $run.Launches -eq 1) 'A duplicate start grant replayed.'
    $run.Ready=$false
    Assert ((Poll $authority) -ceq 'NotReady' -and $run.Launches -eq 1) 'Busy session caused another launch.'
    'PASS: old one-action polling protocol applies to independently bound managed authorization, fresh ready barrier, fixed consume-once task request and blocked/dormant/extra-command refusal. No backend or native task contacted.'
}finally{$token.Dispose()}
