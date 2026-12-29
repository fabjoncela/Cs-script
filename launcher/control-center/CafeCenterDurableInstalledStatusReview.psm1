#Requires -Version 5.1
# Distinct durable installed-only source review. Historical fixed native hosts
# and holders are unchanged. Only a future independently attested native host
# may call this private module after authenticating its own code and scope.
# No loose entry point, update, enrollment, execution or operation authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:VersionPattern='\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'
$script:VerifierPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
$script:RootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
function Test-CafeDurableSelectionShape($Selection){
    if($Selection -isnot [pscustomobject] -or (@($Selection.PSObject.Properties.Name|Sort-Object)-join ',') -cne 'Floor,Snapshot,Source,Status,Version'){return $false}
    foreach($key in @('Floor','Snapshot','Source','Status','Version')){if($Selection.$key -isnot [string]){return $false}}
    if($Selection.Status -cne 'DurableSelectionReviewOnly' -or -not (Test-CafeDurableSemanticVersion $Selection.Version) -or
       -not (Test-CafeDurableSemanticVersion $Selection.Floor) -or $Selection.Source -cnotmatch '\A[a-f0-9]{40}\z' -or
       $Selection.Snapshot -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
    try{return ([version]$Selection.Version -gt [version]$Selection.Floor)}catch{return $false}
}
function Test-CafeDurableSameSelection($Before,$After){
    return ((Test-CafeDurableSelectionShape $Before) -and (Test-CafeDurableSelectionShape $After) -and
        $Before.Version -ceq $After.Version -and $Before.Source -ceq $After.Source -and
        $Before.Floor -ceq $After.Floor -and $Before.Snapshot -ceq $After.Snapshot)
}
function Read-CafeCenterDurableActiveSelection(
    $Resources,[IO.FileStream]$ActivityFence,[string]$Root,[string]$ExpectedOwner,
    [string]$ExpectedController,[string]$ExpectedPair,[type]$FenceType
){
    # Actual held activity lease CanWrite is required by the authentic
    # canonical DesktopRead state reader; this function NEVER writes it.
    # This installed-only capability does not invoke native --home-status;
    # no native/live/controller health is inferred from installed bytes.
    if(-not $FenceType -or $FenceType.FullName -cne 'CafeLauncher.CenterNative.InstalledSelectionPathFence' -or -not $Resources -or $Resources.Controller -cne $ExpectedController -or
       -not $ActivityFence -or -not $ActivityFence.CanRead -or -not $ActivityFence.CanWrite -or
       $ActivityFence.Name -ine (Join-Path $Root 'activity.lock') -or
       $Root -ine (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed') -or
       $ExpectedOwner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $ExpectedController -cnotmatch '\A[a-f0-9]{64}\z' -or
       $ExpectedPair -cnotmatch '\A[a-f0-9]{64}\z'){return 'DurableSelectionUnavailable'}
    if(-not $Resources.IsExact()){return 'DurableSelectionUnavailable'}
    $ps=[PowerShell]::Create()
    try{
        # Separate local runspace prevents same-name module shadowing from the
        # companion or host package. Import only exact held flat resources.
        $null=$ps.AddScript(@'
param($Directory,$Activity,$ExpectedRoot,$Owner,$Controller,$Pair,$NativeFence)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$signIn=Import-Module (Join-Path $Directory 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
try{
    $result=& $signIn {
        param($dir,$activity,$root,$owner,$controller,$pair,$nativeFence)
        function Hold-SelectionLocalState([string]$leaf) {
            $path=Join-Path $root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p} $path
            $f=[IO.FileStream]::new($path,'Open','Read','Read')
            if($f.Length -lt 1 -or $f.Length -gt 512KB -or -not $stateFence.ExactFile($f,$path)){$f.Dispose();throw 'Closed state input unavailable.'}
            return $f
        }
        $holds=[Collections.Generic.List[IO.FileStream]]::new();$stateFence=$null;$pairFence=$null
        try {
        $stateFence=$nativeFence::Hold($root)
        foreach($leaf in @('github-home-active.v1','github-home-signin-recovery.v1')){$holds.Add((Hold-SelectionLocalState $leaf))}
        $pairPath=Join-Path ([IO.Path]::GetDirectoryName($root)) 'HomeRemote\Device.json'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $pairPath
        $pairFence=$nativeFence::Hold([IO.Path]::GetDirectoryName($pairPath))
        $pairFile=[IO.FileStream]::new($pairPath,'Open','Read','Read');$holds.Add($pairFile)
        if($pairFile.Length -lt 1 -or $pairFile.Length -gt 64KB -or -not $pairFence.ExactFile($pairFile,$pairPath)){throw 'Pairing scope unavailable.'}
        function Test-HeldStateIdentity {
            if(-not $stateFence.Matches() -or -not $pairFence.Matches()){return $false}
            foreach($f in $holds){
                $pathFence=if($f.Name -ieq $pairPath){$pairFence}else{$stateFence}
                if(-not $pathFence.ExactFile($f,$f.Name)){return $false}
            }
            return $true
        }
        function Read-OneExactSelection {
            if(-not (Test-HeldStateIdentity)){throw 'Selection input identity unavailable.'}
            $context=Get-CafeHomeSignInJournalContext
            if($context.Root -ine $root -or -not(Test-CafeHomeHandoffOwner $owner)){throw 'Selection owner unavailable.'}
            foreach($leaf in @('github-core-state.v1','github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','github-home-controller-intent.v1','github-home-controller-claim.v1','github-home-controller-helper-migration.v1','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
                $p=Join-Path $root $leaf
                & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $p
                if([IO.File]::Exists($p)){throw 'Selection recovery required.'}
            }
            $record=Read-CafeGitHubHomeBootReceipt $context $owner $controller
            if($record.verifier -cne '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' -or
               $record.root -cne '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940' -or
               $record.verifierPath -ine (Join-Path ([IO.Path]::GetDirectoryName($root)) 'GitHubTrust\Home\gh.exe') -or
               $record.rootPath -ine (Join-Path ([IO.Path]::GetDirectoryName($root)) 'GitHubTrust\Home\trusted-root.jsonl')){throw 'Selection trust policy unavailable.'}
            $policy=@{Owner=$owner;Version=$record.version;Controller=$controller;Legacy=$record.legacy}
            $journal=Read-CafeHomeSignInJournal $context $policy
            # ExplicitConsent merely constructs existing typed route readers;
            # no route setter, task start, migration or update is invoked.
            $routes=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $owner -ApprovedLegacyArgumentsSha256 $record.legacy -AuthenticatedControllerSha256 $controller -ExplicitConsent
            if((Get-CafeHomeSignInPosition $routes $journal) -cne 'Managed'){throw 'Selection route unavailable.'}
            $actualPair=Get-CafeGitHubHomeDesktopPair $context
            if($actualPair.PairTag -cne $pair -or (Get-CafeControllerPairDigest $context) -cne $pair){throw 'Selection pairing unavailable.'}
            if($record.Contains('autoUpdates') -and $record.autoUpdates){
                if(-not ($holds|Where-Object Name -ieq (Join-Path $root 'github-home-update-state.v1'))){$holds.Add((Hold-SelectionLocalState 'github-home-update-state.v1'))}
                $update=Import-Module (Join-Path $dir 'CafeManagedGitHubHomeUpdateState.psm1') -PassThru -DisableNameChecking
                try{$selected=& $update {param($r,$f,$e) Read-CafeGitHubHomeDesktopSelection $r $f $e} $root $activity $record}
                finally{Remove-Module $update -ErrorAction SilentlyContinue}
                if($selected.Pending){throw 'Active update selection unavailable.'}
            }else{
                $selected=[ordered]@{Active=$record.version;Source=$record.source;High=$record.version;Pending=''}
            }
            # Canonical state comparison remains internal. Do not emit any
            # boot/journal/pair/owner/route values to the outside runspace.
            # Reuse the enrolled strict floor; do not lower update high water
            # or derive a candidate from a directory, process, or Latest.
            $activeVersion=& $script:Core {param($v) Get-CafeManagedVersion $v} $selected.Active
            $enrollmentFloor=& $script:Core {param($v) Get-CafeManagedVersion $v} $record.minimumVersion
            if($activeVersion -le $enrollmentFloor -or $selected.Source -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Selection authority unavailable.'}
            $heldDigests=[ordered]@{}
            foreach($f in $holds){
                $f.Position=0;$fileSha=[Security.Cryptography.SHA256]::Create()
                try{$heldDigests[[IO.Path]::GetFileName($f.Name)]=[BitConverter]::ToString($fileSha.ComputeHash($f)).Replace('-','').ToLowerInvariant()}
                finally{$fileSha.Dispose();$f.Position=0}
            }
            $snapshot=ConvertTo-Json -InputObject ([ordered]@{Record=$record;Journal=$journal;Pair=$actualPair.PairTag;Origin=$actualPair.Origin;Selected=$selected;HeldDigests=$heldDigests}) -Depth 30 -Compress
            $sha=[Security.Cryptography.SHA256]::Create()
            try{$digest=[BitConverter]::ToString($sha.ComputeHash([Text.UTF8Encoding]::new($false,$true).GetBytes($snapshot))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
            if(-not (Test-HeldStateIdentity)){throw 'Selection input identity changed.'}
            # Internal digest only; the holder receipt never exposes the scope.
            return [pscustomobject]@{Status='DurableSelectionReviewOnly';Version=[string]$selected.Active;Source=[string]$selected.Source;Floor=[string]$record.minimumVersion;Snapshot=$digest}
        }
        $before=Read-OneExactSelection;$after=Read-OneExactSelection
        if((ConvertTo-Json -InputObject $before -Compress) -ceq (ConvertTo-Json -InputObject $after -Compress)){return $before}
        return 'DurableSelectionUnavailable'
        } finally {foreach($h in $holds){$h.Dispose()};if($pairFence){$pairFence.Dispose()};if($stateFence){$stateFence.Dispose()}}
    } $Directory $Activity $ExpectedRoot $Owner $Controller $Pair $NativeFence
    if($result -is [pscustomobject] -and $result.Status -ceq 'DurableSelectionReviewOnly'){return $result}
    return 'DurableSelectionUnavailable'
}catch{return 'DurableSelectionUnavailable'}finally{Remove-Module $signIn -ErrorAction SilentlyContinue}
'@).AddArgument($Resources.Directory).AddArgument($ActivityFence).AddArgument($Root).AddArgument($ExpectedOwner).AddArgument($ExpectedController).AddArgument($ExpectedPair).AddArgument($FenceType)
        $result=@($ps.Invoke())
        if($Resources.IsExact() -and -not $ps.HadErrors -and $result.Count -eq 1 -and (Test-CafeDurableSelectionShape $result[0])){return $result[0]}
        return 'DurableSelectionUnavailable'
    }catch{return 'DurableSelectionUnavailable'}finally{$ps.Dispose()}
}

function Get-CafeDurableHeldDigest([IO.FileStream]$Stream,[long]$Limit){
    if(-not $Stream -or -not $Stream.CanRead -or $Stream.CanWrite -or $Stream.Length -lt 1 -or $Stream.Length -gt $Limit){throw 'Retained proof input unavailable.'}
    $Stream.Position=0;$sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Stream)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose();$Stream.Position=0}
}
function Test-CafeDurableOffer($Selection,$Offer){
    if(-not (Test-CafeDurableSelectionShape $Selection) -or -not $Offer -or
       $Offer.Status -cne 'ImmutableReleaseLocatedNotVerified' -or $Offer.Family -cne 'Home' -or
       $Offer.Version -cne $Selection.Version -or $Offer.SourceSha -cne $Selection.Source -or
       $Offer.Tag -cne ('cafe-github-home-v'+$Selection.Version) -or $Offer.Assets -isnot [hashtable] -or $Offer.Assets.Count -ne 3){return $false}
    $limits=@{'cafe-home-runtime.manifest.json'=8KB;'cafe-home-runtime.zip'=16MB;'runtime-proof.jsonl'=4MB}
    foreach($name in $limits.Keys){
        $asset=$Offer.Assets[$name]
        if(-not $asset -or $asset.Name -cne $name -or $asset.Bytes -isnot [long] -or
           $asset.Bytes -lt 1 -or $asset.Bytes -gt $limits[$name] -or
           $asset.Sha256 -isnot [string] -or $asset.Sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           $asset.Uri -cne ('https://github.com/fabjoncela/Cs-script/releases/download/'+$Offer.Tag+'/'+$name)){return $false}
    }
    return $true
}
function Test-CafeDurablePublicRelease($Selection,$Offer,$Release){
    # The existing exact locator checks tag object and immutable inventory.
    # Re-read the closed public release row to require Home prerelease policy
    # and match the same asset metadata before reading retained input bytes.
    if(-not (Test-CafeDurableOffer $Selection $Offer) -or -not $Release -or
       $Release.tag_name -cne $Offer.Tag -or $Release.immutable -isnot [bool] -or -not $Release.immutable -or
       $Release.draft -isnot [bool] -or $Release.draft -or $Release.prerelease -isnot [bool] -or -not $Release.prerelease -or
       -not $Release.published_at -or @($Release.assets).Count -ne 3){return $false}
    $ids=@{};$names=@{}
    foreach($asset in $Release.assets){
        $name=$asset.name
        if($name -isnot [string] -or $name -cnotin @($Offer.Assets.Keys) -or $names.ContainsKey($name) -or
           ($asset.id -isnot [int] -and $asset.id -isnot [long]) -or $asset.id -le 0 -or $ids.ContainsKey([long]$asset.id)){return $false}
        $pin=$Offer.Assets[$name]
        if($asset.state -cne 'uploaded' -or ($asset.size -isnot [int] -and $asset.size -isnot [long]) -or
           $asset.size -ne $pin.Bytes -or $asset.digest -cne ('sha256:'+$pin.Sha256) -or $asset.browser_download_url -cne $pin.Uri){return $false}
        $names[$name]=$true;$ids[[long]$asset.id]=$true
    }
    return $true
}
function Get-CafeDurableHeldProofMetadata($Selection,$Offer,$Slot,$Fence,[string]$Directory){
    # Caller has already invoked the actual retained proof verifier. These
    # are the SAME held materialized payload + verified manifest/ZIP/proof
    # handles; never use a loose file path or newest release.
    if(-not (Test-CafeDurableOffer $Selection $Offer) -or -not $Slot -or
       $Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Slot.Family -cne 'Home' -or
       $Slot.Version -cne $Selection.Version -or $Slot.SourceSha -cne $Selection.Source -or
       $Slot.LauncherPath -ine (Join-Path $Directory 'cafe.bat') -or $Slot.AgentPath -ine (Join-Path $Directory 'HomeRemote.ps1') -or
       $Fence.GetType().FullName -cne 'CafeLauncher.CenterNative.InstalledSelectionPathFence' -or -not $Fence.Matches() -or
       @($Slot.Handles).Count -ne 5){throw 'Closed retained runtime selection unavailable.'}
    $limits=@{'cafe.bat'=16MB;'HomeRemote.ps1'=16MB;'cafe-home-runtime.manifest.json'=8KB;'cafe-home-runtime.zip'=16MB;'runtime-proof.jsonl'=4MB}
    $digests=@{}
    foreach($leaf in $limits.Keys){
        $path=Join-Path $Directory $leaf
        $match=@($Slot.Handles|Where-Object {$_ -is [IO.FileStream] -and $_.Name -ieq $path})
        if($match.Count -ne 1 -or -not $Fence.ExactFile($match[0],$path)){throw 'Retained runtime pathname/identity unavailable.'}
        $file=$match[0];$digest=Get-CafeDurableHeldDigest $file $limits[$leaf]
        if($Offer.Assets.ContainsKey($leaf)){
            $pin=$Offer.Assets[$leaf]
            if($file.Length -ne $pin.Bytes -or $digest -cne $pin.Sha256){throw 'Retained proof bytes differ from immutable release.'}
        }
        $digests[$leaf]=$digest
    }
    if($digests['cafe.bat'] -cne $Slot.LauncherSha256 -or -not $Fence.Matches()){throw 'Exact held launcher changed.'}
    # The actual slot verifies the closed two-file archive and compares the
    # materialized BAT/Agent byte-for-byte; derive both hashes from its holds.
    return [pscustomobject]@{Launcher=$digests['cafe.bat'];Agent=$digests['HomeRemote.ps1']}
}
function Open-CafeCenterDurableRuntimeProof($Selection,$Offer,$RuntimeModule,[type]$FenceType){
    if(-not (Test-CafeDurableOffer $Selection $Offer) -or
       $RuntimeModule -isnot [Management.Automation.PSModuleInfo] -or $RuntimeModule.Name -cne 'CafeManagedGitHubRuntimeAttestation' -or
       $FenceType.FullName -cne 'CafeLauncher.CenterNative.InstalledSelectionPathFence'){throw 'Durable proof prerequisite unavailable.'}
    # Called only by an exact future native bundle; imported RuntimeModule is
    # its already authenticated and path-held code, never a caller file.
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
    $dir=Join-Path $root ('GitHubRuntimeIntake\Home\cafe-home-runtime-'+$Selection.Version)
    $trust=Join-Path $root 'GitHubTrust\Home'
    $fence=$null;$slot=$null;$keep=$false
    try{
        $fence=$FenceType::Hold($dir)
        $slot=& $RuntimeModule {
            param($s,$v,$r,$vp,$rp)
            Open-CafePublishedGitHubRuntimeSlot -Family Home -Version $s.Version -MinimumVersion $s.Floor -ApprovedSourceSha $s.Source -VerifierPath $v -TrustedRootPath $r -IndependentVerifierSha256 $vp -IndependentRootSha256 $rp
        } $Selection (Join-Path $trust 'gh.exe') (Join-Path $trust 'trusted-root.jsonl') $script:VerifierPin $script:RootPin
        $meta=Get-CafeDurableHeldProofMetadata $Selection $Offer $slot $fence $dir
        $proof=[pscustomobject]@{Slot=$slot;Offer=$Offer;Fence=$fence;Directory=$dir;Launcher=$meta.Launcher;Agent=$meta.Agent}
        $proof|Add-Member -MemberType ScriptMethod -Name Dispose -Value {try{$this.Slot.Dispose()}finally{$this.Fence.Dispose()}}
        $keep=$true;return $proof
    }finally{
        if(-not $keep){try{if($slot){$slot.Dispose()}}finally{if($fence){$fence.Dispose()}}}
    }
}
function Get-CafeDurableInstalledReceipt($Before,$After,$Proof,[string]$ControllerVersion,[long]$Started,[long]$Now){
    if(-not (Test-CafeDurableSameSelection $Before $After) -or -not $Proof -or
       -not (Test-CafeDurableSemanticVersion $ControllerVersion) -or $Started -le 0 -or $Now -lt $Started -or
       $Now-$Started -gt [TimeSpan]::FromSeconds(30).Ticks){return 'ProjectionUnavailable'}
    $meta=Get-CafeDurableHeldProofMetadata $After $Proof.Offer $Proof.Slot $Proof.Fence $Proof.Directory
    if($meta.Agent -cne $Proof.Agent -or $meta.Launcher -cne $Proof.Launcher){return 'RetainedProofUnavailable'}
    # A verified installed selection never grants live health/controls.
    return ('{"schema":1,"status":"DurableInstalledActiveSelectionProofOnlyV1","runtime":"'+$After.Version+'","agent":"'+$After.Version+'","controller":"'+$ControllerVersion+'","nativeStatus":"Unknown","observedUtcTicks":'+$Now.ToString([Globalization.CultureInfo]::InvariantCulture)+'}')
}
function Test-CafeDurableEligibility([scriptblock]$Guard){
    $value=& $Guard
    return ($value -is [bool] -and $value)
}
function Assert-CafeDurableExistingLockPath([string]$Path){
    if([IO.Path]::GetFullPath($Path) -ine $Path -or ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){throw 'Invalid fixed lock path.'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $attrs=[IO.File]::GetAttributes($p)
        if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or [bool]($attrs -band [IO.FileAttributes]::Directory) -ne ($p -ine $Path)){throw 'Invalid existing lock path.'}
    }
}
function Open-CafeDurableActivityFence([string]$Path,[scriptblock]$Eligible){
    # Existing lock only, no creation, no replay; caller's fixed native
    # eligibility guard rechecks owner/mode/desktop before every attempt.
    $clock=[Diagnostics.Stopwatch]::StartNew()
    do{
        if(-not (Test-CafeDurableEligibility $Eligible)){throw 'Durable capture owner scope unavailable.'}
        $held=$null
        try{
            Assert-CafeDurableExistingLockPath $Path
            $held=[IO.FileStream]::new($Path,'Open','ReadWrite','None')
        }catch{
            $e=$_.Exception;while($e.InnerException){$e=$e.InnerException}
            if($e -isnot [IO.IOException] -or $e.HResult -ne -2147024864){throw}
        }
        if($held){
            $keep=$false
            try{if($clock.ElapsedMilliseconds -gt 2500 -or -not (Test-CafeDurableEligibility $Eligible)){throw 'Durable capture eligibility or deadline changed.'};$keep=$true;return ,$held}
            finally{if(-not $keep){$held.Dispose()}}
        }
        $left=2500-$clock.ElapsedMilliseconds
        if($left -le 0){break}
        Start-Sleep -Milliseconds ([int][Math]::Min(125,$left))
    }while($clock.ElapsedMilliseconds -lt 2500)
    throw 'Existing activity lock remained busy.'
}
function Test-CafeDurableSemanticVersion([string]$Version){
    if($Version -cnotmatch $script:VersionPattern){return $false}
    $date=[datetime]::MinValue
    return [datetime]::TryParseExact($Version.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)
}
function Invoke-CafeCenterDurableInstalledStatusReview(
    $Resources,$RuntimeModule,$LocatorModule,[type]$FenceType,[string]$ExpectedOwner,
    [string]$ExpectedController,[string]$ExpectedPair,[string]$ControllerVersion,
    [scriptblock]$Eligible,[scriptblock]$ReadScopeSnapshot
){
    # PRIVATE native-host seam. Fixed future host owns the independently
    # verified controller/companion, trust closure and exact scope guards;
    # never accept these from an external parameter, network or UI.
    $started=[DateTime]::UtcNow.Ticks;$stage='OwnerScope';$activity=$null;$centerLock=$null;$heldProof=$null;$managedFence=$null;$beforeLockIdentity=$null;$centerFence=$null
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
    $managed=Join-Path $root 'Managed';$center=Join-Path $root 'ControlCenter'
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not (Test-CafeDurableSemanticVersion $ControllerVersion) -or
           $LocatorModule -isnot [Management.Automation.PSModuleInfo] -or $LocatorModule.Name -cne 'CafeManagedGitHubReleaseLocator' -or
           -not (Test-CafeDurableEligibility $Eligible)){return $stage}
        $stage='ActivityBusy'
        $lockType=$FenceType.Assembly.GetType('CafeLauncher.CenterNative.DurableInstalledExclusiveLockIdentity',$true)
        $ap=Join-Path $managed 'activity.lock'
        if(-not $managedFence){$managedFence=$lockType::Hold($ap)}
        $activity=Open-CafeDurableActivityFence $ap $Eligible
        if(-not $managedFence.Matches($activity)){return $stage}
        $stage='OwnerScope';$scopeBefore=& $ReadScopeSnapshot
        if($scopeBefore -isnot [string] -or $scopeBefore -cnotmatch '\A[a-f0-9]{64}\z'){return $stage}
        $stage='SelectionUnavailable'
        $before=Read-CafeCenterDurableActiveSelection $Resources $activity $managed $ExpectedOwner $ExpectedController $ExpectedPair $FenceType
        if(-not (Test-CafeDurableSelectionShape $before)){return $stage}
        # Release normal agent activity fence before every network/proof read.
        $activity.Dispose();$activity=$null
        $beforeLockIdentity=$managedFence;$managedFence.Dispose();$managedFence=$null
        $stage='ImmutableReleaseUnavailable'
        $offer=& $LocatorModule {param($v,$f) Resolve-CafeImmutableGitHubRuntime -Family Home -Version $v -MinimumVersion $f} $before.Version $before.Floor
        if(-not (Test-CafeDurableOffer $before $offer)){return $stage}
        $release=& $LocatorModule {param($t) Get-CafeImmutableGitHubJson ('releases/tags/'+$t)} $offer.Tag
        if(-not (Test-CafeDurablePublicRelease $before $offer $release)){return $stage}
        $stage='RetainedProofUnavailable'
        $heldProof=Open-CafeCenterDurableRuntimeProof $before $offer $RuntimeModule $FenceType
        if(-not $heldProof){return $stage}
        $stage='CaptureExpired';if([DateTime]::UtcNow.Ticks-$started -gt [TimeSpan]::FromSeconds(30).Ticks){return $stage}
        $stage='ActivityBusy'
        $lockType=$FenceType.Assembly.GetType('CafeLauncher.CenterNative.DurableInstalledExclusiveLockIdentity',$true)
        $ap=Join-Path $managed 'activity.lock'
        if(-not $managedFence){$managedFence=$lockType::Hold($ap)}
        $activity=Open-CafeDurableActivityFence $ap $Eligible
        if(-not $managedFence.Matches($activity) -or -not $managedFence.SameIdentity($beforeLockIdentity)){return $stage}
        $cp=Join-Path $center 'install.lock'
        $centerFence=$lockType::Hold($cp)
        Assert-CafeDurableExistingLockPath $cp
        $centerLock=[IO.FileStream]::new($cp,'Open','Read','None')
        if(-not $centerFence.Matches($centerLock)){return $stage}
        $stage='ScopeChanged';$scopeNow=& $ReadScopeSnapshot
        if(-not (Test-CafeDurableEligibility $Eligible) -or $scopeNow -isnot [string] -or $scopeNow -cne $scopeBefore){return $stage}
        $stage='SelectionChanged'
        $after=Read-CafeCenterDurableActiveSelection $Resources $activity $managed $ExpectedOwner $ExpectedController $ExpectedPair $FenceType
        if(-not (Test-CafeDurableSameSelection $before $after)){return $stage}
        $stage='ScopeChanged';$scopeNow=& $ReadScopeSnapshot
        if(-not (Test-CafeDurableEligibility $Eligible) -or $scopeNow -isnot [string] -or $scopeNow -cne $scopeBefore){return $stage}
        if(-not $managedFence.Matches($activity) -or -not $centerFence.Matches($centerLock)){return 'ScopeChanged'}
        $stage='CaptureExpired';if([DateTime]::UtcNow.Ticks-$started -gt [TimeSpan]::FromSeconds(30).Ticks){return $stage}
        $stage='ProjectionUnavailable'
        return Get-CafeDurableInstalledReceipt $before $after $heldProof $ControllerVersion $started ([DateTime]::UtcNow.Ticks)
    }catch{return $stage}
    finally{
        foreach($f in @($centerLock,$activity)){if($f){$f.Dispose()}}
        if($heldProof){$heldProof.Dispose()}
        if($centerFence){$centerFence.Dispose()};if($managedFence){$managedFence.Dispose()}
    }
}
Export-ModuleMember -Function @()
