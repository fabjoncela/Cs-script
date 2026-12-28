#Requires -Version 5.1
# Native Windows DPAPI + disposable persistence only. Never real Cafe paths.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeDormantMigrationAnchorFixturePrototype.psm1') -PassThru -Force
function Assert($condition,[string]$message){if(-not $condition){throw $message}}
function Sha([byte[]]$bytes){$h=[Security.Cryptography.SHA256]::Create();try{return ([BitConverter]::ToString($h.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
function Refused($r){Assert ($r.Status -ceq 'Refused' -and $r.Count -eq 1) 'Unexpected synthetic authority/output.'}
$ids=@('controller','boot','signin','selection','pending','accepted')
$b=@{root=[guid]::NewGuid().ToString('N');owner=('FixtureOwner-'+[guid]::NewGuid().ToString('N'));pair=('a'*64);route=('b'*64);previous=('c'*64);next=('d'*64);transaction=[guid]::NewGuid().ToString('N')}
$old=@{};$new=@{};$oldObs=@{};$newObs=@{}
foreach($id in $ids){$old[$id]=[Text.Encoding]::ASCII.GetBytes('synthetic-old-'+$id+'-'+[guid]::NewGuid().ToString('N'));$new[$id]=[Text.Encoding]::ASCII.GetBytes('synthetic-new-'+$id+'-'+[guid]::NewGuid().ToString('N'));$oldObs[$id]=Sha $old[$id];$newObs[$id]=Sha $new[$id]}
$protected=& $m {param($b,$o,$n) New-CafeDormantProtectedFixture $b $o $n} $b $old $new;$e=$protected.Envelope;$markerWitness=$protected.MarkerDigest
$seed=New-CafeDormantFixtureAdmissionAnchor $b $e $markerWitness
Assert ($seed.Status -ceq 'SyntheticAnchorPrepared' -and $seed.Digest -ceq (Sha $seed.Bytes)) 'Synthetic prepared anchor absent.'
Refused (Read-CafeDormantFixtureAdmissionAnchor $b $e $null $seed.Digest $markerWitness)
Refused (Read-CafeDormantFixtureAdmissionAnchor $b @{Journal=$e.Journal} $seed.Bytes $seed.Digest $markerWitness)
Refused (Read-CafeDormantFixtureAdmissionAnchor $b $e $seed.Bytes ('f'*64) $markerWitness)
foreach($key in $b.Keys){$wrong=$b.Clone();$wrong[$key]=if($key -ceq 'owner'){'FixtureOwner-'+[guid]::NewGuid().ToString('N')}elseif($key -cin @('root','transaction')){[guid]::NewGuid().ToString('N')}else{'f'*64};Refused (Read-CafeDormantFixtureAdmissionAnchor $wrong $e $seed.Bytes $seed.Digest $markerWitness)}
$another=& $m {param($b,$o,$n) New-CafeDormantProtectedFixture $b $o $n} $b $old $new
Refused (Read-CafeDormantFixtureAdmissionAnchor $b $another.Envelope $seed.Bytes $seed.Digest $another.MarkerDigest)
$bad=[byte[]]$seed.Bytes.Clone();$bad[10]=$bad[10] -bxor 1
Refused (Read-CafeDormantFixtureAdmissionAnchor $b $e $bad $seed.Digest $markerWitness)
# Authenticated malformed anchor text must not be accepted even when the
# hypothetical external holder supplies its exact ciphertext hash.
$canonical=& $m {param($b,$e,$marker) AnchorText $b Prepared $marker (Sha $e.Journal)} $b $e $markerWitness
foreach($variant in @($canonical+"`n",$canonical.Replace('Sequence|1','Sequence|2'),$canonical.Replace('Phase|Prepared','Phase|Restored'),$canonical.Replace('SyntheticDormantAdmissionAnchor|1','SyntheticDormantAdmissionAnchor|2'),$canonical.Replace('MarkerSHA256|','JournalSHA256|'))){
    $malformed=& $m {param($b,$text) SealAnchor $b $text} $b $variant
    Refused (Read-CafeDormantFixtureAdmissionAnchor $b $e $malformed (Sha $malformed) $markerWitness)
}
Refused (Read-CafeDormantFixtureAdmissionAnchor $b $e $e.Marker (Sha $e.Marker) $markerWitness)
Refused (Read-CafeDormantFixtureAdmissionAnchor $b $e $e.Journal (Sha $e.Journal) $markerWitness)
# Genuine terminal phase is impossible before all six exact observations.
foreach($terminal in @('Committed','Restored')){
    $desired=if($terminal -ceq 'Committed'){$newObs}else{$oldObs};$other=if($terminal -ceq 'Committed'){$oldObs}else{$newObs}
    foreach($id in $ids){$partial=$desired.Clone();$partial[$id]=$other[$id];Refused (Complete-CafeDormantFixtureAdmissionAnchor $b $e $seed.Bytes $seed.Digest $markerWitness $partial $terminal);$partial[$id]='f'*64;Refused (Complete-CafeDormantFixtureAdmissionAnchor $b $e $seed.Bytes $seed.Digest $markerWitness $partial $terminal)}
    $extra=$desired.Clone();$extra['extra']='f'*64;Refused (Complete-CafeDormantFixtureAdmissionAnchor $b $e $seed.Bytes $seed.Digest $markerWitness $extra $terminal)
    $missing=$desired.Clone();$missing.Remove('accepted');Refused (Complete-CafeDormantFixtureAdmissionAnchor $b $e $seed.Bytes $seed.Digest $markerWitness $missing $terminal)
    $next=Complete-CafeDormantFixtureAdmissionAnchor $b $e $seed.Bytes $seed.Digest $markerWitness $desired $terminal
    Assert ($next.Status -ceq 'SyntheticTerminalPrepared' -and $next.ExpectedPreviousDigest -ceq $seed.Digest -and $next.Digest -ceq (Sha $next.Bytes)) 'Terminal candidate refused.'
    $verified=Read-CafeDormantFixtureAdmissionAnchor $b $e $next.Bytes $next.Digest $markerWitness
    Assert ($verified.Status -ceq 'SyntheticAnchorVerified' -and $verified.Phase -ceq $terminal) 'Terminal phase not authenticated.'
    Refused (Complete-CafeDormantFixtureAdmissionAnchor $b $e $next.Bytes $next.Digest $markerWitness $desired $terminal)
    Refused (Read-CafeDormantFixtureAdmissionAnchor $b $e $seed.Bytes $next.Digest $markerWitness)
    Refused (Read-CafeDormantFixtureAdmissionAnchor $b $e $next.Bytes $seed.Digest $markerWitness)
}
# Independently persisted synthetic anchor precedes any local journal/marker.
# Current expected anchor is held outside the disk representation in this
# fixture. The real durable independent authority remains unimplemented.
$root=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeSyntheticAnchorFixture-'+[guid]::NewGuid().ToString('N'))
$created=$false;$owned=@{}
function TestScratchRoot{
    try{
        if(-not $created -or -not [IO.Directory]::Exists($root)){return $false}
        for($a=$root;$a;$a=[IO.Path]::GetDirectoryName($a)){$attr=[IO.File]::GetAttributes($a);if(($attr -band [IO.FileAttributes]::ReparsePoint) -or -not ($attr -band [IO.FileAttributes]::Directory)){return $false}}
        return $true
    }catch{return $false}
}
function WriteNew([string]$leaf,[byte[]]$bytes){
    if(-not (TestScratchRoot)){throw 'Unsafe scratch root.'};$path=Join-Path $root $leaf;$h=[IO.FileStream]::new($path,'CreateNew','Write','None')
    try{$owned[$leaf]=$null;$h.Write($bytes,0,$bytes.Length);$h.Flush($true);$owned[$leaf]=Sha $bytes}finally{$h.Dispose()}
}
function ReadLeaf([string]$leaf){if(-not (TestScratchRoot)){throw 'Unsafe scratch root.'};$path=Join-Path $root $leaf;if(([IO.File]::GetAttributes($path) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint))){throw 'Unsafe scratch leaf.'};return ,[IO.File]::ReadAllBytes($path)}
try{
    for($a=[IO.Path]::GetDirectoryName($root);$a;$a=[IO.Path]::GetDirectoryName($a)){if([IO.File]::GetAttributes($a) -band [IO.FileAttributes]::ReparsePoint){throw 'Unsafe scratch ancestry.'}}
    $null=New-Item -ItemType Directory -Path $root -ErrorAction Stop;$created=$true
    $external=$seed.Digest;WriteNew 'anchor.v1' $seed.Bytes
    Assert ((Sha (ReadLeaf 'anchor.v1')) -ceq $external) 'Prepared anchor disk readback mismatch.'
    Refused (Read-CafeDormantFixtureAdmissionAnchor $b @{} (ReadLeaf 'anchor.v1') $external $markerWitness)
    WriteNew 'journal.v1' $e.Journal
    Refused (Read-CafeDormantFixtureAdmissionAnchor $b @{Journal=(ReadLeaf 'journal.v1')} (ReadLeaf 'anchor.v1') $external $markerWitness)
    WriteNew 'marker.v1' $e.Marker
    $collisionRefused=$false;try{WriteNew 'marker.v1' $seed.Bytes}catch{$collisionRefused=$true};Assert ($collisionRefused -and (Sha (ReadLeaf 'marker.v1')) -ceq $markerWitness) 'CreateNew collision changed marker.'
    $onDisk=@{Journal=(ReadLeaf 'journal.v1');Marker=(ReadLeaf 'marker.v1')};$current=Read-CafeDormantFixtureAdmissionAnchor $b $onDisk (ReadLeaf 'anchor.v1') $external $markerWitness
    Assert ($current.Status -ceq 'SyntheticAnchorVerified' -and $current.Phase -ceq 'Prepared') 'Disk prepared admission mismatch.'
    # Terminal publication itself has two independently witnessed steps. A
    # crash between anchor replacement and external witness update refuses;
    # this test does not infer authority from the newly observed bytes.
    $terminal=Complete-CafeDormantFixtureAdmissionAnchor $b $onDisk (ReadLeaf 'anchor.v1') $external $markerWitness $newObs Committed
    Assert ($terminal.Status -ceq 'SyntheticTerminalPrepared' -and $terminal.ExpectedPreviousDigest -ceq $external) 'Synthetic terminal compare failed.'
    WriteNew 'next.v1' $terminal.Bytes
    Assert ((Sha (ReadLeaf 'anchor.v1')) -ceq $terminal.ExpectedPreviousDigest) 'Previous anchor changed before replacement.'
    [IO.File]::Replace((Join-Path $root 'next.v1'),(Join-Path $root 'anchor.v1'),[NullString]::Value);$owned.Remove('next.v1');$owned['anchor.v1']=$terminal.Digest
    Assert ((Sha (ReadLeaf 'anchor.v1')) -ceq $terminal.Digest) 'Terminal disk readback mismatch.'
    Refused (Read-CafeDormantFixtureAdmissionAnchor $b $onDisk (ReadLeaf 'anchor.v1') $external $markerWitness)
    # Synthetic independent authority now records exact terminal digest. It
    # is not reconstructed from a current target or journal observation.
    $external=$terminal.Digest;$current=Read-CafeDormantFixtureAdmissionAnchor $b $onDisk (ReadLeaf 'anchor.v1') $external $markerWitness
    Assert ($current.Status -ceq 'SyntheticAnchorVerified' -and $current.Phase -ceq 'Committed') 'Terminal external witness mismatch.'
    Refused (Read-CafeDormantFixtureAdmissionAnchor $b $onDisk $seed.Bytes $external $markerWitness)
    Refused (Complete-CafeDormantFixtureAdmissionAnchor $b $onDisk (ReadLeaf 'anchor.v1') $external $markerWitness $oldObs Restored)
    # A terminal anchor is evidence only. No marker/target cleanup or
    # actual recovery action is enacted by any function in this module.
}finally{
    if(TestScratchRoot){
        foreach($leaf in @($owned.Keys)){
            $path=Join-Path $root $leaf
            if($owned[$leaf] -and [IO.File]::Exists($path) -and -not ([IO.File]::GetAttributes($path) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) -and (Sha (ReadLeaf $leaf)) -ceq $owned[$leaf]){[IO.File]::Delete($path)}
        }
        if(-not ([IO.File]::GetAttributes($root) -band [IO.FileAttributes]::ReparsePoint) -and @(Get-ChildItem -LiteralPath $root -Force).Count -eq 0){[IO.Directory]::Delete($root,$false)}
    }
}
Write-Output 'PASS: synthetic separate anchor persistence before journal/marker, exact protected phases, terminal six-byte observation, stale/missing/half-publication and replay refusal. No live authority.'
