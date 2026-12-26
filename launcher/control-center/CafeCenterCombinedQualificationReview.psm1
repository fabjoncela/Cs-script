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
        ExpectedControllerBuild=[ordered]@{
            Family='Home';Version='2026.12.26.3';Source='8c127422582ccfcbebfbd13122978ac5445adf22'
            Workflow='.github/workflows/cafe-managed-github-release.yml';RunId=51952853681
            SourceRef='refs/tags/cafe-github-home-v2026.12.26.3';InventoryProfile='Legacy41'
            RequiredCapability='HeldReadOnlyHomeStatusContainedV1'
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
        # or authorized controller capability. Actual retained artifact and
        # separate genuine owner consent are mandatory future inputs.
        return [pscustomobject]@{
            Status='CombinedSourceReconstructedReviewOnly'
            Source=$plan.Source;SubjectSha256=$plan.ReviewSha256;SubjectBytes=$plan.ReviewBytes
            ExpectedControllerBuild=$plan.ExpectedControllerBuild;CurrentRuntime=$plan.CurrentRuntime
            ControllerAdmission=$plan.ControllerAdmission;OwnerAuthority=$plan.OwnerAuthority
            OperationalBuildAllowed=$false
        }
    }finally{$held.Dispose()}
}
Export-ModuleMember -Function @()
