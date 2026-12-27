#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Legacy=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStartBrokerEnrollment.psm1') -PassThru -DisableNameChecking
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking

# Managed enrollment transport trace only. Historical legacy module bytes
# remain fixed authority for old Settings proof; reuse its exact HTTPS
# request policy, bearer grammar, and response-header validator unchanged.
$script:EnrollmentTransportBudget=4500
$script:EnrollmentTransportMaxReply=512

function Wait-CafeManagedStarterEnrollmentIO([IAsyncResult]$Pending,[Diagnostics.Stopwatch]$Timer,[hashtable]$Trace) {
    $remaining=$script:EnrollmentTransportBudget-$Timer.ElapsedMilliseconds
    if($remaining -le 0 -or -not $Pending.AsyncWaitHandle.WaitOne([int]$remaining)){
        if($null -ne $Trace){$Trace.HttpClass='Timeout'}
        throw 'Home Starter transport timed out.'
    }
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
function Get-CafeStarterDiagnosticRejection([string]$Phase,[int]$Status,[Net.WebHeaderCollection]$Headers){
    # A response hint only, never proof of rejection or permission to retry.
    # Match the exact backend enrollment-only phase/status/category triples.
    if($null -eq $Headers){return}
    $values=$Headers.GetValues('X-Cafe-Starter-Rejection')
    if($null -eq $values -or $values.Length -ne 1){return}
    $code=$values[0]
    if([string]::Equals($Phase,'ChallengeTransport',[StringComparison]::Ordinal)){
        $allowed=switch($Status){400{'challenge_shape'} 403{'challenge_owner_route'} 409{'challenge_topology'}}
    }elseif([string]::Equals($Phase,'CommitTransport',[StringComparison]::Ordinal)){
        $allowed=switch($Status){400{'commit_shape'} 403{'commit_owner_route'} 409{'commit_approval';'commit_topology';'commit_registration'}}
    }else{return}
    foreach($literal in $allowed){
        if([string]::Equals($code,$literal,[StringComparison]::Ordinal)){return $literal}
    }
}

function Send-CafeManagedStarterEnrollmentExchange($Exchange,[Security.SecureString]$Credential,[hashtable]$Trace){
    # Caller-owned optional diagnostics contain only fixed codes. Never copy
    # request/response text, headers, credentials, paths or exception messages.
    if($null -ne $Trace){$Trace.Transport='RequestSetup';$Trace.HttpClass='NotObserved'}
    $request=& $script:Legacy {param($endpoint,$length) New-CafeStarterControlRequest $endpoint $length} $Exchange.Endpoint $Exchange.Body.Length
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $reply=$null;$writer=$null;$reader=$null
    $buffer=[byte[]]::new($script:EnrollmentTransportMaxReply+1)
    try{
        # Reuse exact historical credential grammar without modifying or
        # repinning its protected Settings proof source.
        $setBearer={
            param($literal)
            $request.Headers['Authorization']='Bearer '+[Runtime.InteropServices.Marshal]::PtrToStringBSTR($literal)
        }.GetNewClosure()
        & $script:Legacy {param($credential,$use) Use-CafeStarterControlBearer $credential $use} $Credential $setBearer
        if($null -ne $Trace){$Trace.Transport='RequestStream'}
        $pending=$request.BeginGetRequestStream($null,$null)
        Wait-CafeManagedStarterEnrollmentIO $pending $timer $Trace
        $writer=$request.EndGetRequestStream($pending)
        if($null -ne $Trace){$Trace.Transport='RequestWrite'}
        $pending=$writer.BeginWrite($Exchange.Body,0,$Exchange.Body.Length,$null,$null)
        Wait-CafeManagedStarterEnrollmentIO $pending $timer $Trace
        $writer.EndWrite($pending)
        $writer.Dispose();$writer=$null
        if($null -ne $Trace){$Trace.Transport='ResponseWait'}
        $pending=$request.BeginGetResponse($null,$null)
        Wait-CafeManagedStarterEnrollmentIO $pending $timer $Trace
        $reply=[Net.HttpWebResponse]$request.EndGetResponse($pending)
        if($null -ne $Trace){
            $Trace.Transport='ResponseHeaders'
            $Trace.HttpClass=Get-CafeStarterDiagnosticHttpClass ([int]$reply.StatusCode)
        }
        if(-not (& $script:Legacy {param($headers,$endpoint) Test-CafeStarterControlHeaders $headers $endpoint} $reply $Exchange.Endpoint)){throw 'Unexpected Home Starter response.'}
        if($null -ne $Trace){$Trace.Transport='ResponseRead'}
        $reader=$reply.GetResponseStream()
        $used=0
        while($used -lt $buffer.Length){
            $pending=$reader.BeginRead($buffer,$used,$buffer.Length-$used,$null,$null)
            Wait-CafeManagedStarterEnrollmentIO $pending $timer $Trace
            $count=$reader.EndRead($pending)
            if($count -eq 0){break}
            $used+=$count
        }
        if($used -lt 1 -or $used -gt $script:EnrollmentTransportMaxReply -or $timer.ElapsedMilliseconds -ge $script:EnrollmentTransportBudget -or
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
                    # Only a failing exact managed enrollment endpoint is
                    # eligible. Diagnostics must never alter transport failure.
                    try{
                        if($Exchange.PSObject.Properties['EnrollmentDiagnosticPhase'] -and
                           [string]::Equals($Exchange.EnrollmentDiagnosticPhase,$Trace.Phase,[StringComparison]::Ordinal) -and
                           $e.Response.ResponseUri -and
                           [string]::Equals($e.Response.ResponseUri.AbsoluteUri,$Exchange.Endpoint.AbsoluteUri,[StringComparison]::Ordinal)){
                            $reason=Get-CafeStarterDiagnosticRejection $Exchange.EnrollmentDiagnosticPhase ([int]$e.Response.StatusCode) $e.Response.Headers
                            if($reason){$Trace.Reason=$reason}
                        }
                    }catch{}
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
function Invoke-CafeManagedStarterServeExchange([string]$Origin,[string]$Owner,[Security.SecureString]$Pairing,
    [scriptblock]$FreshPair,[scriptblock]$Send,[switch]$RetireUnclaimed,[hashtable]$Trace){
    if($null -eq $Trace){$Trace=@{}}
    $Trace.Phase='PairGate';$Trace.Reason='PairUnavailable';$Trace.Transport='NotStarted';$Trace.HttpClass='NotObserved'
    $body=$null;$reply=$null
    try{
        if(-not $Pairing -or -not $Pairing.IsReadOnly() -or $Pairing.Length -ne 43 -or -not (& $FreshPair)){return}
        $Trace.Phase='Endpoint';$Trace.Reason='OriginRejected'
        $legacy=$script:Legacy
        $allowed=& $legacy {param($x) Get-CafeStarterControlExchange Enroll $x} $Origin
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $requestFields=if($RetireUnclaimed){'{"nonce":"'+$nonce+'","intent":"retire-unclaimed"}'}else{'{"nonce":"'+$nonce+'"}'}
        $challenge=[pscustomobject]@{Endpoint=[uri]::new($allowed.Endpoint,'/device/starter/serve-check');
            Body=[Text.Encoding]::ASCII.GetBytes($requestFields)}
        if(-not $RetireUnclaimed){$challenge|Add-Member -NotePropertyName EnrollmentDiagnosticPhase -NotePropertyValue 'ChallengeTransport'}
        $Trace.Phase='ChallengeTransport';$Trace.Reason='TransportUnavailable'
        $body=& $Send $challenge $Pairing $Trace
        $Trace.Phase='ChallengeProof';$Trace.Reason='ReplyBoundsOrDeadline'
        if($body -isnot [byte[]] -or $body.Length -lt 1 -or $body.Length -gt 512 -or $timer.ElapsedMilliseconds -gt 4500){return}
        $Trace.Reason='InvalidProofShape'
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($body)
        $keys=@{nonce=1;origin=1;private_serve=1}
        if($RetireUnclaimed){$keys.intent=1}
        & $script:Core {param($s,$k) Assert-CafeManagedJsonKeys $s $k} $text $keys
        $proof=ConvertFrom-Json -InputObject $text
        $Trace.Reason='FreshPrivateProofRejected'
        if(-not $proof -or @($proof.PSObject.Properties).Count -ne $keys.Count -or $proof.origin -cne $Origin -or
           $proof.nonce -cne $nonce -or $proof.private_serve -isnot [bool] -or -not $proof.private_serve -or
           -not (& $FreshPair) -or $timer.ElapsedMilliseconds -gt 7000){return}
        if($RetireUnclaimed){
            if($proof.intent -cne 'retire-unclaimed'){return}
            $commit=[pscustomobject]@{Endpoint=[uri]::new($allowed.Endpoint,'/device/starter/retire-unclaimed');
                Body=[Text.Encoding]::ASCII.GetBytes(('{"confirm_retire_unclaimed":true,"private_nonce":"'+$nonce+'"}'))}
        }else{
            $commit=[pscustomobject]@{Endpoint=$allowed.Endpoint;Body=[Text.Encoding]::ASCII.GetBytes(('{"opt_in":true,"private_nonce":"'+$nonce+'"}'))}
        }
        if(-not $RetireUnclaimed){$commit|Add-Member -NotePropertyName EnrollmentDiagnosticPhase -NotePropertyValue 'CommitTransport'}
        $Trace.Phase='CommitTransport';$Trace.Reason='TransportUnavailable';$Trace.Transport='NotStarted';$Trace.HttpClass='NotObserved'
        $reply=& $Send $commit $Pairing $Trace
        $Trace.Phase='CommitReply';$Trace.Reason='CommitReplyUnconfirmed'
        if($reply -isnot [byte[]]){return}
        if($RetireUnclaimed){
            if($reply.Length -gt 32){return}
            $text=[Text.UTF8Encoding]::new($false,$true).GetString($reply)
            & $script:Core {param($s) Assert-CafeManagedJsonKeys $s @{retired=1}} $text
            $retired=ConvertFrom-Json -InputObject $text
            if($retired.retired -is [bool] -and $retired.retired){$Trace.Reason='Accepted';return @{Status='UnusedRegistrationRetired'}}
            return
        }
        $scoped=& $legacy {param($b) Read-CafeStarterControlReply Enroll $b} $reply
        if(-not $scoped){return}
        $Trace.Reason='Accepted';return @{Status='Enrolled';ScopedToken=$scoped}
    }catch{return}
    finally{
        if($body -is [byte[]]){[Array]::Clear($body,0,$body.Length)}
        if($reply -is [byte[]]){[Array]::Clear($reply,0,$reply.Length)}
    }
}

function Request-CafeManagedStarterEnrollmentByServe($Authority,[Security.SecureString]$Pairing,[scriptblock]$FreshPair,[switch]$RetireUnclaimed,[hashtable]$Trace){
    if($null -ne $Trace){$Trace.Phase='OwnerGate';$Trace.Reason='OwnerUnavailable';$Trace.Transport='NotStarted';$Trace.HttpClass='NotObserved'}
    $legacy=$script:Legacy
    if(-not (& $legacy {param($o) Test-CafeStarterControlLocalOwner $o} $Authority.Owner)){return}
    $send=Get-Command Send-CafeManagedStarterEnrollmentExchange -CommandType Function
    return Invoke-CafeManagedStarterServeExchange $Authority.Origin $Authority.Owner $Pairing $FreshPair $send -RetireUnclaimed:$RetireUnclaimed -Trace $Trace
}

function Invoke-CafeManagedStarterRetirementExchange([string]$Origin,[Security.SecureString]$Pairing,[Security.SecureString]$Scoped,
    [string]$Digest,[scriptblock]$FreshPair,[scriptblock]$Send){
    $requestBytes=$null;$reply=$null
    try{
        if(-not $Pairing -or -not $Pairing.IsReadOnly() -or $Pairing.Length -ne 43 -or
           -not $Scoped -or -not $Scoped.IsReadOnly() -or $Scoped.Length -ne 43 -or
           $Digest -cnotmatch '\A[a-f0-9]{64}\z' -or -not (& $FreshPair)){return}
        $legacy=$script:Legacy
        $allowed=& $legacy {param($x) Get-CafeStarterControlExchange Enroll $x} $Origin
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $makeBody={
            param($prefix)
            $ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($Scoped)
            try{
                $literal=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
                if($literal -cnotmatch '\A[A-Za-z0-9_-]{43}\z'){throw 'Invalid scoped credential.'}
                return ,[Text.Encoding]::ASCII.GetBytes($prefix+'","starter_token":"'+$literal+'"}')
            }finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr);$literal=$null}
        }.GetNewClosure()
        $requestBytes=& $makeBody ('{"nonce":"'+$nonce+'","intent":"retire-active","retirement_digest":"'+$Digest)
        $reply=& $Send ([pscustomobject]@{Endpoint=[uri]::new($allowed.Endpoint,'/device/starter/serve-check');Body=$requestBytes}) $Pairing
        [Array]::Clear($requestBytes,0,$requestBytes.Length);$requestBytes=$null
        if($reply -isnot [byte[]] -or $reply.Length -lt 1 -or $reply.Length -gt 512 -or $timer.ElapsedMilliseconds -gt 4500){return}
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($reply)
        & $script:Core {param($s) Assert-CafeManagedJsonKeys $s @{nonce=1;origin=1;private_serve=1;intent=1}} $text
        $proof=ConvertFrom-Json -InputObject $text
        if(-not $proof -or @($proof.PSObject.Properties).Count -ne 4 -or $proof.origin -cne $Origin -or $proof.nonce -cne $nonce -or
           $proof.intent -cne 'retire-active' -or $proof.private_serve -isnot [bool] -or -not $proof.private_serve -or
           -not (& $FreshPair) -or $timer.ElapsedMilliseconds -gt 7000){return}
        [Array]::Clear($reply,0,$reply.Length);$reply=$null
        $requestBytes=& $makeBody ('{"confirm_retire_active":true,"private_nonce":"'+$nonce+'","retirement_digest":"'+$Digest)
        $reply=& $Send ([pscustomobject]@{Endpoint=[uri]::new($allowed.Endpoint,'/device/starter/retire-active');Body=$requestBytes}) $Pairing
        if($reply -isnot [byte[]] -or $reply.Length -lt 1 -or $reply.Length -gt 80){return}
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($reply)
        & $script:Core {param($s) Assert-CafeManagedJsonKeys $s @{retired=1;already_retired=1}} $text
        $result=ConvertFrom-Json -InputObject $text
        if(@($result.PSObject.Properties).Count -eq 2 -and $result.retired -is [bool] -and $result.retired -and $result.already_retired -is [bool] -and (& $FreshPair)){
            return 'Acknowledged'
        }
    }catch{return}
    finally{
        if($requestBytes -is [byte[]]){[Array]::Clear($requestBytes,0,$requestBytes.Length)}
        if($reply -is [byte[]]){[Array]::Clear($reply,0,$reply.Length)}
    }
}

function Request-CafeManagedStarterActiveRetirementByServe($Authority,[Security.SecureString]$Pairing,[Security.SecureString]$Scoped,[string]$Digest,[scriptblock]$FreshPair){
    if(-not (& $script:Legacy {param($o) Test-CafeStarterControlLocalOwner $o} $Authority.Owner)){return}
    $send=& $script:Legacy {Get-Command Send-CafeStarterControlExchange}
    return Invoke-CafeManagedStarterRetirementExchange $Authority.Origin $Pairing $Scoped $Digest $FreshPair $send
}

Export-ModuleMember -Function @()
