#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$area=Join-Path ([IO.Path]::GetTempPath()) ('CafeHelperProvisionFixture-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $area 'Managed'
$entryDir=Join-Path $root 'entry'
$null=[IO.Directory]::CreateDirectory($entryDir)
$entry=Join-Path $entryDir 'CafeManagedUpdateHost.exe'
$lock=$null;$image=$null;$helper=$null
try{
    [IO.File]::WriteAllBytes($entry,[byte[]](1..128))
    $lock=[IO.FileStream]::new((Join-Path $root 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
    $image=[IO.FileStream]::new($entry,'Open','Read','Read')
    $digest=(Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant()
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $pair='a'*64
    $builder=Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'home-remote/managed/native/Build-CafeHomeControllerMaintenanceHelper.ps1'
    $build=& $builder -OutputDirectory (Join-Path $area 'review') -ReviewCandidate
    $helper=[IO.FileStream]::new($build.Executable,'Open','Read','Read')
    $bytes=[IO.File]::ReadAllBytes($build.Executable)
    $mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerHelperProvision.psm1') -Force -PassThru -DisableNameChecking
    & $mod {
        param($r,$lock,$image,$helper,$digest,$owner,$pair,$bytes,$helperSha)
        if(Test-CafeControllerMaintenanceHelperActivationCapability $bytes){throw 'Review-only helper gained activation authority.'}
        $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';ControllerReview=$false;UpdateTrial=$null;
            HandoffLock=$lock;Record=@{owner=$owner;controller=$digest};StillOwnsRoute={$true}}
        $proof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;ControllerSha256=$digest;Version='2026.12.24.16';SourceSha=('b'*40)}
        $null=& $script:State {param($r,$l,$b,$p,$im,$proof) Initialize-CafeControllerAutoSelection $r $l $b $p $im $proof {$true}} $r $lock $boot.Record $pair $image $proof
        # Deliberately fabricate a success result at the private boundary; the
        # exact review helper still must be rejected by actual byte capability.
        $review=@{Status='CurrentControllerHelperProofVerifiedHeld';Owner=$owner;Pair=$pair;Version=$proof.Version;SourceSha=$proof.SourceSha;
            ControllerSha256=$digest;HelperDigest=$helperSha;HelperProofDigest=('c'*64);HelperLease=$helper;ControllerLease=$image}
        $result=Publish-CafeCurrentControllerHelperBinding $r $lock $boot $review {$true}
        if($result -cne 'HelperBindingNotAuthorized' -or [IO.Directory]::Exists((Join-Path $r 'controller-maintenance')) -or
           [IO.File]::Exists((Join-Path $r 'github-home-controller-helper-binding.v1'))){
            throw 'Review-only or altered helper modified managed provisioning.'
        }
        $result=Start-CafeCurrentControllerMaintenanceHelper $r $lock $boot $review @{} @{} {$true}
        if($result -isnot [string] -or $result -ceq 'HelperLaunchRequestedNotAcknowledged' -or
           [IO.File]::Exists((Join-Path $r 'github-home-controller-intent.v1'))){throw 'Unbound helper launch requested.'}
        # Exact worker's discovery guard must refuse the review marker
        # before any network operation, despite a fabricated selected binding.
        $dir=Join-Path $r 'controller-maintenance'
        $null=[IO.Directory]::CreateDirectory($dir)
        $path=Join-Path $dir 'CafeHomeControllerMaintenanceHelper.exe'
        [IO.File]::WriteAllBytes($path,$bytes)
        function Save-CafeControllerMaintenanceCandidateReview { throw 'Review-only helper initiated network discovery.' }
        $result=Find-CafeScheduledControllerReview @{Root=$r;Current=@{HelperDigest=$helperSha};Paths=@{}}
        if($result){throw 'Review-only helper generated scheduled offer.'}
    } $root $lock $image $helper $digest $owner $pair $bytes $build.Sha256
    'PASS: native review-only helper has no activation capability; forged success cannot provision files or create launch intent. Scheduled network discovery refused before any request. No real helper run.'
}finally{
    if($helper){$helper.Dispose()};if($image){$image.Dispose()};if($lock){$lock.Dispose()}
    $full=[IO.Path]::GetFullPath($area);$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeHelperProvisionFixture-[a-f0-9]{32}\z'){[IO.Directory]::Delete($full,$true)}
}
