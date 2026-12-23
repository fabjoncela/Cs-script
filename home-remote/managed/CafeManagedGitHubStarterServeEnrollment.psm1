#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Legacy=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStartBrokerEnrollment.psm1') -PassThru -DisableNameChecking
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking

function Invoke-CafeManagedStarterServeExchange([string]$Origin,[string]$Owner,[Security.SecureString]$Pairing,
    [scriptblock]$FreshPair,[scriptblock]$Send,[switch]$RetireUnclaimed){
    $body=$null;$reply=$null
    try{
        if(-not $Pairing -or -not $Pairing.IsReadOnly() -or $Pairing.Length -ne 43 -or -not (& $FreshPair)){return}
        $legacy=$script:Legacy
        $allowed=& $legacy {param($x) Get-CafeStarterControlExchange Enroll $x} $Origin
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $requestFields=if($RetireUnclaimed){'{"nonce":"'+$nonce+'","intent":"retire-unclaimed"}'}else{'{"nonce":"'+$nonce+'"}'}
        $challenge=[pscustomobject]@{Endpoint=[uri]::new($allowed.Endpoint,'/device/starter/serve-check');
            Body=[Text.Encoding]::ASCII.GetBytes($requestFields)}
        $body=& $Send $challenge $Pairing
        if($body -isnot [byte[]] -or $body.Length -lt 1 -or $body.Length -gt 512 -or $timer.ElapsedMilliseconds -gt 4500){return}
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($body)
        $keys=@{nonce=1;origin=1;private_serve=1}
        if($RetireUnclaimed){$keys.intent=1}
        & $script:Core {param($s,$k) Assert-CafeManagedJsonKeys $s $k} $text $keys
        $proof=ConvertFrom-Json -InputObject $text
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
        $reply=& $Send $commit $Pairing
        if($reply -isnot [byte[]]){return}
        if($RetireUnclaimed){
            if($reply.Length -gt 32){return}
            $text=[Text.UTF8Encoding]::new($false,$true).GetString($reply)
            & $script:Core {param($s) Assert-CafeManagedJsonKeys $s @{retired=1}} $text
            $retired=ConvertFrom-Json -InputObject $text
            if($retired.retired -is [bool] -and $retired.retired){return @{Status='UnusedRegistrationRetired'}}
            return
        }
        $scoped=& $legacy {param($b) Read-CafeStarterControlReply Enroll $b} $reply
        if(-not $scoped){return}
        return @{Status='Enrolled';ScopedToken=$scoped}
    }catch{return}
    finally{
        if($body -is [byte[]]){[Array]::Clear($body,0,$body.Length)}
        if($reply -is [byte[]]){[Array]::Clear($reply,0,$reply.Length)}
    }
}

function Request-CafeManagedStarterEnrollmentByServe($Authority,[Security.SecureString]$Pairing,[scriptblock]$FreshPair,[switch]$RetireUnclaimed){
    $legacy=$script:Legacy
    if(-not (& $legacy {param($o) Test-CafeStarterControlLocalOwner $o} $Authority.Owner)){return}
    $send=& $legacy {Get-Command Send-CafeStarterControlExchange}
    return Invoke-CafeManagedStarterServeExchange $Authority.Origin $Authority.Owner $Pairing $FreshPair $send -RetireUnclaimed:$RetireUnclaimed
}
Export-ModuleMember -Function @()
