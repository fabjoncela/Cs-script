#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerEnrollment.psm1') -PassThru -Force
& $module {
    function Assert-True([bool]$Condition,[string]$Label){if(-not $Condition){throw $Label}}
    function Bytes([string]$Text){return ,([Text.Encoding]::ASCII.GetBytes($Text))}
    $origin='https://fixture.fixture-tailnet.ts.net:9443'
    $full=ConvertTo-SecureString ('F'*43) -AsPlainText -Force
    $invalid=ConvertTo-SecureString (('F'*42)+' ') -AsPlainText -Force
    $call=@{Count=0;Answer=$null;Route='';Body='';Credential=$null;Throw=$false}
    $scoped=$null
    $send={
        param($exchange,$credential)
        $call.Count++
        $call.Route=$exchange.Endpoint.AbsoluteUri
        $call.Body=[Text.Encoding]::ASCII.GetString($exchange.Body)
        $call.Credential=$credential
        if($call.Throw){throw 'Fixture network path, not for UI.'}
        return ,$call.Answer
    }
    try{
        $rejected=Invoke-CafeStarterControl Enroll $origin $full $false $true {$true} $send
        Assert-True ($rejected.Status -ceq 'NotEligible') 'A ts.net suffix alone does not approve an endpoint.'
        $rejected=Invoke-CafeStarterControl Enroll $origin $full $true $false {$true} $send
        Assert-True ($rejected.Status -ceq 'NotEligible') 'No enrollment without affirmative local opt-in.'
        $rejected=Invoke-CafeStarterControl Revoke $origin $full $true $false {$true} $send
        Assert-True ($rejected.Status -ceq 'NotEligible') 'No revoke before durable local Off.'
        $rejected=Invoke-CafeStarterControl Enroll $origin $full $true $true {$false} $send
        Assert-True ($rejected.Status -ceq 'NotEligible') 'Wrong local user cannot send.'
        $null=Invoke-CafeStarterControl Enroll $origin $invalid $true $true {$true} $send
        foreach($bad in @('https://example.com','http://fixture.fixture-tailnet.ts.net','https://user@fixture.fixture-tailnet.ts.net',
            ($origin+'/device/starter/enroll'),($origin+'?x=1'),($origin+'#x'),($origin+'/'),'https://fixture.fixture-tailnet.ts.net:65536')){
            $null=Invoke-CafeStarterControl Enroll $bad $full $true $true {$true} $send
        }
        $null=Invoke-CafeStarterControl Poll $origin $full $true $true {$true} $send
        Assert-True ($call.Count -eq 0) 'Preflight refusals reached the mocked transport.'
        $call.Answer=Bytes (' { "token" : "'+('S'*43)+'" } ')
        $enrolled=Invoke-CafeStarterControl Enroll $origin $full $true $true {$true} $send
        $scoped=$enrolled.ScopedToken
        Assert-True ($enrolled.Status -ceq 'Enrolled' -and $scoped -is [Security.SecureString] -and
            $scoped.IsReadOnly() -and $scoped.Length -eq 43) 'Enrollment must return only the read-only scoped secret.'
        Assert-True ($call.Route -ceq ($origin+'/device/starter/enroll') -and $call.Body -ceq '{"opt_in":true}' -and
            [object]::ReferenceEquals($call.Credential,$full) -and $call.Count -eq 1) 'Wrong enrollment transport route, bytes or credential.'
        Assert-True ((@($call.Answer | Where-Object {$_ -ne 0})).Count -eq 0) 'Response bytes were not cleared.'
        $call.Answer=Bytes '{"ok": true}'
        $revoked=Invoke-CafeStarterControl Revoke $origin $scoped $true $true {$true} $send
        Assert-True ($revoked.Status -ceq 'Revoked' -and $null -eq $revoked.ScopedToken -and
            $call.Route -ceq ($origin+'/device/starter/revoke') -and $call.Body -ceq '{}' -and
            [object]::ReferenceEquals($call.Credential,$scoped) -and $call.Count -eq 2) 'Wrong revoke route, body or credential.'
        foreach($bad in @(
            ('{"token":"'+('S'*43)+'","token":"'+('S'*43)+'"}'),('{"token":"'+('S'*43)+'","other":true}'),
            ('{"token":"'+('S'*42)+'"}'),('{"token":"'+('S'*44)+'"}'),('{"token":"'+('S'*42)+'+"}'),
            ('{"to\u006ben":"'+('S'*43)+'"}'),('{"token":"'+('S'*43)+' "}'),('{"Token":"'+('S'*43)+'"}'),
            ('[{"token":"'+('S'*43)+'"}]'),('{"token":"'+('S'*43)+'"} {}'),('{"token":"'+('S'*43)+'"}'+(' '*600)))){
            $call.Answer=Bytes $bad
            $x=Invoke-CafeStarterControl Enroll $origin $full $true $true {$true} $send
            Assert-True ($x.Status -ceq 'Unavailable' -and $null -eq $x.ScopedToken) 'Malformed enrollment reply returned a token.'
            Assert-True ((@($call.Answer | Where-Object {$_ -ne 0})).Count -eq 0) 'Malformed response was not cleared.'
        }
        foreach($bad in @('{"ok":false}','{"ok":1}','{"ok":"true"}','{"ok":true,"ok":true}','{}','{"ok":true,"x":true}')){
            $call.Answer=Bytes $bad
            $x=Invoke-CafeStarterControl Revoke $origin $scoped $true $true {$true} $send
            Assert-True ($x.Status -ceq 'Unavailable' -and $null -eq $x.ScopedToken) 'Malformed revoke reply became confirmation.'
        }
        $call.Throw=$true
        $attempts=$call.Count
        $result=Invoke-CafeStarterControl Revoke $origin $scoped $true $true {$true} $send
        Assert-True ($result.Status -ceq 'Unavailable' -and $null -eq $result.ScopedToken -and $call.Count -eq ($attempts+1) -and
            [object]::ReferenceEquals($call.Credential,$scoped)) 'Revocation failure retried or fell back to full pairing.'
        $exchange=Get-CafeStarterControlExchange Enroll $origin
        $request=New-CafeStarterControlRequest $exchange.Endpoint $exchange.Body.Length
        try{
            Assert-True ($request.Method -ceq 'POST' -and -not $request.AllowAutoRedirect -and $null -eq $request.Proxy -and
                $null -eq $request.Credentials -and -not $request.UseDefaultCredentials -and -not $request.PreAuthenticate -and
                $null -eq $request.CookieContainer -and -not $request.KeepAlive) 'Unsafe request fallback.'
        }finally{$request.Abort()}
        $headers=[pscustomobject]@{StatusCode=200;ResponseUri=$exchange.Endpoint;ContentLength=55;ContentEncoding='';ContentType='application/json; charset=UTF-8'}
        Assert-True (Test-CafeStarterControlHeaders $headers $exchange.Endpoint) 'Canonical backend response type refused.'
        $headers.StatusCode=302
        Assert-True (-not (Test-CafeStarterControlHeaders $headers $exchange.Endpoint)) 'Redirect response accepted.'
        $headers.StatusCode=200;$headers.ResponseUri=[uri]($origin+'/device/starter/poll')
        Assert-True (-not (Test-CafeStarterControlHeaders $headers $exchange.Endpoint)) 'Reply from another route accepted.'
        $headers.ResponseUri=$exchange.Endpoint;$headers.ContentEncoding='gzip'
        Assert-True (-not (Test-CafeStarterControlHeaders $headers $exchange.Endpoint)) 'Unexpected compressed response accepted.'
        $headers.ContentEncoding='';$headers.ContentLength=513
        Assert-True (-not (Test-CafeStarterControlHeaders $headers $exchange.Endpoint)) 'Oversized response accepted.'
        $test=$env:CAFE_LAUNCHER_TEST_MODE
        try{
            $env:CAFE_LAUNCHER_TEST_MODE='1'
            $gate=@{ApprovedPrivateServeOrigin=$origin;PairedWindowsOwnerSid='S-1-5-21-1-2-3-1001';PrivateServeVerified=$true}
            $e=Request-CafeHomeStarterEnrollment @gate -FullPairedToken $full -VerifiedLocalOptIn
            $r=Request-CafeHomeStarterRevocation @gate -ScopedStarterToken $scoped -VerifiedLocalOff
            Assert-True ($e.Status -ceq 'NotEligible' -and $r.Status -ceq 'NotEligible') 'Public facade attempted use from test mode.'
        }finally{$env:CAFE_LAUNCHER_TEST_MODE=$test}
        'PASS: fixed Home Starter envelopes, HTTPS boundary, explicit local opt-in and Off, scoped revoke, no retry, bounded exact replies and secret disposal.'
    }finally{if($scoped){$scoped.Dispose()};$full.Dispose();$invalid.Dispose()}
}
