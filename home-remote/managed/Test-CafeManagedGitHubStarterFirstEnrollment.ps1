
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -DisableNameChecking -PassThru -Force
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeStarterDormantSeedFixture-'+[guid]::NewGuid().ToString('N')
$testRoot=Join-Path $parent $name
$utf=[Text.UTF8Encoding]::new($false,$true)
$pair=$null
function Assert([bool]$Ok,[string]$Label){if(-not $Ok){throw $Label}}
function Hash([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
try{
    $managed=Join-Path $testRoot 'Managed'
    $remote=Join-Path $testRoot 'HomeRemote'
    [void][IO.Directory]::CreateDirectory($managed)
    [void][IO.Directory]::CreateDirectory($remote)
    $p=Join-Path $remote 'Device.json'
    [IO.File]::WriteAllText($p,'fixture pairing bytes, not a credential',$utf)
    $pair=[IO.FileStream]::new($p,'Open','Read','Read')
    $before=Hash $p
    $record=@{owner='S-1-5-21-1-2-3-1001';controller=('5'*64)}
    $version='2026.12.24.1'
    $image=[byte[]]::new(128)
    $image[0]=0x4d;$image[1]=0x5a;$image[0x3c]=0x40;$image[0x40]=0x50;$image[0x41]=0x45
    $candidate=@{Family='Starter';Version=$version;SourceSha=('4'*40);ManifestBytes=$utf.GetBytes('inert manifest bytes');
        PackageBytes=$utf.GetBytes('inert package bytes');ProofBytes=$utf.GetBytes('inert proof fixture');
        Payload=@{'CafeHomeStartBroker.exe'=$image}}
    $target=Join-Path $managed 'HomeStarter'
    function Publish($slot,[scriptblock]$check){
        & $m {param($a,$b,$r,$c,$p,$g) Publish-CafeStarterDormantSeedAtRoot $a $b $r $c $p $g} $managed $remote $record $slot $pair $check
    }
    $oldTest=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        Assert ((& $m {param($v,$dir) Prepare-CafeGitHubStarterFirstEnrollment -VerifiedHomeBoot @{} -Version $v -ReleaseDirectory $dir} $version $testRoot) -ceq 'NotAuthorized') 'Test launcher reached native enrollment.'
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$oldTest}
    Assert ((Publish $candidate {$false}) -ceq 'NotVacantOrOwned') 'No local approval resulted in provisioning.'
    Assert (-not [IO.Directory]::Exists($target)) 'No-approval path created a component.'
    $bad=$candidate.Clone();$bad.Family='Home'
    Assert ((Publish $bad {$true}) -ceq 'NotVerified') 'A Home release was accepted as a Starter seed.'
    $bad=$candidate.Clone();$bad.Payload=@{'CafeHomeStartBroker.exe'=$image;'unexpected.ps1'=$image}
    Assert ((Publish $bad {$true}) -ceq 'NotVerified') 'A foreign executable path was accepted.'
    $legacy=Join-Path $remote 'StartBroker'
    [void][IO.Directory]::CreateDirectory($legacy)
    $off=Join-Path $legacy 'StarterOff'
    [IO.File]::WriteAllText($off,'existing opt-out',$utf)
    $priorOff=Hash $off
    Assert ((Publish $candidate {$true}) -ceq 'NotVacantOrOwned') 'Historical opt-out allowed new provisioning.'
    Assert ((Hash $off) -ceq $priorOff) 'Historical opt-out changed.'
    [IO.File]::Delete($off)
    Assert ((Publish $candidate {$true}) -ceq 'NotVacantOrOwned') 'Existing legacy namespace was silently adopted.'
    [IO.Directory]::Delete($legacy,$false)
    $unpair=Join-Path $remote 'UnpairPending'
    [IO.File]::WriteAllText($unpair,'fixture',$utf)
    Assert ((Publish $candidate {$true}) -ceq 'NotVacantOrOwned') 'Pending unpair was ignored.'
    [IO.File]::Delete($unpair)

    $gate=@{Calls=0}
    $losingRoute={ $gate.Calls++; return ($gate.Calls -eq 1) }.GetNewClosure()
    Assert ((Publish $candidate $losingRoute) -ceq 'NotVacantOrOwned') 'Lost ownership during staging was ignored.'
    Assert (@([IO.Directory]::EnumerateFileSystemEntries($managed)).Count -eq 0) 'Losing ownership left a published or partial directory.'

    $gate.Calls=0
    $watch=@{Target=$target;Count=0}
    $conflict={ $watch.Count++; if($watch.Count -eq 2){[void][IO.Directory]::CreateDirectory($watch.Target)};return $true }.GetNewClosure()
    Assert ((Publish $candidate $conflict) -ceq 'NotVacantOrOwned') 'A new target that raced publication was replaced.'
    Assert (@([IO.Directory]::EnumerateFileSystemEntries($target)).Count -eq 0) 'Another owner target was overwritten.'
    [IO.Directory]::Delete($target,$false)
    $unexpected=@{Managed=$managed;Count=0;Path=$null}
    $foreign={
        $unexpected.Count++
        if($unexpected.Count -eq 2){
            $stage=[IO.Directory]::GetDirectories($unexpected.Managed,'.starter-first-*')[0]
            $unexpected.Path=Join-Path $stage 'unknown.txt'
            [IO.File]::WriteAllText($unexpected.Path,'foreign data')
        }
        return $true
    }.GetNewClosure()
    Assert ((Publish $candidate $foreign) -ceq 'UnexpectedStageInventory') 'Unknown file entered the exact dormant store.'
    Assert (([IO.File]::ReadAllText($unexpected.Path)) -ceq 'foreign data' -and -not [IO.Directory]::Exists($target)) 'Recovery erased an unknown file or published it.'
    $ok=Publish $candidate {$true}
    Assert ($ok.Status -ceq 'DormantSeedPreparedNotActivated') 'Verified disposable seed was not provisioned.'
    Assert (@([IO.Directory]::EnumerateDirectories($managed,'HomeStarter')).Count -eq 1) 'Staging root was not atomically published.'
    Assert ((Hash $p) -ceq $before) 'Pairing changed.'
    $leaf=Join-Path $target ('slots\'+$version)
    Assert (@([IO.Directory]::EnumerateFileSystemEntries($leaf)).Count -eq 5 -and
        [IO.File]::Exists((Join-Path $leaf 'starter-accepted.v1'))) 'Wrong fixed seed inventory or missing offline acceptance.'
    Assert (-not [IO.File]::Exists((Join-Path $target 'starter-enrollment.v1'))) 'Preparation authorized an active Starter.'
    Assert (-not [IO.File]::Exists((Join-Path $target 'starter-update-state.v1'))) 'Preparation altered update selection.'
    $expected=@{'cafe-starter-runtime.manifest.json'=$candidate.ManifestBytes;'cafe-starter-runtime.zip'=$candidate.PackageBytes;
                'runtime-proof.jsonl'=$candidate.ProofBytes;'CafeHomeStartBroker.exe'=$image}
    foreach($asset in $expected.Keys){
        Assert ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $leaf $asset))) -ceq [Convert]::ToBase64String($expected[$asset])) "Wrong staged bytes for $asset."
    }
    $pendingPath=Join-Path $target 'starter-first-pending.v1'
    $pending=[IO.File]::ReadAllBytes($pendingPath)
    $entropy=& $m {param($d,$o,$c,$p) ,(Get-CafeStarterSeedPendingEntropy $d $o $c $p)} $target $record.owner $record.controller $before
    $raw=[Security.Cryptography.ProtectedData]::Unprotect($pending,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $doc=$utf.GetString($raw)|ConvertFrom-Json
    Assert ($doc.scope -ceq 'CafeGitHubHomeStarterDormantSeed' -and $doc.owner -ceq $record.owner -and
        $doc.pairTag -ceq $before -and $doc.seedSha -ceq (Hash (Join-Path $leaf 'CafeHomeStartBroker.exe'))) 'Dormant receipt does not bind exact current install.'
    # Real dormant seed has an authenticated controller-bound receipt, not
    # just a placeholder file. Controller replacement must defer without
    # altering that proof, pairing or the dormant payload before enrollment.
    Assert ($doc.controller -ceq $record.controller) 'Dormant controller identity was not bound.'
    $signIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking -PassThru
    $pendingBefore=Hash $pendingPath
    Assert (-not (& $signIn {param($r,$o) Test-CafeControllerReplacementPreservesStarter $r $o} $managed $record.owner)) 'Controller replacement accepted a real verified dormant seed.'
    Assert ((Hash $pendingPath) -ceq $pendingBefore -and (Hash $p) -ceq $before) 'Controller guard changed the dormant proof or pair.'
    $badEntropy=& $m {param($d,$o,$c,$p) ,(Get-CafeStarterSeedPendingEntropy $d $o $c $p)} $target $record.owner $record.controller ('0'*64)
    $denied=$false
    try{$null=[Security.Cryptography.ProtectedData]::Unprotect($pending,$badEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
    catch{$denied=$true}
    Assert $denied 'A changed pairing opened the protected seed receipt.'
    $proofCheck={param($v,$d) if($v -ceq $version -and $d -ieq $leaf){return $candidate}}.GetNewClosure()
    function ReadPrepared($proof,$live){
        & $m {param($a,$r,$o,$f,$v,$l) Open-CafeStarterRetainedDormantAtRoot $a $r $o $f $v $l} $managed $remote $record $pair $proof $live
    }
    $retained=ReadPrepared $proofCheck {$true}
    try{
        Assert ($retained -and $retained.Status -ceq 'DormantSeedProofVerifiedHeld' -and $retained.Handles.Count -eq 5 -and
            $retained.Exe.Name -ieq (Join-Path $leaf 'CafeHomeStartBroker.exe')) 'Retained dormant proof did not bind the exact held executable.'
        $denied=$false
        try{[IO.File]::AppendAllText((Join-Path $leaf 'runtime-proof.jsonl'),'tamper')}catch{$denied=$true}
        Assert $denied 'Retained proof bytes could be replaced while held.'
    }finally{if($retained){$retained.Dispose()}}
    Assert ($null -eq (ReadPrepared {return} {$true})) 'Retained local bytes without independent proof were accepted.'
    Assert ($null -eq (ReadPrepared $proofCheck {$false})) 'Lost route held a dormant seed.'
    $proofFile=Join-Path $leaf 'runtime-proof.jsonl'
    [IO.File]::AppendAllText($proofFile,'tamper')
    Assert ($null -eq (ReadPrepared $proofCheck {$true})) 'Changed retained proof bypassed protected seed binding.'
    [IO.File]::WriteAllBytes($proofFile,$candidate.ProofBytes)
    $sticky=Join-Path $target 'StarterOff'
    [IO.File]::WriteAllText($sticky,'off',$utf)
    Assert ($null -eq (ReadPrepared $proofCheck {$true})) 'An Off dormant seed was eligible for native readiness.'
    [IO.File]::Delete($sticky) # Fixture only
    $pair.Dispose()
    [IO.File]::WriteAllText($p,'changed disposable pairing',$utf)
    $pair=[IO.FileStream]::new($p,'Open','Read','Read')
    Assert ($null -eq (ReadPrepared $proofCheck {$true})) 'Changing the pairing did not invalidate the retained dormant seed.'
    $receiptHash=Hash $pendingPath
    Assert ((Publish $candidate {$true}) -ceq 'NotVacantOrOwned') 'Repeat preparation replaced existing state.'
    Assert ((Hash $pendingPath) -ceq $receiptHash) 'Repeat preparation changed pending state.'
    'PASS: dormant seed create-only atomically published; exact approved bytes bound to current pairing; declined, legacy/Off, unpair, lost route and collisions made no change. No active receipt, process, task or live pairing was touched.'
}finally{
    if($pair){$pair.Dispose()}
    $item=Get-Item -LiteralPath $testRoot -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -ceq $name -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
