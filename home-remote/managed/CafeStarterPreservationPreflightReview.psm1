#Requires -Version 5.1
# Disconnected read-only review seam. Not included in a Controller build, no exports.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$script:First=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
$script:Runtime=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$script:Version='2026.12.23.3'
$script:Source='a01fc4b92ea37dda5bf5324fbcc933d8219d64e5'
$script:Controller='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
# Public build-only proof independently recovered from historical run 51301180534,
# artifact 17648364868. These are NOT historical DPAPI envelope hashes.
$script:PublicPins=[ordered]@{
 'cafe-starter-runtime.manifest.json'=@{Length=350;Hash='bacec86924eb817aa59fa3a6b73b395c86587c55fc8d70e86928bf6362107e20'}
 'cafe-starter-runtime.zip'=@{Length=104672;Hash='f7aaf435c9d9e39900b5da7ada2dbeac5ef038adb646781c9afe1b491ba0612b'}
 'runtime-proof.jsonl'=@{Length=11899;Hash='0c9f38cb10f9390a211c25b3275116f501063039cf777e3c29e836011ea07d8e'}
 'CafeHomeStartBroker.exe'=@{Length=459264;Hash='bd0804578f3d0796a46448575f4d5c8f8e316d6032dc6ad4caaa098c2a448873'}
}
function Test-CafeDormantEvidenceNames([string]$Directory,[string[]]$Names){
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $Directory
    $actual=@([IO.Directory]::EnumerateFileSystemEntries($Directory)|Select-Object -First ($Names.Count+1)|ForEach-Object {[IO.Path]::GetFileName($_)})
    return ($actual.Count -eq $Names.Count -and @($actual|Where-Object {$_ -cnotin $Names}).Count -eq 0)
}
function Get-CafeDormantEvidenceHash([IO.FileStream]$Handle,[long]$Min,[long]$Max){
    if(-not [CafeBootstrapIdentity]::SingleRegular($Handle.SafeFileHandle) -or $Handle.Length -lt $Min -or $Handle.Length -gt $Max){throw 'Evidence refused.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$Handle.Position=0;return [BitConverter]::ToString($sha.ComputeHash($Handle)).Replace('-','').ToLowerInvariant()}
    finally{$Handle.Position=0;$sha.Dispose()}
}
function Open-CafeDormantPreservationEvidence([string]$Managed,[string]$Remote,$Record,[IO.FileStream]$Pair,[scriptblock]$Recheck){
    # Private local evidence reader. Its output can never admit a Controller or
    # turn the strict classification Unknown into DormantOnlyProven. The actual
    # native admission, authoritative backend absence and owner consent are not
    # implemented by this disconnected review. No arbitrary verifier callback.
    $root=Join-Path $Managed 'HomeStarter';$slots=Join-Path $root 'slots';$slot=Join-Path $slots $script:Version
    $held=[Collections.Generic.List[IO.FileStream]]::new();$seed=$null
    try{
        if($Record.controller -cne $script:Controller -or -not (& $Recheck)){return 'NoAuthority'}
        if(-not (Test-CafeDormantEvidenceNames $root @('slots','starter-first-pending.v1','starter-opt-in.lock')) -or
           -not (Test-CafeDormantEvidenceNames $slots @($script:Version)) -or
           -not (Test-CafeDormantEvidenceNames $slot (@($script:PublicPins.Keys)+@('starter-accepted.v1')))){return 'InventoryRefused'}
        # Initialize existing native single-link API through a bounded read. No
        # write or path creation occurs. All canonical leaves then stay held.
        $null=& $script:Provision {param($p) ,(Read-Artifact $p 8KB)} (Join-Path $slot 'cafe-starter-runtime.manifest.json')
        $rows=[ordered]@{}
        foreach($name in @('starter-first-pending.v1','starter-opt-in.lock')+@($script:PublicPins.Keys)+@('starter-accepted.v1')){
            $path=Join-Path $(if($name -cin @('starter-first-pending.v1','starter-opt-in.lock')){$root}else{$slot}) $name
            & $script:Core {param($p) Assert-CafeManagedPath $p} $path
            $share=if($name -ceq 'starter-opt-in.lock'){[IO.FileShare]::None}else{[IO.FileShare]::Read}
            $h=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,$share);$held.Add($h)
            $max=if($script:PublicPins.Contains($name)){$script:PublicPins[$name].Length}elseif($name -ceq 'starter-opt-in.lock'){0}else{12KB}
            $min=if($name -ceq 'starter-opt-in.lock'){0}elseif($script:PublicPins.Contains($name)){$max}else{1}
            $digest=Get-CafeDormantEvidenceHash $h $min $max
            if($script:PublicPins.Contains($name) -and $digest -cne $script:PublicPins[$name].Hash){return 'PublicEvidenceRefused'}
            $rows[$name]=$digest
        }
        $runtime=$script:Runtime;$version=$script:Version;$source=$script:Source
        $verify={param($v,$d,$s)
            if($v -cne $version -or $s -cne $source){return}
            & $runtime {param($r,$v,$s,$d,$b) Open-CafePreviouslyAcceptedStarterInputs $r $v $s $d $b} $root $v $s $d $Record
        }.GetNewClosure()
        # Reuse both original protected formats and closed package decoder. The
        # exact public hashes independently verified above ensure this is the
        # original build-only artifact, never an immutable release/activation.
        $seed=& $script:First {param($m,$r,$b,$p,$v,$g) Open-CafeStarterRetainedDormantAtRoot $m $r $b $p $v $g} $Managed $Remote $Record $Pair $verify $Recheck
        if(-not $seed -or $seed.Status -cne 'DormantSeedProofVerifiedHeld' -or $seed.Version -cne $script:Version -or $seed.SourceSha -cne $script:Source){return 'ProtectedEvidenceRefused'}
        if(-not (& $Recheck) -or -not (Test-CafeDormantEvidenceNames $root @('slots','starter-first-pending.v1','starter-opt-in.lock')) -or
           -not (Test-CafeDormantEvidenceNames $slots @($script:Version)) -or
           -not (Test-CafeDormantEvidenceNames $slot (@($script:PublicPins.Keys)+@('starter-accepted.v1')))){return 'EvidenceChanged'}
        for($i=0;$i -lt $held.Count;$i++){
            if((Get-CafeDormantEvidenceHash $held[$i] 0 16MB) -cne @($rows.Values)[$i]){return 'EvidenceChanged'}
        }
        # Full opaque outer envelope bytes are retained and observed, not
        # claimed to equal any historical anchor. No hashes/paths/IDs returned.
        return 'LocalProtectedEvidenceVerifiedNoAuthority'
    }catch{return 'EvidenceUnavailable'}
    finally{if($seed){$seed.Dispose()};foreach($h in $held){$h.Dispose()}}
}
function Invoke-CafeDormantPreservationOwnerPreflight($Boot){
    # Future native adapter seam, not an invocation route. An independently
    # admitted Controller/owner helper must supply the actual live held boot,
    # never a deserialized receipt or caller-provided observation map. Even a
    # positive local read does NOT establish backend or mutation authority.
    $activity=$null;$desktop=$null;$pair=$null;$controller=$null
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial -or
           $Boot.Record.controller -cne $script:Controller -or $Boot.Slot.Version -cne '2026.12.29.2' -or
           $Boot.Slot.SourceSha -cne '26e4c4a9ee930d570d8fe572b03402167e3b5686'){return 'NativeBootUnavailableNoAuthority'}
        $signIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
        $migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -PassThru -DisableNameChecking
        $life=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -PassThru -DisableNameChecking
        $context=& $signIn {Get-CafeHomeSignInJournalContext}
        $owner=$Boot.Record.owner
        if(-not (& $signIn {param($o) Test-CafeHomeHandoffOwner $o} $owner)){return 'NativeOwnerUnavailableNoAuthority'}
        $record=& $signIn {param($c,$o,$d) Read-CafeGitHubHomeBootReceipt $c $o $d} $context $owner $script:Controller
        if((ConvertTo-Json $record -Compress) -cne (ConvertTo-Json $Boot.Record -Compress)){return 'NativeBootChangedNoAuthority'}
        $managed=$context.Root;$remote=Join-Path ([IO.Path]::GetDirectoryName($managed)) 'HomeRemote'
        $root=Join-Path $managed 'HomeStarter';$entry=Join-Path $managed 'entry\CafeManagedUpdateHost.exe'
        $pairPath=Join-Path $remote 'Device.json';$activityPath=Join-Path $managed 'activity.lock';$desktopPath=Join-Path $managed 'desktop-session.lock'
        # No OpenOrCreate here: missing fence is unavailable, never provisioned.
        foreach($p in @($entry,$pairPath,$activityPath,$desktopPath)){& $script:Core {param($x) Assert-CafeManagedPath $x} $p}
        $null=& $script:Provision {param($p) ,(Read-Artifact $p 32MB)} $entry
        $controller=[IO.FileStream]::new($entry,'Open','Read','Read')
        if((Get-CafeDormantEvidenceHash $controller 1 32MB) -cne $script:Controller){return 'NativeControllerChangedNoAuthority'}
        $activity=[IO.FileStream]::new($activityPath,'Open','ReadWrite','None')
        $desktop=[IO.FileStream]::new($desktopPath,'Open','ReadWrite','None')
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        foreach($h in @($Boot.HandoffLock,$activity,$desktop)){if($h -isnot [IO.FileStream] -or -not [CafeBootstrapIdentity]::SingleRegular($h.SafeFileHandle)){return 'NativeFenceUnavailableNoAuthority'}}
        $pairTag=Get-CafeDormantEvidenceHash $pair 1 16KB
        $migrationContext=& $migration {param($m,$r,$o,$p,$c) Get-CafeStarterMigrationIdentity $m $r $o $p $c} $managed $remote $owner $pairTag $script:Controller
        $first=$script:First;$core=$script:Core
        $fresh={
            try{
                if(-not (& $first {param($b,$c,$r) Test-CafeStarterSeedAuthority $b $c $r -Dormant} $Boot $context $record)){return $false}
                if(-not (& $life {param($o) Test-CafeInitialOwnerAgentGates $o} $owner)){return $false}
                foreach($g in @('github-home-handoff.pending','github-home-controller-rebind.v2','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
                    if(& $core {param($p) Test-CafeManagedExists $p} (Join-Path $managed $g)){return $false}
                }
                $list=@([Diagnostics.Process]::GetProcessesByName('CafeHomeStartBroker'))
                try{if($list.Count){return $false}}finally{foreach($p in $list){$p.Dispose()}}
                $service=New-Object -ComObject Schedule.Service;$service.Connect();$folder=$service.GetFolder('\')
                try{$null=$folder.GetTask('\CafeLauncherManagedHomeStarter');return $false}
                catch [Runtime.InteropServices.COMException]{if(($_.Exception.HResult -band 65535) -ne 2){return $false}}
                return ((& $migration {param($m) Get-CafeStarterMigrationEnrollmentGate $m} $migrationContext) -ceq 'HistoricalRetiredReviewed')
            }catch{return $false}
        }.GetNewClosure()
        if(-not (& $fresh)){return 'NativeQuiescenceUnavailableNoAuthority'}
        $local=Open-CafeDormantPreservationEvidence $managed $remote $record $pair $fresh
        if($local -cne 'LocalProtectedEvidenceVerifiedNoAuthority' -or -not (& $fresh) -or
           (Get-CafeDormantEvidenceHash $pair 1 16KB) -cne $pairTag -or (Get-CafeDormantEvidenceHash $controller 1 32MB) -cne $script:Controller){return 'NativeEvidenceUnavailableNoAuthority'}
        # Private owner dashboard has the only current read-only registration
        # classification. No device-auth read-only endpoint or bound native
        # response exists. Do not accept an HTML screenshot, caller field or
        # POST challenge as automatic durable Absent evidence.
        return 'LocalNativeEvidenceVerifiedBackendBindingUnavailableNoAuthority'
    }catch{return 'NativeEvidenceUnavailableNoAuthority'}
    finally{foreach($h in @($pair,$desktop,$activity,$controller)){if($h){$h.Dispose()}}}
}
Export-ModuleMember -Function @()
