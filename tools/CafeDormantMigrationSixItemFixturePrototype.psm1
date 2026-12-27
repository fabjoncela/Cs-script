#Requires -Version 5.1
# DISARMED synthetic prototype. No production import, receipt parser,
# file/task/network access, DPAPI, consent or authority. IDs are inert labels.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Ids=@('controller','boot','signin','selection','pending','accepted')
function Test-ExactKeys($Value,[string[]]$Keys){
    if($Value -isnot [Collections.IDictionary] -or $Value.Count -ne $Keys.Count){return $false}
    foreach($key in $Keys){
        $matches=@($Value.Keys|Where-Object {$_ -is [string] -and [string]::Equals($_,$key,[StringComparison]::Ordinal)})
        if($matches.Count -ne 1){return $false}
    }
    return $true
}
function Test-Sha($Value){
    return ($Value -is [string] -and $Value -cmatch '\A[0-9a-f]{64}\z')
}
function Test-Ordinal($A,$B){
    return ($A -is [string] -and $B -is [string] -and [string]::Equals($A,$B,[StringComparison]::Ordinal))
}
function Get-CafeDormantFixtureJournalDigest($Journal){
    if(-not (Test-ExactKeys $Journal @('schema','scope','transaction','items')) -or
       $Journal.schema -isnot [int] -or $Journal.schema -ne 1 -or
       -not (Test-Ordinal $Journal.scope 'SyntheticDormantSixItemFixture') -or
       $Journal.transaction -isnot [string] -or $Journal.transaction -cnotmatch '\A[0-9a-f]{32}\z' -or
       $Journal.items -isnot [object[]] -or $Journal.items.Count -ne 6){return}
    $lines=@('SyntheticDormantSixItemFixture|1|'+$Journal.transaction)
    for($i=0;$i -lt 6;$i++){
        $item=$Journal.items[$i]
        if(-not (Test-ExactKeys $item @('id','old','new')) -or -not (Test-Ordinal $item.id $script:Ids[$i]) -or
           -not (Test-Sha $item.old) -or -not (Test-Sha $item.new) -or (Test-Ordinal $item.old $item.new)){return}
        $lines+=($item.id+'|'+$item.old+'|'+$item.new)
    }
    $hash=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::ASCII.GetBytes(($lines -join "`n"))))).Replace('-','').ToLowerInvariant()}
    finally{$hash.Dispose()}
}
function Get-CafeDormantFixturePlan($Journal,$Observation,$Marker,[string]$Intent){
    # Digest is a *synthetic consistency witness*, not authentication.
    # Real native migration requires independently verified held authority,
    # protected journal and exact old/new bytes, owner consent and fences.
    $refused=@{Status='Refused';Steps=@()}
    try{
        if(-not ((Test-Ordinal $Intent 'Commit') -or (Test-Ordinal $Intent 'Restore'))){return $refused}
        $digest=Get-CafeDormantFixtureJournalDigest $Journal
        if(-not $digest -or -not (Test-ExactKeys $Marker @('scope','transaction','journal')) -or
           -not (Test-Ordinal $Marker.scope 'SyntheticDormantSixItemMarker') -or
           -not (Test-Ordinal $Marker.transaction $Journal.transaction) -or
           -not (Test-Sha $Marker.journal) -or -not (Test-Ordinal $Marker.journal $digest) -or
           -not (Test-ExactKeys $Observation $script:Ids)){return $refused}
        $prefix=0;$seenOld=$false
        for($i=0;$i -lt 6;$i++){
            $item=$Journal.items[$i];$actual=$Observation[$item.id]
            if(-not (Test-Sha $actual)){return $refused}
            if(Test-Ordinal $actual $item.old){$seenOld=$true}
            elseif(Test-Ordinal $actual $item.new){
                # Sequential forward commit/reverse rollback permits only
                # a prefix of new bytes. A hole is ambiguous, never repair it.
                if($seenOld){return $refused};$prefix++
            }else{return $refused}
        }
        $steps=@()
        if(Test-Ordinal $Intent 'Commit'){
            for($i=$prefix;$i -lt 6;$i++){
                $item=$Journal.items[$i];$steps+=@{Id=$item.id;Expected=$item.old;Target=$item.new}
            }
        }else{
            for($i=$prefix-1;$i -ge 0;$i--){
                $item=$Journal.items[$i];$steps+=@{Id=$item.id;Expected=$item.new;Target=$item.old}
            }
        }
        return @{Status='Planned';Steps=$steps;Prefix=$prefix}
    }catch{return $refused}
}
Export-ModuleMember -Function Get-CafeDormantFixtureJournalDigest,Get-CafeDormantFixturePlan
