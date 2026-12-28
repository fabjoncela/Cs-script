#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$directory=Join-Path $parent ('CenterStatusIntegrationFixture-'+[guid]::NewGuid().ToString('N'))
try{
    $result=& (Join-Path $PSScriptRoot 'New-CafeControlCenterHomeStatusSourceReview.ps1') -OutputDirectory $directory
    if($result.Status -cne 'SourceReviewOnlyNoAdmission'){throw 'Unexpected source admission.'}
    . (Join-Path $directory 'CafeControlCenterHomeStatus-ReviewOnly.ps1') -NoShow
    if(Get-CafeCenterIndependentHomeStatusAdmissionReview){throw 'Unexpected compiled admission.'}
    # Fixed isolated runspace; mock all local IO so no real pair or native
    # controller can be observed. Native transport is a tripwire, not invoked.
    function Test-CafeCenterFile {return $false}
    function Read-CafeCenterJson {return @{Environment='HomePC'}}
    function Get-CafeCenterField($Row,$Name){return $Row[$Name]}
    function Test-CafeCenterLiveAgent {throw 'not called'}
    function Get-CafeCenterExactDigest {throw 'not called'}
    function Get-CafeCenterPairTag {throw 'not called'}
    function Get-CafeCenterBindingEntropy {throw 'not called'}
    function Get-CafeCenterBoundHomeTrust {return}
    function Test-CafeCenterLocalPathPresent {return $false}
    function Get-CafeCenterCoreEntryTrust {throw 'not called'}
    function Get-CafeCenterVerifiedCoreRuntimeStatus {throw 'not called'}
    function Test-CafeCenterHomeTransportMode {throw 'Unadmitted mode probe'}
    function Read-CafeCenterFixedHomeStatusProcess {throw 'Unadmitted native launch'}
    function Get-CafeCenterHeldHomeStatusReview {throw 'Unadmitted transport'}
    function Get-Result {
        $j=Start-CafeCenterStatusJob 'C:\fixture\CafeLauncher' -IncludeRetainedProof
        if(-not $j){throw 'Fixed worker failed.'}
        $clock=[Diagnostics.Stopwatch]::StartNew()
        do{$r=Read-CafeCenterStatusJob $j;Start-Sleep -Milliseconds 20}while($r.Status -ceq 'Checking' -and $clock.ElapsedMilliseconds -lt 5000)
        if($r.Status -cne 'Checked' -or -not $j.Finished){throw 'Worker failed or unsafe probe occurred.'}
        return $r
    }
    $r=Get-Result
    if($r.Rows.Count -ne 4 -or @($r.Rows|Where-Object Version -cne 'Unknown').Count){throw 'Missing admission produced verified version.'}
    # Deliberately invalid fixture metadata, copied as fixed local function
    # body into worker, not an input accepted by generated production source.
    function Get-CafeCenterIndependentHomeStatusAdmissionReview {return @{Capability='HeldReadOnlyHomeStatusContainedV1';ControllerDigest=('a'*64);ControllerVersion='2026.12.26.2'}}
    $r=Get-Result
    if($r.Rows.Count -ne 4 -or @($r.Rows|Where-Object Version -cne 'Unknown').Count){throw 'Invalid admission produced verified version.'}
    # Valid-shaped inert fixture verifies projection mapping, NOT actual
    # independent admission. No real transport is called; native tripwire
    # remains. Exact fixed worker may only call the reviewed status function.
    function Get-CafeCenterIndependentHomeStatusAdmissionReview {return @{Capability='HeldReadOnlyHomeStatusContainedV1';ControllerDigest=('a'*64);ControllerVersion='2026.12.27.3';IndependentProofDigest=('b'*64)}}
    function Test-CafeCenterHomeTransportMode {return $true}
    function Get-CafeCenterHeldHomeStatusReview {
        param($Root,$AdmittedControllerDigest,$AdmittedControllerVersion)
        if($AdmittedControllerDigest -cne ('a'*64) -or $AdmittedControllerVersion -cne '2026.12.27.3'){throw 'Wrong fixture coordinates'}
        return [pscustomobject]@{Cafe='2026.12.27.2';Agent='2026.12.27.2';Controller='2026.12.27.3';Starter='Unknown';AgentHealth='Not confirmed';Updates='Not checked';Reason='HomeRuntimeVerified'}
    }
    $r=Get-Result
    if(($r.Rows.Version -join ',') -cne '2026.12.27.2,2026.12.27.2,2026.12.27.3,Unknown' -or $r.Rows[1].Running -cne 'Not confirmed' -or @($r.Rows|Where-Object Update -cne 'Not checked').Count){throw 'Closed fixture projection confused retained proof with running status or update discovery.'}
    function Get-CafeCenterHeldHomeStatusReview {
        return [pscustomobject]@{Reason='HomeRecoveryRequired'}
    }
    $r=Get-Result
    if(@($r.Rows|Where-Object Version -cne 'Unknown').Count){throw 'Recovery state claimed retained proof.'}
    function Read-CafeCenterJson {return @{Environment='InternetCafe'}}
    function Get-CafeCenterIndependentHomeStatusAdmissionReview {throw 'Core must not enter Home admission'}
    $r=Get-Result
    if($r.Rows.Count -ne 1 -or $r.Rows[0].ReasonCode -cne 'CoreUnavailable'){throw 'Regular Core path changed.'}
    'PASS: canonical single-file source generation; real fixed worker Unknown for missing/invalid admission; inert separate-version projection; regular Core disjoint. No native launch or live state.'
}finally{
    $item=Get-Item -LiteralPath $directory -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CenterStatusIntegrationFixture-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $directory -Recurse -Force}
}
