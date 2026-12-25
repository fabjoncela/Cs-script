#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Fixed source adapter held by the independently reviewed native host.
# No params, no activation, no output of local paths, owner or pairing.
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$script=Join-Path $root 'launcher/control-center/Invoke-CafeCenterIndependentOwnerEnrollmentReview.ps1'
$arg=@{
    Mode='VerifyOnly'
    LegacyHome17ProofPath=(Join-Path $root 'proof/Home17/control-center-proof.jsonl')
    SelectedHome19ProofPath=(Join-Path $root 'proof/Home19/control-center-proof.jsonl')
    Independent20ProofPath=(Join-Path $root 'proof/Independent20/control-center-proof.jsonl')
    Home20ControllerProofPath=(Join-Path $root 'proof/HomeController20/controller-proof.jsonl')
    ApprovedControllerSha256='22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb'
    ApprovedControllerProofSha256='ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc'
    ApprovedRuntimeAgentSha256='0b29c300fcb7b0da41c27694c6a1e20f9ba98de26401a2cff22d040898fd7acf'
    ApprovedRuntimeLauncherSha256='4dc1f9fdcd441fec67ab34a82ed2642954d73d3144f738605773bc93f7b6f466'
    ApprovedReviewHostSha256='b87801157aef48ef9b4a2f3f05c52528357586ca89180286a10f117315d64307'
}
try{
    $result=& $script @arg
    if($result -is [pscustomobject] -and @($result.PSObject.Properties.Name).Count -eq 5 -and
       @($result.PSObject.Properties.Name|Where-Object {$_ -cnotin @('Status','IndependentVersion','SameSelectedBytes','HomeRuntimeVersion','ProductionActivation')}).Count -eq 0 -and
       $result.Status -ceq 'ExactOwnerEnrollmentReviewEligible' -and
       $result.IndependentVersion -ceq '2026.12.24.20' -and $result.HomeRuntimeVersion -ceq '2026.12.24.20' -and
       $result.SameSelectedBytes -is [bool] -and $result.SameSelectedBytes -and
       $result.ProductionActivation -is [bool] -and -not $result.ProductionActivation){
       'NativeOwnerPreflightEligibleNotActivated';exit 0
    }
    'NativeOwnerPreflightDeferredNotActivated';exit 71
}catch{'NativeOwnerPreflightRefusedNotActivated';exit 72}
