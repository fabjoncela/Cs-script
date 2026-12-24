#Requires -Version 5.1
$ErrorActionPreference='Stop'
$subject=Join-Path $PSScriptRoot 'Test-HostedControllerAcceptanceCoordinates.ps1'
$source='a'*40
function New-Record {
    param([string]$Version,[string]$Id,[string]$Hash,[string]$Source,[string]$Family='home-controller')
    $assets=if($Family -ceq 'home-controller'){
        @{'CafeManagedUpdateHost.exe'=$Hash*64;'controller-proof.jsonl'='a'*64;'CafeHomeControllerMaintenanceHelper.exe'=$Hash*64;'controller-maintenance-helper-proof.jsonl'='b'*64}
    }else{@{'CafeControlCenter.ps1'=$Hash*64;'control-center-proof.jsonl'='a'*64}}
    @{version=$Version;releaseId=$Id;source=$Source*40;tag='cafe-github-'+$Family+'-v'+$Version;assets=$assets}
}
function New-Pins{
    @{schema=1;reviewedSource=$source;current=(New-Record '2026.12.24.1' '1' 'c' 'c');next=(New-Record '2026.12.24.2' '2' 'd' 'd');companion=(New-Record '2026.12.24.3' '3' 'e' 'e' 'control-center');trust=@{ghSha256='1'*64;rootSha256='2'*64}}
}
function Check($pins,[string]$expected){
    $actual=try{
        $r=& $subject -CoordinatesJson (ConvertTo-Json $pins -Depth 8 -Compress) -ReviewedSource $source
        if($r.ActivationAuthorized -or $r.NativeTaskTested -or $r.ProofVerified){throw 'UnexpectedAuthority'}
        $r.Status
    }catch{$_.Exception.Message}
    if($actual -cne $expected){throw "Expected $expected; got $actual"}
}
Check (New-Pins) 'CoordinatesValidatedOnly'
$x=New-Pins;$x.reviewedSource='f'*40;Check $x 'CoordinatesSourceRejected'
$x=New-Pins;$x.current.tag='cafe-github-home-v2026.12.24.1';Check $x 'CoordinatesFamilyRejected'
$x=New-Pins;$x.next.version='2026.12.24.1';$x.next.tag='cafe-github-home-controller-v2026.12.24.1';Check $x 'CoordinatesTransitionRejected'
$x=New-Pins;$x.next.assets.'CafeManagedUpdateHost.exe'=$x.current.assets.'CafeManagedUpdateHost.exe';Check $x 'CoordinatesTransitionRejected'
$x=New-Pins;$x.companion.releaseId='2';Check $x 'CoordinatesReleaseRejected'
$x=New-Pins;$x.companion.assets.extra='f'*64;Check $x 'CoordinatesSchemaRejected'
$x=New-Pins;$x.trust.rootSha256='not-a-hash';Check $x 'CoordinatesDigestRejected'
$x=New-Pins;$x.next.assets.Remove('controller-maintenance-helper-proof.jsonl');Check $x 'CoordinatesSchemaRejected'
Write-Host 'PASS: exact coordinate shape and refusal gates only; no proof or activation.'
