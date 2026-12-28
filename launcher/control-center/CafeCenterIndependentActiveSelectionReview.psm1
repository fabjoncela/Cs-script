#Requires -Version 5.1
# Closed installed-active-selection proof only. No public export, no operational
# binding, no process/agent health or readiness. Caller must independently
# admit the exact controller proof, runtime proof and owner scope.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeStatusConsumerReview.ps1')
function Get-SelectionDigest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Read-SelectionExactBytes([IO.Stream]$Stream,[int]$Limit){
    if(-not $Stream.CanRead -or $Stream.Length -lt 1 -or $Stream.Length -gt $Limit){throw 'Exact selection resource length unavailable.'}
    $Stream.Position=0;$bytes=[byte[]]::new([int]$Stream.Length)
    for($i=0;$i -lt $bytes.Length;$i+=$got){$got=$Stream.Read($bytes,$i,$bytes.Length-$i);if($got -lt 1){throw 'Truncated selection resource.'}}
    if($Stream.ReadByte() -ne -1){throw 'Selection resource length changed.'};$Stream.Position=0
    return ,$bytes
}
function Get-HeldSelectionFenceType {
    # The separately attested native parent holds its exact own image through
    # the child lifetime and supplies the SHA in its cleared fixed environment.
    # No external loose DLL, dynamic compiler or caller module path admitted.
    $path=$env:CAFE_CENTER_SELECTION_NATIVE_PATH;$digest=$env:CAFE_CENTER_SELECTION_NATIVE_SHA256
    if(-not $path -or $digest -cnotmatch '\A[a-f0-9]{64}\z' -or [IO.Path]::GetFullPath($path) -ine $path){throw 'Exact native path fence image unavailable.'}
    $image=[IO.FileStream]::new($path,'Open','Read','Read')
    try{
        $bytes=Read-SelectionExactBytes $image 4MB
        if((Get-SelectionDigest $bytes) -cne $digest){throw 'Exact native path fence image changed.'}
        return ([Reflection.Assembly]::Load($bytes)).GetType('CafeLauncher.CenterNative.InstalledSelectionPathFence',$true)
    }finally{$image.Dispose()}
}
function Open-ExactControllerSelectionResources([IO.FileStream]$Controller,[string]$ApprovedController,[string]$InventoryDigest,[int]$InventoryCount,[string]$ScratchRoot,[type]$FenceType){
    # No reflection execution. Embedded code is authenticated by the exact
    # independently verified executable and its fixed resource inventory.
    if(-not $Controller -or -not $Controller.CanRead -or $Controller.CanWrite -or
       $ApprovedController -cnotmatch '\A[a-f0-9]{64}\z' -or $InventoryDigest -cnotmatch '\A[a-f0-9]{64}\z' -or $InventoryCount -lt 20 -or $InventoryCount -gt 80){throw 'Exact controller selection proof required.'}
    $bytes=Read-SelectionExactBytes $Controller 8MB
    if((Get-SelectionDigest $bytes) -cne $ApprovedController){throw 'Held controller identity changed.'}
    $assembly=[Reflection.Assembly]::ReflectionOnlyLoad($bytes)
    [string[]]$names=$assembly.GetManifestResourceNames();[Array]::Sort($names,[StringComparer]::Ordinal)
    if($names.Count -ne $InventoryCount -or (Get-SelectionDigest ($script:Utf8.GetBytes(($names -join [char]10)+[char]10))) -cne $InventoryDigest){throw 'Unreviewed controller resource inventory.'}
    if([IO.Path]::GetFullPath($ScratchRoot) -ine $ScratchRoot -or -not [IO.Directory]::Exists($ScratchRoot)){throw 'Closed native scratch required.'}
    for($p=$ScratchRoot;$p;$p=[IO.Path]::GetDirectoryName($p)){if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected selection resource root.'}}
    $dir=Join-Path $ScratchRoot 'controller-selection-modules'
    if([IO.Directory]::Exists($dir) -or [IO.File]::Exists($dir)){throw 'Selection resource root already exists.'}
    $null=[IO.Directory]::CreateDirectory($dir)
    $held=[Collections.Generic.List[IO.FileStream]]::new();$files=[Collections.Generic.List[string]]::new();$pins=@{};$total=0L;$keep=$false;$fence=$null
    try{
        if(-not $FenceType -or $FenceType.FullName -cne 'CafeLauncher.CenterNative.InstalledSelectionPathFence'){throw 'Exact native path fence required.'}
        $fence=$FenceType::Hold($dir)
        if(-not $fence.Matches()){throw 'Exact native module ancestry changed.'}
        foreach($name in $names){
            if($name -ceq 'CafeHomeController.Maintenance.v2' -or $name -ceq 'CafeHomeController.Invoke-CafeManagedHomeController.ps1'){continue}
            if($name -cnotmatch '\ACafeHomeController\.([A-Za-z][A-Za-z0-9]*\.psm1)\z'){throw 'Unexpected controller module resource.'}
            $leaf=$Matches[1];$path=Join-Path $dir $leaf;$resource=$assembly.GetManifestResourceStream($name)
            if(-not $resource){throw 'Controller resource unavailable.'}
            try{$content=Read-SelectionExactBytes $resource 2MB}finally{$resource.Dispose()}
            $total+=$content.Length;if($total -gt 8MB){throw 'Controller resource closure too large.'}
            $digest=Get-SelectionDigest $content;$pins[$path]=$digest
            $out=[IO.FileStream]::new($path,'CreateNew','Write','None');$files.Add($path)
            try{$out.Write($content,0,$content.Length);$out.Flush($true)}finally{$out.Dispose()}
            if([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected selection module.'}
            $file=[IO.FileStream]::new($path,'Open','Read','Read');$held.Add($file)
            if(-not $fence.ExactFile($file,$path) -or (Get-SelectionDigest (Read-SelectionExactBytes $file 2MB)) -cne $digest){throw 'Exact held module changed.'}
        }
        foreach($leaf in @('CafeManagedGitHubHomeSignIn.psm1','CafeManagedGitHubHomeUpdateState.psm1','CafeManagedCore.psm1','CafeManagedHomeSignInTaskRoute.psm1')){
            if((Join-Path $dir $leaf) -cnotin @($files)){throw 'Required selection module missing.'}
        }
        $result=[pscustomobject]@{Directory=$dir;Files=$files;Held=$held;Pins=$pins;Fence=$fence;Controller=$ApprovedController}
        $result|Add-Member -MemberType ScriptMethod -Name IsExact -Value {
            if(-not $this.Fence.Matches()){return $false}
            $entries=@([IO.Directory]::EnumerateFileSystemEntries($this.Directory))
            if($entries.Count -ne $this.Files.Count -or $this.Held.Count -ne $this.Files.Count){return $false}
            foreach($path in $entries){if($path -cnotin @($this.Files)){return $false}}
            foreach($file in $this.Held){if(-not $this.Fence.ExactFile($file,$file.Name) -or (Get-SelectionDigest (Read-SelectionExactBytes $file 2MB)) -cne $this.Pins[$file.Name]){return $false}}
            return $this.Fence.Matches()
        }
        if(-not $result.IsExact()){throw 'Exact module closure changed.'}
        $result|Add-Member -MemberType ScriptMethod -Name Dispose -Value {
            foreach($h in $this.Held){$h.Dispose()}
            $this.Fence.Dispose()
            # Never delete by a pathname after releasing its authenticated handle.
            # Bounded private diagnostic scratch may be retained for safe cleanup.
        }
        $keep=$true;return $result
    }finally{
        if(-not $keep){foreach($h in $held){$h.Dispose()};if($fence){$fence.Dispose()}}
    }
}
function Read-CafeCenterIndependentActiveSelection(
    $Resources,[IO.FileStream]$ActivityFence,[string]$Root,[string]$ExpectedOwner,
    [string]$ExpectedController,[string]$ExpectedPair,[string]$ExpectedVersion,[string]$ExpectedSource
){
    # Actual held activity lease CanWrite is required by the authentic
    # canonical DesktopRead state reader; this function NEVER writes it.
    # Native --home-status takes its own activity lock, therefore MUST be
    # observed separately before this reader acquires its final fence.
    if(-not $Resources -or $Resources.Controller -cne $ExpectedController -or
       -not $ActivityFence -or -not $ActivityFence.CanRead -or -not $ActivityFence.CanWrite -or
       $ActivityFence.Name -ine (Join-Path $Root 'activity.lock') -or
       $Root -ine (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed') -or
       $ExpectedOwner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $ExpectedController -cnotmatch '\A[a-f0-9]{64}\z' -or
       $ExpectedPair -cnotmatch '\A[a-f0-9]{64}\z' -or $ExpectedVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $ExpectedSource -cnotmatch '\A[a-f0-9]{40}\z'){return 'ActiveSelectionUnavailable'}
    if(-not $Resources.IsExact()){return 'ActiveSelectionUnavailable'}
    $ps=[PowerShell]::Create()
    try{
        # Separate local runspace prevents same-name module shadowing from the
        # companion or host package. Import only exact held flat resources.
        $null=$ps.AddScript(@'
param($Directory,$Activity,$ExpectedRoot,$Owner,$Controller,$Pair,$Version,$Source)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$signIn=Import-Module (Join-Path $Directory 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
try{
    $result=& $signIn {
        param($dir,$activity,$root,$owner,$controller,$pair,$version,$source)
        function Hold-SelectionLocalState([string]$leaf) {
            $path=Join-Path $root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p} $path
            $f=[IO.FileStream]::new($path,'Open','Read','Read')
            if($f.Length -lt 1 -or $f.Length -gt 512KB){$f.Dispose();throw 'Closed state input unavailable.'}
            return $f
        }
        $holds=[Collections.Generic.List[IO.FileStream]]::new()
        try {
        foreach($leaf in @('github-home-active.v1','github-home-signin-recovery.v1')){$holds.Add((Hold-SelectionLocalState $leaf))}
        function Read-OneExactSelection {
            $context=Get-CafeHomeSignInJournalContext
            if($context.Root -ine $root -or -not(Test-CafeHomeHandoffOwner $owner)){throw 'Selection owner unavailable.'}
            foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
                $p=Join-Path $root $leaf
                & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $p
                if([IO.File]::Exists($p)){throw 'Selection recovery required.'}
            }
            $record=Read-CafeGitHubHomeBootReceipt $context $owner $controller
            if($record.verifier -cne '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' -or
               $record.root -cne '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940' -or
               (& $script:Core {param($v) Get-CafeManagedVersion $v} $version) -lt (& $script:Core {param($v) Get-CafeManagedVersion $v} $record.minimumVersion)){throw 'Selection trust policy unavailable.'}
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
                if($selected.Active -cne $version -or $selected.Source -cne $source -or $selected.Pending){throw 'Active update selection unavailable.'}
            }else{
                if($record.version -cne $version -or $record.source -cne $source){throw 'Active base selection unavailable.'}
                $selected=[ordered]@{Active=$record.version;Source=$record.source;High=$record.version;Pending=''}
            }
            # Canonical state comparison remains internal. Do not emit any
            # boot/journal/pair/owner/route values to the outside runspace.
            return (ConvertTo-Json -InputObject ([ordered]@{Record=$record;Journal=$journal;Pair=$actualPair.PairTag;Origin=$actualPair.Origin;Selected=$selected}) -Depth 30 -Compress)
        }
        $before=Read-OneExactSelection;$after=Read-OneExactSelection
        if($before -is [string] -and $after -is [string] -and [string]::Equals($before,$after,[StringComparison]::Ordinal)){return 'ActiveSelectionVerifiedReviewOnly'}
        return 'ActiveSelectionUnavailable'
        } finally {foreach($h in $holds){$h.Dispose()}}
    } $Directory $Activity $ExpectedRoot $Owner $Controller $Pair $Version $Source
    if($result -is [string] -and $result -ceq 'ActiveSelectionVerifiedReviewOnly'){return $result}
    return 'ActiveSelectionUnavailable'
}catch{return 'ActiveSelectionUnavailable'}finally{Remove-Module $signIn -ErrorAction SilentlyContinue}
'@).AddArgument($Resources.Directory).AddArgument($ActivityFence).AddArgument($Root).AddArgument($ExpectedOwner).AddArgument($ExpectedController).AddArgument($ExpectedPair).AddArgument($ExpectedVersion).AddArgument($ExpectedSource)
        $result=@($ps.Invoke())
        if($Resources.IsExact() -and -not $ps.HadErrors -and $result.Count -eq 1 -and [string]$result[0] -ceq 'ActiveSelectionVerifiedReviewOnly'){return 'ActiveSelectionVerifiedReviewOnly'}
        return 'ActiveSelectionUnavailable'
    }catch{return 'ActiveSelectionUnavailable'}finally{$ps.Dispose()}
}
function Get-IndependentInstalledSelectionReceipt(
    [string]$SelectionResult,[string]$OldNativeReceipt,[string]$Controller,
    [string]$ControllerVersion,[string]$ExpectedRuntime,[string]$ExpectedAgent,[string]$ExpectedLauncher,
    [bool]$ExactScope,[long]$Started,[long]$Observed,[long]$Now
){
    # Private final projection, authentic scope and proof held by the distinct
    # host. No normal/live readiness authorization is ever conveyed.
    if($SelectionResult -cne 'ActiveSelectionVerifiedReviewOnly' -or -not $ExactScope -or
       $Started -le 0 -or $Observed -lt $Started -or $Observed -gt $Now -or $Now-$Started -gt [TimeSpan]::FromSeconds(15).Ticks -or
       $ExpectedRuntime -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $ControllerVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $ExpectedAgent -cnotmatch '\A[a-f0-9]{64}\z' -or $ExpectedLauncher -cnotmatch '\A[a-f0-9]{64}\z'){return 'InstalledSelectionUnavailable'}
    $old=ConvertFrom-CafeCenterHomeStatusReceipt $OldNativeReceipt $Controller
    if(-not $old -or $old.Status -cin @('HomeRecoveryRequired','HomeRouteChanged','HomeStateChanged')){return 'InstalledSelectionUnavailable'}
    $native='Unknown'
    if($old -and $old.Status -ceq 'HomeRuntimeVerified'){
        # Contradictory positive evidence is not explained away.
        if($old.Version -cne $ExpectedRuntime -or $old.AgentDigest -cne $ExpectedAgent -or $old.LauncherDigest -cne $ExpectedLauncher){return 'InstalledSelectionUnavailable'}
        $native='HomeRuntimeVerified'
    }
    # Negative native status stays Unknown; independent installed files do
    # not become a positive native controller/live process observation.
    return ('{"schema":1,"status":"InstalledActiveSelectionProofOnlyV1","runtime":"'+$ExpectedRuntime+'","agent":"'+$ExpectedRuntime+'","controller":"'+$ControllerVersion+'","nativeStatus":"'+$native+'","observedUtcTicks":'+$Observed.ToString([Globalization.CultureInfo]::InvariantCulture)+'}')
}
# Structural UI projection only; a future separately admitted holder must
# authenticate the exact native host, manifest and plan before invocation.
function Get-IndependentInstalledSelectionDisplayReview([string]$Receipt,[string]$Runtime,[string]$Controller,[long]$Now){
    $out=[ordered]@{InstalledProofState='Unknown';InstalledCafe='Unknown';InstalledAgent='Unknown';InstalledController='Unknown';NativeControllerStatus='Unknown';AgentHealth='Unknown';LiveLease='Unknown';Starter='Unknown';ControlsEnabled=$false;OperationAuthority='None';Admission='ReviewOnly';ObservedUtcTicks=0L}
    if($Receipt.Length -gt 256 -or $Receipt -cnotmatch '\A\{"schema":1,"status":"InstalledActiveSelectionProofOnlyV1","runtime":"(?<v>[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})","agent":"\k<v>","controller":"(?<c>[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})","nativeStatus":"(?<n>Unknown|HomeRuntimeVerified)","observedUtcTicks":(?<t>[1-9][0-9]{17})\}\z'){return [pscustomobject]$out}
    $v=$Matches.v;$c=$Matches.c;$n=$Matches.n;$ticks=[long]0
    if($v -cne $Runtime -or $c -cne $Controller -or -not [long]::TryParse($Matches.t,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$ticks) -or $ticks -gt $Now -or $Now-$ticks -gt [timespan]::FromSeconds(15).Ticks){return [pscustomobject]$out}
    $out.InstalledProofState='ActiveSelectionReceiptShapeReviewOnly';$out.InstalledCafe=$v;$out.InstalledAgent=$v;$out.InstalledController=$c;$out.NativeControllerStatus=$n;$out.ObservedUtcTicks=$ticks
    return [pscustomobject]$out
}
Export-ModuleMember -Function @()
