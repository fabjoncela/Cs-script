#Requires -Version 5.1
# Disposable exact DPAPI/held-file regression. No native launch, task or HTTP.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName System.IO.Compression
$first=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
$review=Import-Module (Join-Path $PSScriptRoot 'CafeDormantStarterReconciliationReview.psm1') -PassThru -DisableNameChecking
$signin=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeDormantReconciliationFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $parent $name
$utf=[Text.UTF8Encoding]::new($false,$true)
$pair=$null;$old=$null
function Assert([bool]$Ok,[string]$Why){if(-not $Ok){throw $Why}}
function Hash([byte[]]$b){$h=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($h.ComputeHash($b)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
try{
    $managed=Join-Path $fixture 'Managed';$remote=Join-Path $fixture 'HomeRemote'
    foreach($dir in @($managed,$remote,(Join-Path $managed 'entry'))){[void][IO.Directory]::CreateDirectory($dir)}
    $pairPath=Join-Path $remote 'Device.json';$controllerPath=Join-Path $managed 'entry\CafeManagedUpdateHost.exe'
    [IO.File]::WriteAllText($pairPath,'disposable pairing, no credential',$utf)
    [IO.File]::WriteAllText($controllerPath,'disposable old controller, not executable',$utf)
    $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read');$old=[IO.FileStream]::new($controllerPath,'Open','Read','Read')
    $pairSha=Hash ([IO.File]::ReadAllBytes($pairPath))
    $fixtureRecord=@{owner='S-1-5-21-1-2-3-1001';controller=(Hash ([IO.File]::ReadAllBytes($controllerPath)))}
    $version='2026.12.24.1';$source='4'*40;$leaf='CafeHomeStartBroker.exe'
    $image=[byte[]]::new(128);$image[0]=0x4d;$image[1]=0x5a;$image[0x3c]=0x40;$image[0x40]=0x50;$image[0x41]=0x45
    $memory=[IO.MemoryStream]::new()
    try{
        $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Create,$true)
        try{$e=$zip.CreateEntry($leaf);$s=$e.Open();try{$s.Write($image,0,$image.Length)}finally{$s.Dispose()}}
        finally{$zip.Dispose()}
        $package=$memory.ToArray()
    }finally{$memory.Dispose()}
    $manifest=[ordered]@{schema=1;family='HomeStarter';controllerProtocol='VerifiedHomeStarterHostV1';version=$version;
        packageSha256=(Hash $package);packageBytes=$package.Length;files=@(@{name=$leaf;sha256=(Hash $image);bytes=$image.Length})}
    $candidate=@{Family='Starter';Version=$version;SourceSha=$source;
        ManifestBytes=$utf.GetBytes((ConvertTo-Json -InputObject $manifest -Compress));PackageBytes=$package;
        ProofBytes=$utf.GetBytes('inert proof fixture, not independent provenance');Payload=@{'CafeHomeStartBroker.exe'=$image}}
    $seed=& $first {param($m,$r,$b,$c,$p) Publish-CafeStarterDormantSeedAtRoot $m $r $b $c $p {$true}} $managed $remote $fixtureRecord $candidate $pair
    Assert ($seed.Status -ceq 'DormantSeedPreparedNotActivated') 'Disposable seed was not prepared.'
    $target=Join-Path $managed 'HomeStarter';$slot=Join-Path $target ('slots\'+$version)
    # Explicit independently captured fixture producer-time pins, never
    # recomputed by the classifier from the state being classified.
    $fixturePins=@{pendingSha256=(Hash ([IO.File]::ReadAllBytes((Join-Path $target 'starter-first-pending.v1'))));
        acceptedSha256=(Hash ([IO.File]::ReadAllBytes((Join-Path $slot 'starter-accepted.v1'))))}
    $fixtureVerify={param($v,$d,$s) if($v -ceq $version -and $d -ieq $slot -and $s -ceq $source){return $candidate}}.GetNewClosure()
    $fixtureObserve={@{owner=$fixtureRecord.owner;controller=$fixtureRecord.controller;pairSha=$pairSha;registration='Absent';
        receiverAbsent=$true;optionalTaskAbsent=$true;routeVerified=$true;fencesHeld=$true;observedUtc=[DateTimeOffset]::UtcNow}}.GetNewClosure()
    $script:FixtureCheckNo=0
    function Check($Wanted,$Observation=$fixtureObserve,$Proof=$fixtureVerify,$Recheck={$true},$Record=$fixtureRecord,$Pins=$fixturePins,[switch]$NoReview){
        $script:FixtureCheckNo++
        $r=& $review {param($m,$h,$b,$p,$c,$v,$g,$o,$pins,$ok) Get-CafeDormantStarterReconciliationReview -Managed $m -Remote $h -Record $b -Pair $p -OldController $c -Verify $v -Recheck $g -Observe $o -PriorEnvelopePins $pins -DisposableReview:$ok} $managed $remote $Record $pair $old $Proof $Recheck $Observation $Pins (-not $NoReview)
        $case='Fixture check {0}: expected={1}; actual={2}' -f $script:FixtureCheckNo,$Wanted,$r.Status
        Write-Host $case
        Assert ($r.Status -ceq $Wanted -and $r.ReviewOnly -and -not $r.ReconciliationAuthorized -and -not $r.ActivationAuthorized) $case
    }
    function Inventory {
        @(Get-ChildItem -LiteralPath $fixture -File -Recurse|ForEach-Object{($_.FullName.Substring($fixture.Length))+'|'+(Hash ([IO.File]::ReadAllBytes($_.FullName)))}|Sort-Object) -join ';'
    }
    $baseline=Inventory
    Check 'DormantOnlyProven'
    Check 'Unknown' -NoReview
    Check 'Unknown' -Proof {return}
    Check 'Unknown' -Recheck {$false}
    Check 'Unknown' -Pins $null
    Check 'Unknown' -Pins @{pendingSha256=$fixturePins.pendingSha256}
    $wrongPins=$fixturePins.Clone();$wrongPins.pendingSha256='0'*64;Check 'Unknown' -Pins $wrongPins
    $wrongPins=$fixturePins.Clone();$wrongPins.acceptedSha256='0'*64;Check 'Unknown' -Pins $wrongPins
    $wrongPins=$fixturePins.Clone();$wrongPins.extra=$true;Check 'Unknown' -Pins $wrongPins
    $wrongPins=$fixturePins.Clone();$wrongPins.pendingSha256=$true;Check 'Unknown' -Pins $wrongPins
    $changedPins=$fixturePins.Clone()
    $changePin={ $changedPins.acceptedSha256='0'*64;return $true }.GetNewClosure()
    Check 'Unknown' -Pins $changedPins -Recheck $changePin
    $wrong=$fixtureRecord.Clone();$wrong.controller='f'*64;Check 'Unknown' -Record $wrong
    $wrong=$fixtureRecord.Clone();$wrong.owner='S-1-5-21-1-2-3-9999';Check 'Unknown' -Record $wrong
    foreach($case in @('Unknown','Managed','Legacy')){
        $o={ $r=& $fixtureObserve;$r.registration=$case;return $r }.GetNewClosure()
        Check $(if($case -eq 'Unknown'){'Unknown'}else{'Partial'}) -Observation $o
    }
    foreach($field in @('receiverAbsent','optionalTaskAbsent','routeVerified','fencesHeld')){
        $o={ $r=& $fixtureObserve;$r[$field]=$false;return $r }.GetNewClosure();Check 'Unknown' -Observation $o
    }
    $o={$r=& $fixtureObserve;$r.receiverAbsent='true';return $r}.GetNewClosure();Check 'Unknown' -Observation $o
    $o={$r=& $fixtureObserve;$r.pairSha='0'*64;return $r}.GetNewClosure();Check 'Unknown' -Observation $o
    $o={$r=& $fixtureObserve;$r.observedUtc=[DateTimeOffset]::UtcNow.AddSeconds(-20);return $r}.GetNewClosure();Check 'Unknown' -Observation $o
    $counter=@{N=0}
    $o={$counter.N++;$r=& $fixtureObserve;if($counter.N -eq 2){$r.registration='Managed'};return $r}.GetNewClosure()
    Check 'Partial' -Observation $o
    Assert ((Inventory) -ceq $baseline) 'Classification changed disposable evidence.'
    foreach($file in @((Join-Path $target 'unknown.txt'),(Join-Path $slot 'unexpected.ps1'))){
        [IO.File]::WriteAllText($file,'foreign fixture',$utf);$during=Inventory;Check 'Unknown';Assert ((Inventory) -ceq $during) 'Foreign file was changed.';[IO.File]::Delete($file)
    }
    $extra=Join-Path (Join-Path $target 'slots') '2026.12.24.2'
    [void][IO.Directory]::CreateDirectory($extra);Check 'Unknown';[IO.Directory]::Delete($extra,$false)
    $stage=Join-Path $managed ('.starter-first-'+('0'*32))
    [void][IO.Directory]::CreateDirectory($stage);Check 'Unknown';[IO.Directory]::Delete($stage,$false)
    $retired=Join-Path $managed 'HomeStarterRetired'
    [void][IO.Directory]::CreateDirectory($retired)
    $unknown=Join-Path $retired 'unknown.txt';[IO.File]::WriteAllText($unknown,'foreign ledger',$utf)
    Check 'Unknown';[IO.File]::Delete($unknown);[IO.Directory]::Delete($retired,$false)
    $scoped=Join-Path $target 'starter-scoped.v1'
    [IO.File]::WriteAllText($scoped,'inert scope, never decrypted',$utf);$during=Inventory;Check 'Partial';Assert ((Inventory) -ceq $during) 'Partial evidence changed.';[IO.File]::Delete($scoped)
    foreach($file in @((Join-Path $target 'starter-first-pending.v1'),(Join-Path $slot 'starter-accepted.v1'),(Join-Path $slot 'runtime-proof.jsonl'))){
        $prior=[IO.File]::ReadAllBytes($file);[IO.File]::AppendAllText($file,'tampered fixture');$during=Inventory;Check 'Unknown';Assert ((Inventory) -ceq $during) 'Damaged evidence changed.';[IO.File]::WriteAllBytes($file,$prior)
        $changed=[byte[]]$prior.Clone();$changed[[int][Math]::Floor($changed.Length/2)]=$changed[[int][Math]::Floor($changed.Length/2)] -bxor 0x01
        [IO.File]::WriteAllBytes($file,$changed);$during=Inventory;Check 'Unknown';Assert ((Inventory) -ceq $during) 'Corrupt evidence changed.';[IO.File]::WriteAllBytes($file,$prior)
    }
    Check 'DormantOnlyProven'
    Assert (-not (& $signin {param($r,$o) Test-CafeControllerReplacementPreservesStarter $r $o} $managed $fixtureRecord.owner)) 'Old replacement guard accepted the nonempty seed.'
    Assert ((Inventory) -ceq $baseline) 'Review changed exact retained pairing/controller/seed bytes.'
    'PASS: disconnected dormant classification review only; positive/partial/unknown, stale/changed/foreign evidence preserved; no authority or activation.'
}finally{
    if($old){$old.Dispose()};if($pair){$pair.Dispose()}
    $root=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($root -and $root.Parent.FullName.TrimEnd('\') -ieq $parent -and $root.Name -ceq $name -and -not ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        if(@(Get-ChildItem -LiteralPath $root.FullName -Recurse -Force|Where-Object{$_.Attributes -band [IO.FileAttributes]::ReparsePoint}).Count -eq 0){
            Remove-Item -LiteralPath $root.FullName -Recurse -Force
        }
    }
}
