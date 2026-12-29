#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf=[Text.UTF8Encoding]::new($false,$true)
$script:Disabled='{"schema":1,"status":"DisabledPendingIndependentAdmission"}'
function Get-DurableRouteDigest([byte[]]$Bytes){$h=[Security.Cryptography.SHA256]::Create();try{return [BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
function Get-DurableRoutePolicy([string]$Text){
    if($Text -ceq $script:Disabled){return $null}
    if($Text.Length -gt 1024 -or $Text.Contains("'")){throw 'Exact reviewed holder policy required.'}
    $p=ConvertFrom-Json -InputObject $Text
    if($p -isnot [pscustomobject] -or ($p.PSObject.Properties.Name -join ',') -cne 'schema,status,holderSha256,holderBytes,holderSource,proofSha256,proofBytes' -or
       $p.schema -isnot [int] -or $p.schema -ne 1 -or $p.status -cne 'IndependentHolderAdmitted' -or
       $p.holderSha256 -isnot [string] -or $p.holderSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
       $p.proofSha256 -isnot [string] -or $p.proofSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
       $p.holderSource -isnot [string] -or $p.holderSource -cnotmatch '\A[a-f0-9]{40}\z' -or
       $p.holderBytes -isnot [int] -or $p.holderBytes -lt 1 -or $p.holderBytes -gt 256KB -or
       $p.proofBytes -isnot [int] -or $p.proofBytes -lt 1 -or $p.proofBytes -gt 4MB -or
       (ConvertTo-Json -InputObject $p -Compress) -cne $Text){throw 'Closed reviewed durable holder policy differs.'}
    return $p
}
function Add-DurableRouteBlock([string]$Text,[string]$Newline,[string]$Helper){
    $anchor='# BEGIN SHARED CONTROL CENTER HOST'+$Newline+'function Open-CafePinnedControlCenter($Actions){'+$Newline
    if([regex]::Matches($Text,[regex]::Escape($anchor)).Count -ne 1 -or $Text.Contains('CAFE_ATTESTED_DURABLE_CENTER_ROUTE_V1')){throw 'Exact mirrored Center source anchor differs.'}
    $block='# CAFE_ATTESTED_DURABLE_CENTER_ROUTE_V1'+$Newline+$Helper+$Newline+'# END_CAFE_ATTESTED_DURABLE_CENTER_ROUTE_V1'+$Newline
    return $Text.Replace($anchor,($block+$anchor+'if(Open-CafeCenterDurableStatusHolderReview){return}'+$Newline))
}
function Add-CafeCenterDurableRouteTransformationReview([byte[]]$Bat,[byte[]]$Agent,[string]$PolicyJson,[string]$Template){
    # Build inputs, never local owner state. Attested Home composition binds
    # the reviewed public artifact policy; the actual runtime separately
    # requires an exact existing inert admission shortcut. Disabled is no-op.
    $policy=Get-DurableRoutePolicy $PolicyJson
    if(-not $policy){return [pscustomobject]@{Bat=$Bat;Agent=$Agent;Applied=$false}}
    if($Template.Length -gt 24KB -or [regex]::Matches($Template,'__ADMITTED_HOLDER_POLICY_JSON__').Count -ne 1 -or -not $Template.Contains('function Open-CafeCenterDurableStatusHolderReview')){throw 'Exact reviewed route template required.'}
    $helper=$Template.TrimEnd([char]13,[char]10).Replace('__ADMITTED_HOLDER_POLICY_JSON__',$PolicyJson)
    $nl="`r`n";$oldBat=$script:Utf.GetString($Bat);$oldAgent=$script:Utf.GetString($Agent)
    if($oldBat -match '(?<!\r)\n|\r(?!\n)' -or $oldAgent.Contains("`r")){throw 'Expected exact raw CRLF BAT and LF Agent.'}
    # Source mirror must remain identical before/after insertion.
    $pat='(?ms)^# BEGIN SHARED CONTROL CENTER HOST\r?\n.*?^# END SHARED CONTROL CENTER HOST\r?$'
    $b=[regex]::Matches($oldBat,$pat);$a=[regex]::Matches($oldAgent,$pat)
    if($a.Count -ne 1 -or $b.Count -ne 1 -or ($b[0].Value.Replace("`r`n","`n").TrimEnd([char]13)) -cne $a[0].Value){throw 'Raw shared Center source mismatch.'}
    $newAgent=Add-DurableRouteBlock $oldAgent "`n" ($helper -replace '\r?\n',"`n")
    $agentBytes=$script:Utf.GetBytes($newAgent)
    $oldHash=Get-DurableRouteDigest $Agent;$newHash=Get-DurableRouteDigest $agentBytes
    $oldPin='function Get-CafeHomeRemotePackageHash {'+$nl+"    return '$oldHash'"+$nl+'}'+$nl
    $newPin='function Get-CafeHomeRemotePackageHash {'+$nl+"    return '$newHash'"+$nl+'}'+$nl
    if([regex]::Matches($oldBat,[regex]::Escape($oldPin)).Count -ne 1){throw 'Exact raw Agent hash pin differs.'}
    $newBat=Add-DurableRouteBlock ($oldBat.Replace($oldPin,$newPin)) $nl ($helper -replace '\r?\n',$nl)
    $batBytes=$script:Utf.GetBytes($newBat)
    if($batBytes.Length -gt 4MB -or $agentBytes.Length -gt 2MB){throw 'Managed Home route exceeds package bounds.'}
    $marker='# POWERSHELL_GUI'+$nl;$offset=$newBat.IndexOf($marker,[StringComparison]::Ordinal)
    if($offset -lt 0){throw 'Exact managed payload marker unavailable.'}
    foreach($text in @($newBat.Substring($offset+$marker.Length),$newAgent)){
        $tok=$null;$err=$null;[void][Management.Automation.Language.Parser]::ParseInput($text,[ref]$tok,[ref]$err)
        if($err.Count){throw 'Managed durable route source does not parse.'}
    }
    return [pscustomobject]@{Bat=$batBytes;Agent=$agentBytes;Applied=$true}
}
function Test-CafeCenterDurableRouteRoundTripReview([byte[]]$RawBat,[byte[]]$RawAgent,[byte[]]$BuiltBat,[byte[]]$BuiltAgent,[string]$PolicyJson,[string]$Template){
    # Compare exact regenerated bytes, never broadly strip arbitrary launcher
    # text. A changed hook, helper, legacy fallback, pin or unrelated source
    # refuses. This is a fixture comparison, not an admission or an install.
    $expected=Add-CafeCenterDurableRouteTransformationReview $RawBat $RawAgent $PolicyJson $Template
    return ($expected.Bat.Length -eq $BuiltBat.Length -and $expected.Agent.Length -eq $BuiltAgent.Length -and
        (Get-DurableRouteDigest $expected.Bat) -ceq (Get-DurableRouteDigest $BuiltBat) -and (Get-DurableRouteDigest $expected.Agent) -ceq (Get-DurableRouteDigest $BuiltAgent))
}
Export-ModuleMember -Function Add-CafeCenterDurableRouteTransformationReview,Test-CafeCenterDurableRouteRoundTripReview
