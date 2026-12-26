#Requires -Version 5.1
# Source-only exact coordinates for a possible future independently attested
# owner-preflight host. No executable/receipt/consent, native status call, or
# installed-state read. In particular, matching coordinates are not admission.
Set-StrictMode -Version Latest
function Get-CafeCenterIndependentOwner26IdentityReview {
    # Controller and runtime are deliberately different proof subjects. The
    # two versions/sources happen to coincide in this candidate; neither may
    # be inferred from the other or from an installed file/status alone.
    [ordered]@{
        Controller=[ordered]@{
            Family='Home';Version='2026.12.26.2';Source='27cc506015b2625515b95ec8c9daf097b43bb4f7'
            Image='9bb272eb191ea72c572909410cf6fa0027c8572b7aee9f71ecebd753f4758d8b'
            Proof='54282cc0e383fc4c8f8271c77be16f75bd1c22465f3fecab1b61a82045f088a6'
            Inventory='782ff8488096a288de4ccdaf4135ab2a235254200120ef72e842793e6e8cfd25';InventoryProfile='Legacy41'
        }
        Runtime=[ordered]@{
            Family='Home';Version='2026.12.26.2';Source='27cc506015b2625515b95ec8c9daf097b43bb4f7'
            Manifest='146a4d1bee2fb269b3a608541114cff5198dd8f64190ef11d9eaa70205fc30eb'
            Archive='aae79a55544dbb4adc8f1516ab14ccefe71c412cbf5309c5b3c8f927b57e3bfa'
            Proof='13cd096de96412814676b80cb04e331bbda2df5a3c27c563098b648151301290'
            Agent='030f257bbc4f9cd33520690912ac42bec27d6d2d58a9abfa0c75111848338744'
            Launcher='034a595e00bcf2183d29a752581db7d988d42d3ea36ed4bf5917dcde68d6018b'
        }
        OriginalBase=[ordered]@{
            Family='Home';Version='2026.12.24.17';Source='e1b31205b7c4f3648d8d0b21d524a42f2368a692'
            Companion='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103'
            Proof='f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa'
        }
        SelectedBase=[ordered]@{
            Family='Home';Version='2026.12.24.19';Source='a3323f66df81db23c45a3857ba7a2725e009bb72'
            Companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
            Proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'
        }
        IndependentCandidate=[ordered]@{
            Family='ControlCenter';Version='2026.12.24.20';Source='0795b7cd9282787942d2544cf980adb0000d6f00'
            Companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
            Proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'
        }
    }
}
function Compare-CafeCenterIndependentOwner26IdentityReview([System.Collections.IDictionary]$Coordinates) {
    # Pure closed comparison of separately reviewed fixed coordinate fields.
    # Arbitrary callers may supply matching metadata; it grants NO authority.
    $expected=Get-CafeCenterIndependentOwner26IdentityReview
    if(-not $Coordinates -or $Coordinates.Count -ne $expected.Count){return 'CoordinatesMismatchReviewOnly'}
    foreach($role in $expected.Keys){
        if($role -cnotin @($Coordinates.Keys) -or $Coordinates[$role] -isnot [System.Collections.IDictionary]){return 'CoordinatesMismatchReviewOnly'}
        $row=$Coordinates[$role];$pin=$expected[$role]
        if($row.Count -ne $pin.Count){return 'CoordinatesMismatchReviewOnly'}
        foreach($key in $pin.Keys){
            if($key -cnotin @($row.Keys) -or $row[$key] -isnot [string] -or $row[$key] -cne $pin[$key]){return 'CoordinatesMismatchReviewOnly'}
        }
    }
    # Exact .26.2 controller source predates native process-tree containment
    # (#365). The bounded local consumer relies on that containment. Neither
    # old .20 owner preflight nor matching new metadata may authorize a call.
    return 'ExactCoordinatesNativeContainmentRequiredReviewOnly'
}
Export-ModuleMember -Function @()
