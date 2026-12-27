$ErrorActionPreference='Stop'
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'HomeRemote.ps1'),[ref]$null,[ref]$errors)
if($errors){throw 'HomeRemote.ps1 did not parse.'}
foreach($name in @('Test-Origin','Test-HomeRemoteLauncherName','Get-HomeAgentPollIdentity','Call-Home','Invoke-HomeAgentPoll')){
    $fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $fn){throw ('Missing agent version fixture dependency '+$name)}
    . ([scriptblock]::Create($fn.Extent.Text))
}
class CafeAgentOldServerError : System.Exception {
    [object]$Response
    CafeAgentOldServerError([string[]]$Values,[int]$Status) : base('Fixture old server') {
        $headers=[Net.WebHeaderCollection]::new()
        foreach($value in $Values){$headers.Add('X-Cafe-Poll-Rejection',$value)}
        $this.Response=[pscustomobject]@{StatusCode=$Status;Headers=$headers}
    }
}
$script:requests=[Collections.Generic.List[object]]::new()
$script:legacy=$false
$script:rejectCenter=$false
$script:rejectionValues=@()
$script:rejectionStatus=400
function Get-HomeAdvertisedActions($Config,[bool]$Ready){return $Config.Allowed}
function Invoke-RestMethod {
    param($Method,$Uri,$Headers,$ContentType,$Body,[switch]$UseBasicParsing,$MaximumRedirection,$TimeoutSec)
    $script:requests.Add(@{Path=([uri]$Uri).AbsolutePath;Headers=$Headers;Body=($Body | ConvertFrom-Json)})
    if(($script:legacy -or ($script:rejectCenter -and 'center' -cin ($Body | ConvertFrom-Json).PSObject.Properties.Name)) -and
       ([uri]$Uri).AbsolutePath -ceq '/device/v2/poll'){throw [CafeAgentOldServerError]::new($script:rejectionValues,$script:rejectionStatus)}
    return [pscustomobject]@{job=$null}
}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeAgentBuildFixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$bat=Join-Path $root 'Cafe (1).bat'
$digest='f4321edcba09'+('a'*52)
$n=[Environment]::NewLine
$release='2026.12.18.10'
$base=('@echo off'+$n+'# CAFE_RELEASE='+$release+$n+'# POWERSHELL_GUI'+$n+
       'function Get-CafeHomeRemotePackageHash {'+$n+"    return '$digest'"+$n+'}'+$n)
