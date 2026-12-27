#Requires -Version 5.1
# Synthetic disposable fixture only. Never import from production.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeDormantMigrationSixItemFixturePrototype.psm1') -Force
function Assert($Value,[string]$Message){if(-not $Value){throw $Message}}
function HashBytes([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
$ids=@('controller','boot','signin','selection','pending','accepted')
$old=@{};$new=@{};$items=@()
foreach($id in $ids){
    $old[$id]=[Text.Encoding]::ASCII.GetBytes('inert old '+$id)
    $new[$id]=[Text.Encoding]::ASCII.GetBytes('inert new '+$id)
    $items+=@{id=$id;old=(HashBytes $old[$id]);new=(HashBytes $new[$id])}
}
$journal=@{schema=1;scope='SyntheticDormantSixItemFixture';transaction=[guid]::NewGuid().ToString('N');items=$items}
$marker=@{scope='SyntheticDormantSixItemMarker';transaction=$journal.transaction;journal=(Get-CafeDormantFixtureJournalDigest $journal)}
Assert ($marker.journal -cmatch '\A[a-f0-9]{64}\z') 'Cannot create synthetic consistency marker.'
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$path=Join-Path $temp ('CafeSyntheticSix-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($path)
$root=[IO.Path]::GetFullPath($path)
function Leaf([string]$Id){
    if($Id -cnotmatch '\A(?:controller|boot|signin|selection|pending|accepted)\z'){throw 'Unknown inert target.'}
    return (Join-Path $root ($Id+'.fixture.bin'))
}
function Observe(){
    $value=@{};foreach($id in $ids){$value[$id]=HashBytes ([IO.File]::ReadAllBytes((Leaf $id)))}
    return $value
}
function Reset-Prefix([int]$Prefix){
    for($i=0;$i -lt 6;$i++){
        $id=$ids[$i];$bytes=if($i -lt $Prefix){,$new[$id]}else{,$old[$id]}
        [IO.File]::WriteAllBytes((Leaf $id),$bytes)
    }
}
function Apply-One($Step,[string]$Intent){
    # Only synthetic known bytes and exact held plan expectations.
    $target=Leaf $Step.Id
    Assert ((HashBytes ([IO.File]::ReadAllBytes($target))) -ceq $Step.Expected) 'Synthetic observation changed.'
    $bytes=if($Intent -ceq 'Commit'){,$new[$Step.Id]}else{,$old[$Step.Id]}
    Assert ((HashBytes $bytes) -ceq $Step.Target) 'Synthetic target digest changed.'
    [IO.File]::WriteAllBytes($target,$bytes)
    Assert ((HashBytes ([IO.File]::ReadAllBytes($target))) -ceq $Step.Target) 'Synthetic write verification failed.'
}
function Assert-Refusal($J,$O,$M,[string]$Intent){
    $before=Observe
    $plan=Get-CafeDormantFixturePlan $J $O $M $Intent
    Assert ($plan.Status -ceq 'Refused' -and $plan.Steps.Count -eq 0) 'Ambiguous journal was planned.'
    $after=Observe
    foreach($id in $ids){Assert ($after[$id] -ceq $before[$id]) 'Refusal modified fixture.'}
}
try{
    # Simulate power interruption at every forward write, then independently
    # reconstruct plan after every reverse rollback write. No in-memory
    # progress assumed; the six observed digests establish the prefix.
    for($prefix=0;$prefix -le 6;$prefix++){
        Reset-Prefix $prefix
        $plan=Get-CafeDormantFixturePlan $journal (Observe) $marker Commit
        Assert ($plan.Status -ceq 'Planned' -and $plan.Prefix -eq $prefix -and $plan.Steps.Count -eq (6-$prefix)) 'Forward prefix invalid.'
        foreach($step in $plan.Steps){Apply-One $step Commit}
        $done=Get-CafeDormantFixturePlan $journal (Observe) $marker Commit
        Assert ($done.Status -ceq 'Planned' -and $done.Steps.Count -eq 0 -and $done.Prefix -eq 6) 'Forward terminal invalid.'
        Reset-Prefix $prefix
        for($remaining=$prefix;$remaining -gt 0;$remaining--){
            $plan=Get-CafeDormantFixturePlan $journal (Observe) $marker Restore
            Assert ($plan.Status -ceq 'Planned' -and $plan.Prefix -eq $remaining -and $plan.Steps.Count -eq $remaining) 'Restore prefix invalid.'
            Apply-One $plan.Steps[0] Restore
        }
        $done=Get-CafeDormantFixturePlan $journal (Observe) $marker Restore
        Assert ($done.Status -ceq 'Planned' -and $done.Prefix -eq 0 -and $done.Steps.Count -eq 0) 'Exact old restoration missing.'
    }
    Reset-Prefix 2
    $bad=(Observe);$bad['pending']='f'*64
    Assert-Refusal $journal $bad $marker Restore
    $bad=(Observe);$bad['controller']=$items[0].old
    Assert-Refusal $journal $bad $marker Restore
    $bad=(Observe);$bad.Remove('accepted')
    Assert-Refusal $journal $bad $marker Commit
    $bad=(Observe);$bad['extra']='f'*64
    Assert-Refusal $journal $bad $marker Commit
    $bad=(Observe);$bad['pending']=@($items[4].old)
    Assert-Refusal $journal $bad $marker Commit
    $wrongMarker=$marker.Clone();$wrongMarker.journal='f'*64
    Assert-Refusal $journal (Observe) $wrongMarker Commit
    $wrongMarker=$marker.Clone();$wrongMarker.transaction='f'*32
    Assert-Refusal $journal (Observe) $wrongMarker Restore
    $wrongMarker=$marker.Clone();$wrongMarker.scope='ControllerRebindV2'
    Assert-Refusal $journal (Observe) $wrongMarker Restore
    $badJournal=$journal.Clone();$badJournal.items=@($items[0..3])
    Assert-Refusal $badJournal (Observe) $marker Restore
    $badJournal=$journal.Clone();$badJournal.items=@($items[1],$items[0],$items[2],$items[3],$items[4],$items[5])
    Assert-Refusal $badJournal (Observe) $marker Restore
    $badJournal=$journal.Clone();$badJournal['extra']='x'
    Assert-Refusal $badJournal (Observe) $marker Restore
    $badJournal=$journal.Clone();$badJournal.schema='1'
    Assert-Refusal $badJournal (Observe) $marker Restore
    $badJournal=$journal.Clone();$badJournal.items=@($items.Clone())
    $badJournal.items[4]=$items[4].Clone();$badJournal.items[4].new='e'*64
    Assert-Refusal $badJournal (Observe) $marker Restore
    $badJournal=$journal.Clone();$badJournal.items=@($items.Clone())
    $badJournal.items[4]=$items[4].Clone();$badJournal.items[4].new=$items[4].old
    Assert-Refusal $badJournal (Observe) $marker Commit
    $wrongMarker=$marker.Clone();$wrongMarker['extra']='x'
    Assert-Refusal $journal (Observe) $wrongMarker Restore
    $bad=(Observe);$bad.Remove('accepted');$bad['accept'+[char]0xAD+'ed']=$items[5].old
    Assert-Refusal $journal $bad $marker Restore
    Assert-Refusal $journal (Observe) $marker Start
    # Demonstrate that a real unknown byte change after an earlier plan
    # cannot be handled as a known prefix or silently overwritten.
    [IO.File]::WriteAllBytes((Leaf 'accepted'),[Text.Encoding]::ASCII.GetBytes('unknown synthetic bytes'))
    Assert-Refusal $journal (Observe) $marker Restore
    Write-Output 'PASS: six inert targets, forward/reverse write boundaries, exact old restoration, unknown-state refusal. No live files/tasks/authority.'
}finally{
    $checked=[IO.Path]::GetFullPath($root)
    if(-not $checked.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or
       [IO.Path]::GetFileName($checked) -cnotmatch '\ACafeSyntheticSix-[0-9a-f]{32}\z' -or
       -not [string]::Equals($checked,$path,[StringComparison]::OrdinalIgnoreCase)){throw 'Disposable cleanup scope changed.'}
    Remove-Item -LiteralPath $checked -Recurse -Force
}
