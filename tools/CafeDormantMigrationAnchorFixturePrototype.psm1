#Requires -Version 5.1
# DISARMED synthetic qualification only. No file/task/network/owner admission.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
$script:protected=Import-Module (Join-Path $PSScriptRoot 'CafeDormantMigrationProtectedFixturePrototype.psm1') -PassThru -Force
$script:ids=@('controller','boot','signin','selection','pending','accepted')
function Same($a,$b){return ($a -is [string] -and $b -is [string] -and [string]::Equals($a,$b,[StringComparison]::Ordinal))}
function Sha([byte[]]$bytes){$h=[Security.Cryptography.SHA256]::Create();try{return ([BitConverter]::ToString($h.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
function IsSha($x){return ($x -is [string] -and $x -cmatch '\A[0-9a-f]{64}\z')}
function ExactKeys($x,[string[]]$keys){
    if($x -isnot [Collections.IDictionary] -or $x.Count -ne $keys.Count){return $false}
    foreach($key in $keys){if(@($x.Keys|Where-Object {Same $_ $key}).Count -ne 1){return $false}}
    return $true
}
function AnchorHeader($binding){
    # Reuse exact synthetic identity schema; separate DPAPI entropy domain.
    return ('SyntheticDormantAdmissionAnchor|1'+"`n"+(& $script:protected {param($b) Get-BindingText $b} $binding))
}
function AnchorText($binding,[string]$phase,[string]$marker,[string]$journal){
    if(-not (IsSha $marker) -or -not (IsSha $journal)){throw 'Invalid synthetic witness.'}
    $sequence=switch -CaseSensitive ($phase){'Prepared'{1};'Committed'{2};'Restored'{2};default{throw 'Invalid synthetic phase.'}}
    return ((AnchorHeader $binding)+"`nSequence|"+$sequence+"`nPhase|"+$phase+"`nMarkerSHA256|"+$marker+"`nJournalSHA256|"+$journal)
}
function SealAnchor($binding,[string]$text){
    $plain=[Text.Encoding]::ASCII.GetBytes($text);$entropy=[Text.Encoding]::ASCII.GetBytes(('SyntheticDormantAdmissionAnchorEntropy|1'+"`n"+(AnchorHeader $binding)))
    try{return ,[Security.Cryptography.ProtectedData]::Protect($plain,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}finally{[Array]::Clear($plain,0,$plain.Length);[Array]::Clear($entropy,0,$entropy.Length)}
}
function OpenAnchor($binding,[byte[]]$bytes){
    $entropy=[Text.Encoding]::ASCII.GetBytes(('SyntheticDormantAdmissionAnchorEntropy|1'+"`n"+(AnchorHeader $binding)));$plain=$null
    try{$plain=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser);if(-not $plain -or $plain.Length -gt 2048 -or @($plain|Where-Object {$_ -gt 127}).Count){throw 'Invalid synthetic anchor plaintext.'};return [Text.Encoding]::ASCII.GetString($plain)}finally{[Array]::Clear($entropy,0,$entropy.Length);if($plain){[Array]::Clear($plain,0,$plain.Length)}}
}
function New-CafeDormantFixtureAdmissionAnchor($binding,$envelope,[string]$expectedMarker){
    $refused=@{Status='Refused'}
    try{
        $verified=Read-CafeDormantProtectedFixture $binding $envelope $expectedMarker
        if($verified.Status -cne 'SyntheticProtectedInventoryVerified'){return $refused}
        $bytes=SealAnchor $binding (AnchorText $binding Prepared $expectedMarker (Sha $envelope.Journal))
        # Caller must independently hold this digest; deriving it from future
        # bytes observed beside the target receipts is deliberately not safe.
        return @{Status='SyntheticAnchorPrepared';Bytes=$bytes;Digest=(Sha $bytes)}
    }catch{return $refused}
}
function Read-CafeDormantFixtureAdmissionAnchor($binding,$envelope,$anchor,[string]$expectedAnchor,[string]$expectedMarker){
    $refused=@{Status='Refused'}
    try{
        if($anchor -isnot [byte[]] -or $anchor.Length -lt 1 -or $anchor.Length -gt 4096 -or -not (IsSha $expectedAnchor) -or -not (Same (Sha $anchor) $expectedAnchor)){return $refused}
        $verified=Read-CafeDormantProtectedFixture $binding $envelope $expectedMarker
        if($verified.Status -cne 'SyntheticProtectedInventoryVerified'){return $refused}
        $text=OpenAnchor $binding $anchor
        foreach($phase in @('Prepared','Committed','Restored')){
            if(Same $text (AnchorText $binding $phase $expectedMarker (Sha $envelope.Journal))){return @{Status='SyntheticAnchorVerified';Phase=$phase}}
        }
        return $refused
    }catch{return $refused}
}
function Complete-CafeDormantFixtureAdmissionAnchor($binding,$envelope,$anchor,[string]$expectedAnchor,[string]$expectedMarker,$observation,[string]$terminal){
    $refused=@{Status='Refused'}
    try{
        if(-not ((Same $terminal 'Committed') -or (Same $terminal 'Restored')) -or -not (ExactKeys $observation $script:ids)){return $refused}
        $current=Read-CafeDormantFixtureAdmissionAnchor $binding $envelope $anchor $expectedAnchor $expectedMarker
        if($current.Status -cne 'SyntheticAnchorVerified' -or $current.Phase -cne 'Prepared'){return $refused}
        $verified=Read-CafeDormantProtectedFixture $binding $envelope $expectedMarker
        if($verified.Status -cne 'SyntheticProtectedInventoryVerified'){return $refused}
        $selected=if($terminal -ceq 'Committed'){$verified.New}else{$verified.Old}
        foreach($id in $script:ids){if(-not (IsSha $observation[$id]) -or -not (Same $observation[$id] (Sha $selected[$id]))){return $refused}}
        $bytes=SealAnchor $binding (AnchorText $binding $terminal $expectedMarker (Sha $envelope.Journal))
        return @{Status='SyntheticTerminalPrepared';Bytes=$bytes;Digest=(Sha $bytes);ExpectedPreviousDigest=$expectedAnchor}
    }catch{return $refused}
}
Export-ModuleMember -Function New-CafeDormantFixtureAdmissionAnchor,Read-CafeDormantFixtureAdmissionAnchor,Complete-CafeDormantFixtureAdmissionAnchor
