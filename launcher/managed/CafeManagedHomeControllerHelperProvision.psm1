#Requires -Version 5.1
# Independently verified current-controller helper provisioning only.
# No dashboard input, arbitrary executable, task registration or service.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Proof=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:State=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoState.psm1') -PassThru -DisableNameChecking
function Test-CafeControllerMaintenanceHelperActivationCapability([byte[]]$Bytes){
    # Reflection-only exact verified bytes. Review-only helper intentionally
    # has no activation marker and therefore cannot be provisioned/launched.
    try{
        $assembly=[Reflection.Assembly]::ReflectionOnlyLoad($Bytes)
        $name='CafeHomeController.MaintenanceHelper.Activation.v1'
        if(@($assembly.GetManifestResourceNames()|Where-Object {$_ -ceq $name}).Count -ne 1){return $false}
        $stream=$assembly.GetManifestResourceStream($name)
        if(-not $stream){return $false}
        try{
            $expected=[Text.Encoding]::UTF8.GetBytes('CafeHomeControllerMaintenanceHelperActivationV1')
            if($stream.Length -ne $expected.Length){return $false}
            $bytes=[byte[]]::new($expected.Length)
            if($stream.Read($bytes,0,$bytes.Length) -ne $bytes.Length -or $stream.ReadByte() -ne -1){return $false}
            return ([Convert]::ToBase64String($bytes) -ceq [Convert]::ToBase64String($expected))
        }finally{$stream.Dispose()}
    }catch{return $false}
}
# Independent compatibility and selection still require their real producer.
# This structural check can only *reject* incompatible candidate bytes; it
# cannot issue approval, create a marker, or choose a controller from runtime.
function Test-CafeControllerCandidateAuto49Capability([byte[]]$Bytes){
    try{
        if($Bytes.Length -lt 1 -or $Bytes.Length -gt 8MB){return $false}
        $assembly=[Reflection.Assembly]::ReflectionOnlyLoad($Bytes)
        $center=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerCenterRebind.psm1') -PassThru -DisableNameChecking
        $names=@($assembly.GetManifestResourceNames())
        if(-not (& $center {param($n) Test-CafeCenterReviewedControllerInventory Auto49 $n} $names)){return $false}
        $total=0L
        foreach($name in $names){
            $stream=$assembly.GetManifestResourceStream($name)
            if(-not $stream){return $false}
            try{
                if($stream.Length -lt 1 -or $stream.Length -gt 2MB){return $false}
                $total+=$stream.Length;if($total -gt 8MB){return $false}
                if($name -ceq 'CafeHomeController.Maintenance.v2'){
                    $expected=[Text.Encoding]::UTF8.GetBytes('CafeHomeControllerMaintenanceV2')
                    if($stream.Length -ne $expected.Length){return $false}
                    $actual=[byte[]]::new($expected.Length)
                    for($i=0;$i -lt $actual.Length;$i+=$n){$n=$stream.Read($actual,$i,$actual.Length-$i);if($n -lt 1){return $false}}
                    if([Convert]::ToBase64String($actual) -cne [Convert]::ToBase64String($expected)){return $false}
                }
            }finally{$stream.Dispose()}
        }
        return $true
    }catch{return $false}
}
function Open-CafeCurrentControllerHelperProof([string]$Root,[IO.FileStream]$Lock,$Boot,[string]$Pair,[string]$Version,[string]$Source,[string]$IndependentDirectory='', [hashtable]$IndependentPins){
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    $keep=$false
    try{
        & $script:State {param($r,$l) Assert-CafeControllerStateLock $r $l} $Root $Lock
        if($Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial -or
           $Boot.HandoffLock -ne $Lock -or $Boot.Record.controller -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Boot.Record.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Pair -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Source -cnotmatch '\A[a-f0-9]{40}\z' -or -not (& $Boot.StillOwnsRoute)){return 'CurrentControllerNotVerified'}
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
        $current=Join-Path $Root ('controller-maintenance-current\'+$Version)
        if($IndependentDirectory){
            if(-not $IndependentPins -or $IndependentPins.Count -ne 3){return 'CurrentHelperIndependentPinsRequired'}
            $current=[IO.Path]::GetFullPath($IndependentDirectory)
        }elseif($IndependentPins){return 'CurrentHelperIndependentPinsRequired'}
        & $script:Core {param($d) Assert-CafeManagedPath $d -Directory} $current
        $names=@('controller-proof.jsonl','CafeHomeControllerMaintenanceHelper.exe','controller-maintenance-helper-proof.jsonl')
        $actual=@([IO.Directory]::EnumerateFileSystemEntries($current)|ForEach-Object {[IO.Path]::GetFileName($_)})
        if($actual.Count -ne $names.Count -or @($actual|Where-Object {$_ -cnotin $names}).Count){return 'CurrentHelperInventoryRejected'}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $trust=Join-Path $local 'CafeLauncher\GitHubTrust\Home'
        if($Boot.Record.verifierPath -ine (Join-Path $trust 'gh.exe') -or $Boot.Record.rootPath -ine (Join-Path $trust 'trusted-root.jsonl')){return 'CurrentHelperTrustRejected'}
        $policy=@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';sourceRef=('refs/tags/cafe-github-home-v'+$Version);sourceSha=$Source;signerSha=$Source}
        $checked=& $script:Proof {
            param($r,$dir,$root,$trust,$policy,$leases,$pins)
            $null=Hold-CafeAttestedInput $r.verifierPath 'gh.exe' 128MB $r.verifier $leases
            $null=Hold-CafeAttestedInput $r.rootPath 'trusted-root.jsonl' 2MB $r.root $leases
            $sig=Get-AuthenticodeSignature -LiteralPath $r.verifierPath
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature refused.'}
            $entry=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
            $controller=Hold-CafeAttestedInput $entry 'CafeManagedUpdateHost.exe' 8MB $r.controller $leases
            $specs=@(@('controller-proof.jsonl',4MB),@('CafeHomeControllerMaintenanceHelper.exe',8MB),@('controller-maintenance-helper-proof.jsonl',4MB))
            $files=@{}
            foreach($spec in $specs){
                $name=$spec[0]
                $path=Join-Path $dir $name
                $stream=[IO.FileStream]::new((Assert-CafeAttestedInput $path $name),'Open','Read','Read');$leases.Add($stream)
                if($stream.Length -lt 1 -or $stream.Length -gt $spec[1]){throw 'Helper proof subject too large.'}
                $files[$name]=$stream
                if($pins){
                    if($pins[$name] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Independent current helper pin required.'}
                    $sha=[Security.Cryptography.SHA256]::Create()
                    try{$digest=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
                    if($digest -cne $pins[$name]){throw 'Independent helper pin changed.'}
                    $stream.Position=0
                }
            }
            if(-not(Invoke-CafeAttestationVerifier $r.verifierPath (Get-CafeAttestationArguments $policy $entry $r.rootPath $files['controller-proof.jsonl'].Name) $trust) -or
               -not(Invoke-CafeAttestationVerifier $r.verifierPath (Get-CafeAttestationArguments $policy $files['CafeHomeControllerMaintenanceHelper.exe'].Name $r.rootPath $files['controller-maintenance-helper-proof.jsonl'].Name) $trust)){
                throw 'Independent current controller/helper GitHub proof refused.'
            }
            @{Controller=$controller;Files=$files}
        } $Boot.Record $current $Root $trust $policy $handles $IndependentPins
        $controllerBytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $checked.Controller
        $checked.Controller.Position=0
        $controllerAssembly=[Reflection.Assembly]::ReflectionOnlyLoad($controllerBytes)
        if(@($controllerAssembly.GetManifestResourceNames()|Where-Object {$_ -ceq 'CafeHomeController.Maintenance.v2'}).Count -ne 1){return 'CurrentControllerMaintenanceCapabilityMissing'}
        $helper=$checked.Files['CafeHomeControllerMaintenanceHelper.exe'];$proof=$checked.Files['controller-maintenance-helper-proof.jsonl']
        $helperBytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $helper
        $helper.Position=0
        if(-not (Test-CafeControllerMaintenanceHelperActivationCapability $helperBytes)){return 'HelperActivationCapabilityMissing'}
        $helperDigest=& $script:Core {param($b) Get-CafeManagedSHA $b} $helperBytes
        $proofDigest=& $script:Core {param($s) Get-CafeManagedSHA (Read-CafeManagedExactStream $s ([int]$s.Length))} $proof
        $proof.Position=0
        $result=[pscustomobject]@{Status='CurrentControllerHelperProofVerifiedHeld';Owner=$Boot.Record.owner;Pair=$Pair;
            Version=$Version;SourceSha=$Source;ControllerSha256=$Boot.Record.controller;MaintenanceV2=$true;
            HelperDigest=$helperDigest;HelperProofDigest=$proofDigest;ControllerLease=$checked.Controller;HelperLease=$helper;Handles=$handles;ProofDirectory=$current;ProofFiles=$checked.Files}
        $result|Add-Member ScriptMethod Dispose {foreach($h in $this.Handles){$h.Dispose()}}
        $keep=$true
        return $result
    }catch{return 'CurrentControllerHelperProofRejected'}
    finally{if(-not $keep){foreach($h in $handles){$h.Dispose()}}}
}
function Publish-CafeCurrentControllerHelperBinding([string]$Root,[IO.FileStream]$Lock,$Boot,$Verified,[scriptblock]$Gate){
    # Exact trusted bootstrap only. No self-attestation from installed files,
    # no overwrite of an existing helper/receipt, no trial controller.
    if($Verified.Status -cne 'CurrentControllerHelperProofVerifiedHeld' -or
       $Verified.ControllerSha256 -cne $Boot.Record.controller -or $Verified.Owner -cne $Boot.Record.owner -or
       $Verified.HelperDigest -cnotmatch '\A[a-f0-9]{64}\z' -or $Verified.HelperProofDigest -cnotmatch '\A[a-f0-9]{64}\z'){return 'HelperBindingNotAuthorized'}
    $rootLock=$Lock
    try{
        & $script:State {param($r,$l) Assert-CafeControllerStateLock $r $l} $Root $rootLock
        $selection=& $script:State {param($r,$l) Read-CafeControllerAutoSelection $r $l} $Root $rootLock
        if($selection.Pending -or $selection.Owner -cne $Verified.Owner -or $selection.Pair -cne $Verified.Pair -or
           $selection.Version -cne $Verified.Version -or $selection.SourceSha -cne $Verified.SourceSha -or
           $selection.Digest -cne $Verified.ControllerSha256){return 'HelperBindingNotAuthorized'}
        $mustBeTrue=& $Gate
        if($mustBeTrue -isnot [bool] -or -not $mustBeTrue){return 'HelperBindingNotAuthorized'}
        $processes=@([Diagnostics.Process]::GetProcessesByName('CafeHomeControllerMaintenanceHelper'))
        try{if($processes.Count){return 'HelperAlreadyRunning'}}finally{foreach($p in $processes){$p.Dispose()}}
        $Verified.HelperLease.Position=0
        $bytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $Verified.HelperLease
        $Verified.HelperLease.Position=0
        if(($digest=& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $Verified.HelperDigest -or
           -not (Test-CafeControllerMaintenanceHelperActivationCapability $bytes)){return 'HelperBindingNotAuthorized'}
        $dir=Join-Path $Root 'controller-maintenance'
        & $script:Core {param($d) Assert-CafeManagedPath $d -Directory -MayBeMissing} $dir
        $null=[IO.Directory]::CreateDirectory($dir)
        & $script:Core {param($d) Assert-CafeManagedPath $d -Directory} $dir
        $target=Join-Path $dir 'CafeHomeControllerMaintenanceHelper.exe'
        $binding=Join-Path $Root 'github-home-controller-helper-binding.v1'
        & $script:Core {param($p,$b) Assert-CafeManagedPath $p -MayBeMissing;Assert-CafeManagedPath $b -MayBeMissing} $target $binding
        if([IO.File]::Exists($binding)){return 'ExistingHelperBindingNeedsReview'}
        if([IO.File]::Exists($target)){
            if((Get-FileHash -LiteralPath $target).Hash.ToLowerInvariant() -cne $digest){return 'ExistingHelperBindingNeedsReview'}
        }else{
            $temp=Join-Path $dir ('.helper-'+[guid]::NewGuid().ToString('N'))
            $owned=$false
            try{
                $writer=[IO.FileStream]::new($temp,'CreateNew','Write','None');$owned=$true
                try{$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
                [IO.File]::Move($temp,$target);$owned=$false
            }finally{if($owned){[IO.File]::Delete($temp)}}
        }
        $record=[ordered]@{Schema=1;Owner=$Verified.Owner;Pair=$Verified.Pair;Version=$Verified.Version;SourceSha=$Verified.SourceSha;
            ControllerSha=$Verified.ControllerSha256;HelperSha=$Verified.HelperDigest;HelperProofSha=$Verified.HelperProofDigest}
        & $script:State {param($r,$p,$b) Publish-CafeControllerAutoRecord $r $p 'HelperBinding' $b} $Root $binding $record
        return 'CurrentHelperBindingCommitted'
    }catch{return 'HelperBindingRecoveryRequired'}
}
function Start-CafeCurrentControllerMaintenanceHelper([string]$Root,[IO.FileStream]$Lock,$Boot,$Verified,$PairWitness,$Plan,[scriptblock]$Gate){
    $lease=$null;$child=$null
    try{
        & $script:State {param($r,$l) Assert-CafeControllerStateLock $r $l} $Root $Lock
        if($Verified.Status -cne 'CurrentControllerHelperProofVerifiedHeld' -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or
           $Boot.ControllerReview -or $Boot.UpdateTrial -or $Boot.HandoffLock -ne $Lock -or
           $Boot.Record.owner -cne $Verified.Owner -or $Boot.Record.controller -cne $Verified.ControllerSha256 -or
           $PairWitness.Owner -cne $Verified.Owner -or $PairWitness.Session -ne $Plan.SessionId -or
           $PairWitness.Original.Hash -cne $Verified.ControllerSha256 -or $PairWitness.Worker.Id -ne $PID -or
           $PairWitness.Original.Process.HasExited -or $PairWitness.Worker.Process.HasExited){return 'HelperLaunchNotAuthorized'}
        $migration=Join-Path $Root 'github-home-controller-helper-migration.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $migration
        if([IO.File]::Exists($migration)){return 'HelperBindingRecoveryRequired'}
        $bindingPath=Join-Path $Root 'github-home-controller-helper-binding.v1'
        $binding=& $script:State {param($r,$p) Read-CafeControllerAutoRecord $r $p 'HelperBinding'} $Root $bindingPath
        if($binding.Schema -ne 1 -or $binding.Owner -cne $Verified.Owner -or $binding.Pair -cne $Verified.Pair -or
           $binding.Version -cne $Verified.Version -or $binding.SourceSha -cne $Verified.SourceSha -or
           $binding.ControllerSha -cne $Verified.ControllerSha256 -or $binding.HelperSha -cne $Verified.HelperDigest -or
           $binding.HelperProofSha -cne $Verified.HelperProofDigest -or
           $Plan.Owner -cne $binding.Owner -or $Plan.Pair -cne $binding.Pair -or $Plan.CurrentSha -cne $binding.ControllerSha){
            return 'HelperLaunchNotAuthorized'
        }
        $path=Join-Path $Root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $path
        $lease=[IO.FileStream]::new($path,'Open','Read','Read')
        if($lease.Length -lt 64 -or $lease.Length -gt 8MB){return 'HelperLaunchNotAuthorized'}
        $bytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $lease
        if((& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $binding.HelperSha -or
           -not(Test-CafeControllerMaintenanceHelperActivationCapability $bytes)){return 'HelperLaunchNotAuthorized'}
        $running=@([Diagnostics.Process]::GetProcessesByName('CafeHomeControllerMaintenanceHelper'))
        try{if($running.Count){return 'HelperAlreadyRunning'}}finally{foreach($p in $running){$p.Dispose()}}
        $gateResult=& $Gate
        if($gateResult -isnot [bool] -or -not $gateResult -or -not (& $Boot.StillOwnsRoute)){return 'HelperLaunchNotAuthorized'}
        # No path/command or credentials can be passed into the helper.
        # Original controller and worker identity are sealed under existing
        # handoff lock for independent reconstruction before either exits.
        $candidateAssets=$Plan.CandidateAssets
        $names=@('CafeManagedUpdateHost.exe','controller-proof.jsonl','CafeHomeControllerMaintenanceHelper.exe','controller-maintenance-helper-proof.jsonl')
        if(-not $candidateAssets -or @($candidateAssets.Keys).Count -ne $names.Count){return 'HelperLaunchNotAuthorized'}
        $exact=[ordered]@{}
        foreach($name in $names){
            $asset=$candidateAssets[$name]
            if($asset.Sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or $asset.Bytes -lt 1 -or $asset.Bytes -gt 8MB){return 'HelperLaunchNotAuthorized'}
            $exact[$name]=@{Sha256=$asset.Sha256;Bytes=[long]$asset.Bytes}
        }
        if($exact['CafeManagedUpdateHost.exe'].Sha256 -cne $Plan.CandidateSha){return 'HelperLaunchNotAuthorized'}
        $Plan['Native']=[ordered]@{Schema=1;OriginalId=$PairWitness.Original.Id;OriginalStarted=$PairWitness.Original.Started;
            WorkerId=$PairWitness.Worker.Id;WorkerStarted=$PairWitness.Worker.Started;Session=$PairWitness.Session;
            HelperSha=$binding.HelperSha;HelperProofSha=$binding.HelperProofSha;CandidateAssets=$exact}
        & $script:State {param($r,$l,$p) New-CafeControllerAutoIntent $r $l $p} $Root $Lock $Plan
        $start=[Diagnostics.ProcessStartInfo]::new($path,'--controller-maintenance')
        $start.UseShellExecute=$false;$start.CreateNoWindow=$true
        $start.WorkingDirectory=[IO.Path]::GetDirectoryName($path)
        foreach($key in @($start.EnvironmentVariables.Keys)){
            if($key.StartsWith('CAFE_',[StringComparison]::OrdinalIgnoreCase)){$start.EnvironmentVariables.Remove($key)}
        }
        $start.EnvironmentVariables['PATH']=[Environment]::SystemDirectory
        $child=[Diagnostics.Process]::Start($start)
        if(-not $child){return 'HelperLaunchUnconfirmed'}
        $null=$child.Handle
        # A launched helper is NOT readiness or permission to quit.
        # A future verified ready/intent acknowledgment is required.
        $result=[pscustomobject]@{Status='HelperLaunchRequestedNotAcknowledged';Process=$child;Id=$Plan.Id;HelperSha=$binding.HelperSha;HelperId=$child.Id;HelperStarted=$child.StartTime.ToUniversalTime().Ticks;HelperPath=$path}
        $child=$null
        return $result
    }catch{return 'HelperLaunchUnconfirmed'}
    finally{if($child){$child.Dispose()};if($lease){$lease.Dispose()}}
}
function Initialize-CafeCurrentControllerMaintenance([string]$Root,[IO.FileStream]$Lock,$Boot,$Verified,[scriptblock]$Gate){
    if($Verified.Status -cne 'CurrentControllerHelperProofVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial -or
       $Boot.Record.owner -cne $Verified.Owner -or $Boot.Record.controller -cne $Verified.ControllerSha256){return 'HelperBindingNotAuthorized'}
    try{
        & $script:State {param($r,$l) Assert-CafeControllerStateLock $r $l} $Root $Lock
        $allowed=& $Gate
        if($allowed -isnot [bool] -or -not $allowed -or -not (& $Boot.StillOwnsRoute)){return 'HelperBindingNotAuthorized'}
        $path=Join-Path $Root 'github-home-controller-selection.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        if(-not [IO.File]::Exists($path)){
            $currentProof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;ControllerSha256=$Verified.ControllerSha256;
                Version=$Verified.Version;SourceSha=$Verified.SourceSha}
            $null=& $script:State {
                param($r,$l,$b,$pair,$image,$proof,$gate)
                Initialize-CafeControllerAutoSelection $r $l $b $pair $image $proof $gate
            } $Root $Lock $Boot.Record $Verified.Pair $Verified.ControllerLease $currentProof $Gate
        }
        Publish-CafeCurrentControllerHelperBinding $Root $Lock $Boot $Verified $Gate
    }catch{return 'HelperBindingRecoveryRequired'}
}
function New-CafeControllerMaintenanceTrayCallbacks([string]$Root,$Boot,$Claim,$Launch,$PairWitness,[scriptblock]$Gate){
    if($Launch.Status -cne 'HelperLaunchRequestedNotAcknowledged' -or $Launch.Id -cne $Claim.Id -or
       $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial){return}
    $core=$script:Core
    $commands=& $core {@{Read=(Get-Command Read-CafeManagedBytes -CommandType Function);
        Hash=(Get-Command Get-CafeManagedSHA -CommandType Function);Assert=(Get-Command Assert-CafeManagedPath -CommandType Function)}}
    $adapter=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/native/CafeHomeControllerMaintenanceNativeAdapter.psm1') -PassThru -DisableNameChecking
    $ready=& $adapter {Get-Command Test-CafeControllerHelperReady -CommandType Function}
    $state=@{Prepared=$false;Drained=$false;Completed=$false}
    # Explicit FunctionInfo and data only cross the separate tray script
    # scope. The durable DPAPI ACK is written by controller after return,
    # not from an arbitrary UI callback scope.
    $prepare={
        try{
            if($state.Prepared -or $Launch.Process.HasExited -or -not (& $Boot.StillOwnsRoute)){return}
            $ok=& $Gate
            if($ok -isnot [bool] -or -not $ok -or
               -not (& $ready $Root $Claim $Launch ([DateTime]::UtcNow.Ticks) $commands)){return}
            $state.Prepared=$true
            return $Claim.Id
        }catch{return}
    }.GetNewClosure()
    $commit={
        param($ticket,$evidence)
        if(-not $state.Prepared -or $state.Drained -or $ticket -cne $Claim.Id -or
           $evidence.Reason -cne 'ControllerMaintenance' -or $evidence.WorkerDrained -isnot [bool] -or -not $evidence.WorkerDrained -or
           $evidence.OwnerGateHeld -isnot [bool] -or -not $evidence.OwnerGateHeld -or $evidence.JobIdle -isnot [bool] -or -not $evidence.JobIdle){
            return $false
        }
        $state.Drained=$true
        return $true
    }.GetNewClosure()
    return @{Route=@{Prepare=$prepare;Commit=$commit};State=$state;Claim=$Claim;Launch=$Launch;PairWitness=$PairWitness;Boot=$Boot;Commands=$commands;Ready=$ready;Gate=$Gate;Root=$Root}
}
function Complete-CafeControllerMaintenanceTrayExit($Callbacks,[string]$Result){
    # Called only by verified native controller in normal module scope once
    # the actual separate tray script has fully returned after worker drain.
    try{
        if($Result -cne 'VerifiedTrayControllerMaintenanceAcknowledged' -or
           -not $Callbacks.State.Prepared -or -not $Callbacks.State.Drained -or $Callbacks.State.Completed -or
           -not (& $Callbacks.Boot.StillOwnsRoute)){return 'MaintenanceExitNotAcknowledged'}
        $ok=& $Callbacks.Gate
        if($ok -isnot [bool] -or -not $ok -or
           -not (& $Callbacks.Ready $Callbacks.Root $Callbacks.Claim $Callbacks.Launch ([DateTime]::UtcNow.Ticks) $Callbacks.Commands)){
            return 'MaintenanceExitNotAcknowledged'
        }
        $Callbacks.State.Completed=$true
        return (& $script:State {
            param($r,$l,$claim,$pair)
            Write-CafeControllerAutoExitAck $r $l $claim $pair.Original $pair.Worker 'ControllerMaintenance' $true
        } $Callbacks.Root $Callbacks.Boot.HandoffLock $Callbacks.Claim $Callbacks.PairWitness)
    }catch{return 'MaintenanceExitNotAcknowledged'}
}
function Save-CafeControllerMaintenanceCandidateReview([string]$Root,$Current,[scriptblock]$Eligible){
    # Called only from the existing controller's scheduled idle worker;
    # never the phone job poll, and never while eligibility is unverified.
    try{
        $allowed=& $Eligible
        if($allowed -isnot [bool] -or -not $allowed -or -not $Current -or $Current.Pending){return}
        $locator=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubReleaseLocator.psm1') -PassThru -DisableNameChecking
        $offer=& $locator {param($h) Find-CafeImmutableGitHubHomeControllerUpdate -HighWaterControllerVersion $h -WithMaintenanceHelper} $Current.High
        if(-not $offer){return}
        $runtime=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
        $limits=@{'CafeManagedUpdateHost.exe'=8MB;'controller-proof.jsonl'=4MB;
            'CafeHomeControllerMaintenanceHelper.exe'=8MB;'controller-maintenance-helper-proof.jsonl'=4MB}
        if(@($offer.Assets.Keys).Count -ne $limits.Count){return}
        $destination=Join-Path $Root ('controller-maintenance-review\'+$offer.Version)
        $allowed=& $Eligible
        if($allowed -isnot [bool] -or -not $allowed){return}
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $destination
        $null=[IO.Directory]::CreateDirectory($destination)
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $destination
        foreach($name in $limits.Keys){
            $asset=$offer.Assets[$name]
            if($asset.Bytes -lt 1 -or $asset.Bytes -gt $limits[$name] -or $asset.Sha256 -cnotmatch '\A[a-f0-9]{64}\z'){return}
            $target=Join-Path $destination $name
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $target
            if([IO.File]::Exists($target)){
                $digest=& $script:Core {param($p,$max) Get-CafeManagedSHA (Read-CafeManagedBytes $p $max)} $target $limits[$name]
                if($digest -cne $asset.Sha256 -or (Get-Item -LiteralPath $target).Length -ne $asset.Bytes){return}
                continue
            }
            $allowed=& $Eligible
            if($allowed -isnot [bool] -or -not $allowed){return}
            $bytes=& $runtime {param($uri,$length) ,(Read-CafeGitHubUpdateAsset $uri $length HomeController)} $asset.Uri $asset.Bytes
            if($bytes.Length -ne $asset.Bytes -or (& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $asset.Sha256){return}
            $temp=Join-Path $destination ('.controller-candidate-'+[guid]::NewGuid().ToString('N'))
            $owned=$false
            try{
                $writer=[IO.FileStream]::new($temp,'CreateNew','Write','None');$owned=$true
                try{$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
                $allowed=& $Eligible
                if($allowed -isnot [bool] -or -not $allowed){return}
                [IO.File]::Move($temp,$target);$owned=$false
            }finally{if($owned){[IO.File]::Delete($temp)}}
        }
        # Locator/download only. Independently verify all held subjects
        # before an intent; no activation or trust from metadata.
        return @{Status='ControllerCandidateDownloadedNotVerified';Offer=$offer;Directory=$destination}
    }catch{throw} # Existing bounded rate/backoff handler owns network failures.
}
# Archive only an unacknowledged intent from THIS controller's retained
# OS process handle after the independently held helper has actually exited.
# No task start, no retry, no advancement of the authenticated replay floor.
function Archive-CafeUnacknowledgedControllerIntent([string]$Root,[IO.FileStream]$Lock,$Boot,$Launch,$Plan,[scriptblock]$Gate){
    try{
        & $script:State {param($r,$l) Assert-CafeControllerStateLock $r $l} $Root $Lock
        if($Launch.Status -cne 'HelperLaunchRequestedNotAcknowledged' -or $Launch.Id -cne $Plan.Id -or
           $Plan.Id -cnotmatch '\A[a-f0-9]{32}\z' -or $Launch.Process -isnot [Diagnostics.Process] -or
           -not $Launch.Process.HasExited -or $Launch.Process.Id -ne $Launch.HelperId -or
           $Launch.Process.StartTime.ToUniversalTime().Ticks -ne $Launch.HelperStarted -or
           $Launch.HelperStarted -lt $Plan.Issued -or $Launch.HelperSha -cne $Plan.Native.HelperSha -or
           $Launch.HelperPath -ine (Join-Path $Root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe') -or
           $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.Record.owner -cne $Plan.Owner -or
           $Boot.Record.controller -cne $Plan.CurrentSha -or -not (& $Boot.StillOwnsRoute)){return 'UnacknowledgedIntentRetained'}
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok){return 'UnacknowledgedIntentRetained'}
        $result=& $script:State {
            param($r,$l,$p)
            $state=Read-CafeControllerAutoSelection $r $l
            if($state.Pending -or $state.Owner -cne $p.Owner -or $state.Pair -cne $p.Pair -or $state.Digest -cne $p.CurrentSha -or
               $state.Version -cne $p.CurrentVersion -or $state.SourceSha -cne $p.CurrentSource -or $state.High -cne $p.CurrentHigh){return 'UnacknowledgedIntentRetained'}
            $intent=Get-CafeControllerIntentPath $r
            $saved=Read-CafeControllerAutoRecord $r $intent 'Intent'
            if($saved.Id -cne $p.Id -or $saved.Owner -cne $p.Owner -or $saved.Pair -cne $p.Pair -or
               $saved.CurrentSha -cne $p.CurrentSha -or $saved.CandidateSha -cne $p.CandidateSha -or
               $saved.Native.HelperSha -cne $p.Native.HelperSha -or $saved.Issued -ne $p.Issued){return 'UnacknowledgedIntentRetained'}
            foreach($path in @((Get-CafeControllerClaimPath $r),(Join-Path $r ('github-home-controller-ack-'+$p.Id+'.v1')),
                (Join-Path $r ('github-home-controller-stage-used-'+$p.Id+'.v1')))){
                & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $path
                if([IO.File]::Exists($path)){return 'UnacknowledgedIntentRetained'}
            }
            $archive=Join-Path $r ('github-home-controller-attempt-abandoned-'+$p.Id+'.v1')
            & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $archive
            [IO.File]::Move($intent,$archive)
            return 'UnacknowledgedIntentArchived'
        } $Root $Lock $Plan
        return $result
    }catch{return 'UnacknowledgedIntentRetained'}
}
# Runs only on the existing background idle worker. No task/launch/quit.
# Candidate metadata is not trusted: compare every protected input again
# before disclosure of a candidate, and verify all four exact subjects.
function Find-CafeScheduledControllerReview($Policy){
    $held=$null
    $retain=$false
    try{
        $core=$script:Core
        $eligible={
            try{
                foreach($path in $Policy.Paths.Keys){
                    if((& $core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 64KB)} $path) -cne $Policy.Paths[$path]){return $false}
                }
                foreach($leaf in @('github-home-controller-intent.v1','github-home-controller-claim.v1','github-home-controller-helper-migration.v1','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','github-home-handoff.pending')){
                    $path=Join-Path $Policy.Root $leaf
                    & $core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
                    if([IO.File]::Exists($path)){return $false}
                }
                return $true
            }catch{return $false}
        }.GetNewClosure()
        if(-not (& $eligible)){return}
        $helperPath=Join-Path $Policy.Root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe'
        $bytes=& $core {param($p) ,(Read-CafeManagedBytes $p 8MB)} $helperPath
        if((& $core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $Policy.Current.HelperDigest -or
           -not(Test-CafeControllerMaintenanceHelperActivationCapability $bytes)){return}
        $candidate=Save-CafeControllerMaintenanceCandidateReview $Policy.Root $Policy.Current $eligible
        if(-not $candidate -or -not (& $eligible)){return}
        $reviewModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerHeldReview.psm1') -PassThru -DisableNameChecking
        $held=& $reviewModule {
            param($r,$t,$c,$o,$d) Open-CafeControllerMaintenanceHeldReview $r $t $c $o $d
        } $Policy.Root $Policy.Trust $Policy.Current $candidate.Offer $candidate.Directory
        if(-not $held -or $held.Status -cne 'ControllerMaintenanceInputsVerifiedHeldNotActivated' -or -not (& $eligible)){return}
        $h=@($held.Handles|Where-Object {$_.Name -ieq (Join-Path $candidate.Directory 'CafeHomeControllerMaintenanceHelper.exe')})
        if($h.Count -ne 1){return}
        $h[0].Position=0
        $nextBytes=& $core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $h[0]
        if(-not(Test-CafeControllerMaintenanceHelperActivationCapability $nextBytes)){return}
        $controller=@($held.Handles|Where-Object {$_.Name -ieq (Join-Path $candidate.Directory 'CafeManagedUpdateHost.exe')})
        if($controller.Count -ne 1){return}
        $controller[0].Position=0
        $controllerBytes=& $core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $controller[0]
        $controller[0].Position=0
        if(-not(Test-CafeControllerCandidateAuto49Capability $controllerBytes)){return}
        [void]($held|Add-Member NoteProperty Auto49CapabilityVerified $true)
        [void]($held|Add-Member NoteProperty VerifiedUtc ([DateTime]::UtcNow.Ticks))
        $retain=$true
        return @{Status='ControllerCandidateProofVerifiedNotActivated';Offer=$candidate.Offer;Directory=$candidate.Directory;Review=$held;Current=$Policy.Current}
    }finally{if($held -and -not $retain){$held.Dispose()}}
}
# Find the protected exact successful automatic attempt for the currently
# selected controller. Restored, unconfirmed or unrelated/manual rebinds
# cannot promote a helper. The caller still needs independent current proof.
function Get-CafeConfirmedControllerHelperPromotion([string]$Root,[IO.FileStream]$Lock,$Boot,[scriptblock]$Gate){
    try{
        & $script:State {param($r,$l) Assert-CafeControllerStateLock $r $l} $Root $Lock
        if($Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial -or
           -not (& $Boot.StillOwnsRoute)){return}
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok){return}
        $state=& $script:State {param($r,$l) Read-CafeControllerAutoSelection $r $l} $Root $Lock
        if($state.Pending -or $state.Owner -cne $Boot.Record.owner -or $state.Digest -cne $Boot.Record.controller){return}
        $bindingPath=Join-Path $Root 'github-home-controller-helper-binding.v1'
        $binding=& $script:State {param($r,$p) Read-CafeControllerAutoRecord $r $p 'HelperBinding'} $Root $bindingPath
        if($binding.Schema -ne 1 -or $binding.Owner -cne $state.Owner -or $binding.Pair -cne $state.Pair -or
           $binding.ControllerSha -ceq $state.Digest -or [version]$binding.Version -ge [version]$state.Version){return}
        $confirmedAttempts=@()
        $archivePaths=@([IO.Directory]::EnumerateFiles($Root,'github-home-controller-attempt-*.v1',[IO.SearchOption]::TopDirectoryOnly)|Select-Object -First 129)
        if($archivePaths.Count -gt 128){return}
        foreach($path in $archivePaths){
            $leaf=[IO.Path]::GetFileName($path)
            if($leaf -cnotmatch '\Agithub-home-controller-attempt-[a-f0-9]{32}\.v1\z'){continue}
            $claim=& $script:State {param($r,$p) Read-CafeControllerAutoRecord $r $p 'Intent'} $Root $path
            if($claim.Schema -ne 1 -or $claim.Status -cne 'LocalHandoffPlanOnly' -or $leaf -cne ('github-home-controller-attempt-'+$claim.Id+'.v1') -or
               $claim.Owner -cne $state.Owner -or $claim.Pair -cne $state.Pair -or $claim.CandidateSha -cne $state.Digest -or
               $claim.CandidateVersion -cne $state.Version -or $claim.CandidateSource -cne $state.SourceSha -or
               $claim.CurrentSha -cne $binding.ControllerSha -or $claim.CurrentVersion -cne $binding.Version -or $claim.CurrentSource -cne $binding.SourceSha){continue}
            if($claim.Native.Schema -ne 1 -or $claim.Native.HelperSha -cne $binding.HelperSha -or $claim.Native.HelperProofSha -cne $binding.HelperProofSha){continue}
            $ack=& $script:State {param($r,$id) Read-CafeControllerAutoRecord $r (Join-Path $r ('github-home-controller-ack-'+$id+'.v1')) 'MaintenanceAck'} $Root $claim.Id
            $stage=& $script:State {param($r,$id) Read-CafeControllerAutoRecord $r (Join-Path $r ('github-home-controller-stage-used-'+$id+'.v1')) 'StageUsed'} $Root $claim.Id
            if($ack.Schema -ne 1 -or $stage.Schema -ne 1 -or $ack.Id -cne $claim.Id -or $stage.Id -cne $claim.Id -or
               $ack.Owner -cne $state.Owner -or $stage.Owner -cne $state.Owner -or $ack.Pair -cne $state.Pair -or $stage.Pair -cne $state.Pair -or
               $ack.Controller -cne $binding.ControllerSha -or $stage.Previous -cne $binding.ControllerSha -or $ack.Candidate -cne $state.Digest -or
               $stage.Candidate -cne $state.Digest -or $ack.Reason -cne 'ControllerMaintenance' -or $ack.Accepted -lt $claim.Issued -or
               $stage.Started -lt $ack.Accepted -or $stage.Started -gt ($claim.Issued+[TimeSpan]::FromMinutes(5).Ticks)){continue}
            $confirmedAttempts+=,$claim
        }
        if($confirmedAttempts.Count -ne 1){return}
        return @{Status='ExactConfirmedAttemptLocated';Claim=$confirmedAttempts[0];Selection=$state;PreviousBinding=$binding}
    }catch{return}
}
# Prepare an exact create-only current proof inventory for the new selected
# image. No helper executable is installed or launched by this function;
# all bytes still have to pass independently pinned current-image proof.
function Copy-CafeConfirmedControllerHelperProofInventory([string]$Root,[IO.FileStream]$Lock,$Boot,[scriptblock]$Gate){
    $stage=$null
    try{
        $promotion=Get-CafeConfirmedControllerHelperPromotion $Root $Lock $Boot $Gate
        if(-not $promotion){return 'ConfirmedHelperPromotionUnavailable'}
        $claim=$promotion.Claim;$version=$promotion.Selection.Version
        $review=Join-Path $Root ('controller-maintenance-review\'+$version)
        $parent=Join-Path $Root 'controller-maintenance-current'
        $target=Join-Path $parent $version
        $files=@{'controller-proof.jsonl'=4MB;'CafeHomeControllerMaintenanceHelper.exe'=8MB;'controller-maintenance-helper-proof.jsonl'=4MB}
        $assets=@{};foreach($prop in $claim.Native.CandidateAssets.PSObject.Properties){$assets[$prop.Name]=$prop.Value}
        if($assets.Count -ne 4 -or $assets['CafeManagedUpdateHost.exe'].Sha256 -cne $promotion.Selection.Digest){return 'ConfirmedHelperPromotionUnavailable'}
        & $script:Core {param($r,$p,$t) Assert-CafeManagedPath $r -Directory;Assert-CafeManagedPath $p -Directory -MayBeMissing;Assert-CafeManagedPath $t -Directory -MayBeMissing} $review $parent $target
        $source=@{}
        foreach($name in $files.Keys){
            $asset=$assets[$name]
            if($asset.Sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or $asset.Bytes -lt 1 -or $asset.Bytes -gt $files[$name]){return 'ConfirmedHelperPromotionUnavailable'}
            $bytes=& $script:Core {param($p,$n) ,(Read-CafeManagedBytes $p $n)} (Join-Path $review $name) $files[$name]
            if($bytes.Length -ne $asset.Bytes -or (& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $asset.Sha256){return 'ConfirmedHelperPromotionUnavailable'}
            $source[$name]=$bytes
        }
        if(-not(Test-CafeControllerMaintenanceHelperActivationCapability $source['CafeHomeControllerMaintenanceHelper.exe'])){return 'ConfirmedHelperPromotionUnavailable'}
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or -not (& $Boot.StillOwnsRoute)){return 'ConfirmedHelperPromotionUnavailable'}
        if([IO.Directory]::Exists($target)){
            $present=@([IO.Directory]::EnumerateFileSystemEntries($target)|ForEach-Object {[IO.Path]::GetFileName($_)})
            if($present.Count -ne $files.Count -or @($present|Where-Object {$_ -cnotin $files.Keys}).Count){return 'ConfirmedHelperPromotionRecoveryRequired'}
            foreach($name in $files.Keys){
                if((& $script:Core {param($p,$n) Get-CafeManagedSHA (Read-CafeManagedBytes $p $n)} (Join-Path $target $name) $files[$name]) -cne $assets[$name].Sha256){return 'ConfirmedHelperPromotionRecoveryRequired'}
            }
            return 'CurrentHelperProofInventoryRetained'
        }
        $null=[IO.Directory]::CreateDirectory($parent)
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $parent
        $stage=Join-Path $parent ('.promotion-'+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($stage)
        foreach($name in $files.Keys){
            $writer=[IO.FileStream]::new((Join-Path $stage $name),'CreateNew','Write','None')
            try{$writer.Write($source[$name],0,$source[$name].Length);$writer.Flush($true)}finally{$writer.Dispose()}
        }
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or -not (& $Boot.StillOwnsRoute)){return 'ConfirmedHelperPromotionUnavailable'}
        [IO.Directory]::Move($stage,$target)
        $stage=$null
        return 'CurrentHelperProofInventoryRetained'
    }catch{return 'ConfirmedHelperPromotionRecoveryRequired'}
    finally{
        if($stage -and [IO.Directory]::Exists($stage) -and [IO.Path]::GetFileName($stage) -cmatch '\A\.promotion-[a-f0-9]{32}\z'){
            # Only delete the three exact files created by this invocation.
            foreach($name in @('controller-proof.jsonl','CafeHomeControllerMaintenanceHelper.exe','controller-maintenance-helper-proof.jsonl')){
                $path=Join-Path $stage $name
                if([IO.File]::Exists($path)){[IO.File]::Delete($path)}
            }
            [IO.Directory]::Delete($stage,$false)
        }
    }
}
# Crash-recoverable binding swap after the selected controller has accepted
# fresh health. This function is not called by the ordinary tray yet.
function Complete-CafeConfirmedControllerHelperBinding([string]$Root,[IO.FileStream]$Lock,$Boot,$Verified,[scriptblock]$Gate){
    $oldImage=$null
    try{
        & $script:State {param($r,$l) Assert-CafeControllerStateLock $r $l} $Root $Lock
        if($Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial -or
           $Verified.Status -cne 'CurrentControllerHelperProofVerifiedHeld' -or
           $Verified.Owner -cne $Boot.Record.owner -or $Verified.ControllerSha256 -cne $Boot.Record.controller -or
           -not (& $Boot.StillOwnsRoute)){return 'HelperBindingRecoveryRequired'}
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok){return 'HelperBindingRecoveryRequired'}
        $selected=& $script:State {param($r,$l) Read-CafeControllerAutoSelection $r $l} $Root $Lock
        if($selected.Pending -or $selected.Owner -cne $Verified.Owner -or $selected.Pair -cne $Verified.Pair -or
           $selected.Version -cne $Verified.Version -or $selected.SourceSha -cne $Verified.SourceSha -or
           $selected.Digest -cne $Verified.ControllerSha256){return 'HelperBindingRecoveryRequired'}
        $Verified.HelperLease.Position=0
        $newBytes=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $Verified.HelperLease
        $Verified.HelperLease.Position=0
        if((& $script:Core {param($b) Get-CafeManagedSHA $b} $newBytes) -cne $Verified.HelperDigest -or
           -not(Test-CafeControllerMaintenanceHelperActivationCapability $newBytes)){return 'HelperBindingRecoveryRequired'}
        $newBinding=[ordered]@{Schema=1;Owner=$Verified.Owner;Pair=$Verified.Pair;Version=$Verified.Version;
            SourceSha=$Verified.SourceSha;ControllerSha=$Verified.ControllerSha256;HelperSha=$Verified.HelperDigest;HelperProofSha=$Verified.HelperProofDigest}
        $bindingPath=Join-Path $Root 'github-home-controller-helper-binding.v1'
        $journalPath=Join-Path $Root 'github-home-controller-helper-migration.v1'
        $target=Join-Path $Root 'controller-maintenance\CafeHomeControllerMaintenanceHelper.exe'
        & $script:Core {param($b,$j,$t) Assert-CafeManagedPath $b;Assert-CafeManagedPath $j -MayBeMissing;Assert-CafeManagedPath $t} $bindingPath $journalPath $target
        $current=& $script:State {param($r,$p) Read-CafeControllerAutoRecord $r $p HelperBinding} $Root $bindingPath
        $same={param($a,$b) return ($a.Schema -eq 1 -and $b.Schema -eq 1 -and $a.Owner -ceq $b.Owner -and $a.Pair -ceq $b.Pair -and
            $a.Version -ceq $b.Version -and $a.SourceSha -ceq $b.SourceSha -and $a.ControllerSha -ceq $b.ControllerSha -and
            $a.HelperSha -ceq $b.HelperSha -and $a.HelperProofSha -ceq $b.HelperProofSha)}
        $running=@([Diagnostics.Process]::GetProcessesByName('CafeHomeControllerMaintenanceHelper'))
        try{if($running.Count){return 'HelperMigrationDeferred'}}finally{foreach($proc in $running){$proc.Dispose()}}
        if([IO.File]::Exists($journalPath)){
            $journal=& $script:State {param($r,$p) Read-CafeControllerAutoRecord $r $p HelperMigration} $Root $journalPath
            if($journal.Schema -ne 1 -or $journal.Id -cnotmatch '\A[a-f0-9]{32}\z' -or
               -not (& $same $journal.Next $newBinding) -or $journal.Previous.Owner -cne $newBinding.Owner -or
               $journal.Previous.Pair -cne $newBinding.Pair -or
               (-not (& $same $current $journal.Previous) -and -not (& $same $current $newBinding))){return 'HelperBindingRecoveryRequired'}
        }else{
            if((& $same $current $newBinding)){
                if((& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)} $target) -ceq $newBinding.HelperSha){return 'CurrentHelperBindingCommitted'}
                return 'HelperBindingRecoveryRequired'
            }
            $promotion=Get-CafeConfirmedControllerHelperPromotion $Root $Lock $Boot $Gate
            if(-not $promotion -or -not (& $same $promotion.PreviousBinding $current)){return 'HelperBindingRecoveryRequired'}
            $assets=$promotion.Claim.Native.CandidateAssets
            if($assets.'CafeHomeControllerMaintenanceHelper.exe'.Sha256 -cne $newBinding.HelperSha -or
               $assets.'controller-maintenance-helper-proof.jsonl'.Sha256 -cne $newBinding.HelperProofSha){return 'HelperBindingRecoveryRequired'}
            $journal=[ordered]@{Schema=1;Id=$promotion.Claim.Id;Previous=$current;Next=$newBinding}
            & $script:State {param($r,$p,$j) Publish-CafeControllerAutoRecord $r $p HelperMigration $j} $Root $journalPath $journal
        }
        # The old exact bound image is archived before changing it. A crash
        # at either replace leaves a single recoverable journal. Never accept
        # unrelated bytes and never operate on a running helper.
        $archive=Join-Path $Root ('controller-maintenance-previous-'+$journal.Id+'.exe')
        $history=Join-Path $Root ('github-home-controller-helper-migration-history-'+$journal.Id+'.v1')
        & $script:Core {param($a,$h) Assert-CafeManagedPath $a -MayBeMissing;Assert-CafeManagedPath $h -MayBeMissing} $archive $history
        if([IO.File]::Exists($history)){return 'HelperBindingRecoveryRequired'}
        $actual=& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)} $target
        if($actual -ceq $journal.Previous.HelperSha -and -not (& $same $current $newBinding)){
            if([IO.File]::Exists($archive)){return 'HelperBindingRecoveryRequired'}
            $temp=Join-Path ([IO.Path]::GetDirectoryName($target)) ('.helper-migration-'+[guid]::NewGuid().ToString('N'))
            $owned=$false
            try{
                $writer=[IO.FileStream]::new($temp,'CreateNew','Write','None');$owned=$true
                try{$writer.Write($newBytes,0,$newBytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
                $ok=& $Gate
                if($ok -isnot [bool] -or -not $ok -or -not (& $Boot.StillOwnsRoute)){return 'HelperMigrationDeferred'}
                if((Get-FileHash -LiteralPath $target).Hash.ToLowerInvariant() -cne $journal.Previous.HelperSha){return 'HelperBindingRecoveryRequired'}
                [IO.File]::Replace($temp,$target,$archive);$owned=$false
            }finally{if($owned){[IO.File]::Delete($temp)}}
        }
        if(-not [IO.File]::Exists($archive) -or
           (& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)} $archive) -cne $journal.Previous.HelperSha -or
           (& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)} $target) -cne $newBinding.HelperSha){return 'HelperBindingRecoveryRequired'}
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or -not (& $Boot.StillOwnsRoute)){return 'HelperMigrationDeferred'}
        if(-not (& $same $current $newBinding)){
            if(-not (& $same $current $journal.Previous)){return 'HelperBindingRecoveryRequired'}
            & $script:State {param($r,$p,$b) Publish-CafeControllerAutoRecord $r $p HelperBinding $b -Replace} $Root $bindingPath $newBinding
        }
        $after=& $script:State {param($r,$p) Read-CafeControllerAutoRecord $r $p HelperBinding} $Root $bindingPath
        if(-not (& $same $after $newBinding)){return 'HelperBindingRecoveryRequired'}
        [IO.File]::Move($journalPath,$history)
        return 'CurrentHelperBindingCommitted'
    }catch{return 'HelperBindingRecoveryRequired'}
    finally{if($oldImage){$oldImage.Dispose()}}
}
# Background proof-only review for a post-confirm helper migration; the
# held original route lock belongs to the parent verified controller.
function Find-CafeScheduledControllerMigrationReview($Policy){
    $held=$null;$retain=$false
    try{
        $core=$script:Core
        $unchanged={
            try{
                foreach($path in $Policy.Paths.Keys){
                    if((& $core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 64KB)} $path) -cne $Policy.Paths[$path]){return $false}
                }
                return $true
            }catch{return $false}
        }.GetNewClosure()
        if(-not (& $unchanged)){return}
        $view=@{Status='BootRuntimeVerifiedHeld';ControllerReview=$false;UpdateTrial=$null;Record=$Policy.Trust;
            HandoffLock=$Policy.Lock;StillOwnsRoute=$unchanged}
        $held=Open-CafeCurrentControllerHelperProof $Policy.Root $Policy.Lock $view $Policy.Pair $Policy.Current.Version $Policy.Current.SourceSha
        if($held -is [string] -or -not $held -or $held.Status -cne 'CurrentControllerHelperProofVerifiedHeld' -or -not (& $unchanged)){return}
        $held|Add-Member NoteProperty VerifiedUtc ([DateTime]::UtcNow.Ticks)
        $retain=$true
        return @{Status='ControllerHelperMigrationVerified';Current=$Policy.Current;Review=$held}
    }finally{if($held -and $held -isnot [string] -and -not $retain){$held.Dispose()}}
}
# Independent first-enrollment intake. The existing committed controller
# has been independently authenticated by a trusted local caller. Do not
# infer its semantic version from the runtime or from the helper package.
function Initialize-CafeCurrentControllerFromIndependentInventory([string]$Root,[IO.FileStream]$Lock,$Boot,
    [string]$Pair,[string]$Version,[string]$Source,[string]$IndependentDirectory,[hashtable]$IndependentPins,[scriptblock]$Gate,[switch]$VerifyOnly){
    $verified=$null;$stage=$null
    try{
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or -not (& $Boot.StillOwnsRoute)){return 'HelperBindingNotAuthorized'}
        $verified=Open-CafeCurrentControllerHelperProof $Root $Lock $Boot $Pair $Version $Source $IndependentDirectory $IndependentPins
        if($verified -is [string] -or -not $verified -or $verified.Status -cne 'CurrentControllerHelperProofVerifiedHeld'){return 'HelperIndependentProofRejected'}
        if($VerifyOnly){return 'CurrentHelperIndependentProofVerified'}
        $parent=Join-Path $Root 'controller-maintenance-current'
        $target=Join-Path $parent $Version
        & $script:Core {param($p,$d) Assert-CafeManagedPath $p -Directory -MayBeMissing;Assert-CafeManagedPath $d -Directory -MayBeMissing} $parent $target
        if([IO.Directory]::Exists($target)){return 'ExistingHelperBindingNeedsReview'}
        foreach($leaf in @('github-home-controller-selection.v1','github-home-controller-helper-binding.v1','github-home-controller-intent.v1','github-home-controller-claim.v1','github-home-controller-helper-migration.v1')){
            $path=Join-Path $Root $leaf
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
            if([IO.File]::Exists($path)){return 'ExistingHelperBindingNeedsReview'}
        }
        $null=[IO.Directory]::CreateDirectory($parent)
        $stage=Join-Path $parent ('.enroll-'+[guid]::NewGuid().ToString('N'))
        $null=[IO.Directory]::CreateDirectory($stage)
        foreach($name in @('controller-proof.jsonl','CafeHomeControllerMaintenanceHelper.exe','controller-maintenance-helper-proof.jsonl')){
            $stream=$verified.ProofFiles[$name]
            $stream.Position=0
            $bytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $stream
            $stream.Position=0
            if((& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $IndependentPins[$name]){return 'HelperIndependentProofRejected'}
            $writer=[IO.FileStream]::new((Join-Path $stage $name),'CreateNew','Write','None')
            try{$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
        }
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or -not (& $Boot.StillOwnsRoute)){return 'HelperBindingNotAuthorized'}
        [IO.Directory]::Move($stage,$target);$stage=$null
        return (Initialize-CafeCurrentControllerMaintenance $Root $Lock $Boot $verified $Gate)
    }catch{return 'HelperBindingRecoveryRequired'}
    finally{
        if($verified -and $verified -isnot [string]){$verified.Dispose()}
        if($stage -and [IO.Directory]::Exists($stage) -and [IO.Path]::GetFileName($stage) -cmatch '\A\.enroll-[a-f0-9]{32}\z'){
            foreach($name in @('controller-proof.jsonl','CafeHomeControllerMaintenanceHelper.exe','controller-maintenance-helper-proof.jsonl')){
                $p=Join-Path $stage $name;if([IO.File]::Exists($p)){[IO.File]::Delete($p)}
            }
            [IO.Directory]::Delete($stage,$false)
        }
    }
}
Export-ModuleMember -Function @()
