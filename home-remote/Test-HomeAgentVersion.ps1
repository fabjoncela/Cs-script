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
    CafeAgentOldServerError() : base('Fixture old server') {
        $this.Response=[pscustomobject]@{StatusCode=400}
    }
}
$script:requests=[Collections.Generic.List[object]]::new()
$script:legacy=$false
function Get-HomeAdvertisedActions($Config,[bool]$Ready){return $Config.Allowed}
function Invoke-RestMethod {
    param($Method,$Uri,$Headers,$ContentType,$Body,[switch]$UseBasicParsing,$MaximumRedirection,$TimeoutSec)
    $script:requests.Add(@{Path=([uri]$Uri).AbsolutePath;Headers=$Headers;Body=($Body | ConvertFrom-Json)})
    if($script:legacy -and ([uri]$Uri).AbsolutePath -ceq '/device/v2/poll'){throw [CafeAgentOldServerError]::new()}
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
    $agentPollIdentity=$updated
    $null=Invoke-HomeAgentPoll $config $true ([ref]$retry)
    $headers=$script:requests[$script:requests.Count-1].Headers
    if($headers.Count -ne 2 -or $headers.ContainsKey('X-Cafe-Agent-Release')){throw 'Unverified release was forwarded.'}
    [IO.File]::WriteAllText($bat,$base+('# CAFE_RELEASE='+$release+$n))
    if((Get-HomeAgentPollIdentity $digest $bat '').Count -ne 1){throw 'An ambiguous release was reported.'}
}finally{
    [IO.File]::Delete($bat)
    [IO.Directory]::Delete($root)
}
'Home Agent version headers are fixed, poll-only, and backward compatible.'
