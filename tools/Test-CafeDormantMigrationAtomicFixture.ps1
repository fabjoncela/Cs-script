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
$null=[IO.Directory]::CreateDirectory($root)
$root=[IO.Path]::GetFullPath($root)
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
function Write-NewExact([string]$Path,[byte[]]$Bytes){
    Assert-Root
    if(-not [string]::Equals([IO.Path]::GetDirectoryName($Path),$root,[StringComparison]::OrdinalIgnoreCase)){throw 'Synthetic write path refused'}
    $h=[IO.File]::Open($Path,'CreateNew','Write','None')
    try{$h.Write($Bytes,0,$Bytes.Length);$h.Flush($true)}finally{$h.Dispose()}
    Assert (Exact (SHA (Read-Regular $Path 16384)) (SHA $Bytes)) 'Synthetic write readback differs'
}
function Atomic-Step($Step,$Bytes){
    # Fixed fabricated IDs only. Readback and same-directory replace.
    $dest=Target $Step.Id
    if($Bytes -isnot [byte[]] -or -not (Exact (SHA $Bytes) $Step.Target)){throw 'Synthetic target bytes refused'}
    if(-not (Exact (SHA (Read-Regular $dest 128)) $Step.Expected)){throw 'Synthetic source changed'}
    $temp=Join-Path $root ('replace-'+[guid]::NewGuid().ToString('N')+'.fixture.tmp')
    try{
        Write-NewExact $temp $Bytes
        if(-not (Exact (SHA (Read-Regular $dest 128)) $Step.Expected)){throw 'Synthetic source changed before replace'}
        [IO.File]::Replace($temp,$dest,[NullString]::Value)
        if(-not (Exact (SHA (Read-Regular $dest 128)) $Step.Target)){throw 'Synthetic replacement readback differs'}
    }finally{
        # Only the newly allocated private synthetic temp leaf, not a real
        # recovery file, can be cleaned here.
        if([IO.File]::Exists($temp)){
            Assert-Root
            if([IO.Path]::GetFileName($temp) -cnotmatch '\Areplace-[0-9a-f]{32}\.fixture\.tmp\z' -or ([IO.File]::GetAttributes($temp) -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory))){throw 'Synthetic temp refused'}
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
        [IO.File]::WriteAllBytes((Target $id),$bytes)
    }
}
function Assert-Refused($ExpectedBinding,[string]$ExpectedAnchor,[string]$Intent){
    $before=Snapshot
    $r=Execute-Synthetic $ExpectedBinding $ExpectedAnchor $Intent
    Assert ($r.Status -ceq 'Refused' -and $r.Writes -eq 0 -and (Exact (Snapshot) $before)) 'Unknown state was changed'
}
try{
    Reset-Targets 0
    # Missing marker/journal or marker not yet persisted cannot write targets.
    Assert-Refused $binding $anchor Commit
    Write-NewExact $journalFile $created.Envelope.Journal
    Assert-Refused $binding $anchor Commit
    Write-NewExact $markerFile $created.Envelope.Marker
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
    # Protected marker/journal are never removed by success or failure here.
    Assert ((Exact (SHA (Read-Regular $markerFile 16384)) $savedMarker) -and (Exact (SHA (Read-Regular $journalFile 16384)) $savedJournal)) 'Synthetic journal changed'
    Write-Output 'PASS: protected six-item atomic replacement, before/after every boundary, exact recovery, wrong pair/anchor/unknown/sharing refusal. Synthetic only.'
}finally{
    Assert-Root
    $resolved=[IO.Path]::GetFullPath($root)
    if(-not [string]::Equals($resolved,$root,[StringComparison]::OrdinalIgnoreCase)){throw 'Cleanup root changed'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
