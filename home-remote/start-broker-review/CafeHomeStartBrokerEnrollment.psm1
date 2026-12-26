#Requires -Version 5.1
# Review-only: no Settings, persistence, task, start, poll or retry wiring.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:MaxReply=512
$script:Budget=4500

function Get-CafeStarterControlExchange([string]$Operation,[string]$Origin) {
    # Same canonical origin as the #181 poll. A ts.net name isn't proof of
    # private Serve; the trusted local caller provides that independent fact.
    if($Origin -cnotmatch '\Ahttps://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.ts\.net(?::[1-9][0-9]{0,4})?\z'){
        throw 'Invalid Home Starter origin.'
    }
    $uri=[uri]$Origin
    if(-not $uri.IsAbsoluteUri -or $uri.Scheme -cne 'https' -or $uri.UserInfo -or $uri.Query -or $uri.Fragment -or
       $uri.AbsolutePath -cne '/' -or $uri.GetLeftPart([UriPartial]::Authority) -cne $Origin){throw 'Invalid Home Starter origin.'}
    switch -CaseSensitive ($Operation){
        'Enroll' {$path='/device/starter/enroll';$body='{"opt_in":true}'}
        'Revoke' {$path='/device/starter/revoke';$body='{}'}
        default {throw 'Unsupported Home Starter operation.'}
    }
    return [pscustomobject]@{Endpoint=[uri]::new($uri,$path);Body=[Text.Encoding]::ASCII.GetBytes($body)}
}
function Test-CafeStarterControlTokenByte([int]$Value) {
    return (($Value -ge 65 -and $Value -le 90) -or ($Value -ge 97 -and $Value -le 122) -or
            ($Value -ge 48 -and $Value -le 57) -or $Value -in @(45,95))
}
function Use-CafeStarterControlBearer([Security.SecureString]$Credential,[scriptblock]$Use) {
    if($null -eq $Credential -or $Credential.Length -ne 43){throw 'Invalid Home Starter credential.'}
    $literal=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($Credential)
    try{
        for($i=0;$i -lt 43;$i++){
            if(-not (Test-CafeStarterControlTokenByte ([Runtime.InteropServices.Marshal]::ReadInt16($literal,2*$i)))){
                throw 'Invalid Home Starter credential.'
            }
        }
        return (& $Use $literal)
    }finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($literal)}
}
function Skip-CafeStarterControlSpace([byte[]]$Bytes,[ref]$Offset) {
    while($Offset.Value -lt $Bytes.Length -and $Bytes[$Offset.Value] -in @(9,10,13,32)){$Offset.Value++}
}
function Read-CafeStarterControlLiteral([byte[]]$Bytes,[ref]$Offset,[string]$Literal) {
    Skip-CafeStarterControlSpace $Bytes $Offset
    foreach($char in $Literal.ToCharArray()){
        if($Offset.Value -ge $Bytes.Length -or $Bytes[$Offset.Value] -ne [byte]$char){throw 'Invalid Home Starter reply.'}
        $Offset.Value++
    }
}
function Read-CafeStarterControlReply([string]$Operation,[byte[]]$Bytes) {
    if($null -eq $Bytes -or $Bytes.Length -lt 1 -or $Bytes.Length -gt $script:MaxReply){throw 'Invalid Home Starter reply.'}
    # Fixed JSON shapes, no duplicates, extra fields, escaped names or
    # plaintext managed string containing the response token.
    $p=0;$secure=$null;$accepted=$false
    try{
        Read-CafeStarterControlLiteral $Bytes ([ref]$p) '{'
        switch -CaseSensitive ($Operation){
            'Enroll' {
                Read-CafeStarterControlLiteral $Bytes ([ref]$p) '"token"'
                Read-CafeStarterControlLiteral $Bytes ([ref]$p) ':'
                Read-CafeStarterControlLiteral $Bytes ([ref]$p) '"'
                $secure=[Security.SecureString]::new()
                for($i=0;$i -lt 43;$i++){
                    if($p -ge $Bytes.Length -or -not (Test-CafeStarterControlTokenByte $Bytes[$p])){throw 'Invalid Home Starter reply.'}
                    $secure.AppendChar([char]$Bytes[$p])
                    $p++
                }
                if($p -ge $Bytes.Length -or $Bytes[$p] -ne 34){throw 'Invalid Home Starter reply.'}
                $p++
            }
            'Revoke' {
                Read-CafeStarterControlLiteral $Bytes ([ref]$p) '"ok"'
                Read-CafeStarterControlLiteral $Bytes ([ref]$p) ':'
                Read-CafeStarterControlLiteral $Bytes ([ref]$p) 'true'
            }
            default {throw 'Unsupported Home Starter operation.'}
        }
        Read-CafeStarterControlLiteral $Bytes ([ref]$p) '}'
        Skip-CafeStarterControlSpace $Bytes ([ref]$p)
        if($p -ne $Bytes.Length){throw 'Invalid Home Starter reply.'}
        if($secure){$secure.MakeReadOnly();$accepted=$true;return $secure}
        return $true
    }finally{if($secure -and -not $accepted){$secure.Dispose()}}
}

