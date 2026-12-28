#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$module=Import-Module (Join-Path $PSScriptRoot 'CafeCenterCombinedQualificationReview.psm1') -PassThru -DisableNameChecking
if($module.ExportedFunctions.Count){throw 'Qualification unexpectedly exports authority.'}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterQualificationFixture-'+[guid]::NewGuid().ToString('N'))
try{
    $result=& $module {param($r) New-CafeCenterCombinedQualificationReview -OutputDirectory $r} $root
    if($result.Status -cne 'CombinedSourceReconstructedReviewOnly' -or $result.OperationalBuildAllowed -or
       $result.ControllerAdmission -cne 'NotAdmitted' -or $result.OwnerAuthority -cne 'NotEstablished' -or
       $result.RecordedControllerBuild.Version -cne '2026.12.26.3' -or $result.CurrentRuntime.Version -cne '2026.12.26.2' -or
       $result.RecordedControllerBuild.Source -ceq $result.CurrentRuntime.Source -or
       $result.RecordedControllerBuild.ImageSha256 -cne 'ee496d54748296aaf55105c086ead79b3b7cad27e50abe0306cb70857c9fc539' -or
       $result.RecordedControllerBuild.ProofSha256 -cne 'd66f8032e26eb7e9dba75246a05c62988bba1b7dddf0fa60685564f7e5c14c99' -or
       $result.RecordedHomeFamilyCenterBuild.Family -cne 'Home' -or $result.RecordedHomeFamilyCenterBuild.CompanionSha256 -ceq $result.SubjectSha256){throw 'Source-only qualification confused separate authorities.'}
    $path=Join-Path $root 'CafeControlCenterCombined-ReviewOnly.ps1'
    $bytes=[IO.File]::ReadAllBytes($path)
    if(-not (& $module {param($b) Test-CafeCenterCombinedReviewSubject $b} $bytes)){throw 'Exact review subject denied.'}
    $bytes[100]=$bytes[100] -bxor 1
    if(& $module {param($b) Test-CafeCenterCombinedReviewSubject $b} $bytes){throw 'Modified subject accepted.'}
    if(& $module {param($b) Test-CafeCenterCombinedReviewSubject $b} ([byte[]](1,2,3))){throw 'Truncated subject accepted.'}
    $old=[Text.UTF8Encoding]::new($false).GetBytes([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenter.ps1')).Replace(([string][char]13+[char]10),[string][char]10))
    if(& $module {param($b) Test-CafeCenterCombinedReviewSubject $b} $old){throw 'Historical canonical bytes accepted as new review subject.'}
    $denied=$false;try{& $path}catch{$denied=$_.Exception.Message -ceq 'Review-only Center source is not installable.'}
    if(-not $denied){throw 'Review subject allowed normal execution.'}
    'PASS: exact combined source reconstructed with distinct recorded build-only controller/current runtime; tamper, truncation, old source rejected; no attestation or admission.'
}finally{
    Remove-Module $module
    $item=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CafeCenterQualificationFixture-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
