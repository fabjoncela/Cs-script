#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Home17ArtifactDirectory,
      [Parameter(Mandatory)][string]$Home19ArtifactDirectory,
      [Parameter(Mandatory)][string]$Independent20ArtifactDirectory,
      [Parameter(Mandatory)][string]$VerifierPath,
      [Parameter(Mandatory)][string]$TrustedRootPath,
      [Parameter(Mandatory)][ValidateSet('DisposableOnly')][string]$Scope,[string]$ExpectedOwnerSid,[switch]$ResultJson,[string]$Auto49ReviewExecutable,[string]$HistoricalReviewSource,[string]$Auto49ReviewSha256)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($ExpectedOwnerSid){
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{
        if($ExpectedOwnerSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $identity.User.Value -cne $ExpectedOwnerSid -or
           $identity.IsSystem -or ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
           $env:GH_TOKEN -or $env:GITHUB_TOKEN){throw 'Disposable hosted standard-user identity missing.'}
        $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
        $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
        if(-not $profile -or -not $temp.StartsWith($profile.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Disposable temporary path is outside isolated owner profile.'}
    }finally{$identity.Dispose()}
}
# Genuine reviewed artifacts and native local-profile mechanics; no production
# root, existing user shortcut, pairing, Home task, controller execution,
# public release or real user consent. The Home authority inputs in this
# isolated review are inert fixture digests, not a paired acceptance receipt.
$install=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$proof=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterIndependentProof.psm1') -PassThru -DisableNameChecking
$enrollment=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterEnrollmentReview.psm1') -PassThru -DisableNameChecking
$selection=& $enrollment {$script:Selection}
$trust=& $install {$script:Trust}
$verifierSha='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
$rootSha='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$legacy=[ordered]@{family='Home';version='2026.12.24.17';source='e1b31205b7c4f3648d8d0b21d524a42f2368a692';companion='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103';proof='f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa'}
$home19=[ordered]@{family='Home';version='2026.12.24.19';source='a3323f66df81db23c45a3857ba7a2725e009bb72';companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'}
$independent=[ordered]@{family='ControlCenter';version='2026.12.24.20';source='0795b7cd9282787942d2544cf980adb0000d6f00';companion=$home19.companion;proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'}
$leases=[Collections.Generic.List[IO.FileStream]]::new()
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterUpdateReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$lock=$null;$owned=$null
function Check($ok,[string]$message){if(-not $ok){throw $message}}
function Hold-Exact([string]$Path,[string]$Name,[int]$Limit,[string]$Hash){
    & $trust {param($p,$n,$l,$h,$holds) Hold-CafeAttestedInput $p $n $l $h $holds} $Path $Name $Limit $Hash $leases
}
function Open-FamilyAssets([string]$Dir,$Coordinate){
    $asset=Join-Path $Dir 'CafeControlCenter.ps1';$bundle=Join-Path $Dir 'control-center-proof.jsonl'
    $null=Hold-Exact $asset 'CafeControlCenter.ps1' 128KB $Coordinate.companion
    $null=Hold-Exact $bundle 'control-center-proof.jsonl' 4MB $Coordinate.proof
    if($Coordinate.family -ceq 'Home'){
        $bytes=& $install {
            param($i,$p,$b,$v,$r,$vh,$rh)
            ,(Read-CenterVerifiedAsset Home $i.version $i.source $p $b $v $r $vh $rh $i.companion)
        } $Coordinate $asset $bundle $VerifierPath $TrustedRootPath $verifierSha $rootSha
        return @{Asset=$asset;Proof=$bundle;Bytes=$bytes}
    }
    $verified=Test-CafeCenterIndependentReleaseProof -Version $Coordinate.version -MinimumVersion $home19.version -ApprovedSourceSha $Coordinate.source -CompanionPath $asset -ProofPath $bundle -VerifierPath $VerifierPath -TrustedRootPath $TrustedRootPath -IndependentVerifierSha256 $verifierSha -IndependentRootSha256 $rootSha -ApprovedCompanionSha256 $Coordinate.companion -ApprovedProofSha256 $Coordinate.proof
    Check ($verified.Status -ceq 'IndependentControlCenterVerifiedReviewOnly') 'Genuine independent proof did not verify.'
    return @{Asset=$asset;Proof=$bundle;Bytes=[IO.File]::ReadAllBytes($asset)}
}
function Get-HeldHash([IO.FileStream]$Stream){
    $Stream.Position=0;$sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Stream)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose();$Stream.Position=0}
}
function Invoke-DisposableNativeConsent([bool]$ClickYes){
    # Native default-No dialog behavior, no visible window or taskbar and
    # no interaction with real user's desktop. ClickYes simulates an
    # explicit affirmative selection inside this isolated test only.
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form=[Windows.Forms.Form]::new()
    $yes=[Windows.Forms.Button]::new();$no=[Windows.Forms.Button]::new();$timer=[Windows.Forms.Timer]::new()
    try{
        $form.Text='Disposable independent enrollment review';$form.Opacity=0;$form.ShowInTaskbar=$false
        $form.StartPosition='Manual';$form.Location=[Drawing.Point]::new(-2000,-2000)
        $yes.Text='Yes';$yes.DialogResult=[Windows.Forms.DialogResult]::Yes
        $no.Text='No';$no.DialogResult=[Windows.Forms.DialogResult]::No
        $yes.Location=[Drawing.Point]::new(10,10);$no.Location=[Drawing.Point]::new(110,10)
        $form.Controls.Add($yes);$form.Controls.Add($no)
        $form.AcceptButton=$no;$form.CancelButton=$no
        Check ([object]::ReferenceEquals($form.AcceptButton,$no) -and [object]::ReferenceEquals($form.CancelButton,$no)) 'Enrollment does not default to No.'
        $form.Add_Shown({if($ClickYes){$yes.PerformClick()}else{$form.AcceptButton.PerformClick()}}.GetNewClosure())
        $timer.Interval=5000; $timer.Add_Tick({$form.DialogResult=[Windows.Forms.DialogResult]::No;$form.Close()}.GetNewClosure());$timer.Start()
        $result=$form.ShowDialog()
        return ($result -eq [Windows.Forms.DialogResult]::Yes)
    }finally{$timer.Stop();$timer.Dispose();$form.Dispose()}
}
try{
    $null=Hold-Exact $VerifierPath 'gh.exe' 128MB $verifierSha
    $null=Hold-Exact $TrustedRootPath 'trusted-root.jsonl' 2MB $rootSha
    if($Auto49ReviewExecutable){
        # The future controller source pins a different companion. Use the
        # exact reviewed historical d908da native binding reader that
        # originally selected .19. Hold both module source leaves; do not
        # replace or loosen the future compiled pin.
        $oldRoot=[IO.Path]::GetFullPath($HistoricalReviewSource)
        $tempBase=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
        Check ($oldRoot -ieq $HistoricalReviewSource -and $oldRoot.StartsWith($tempBase,[StringComparison]::OrdinalIgnoreCase)) 'Historical source must be isolated under temporary root.'
        $oldInstaller=Join-Path $oldRoot 'launcher\control-center\CafeControlCenterInstall.psm1'
        $oldAttestation=Join-Path $oldRoot 'launcher\managed\CafeManagedInstallerAttestation.psm1'
        $null=Hold-Exact $oldInstaller 'CafeControlCenterInstall.psm1' 128KB 'cc68377284079a25fba8819ed9e793bfc85a60c464a43249cd56953202266aec'
        $null=Hold-Exact $oldAttestation 'CafeManagedInstallerAttestation.psm1' 128KB 'b23fc6b24f8ba09b7ea4bc27f3f09e281ffd4a4216803d3d54c7135df096417c'
        $install=Import-Module $oldInstaller -DisableNameChecking -PassThru
    }elseif($HistoricalReviewSource -or $Auto49ReviewSha256){throw 'Historical source and unsigned executable pin only for explicit V4 interoperability review.'}
    $assets17=Open-FamilyAssets $Home17ArtifactDirectory $legacy
    $assets19=Open-FamilyAssets $Home19ArtifactDirectory $home19
    $assets20=Open-FamilyAssets $Independent20ArtifactDirectory $independent
    $h19=& $install {param($b) Get-CenterInstallDigest $b} $assets19.Bytes
    $h20=& $install {param($b) Get-CenterInstallDigest $b} $assets20.Bytes
    Check ($h19 -ceq $home19.companion -and $h20 -ceq $h19 -and $assets19.Bytes.Length -eq $assets20.Bytes.Length) 'Exact original and independent script bytes differ.'
    $profile=Join-Path $root 'profile';$programs=Join-Path $root 'Programs'
    $null=[IO.Directory]::CreateDirectory($profile);$null=[IO.Directory]::CreateDirectory($programs)
    $baseStatus=& $install {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $profile $programs $assets17.Bytes $legacy.companion
    Check ($baseStatus -ceq 'Installed') 'Genuine legacy baseline did not install in disposable profile.'
    $switchStatus=& $install {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $profile $programs $assets19.Bytes $home19.companion $assets17.Bytes $legacy.companion
    Check ($switchStatus -ceq 'Selected') 'Genuine same-family selected companion switch failed.'
    $owned=& $install {param($r,$p) Open-CenterBindingSelection $r $p} $profile $programs
    $shortHash=Get-HeldHash $owned.LinkHeld;$slotHash=Get-HeldHash $owned.Held
    Check ($slotHash -ceq $independent.companion -and $owned.Path.EndsWith("\Slots\$($home19.companion)\CafeControlCenter.ps1",[StringComparison]::OrdinalIgnoreCase)) 'Exact native selected slot not owned.'
    $center=Join-Path $profile 'ControlCenter';$base=Join-Path $center 'CafeControlCenter.ps1'
    Check ((Get-FileHash -LiteralPath $base).Hash.ToLowerInvariant() -ceq $legacy.companion) 'Original pinned base changed.'
    # Retain both original Home proofs and independent proof, no overwrite.
    $history=Join-Path $root 'original-family-proof';$null=[IO.Directory]::CreateDirectory($history)
    foreach($x in @(@{id=$legacy;assets=$assets17},@{id=$home19;assets=$assets19})){
        $dest=Join-Path $history $x.id.version;$null=[IO.Directory]::CreateDirectory($dest)
        [IO.File]::Copy($x.assets.Asset,(Join-Path $dest 'CafeControlCenter.ps1'),$false)
        [IO.File]::Copy($x.assets.Proof,(Join-Path $dest 'control-center-proof.jsonl'),$false)
    }
    $targetProof=Join-Path ([IO.Path]::GetDirectoryName($owned.Path)) 'control-center-proof.jsonl'
    [IO.File]::Copy($assets20.Proof,$targetProof,$false)
    Check ((Get-FileHash -LiteralPath $targetProof).Hash.ToLowerInvariant() -ceq $independent.proof) 'Retained independent proof differs.'
    $retainedHomeProof=Join-Path $history ($home19.version+'\control-center-proof.jsonl')
    $null=Hold-Exact $retainedHomeProof 'control-center-proof.jsonl' 4MB $home19.proof
    $null=Hold-Exact $targetProof 'control-center-proof.jsonl' 4MB $independent.proof
    # Verify both families again against the actual held installed fixture
    # slot, not just downloaded files. A different family proof with these
    # identical payload bytes must still fail the independent source policy.
    $selectedHome=& $install {param($i,$p,$b,$v,$r,$vh,$rh) ,(Read-CenterVerifiedAsset Home $i.version $i.source $p $b $v $r $vh $rh $i.companion)} $home19 $owned.Path $retainedHomeProof $VerifierPath $TrustedRootPath $verifierSha $rootSha
    Check ((& $install {param($b) Get-CenterInstallDigest $b} $selectedHome) -ceq $slotHash) 'Held installed original-family proof rejected.'
    $verify=@{Version=$independent.version;MinimumVersion=$home19.version;ApprovedSourceSha=$independent.source;CompanionPath=$owned.Path;ProofPath=$targetProof;VerifierPath=$VerifierPath;TrustedRootPath=$TrustedRootPath;IndependentVerifierSha256=$verifierSha;IndependentRootSha256=$rootSha;ApprovedCompanionSha256=$slotHash;ApprovedProofSha256=$independent.proof}
    Check ((Test-CafeCenterIndependentReleaseProof @verify).Status -ceq 'IndependentControlCenterVerifiedReviewOnly') 'Held installed independent proof rejected.'
    $wrong=$verify.Clone();$wrong.ProofPath=$retainedHomeProof;$wrong.ApprovedProofSha256=$home19.proof
    $deniedFamily=$false;try{$null=Test-CafeCenterIndependentReleaseProof @wrong}catch{$deniedFamily=$true}
    Check $deniedFamily 'Genuine original Home proof relabeled independent.'
    foreach($heldPath in @($owned.Path,$owned.LinkHeld.Name,$targetProof)){
        $probe=$null;$blocked=$false
        try{$probe=[IO.FileStream]::new($heldPath,'Open','Write','Read')}catch [IO.IOException]{$blocked=$true}
        finally{if($probe){$probe.Dispose()}}
        Check $blocked 'Expected selected held input to deny write sharing.'
    }
    # Inert fixture authority: do not read or emulate the user's actual pair,
    # task or controller. This is a native disposable receipt test only.
    $anchor=[ordered]@{mode='Home';baseline=$home19;shortcut=$shortHash;verifier=$verifierSha;root=$rootSha;binding=('1'*64);pair=('2'*64);controller=('3'*64);capabilities=('4'*64);host=('5'*64)}
    $c=& $enrollment {param($r) Get-EnrollmentReviewContext $r} $root
    $j=& $selection {param($r) Get-CenterReviewContext $r} $root
    $lock=[IO.FileStream]::new($c.Lock,'CreateNew','ReadWrite','None')
    $initial=& $selection {param($j,$l,$a) New-CenterReviewSelection $j $l $a.baseline $a.mode $a.verifier $a.root $a.binding $a.shortcut} $j $lock $anchor
    $no=Invoke-DisposableNativeConsent $false
    $denied=& $enrollment {param($c,$l,$a,$y) New-EnrollmentReview $c $l $a $y} $c $lock $anchor $no
    Check (-not $no -and $denied -ceq 'NotAuthorized' -and -not [IO.File]::Exists($c.File)) 'Native default-No created receipt.'
    $yes=Invoke-DisposableNativeConsent $true
    $consent=& $enrollment {param($c,$l,$a,$y) New-EnrollmentReview $c $l $a $y} $c $lock $anchor $yes
    Check ($yes -and $consent.State.allowed) 'Explicit simulated local Yes did not create protected receipt.'
    $adopt=& $enrollment {param($c,$l,$a,$i,$s,$y) Adopt-EnrollmentReviewSameBytes $c $l $a $i $s $y} $c $lock $anchor $independent $shortHash $yes
    Check ($adopt.State.active.family -ceq 'ControlCenter' -and $adopt.State.active.companion -ceq $slotHash -and $adopt.State.active.proof -ceq $independent.proof -and $adopt.State.shortcut -ceq $shortHash -and -not $adopt.State.pending) 'Native same-byte protected adoption failed.'
    $lock.Dispose();$lock=[IO.FileStream]::new($c.Lock,'Open','ReadWrite','None')
    $same=& $enrollment {param($c,$l,$a,$i,$s,$y) Adopt-EnrollmentReviewSameBytes $c $l $a $i $s $y} $c $lock $anchor $independent $shortHash $yes
    Check ($same -ceq 'AlreadyAdopted') 'Same-byte enrollment did not recover idempotently.'
    Check ((Get-HeldHash $owned.LinkHeld) -ceq $shortHash -and (Get-HeldHash $owned.Held) -ceq $slotHash -and
        (Get-FileHash -LiteralPath $base).Hash.ToLowerInvariant() -ceq $legacy.companion -and
        (Get-FileHash -LiteralPath (Join-Path $history ($home19.version+'\control-center-proof.jsonl'))).Hash.ToLowerInvariant() -ceq $home19.proof) 'Original base, selected link/payload or original proof changed.'
    Check (-not [IO.Directory]::Exists((Join-Path $profile 'Managed')) -and -not [IO.Directory]::Exists((Join-Path $profile 'HomeRemote'))) 'Unexpected actual Home state touched.'
    # Isolated optional interoperability exercise: the existing disposable
    # proof/selection test above is complete. The producer model consumes its
    # actual held bytes and native fixture consent, not real owner authority.
    if($Auto49ReviewExecutable){
        $v4=Import-Module (Join-Path $PSScriptRoot '../managed/CafeManagedHomeControllerCenterRebind.psm1') -DisableNameChecking -PassThru
        $inventory=Import-Module (Join-Path $PSScriptRoot '../managed/CafeCenterResourceContractReview.psm1') -DisableNameChecking -PassThru
        $exeFull=[IO.Path]::GetFullPath($Auto49ReviewExecutable)
        $tempBase=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
        Check ($exeFull -ieq $Auto49ReviewExecutable -and $exeFull.StartsWith($tempBase,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($exeFull) -ceq 'CafeManagedUpdateHost.exe') 'Review executable must be isolated and fixed-name.'
        $null=Hold-Exact $exeFull 'CafeManagedUpdateHost.exe' 8MB $Auto49ReviewSha256
        $assembly=[Reflection.Assembly]::ReflectionOnlyLoadFrom($exeFull)
        Check (& $inventory {param($names) Test-CafeCenterReviewedControllerInventory Auto49 $names} $assembly.GetManifestResourceNames()) 'Exact closed Auto49 inventory required.'
        # Retain the verified prior Home family proof at the V4 fixed location.
        # The actual slot/proof/shortcut were independently held above.
        $slot=Split-Path -Parent $owned.Path
        $historyDir=Join-Path $slot ('HomeBaseline\'+$home19.version)
        $null=[IO.Directory]::CreateDirectory($historyDir)
        $historyFile=Join-Path $historyDir 'control-center-proof.jsonl'
        [IO.File]::Copy($retainedHomeProof,$historyFile,$false)
        $null=Hold-Exact $historyFile 'control-center-proof.jsonl' 4MB $home19.proof
        $heldPrior=& $install {param($i,$p,$b,$v,$r,$vh,$rh) ,(Read-CenterVerifiedAsset Home $i.version $i.source $p $b $v $r $vh $rh $i.companion)} $home19 $owned.Path $historyFile $VerifierPath $TrustedRootPath $verifierSha $rootSha
        Check ((& $install {param($b) Get-CenterInstallDigest $b} $heldPrior) -ceq $slotHash) 'Fixed retained Home baseline proof did not verify.'
        $managedFixture=Join-Path $profile 'Managed'
        $null=[IO.Directory]::CreateDirectory($managedFixture)
        $actorSid=$c.Owner
        $preview=[ordered]@{schema=1;scope='CafeControlCenterIndependentSelection';owner=$actorSid;mode='Home';verifier=$verifierSha;root=$rootSha;
            active=$adopt.State.active;previous=$anchor.baseline;previousShortcut=$shortHash;high=$adopt.State.high;binding=$anchor.binding;shortcut=$shortHash;pending=$null}
        $approvalModel=@{selectedCompanion=@{family=$independent.family;version=$independent.version;source=$independent.source;sha256=$slotHash;proofSha256=$independent.proof}}
        # The production path getter refuses disposable roots. Test only the
        # private reader, substituting the exact held fixture shortcut path
        # under a fresh module instance; no installed path getter is changed.
        Check (-not (& $v4 {param($r,$s,$a,$o,$b) Test-CafeCenterV4Selection $r $s $a $o $b} $managedFixture $preview $approvalModel $actorSid $anchor.binding)) 'Production route getter accepted a fixture root.'
        & $v4 {param($r,$p) $script:fixtureRoot=$r;$script:fixtureLink=$p
            function script:Get-CafeCenterV4ShortcutPath([string]$Root){if($Root -ceq $script:fixtureRoot){return $script:fixtureLink}}
        } $managedFixture $owned.LinkHeld.Name
        $fixtureFile=Join-Path $root 'v4-interoperability-disposable-selection.bin'
        $sealed=& $v4 {param($r,$o,$s) ,(Protect-CafeCenterV4 $r $o Selection $s)} $managedFixture $actorSid $preview
        [IO.File]::WriteAllBytes($fixtureFile,$sealed)
        $fh=[IO.FileStream]::new($fixtureFile,'Open','Read','Read')
        try{
            $readback=& $v4 {param($r,$o,$f) $s=[byte[]]::new([int]$f.Length);if($f.Read($s,0,$s.Length) -ne $s.Length){throw 'Truncated fixture receipt'};Read-CafeCenterV4 $r $o Selection $s} $managedFixture $actorSid $fh
            Check (& $v4 {param($r,$s,$a,$o,$b) Test-CafeCenterV4Selection $r $s $a $o $b} $managedFixture $readback $approvalModel $actorSid $anchor.binding) 'Real-proof protected same-byte selection was rejected by V4 reader.'
        }finally{$fh.Dispose()}
        $foreign=$false;try{$null=& $v4 {param($r,$o,$x) Read-CafeCenterV4 $r $o Selection $x} $managedFixture ($actorSid+'9') $sealed}catch{$foreign=$true}
        Check $foreign 'Protected selection accepted wrong owner entropy.'
        foreach($field in @('owner','binding','shortcut','previousShortcut','high')){
            $modified=ConvertFrom-Json (ConvertTo-Json $readback -Compress -Depth 12)
            $modified.$field=if($field -ceq 'high'){$home19.version}else{'0'*64}
            Check (-not(& $v4 {param($r,$s,$a,$o,$b) Test-CafeCenterV4Selection $r $s $a $o $b} $managedFixture $modified $approvalModel $actorSid $anchor.binding)) ('Changed selection '+$field+' accepted.')
        }
        foreach($field in @('family','proof','source','companion')){
            $modified=ConvertFrom-Json (ConvertTo-Json $readback -Compress -Depth 12)
            $modified.previous.$field=if($field -ceq 'companion'){'0'*64}else{$modified.active.$field}
            Check (-not(& $v4 {param($r,$s,$a,$o,$b) Test-CafeCenterV4Selection $r $s $a $o $b} $managedFixture $modified $approvalModel $actorSid $anchor.binding)) ('Changed previous '+$field+' accepted.')
        }
        Check (-not [IO.File]::Exists((Join-Path $center 'independent-selection.v1')) -and -not [IO.File]::Exists((Join-Path $center 'home-auto-compatibility.v2'))) 'Fixture incorrectly created operational receipt.'
        Remove-Module $v4 -Force
        [IO.Directory]::Delete($managedFixture)
        Write-Host 'PASS: genuine exact dual-family proofs + native disposable consent + protected same-byte selection interoperates with exact Auto49 V4 reader; no real owner consent or production activation.'
    }
    $result=[pscustomobject]@{Status='NativeSameBytesDisposableReviewVerified';OriginalHomeSource=$home19.source;IndependentSource=$independent.source;CompanionSha256=$slotHash;OriginalProofSha256=$home19.proof;IndependentProofSha256=$independent.proof;NativeDefaultNoVerified=$true;ProtectedFixtureReceiptVerified=$true;ActualPairedAcceptance=$false;ActualOwnerConsent=$false;ProductionActivation=$false;HostedStandardUserVerified=[bool]$ExpectedOwnerSid}
    if($ResultJson){ConvertTo-Json $result -Compress}else{$result}
}finally{
    if($owned){$owned.Held.Dispose();$owned.LinkHeld.Dispose()}
    if($lock){$lock.Dispose()}
    foreach($f in $leases){$f.Dispose()}
    $actual=(Resolve-Path -LiteralPath $root).ProviderPath
    if([IO.Path]::GetDirectoryName($actual) -ine [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') -or [IO.Path]::GetFileName($actual) -cnotmatch '\ACafeCenterUpdateReview-[a-f0-9]{32}\z'){throw 'Refusing unrelated cleanup.'}
    Remove-Item -LiteralPath $actual -Recurse -Force
}