$config=@{Origin='https://fixture.tail.ts.net';Token=('t'*43);Allowed=@('open-steam','do-all')}
$actionsBasic=@('open-steam','detect-pc')
try{
    [IO.File]::WriteAllText($bat,$base)
    $launcherHash=(Get-FileHash -LiteralPath $bat -Algorithm SHA256).Hash.ToLowerInvariant()
    $agentPollIdentity=Get-HomeAgentPollIdentity $digest $bat $launcherHash
    if($agentPollIdentity.Build -cne $digest.Substring(0,12) -or $agentPollIdentity.Release -cne $release){
        throw 'A matching launcher did not yield a verified version.'
    }
    $unmatched=Get-HomeAgentPollIdentity $digest $bat ('d'*64)
    if($unmatched.Count -ne 1 -or $unmatched.Build -cne $agentPollIdentity.Build){throw 'The wrong managed launcher digest was accepted.'}
    # Simulate a changed paired launcher. The cached report describes the running
    # build, not a version inferred later from arbitrary updated launcher bytes.
    [IO.File]::WriteAllText($bat,$base.Replace($digest,('b'*64)).Replace($release,'2026.12.18.11'))
    $updated=Get-HomeAgentPollIdentity $digest $bat ''
    if($updated.Count -ne 1 -or $updated.Build -cne $agentPollIdentity.Build){throw 'A changed launcher was trusted.'}
    $retry=[long]0
    $answer=Invoke-HomeAgentPoll $config $true ([ref]$retry)
    if($answer.Version -ne 2 -or $script:requests.Count -ne 1){throw 'Unexpected v2 poll.'}
    $script:legacy=$true
    $answer=Invoke-HomeAgentPoll $config $true ([ref]$retry)
    if($answer.Version -ne 1 -or $script:requests.Count -ne 3){throw 'Old-server fallback changed.'}
    if(($script:requests[2].Body.allowed -join ',') -cne 'open-steam'){throw 'Legacy poll now advertises advanced actions.'}
    foreach($request in $script:requests){
        if($request.Headers.Count -ne 3 -or $request.Headers['Authorization'] -cne ('Bearer '+$config.Token) -or
           $request.Headers['X-Cafe-Agent-Build'] -cne 'f4321edcba09' -or $request.Headers['X-Cafe-Agent-Release'] -cne $release -or
           (($request.Body.PSObject.Properties.Name | Sort-Object) -join ',') -cne 'allowed,ready'){
            throw 'Poll metadata was missing or changed the old body.'
        }
    }
    foreach($route in @('/device/enroll','/device/v2/do-all-progress','/device/result','/device/v2/result','/device/revoke')){
        $null=Call-Home $config.Origin $config.Token $route @{}
        if($script:requests[$script:requests.Count-1].Headers.Count -ne 1){throw 'Build data leaked outside polling.'}
    }
    $null=Invoke-HomeAgentPoll $config $false ([ref]$retry) $true
    $paused=$script:requests[$script:requests.Count-1]
    if($paused.Headers['X-Cafe-Agent-Readiness'] -cne 'paused' -or $paused.Body.ready){
        throw 'Explicit pause was not described on the existing not-ready poll.'
    }
    $null=Invoke-HomeAgentPoll $config $true ([ref]$retry) $true
    if($script:requests[$script:requests.Count-1].Headers.ContainsKey('X-Cafe-Agent-Readiness')){
        throw 'A ready poll must not advertise pause.'
    }
    $null=Call-Home $config.Origin $config.Token '/device/result' @{} $true
    if($script:requests[$script:requests.Count-1].Headers.ContainsKey('X-Cafe-Agent-Readiness')){
        throw 'Pause data leaked outside polling.'
    }
    $script:legacy=$false
    $null=Call-Home $config.Origin $config.Token '/device/v2/poll' @{} $false 'desktop_locked'
    if($script:requests[$script:requests.Count-1].Headers['X-Cafe-Play-Blocker'] -cne 'desktop_locked'){
        throw 'Fixed Play blocker was not reported on the v2 poll.'
    }
    foreach($fixture in @(@('/device/v2/poll','raw C:/data'),@('/device/poll','desktop_locked'),@('/device/v2/result','desktop_locked'))){
        $null=Call-Home $config.Origin $config.Token $fixture[0] @{} $false $fixture[1]
        if($script:requests[$script:requests.Count-1].Headers.ContainsKey('X-Cafe-Play-Blocker')){
            throw 'Play blocker metadata was uncontrolled or sent outside a v2 poll.'
        }
    }
    $agentPollIdentity=$updated
    $null=Invoke-HomeAgentPoll $config $true ([ref]$retry)
    $headers=$script:requests[$script:requests.Count-1].Headers
    if($headers.Count -ne 2 -or $headers.ContainsKey('X-Cafe-Agent-Release')){throw 'Unverified release was forwarded.'}
    $script:rejectCenter=$true
    $agentPollIdentity.Center=$true
    $retry=[long]0
    $report=@{versions=@{agent=$release};updates=@{};starter_version=$null;allowed=@('pause-agent');receipt=$null}
    $begin=$script:requests.Count
    $answer=Invoke-HomeAgentPoll $config $true ([ref]$retry) -Center $report
    if($answer.Version -ne 2 -or $script:requests.Count -ne ($begin+2) -or
       $script:requests[$begin].Headers['X-Cafe-Control-Center'] -cne '1' -or
       $script:requests[$begin].Body.center.allowed[0] -cne 'pause-agent' -or
       'center' -cin $script:requests[$begin+1].Body.PSObject.Properties.Name){
        throw 'The Center poll did not fall back safely when the server rejected its optional payload.'
    }
    if($answer.CenterRejection -cne 'PollRejectedUnknown'){throw 'Missing rejection header must be Unknown.'}
    foreach($case in @(
        @{Values=@('center_shape');Code='PollRejectedCenterShape'},
        @{Values=@('versions_shape');Code='PollRejectedVersionsShape'},
        @{Values=@('versions_value');Code='PollRejectedVersionsValue'},
        @{Values=@('updates_shape');Code='PollRejectedUpdatesShape'},
        @{Values=@('updates_value');Code='PollRejectedUpdatesValue'},
        @{Values=@('starter_version_required');Code='PollRejectedStarterVersionRequired'},
        @{Values=@('starter_version_unexpected');Code='PollRejectedStarterVersionUnexpected'},
        @{Values=@('allowed_shape');Code='PollRejectedCenterAllowedShape'},
        @{Values=@('allowed_value');Code='PollRejectedCenterAllowedValue'},
        @{Values=@('allowed_duplicate');Code='PollRejectedCenterAllowedDuplicate'},
        @{Values=@('receipt_shape');Code='PollRejectedReceiptShape'},
        @{Values=@('receipt_id');Code='PollRejectedReceiptId'},
        @{Values=@('receipt_result');Code='PollRejectedReceiptResult'},
        @{Values=@('poll_content_type');Code='PollRejectedContentType'},
        @{Values=@('poll_body');Code='PollRejectedBody'},
        @{Values=@('poll_shape');Code='PollRejectedShape'},
        @{Values=@('poll_ready');Code='PollRejectedReady'},
        @{Values=@('poll_allowed_shape');Code='PollRejectedAllowedShape'},
        @{Values=@('poll_allowed_value');Code='PollRejectedAllowedValue'},
        @{Values=@('poll_allowed_duplicate');Code='PollRejectedAllowedDuplicate'},
        @{Values=@('poll_processing');Code='PollRejectedProcessing'},
        @{Values=@('STARTER_VERSION_UNEXPECTED');Code='PollRejectedUnknown'},
        @{Values=@('unknown-value');Code='PollRejectedUnknown'},
        @{Values=@('receipt_id','receipt_result');Code='PollRejectedUnknown'},
        @{Values=@('receipt_id, receipt_result');Code='PollRejectedUnknown'},
        @{Values=@('private-marker-not-a-code');Code='PollRejectedUnknown'}
    )){
        $script:rejectionValues=$case.Values;$begin=$script:requests.Count;$retry=[long]0
        $answer=Invoke-HomeAgentPoll $config $true ([ref]$retry) -Center $report
        if($answer.Version -ne 2 -or $answer.CenterSent -or $answer.CenterRejection -cne $case.Code -or
           $script:requests.Count -ne ($begin+2) -or 'center' -cin $script:requests[$begin+1].Body.PSObject.Properties.Name){throw 'Rejection diagnostics changed negotiation or admitted raw input.'}
    }
    $script:rejectionStatus=401;$script:rejectionValues=@('receipt_id');$begin=$script:requests.Count;$retry=[long]0;$refused=$false
    try{$null=Invoke-HomeAgentPoll $config $true ([ref]$retry) -Center $report}catch{$refused=$true}
    if(-not $refused -or $script:requests.Count -ne ($begin+1)){throw 'Unauthorized Center rejection must not fall back.'}
    $script:rejectionStatus=400
    $script:legacy=$true;$script:rejectCenter=$false;$script:rejectionValues=@('receipt_id');$retry=[long]0;$begin=$script:requests.Count
    $answer=Invoke-HomeAgentPoll $config $true ([ref]$retry)
    if($answer.Version -ne 1 -or $answer.CenterRejection -or $script:requests.Count -ne ($begin+2)){throw 'Legacy/non-Center rejection must not expose claimed Center reason.'}
    $script:legacy=$false;$script:rejectionValues=@()
    [IO.File]::WriteAllText($bat,$base+('# CAFE_RELEASE='+$release+$n))
    if((Get-HomeAgentPollIdentity $digest $bat '').Count -ne 1){throw 'An ambiguous release was reported.'}
}finally{
    [IO.File]::Delete($bat)
    [IO.Directory]::Delete($root)
}
$fn=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-HomeAdvertisedActions'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
function Test-HomeRemoteLauncherPath([string]$Path,[switch]$Advanced,[switch]$DoAll) {
    if($DoAll){return $case.DoAll}
    return $case.Compatible
}
function Test-HomeUnlockedDesktop {return $case.Unlocked}
$actionsAdvanced=@('apply-profile','apply-graphics','play-exec','logfc','do-all')
foreach($case in @(
    @{Compatible=$false;Unlocked=$true;DoAll=$false;Hint='launcher_incompatible';Count=1},
    @{Compatible=$true;Unlocked=$false;DoAll=$true;Hint='desktop_locked';Count=1},
    @{Compatible=$true;Unlocked=$true;DoAll=$false;Hint='do_all_incompatible';Count=5},
    @{Compatible=$true;Unlocked=$true;DoAll=$true;Hint='permissions';Count=6}
)){
    $r=''
    $available=@(Get-HomeAdvertisedActions @{Launcher='ignored.bat';Allowed=(@('open-steam')+$actionsAdvanced)} $true ([ref]$r))
    if($r -cne $case.Hint -or $available.Count -ne $case.Count -or 'open-steam' -cnotin $available){
        throw 'Play blocker classification changed command eligibility or described the wrong issue.'
    }
}
'Home Agent version and blocker headers are fixed, poll-only, and backward compatible.'
