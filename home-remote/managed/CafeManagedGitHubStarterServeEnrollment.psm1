#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Legacy=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStartBrokerEnrollment.psm1') -PassThru -DisableNameChecking
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking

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
    $send=& $legacy {Get-Command Send-CafeStarterControlExchange}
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
