#Requires -Version 5.1
# Disarmed integration of the two independent synthetic fixtures.
# No caller paths, production imports, real receipt/authority or actions.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeDormantMigrationSixItemFixturePrototype.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'CafeDormantMigrationProtectedFixturePrototype.psm1') -Force
$ids=@('controller','boot','signin','selection','pending','accepted')
function Assert($Value,[string]$Message){if(-not $Value){throw $Message}}
function SHA([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Exact($A,$B){return ($A -is [string] -and $B -is [string] -and [string]::Equals($A,$B,[StringComparison]::Ordinal))}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$root=Join-Path $parent ('CafeSyntheticAtomicSix-'+[guid]::NewGuid().ToString('N'))
$root=[IO.Path]::GetFullPath($root)
$rootOwned=$false
$ownedLeaves=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
function New-OwnedDirectory([string]$Path,[ref]$Created){
    # New-Item without Force fails on an existing directory; only a
    # successful exclusive creation may establish cleanup ownership.
    if($Path -match '[\[\]*?]'){throw 'Synthetic creation path refused'}
    $null=New-Item -Path $Path -ItemType Directory -ErrorAction Stop
    $Created.Value=$true
}
New-OwnedDirectory $root ([ref]$rootOwned)
function Assert-Root{
    if(-not $root.StartsWith($parent,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetFileName($root) -cnotmatch '\ACafeSyntheticAtomicSix-[0-9a-f]{32}\z'){throw 'Synthetic root refused'}
    for($p=$root;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $a=[IO.File]::GetAttributes($p)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or -not ($a -band [IO.FileAttributes]::Directory)){throw 'Synthetic ancestry refused'}
    }
}
function Target([string]$Id){
    Assert-Root
    if($Id -cnotmatch '\A(?:controller|boot|signin|selection|pending|accepted)\z'){throw 'Synthetic target refused'}
    return (Join-Path $root ($Id+'.fixture.bin'))
}
function Read-Regular([string]$Path,[int]$Maximum){
    Assert-Root
    if(-not [string]::Equals([IO.Path]::GetDirectoryName($Path),$root,[StringComparison]::OrdinalIgnoreCase)){throw 'Synthetic path refused'}
    $attr=[IO.File]::GetAttributes($Path)
    if($attr -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)){throw 'Synthetic file refused'}
    $h=[IO.File]::Open($Path,'Open','Read','Read')
    try{
        if($h.Length -lt 1 -or $h.Length -gt $Maximum){throw 'Synthetic size refused'}
        $bytes=[byte[]]::new([int]$h.Length);$n=0
        while($n -lt $bytes.Length){$read=$h.Read($bytes,$n,$bytes.Length-$n);if($read -lt 1){throw 'Synthetic read truncated'};$n+=$read}
        return ,$bytes
    }finally{$h.Dispose()}
}
function Observe(){
    $out=@{};foreach($id in $ids){$out[$id]=SHA (Read-Regular (Target $id) 128)}
    return $out
}
function Snapshot(){
    $o=Observe
    return (($ids|ForEach-Object {$o[$_]}) -join '|')
}
function Write-NewExact([string]$Path,[byte[]]$Bytes,[ref]$Created){
    Assert-Root
    if(-not [string]::Equals([IO.Path]::GetDirectoryName($Path),$root,[StringComparison]::OrdinalIgnoreCase)){throw 'Synthetic write path refused'}
    $h=[IO.File]::Open($Path,'CreateNew','Write','None')
    $Created.Value=$true
    try{$h.Write($Bytes,0,$Bytes.Length);$h.Flush($true)}finally{$h.Dispose()}
    Assert (Exact (SHA (Read-Regular $Path 16384)) (SHA $Bytes)) 'Synthetic write readback differs'
}
function Atomic-Step($Step,$Bytes,[string]$FixtureTempLeaf=''){
    # Fixed fabricated IDs only. Readback and same-directory replace.
    $dest=Target $Step.Id
    if($Bytes -isnot [byte[]] -or -not (Exact (SHA $Bytes) $Step.Target)){throw 'Synthetic target bytes refused'}
    if(-not (Exact (SHA (Read-Regular $dest 128)) $Step.Expected)){throw 'Synthetic source changed'}
    if(-not $FixtureTempLeaf){$FixtureTempLeaf='replace-'+[guid]::NewGuid().ToString('N')+'.fixture.tmp'}
    if($FixtureTempLeaf -cnotmatch '\Areplace-[0-9a-f]{32}\.fixture\.tmp\z'){throw 'Synthetic temp leaf refused'}
    $temp=Join-Path $root $FixtureTempLeaf;$tempOwned=$false
    try{
        Write-NewExact $temp $Bytes ([ref]$tempOwned)
        if(-not (Exact (SHA (Read-Regular $dest 128)) $Step.Expected)){throw 'Synthetic source changed before replace'}
        [IO.File]::Replace($temp,$dest,[NullString]::Value)
        if(-not (Exact (SHA (Read-Regular $dest 128)) $Step.Target)){throw 'Synthetic replacement readback differs'}
    }finally{
        # Only the newly allocated private synthetic temp leaf, not a real
        # recovery file, can be cleaned here.
        if($tempOwned -and [IO.File]::Exists($temp)){
            Assert-Root
            if([IO.Path]::GetFileName($temp) -cnotmatch '\Areplace-[0-9a-f]{32}\.fixture\.tmp\z' -or ([IO.File]::GetAttributes($temp) -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory))){throw 'Synthetic temp refused'}
            if(-not (Exact (SHA (Read-Regular $temp 128)) (SHA $Bytes))){throw 'Unknown synthetic temp preserved'}
            [IO.File]::Delete($temp)
        }
    }
}
$binding=@{root=[guid]::NewGuid().ToString('N');owner=('FixtureOwner-'+[guid]::NewGuid().ToString('N'));pair=('a'*64);route=('b'*64);previous=('c'*64);next=('d'*64);transaction=[guid]::NewGuid().ToString('N')}
$old=@{};$new=@{}
foreach($id in $ids){
    $old[$id]=[Text.Encoding]::ASCII.GetBytes('synthetic-old-'+$id+'-'+[guid]::NewGuid().ToString('N'))
    $new[$id]=[Text.Encoding]::ASCII.GetBytes('synthetic-new-'+$id+'-'+[guid]::NewGuid().ToString('N'))
}
$created=New-CafeDormantProtectedFixture $binding $old $new
# In-memory independent expected ciphertext marker digest held by the fixture
# driver. A real crash-durable external anchor is still unimplemented.
$anchor=$created.MarkerDigest
$journalFile=Join-Path $root 'synthetic-six-protected-journal.blob'
$markerFile=Join-Path $root 'synthetic-six-distinct-marker.blob'
function Read-Plan($ExpectedBinding,[string]$ExpectedAnchor,[string]$Intent){
    try{
        $e=@{Journal=(Read-Regular $journalFile 16384);Marker=(Read-Regular $markerFile 16384)}
        $p=Read-CafeDormantProtectedFixture $ExpectedBinding $e $ExpectedAnchor
        if($p.Status -cne 'SyntheticProtectedInventoryVerified'){return @{Status='Refused'}}
        $items=@()
        foreach($id in $ids){$items+=@{id=$id;old=(SHA $p.Old[$id]);new=(SHA $p.New[$id])}}
        $j=@{schema=1;scope='SyntheticDormantSixItemFixture';transaction=$ExpectedBinding.transaction;items=$items}
        # This consistency marker is derived only *after* the actual protected
        # persisted envelope and separate held marker hash have been verified.
        $m=@{scope='SyntheticDormantSixItemMarker';transaction=$j.transaction;journal=(Get-CafeDormantFixtureJournalDigest $j)}
        $plan=Get-CafeDormantFixturePlan $j (Observe) $m $Intent
        if($plan.Status -cne 'Planned'){return @{Status='Refused'}}
        return @{Status='Planned';Steps=$plan.Steps;Prefix=$plan.Prefix;Old=$p.Old;New=$p.New}
    }catch{return @{Status='Refused'}}
}
function Execute-Synthetic($ExpectedBinding,[string]$ExpectedAnchor,[string]$Intent,[int]$InterruptAfter=-1,[int]$InterruptBefore=-1){
    $writes=0
    try{
        for($iteration=0;$iteration -le 6;$iteration++){
            # Discard all progress after each step; re-open exact protected
            # marker/journal and re-observe all six bytes before another write.
            $plan=Read-Plan $ExpectedBinding $ExpectedAnchor $Intent
            if($plan.Status -cne 'Planned'){return @{Status='Refused';Writes=$writes}}
            if($plan.Steps.Count -eq 0){return @{Status='Terminal';Writes=$writes;Prefix=$plan.Prefix}}
            if($writes -eq $InterruptBefore){return @{Status='Interrupted';Writes=$writes}}
            $step=$plan.Steps[0]
            $bytes=if(Exact $Intent 'Commit'){,$plan.New[$step.Id]}else{,$plan.Old[$step.Id]}
            Atomic-Step $step $bytes
            $writes++
            if($writes -eq $InterruptAfter){return @{Status='Interrupted';Writes=$writes}}
        }
    }catch{return @{Status='Unknown';Writes=$writes}}
    return @{Status='Unknown';Writes=$writes}
}
function Reset-Targets([int]$Prefix){
    for($i=0;$i -lt 6;$i++){
        $id=$ids[$i];$bytes=if($i -lt $Prefix){,$new[$id]}else{,$old[$id]}
        # Deliberately fabricated test setup, never a transaction recovery.
        $target=Target $id;$leaf=[IO.Path]::GetFileName($target)
        if(-not $ownedLeaves.Contains($leaf)){$made=$false;try{Write-NewExact $target $bytes ([ref]$made)}finally{if($made){[void]$ownedLeaves.Add($leaf)}}}
        else{[void](Read-Regular $target 128);[IO.File]::WriteAllBytes($target,$bytes)}
    }
}
function Assert-Refused($ExpectedBinding,[string]$ExpectedAnchor,[string]$Intent){
    $before=Snapshot
    $r=Execute-Synthetic $ExpectedBinding $ExpectedAnchor $Intent
    Assert ($r.Status -ceq 'Refused' -and $r.Writes -eq 0 -and (Exact (Snapshot) $before)) 'Unknown state was changed'
}
function Assert-ClosedOwnedInventory{
    Assert-Root
        $inventory=@(Get-ChildItem -LiteralPath $root -Force)
        foreach($item in $inventory){
            if(-not $ownedLeaves.Contains($item.Name) -or $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unknown synthetic inventory preserved; no cleanup'}
            $bytes=Read-Regular $item.FullName 16384
            $hash=SHA $bytes
            if($item.Name -ceq [IO.Path]::GetFileName($journalFile)){$known=Exact $hash (SHA $created.Envelope.Journal)}
            elseif($item.Name -ceq [IO.Path]::GetFileName($markerFile)){$known=Exact $hash (SHA $created.Envelope.Marker)}
            else{
                $id=$item.Name -replace '\.fixture\.bin$',''
                $known=$id -cin $ids -and ((Exact $hash (SHA $old[$id])) -or (Exact $hash (SHA $new[$id])))
            }
            if(-not $known){throw 'Unknown synthetic bytes preserved; no cleanup'}
        }
    return @($inventory)
}
try{
    Reset-Targets 0
    # Existing root detection must not claim cleanup ownership or alter sentinels.
    $before=Snapshot;$claimed=$false;$collisionRefused=$false
    try{New-OwnedDirectory $root ([ref]$claimed)}catch{$collisionRefused=$true}
    Assert ($collisionRefused -and -not $claimed -and (Exact (Snapshot) $before)) 'Existing root collision claimed or changed'
    # Existing temp leaf must not be deleted by a failed exclusive CreateNew.
    $collisionLeaf='replace-'+[guid]::NewGuid().ToString('N')+'.fixture.tmp'
    $collisionPath=Join-Path $root $collisionLeaf;$sentinel=[Text.Encoding]::ASCII.GetBytes('owned synthetic collision sentinel')
    $made=$false;Write-NewExact $collisionPath $sentinel ([ref]$made)
    Assert $made 'Could not create collision sentinel'
    $collisionRefused=$false
    try{Atomic-Step @{Id='controller';Expected=(SHA $old.controller);Target=(SHA $new.controller)} $new.controller $collisionLeaf}catch{$collisionRefused=$true}
    Assert ($collisionRefused -and (Exact (SHA (Read-Regular $collisionPath 128)) (SHA $sentinel)) -and (Exact (Snapshot) $before)) 'Temp collision sentinel not preserved'
    # The fixture originally created this known sentinel; never clean from
    # the failed colliding invocation.
    if($made -and (Exact (SHA (Read-Regular $collisionPath 128)) (SHA $sentinel))){[IO.File]::Delete($collisionPath)}
    # Missing marker/journal or marker not yet persisted cannot write targets.
    Assert-Refused $binding $anchor Commit
    $made=$false;try{Write-NewExact $journalFile $created.Envelope.Journal ([ref]$made)}finally{if($made){[void]$ownedLeaves.Add([IO.Path]::GetFileName($journalFile))}}
    Assert-Refused $binding $anchor Commit
    $made=$false;try{Write-NewExact $markerFile $created.Envelope.Marker ([ref]$made)}finally{if($made){[void]$ownedLeaves.Add([IO.Path]::GetFileName($markerFile))}}
    $savedMarker=SHA (Read-Regular $markerFile 16384);$savedJournal=SHA (Read-Regular $journalFile 16384)
    Assert (Exact $savedMarker $anchor) 'Marker anchor differs'
    for($boundary=0;$boundary -le 6;$boundary++){
        Reset-Targets 0
        $result=Execute-Synthetic $binding $anchor Commit -InterruptBefore $boundary
        if($boundary -lt 6){Assert ($result.Status -ceq 'Interrupted' -and $result.Writes -eq $boundary) 'Before-boundary interruption wrong'}
        else{Assert ($result.Status -ceq 'Terminal' -and $result.Prefix -eq 6) 'Complete forward terminal wrong'}
        $result=Execute-Synthetic $binding $anchor Restore
        Assert ($result.Status -ceq 'Terminal' -and $result.Prefix -eq 0 -and $result.Writes -eq $boundary) 'Restoration after forward boundary failed'
        Reset-Targets 0
        if($boundary -gt 0){
            $result=Execute-Synthetic $binding $anchor Commit -InterruptAfter $boundary
            Assert ($result.Status -ceq 'Interrupted' -and $result.Writes -eq $boundary) 'After-boundary interruption wrong'
            $result=Execute-Synthetic $binding $anchor Commit
            Assert ($result.Status -ceq 'Terminal' -and $result.Prefix -eq 6 -and $result.Writes -eq (6-$boundary)) 'Forward resume wrong'
        }
        Reset-Targets 6
        $result=Execute-Synthetic $binding $anchor Restore -InterruptBefore $boundary
        if($boundary -lt 6){Assert ($result.Status -ceq 'Interrupted' -and $result.Writes -eq $boundary) 'Restore before-boundary interruption wrong'}
        else{Assert ($result.Status -ceq 'Terminal' -and $result.Prefix -eq 0) 'Restore terminal wrong'}
        $result=Execute-Synthetic $binding $anchor Restore
        Assert ($result.Status -ceq 'Terminal' -and $result.Prefix -eq 0 -and $result.Writes -eq (6-$boundary)) 'Restore resume wrong'
        if($boundary -gt 0){
            Reset-Targets 6
            $result=Execute-Synthetic $binding $anchor Restore -InterruptAfter $boundary
            Assert ($result.Status -ceq 'Interrupted' -and $result.Writes -eq $boundary) 'Restore after-boundary interruption wrong'
            $result=Execute-Synthetic $binding $anchor Restore
            Assert ($result.Status -ceq 'Terminal' -and $result.Prefix -eq 0) 'Restore after-boundary resume wrong'
        }
    }
    Reset-Targets 0
    $bad=$binding.Clone();$bad.pair='f'*64;Assert-Refused $bad $anchor Commit
    Assert-Refused $binding ('f'*64) Commit
    # Actual persisted envelope tamper, not only a fabricated observation.
    foreach($entry in @(@($markerFile,$created.Envelope.Marker),@($journalFile,$created.Envelope.Journal))){
        $damaged=[byte[]]$entry[1].Clone();$damaged[10]=$damaged[10] -bxor 1
        [IO.File]::WriteAllBytes($entry[0],$damaged)
        Assert-Refused $binding $anchor Commit
        [IO.File]::WriteAllBytes($entry[0],$entry[1])
    }
    [IO.File]::WriteAllBytes((Target 'pending'),[Text.Encoding]::ASCII.GetBytes('unknown fixture bytes'))
    Assert-Refused $binding $anchor Restore
    Reset-Targets 0
    [IO.File]::WriteAllBytes((Target 'accepted'),$new.accepted)
    Assert-Refused $binding $anchor Restore
    Reset-Targets 0
    # Actual replace failure under a conflicting read lease: no forced close
    # and no automatic retry. Explicit later restore may inspect exact prefix.
    $lease=[IO.File]::Open((Target 'controller'),'Open','Read','Read')
    try{
        $before=Snapshot;$failed=Execute-Synthetic $binding $anchor Commit
        Assert ($failed.Status -ceq 'Unknown' -and $failed.Writes -eq 0 -and (Exact (Snapshot) $before)) 'Sharing-conflict failed closed'
    }finally{$lease.Dispose()}
    $restored=Execute-Synthetic $binding $anchor Restore
    Assert ($restored.Status -ceq 'Terminal' -and $restored.Prefix -eq 0) 'Restore after known no-write interruption failed'
    # A foreign entry in the otherwise owned root refuses all cleanup validation.
    $foreign=Join-Path $root 'foreign-collision.fixture.bin';$foreignBytes=[Text.Encoding]::ASCII.GetBytes('synthetic unowned inventory sentinel')
    $made=$false;Write-NewExact $foreign $foreignBytes ([ref]$made)
    $before=Snapshot;$refused=$false
    try{$null=Assert-ClosedOwnedInventory}catch{$refused=$true}
    Assert ($refused -and (Exact (Snapshot) $before) -and (Exact (SHA (Read-Regular $foreign 128)) (SHA $foreignBytes))) 'Foreign inventory was changed'
    if($made -and (Exact (SHA (Read-Regular $foreign 128)) (SHA $foreignBytes))){[IO.File]::Delete($foreign)}
    # Protected marker/journal are never removed by success or failure here.
    Assert ((Exact (SHA (Read-Regular $markerFile 16384)) $savedMarker) -and (Exact (SHA (Read-Regular $journalFile 16384)) $savedJournal)) 'Synthetic journal changed'
    Write-Output 'PASS: protected six-item atomic replacement, before/after every boundary, exact recovery, wrong pair/anchor/unknown/sharing refusal. Synthetic only.'
}finally{
    if($rootOwned){
        Assert-Root
        $resolved=[IO.Path]::GetFullPath($root)
        if(-not [string]::Equals($resolved,$root,[StringComparison]::OrdinalIgnoreCase)){throw 'Cleanup root changed'}
        $inventory=@(Assert-ClosedOwnedInventory)
        foreach($item in $inventory){
            # Revalidate all remaining owned leaves before each removal.
            $current=@(Assert-ClosedOwnedInventory)
            if(@($current|Where-Object {Exact $_.Name $item.Name}).Count -ne 1){throw 'Cleanup inventory changed'}
            [IO.File]::Delete($item.FullName)
        }
        [IO.Directory]::Delete($resolved,$false)
    }
}
