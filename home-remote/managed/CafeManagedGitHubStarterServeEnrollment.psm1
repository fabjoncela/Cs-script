#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Legacy=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStartBrokerEnrollment.psm1') -PassThru -DisableNameChecking
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking

function Invoke-CafeManagedStarterServeExchange([string]$Origin,[string]$Owner,[Security.SecureString]$Pairing,
    [scriptblock]$FreshPair,[scriptblock]$Send){
    $body=$null;$reply=$null
    try{
        if(-not $Pairing -or -not $Pairing.IsReadOnly() -or $Pairing.Length -ne 43 -or -not (& $FreshPair)){return}
        $legacy=$script:Legacy
        $allowed=& $legacy {param($x) Get-CafeStarterControlExchange Enroll $x} $Origin
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $challenge=[pscustomobject]@{Endpoint=[uri]::new($allowed.Endpoint,'/device/starter/serve-check');
            Body=[Text.Encoding]::ASCII.GetBytes(('{"nonce":"'+$nonce+'"}'))}
        $body=& $Send $challenge $Pairing
        if($body -isnot [byte[]] -or $body.Length -lt 1 -or $body.Length -gt 512 -or $timer.ElapsedMilliseconds -gt 4500){return}
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($body)
        & $script:Core {param($s) Assert-CafeManagedJsonKeys $s @{nonce=1;origin=1;private_serve=1}} $text
        $proof=ConvertFrom-Json -InputObject $text
        if(-not $proof -or @($proof.PSObject.Properties).Count -ne 3 -or $proof.origin -cne $Origin -or
           $proof.nonce -cne $nonce -or $proof.private_serve -isnot [bool] -or -not $proof.private_serve -or
           -not (& $FreshPair) -or $timer.ElapsedMilliseconds -gt 7000){return}
        $commit=[pscustomobject]@{Endpoint=$allowed.Endpoint;Body=[Text.Encoding]::ASCII.GetBytes(('{"opt_in":true,"private_nonce":"'+$nonce+'"}'))}
        $reply=& $Send $commit $Pairing
        if($reply -isnot [byte[]]){return}
        $scoped=& $legacy {param($b) Read-CafeStarterControlReply Enroll $b} $reply
        if(-not $scoped){return}
        return @{Status='Enrolled';ScopedToken=$scoped}
    }catch{return}
    finally{
        if($body -is [byte[]]){[Array]::Clear($body,0,$body.Length)}
        if($reply -is [byte[]]){[Array]::Clear($reply,0,$reply.Length)}
    }
}

function Request-CafeManagedStarterEnrollmentByServe($Authority,[Security.SecureString]$Pairing,[scriptblock]$FreshPair){
    $legacy=$script:Legacy
    if(-not (& $legacy {param($o) Test-CafeStarterControlLocalOwner $o} $Authority.Owner)){return}
    $send=& $legacy {Get-Command Send-CafeStarterControlExchange}
    return Invoke-CafeManagedStarterServeExchange $Authority.Origin $Authority.Owner $Pairing $FreshPair $send
}
Export-ModuleMember -Function @()
