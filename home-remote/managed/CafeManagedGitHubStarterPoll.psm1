
#Requires -Version 5.1
# Private managed counterpart to the existing one-shot Starter poll adapter.
# The server can offer only a start ID, never task names or command arguments.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Protocol=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStartBrokerIteration.psm1') -PassThru -DisableNameChecking
$script:Task=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFixedTask.psm1') -PassThru -DisableNameChecking
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking

function Invoke-CafeManagedStarterOnePollCore($Authority,[Security.SecureString]$ScopedToken,[hashtable]$State,
    [scriptblock]$Probe,[scriptblock]$Transport,[scriptblock]$RecordGrant,[scriptblock]$FixedTask){
    if(-not $Authority -or $Authority.Status -cne 'ManagedStarterLocalAuthorizationHeld' -or
       $Authority.PairTag -cnotmatch '\A[a-f0-9]{64}\z' -or -not $ScopedToken -or -not $ScopedToken.IsReadOnly() -or
       $ScopedToken.Length -ne 43){return 'NotAuthorized'}
    $handoff=@{Id=$null}
    $consume={
        param($id)
        if($id -isnot [string] -or $id -cnotmatch '\A[A-Za-z0-9_-]{43}\z'){return 'Unavailable'}
        $result=& $RecordGrant $id
        if($result -ceq 'Recorded'){$handoff.Id=$id}
        return $result
    }.GetNewClosure()
    $fixed={
        if(-not $handoff.Id){return $false}
        $reply=& $FixedTask $handoff.Id
        return ($reply -ceq 'LaunchRequestedAwaitAgent')
    }.GetNewClosure()
    $argsMap=@{ApprovedPrivateOrigin=$Authority.Origin;ExpectedPairTag=$Authority.PairTag;ScopedToken=$ScopedToken;
               LocalState=$State;Probe=$Probe;Transport=$Transport;Consume=$consume;StartFixedVerifiedAgent=$fixed}
    & $script:Protocol {param($p) Invoke-CafeStarterIteration @p} $argsMap
}

function Invoke-CafeManagedStarterOnePoll($Authority,[Security.SecureString]$ScopedToken,[hashtable]$State,
    [scriptblock]$Probe,[scriptblock]$FreshLocalAuthorization){
    # The eventual native receiver supplies a newly enrolled scoped token,
    # same-owner armed ledger and fresh loop/session proof. A dormant seed,
    # old pilot token, or dashboard payload cannot create that authority.
    if(-not $Authority -or $Authority.Status -cne 'ManagedStarterLocalAuthorizationHeld' -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not (& $FreshLocalAuthorization)){return 'NotAuthorized'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'NotAuthorized'}
    $expected=Join-Path $local 'CafeLauncher\Managed\HomeStarter\starter-loop.lock'
    if($Authority.LoopFence -isnot [IO.FileStream] -or -not $Authority.LoopFence.CanWrite -or $Authority.LoopFence.Name -ine $expected){return 'NotAuthorized'}
    $root=[IO.Path]::GetDirectoryName($expected)
    $used=Join-Path $root 'UsedRequests'
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $used
    $protocol=$script:Protocol
    $core=$script:Core
    $task=$script:Task
    $transport={
        param($origin,$bearer,$ready)
        & $protocol {param($o,$s,$b) Send-CafeStarterPoll $o $s $b} $origin $bearer $ready
    }.GetNewClosure()
    $record={
        param($id)
        if(-not (& $FreshLocalAuthorization)){return 'Unavailable'}
        $path=Join-Path $used ($id+'.used')
        & $core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        try{$file=[IO.FileStream]::new($path,'CreateNew','Write','None')}
        catch [IO.IOException]{if([IO.File]::Exists($path)){return 'Duplicate'};return 'Unavailable'}
        try{
            $body=[Text.Encoding]::UTF8.GetBytes('consumed')
            $file.Write($body,0,$body.Length)
            $file.Flush($true)
            return 'Recorded'
        }finally{$file.Dispose()}
    }.GetNewClosure()
    $run={
        param($id)
        & $task {param($o,$i,$fresh) Invoke-CafeManagedStarterFixedSignInTask $o $i $fresh} $Authority $id $FreshLocalAuthorization
    }.GetNewClosure()
    return Invoke-CafeManagedStarterOnePollCore $Authority $ScopedToken $State $Probe $transport $record $run
}
Export-ModuleMember -Function @()
