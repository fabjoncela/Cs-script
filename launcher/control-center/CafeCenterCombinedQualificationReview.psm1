#Requires -Version 5.1
# Source-only exact combined review qualification. Never import into any
# installed host; this is not an attestation verifier or owner consent.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Get-CafeCenterCombinedQualificationPlanReview {
    [ordered]@{
        Source='8c127422582ccfcbebfbd13122978ac5445adf22'
        Canonical='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
        ReviewSubject='CafeControlCenterCombined-ReviewOnly.ps1'
        ReviewSha256='0cf5af629c0f2ef86026ef1f8b8956891e5b02030fb105ecc6b6b867d4e5d015'
        ReviewBytes=113945
        RecordedControllerBuild=[ordered]@{
            Family='Home';Version='2026.12.26.3';Source='8c127422582ccfcbebfbd13122978ac5445adf22'
            Workflow='.github/workflows/cafe-managed-github-release.yml';RunId=51952853681
            SourceRef='refs/tags/cafe-github-home-v2026.12.26.3';InventoryProfile='Legacy41'
            ArtifactId=17914207369;ArchiveBytes=224666;ArchiveSha256='96222137a7483c7732c9ea7b5b4d0e65a8eeaea5e9b17d95a7843eaa6a86eced'
            ImageBytes=990208;ImageSha256='ee496d54748296aaf55105c086ead79b3b7cad27e50abe0306cb70857c9fc539'
            ProofBytes=11761;ProofSha256='d66f8032e26eb7e9dba75246a05c62988bba1b7dddf0fa60685564f7e5c14c99'
            SortedResourceNamesLfSha256='7f4a42042cc44eedf402575345b4cc3adb8e0e53d5f93839cddb3193d5d09307'
            ResourceCount=41;MaintenanceV2Metadata=$true;ContainedNativeMetadata=$true
            Evidence='RetainedBuildOnlyProofAndLegacy41MetadataVerified'
            RequiredCapability='HeldReadOnlyHomeStatusContainedV1'
        }
        RecordedHomeFamilyCenterBuild=[ordered]@{
            Family='Home';Version='2026.12.26.3';Source='8c127422582ccfcbebfbd13122978ac5445adf22'
            ArtifactId=17913558945;ArchiveBytes=29455;ArchiveSha256='20bab8cf1beb34520cb23201592a8ee4d434ae49ac063e5aff5ed76136c1d52c'
            CompanionBytes=89357;CompanionSha256='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
            ProofBytes=11894;ProofSha256='febfa19a0e4c7def72c3bab331e6313abcadf0a20e322cd31f46ab3fc5160bde'
            Evidence='HistoricalCanonicalBytesHomeFamilyBuildOnly'
        }
        CurrentRuntime=[ordered]@{
            Family='Home';Version='2026.12.26.2';Source='27cc506015b2625515b95ec8c9daf097b43bb4f7'
            Manifest='146a4d1bee2fb269b3a608541114cff5198dd8f64190ef11d9eaa70205fc30eb'
            Archive='aae79a55544dbb4adc8f1516ab14ccefe71c412cbf5309c5b3c8f927b57e3bfa'
            Proof='13cd096de96412814676b80cb04e331bbda2df5a3c27c563098b648151301290'
        }
        ControllerAdmission='NotAdmitted'
        OwnerAuthority='NotEstablished'
        OperationalBuildAllowed=$false
    }
}
function Test-CafeCenterCombinedReviewSubject([byte[]]$Bytes) {
    $plan=Get-CafeCenterCombinedQualificationPlanReview
    if(-not $Bytes -or $Bytes.Length -ne $plan.ReviewBytes){return $false}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    return ($digest -ceq $plan.ReviewSha256)
}
function New-CafeCenterCombinedQualificationReview {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$OutputDirectory)
    # Fixed generator only, with empty internal admission table and normal
    # launch refusal. No caller-supplied proof coordinate, controller, owner,
    # path to a source script or replacement digest is accepted.
    $plan=Get-CafeCenterCombinedQualificationPlanReview
    $result=& (Join-Path $PSScriptRoot 'New-CafeControlCenterCombinedSourceReview.ps1') -OutputDirectory $OutputDirectory
    if($result.Status -cne 'SourceReviewOnlyNoAdmission' -or $result.Bytes -ne $plan.ReviewBytes){throw 'Combined review source differs.'}
    $subject=Join-Path ([IO.Path]::GetFullPath($OutputDirectory)) $plan.ReviewSubject
    $held=[IO.FileStream]::new($subject,'Open','Read','Read')
    try{
        if($held.Length -ne $plan.ReviewBytes){throw 'Combined review subject length differs.'}
        $bytes=[byte[]]::new($plan.ReviewBytes);$offset=0
        while($offset -lt $bytes.Length){$n=$held.Read($bytes,$offset,$bytes.Length-$offset);if($n -le 0){throw 'Combined review subject truncated.'};$offset+=$n}
        if(-not(Test-CafeCenterCombinedReviewSubject $bytes)){throw 'Combined review subject digest differs.'}
        # This is only fixed source reconstruction metadata, never a proof
        # or authorized controller capability. Recorded retained build-only evidence is not reverified here; actual native acceptance and
        # separate genuine owner consent are mandatory future inputs.
        return [pscustomobject]@{
            Status='CombinedSourceReconstructedReviewOnly'
            Source=$plan.Source;SubjectSha256=$plan.ReviewSha256;SubjectBytes=$plan.ReviewBytes
            RecordedControllerBuild=$plan.RecordedControllerBuild;RecordedHomeFamilyCenterBuild=$plan.RecordedHomeFamilyCenterBuild;CurrentRuntime=$plan.CurrentRuntime
            ControllerAdmission=$plan.ControllerAdmission;OwnerAuthority=$plan.OwnerAuthority
            OperationalBuildAllowed=$false
        }
    }finally{$held.Dispose()}
}
Export-ModuleMember -Function @()
