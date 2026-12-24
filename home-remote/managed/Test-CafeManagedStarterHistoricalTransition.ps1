#Requires -Version 5.1
# Disposable cross-module fixture. No installed roots, UI, task, process,
# remote registration or pairing are touched. An optional independently pinned
# archived Starter build exercises actual proof and exact dormant staging.
param([string]$ExactInputDirectory,[string]$ExactCoordinates,[string]$VerifierPath,[string]$TrustedRootPath,
      [string]$VerifierSha256,[string]$TrustedRootSha256)
Set-StrictMode -Version Latest;$ErrorActionPreference='Stop'
function Assert([bool]$Ok,[string]$Reason){if(-not $Ok){throw $Reason}}
function Hash([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$utf=[Text.UTF8Encoding]::new($false,$true)
$provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$first=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
$runtime=Import-Module (Join-Path $repo 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
# The current verified desktop historical route calls these same extracted
# file-transaction functions after authenticating its owner and Off consent.
# Do not load the historical host entry point or supply a real identity/token.
$tokens=$null;$errors=$null;$oldHost=Join-Path $repo 'home-remote/start-broker-review/Open-CafeHomeStarterPilotSettings.ps1'
$tree=[Management.Automation.Language.Parser]::ParseFile($oldHost,[ref]$tokens,[ref]$errors)
Assert ($errors.Count -eq 0) 'Historical removal source failed to parse.'
foreach($name in @('Initialize-CafePilotRemovalNative','Read-CafePilotRemovalFile','Invoke-CafePilotRemovalFiles')){
    $nodes=@($tree.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    Assert ($nodes.Count -eq 1) 'Historical removal function missing.'
    . ([scriptblock]::Create($nodes[0].Extent.Text))
}
Initialize-CafePilotRemovalNative
$exact= -not [string]::IsNullOrEmpty($ExactInputDirectory)
if($exact){
    Assert ($ExactCoordinates -cmatch '\A2026\.12\.23\.3\|[a-f0-9]{40}(?:\|[a-f0-9]{64}){3}\z' -and $VerifierSha256 -cmatch '\A[a-f0-9]{64}\z' -and $TrustedRootSha256 -cmatch '\A[a-f0-9]{64}\z' -and $VerifierPath -and $TrustedRootPath) 'Expected exact baseline and independent verifier/root pins.'
    $coords=$ExactCoordinates -split '\|';$v=$coords[0];$s=$coords[1]
    Assert (@([IO.Directory]::EnumerateFileSystemEntries($ExactInputDirectory)).Count -eq 3) 'Exact archived input inventory not closed.'
    $candidate=& $runtime {param($v,$s,$d,$g,$r,$gs,$rs,$c)
        $approval=ConvertFrom-CafeStarterPilotApproval $c
        Open-CafeGitHubRuntimeInputs -Family Starter -Version $v -MinimumVersion '2026.12.23.1' -SourceSha $s -ReleaseDirectory $d -VerifierPath $g -TrustedRootPath $r -IndependentVerifierSha256 $gs -IndependentRootSha256 $rs -ApprovedStarterPilot $approval
    } $v $s $ExactInputDirectory $VerifierPath $TrustedRootPath $VerifierSha256 $TrustedRootSha256 $ExactCoordinates
    Assert ($candidate -and $candidate.Family -ceq 'Starter' -and $candidate.Version -ceq $v -and $candidate.SourceSha -ceq $s) 'Archived actual Starter proof refused.'
}else{
    Assert (-not ($ExactCoordinates -or $VerifierPath -or $TrustedRootPath -or $VerifierSha256 -or $TrustedRootSha256)) 'Partial exact proof arguments refused.'
    $v='2026.12.23.3';$s=('a'*40);$image=[byte[]]::new(128);$image[0]=0x4d;$image[1]=0x5a;$image[0x3c]=0x40;$image[0x40]=0x50;$image[0x41]=0x45
    $candidate=@{Family='Starter';Version=$v;SourceSha=$s;ManifestBytes=$utf.GetBytes('inert manifest fixture');PackageBytes=$utf.GetBytes('inert ZIP fixture');ProofBytes=$utf.GetBytes('inert proof fixture');Payload=@{'CafeHomeStartBroker.exe'=$image}}
}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeStarterHistoricToDormant-'+[guid]::NewGuid().ToString('N');$fixture=Join-Path $parent $name
$pair=$null;$retained=$null
try{
    $managed=Join-Path $fixture 'Managed';$remote=Join-Path $fixture 'HomeRemote';$broker=Join-Path $remote 'StartBroker'
    foreach($d in @($managed,$broker)){[void][IO.Directory]::CreateDirectory($d)}
    function Write-Fixture([string]$Root,[string]$Leaf,[string]$Text){$p=Join-Path $Root $Leaf;[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p));[IO.File]::WriteAllText($p,$Text,$utf)}
    Write-Fixture $remote 'Device.json' 'synthetic fixture pairing only';Write-Fixture $remote 'HomeRemote.ps1' 'preserve normal agent';Write-Fixture $fixture 'normal-sign-in-task.xml' 'preserve normal task'
    Write-Fixture $broker 'CafeHomeStartBroker.exe' 'inert historical helper';$exePin=Hash (Join-Path $broker 'CafeHomeStartBroker.exe')
    foreach($leaf in @('starter-consent.bin','starter-scoped.json','starter-lifecycle.bin')){Write-Fixture $broker $leaf 'inert historical state'}
    $paths=@('broker\CafeHomeStartBrokerApproval.psm1','broker\CafeHomeStarterLifecycle.psm1','broker\CafeHomeStarterNative.psm1','managed\CafeManagedCore.psm1','managed\CafeManagedBootstrapProvision.psm1')
    $pins=@(foreach($leaf in $paths){$relative='AgentLifecycle\'+$leaf;Write-Fixture $broker $relative 'inert pinned module';@{Path=$leaf;Sha256=(Hash (Join-Path $broker $relative))}})
    foreach($leaf in @('starter-publisher.xml','starter-settings.json','starter-settings.sig','starter-capability.json','starter-capability.sig','foreign.txt')){Write-Fixture $broker $leaf 'preserve historical proof or foreign file'}
    $used=('UsedRequests\'+('f'*64)+'.used');Write-Fixture $broker $used 'consumed'
    $pairPath=Join-Path $remote 'Device.json';$pairHash=Hash $pairPath;$normalHash=Hash (Join-Path $remote 'HomeRemote.ps1');$taskHash=Hash (Join-Path $fixture 'normal-sign-in-task.xml')
    $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
    $record=@{owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;controller=('b'*64)}
    $target=Join-Path $managed 'HomeStarter'
    function Vacant {& $first {param($m,$r,$o) Test-CafeStarterSeedVacant $m $r $o} $managed $remote $record.owner}
    function Publish([scriptblock]$Consent){& $first {param($m,$r,$o,$c,$p,$g) Publish-CafeStarterDormantSeedAtRoot $m $r $o $c $p $g} $managed $remote $record $candidate $pair $Consent}
    $null=& $provision {param($p) Read-Artifact $p 128} (Join-Path $broker 'CafeHomeStartBroker.exe')
    Assert (-not (Vacant) -and (Publish {$true}) -ceq 'NotVacantOrOwned') 'Active historical helper allowed staging.'
    # Simulate the already-approved local Off barrier in this fixture only.
    $off=Join-Path $broker 'StarterOff';[IO.File]::WriteAllText($off,'Disabled locally.',$utf);$offHash=Hash $off
    Assert (-not (Vacant)) 'Off alone silently adopted historical residue.'
    $partial=@{Calls=0};$interrupted={param($p,$b) $partial.Calls++;if($partial.Calls -eq 2){return $false};[CafeStarterPilotRemoval]::DeleteExact($p,$b)}.GetNewClosure()
    $result=Invoke-CafePilotRemovalFiles $provision $broker $exePin $pins $interrupted
    Assert ($result -ceq 'RemovalIncomplete' -and -not (Vacant) -and (Publish {$true}) -ceq 'NotVacantOrOwned') 'Interrupted native removal unblocked enrollment.'
    $delete={param($p,$b) [CafeStarterPilotRemoval]::DeleteExact($p,$b)}
    Assert ((Invoke-CafePilotRemovalFiles $provision $broker $exePin $pins $delete) -ceq 'Removed') 'Historical native cleanup did not converge.'
    Assert ((Invoke-CafePilotRemovalFiles $provision $broker $exePin $pins $delete) -ceq 'AlreadyRemoved') 'Repeated historical cleanup did not remain idempotent.'
    Assert ((Vacant) -and (Hash $off) -ceq $offHash) 'Exact tombstone did not allow fresh setup, or was erased.'
    foreach($leaf in @('starter-publisher.xml','starter-settings.json','starter-settings.sig','starter-capability.json','starter-capability.sig','foreign.txt')){Assert ([IO.File]::ReadAllText((Join-Path $broker $leaf)) -ceq 'preserve historical proof or foreign file') 'Historical proof/foreign file changed.'}
    Assert ((Publish {$false}) -ceq 'NotVacantOrOwned' -and -not [IO.Directory]::Exists($target)) 'Historical removal was mistaken for new consent.'
    $published=Publish {$true}
    Assert ($published.Status -ceq 'DormantSeedPreparedNotActivated') 'Explicit new fixture consent failed dormant staging after cleanup.'
    $pending=Join-Path $target 'starter-first-pending.v1';$pendingHash=Hash $pending
    Assert ((Publish {$true}) -ceq 'NotVacantOrOwned' -and (Hash $pending) -ceq $pendingHash) 'Repeated staging replaced a protected seed.'
    $slot=Join-Path $target ('slots\'+$v)
    foreach($key in @('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','CafeHomeStartBroker.exe')){
        $expected=switch -CaseSensitive ($key){'cafe-starter-runtime.manifest.json'{,$candidate.ManifestBytes};'cafe-starter-runtime.zip'{,$candidate.PackageBytes};'runtime-proof.jsonl'{,$candidate.ProofBytes};default{,$candidate.Payload['CafeHomeStartBroker.exe']}}
        Assert ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $slot $key))) -ceq [Convert]::ToBase64String($expected)) 'Dormant exact candidate bytes altered.'
    }
    if($exact){
        $verify={param($version,$dir,$source) & $runtime {param($r,$v,$s,$d,$b) Open-CafePreviouslyAcceptedStarterInputs $r $v $s $d $b} $target $version $source $dir $record}.GetNewClosure()
        $retained=& $first {param($a,$b,$r,$p,$v) Open-CafeStarterRetainedDormantAtRoot $a $b $r $p $v {$true}} $managed $remote $record $pair $verify
        Assert ($retained -and $retained.Status -ceq 'DormantSeedProofVerifiedHeld' -and $retained.Version -ceq $v -and $retained.Handles.Count -eq 5) 'Actual archived retained proof did not reopen.'
    }
    foreach($leaf in @('starter-enrollment.v1','starter-scoped.v1','starter-update-state.v1','starter-heartbeat.v1')){Assert (-not [IO.File]::Exists((Join-Path $target $leaf))) 'Dormant preparation activated or enrolled a component.'}
    Assert ((Hash $pairPath) -ceq $pairHash -and (Hash (Join-Path $remote 'HomeRemote.ps1')) -ceq $normalHash -and (Hash (Join-Path $fixture 'normal-sign-in-task.xml')) -ceq $taskHash -and (Hash $off) -ceq $offHash) 'Normal pairing/task or historical Off changed.'
    if($exact){'PASS: actual archived .23.3 proof; same Windows owner disposable historical native cleanup, repeated tombstone, exact dormant staging and retained proof; no activation.'}
    else{'PASS: synthetic same-owner historical native cleanup, interrupted and repeated Off barrier, explicit fresh dormant staging; no activation.'}
}finally{
    if($retained){$retained.Dispose()};if($pair){$pair.Dispose()}
    $root=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($root -and $root.Parent.FullName.TrimEnd('\') -ieq $parent -and $root.Name -ceq $name -and -not ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        $unsafe=@(Get-ChildItem -LiteralPath $root.FullName -Recurse -Force|Where-Object {$_.Attributes -band [IO.FileAttributes]::ReparsePoint})
        if($unsafe.Count -eq 0){Remove-Item -LiteralPath $root.FullName -Recurse -Force}
    }
}
