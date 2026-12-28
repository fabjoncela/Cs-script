#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeDormantMigrationProtectedFixturePrototype.psm1') -Force -PassThru
function Assert($value,[string]$message){if(-not $value){throw $message}}
function Refused($b,$e,[string]$Expected=$script:markerDigest){
    $script:checks++
    $r=Read-CafeDormantProtectedFixture $b $e $Expected
    Assert ($r.Status -ceq 'Refused' -and $r.Count -eq 1) "Invalid envelope returned recovered bytes at synthetic case $script:checks."
}
$script:checks=0
$ids=@('controller','boot','signin','selection','pending','accepted')
$binding=@{root=[guid]::NewGuid().ToString('N');owner=('FixtureOwner-'+[guid]::NewGuid().ToString('N'));pair=('a'*64);route=('b'*64);previous=('c'*64);next=('d'*64);transaction=[guid]::NewGuid().ToString('N')}
$old=@{};$new=@{}
foreach($id in $ids){
    $old[$id]=[Text.Encoding]::ASCII.GetBytes('synthetic-old-'+$id+'-'+[guid]::NewGuid().ToString('N'))
    $new[$id]=[Text.Encoding]::ASCII.GetBytes('synthetic-new-'+$id+'-'+[guid]::NewGuid().ToString('N'))
}
$created=New-CafeDormantProtectedFixture $binding $old $new
$envelope=$created.Envelope;$script:markerDigest=$created.MarkerDigest
$read=Read-CafeDormantProtectedFixture $binding $envelope $script:markerDigest
Assert ($read.Status -ceq 'SyntheticProtectedInventoryVerified' -and $read.Old.Count -eq 6 -and $read.New.Count -eq 6) 'CurrentUser DPAPI roundtrip failed.'
foreach($id in $ids){
    Assert ([Convert]::ToBase64String($read.Old[$id]) -ceq [Convert]::ToBase64String($old[$id])) 'Old bytes changed.'
    Assert ([Convert]::ToBase64String($read.New[$id]) -ceq [Convert]::ToBase64String($new[$id])) 'New bytes changed.'
}
foreach($key in $binding.Keys){
    $wrong=$binding.Clone()
    $wrong[$key]=if($key -ceq 'owner'){'FixtureOwner-'+[guid]::NewGuid().ToString('N')}elseif($key -cin @('root','transaction')){[guid]::NewGuid().ToString('N')}else{'f'*64}
    Refused $wrong $envelope
}
foreach($key in @('Journal','Marker')){
    $bad=$envelope.Clone();$bad[$key]=[byte[]]$envelope[$key].Clone();$bad[$key][10]=$bad[$key][10] -bxor 0x01
    Refused $binding $bad
}
$bad=@{Journal=$envelope.Marker;Marker=$envelope.Journal}
Refused $binding $bad
$swappedAnchor=& $m {param($p) SHA $p} $bad.Marker
Refused $binding $bad $swappedAnchor
Refused $binding $envelope ('f'*64)
# Even a valid independently sealed journal for the same synthetic binding
# cannot be accepted with a marker from the other ciphertext.
$another=New-CafeDormantProtectedFixture $binding $old $new
Refused $binding @{Journal=$another.Envelope.Journal;Marker=$envelope.Marker}
$bad=$envelope.Clone();$bad['extra']='x';Refused $binding $bad
$bad=$envelope.Clone();$bad.Remove('Marker');Refused $binding $bad
$bad=$envelope.Clone();$bad.Journal=[byte[]]::new(16385);Refused $binding $bad
# Inert authenticated-but-malformed plaintext tests, no real receipt or
# authority. Re-seal both synthetic envelopes so parser checks are reached.
$canonical=& $m {param($b,$o,$n) Encode-Inventory $b $o $n} $binding $old $new
$lines=$canonical.Split([char]10);$start=$lines.Count-6
$variants=@(
    ($canonical+"`n"),
    (($lines[0..($lines.Count-2)]) -join "`n"),
    (($lines[0..($start-1)]+@($lines[$start+1],$lines[$start])+$lines[($start+2)..($lines.Count-1)]) -join "`n"),
    ($canonical.Replace('SyntheticDormantProtectedFixture|1','SyntheticDormantProtectedFixture|2')),
    ($canonical.Replace('pending|','accepted|')),
    ($canonical.Replace('controller|','controller'+[char]32+'|'))
)
$corrupt=$lines.Clone();$parts=$corrupt[$start].Split('|');$parts[1]='f'*64;$corrupt[$start]=($parts -join '|');$variants+=($corrupt -join "`n")
$corrupt=$lines.Clone();$parts=$corrupt[$start].Split('|');$parts[3]+=' ';$corrupt[$start]=($parts -join '|');$variants+=($corrupt -join "`n")
foreach($variant in $variants){
    $bad=& $m {param($b,$text)
        $j=Seal $b Journal $text
        return @{Journal=$j;Marker=(Seal $b Marker ((Get-BindingText $b)+"`nJournalSHA256|"+(SHA $j)))}
    } $binding $variant
    $malformedAnchor=& $m {param($p) SHA $p} $bad.Marker
    Refused $binding $bad $malformedAnchor
}
$badOld=$old.Clone();$badOld['pending']=[Text.Encoding]::ASCII.GetBytes('not fabricated')
$denied=$false;try{$null=New-CafeDormantProtectedFixture $binding $badOld $new}catch{$denied=$true}
Assert $denied 'Non-fixture payload accepted.'
Write-Output 'PASS: CurrentUser DPAPI synthetic journal and separate marker, six exact byte streams, wrong binding/role/ciphertext and authenticated malformed text refused. No live authority.'
