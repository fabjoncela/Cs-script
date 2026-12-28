#Requires -Version 5.1
param([switch]$FutureAuto49Review)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dir=Join-Path $base ('CafeHomeFirstEnrollmentBuildFixture-'+[guid]::NewGuid().ToString('N'))
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeFirstEnrollmentBuild.psm1') -PassThru -DisableNameChecking
function Reject([scriptblock]$Try,[string]$Label){$bad=$false;try{$null=& $Try}catch{$bad=$true};if(-not $bad){throw ('Accepted '+$Label)}}
try{
    $p=@{OutputDirectory=$dir;RuntimeVersion='2026.12.24.18';RuntimeSourceSha=('a'*40);MinimumRuntimeVersion='2026.12.24.17'
        RuntimeManifestSha256=('1'*64);RuntimeZipSha256=('2'*64);RuntimeProofSha256=('3'*64);ControllerSha256=('4'*64);ControllerProofSha256=('5'*64)}
    $built=& (Join-Path $PSScriptRoot 'New-CafeGitHubHomeFirstEnrollmentBuild.ps1') @p -FutureAuto49Review:$FutureAuto49Review
    if($built.Status -cne $(if($FutureAuto49Review){'HomeFirstEnrollmentAuto49ReviewOnly'}else{'HomeFirstEnrollmentBuildNeedsAttestation'}) -or $built.ActivationAuthorized){throw 'Unexpected build result.'}
    $bytes=[IO.File]::ReadAllBytes($built.ArchivePath)
    $plan=$built.Plan
    $parsed=& $m {param($b,$p,$future) Read-CafeHomeFirstEnrollmentArchive $b $p -FutureAuto49Review:$future} $bytes $plan ([bool]$FutureAuto49Review)
    if($parsed.Count -ne $built.Files -or -not $parsed.ContainsKey('launcher/managed/Install-CafeGitHubHomeFirstSwitch.ps1')){throw 'Missing exact first-switch operator.'}
    if($FutureAuto49Review){
        $legacy=@(& $m {Get-CafeHomeFirstEnrollmentInventory})
        $future=@(& $m {Get-CafeHomeFirstEnrollmentInventory -FutureAuto49Review})
        if($legacy.Count -ne 42 -or $future.Count -ne 50 -or ($legacy|Where-Object {$_ -cnotin $future})){throw 'Historical Legacy42 or future exact dependency contract changed.'}
        Reject {& $m {param($b,$p) Read-CafeHomeFirstEnrollmentArchive $b $p} $bytes $plan} 'future source archive through legacy reader'
    }
    function Copy-Plan {$c=@{};foreach($k in $plan.Keys){$c[$k]=$plan[$k]};return $c}
    $wrong=Copy-Plan;$wrong.controllerSha256=('6'*64)
    Reject {& $m {param($b,$p,$future) Read-CafeHomeFirstEnrollmentArchive $b $p -FutureAuto49Review:$future} $bytes $wrong ([bool]$FutureAuto49Review)} 'wrong external controller digest'
    $wrong=Copy-Plan;$wrong.Add('unknown','1')
    Reject {& $m {param($b,$p,$future) Read-CafeHomeFirstEnrollmentArchive $b $p -FutureAuto49Review:$future} $bytes $wrong ([bool]$FutureAuto49Review)} 'extra plan field'
    $wrong=Copy-Plan;$wrong.minimumRuntimeVersion='2026.12.24.19'
    Reject {& $m {param($b,$p,$future) Read-CafeHomeFirstEnrollmentArchive $b $p -FutureAuto49Review:$future} $bytes $wrong ([bool]$FutureAuto49Review)} 'downgrade plan'
    $wrong=Copy-Plan;$wrong.minimumRuntimeVersion=$wrong.runtimeVersion
    Reject {& $m {param($p) Assert-CafeHomeEnrollmentActivationVersion $p} $wrong} 'equal high-water version'
    $changed=$parsed.Clone()
    $name='launcher/managed/Install-CafeGitHubHomeFirstSwitch.ps1'
    $changed[$name]=[Text.Encoding]::UTF8.GetBytes('Import-Module (Join-Path $PSScriptRoot ''Unreviewed.psm1'')')
    Reject {& $m {param($items,$future) Assert-CafeHomeEnrollmentSourceClosure $items -FutureAuto49Review:$future} $changed ([bool]$FutureAuto49Review)} 'missing source-relative dependency'
    $changed[$name]=[Text.Encoding]::UTF8.GetBytes('Import-Module (Join-Path $PSScriptRoot ''../../../escape.psm1'')')
    Reject {& $m {param($items,$future) Assert-CafeHomeEnrollmentSourceClosure $items -FutureAuto49Review:$future} $changed ([bool]$FutureAuto49Review)} 'escaped source dependency'
    $changed[$name]=[Text.Encoding]::UTF8.GetBytes('function {')
    Reject {& $m {param($items,$future) Assert-CafeHomeEnrollmentSourceClosure $items -FutureAuto49Review:$future} $changed ([bool]$FutureAuto49Review)} 'invalid source syntax'
    if($FutureAuto49Review){
        $changed=$parsed.Clone()
        $name='home-remote/managed/native/CafeHomeControllerMaintenanceNativeAdapter.psm1'
        $changed[$name]=[Text.Encoding]::UTF8.GetBytes('Import-Module (Join-Path $PSScriptRoot ''UnexpectedNativeModule.psm1'')')
        Reject {& $m {param($items) Assert-CafeHomeEnrollmentSourceClosure $items -FutureAuto49Review} $changed} 'unlisted flat native adapter dependency'
        $changed[$name]=[Text.Encoding]::UTF8.GetBytes('$installer=Join-Path $PSScriptRoot ''UnexpectedUpgrade.ps1''')
        Reject {& $m {param($items) Assert-CafeHomeEnrollmentSourceClosure $items -FutureAuto49Review} $changed} 'unlisted flat native adapter script dependency'
    }
    Add-Type -AssemblyName System.IO.Compression
    $mutated=Join-Path $dir 'invalid.zip'
    [IO.File]::WriteAllBytes($mutated,$bytes)
    $f=[IO.FileStream]::new($mutated,'Open','ReadWrite','None');$zip=$null
    try{
        $zip=[IO.Compression.ZipArchive]::new($f,[IO.Compression.ZipArchiveMode]::Update,$true)
        $entry=$zip.GetEntry('launcher/managed/Install-CafeGitHubHomeFirstSwitch.ps1')
        $stream=$entry.Open();try{$stream.WriteByte(0)}finally{$stream.Dispose()}
    }finally{if($zip){$zip.Dispose()};$f.Dispose()}
    Reject {& $m {param($b,$p,$future) Read-CafeHomeFirstEnrollmentArchive $b $p -FutureAuto49Review:$future} ([IO.File]::ReadAllBytes($mutated)) $plan ([bool]$FutureAuto49Review)} 'modified operator bytes'
    [IO.File]::WriteAllBytes($mutated,$bytes)
    $f=[IO.FileStream]::new($mutated,'Open','ReadWrite','None');$zip=$null
    try{
        $zip=[IO.Compression.ZipArchive]::new($f,[IO.Compression.ZipArchiveMode]::Update,$true)
        $zip.GetEntry('home-enrollment.json').Delete()
        $entry=$zip.CreateEntry('../home-enrollment.json')
        $stream=$entry.Open();try{$stream.WriteByte(1)}finally{$stream.Dispose()}
    }finally{if($zip){$zip.Dispose()};$f.Dispose()}
    Reject {& $m {param($b,$p,$future) Read-CafeHomeFirstEnrollmentArchive $b $p -FutureAuto49Review:$future} ([IO.File]::ReadAllBytes($mutated)) $plan ([bool]$FutureAuto49Review)} 'redirected manifest entry'
    # Read-only status wrapper refuses incomplete/mismatched external trust,
    # without invoking a first-switch or showing a Windows confirmation.
    $review=@{
        ArchivePath=$built.ArchivePath;ProofPath=$mutated;ApprovedPlan=$plan;ApprovedWorkflowSha=('a'*40)
        VerifierPath=(Join-Path $dir 'absent-gh.exe');TrustedRootPath=(Join-Path $dir 'absent-root.jsonl')
        IndependentVerifierSha256=('1'*64);IndependentRootSha256=('2'*64)
        ApprovedArchiveSha256=('3'*64);ApprovedProofSha256=('4'*64)
    }
    $partial=$review.Clone();$partial.RuntimeDirectory=$dir
    Reject {Test-CafeHomeFirstEnrollmentBuildProof @partial} 'partial independent delivery inputs'
    $reported=& (Join-Path $PSScriptRoot 'Show-CafeHomeFirstEnrollmentReview.ps1') @review
    if($reported.Status -cne 'HomeSetupVerificationFailed' -or $reported.ProofVerified -or $reported.ActivationAuthorized -or
        $reported.Message -notmatch 'Nothing was installed or changed' -or $reported.Message -match [regex]::Escape($dir)){
        throw 'Read-only review reported success or exposed input details.'
    }

    'PASS: closed build-only Home first enrollment archive, exact external artifact plan, unknown field, downgrade, changed operator and redirect rejected. No activation attempted.'
}finally{
    if([IO.Directory]::Exists($dir) -and [IO.Path]::GetDirectoryName($dir) -ieq $base -and [IO.Path]::GetFileName($dir) -cmatch '\ACafeHomeFirstEnrollmentBuildFixture-[a-f0-9]{32}\z' -and ([IO.File]::GetAttributes($dir)-band [IO.FileAttributes]::ReparsePoint) -eq 0){
        foreach($leaf in @('cafe-home-first-enrollment-build.zip','cafe-home-first-enrollment-auto49-review.zip','invalid.zip')){[IO.File]::Delete((Join-Path $dir $leaf))}
        [IO.Directory]::Delete($dir,$false)
    }
}