function New-CafeStarterControlRequest([uri]$Endpoint,[int]$BodyLength) {
    $request=[Net.HttpWebRequest][Net.WebRequest]::Create($Endpoint)
    $request.Method='POST'
    $request.AllowAutoRedirect=$false
    $request.Proxy=$null
    $request.UseDefaultCredentials=$false
    $request.Credentials=$null
    $request.PreAuthenticate=$false
    $request.CookieContainer=$null
    $request.KeepAlive=$false
    $request.AllowWriteStreamBuffering=$false
    $request.AutomaticDecompression=[Net.DecompressionMethods]::None
    $request.CachePolicy=[Net.Cache.RequestCachePolicy]::new([Net.Cache.RequestCacheLevel]::BypassCache)
    $request.Timeout=$script:Budget
    $request.ReadWriteTimeout=$script:Budget
    $request.Accept='application/json'
    $request.ContentType='application/json'
    $request.ContentLength=$BodyLength
    return $request
}
function Wait-CafeStarterControlIO([IAsyncResult]$Pending,[Diagnostics.Stopwatch]$Timer,[hashtable]$Trace) {
    $remaining=$script:Budget-$Timer.ElapsedMilliseconds
    if($remaining -le 0 -or -not $Pending.AsyncWaitHandle.WaitOne([int]$remaining)){
        if($null -ne $Trace){$Trace.HttpClass='Timeout'}
        throw 'Home Starter transport timed out.'
    }
}
function Test-CafeStarterControlHeaders($Headers,[uri]$Endpoint) {
    return ([int]$Headers.StatusCode -eq 200 -and $Headers.ResponseUri.AbsoluteUri -ceq $Endpoint.AbsoluteUri -and
            $Headers.ContentLength -ne 0 -and $Headers.ContentLength -le $script:MaxReply -and -not $Headers.ContentEncoding -and
            $Headers.ContentType -match '\Aapplication/json(?:[ \t]*;[ \t]*charset=(?:"utf-8"|utf-8))?[ \t]*\z')
}
function Get-CafeStarterDiagnosticHttpClass([int]$Status){
    switch($Status){
        200{return 'Http200'}
        401{return 'Http401'}
        403{return 'Http403'}
        409{return 'Http409'}
    }
    if($Status -ge 300 -and $Status -lt 400){return 'Http3xx'}
    if($Status -ge 400 -and $Status -lt 500){return 'Http4xx'}
    if($Status -ge 500 -and $Status -lt 600){return 'Http5xx'}
    return 'HttpOther'
}
function Send-CafeStarterControlExchange($Exchange,[Security.SecureString]$Credential,[hashtable]$Trace){
    # Caller-owned optional diagnostics contain only fixed codes. Never copy
    # request/response text, headers, credentials, paths or exception messages.
    if($null -ne $Trace){$Trace.Transport='RequestSetup';$Trace.HttpClass='NotObserved'}
    $request=New-CafeStarterControlRequest $Exchange.Endpoint $Exchange.Body.Length
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $reply=$null;$writer=$null;$reader=$null
    $buffer=[byte[]]::new($script:MaxReply+1)
    try{
        Use-CafeStarterControlBearer $Credential {
            param($literal)
            # HttpWebRequest needs a string header. Only this one transport
            # holds it; it is never returned, logged or used for another URL.
            $request.Headers['Authorization']='Bearer '+[Runtime.InteropServices.Marshal]::PtrToStringBSTR($literal)
        }
        if($null -ne $Trace){$Trace.Transport='RequestStream'}
        $pending=$request.BeginGetRequestStream($null,$null)
        Wait-CafeStarterControlIO $pending $timer $Trace
        $writer=$request.EndGetRequestStream($pending)
        if($null -ne $Trace){$Trace.Transport='RequestWrite'}
        $pending=$writer.BeginWrite($Exchange.Body,0,$Exchange.Body.Length,$null,$null)
        Wait-CafeStarterControlIO $pending $timer $Trace
        $writer.EndWrite($pending)
        $writer.Dispose();$writer=$null
        if($null -ne $Trace){$Trace.Transport='ResponseWait'}
        $pending=$request.BeginGetResponse($null,$null)
        Wait-CafeStarterControlIO $pending $timer $Trace
        $reply=[Net.HttpWebResponse]$request.EndGetResponse($pending)
        if($null -ne $Trace){
            $Trace.Transport='ResponseHeaders'
            $Trace.HttpClass=Get-CafeStarterDiagnosticHttpClass ([int]$reply.StatusCode)
        }
        if(-not (Test-CafeStarterControlHeaders $reply $Exchange.Endpoint)){throw 'Unexpected Home Starter response.'}
        if($null -ne $Trace){$Trace.Transport='ResponseRead'}
        $reader=$reply.GetResponseStream()
        $used=0
        while($used -lt $buffer.Length){
            $pending=$reader.BeginRead($buffer,$used,$buffer.Length-$used,$null,$null)
            Wait-CafeStarterControlIO $pending $timer $Trace
            $count=$reader.EndRead($pending)
            if($count -eq 0){break}
            $used+=$count
        }
        if($used -lt 1 -or $used -gt $script:MaxReply -or $timer.ElapsedMilliseconds -ge $script:Budget -or
           ($reply.ContentLength -ge 0 -and $reply.ContentLength -ne $used)){throw 'Invalid Home Starter response length.'}
        $bytes=[byte[]]::new($used)
        [Array]::Copy($buffer,$bytes,$used)
        if($null -ne $Trace){$Trace.Transport='ResponseComplete'}
        return ,$bytes
    }catch{
        for($e=$_.Exception;$e;$e=$e.InnerException){
            if($e -is [Net.WebException]){
                if($null -ne $Trace -and $e.Response -is [Net.HttpWebResponse]){
                    $Trace.HttpClass=Get-CafeStarterDiagnosticHttpClass ([int]$e.Response.StatusCode)
                }elseif($null -ne $Trace -and $e.Status -eq [Net.WebExceptionStatus]::Timeout){
                    $Trace.HttpClass='Timeout'
                }
                if($e.Response){try{$e.Response.Dispose()}catch{};break}
            }
        }
        throw 'Home Starter transport unavailable.'
    }finally{
        try{$request.Abort()}catch{}
        if($writer){try{$writer.Dispose()}catch{}}
        if($reader){try{$reader.Dispose()}catch{}}
        if($reply){try{$reply.Dispose()}catch{}}
        [Array]::Clear($buffer,0,$buffer.Length)
    }
}
function Test-CafeStarterControlLocalOwner([string]$OwnerSid) {
    $owner=$null;$process=$null
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return $false}
        $owner=[Security.Principal.WindowsIdentity]::GetCurrent()
        $process=[Diagnostics.Process]::GetCurrentProcess()
        $principal=[Security.Principal.WindowsPrincipal]::new($owner)
        return (-not $owner.IsSystem -and $owner.User.Value -ceq $OwnerSid -and $process.SessionId -ne 0 -and
                -not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
    }catch{return $false}
    finally{if($process){$process.Dispose()};if($owner){$owner.Dispose()}}
}
function Invoke-CafeStarterControl([string]$Operation,[string]$Origin,[Security.SecureString]$Credential,
    [bool]$ServeVerified,[bool]$LocalConsent,[scriptblock]$IsOwner,[scriptblock]$Send){
    $bytes=$null
    $result=[pscustomobject]@{Status='NotEligible';ScopedToken=$null}
    if(-not $ServeVerified -or -not $LocalConsent){return $result}
    try{
        $owner=& $IsOwner
        if($owner -isnot [bool] -or -not $owner){return $result}
        $exchange=Get-CafeStarterControlExchange $Operation $Origin
        # Test lexical shape without constructing a plaintext string.
        Use-CafeStarterControlBearer $Credential {}
        $bytes=& $Send $exchange $Credential
        if($bytes -isnot [byte[]]){throw 'Invalid Home Starter response envelope.'}
        $reply=Read-CafeStarterControlReply $Operation $bytes
        if($Operation -ceq 'Enroll'){
            $result.ScopedToken=$reply
            $result.Status='Enrolled'
        }else{$result.Status='Revoked'}
        return $result
    }catch{
        if($result.ScopedToken){$result.ScopedToken.Dispose();$result.ScopedToken=$null}
        $result.Status='Unavailable'
        return $result
    }finally{if($bytes -is [byte[]]){[Array]::Clear($bytes,0,$bytes.Length)}}
}
function Request-CafeHomeStarterEnrollment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ApprovedPrivateServeOrigin,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedWindowsOwnerSid,
        [Parameter(Mandatory)][Security.SecureString]$FullPairedToken,
        [Parameter(Mandatory)][switch]$PrivateServeVerified,
        [Parameter(Mandatory)][switch]$VerifiedLocalOptIn
    )
    # Trusted Home Settings must verify current pairing and affirmative
    # local consent before obtaining the full pairing credential.
    return Invoke-CafeStarterControl Enroll $ApprovedPrivateServeOrigin $FullPairedToken $PrivateServeVerified.IsPresent $VerifiedLocalOptIn.IsPresent {
        Test-CafeStarterControlLocalOwner $PairedWindowsOwnerSid
    } ${function:Send-CafeStarterControlExchange}
}
function Request-CafeHomeStarterRevocation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ApprovedPrivateServeOrigin,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedWindowsOwnerSid,
        [Parameter(Mandatory)][Security.SecureString]$ScopedStarterToken,
        [Parameter(Mandatory)][switch]$PrivateServeVerified,
        [Parameter(Mandatory)][switch]$VerifiedLocalOff
    )
    # Local Off must already be durable. Dispose the caller-owned token
    # whether or not revocation completes; never fall back to the full secret.
    return Invoke-CafeStarterControl Revoke $ApprovedPrivateServeOrigin $ScopedStarterToken $PrivateServeVerified.IsPresent $VerifiedLocalOff.IsPresent {
        Test-CafeStarterControlLocalOwner $PairedWindowsOwnerSid
    } ${function:Send-CafeStarterControlExchange}
}
Export-ModuleMember -Function Request-CafeHomeStarterEnrollment,Request-CafeHomeStarterRevocation
