#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$p=Join-Path $PSScriptRoot 'CafeCenterIndependentOwner26IdentityReview.psm1'
$m=Import-Module $p -PassThru -DisableNameChecking
try{
    if($m.ExportedFunctions.Count -ne 0 -or $m.ExportedCmdlets.Count -ne 0){throw 'Unexpected operational export.'}
    & $m {
        function Fresh{Get-CafeCenterIndependentOwner26IdentityReview}
        function Reject($x){if((Compare-CafeCenterIndependentOwner26IdentityReview $x) -cne 'CoordinatesMismatchReviewOnly'){throw 'Mutated review coordinates accepted.'}}
        $good=Fresh
        if((Compare-CafeCenterIndependentOwner26IdentityReview $good) -cne 'ExactCoordinatesNativeContainmentRequiredReviewOnly'){throw 'Exact metadata did not remain disarmed.'}
        $r=Fresh;$r.Controller.Proof=$r.Runtime.Proof;Reject $r
        $r=Fresh;$r.Runtime.Proof=$r.Controller.Proof;Reject $r
        $r=Fresh;$r.Controller.Version='2026.12.24.20';Reject $r
        $r=Fresh;$r.Runtime.Version='2026.12.24.20';Reject $r
        $r=Fresh;$r.Runtime.Source='d908da6dbeb9c962c2d1527775086029d020bd01';Reject $r
        $r=Fresh;$r.Controller.Source='d908da6dbeb9c962c2d1527775086029d020bd01';Reject $r
        $r=Fresh;$r.Runtime.Agent='0b29c300fcb7b0da41c27694c6a1e20f9ba98de26401a2cff22d040898fd7acf';Reject $r
        $r=Fresh;$r.Controller.Image='22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb';Reject $r
        $r=Fresh;$r.IndependentCandidate.Proof='08b3e67785e268d297725b613088c92e8bb0ac4826af2438ff2db8d3b4b866a8';Reject $r
        $r=Fresh;$r.IndependentCandidate.Family='Home';Reject $r
        $r=Fresh;$r.IndependentCandidate.Proof=$r.SelectedBase.Proof;Reject $r
        $r=Fresh;$r.Runtime.Remove('Proof');Reject $r
        $r=Fresh;$r.Controller.Add('OwnerConsent','Yes');Reject $r
        $r=Fresh;$r.Add('ProductionActivation',$true);Reject $r
    }
}finally{Remove-Module $m}
$body=[IO.File]::ReadAllText($p)
if($body -match '(?i)\b(Invoke-Expression|Start-Process|Start-ScheduledTask|Set-Content|Out-File|New-Item|Remove-Item|Get-Content|ReadAllText|WriteAllText)\b' -or $body -match '\[IO\.(File|FileStream)\]' -or $body -match '::Start\('){throw 'Pure identity review gained execution or I/O.'}
$producer=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenterIndependentOwnerAdoptionProducer.psm1'))
if(-not $producer.Contains("`$runtimeVersion='2026.12.24.20'") -or -not $producer.Contains('$status.version -cne $runtimeVersion') -or $producer.Contains('$status.version -cne $controllerVersion')){throw 'Historical private producer still conflates controller and runtime.'}
'PASS: fixed .26.2 controller/runtime/proof lineage comparison remains disarmed, old .20 and cross-subject proofs rejected. No protected state, owner evidence or native invocation.'
