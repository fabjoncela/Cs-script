#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeControllerInstall.psm1') -PassThru -DisableNameChecking
$dir=Join-Path ([IO.Path]::GetTempPath()) ('CafeHomeControllerInstall-'+[guid]::NewGuid().ToString('N'))
$entry=Join-Path $dir 'entry'
$file=Join-Path $entry 'CafeManagedUpdateHost.exe'
$releaseDir=Join-Path $dir 'release'
$previewDir=Join-Path $dir 'preview'
$releaseFile=Join-Path $releaseDir 'CafeManagedUpdateHost.exe'
$previewFile=Join-Path $previewDir 'CafeManagedUpdateHost.Preview.exe'
$build=Join-Path $PSScriptRoot '../../home-remote/managed/native/Build-CafeManagedUpdateHost.ps1'
try{
    & $m {
        param($folder,$target)
        $source='1'*40
        $policy=Get-CafeHomeControllerProofPolicy '2026.12.22.2' $source
        if($policy.sourceRef -cne 'refs/tags/cafe-github-home-v2026.12.22.2' -or
           $policy.workflow -cne '.github/workflows/cafe-managed-github-release.yml' -or
           $policy.repository -cne 'fabjoncela/Cs-script' -or $policy.sourceSha -cne $source -or
           $policy.signerSha -cne $source){throw 'Unpinned Home proof policy.'}
        $image=[byte[]]::new(64);$image[0]=77;$image[1]=90
        if((Install-CafeVerifiedHomeControllerBytes $folder $image).Status -cne 'ControllerStagedNotActivated'){
            throw 'Could not stage a verified fixture without activation.'
        }
        if((Install-CafeVerifiedHomeControllerBytes $folder $image).Status -cne 'ControllerAlreadyStaged'){
            throw 'Exact staged controller was not treated idempotently.'
        }
        $image[2]=1
        $rejected=$false
        try{$null=Install-CafeVerifiedHomeControllerBytes $folder $image}catch{$rejected=$true}
        if(-not $rejected -or [IO.File]::ReadAllBytes($target)[2] -ne 0 -or
           @(Get-ChildItem -LiteralPath $folder -Force).Count -ne 1){throw 'Conflicting controller replaced existing bytes or left a temp file.'}
    } $entry $file
    $install=@{PairedUserSid='S-1-5-21-1-2-3-1001';Version='2026.12.22.2';MinimumVersion='2026.12.22.1';
        ApprovedSourceSha=('1'*40);RuntimeDirectory=$dir;ControllerPath=$file;ControllerProofPath='unused';
        IndependentVerifierSha256=('2'*64);IndependentRootSha256=('3'*64);ApprovedLegacyArgumentsSha256=('4'*64);
        ExplicitConsent=$false;ActivateAfterLocalQuit=$true;Confirm=$false}
    $denied=& (Join-Path $PSScriptRoot 'Install-CafeGitHubHomeFirstSwitch.ps1') @install
    if($denied -cne 'NotAuthorized'){throw 'First-install command did not require explicit consent.'}
    # Exercise the actual source's local eligibility try/catch with an inert
    # module callback. The real account/proof/staging gates remain untouched.
    $operator=Join-Path $PSScriptRoot 'Install-CafeGitHubHomeFirstSwitch.ps1'
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($operator,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'First-switch operator failed to parse.'}
    $gate=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.TryStatementAst] -and $node.Extent.Text -match 'return ''NotEligible'''},$true))
    if($gate.Count -ne 1){throw 'First-switch eligibility gate changed.'}
    $gateScript=[scriptblock]::Create($gate[0].Extent.Text)
    $originalHome=$HOME
    $root=$dir
    $core={param($callback,$folder) if($folder -cne $root -or $callback -isnot [scriptblock]){throw 'Wrong fixture root or callback.'};return $true}
    $outcome=@(& $gateScript)
    if($outcome.Count -ne 0 -or $HOME -cne $originalHome){throw 'Eligible Home gate failed or changed readonly HOME.'}
    foreach($fixture in @($false,'not-a-boolean')){
        $core={param($callback,$folder) return $fixture}
        $outcome=@(& $gateScript)
        if($outcome.Count -ne 1 -or $outcome[0] -cne 'NotEligible' -or $HOME -cne $originalHome){throw 'Ineligible Home gate accepted invalid result.'}
    }
    $core={throw 'Inert owner fixture read failure'}
    if((& $gateScript) -cne 'NotEligible' -or $HOME -cne $originalHome){throw 'Home eligibility read failure did not fail closed.'}
    $null=& $build -OutputDirectory $releaseDir -ReleaseCandidate
    $null=& $build -OutputDirectory $previewDir -ControllerPreview
    & $m {
        param($release,$preview)
        if((Test-CafeControllerMaintenanceV2 ([IO.File]::ReadAllBytes($preview))) -or
           -not (Test-CafeControllerMaintenanceV2 ([IO.File]::ReadAllBytes($release))) -or
           (Test-CafeControllerMaintenanceV2 ([IO.File]::ReadAllBytes($preview)))){
            throw 'Only a verified release build may carry the controller maintenance capability.'
        }
    } $releaseFile $previewFile
    'PASS: Home controller proof identity and create-only staging; no startup or agent changed.'
}finally{
    if([IO.File]::Exists($file)){[IO.File]::Delete($file)}
    if([IO.Directory]::Exists($entry)){[IO.Directory]::Delete($entry,$false)}
    foreach($p in @($releaseFile,$previewFile)){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
    foreach($p in @($releaseDir,$previewDir)){if([IO.Directory]::Exists($p)){[IO.Directory]::Delete($p,$false)}}
    if([IO.Directory]::Exists($dir)){[IO.Directory]::Delete($dir,$false)}
}
