#Requires -Version 5.1
# Review-only single iteration. No installed loop, task, startup or real integration.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$managed=Join-Path $PSScriptRoot '..\managed'
$script:Core=Import-Module (Join-Path $managed 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$script:Provision=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$null=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerContract.psm1') -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security

function Test-CafeStarterRuntimeFields($Object,[string[]]$Names){
    if($Object -isnot [pscustomobject] -or @($Object.PSObject.Properties.Name).Count -ne $Names.Count){return $false}
    foreach($n in $Names){if($n -cnotin $Object.PSObject.Properties.Name){return $false}}
    return $true
}
function ConvertTo-CafeStarterOrigin([string]$Origin){
    # Identity and the private/non-Funnel setup must be independently approved
    # by the local installer. The .ts.net suffix alone does not prove privacy.
    if($Origin -cnotmatch '\Ahttps://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.ts\.net(?::[1-9][0-9]{0,4})?\z'){
        throw 'Expected the canonical approved private Serve origin.'
    }
    $uri=[uri]$Origin
    if(-not $uri.IsAbsoluteUri -or $uri.Scheme -cne 'https' -or $uri.UserInfo -or $uri.Query -or $uri.Fragment -or
       $uri.AbsolutePath -cne '/' -or $uri.GetLeftPart([UriPartial]::Authority) -cne $Origin){
        throw 'Unexpected starter origin.'
    }
    return $uri
}
function Get-CafeStarterEntropy([string]$Origin,[string]$PairTag,[string]$OwnerSid){
    return ,$script:Utf8.GetBytes('CafeHomeStarterCredential.1|'+$Origin+'|'+$PairTag+'|'+$OwnerSid)
}
function Open-CafeStarterScopedCredential([string]$Root,[string]$ApprovedOrigin,[string]$CurrentPairTag,[string]$WindowsOwnerSid){
    # Trusted local parameters only, never derived from HTTP response fields.
    $null=ConvertTo-CafeStarterOrigin $ApprovedOrigin
    if($CurrentPairTag -cnotmatch '\A[a-f0-9]{64}\z' -or $WindowsOwnerSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       [IO.Path]::GetFileName($Root) -cne 'StartBroker'){throw 'Unexpected local starter credential binding.'}
    $raw=& $script:Provision {param($r) return ,(Read-Artifact (Join-Path $r 'starter-scoped.json') 4096)} $Root
    $text=$script:Utf8.GetString($raw)
    if(-not $text.TrimStart().StartsWith('{')){throw 'Expected a local starter credential object.'}
    & $script:Core {param($t) Assert-CafeManagedJsonKeys $t @{schema=1;scope=1;origin=1;pairTag=1;ownerSid=1;protectedToken=1}} $text
    $data=$text|ConvertFrom-Json
    if(-not (Test-CafeStarterRuntimeFields $data @('schema','scope','origin','pairTag','ownerSid','protectedToken')) -or
       $data.schema -isnot [int] -or $data.schema -ne 1 -or $data.scope -isnot [string] -or $data.scope -cne 'CafeHomeStarterCredential' -or
       $data.origin -isnot [string] -or $data.origin -cne $ApprovedOrigin -or $data.pairTag -isnot [string] -or
       $data.pairTag -cne $CurrentPairTag -or $data.ownerSid -isnot [string] -or $data.ownerSid -cne $WindowsOwnerSid -or
       $data.protectedToken -isnot [string] -or $data.protectedToken -cnotmatch '\A[A-Za-z0-9+/]+={0,2}\z'){
        throw 'Local scoped credential does not bind the current pairing, user and origin.'
    }
    $protected=[Convert]::FromBase64String($data.protectedToken)
    if($protected.Length -gt 2048 -or [Convert]::ToBase64String($protected) -cne $data.protectedToken){throw 'Invalid fixed starter credential.'}
    $bytes=[Security.Cryptography.ProtectedData]::Unprotect($protected,(Get-CafeStarterEntropy $ApprovedOrigin $CurrentPairTag $WindowsOwnerSid),
        [Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        if($bytes.Length -ne 43){throw 'Starter credential has invalid length.'}
        $secure=[Security.SecureString]::new()
        $complete=$false
        try{
            foreach($b in $bytes){
                if(-not (($b -ge 65 -and $b -le 90) -or ($b -ge 97 -and $b -le 122) -or ($b -ge 48 -and $b -le 57) -or $b -in @(45,95))){
                    throw 'Starter credential is not an opaque URL-safe token.'
                }
                $secure.AppendChar([char]$b)
            }
            $secure.MakeReadOnly()
            $complete=$true
            return $secure
        }finally{if(-not $complete){$secure.Dispose()}}
    }finally{[Array]::Clear($bytes,0,$bytes.Length)}
}

function Receive-CafeStarterPollJson([string]$Text){
    if(-not $Text.TrimStart().StartsWith('{')){throw 'Expected the exact starter poll object.'}
    & $script:Core {param($t) Assert-CafeManagedJsonKeys $t @{start=1}} $Text
    $reply=$Text|ConvertFrom-Json
    if(-not (Test-CafeStarterRuntimeFields $reply @('start')) -or ($null -ne $reply.start -and
       ($reply.start -isnot [string] -or $reply.start -cnotmatch '\A[A-Za-z0-9_-]{43}\z'))){
        throw 'Unexpected starter response.'
    }
    return $reply
}

function Send-CafeStarterPoll([string]$ApprovedOrigin,[Security.SecureString]$ScopedToken,[bool]$Ready,[string]$VerifiedVersion=''){
    $uri=ConvertTo-CafeStarterOrigin $ApprovedOrigin
    $request=[Net.HttpWebRequest][Net.WebRequest]::Create([uri]::new($uri,'/device/starter/poll'))
    $request.Method='POST'
    $request.AllowAutoRedirect=$false
    $request.UseDefaultCredentials=$false
    $request.Proxy=$null
    $request.KeepAlive=$false
    $request.AllowWriteStreamBuffering=$false
    $request.Timeout=3500
    $request.ReadWriteTimeout=3500
    $request.ContentType='application/json'
    $body=$script:Utf8.GetBytes($(if($Ready){'{"ready":true}'}else{'{"ready":false}'}))
    $request.ContentLength=$body.Length
    $literal=[IntPtr]::Zero
    $reply=$null
    $deadline=[Diagnostics.Stopwatch]::StartNew()
    try{
        $literal=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($ScopedToken)
        $bearer=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($literal)
        if($bearer -cnotmatch '\A[A-Za-z0-9_-]{43}\z'){throw 'Unexpected scoped token.'}
        $request.Headers['Authorization']='Bearer '+$bearer
        if($VerifiedVersion -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){
            $request.Headers['X-Cafe-Starter-Version']=$VerifiedVersion
        }
        $writer=$request.GetRequestStream()
        try{$writer.Write($body,0,$body.Length)}finally{$writer.Dispose()}
        $reply=[Net.HttpWebResponse]$request.GetResponse()
        if([int]$reply.StatusCode -ne 200 -or $reply.ContentLength -gt 512 -or $reply.ContentType -notmatch '\Aapplication/json(?:\s*;|\z)'){
            throw 'Starter poll failed.'
        }
        $reader=$reply.GetResponseStream()
        try{
            $buffer=[byte[]]::new(513)
            $used=0
            while($used -lt $buffer.Length){
                if($deadline.ElapsedMilliseconds -ge 4500){throw 'Starter poll deadline expired.'}
                $count=$reader.Read($buffer,$used,$buffer.Length-$used)
                if($count -eq 0){break}
                $used+=$count
            }
            if($deadline.ElapsedMilliseconds -ge 4500 -or $used -lt 1 -or $used -gt 512){throw 'Invalid starter response length.'}
            return (Receive-CafeStarterPollJson $script:Utf8.GetString($buffer,0,$used))
        }finally{$reader.Dispose()}
    }catch{throw 'Starter poll unavailable.'}
    finally{
        if($reply){$reply.Dispose()}
        if($literal -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($literal)}
        $bearer=$null
        $request.Abort()
    }
}

function Add-CafeStarterConsumeReceipt([string]$Root,[string]$RequestId){
    if([IO.Path]::GetFileName($Root) -cne 'StartBroker' -or $RequestId -cnotmatch '\A[A-Za-z0-9_-]{43}\z'){return 'Unavailable'}
    $handle=$null
    try{
        $ledger=& $script:Provision {param($r) Resolve-Artifact (Join-Path $r 'UsedRequests') $true} $Root
        $digest=& $script:Core {param($b) Get-CafeManagedSHA $b} ($script:Utf8.GetBytes($RequestId))
        $name=Join-Path $ledger ($digest+'.used')
        if([IO.File]::Exists($name)){return 'Duplicate'}
        # CreateNew is the consume decision. If power goes away before the
        # receipt body is flushed, an existing empty file remains consumed.
        if(@([IO.Directory]::EnumerateFiles($ledger,'*.used')|Select-Object -First 4096).Count -ge 4096){return 'Unavailable'}
        try{$handle=[IO.FileStream]::new($name,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)}
        catch [IO.IOException]{
            if(($_.Exception.HResult -band 65535) -in @(80,183)){return 'Duplicate'}
            return 'Unavailable'
        }
        $receipt=$script:Utf8.GetBytes('consumed')
        $handle.Write($receipt,0,$receipt.Length)
        $handle.Flush($true)
        return 'Recorded'
    }catch{return 'Unavailable'}
    finally{if($handle){$handle.Dispose()}}
}

function Read-CafeStarterIterationProbe([scriptblock]$Probe,[string]$ExpectedPairTag){
    $p=& $Probe
    if(-not (Test-CafeStarterRuntimeFields $p @('pairTag','epoch','localHomeAllowed','eligibleWindowsSession','workerState','noCS2OrJob','exactSignedLocalStart')) -or
       $p.pairTag -isnot [string] -or $p.pairTag -cne $ExpectedPairTag -or
       $p.epoch -isnot [string] -or $p.epoch -cnotmatch '\A[a-f0-9]{32}\z' -or
       $p.workerState -isnot [string]){throw 'Unverified current starter state.'}
    foreach($field in @('localHomeAllowed','eligibleWindowsSession','noCS2OrJob','exactSignedLocalStart')){
        if($p.$field -isnot [bool]){throw 'Unverified current starter state.'}
    }
    return $p
}
function Test-CafeStarterIterationReady($P){
    return ($P.localHomeAllowed -and $P.eligibleWindowsSession -and $P.workerState -ceq 'StoppedVerified' -and
        $P.noCS2OrJob -and $P.exactSignedLocalStart)
}

function Invoke-CafeStarterIteration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ApprovedPrivateOrigin,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedPairTag,
        [Parameter(Mandatory)][Security.SecureString]$ScopedToken,
        [Parameter(Mandatory)][hashtable]$LocalState,
        [Parameter(Mandatory)][scriptblock]$Probe,
        [Parameter(Mandatory)][scriptblock]$Transport,
        [Parameter(Mandatory)][scriptblock]$Consume,
        [Parameter(Mandatory)][scriptblock]$StartFixedVerifiedAgent
    )
    try{
        $null=ConvertTo-CafeStarterOrigin $ApprovedPrivateOrigin
        $before=Read-CafeStarterIterationProbe $Probe $ExpectedPairTag
        if(-not $before.localHomeAllowed){$LocalState.Remove('BarrierEpoch');return 'DisabledLocally'}
        $barrier=($LocalState['BarrierEpoch'] -cne $before.epoch)
        # Mark a changed local lifecycle epoch not ready once. A successful
        # empty ready:false poll clears stale pre-Quit leases on the server.
        $ready=(-not $barrier -and (Test-CafeStarterIterationReady $before))
        $watch=[Diagnostics.Stopwatch]::StartNew()
        $reply=& $Transport $ApprovedPrivateOrigin $ScopedToken $ready
        if(-not (Test-CafeStarterRuntimeFields $reply @('start'))){return 'InvalidReply'}
        if($barrier){
            if($null -ne $reply.start){return 'BarrierUnconfirmed'}
            $LocalState['BarrierEpoch']=$before.epoch
            return 'BarrierConfirmed'
        }
        if(-not $ready){if($null -eq $reply.start){return 'NotReady'};return 'OfferWhileBlocked'}
        $current=Read-CafeStarterIterationProbe $Probe $ExpectedPairTag
        if($current.epoch -cne $before.epoch){$LocalState.Remove('BarrierEpoch');return 'EpochChanged'}
        $facts=[pscustomobject]@{separateStartCredentialVerified=$true;starterCredentialMatchesCurrentPairing=$true
            localHomeAllowed=$current.localHomeAllowed;eligibleWindowsSession=$current.eligibleWindowsSession
            workerState=$current.workerState;noCS2OrJob=$current.noCS2OrJob;exactSignedLocalStart=$current.exactSignedLocalStart
            requestAlreadyRecorded=$false;responseAgeMs=$watch.ElapsedMilliseconds}
        $decision=Test-CafeBrokerPreviewOffer $reply $facts
        if($decision -cne 'EligibleForAtomicRecord'){return $decision}
        $record=& $Consume $reply.start
        if($record -isnot [string]){return 'ConsumeUnavailable'}
        if($record -ceq 'Duplicate'){return 'DuplicateDoNotLaunch'}
        if($record -cne 'Recorded'){return 'ConsumeUnavailable'}
        try{$last=Read-CafeStarterIterationProbe $Probe $ExpectedPairTag}
        catch{return 'ConsumedNoLaunch'}
        if($last.epoch -cne $before.epoch){$LocalState.Remove('BarrierEpoch');return 'ConsumedNoLaunch'}
        if($watch.ElapsedMilliseconds -gt 5000 -or -not (Test-CafeStarterIterationReady $last)){return 'ConsumedNoLaunch'}
        # Zero remote arguments. Trusted launcher must itself hold the local
        # launch/same-session fence and revalidate the fixed signed app.
        try{$started=& $StartFixedVerifiedAgent}
        catch{return 'ConsumedOutcomeUnknown'}
        if($started -isnot [bool] -or -not $started){return 'ConsumedOutcomeUnknown'}
        return 'LaunchRequestedAwaitAgent'
    }catch{return 'Unavailable'}
}
Export-ModuleMember -Function Invoke-CafeStarterIteration
