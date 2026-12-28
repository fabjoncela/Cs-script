#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dir=Join-Path $base ('CafeStarterFirstUseAuthority-'+[guid]::NewGuid().ToString('N'))
$held=[Collections.Generic.List[IO.FileStream]]::new()
function Assert([bool]$Ok,[string]$Label){if(-not $Ok){throw $Label}}
try{
    $managed=Join-Path $dir 'Managed';$remote=Join-Path $dir 'HomeRemote';$slot=Join-Path $dir 'slot'
    foreach($p in @($managed,$remote,$slot)){$null=[IO.Directory]::CreateDirectory($p)}
    [IO.File]::WriteAllText((Join-Path $dir 'DeviceSettings.json'),'{"Environment":"HomePC"}')
    [IO.File]::WriteAllText((Join-Path $remote 'Device.json'),'inert opaque fixture')
    $agent=Join-Path $slot 'HomeRemote.ps1';$launcher=Join-Path $slot 'cafe.bat'
    foreach($p in @($agent,$launcher)){[IO.File]::WriteAllText($p,'inert fixture');$held.Add([IO.FileStream]::new($p,'Open','Read','Read'))}
    $handoff=[IO.FileStream]::new((Join-Path $managed 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $record=@{owner=$owner;controller=('a'*64)}
    $state=@{Route=$true}
    $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';HandoffLock=$handoff;Record=$record;StillOwnsRoute={$state.Route}.GetNewClosure()
        Slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Home';AgentPath=$agent;LauncherPath=$launcher;Handles=$held.AsReadOnly()}}
    $sign=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
    # Exercise the actual frozen-style local entry's early refusal. Test mode
    # forbids live diagnostic writes; capture only bounded information records.
    $previousTest=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        $out=@(& $sign {Invoke-CafeManagedStarterFirstUseSettings $null $null -PreparePilot} 6>&1)
        Assert (@($out|Where-Object {$_ -is [string] -and $_ -ceq 'NotAuthorized'}).Count -eq 1) 'Early first-use refusal changed.'
        Assert (@($out|Where-Object {$_ -is [Management.Automation.InformationRecord] -and $_.MessageData -match 'StarterPreparePilot BootGate NotAuthorized$'}).Count -eq 1) 'Early refusal missing fixed diagnostic.'
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$previousTest}
    # Capture before nested imports, as production does. Do not show any native dialog.
    $startup=& $sign {$ExecutionContext.InvokeCommand.GetCommand('Get-CafeHomeStartupPreferenceFromBoot',[Management.Automation.CommandTypes]::Function)}
    $stage=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
    $activation=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterActivation.psm1') -PassThru -DisableNameChecking
    $diagnostic=@{Reason='NotChecked';Failure=$null}
    $gate=& $sign {param($s,$m,$b,$c,$r,$p,$d) New-CafeStarterFirstUseAuthorityGate $s $m $b $c $r $p $d} $startup $stage $boot @{Root=$managed} $record (Join-Path $managed 'HomeStarter') $diagnostic
    # An actual native guard may refuse if CI shell is elevated or gaming.
    # Compare the same held authority called directly, require no false positive.
    $reference=& $stage {param($b,$c,$r) Test-CafeStarterSeedAuthority $b $c $r} $boot @{Root=$managed} $record
    $got=& $gate
    Assert ($got -is [bool] -and $got -eq $reference) 'Captured authority closure differs from direct native guard.'
    if($reference){Assert ($diagnostic.Reason -ceq 'Ready') 'Ready reason absent.'}
    else{Assert ($diagnostic.Reason -cin @('BootLeaseRejected','HeldRuntimeRejected','OwnerRejected','DesktopNotIdle','HomeModeRejected','SeedNotVacantOrBound')) 'Native refusal was swallowed or converted into error.'}
    $state.Route=$false
    Assert ((& $gate) -eq $false -and $diagnostic.Reason -ceq 'StartupPreferenceChanged') 'Lost owner route did not close the captured gate.'
    $state.Route=$true
    [IO.File]::WriteAllText((Join-Path $remote 'UnpairPending'),'inert unpair blocker')
    Assert ((& $gate) -eq $false -and (-not $reference -or $diagnostic.Reason -ceq 'SeedNotVacantOrBound')) 'Unpair marker did not block authority.'
    # A bad closure cannot make a true-looking nonboolean result pass.
    $bad=New-Module -ScriptBlock {function Test-CafeStarterSeedAuthority {return @($false,$true)};Export-ModuleMember -Function @()}
    $badGate=& $sign {param($s,$m,$b,$c,$r,$p,$d) New-CafeStarterFirstUseAuthorityGate $s $m $b $c $r $p $d} $startup $bad $boot @{Root=$managed} $record (Join-Path $managed 'HomeStarter') $diagnostic
    Assert ((& $badGate) -eq $false -and $diagnostic.Reason -ceq 'SeedAuthorityRejected') 'Nonboolean closure result authorized.'
    # Actual production verifier closure in the controller module, with an
    # isolated in-memory proof fixture. A local accepted build-only seed is
    # not sufficient; the exact version and source must now be immutable.
    $fixture=New-Module -ScriptBlock {
        $script:mode='Published';$script:calls=@(0,0)
        function Open-CafePreviouslyAcceptedStarterInputs($r,$v,$s,$p,$b){
            $script:calls[0]++;if($script:mode -ceq 'MissingLocal'){return}
            [pscustomobject]@{Family='Starter';Version=$v;SourceSha=$s}
        }
        function Open-CafeVerifiedImmutableStarterInputs($Version,$MinimumVersion,$ReleaseDirectory,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256){
            $script:calls[1]++;if($script:mode -ceq 'Unpublished'){return}
            [pscustomobject]@{Family='Starter';Version=$(if($script:mode -ceq 'WrongVersion'){'2026.12.24.99'}else{$Version});SourceSha=$(if($script:mode -ceq 'WrongSource'){'f'*40}else{'b'*40})}
        }
        Export-ModuleMember -Function @()
    }
    $fixtureRecord=@{verifierPath='fixture';rootPath='fixture';verifier=('a'*64);root=('b'*64)}
    $verify=& $sign {param($m,$r,$b) New-CafeProductionStarterDormantVerifier $m $r $b} $fixture (Join-Path $managed 'HomeStarter') $fixtureRecord
    foreach($kind in 'Published','Unpublished','MissingLocal','WrongVersion','WrongSource'){
        & $fixture {param($k) $script:mode=$k;$script:calls=@(0,0)} $kind
        $result=& $verify '2026.12.24.19' (Join-Path $slot 'fixture') ('b'*40)
        $counts=& $fixture {,$script:calls}
        if($kind -ceq 'Published'){Assert ($result -and $result.Version -ceq '2026.12.24.19' -and $result.SourceSha -ceq ('b'*40) -and $counts[1] -eq 1) 'Published exact seed refused.'}
        else{Assert (-not $result -and $counts[0] -eq 1 -and $counts[1] -eq $(if($kind -ceq 'MissingLocal'){0}else{1})) 'Unpublished, missing, or changed seed accepted.'}
    }
    $publicOffer=[pscustomobject]@{Version='2026.12.24.19';SourceSha=('b'*40);ManifestSha=('a'*64);PackageSha=('b'*64);ProofSha=('c'*64);SeedSha=('d'*64)}
    $heldSeed=[pscustomobject]@{Status='DormantSeedProofVerifiedHeld';Family='Starter';Version=$publicOffer.Version;SourceSha=$publicOffer.SourceSha;ExeSha=$publicOffer.SeedSha;
        Receipt=@{manifestSha=$publicOffer.ManifestSha;packageSha=$publicOffer.PackageSha;proofSha=$publicOffer.ProofSha;seedSha=$publicOffer.SeedSha}}
    Assert (& $sign {param($o,$s) Test-CafeExactStarterOfferMatch $o $s} $publicOffer $heldSeed) 'Exact public offer did not match retained seed.'
    foreach($leaf in 'manifestSha','packageSha','proofSha','seedSha'){
        $prior=$heldSeed.Receipt[$leaf];$heldSeed.Receipt[$leaf]='e'*64
        Assert (-not (& $sign {param($o,$s) Test-CafeExactStarterOfferMatch $o $s} $publicOffer $heldSeed)) 'Changed exact digest accepted after consent.'
        $heldSeed.Receipt[$leaf]=$prior
    }
    $heldSeed.Version='2026.12.24.20';Assert (-not (& $sign {param($o,$s) Test-CafeExactStarterOfferMatch $o $s} $publicOffer $heldSeed)) 'Different version accepted after consent.'
    $heldSeed.Version=$publicOffer.Version;$heldSeed.SourceSha='f'*40;Assert (-not (& $sign {param($o,$s) Test-CafeExactStarterOfferMatch $o $s} $publicOffer $heldSeed)) 'Different source accepted after consent.'
    $publicOffer|Add-Member NoteProperty Extra 'untrusted';Assert (-not (& $sign {param($o) Test-CafeExactStarterOffer $o} $publicOffer)) 'Unexpected offer coordinate accepted.'
    # Review-only harness supplies coordinates; ordinary settings never does.
    # Synthetic proof module verifies both the exact unpublished approval and
    # the already held dormant proof without touching a genuine endpoint.
    $reviewProof=New-Module -ScriptBlock {
        $script:mode='Reviewed';$script:called=0
        function ConvertFrom-CafeStarterPilotApproval($Coordinates){if($Coordinates -ceq 'fixture-review'){return @{Version='2026.12.24.19';SourceSha=('b'*40);ManifestSha256=('a'*64);PackageSha256=('b'*64);ProofSha256=('c'*64)}}}
        function Test-CafeUnpublishedStarterReviewTag($Version){return ($script:mode -ceq 'Reviewed' -and $Version -ceq '2026.12.24.19')}
        function Open-CafePreviouslyAcceptedStarterInputs($r,$v,$s,$p,$b){[pscustomobject]@{Family='Starter';Version=$v;SourceSha=$s}}
        function Open-CafeGitHubRuntimeInputs($Family,$Version,$MinimumVersion,$SourceSha,$ReleaseDirectory,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256,$ApprovedStarterPilot){
            $script:called++;if($Family -ceq 'Starter' -and $ApprovedStarterPilot.Version -ceq $Version -and $ApprovedStarterPilot.SourceSha -ceq $SourceSha){return [pscustomobject]@{Family=$Family;Version=$Version;SourceSha=$SourceSha}}
        }
        Export-ModuleMember -Function @()
    }
    $approval=& $sign {param($m) Get-CafeReviewedStarterApproval $m 'fixture-review'} $reviewProof
    Assert ($approval.Version -ceq '2026.12.24.19' -and $approval.SourceSha -ceq ('b'*40)) 'Exact unpublished review approval refused.'
    Assert (-not (& $sign {param($m) Get-CafeReviewedStarterApproval $m 'wrong'} $reviewProof)) 'Unreviewed coordinates accepted.'
    & $reviewProof {$script:mode='Published'}
    Assert (-not (& $sign {param($m) Get-CafeReviewedStarterApproval $m 'fixture-review'} $reviewProof)) 'Published or unconfirmed candidate admitted to unpublished trial.'
    $reviewVerifier=& $sign {param($m,$r,$b,$a) New-CafeReviewedStarterDormantVerifier $m $r $b $a} $reviewProof (Join-Path $managed 'HomeStarter') $fixtureRecord $approval
    Assert ([bool](& $reviewVerifier '2026.12.24.19' (Join-Path $slot 'fixture') ('b'*40))) 'Exact reviewed retained proof refused.'
    Assert (-not (& $reviewVerifier '2026.12.24.20' (Join-Path $slot 'fixture') ('b'*40))) 'Different review version accepted.'
    Assert (-not (& $reviewVerifier '2026.12.24.19' (Join-Path $slot 'fixture') ('f'*40))) 'Different review source accepted.'
    Assert ((& $reviewProof {$script:called}) -eq 1) 'Wrong review inputs reached proof verifier.'
    $reviewDir=Join-Path (Join-Path $dir 'StarterReviewInput') ('a'*32)
    $null=[IO.Directory]::CreateDirectory($reviewDir)
    foreach($leaf in 'cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl'){[IO.File]::WriteAllText((Join-Path $reviewDir $leaf),'inert')}
    Assert ((& $sign {param($c,$p) Get-CafeReviewedStarterInputDirectory $c $p} @{Root=$managed} $reviewDir) -ieq $reviewDir) 'Fixed review artifact directory refused.'
    Assert (-not (& $sign {param($c,$p) Get-CafeReviewedStarterInputDirectory $c $p} @{Root=$managed} $slot)) 'Arbitrary review directory accepted.'
    [IO.File]::WriteAllText((Join-Path $reviewDir 'unexpected'),'inert')
    Assert (-not (& $sign {param($c,$p) Get-CafeReviewedStarterInputDirectory $c $p} @{Root=$managed} $reviewDir)) 'Unexpected review inventory admitted.'
    $callbacks=& $sign {
        $entry=(Get-Command Invoke-CafeGitHubHomeTrayFromVerifiedBoot -CommandType Function).ScriptBlock.Ast
        $setup=Get-Command Invoke-CafeManagedStarterFirstUseSettings -CommandType Function
        $Boot=$null
        foreach($name in 'pilotEntry','reviewTrialEntry'){
            $bind=@($entry.FindAll({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left -is [Management.Automation.Language.VariableExpressionAst] -and $n.Left.VariablePath.UserPath -ceq $name},$true))
            if($bind.Count -ne 1){throw 'Missing exact private review callback.'}
            . ([scriptblock]::Create($bind[0].Extent.Text))
            Get-Variable -Name $name -ValueOnly
        }
    }
    $priorTest=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        foreach($cb in $callbacks){
            $result=@(& $cb $null 'fixture-review' 6>&1)
            Assert (@($result|Where-Object {$_ -is [string] -and $_ -ceq 'NotAuthorized'}).Count -eq 1) 'Private review callback did not preserve ordinary owner gate.'
        }
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$priorTest}
    $trayBinding=& $sign {(Get-Command Invoke-CafeGitHubHomeTrayFromVerifiedBoot -CommandType Function).ScriptBlock.Ast.Extent.Text}
    Assert ($trayBinding.Contains('NoteProperty StarterReviewPrepare') -and -not $trayBinding.Contains('NoteProperty StarterPreparePilot') -and -not $trayBinding.Contains('$Boot.StarterPreparePilot=')) 'Old retained Agent would expose the retired coordinate button.'
    Assert (-not (Get-Command Open-CafeGitHubRuntimeInputs -ErrorAction SilentlyContinue)) 'Private mock exported runtime reader into shared CI session.'
    'PASS: private exact review approval, retained proof/source/version and fixed input directory; no real artifact or live setup.'
    $first=& $sign {(Get-Command Invoke-CafeManagedStarterFirstUseSettings -CommandType Function).ScriptBlock.Ast.Extent.Text}
    $preflight=$first.IndexOf("`$phase='ReleasePreflight'");$discovery=$first.IndexOf('Save-CafeImmutableStarterFirstInputs',$preflight)
    $noRelease=$first.IndexOf("return 'VerifiedReleaseUnavailable'",$discovery);$consent=$first.IndexOf("'Enable Home Starter','YesNo','Question','Button2'",$noRelease)
    $commit=$first.IndexOf('Complete-CafeHistoricalStarterSetupConsent',$consent);$stage=$first.IndexOf('Prepare-CafeGitHubStarterFirstEnrollment',$commit);$activate=$first.IndexOf('Invoke-CafeManagedStarterLocalSetup',$stage)
    Assert ($preflight -gt 0 -and $preflight -lt $discovery -and $discovery -lt $noRelease -and $noRelease -lt $consent -and $consent -lt $commit -and $commit -lt $stage -and $stage -lt $activate) 'Production consent, proof, and enrollment order changed.'
    Assert ($first.IndexOf('InputBox') -lt 0 -and $first.IndexOf('FolderBrowserDialog') -lt 0 -and $first.Substring($preflight).IndexOf('ApprovedUnpublishedPilot') -lt 0) 'Owner-facing manual coordinate or override present.'
    $trialConsent=$first.IndexOf("'Run exact Home Starter review trial','YesNo','Question','Button2'")
    Assert ($trialConsent -gt $preflight -and $trialConsent -lt $consent -and $first.IndexOf('Test-CafeUnpublishedStarterReviewTag',$trialConsent) -lt $consent) 'Private reviewed trial lacks its distinct default-No and unpublished recheck.'
    $uiFile=Join-Path $PSScriptRoot '../HomeRemote.ps1'
    $uiAst=[Management.Automation.Language.Parser]::ParseFile($uiFile,[ref]$null,[ref]$null)
    $ui=($uiAst.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeRemoteSettings'},$true)).Extent.Text
    Assert ($ui.Contains("`$starterButton.Text='Enable Home Starter'") -and $ui.Contains('StarterSetup $form') -and -not $ui.Contains('StarterPreparePilot') -and -not $ui.Contains('StarterReviewedPilotTrial') -and -not $ui.Contains('Prepare Starter pilot')) 'Production Settings exposes advanced coordinate workflow.'
    'PASS: existing paired authority, exact published dormant verifier, release-before-single-consent and no production coordinate entry. Inert proof fixture only.'
    'PASS: native first-use authority captured across actual nested module imports; direct guard agreed (ready='+$reference+'); lost route/unpair/nonboolean refused. No modal, startup or pairing changed.'
}finally{
    foreach($file in $held){$file.Dispose()}
    if(Get-Variable handoff -ErrorAction SilentlyContinue){if($handoff){$handoff.Dispose()}}
    if([IO.Directory]::Exists($dir) -and [IO.Path]::GetDirectoryName($dir) -ieq $base -and [IO.Path]::GetFileName($dir) -cmatch '\ACafeStarterFirstUseAuthority-[a-f0-9]{32}\z'){
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
}
