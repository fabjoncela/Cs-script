#Requires -Version 5.1
# Disarmed synthetic journal serialization fixture, not a production parser.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
$script:Ids=@('controller','boot','signin','selection','pending','accepted')
$script:BindingKeys=@('root','owner','pair','route','previous','next','transaction')
function Exact($A,$B){return ($A -is [string] -and $B -is [string] -and [string]::Equals($A,$B,[StringComparison]::Ordinal))}
function Keys($Value,[string[]]$Names){
    if($Value -isnot [Collections.IDictionary] -or $Value.Count -ne $Names.Count){return $false}
    foreach($n in $Names){if(@($Value.Keys|Where-Object {Exact $_ $n}).Count -ne 1){return $false}}
    return $true
}
function SHA([byte[]]$Bytes){
    $h=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($h.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
}
function Get-BindingText($Binding){
    if(-not (Keys $Binding $script:BindingKeys)){throw 'Invalid synthetic binding.'}
    foreach($k in @('root','transaction')){if($Binding[$k] -isnot [string] -or $Binding[$k] -cnotmatch '\A[0-9a-f]{32}\z'){throw 'Invalid synthetic binding.'}}
    if($Binding.owner -isnot [string] -or $Binding.owner -cnotmatch '\AFixtureOwner-[0-9a-f]{32}\z'){throw 'Invalid synthetic binding.'}
    foreach($k in @('pair','route','previous','next')){if($Binding[$k] -isnot [string] -or $Binding[$k] -cnotmatch '\A[0-9a-f]{64}\z'){throw 'Invalid synthetic binding.'}}
    if(Exact $Binding.previous $Binding.next){throw 'Invalid synthetic binding.'}
    $lines=@('SyntheticDormantProtectedFixture|1')
    foreach($k in $script:BindingKeys){$lines+=($k+'|'+$Binding[$k])}
    return ($lines -join "`n")
}
function Entropy($Binding,[string]$Role){
    if(-not ((Exact $Role 'Journal') -or (Exact $Role 'Marker'))){throw 'Invalid synthetic role.'}
    return ,[Text.Encoding]::ASCII.GetBytes(('SyntheticDormantProtectedFixture|'+$Role+"`n"+(Get-BindingText $Binding)))
}
function Seal($Binding,[string]$Role,[string]$Text){
    $plain=[Text.Encoding]::ASCII.GetBytes($Text);$entropy=Entropy $Binding $Role
    try{return ,[Security.Cryptography.ProtectedData]::Protect($plain,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
    finally{[Array]::Clear($plain,0,$plain.Length);[Array]::Clear($entropy,0,$entropy.Length)}
}
function Open-Sealed($Binding,[string]$Role,[byte[]]$Bytes){
    if(-not $Bytes -or $Bytes.Length -gt 16384){throw 'Invalid synthetic protected envelope.'}
    $entropy=Entropy $Binding $Role;$plain=$null
    try{
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($Bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        if(-not $plain -or $plain.Length -gt 8192 -or @($plain|Where-Object {$_ -gt 127}).Count){throw 'Invalid synthetic plaintext.'}
        return [Text.Encoding]::ASCII.GetString($plain)
    }finally{[Array]::Clear($entropy,0,$entropy.Length);if($plain){[Array]::Clear($plain,0,$plain.Length)}}
}
function Test-Fabricated($Value,[string]$Role,[string]$Id){
    if($Value -isnot [byte[]] -or $Value.Length -lt 1 -or $Value.Length -gt 128){return $false}
    if(@($Value|Where-Object {$_ -gt 127}).Count){return $false}
    return ([Text.Encoding]::ASCII.GetString($Value) -cmatch ('\Asynthetic-'+$Role+'-'+$Id+'-[0-9a-f]{32}\z'))
}
function Encode-Inventory($Binding,$Old,$New){
    if(-not (Keys $Old $script:Ids) -or -not (Keys $New $script:Ids)){throw 'Invalid synthetic inventory.'}
    $lines=@((Get-BindingText $Binding))
    foreach($id in $script:Ids){
        if(-not (Test-Fabricated $Old[$id] 'old' $id) -or -not (Test-Fabricated $New[$id] 'new' $id)){throw 'Not synthetic fixture bytes.'}
        $lines+=($id+'|'+(SHA $Old[$id])+'|'+(SHA $New[$id])+'|'+[Convert]::ToBase64String($Old[$id])+'|'+[Convert]::ToBase64String($New[$id]))
    }
    return ($lines -join "`n")
}
function New-CafeDormantProtectedFixture($Binding,$Old,$New){
    # This accepts only fabricated strings, never real receipt bytes.
    $journal=Seal $Binding Journal (Encode-Inventory $Binding $Old $New)
    $markerText=(Get-BindingText $Binding)+"`nJournalSHA256|"+(SHA $journal)
    $marker=Seal $Binding Marker $markerText
    return @{Envelope=@{Journal=$journal;Marker=$marker};MarkerDigest=(SHA $marker)}
}
function Read-CafeDormantProtectedFixture($Binding,$Envelope,[string]$ExpectedMarkerDigest){
    $refused=@{Status='Refused'}
    try{
        if(-not (Keys $Envelope @('Journal','Marker')) -or $Envelope.Journal -isnot [byte[]] -or $Envelope.Marker -isnot [byte[]] -or
           $Envelope.Journal.Length -lt 1 -or $Envelope.Journal.Length -gt 16384 -or $Envelope.Marker.Length -lt 1 -or $Envelope.Marker.Length -gt 16384){return $refused}
        if($ExpectedMarkerDigest -cnotmatch '\A[0-9a-f]{64}\z' -or -not (Exact (SHA $Envelope.Marker) $ExpectedMarkerDigest)){return $refused}
        $header=Get-BindingText $Binding
        $marker=Open-Sealed $Binding Marker $Envelope.Marker
        if(-not (Exact $marker ($header+"`nJournalSHA256|"+(SHA $Envelope.Journal)))){return $refused}
        $text=Open-Sealed $Binding Journal $Envelope.Journal
        $lines=$text.Split([char]10)
        $start=$header.Split([char]10).Count
        if($lines.Count -ne ($start+6)){return $refused}
        $old=@{};$new=@{}
        for($i=0;$i -lt 6;$i++){
            $id=$script:Ids[$i];$parts=$lines[$start+$i].Split('|')
            if($parts.Count -ne 5 -or -not (Exact $parts[0] $id) -or $parts[1] -cnotmatch '\A[0-9a-f]{64}\z' -or $parts[2] -cnotmatch '\A[0-9a-f]{64}\z'){return $refused}
            $o=[Convert]::FromBase64String($parts[3]);$n=[Convert]::FromBase64String($parts[4])
            if(-not (Test-Fabricated $o 'old' $id) -or -not (Test-Fabricated $n 'new' $id) -or
               -not (Exact (SHA $o) $parts[1]) -or -not (Exact (SHA $n) $parts[2])){return $refused}
            $old[$id]=$o;$new[$id]=$n
        }
        # Exact reserialization rejects alternate header, duplicate/reordered
        # fields, extra whitespace, noncanonical Base64 and unknown entries.
        if(-not (Exact (Encode-Inventory $Binding $old $new) $text)){return $refused}
        return @{Status='SyntheticProtectedInventoryVerified';Old=$old;New=$new}
    }catch{return $refused}
}
Export-ModuleMember -Function New-CafeDormantProtectedFixture,Read-CafeDormantProtectedFixture
