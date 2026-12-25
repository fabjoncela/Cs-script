#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('DisposableOnly')][string]$Scope,
    [Parameter(Mandatory)][string]$LegacyHome17Artifact,
    [Parameter(Mandatory)][string]$Home20ControllerArtifact,
    [Parameter(Mandatory)][string]$Home19Artifact,
    [Parameter(Mandatory)][string]$Independent20Artifact,
    [Parameter(Mandatory)][string]$VerifierPath,
    [Parameter(Mandatory)][string]$TrustedRootPath,
    [switch]$HostedResult,
    [string]$ExpectedOwnerSid,
    [switch]$VerifyPreflightBundleFixture,
    [switch]$RetainPreflightBuildOnly
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(($VerifyPreflightBundleFixture -or $RetainPreflightBuildOnly) -and $HostedResult){throw 'Owner preflight build and acceptance receipt are separate.'}
if($VerifyPreflightBundleFixture -and $RetainPreflightBuildOnly){throw 'Choose one owner preflight build mode.'}
if($RetainPreflightBuildOnly){
    if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
       $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
       $env:GITHUB_REF -cne 'refs/heads/main' -or $env:CAFE_CENTER_NATIVE_PREFLIGHT_BUILD -cne 'BUILD-OWNER-PREFLIGHT-NO-PUBLISH' -or
       $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE){throw 'Exact reviewed hosted-main build only.'}
}
if($HostedResult){
    if($ExpectedOwnerSid -cnotmatch '\AS-1-5-21-[0-9]+-[0-9]+-[0-9]+-[0-9]+\z' -or $env:GH_TOKEN -or $env:GITHUB_TOKEN){throw 'Unexpected hosted fixture child inputs.'}
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{
        $principal=[Security.Principal.WindowsPrincipal]::new($actor)
        if(-not $actor.IsAuthenticated -or $actor.IsSystem -or $actor.User.Value -cne $ExpectedOwnerSid -or
           $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Exact hosted standard-user fixture account required.'}
        $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if([IO.Path]::GetFullPath($profile) -ine $profile -or -not $local.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase) -or
           [IO.Path]::GetFileName($profile) -cnotmatch '\ACafeCCFixed[0-9a-f]{8}\z'){throw 'Exact isolated native fixture profile required.'}
    }finally{$actor.Dispose()}
}elseif($ExpectedOwnerSid){throw 'Hosted owner SID requires hosted fixture result mode.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$held=[Collections.Generic.List[IO.FileStream]]::new()
function Hold-Exact([string]$Path,[long]$Length,[string]$Hash){
    if([IO.Path]::GetFullPath($Path) -ine $Path -or [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -ne 'Fixed'){throw 'Invalid fixed fixture input.'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $attr=[IO.File]::GetAttributes($p)
        if(($attr -band [IO.FileAttributes]::ReparsePoint) -or [bool]($attr -band [IO.FileAttributes]::Directory) -ne ($p -ine $Path)){throw 'Redirected fixture input.'}
    }
    $f=[IO.FileStream]::new($Path,'Open','Read','Read');$held.Add($f)
    if($f.Length -ne $Length){throw 'Exact fixture input length rejected.'}
    $h=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($h.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose();$f.Position=0}
    if($digest -cne $Hash){throw 'Exact fixture input hash rejected.'}
}
$rows=@(
    @('launcher/control-center/Invoke-CafeCenterIndependentOwnerEnrollmentReview.ps1',21667,'b87801157aef48ef9b4a2f3f05c52528357586ca89180286a10f117315d64307'),
    @('launcher/control-center/CafeControlCenterInstall.psm1',31497,'4c0f74be6d71e2bc1e9cad4eeca56479b28237dc708cdfa712a53f8cbb894be9'),
    @('launcher/control-center/CafeControlCenterIndependentProof.psm1',11023,'9ddea40ced3b4cc4eda9ee0ffdc84504ffe17f10c9208a246c721ea3ca796386'),
    @('launcher/managed/CafeManagedInstallerAttestation.psm1',10120,'1e0b2bd23f0902f8651e91b5721f0a718fbe57837f410bba2bc268d30b3ca178'),
    @('home-remote/managed/CafeManagedCore.psm1',25939,'a63567d7d3806f7d860381a56b9db6512dc4695371ca14ae7cdb70f343346c0e')
)
$legacyAsset=Join-Path $LegacyHome17Artifact 'CafeControlCenter.ps1'
$legacyProof=Join-Path $LegacyHome17Artifact 'control-center-proof.jsonl'
$controllerAsset=Join-Path $Home20ControllerArtifact 'CafeManagedUpdateHost.exe'
$controllerProof=Join-Path $Home20ControllerArtifact 'controller-proof.jsonl'
$oldAsset=Join-Path $Home19Artifact 'CafeControlCenter.ps1'
$oldProof=Join-Path $Home19Artifact 'control-center-proof.jsonl'
$newAsset=Join-Path $Independent20Artifact 'CafeControlCenter.ps1'
$newProof=Join-Path $Independent20Artifact 'control-center-proof.jsonl'
$companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
$prior='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'
$next='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'
$verifier='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
$root='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$preflight=$null
$out=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeCenterFixedHostFixture-'+[guid]::NewGuid().ToString('N')+'.exe')
try{
    $disarmed=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeCenterFixedHostDisarmed-'+[guid]::NewGuid().ToString('N')+'.exe')
    Hold-Exact $VerifierPath 42445624 $verifier;Hold-Exact $TrustedRootPath 39441 $root
    foreach($row in $rows){Hold-Exact (Join-Path $repo $row[0]) $row[1] $row[2]}
    Hold-Exact $legacyAsset 35872 'c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103'
    Hold-Exact $legacyProof 11989 'f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa'
    Hold-Exact $controllerAsset 962048 '22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb'
    Hold-Exact $controllerProof 11805 'ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc'
    Hold-Exact $oldAsset 89357 $companion;Hold-Exact $newAsset 89357 $companion
    Hold-Exact $oldProof 11828 $prior;Hold-Exact $newProof 12402 $next
    $install=Import-Module (Join-Path $repo $rows[1][0]) -PassThru -DisableNameChecking
    $null=Import-Module (Join-Path $repo $rows[2][0]) -PassThru -DisableNameChecking
    # Real offline cryptographic verification in both exact source families.
    $old=& $install {param($a,$b,$v,$r,$vh,$rh,$h) ,(Read-CenterVerifiedAsset Home '2026.12.24.19' 'a3323f66df81db23c45a3857ba7a2725e009bb72' $a $b $v $r $vh $rh $h)} $oldAsset $oldProof $VerifierPath $TrustedRootPath $verifier $root $companion
    if((& $install {param($b) Get-CenterInstallDigest $b} $old) -cne $companion){throw 'Original Home proof failed.'}
    $legacy=& $install {param($a,$b,$v,$r,$vh,$rh) ,(Read-CenterVerifiedAsset Home '2026.12.24.17' 'e1b31205b7c4f3648d8d0b21d524a42f2368a692' $a $b $v $r $vh $rh 'c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103')} $legacyAsset $legacyProof $VerifierPath $TrustedRootPath $verifier $root
    if((& $install {param($b) Get-CenterInstallDigest $b} $legacy) -cne 'c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103'){throw 'Legacy original proof failed.'}
    $trust=& $install {$script:Trust}
    $policy=[pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';sourceRef='refs/tags/cafe-github-home-v2026.12.24.20';sourceSha='d908da6dbeb9c962c2d1527775086029d020bd01';signerSha='d908da6dbeb9c962c2d1527775086029d020bd01'}
    if(-not (& $trust {param($v,$r,$e,$b,$p) Invoke-CafeAttestationVerifier $v (Get-CafeAttestationArguments $p $e $r $b) ([IO.Path]::GetDirectoryName($v))} $VerifierPath $TrustedRootPath $controllerAsset $controllerProof $policy)){throw 'Exact controller proof failed.'}
    $independentArguments=@{Version='2026.12.24.20';MinimumVersion='2026.12.24.19';ApprovedSourceSha='0795b7cd9282787942d2544cf980adb0000d6f00';CompanionPath=$oldAsset;ProofPath=$newProof;VerifierPath=$VerifierPath;TrustedRootPath=$TrustedRootPath;IndependentVerifierSha256=$verifier;IndependentRootSha256=$root;ApprovedCompanionSha256=$companion;ApprovedProofSha256=$next}
    if((Test-CafeCenterIndependentReleaseProof @independentArguments).Status -cne 'IndependentControlCenterVerifiedReviewOnly'){throw 'Independent proof failed.'}
    $resources=@($rows|ForEach-Object {'/resource:'+(Join-Path $repo $_[0])+',CafeCenterOwnerReview.'+$_[0].Replace('/','.')+',private'})
    $resources+=@("/resource:$oldAsset,CafeCenterOwnerReview.proof.Companion.CafeControlCenter.ps1,private","/resource:$oldProof,CafeCenterOwnerReview.proof.Home19.control-center-proof.jsonl,private","/resource:$newProof,CafeCenterOwnerReview.proof.Independent20.control-center-proof.jsonl,private","/resource:$legacyProof,CafeCenterOwnerReview.proof.Home17.control-center-proof.jsonl,private","/resource:$controllerProof,CafeCenterOwnerReview.proof.HomeController20.controller-proof.jsonl,private")
    $sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','FixedOwnerReviewHost.cs','FirstAdoptionJournalPlan.cs','DisposableProofJournal.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:exe "/out:$disarmed" @resources @sources
    if($LASTEXITCODE){throw 'Disarmed host compilation failed.'}
    if((& $disarmed '--verify-fixed-bundle') -cne 'FixedOwnerReviewBundleVerifiedNotActivated' -or $LASTEXITCODE -ne 0){throw 'Disarmed host proof closure failed.'}
    $null=& $disarmed '--fixture-journal-only'
    if($LASTEXITCODE -ne 64){throw 'Disposable journal route escaped fixture build.'}
    if((& $disarmed '--review') -cne 'OwnerReviewDeferredDisarmed' -or $LASTEXITCODE -ne 67){throw 'Disarmed host review unexpectedly active.'}
    & $csc /nologo /target:exe /define:CAFE_DISPOSABLE_JOURNAL /reference:System.Security.dll "/out:$out" @resources @sources
    if($LASTEXITCODE){throw 'Fixed inert host compilation failed.'}
    if((& $out '--verify-fixed-bundle') -cne 'FixedOwnerReviewBundleVerifiedNotActivated' -or $LASTEXITCODE -ne 0){throw 'Fixed host resource verification failed.'}
    if((& $out '--review') -cne 'OwnerReviewDeferredDisarmed' -or $LASTEXITCODE -ne 67){throw 'Disarmed review route changed.'}
    $null=& $out '--review' '--activate'
    if($LASTEXITCODE -ne 64){throw 'Unexpected native argument acceptance.'}
    $null=& $out '--activate'
    if($LASTEXITCODE -ne 64){throw 'Unexpected native activation route.'}
    if((& $out '--fixture-journal-only') -cne 'DisposableJournalCommitAndRecoveryVerifiedNotActivated' -or $LASTEXITCODE -ne 0){throw 'Actual disposable journal fixture failed.'}
    if($VerifyPreflightBundleFixture -or $RetainPreflightBuildOnly){
        # Reuse only the genuine already checked fixed inputs. Compile one
        # extra read-only host, with no production receipt or activation route.
        $adapterRelative='launcher/control-center/native/NativeOwnerPreflightAdapter.ps1'
        $adapter=Join-Path $repo $adapterRelative
        Hold-Exact $adapter 2121 '6f93a438862de927589c4cfd3668b20a5f98f1ef21b2589ca71de837e3967491'
        $preflight=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeCenterOwnerPreflight-'+[guid]::NewGuid().ToString('N')+'.exe')
        $preflightResources=$resources+@('/resource:'+$adapter+',CafeCenterOwnerReview.'+$adapterRelative.Replace('/','.')+',private')
        $preflightSources=$sources+@((Join-Path $PSScriptRoot 'HeldReviewResources.cs'),(Join-Path $PSScriptRoot 'NativeOwnerPreflight.cs'))
        & $csc /nologo /target:exe /define:CAFE_NATIVE_OWNER_PREFLIGHT /platform:x64 "/out:$preflight" @preflightResources @preflightSources
        if($LASTEXITCODE){throw 'Fixed owner preflight compilation failed.'}
        if((& $preflight '--verify-fixed-bundle') -cne 'FixedOwnerReviewBundleVerifiedNotActivated' -or $LASTEXITCODE -ne 0){throw 'Owner preflight exact bundle closure failed.'}
        if((& $preflight '--review') -cne 'OwnerReviewDeferredDisarmed' -or $LASTEXITCODE -ne 67){throw 'Owner preflight review unexpectedly active.'}
        foreach($operation in @('--fixture-journal-only','--activate','--consent','--publish')){
            $null=& $preflight $operation
            if($LASTEXITCODE -ne 64){throw 'Unexpected owner preflight operation.'}
        }
        $null=& $preflight '--verify-owner' 'unexpected'
        if($LASTEXITCODE -ne 64){throw 'Owner preflight accepted a caller-selected argument.'}
        # Do not execute --verify-owner on the build/test computer. It is a
        # separate actual paired read-only operation after independent proof.
        if($RetainPreflightBuildOnly){
            if((& git -C $repo rev-parse HEAD) -cne $env:APPROVED_SOURCE -or @(git -C $repo status --porcelain).Count){throw 'Exact source checkout changed.'}
            $retained=Join-Path ([IO.Path]::GetFullPath($env:RUNNER_TEMP)) 'CafeCenterNativeOwnerPreflight'
            if(Test-Path -LiteralPath $retained){throw 'Unexpected retained output directory.'}
            $null=[IO.Directory]::CreateDirectory($retained)
            $asset=Join-Path $retained 'CafeControlCenterOwnerPreflight.exe'
            $hash=(Get-FileHash -LiteralPath $preflight).Hash.ToLowerInvariant()
            [IO.File]::Copy($preflight,$asset,$false)
            if((Get-FileHash -LiteralPath $asset).Hash.ToLowerInvariant() -cne $hash -or (Get-Item -LiteralPath $asset).Length -ne (Get-Item -LiteralPath $preflight).Length){throw 'Retained native owner preflight changed.'}
            Write-Host ('Build-only native owner preflight SHA256: '+$hash)
        }else{'PASS: exact independently verified native owner preflight bundle, fixed read-only grammar, no owner action performed.'}
    }
    if($HostedResult){
        [pscustomobject][ordered]@{
            Status='FixedNativeHostDisposableProofJournalVerified'
            HostedStandardUserVerified=$true
            Home19ProofSha256=$prior
            Independent20ProofSha256=$next
            Controller20ProofSha256='ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc'
            FixedBundleVerified=$true
            DisarmedHostVerified=$true
            DisposableJournalRecoveryVerified=$true
            ActualPairedAcceptance=$false
            ActualOwnerConsent=$false
            ProductionActivation=$false
        }|ConvertTo-Json -Compress
    }else{'PASS: actual exact original Home and independent proof reverified, fixed native bundle host closed and disarmed.'}
}finally{
    foreach($h in $held){$h.Dispose()}
    if([IO.File]::Exists($out)){[IO.File]::Delete($out)}
    if([IO.File]::Exists($disarmed)){[IO.File]::Delete($disarmed)}
    if($preflight -and [IO.File]::Exists($preflight)){[IO.File]::Delete($preflight)}
}
