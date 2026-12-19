#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerIteration.psm1') -DisableNameChecking -PassThru
function Eq($Actual,$Expected,[string]$Message){if($Actual -cne $Expected){throw "$Message expected $Expected, got $Actual"}}
function Reject([scriptblock]$Call,[string]$Message){
    $deny=$false
    try{$null=& $Call}catch{$deny=$true}
    Eq $deny $true $Message
}
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeStarterIterationFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
$store=Join-Path $fixture 'StartBroker'
$ledger=Join-Path $store 'UsedRequests'
$null=New-Item -ItemType Directory -Path $ledger
$origin='https://fixture.example-tail.ts.net:9443'
$pair='c'*64
$sid='S-1-5-21-101-202-303-1001'
$secret=$null
$utf8=[Text.UTF8Encoding]::new($false)
try{
    $plain=$utf8.GetBytes(('a'*43))
    try{
        $protected=& $module {
            param($bytes,$origin,$pair,$sid)
            return ,([Security.Cryptography.ProtectedData]::Protect($bytes,(Get-CafeStarterEntropy $origin $pair $sid),
                [Security.Cryptography.DataProtectionScope]::CurrentUser))
        } $plain $origin $pair $sid
    }finally{[Array]::Clear($plain,0,$plain.Length)}
    $data=[ordered]@{schema=1;scope='CafeHomeStarterCredential';origin=$origin;pairTag=$pair;ownerSid=$sid
        protectedToken=[Convert]::ToBase64String($protected)}
    $credential=Join-Path $store 'starter-scoped.json'
    [IO.File]::WriteAllText($credential,($data|ConvertTo-Json -Compress),$utf8)
    $open={
        param($d,$o,$p,$s)
        & $module {param($a,$b,$c,$d) Open-CafeStarterScopedCredential $a $b $c $d} $d $o $p $s
    }.GetNewClosure()
    $secret=& $open $store $origin $pair $sid
    Eq $secret.Length 43 'fixed DPAPI scope opens only synthetic scoped token'
    Reject {& $open $store 'https://wrong.example-tail.ts.net:9443' $pair $sid} 'Other origin cannot use stored credential'
    Reject {& $open $store $origin ('d'*64) $sid} 'Other pairing cannot use stored credential'
    $data.pairTag='d'*64
    [IO.File]::WriteAllText($credential,($data|ConvertTo-Json -Compress),$utf8)
    Reject {& $open $store $origin ('d'*64) $sid} 'Editing metadata cannot rebind protected token'
    Reject {& $module { Receive-CafeStarterPollJson '{"start":null,"start":null}' }} 'No duplicate response fields'
    Reject {& $module { Receive-CafeStarterPollJson '{"start":null,"command":"unexpected"}' }} 'No extra response fields'
    Reject {& $module { Receive-CafeStarterPollJson '{"start":"arbitrary.txt"}' }} 'No filename instead of opaque ID'

    $state=@{}
    $life=@{Epoch=('1'*32);Enabled=$true;Ready=$true;Reply=$null;LaunchCalls=0;Failure=$false;RecheckBusyAfterConsume=$false
        ReadyCalls=[Collections.Generic.List[bool]]::new();ReadyFalseResponses=$false;ChangeEpochOnPoll=$false}
    $probe={
        [pscustomobject]@{pairTag=$pair;epoch=$life.Epoch;localHomeAllowed=$life.Enabled;eligibleWindowsSession=$life.Ready
            workerState='StoppedVerified';noCS2OrJob=$life.Ready;exactSignedLocalStart=$true}
    }.GetNewClosure()
    $transport={
        param($o,$t,$ready)
        if($o -cne $origin -or $t -isnot [Security.SecureString] -or $t.Length -ne 43){throw 'Synthetic transport binding did not match.'}
        $life.ReadyCalls.Add($ready)
        if($life.ChangeEpochOnPoll){$life.Epoch='3'*32}
        if(-not $ready -and -not $life.ReadyFalseResponses){return [pscustomobject]@{start=$null}}
        return [pscustomobject]@{start=$life.Reply}
    }.GetNewClosure()
    $consume={
        param($id)
        $r=& $module {param($root,$id) Add-CafeStarterConsumeReceipt $root $id} $store $id
        if($life.RecheckBusyAfterConsume){$life.Ready=$false}
        return $r
    }.GetNewClosure()
    $launch={
        if($args.Count -ne 0){throw 'The fixed agent callback must receive no remote args.'}
        ++$life.LaunchCalls
        if($life.Failure){throw 'Synthetic launch response lost.'}
        return $true
    }.GetNewClosure()
    function Iterate([string]$o=$origin){
        $params=@{ApprovedPrivateOrigin=$o;ExpectedPairTag=$pair;ScopedToken=$secret;LocalState=$state
            Probe=$probe;Transport=$transport;Consume=$consume;StartFixedVerifiedAgent=$launch}
        return (Invoke-CafeStarterIteration @params)
    }
    Eq (Iterate 'http://fixture.example-tail.ts.net') 'Unavailable' 'No plaintext endpoint'
    Eq (Iterate 'https://fixture.example-tail.ts.net:9443/alternate') 'Unavailable' 'No alternate path'
    Eq $life.ReadyCalls.Count 0 'Unapproved origin did not reach transport'
    $life.Reply='b'*43;$life.ReadyFalseResponses=$true
    Eq (Iterate) 'BarrierUnconfirmed' 'pre-Quit offer cannot survive the new epoch handshake'
    $life.ReadyFalseResponses=$false
    Eq (Iterate) 'BarrierConfirmed' 'must acknowledge empty not-ready poll before arming'
    $life.Reply=$null
    Eq (Iterate) 'NoRequest' 'without owner request never launch after Quit'
    Eq $life.LaunchCalls 0 'No fake launches yet'
    $life.Reply='c'*43
    Eq (Iterate) 'LaunchRequestedAwaitAgent' 'new opaque lease launches through fixed callback'
    Eq (Iterate) 'DuplicateDoNotLaunch' 'duplicate lease never launches twice'
    Eq $life.LaunchCalls 1 'One start per exact request'

    $life.Failure=$true;$life.Reply='d'*43
    Eq (Iterate) 'ConsumedOutcomeUnknown' 'failed local acknowledgement is not readiness'
    Eq (Iterate) 'DuplicateDoNotLaunch' 'no automatic retry after uncertain outcome'
    $life.Failure=$false;$life.Reply='e'*43;$life.RecheckBusyAfterConsume=$true
    Eq (Iterate) 'ConsumedNoLaunch' 'recheck safety even after durable consume'
    Eq $life.LaunchCalls 2 'Safety expiry or CS2 must not start app'
    $life.RecheckBusyAfterConsume=$false;$life.Ready=$true

    $life.Epoch='2'*32;$life.Reply='f'*43
    Eq (Iterate) 'BarrierConfirmed' 'new local Quit epoch clears prior availability'
    $life.Reply=$null
    Eq (Iterate) 'NoRequest' 'new epoch needs new explicit request'
    $life.Reply='g'*43
    $life.ChangeEpochOnPoll=$true
    Eq (Iterate) 'EpochChanged' 'local Quit between report and claim blocks stale request'
    Eq $life.LaunchCalls 2 'Quit race may not launch'
    $life.ChangeEpochOnPoll=$false
    Eq (Iterate) 'BarrierConfirmed' 'a changed epoch after a poll requires a new false barrier'
    $emptyId='h'*43
    $emptyHash=& $module {param($id) & $script:Core {param($b) Get-CafeManagedSHA $b} ($script:Utf8.GetBytes($id))} $emptyId
    [IO.File]::WriteAllBytes((Join-Path $ledger ($emptyHash+'.used')),[byte[]]::new(0))
    $life.Reply=$emptyId
    Eq (Iterate) 'DuplicateDoNotLaunch' 'a crash-created empty consume receipt still blocks replay'
    $life.Enabled=$false
    $before=$life.ReadyCalls.Count
    Eq (Iterate) 'DisabledLocally' 'disable locally stops new transport'
    Eq $life.ReadyCalls.Count $before 'no call after local disable'
    Write-Host 'Starter one-iteration fixture passed: synthetic scoped DPAPI, mock transport/fixed launch, real isolated durable consume, stale/duplicate/quit/idle guards. No live endpoint or app.'
}finally{
    if($secret){$secret.Dispose()}
    if([IO.Path]::GetFullPath($fixture) -ceq (Join-Path $temp $ticket) -and [IO.Directory]::Exists($fixture)){
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
}
