
#Requires -Version 5.1
# Fixed local preparation: never runs a receiver, opens a secret or changes a task.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -DisableNameChecking
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$script:SignIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
$script:Sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru -DisableNameChecking
$script:Runtime=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:SeedFiles=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','CafeHomeStartBroker.exe')
# Protocol-supporting Starter releases must be newer than this fixed legacy boundary.
$script:StarterFloor='2026.12.23.1'

function Get-CafeStarterSeedSHA([byte[]]$Bytes){
    & $script:Core {param($b) Get-CafeManagedSHA $b} $Bytes
}
function Assert-CafeStarterSeedPath([string]$Path,[switch]$Directory,[switch]$MayBeMissing){
    & $script:Core {param($p,$d,$a) Assert-CafeManagedPath $p -Directory:$d -MayBeMissing:$a} $Path $Directory.IsPresent $MayBeMissing.IsPresent
}
function Test-CafeStarterSeedVacant([string]$Managed,[string]$Remote,[string]$Owner){
    if(Test-CafeLegacyStarterBlocksNewSetup $Remote){return $false}
    if(-not $Owner){$Owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value}
    $state=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
    if(-not (& $state {param($r,$o) Test-CafeStarterRetirementHistory $r $o} $Managed $Owner)){return $false}
    # Existing component, legacy inventory, Off or unpair always win. Do
    # not interpret historic consent or repair a recognized directory here.
    & $script:Core {
        param($m,$h)
        foreach($p in @((Join-Path $m 'HomeStarter'),(Join-Path $h 'UnpairPending'))){
            if(Test-CafeManagedExists $p){return $false}
        }
        return $true
    } $Managed $Remote
}
function Read-CafeStarterSeedFile([string]$Path,[int]$Limit){
    & $script:Provision {param($p,$max) ,(Read-Artifact $p $max)} $Path $Limit
}
function Get-CafeStarterSeedPendingEntropy([string]$Target,[string]$Owner,[string]$Controller,[string]$PairTag){
    return ,$script:Utf8.GetBytes(('CafeGitHubStarterFirstPending-v1|{0}|{1}|{2}|{3}' -f $Target.ToUpperInvariant(),$Owner,$Controller,$PairTag))
}
function Write-NewCafeStarterSeedFile([string]$Path,[byte[]]$Bytes){
    $out=[IO.FileStream]::new($Path,'CreateNew','Write','None')
    try{$out.Write($Bytes,0,$Bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
}

function Publish-CafeStarterDormantSeedAtRoot([string]$Managed,[string]$Remote,$Record,$Candidate,[IO.FileStream]$Pair,[scriptblock]$CanCommit){
    # Private writer reused only by the Windows fixture, after seam-specific
    # immutable proof and explicit local consent have been verified.
    $target=Join-Path $Managed 'HomeStarter'
    $stage=$null;$made=$false;$seedPath=$null;$slots=$null
    try{
        Assert-CafeStarterSeedPath $Managed -Directory
        Assert-CafeStarterSeedPath $Remote -Directory
        if($Remote -ine (Join-Path ([IO.Path]::GetDirectoryName($Managed)) 'HomeRemote') -or
           [IO.Path]::GetFileName($Managed) -cne 'Managed' -or
           -not (Test-CafeStarterSeedVacant $Managed $Remote) -or -not (& $CanCommit)){return 'NotVacantOrOwned'}
        if($Candidate.Family -cne 'Starter' -or $Candidate.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or
           $Candidate.Payload -isnot [hashtable] -or $Candidate.Payload.Count -ne 1 -or
           -not $Candidate.Payload.ContainsKey('CafeHomeStartBroker.exe')){return 'NotVerified'}
        $version=$Candidate.Version
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $version
        $image=$Candidate.Payload['CafeHomeStartBroker.exe']
        $assets=@{'cafe-starter-runtime.manifest.json'=$Candidate.ManifestBytes;'cafe-starter-runtime.zip'=$Candidate.PackageBytes;
                  'runtime-proof.jsonl'=$Candidate.ProofBytes;'CafeHomeStartBroker.exe'=$image}
        $limits=@{'cafe-starter-runtime.manifest.json'=8KB;'cafe-starter-runtime.zip'=16MB;
                  'runtime-proof.jsonl'=4MB;'CafeHomeStartBroker.exe'=12MB}
        foreach($name in $script:SeedFiles){
            $bytes=$assets[$name]
            if($bytes -isnot [byte[]] -or $bytes.Length -lt 1 -or $bytes.Length -gt $limits[$name]){return 'NotVerified'}
        }
        if($image.Length -lt 128 -or $Record.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $Record.controller -cnotmatch '\A[a-f0-9]{64}\z' -or -not $Pair -or -not $Pair.CanRead -or $Pair.CanWrite -or
           $Pair.Name -ine (Join-Path $Remote 'Device.json') -or $Pair.Length -lt 1 -or $Pair.Length -gt 16KB){return 'NotVerified'}
        $pairTag=Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $Pair.Name 16KB)
        if(-not [CafeBootstrapIdentity]::SingleRegular($Pair.SafeFileHandle)){return 'NotVerified'}
        $pending=[ordered]@{schema=1;scope='CafeGitHubHomeStarterDormantSeed';owner=$Record.owner;controller=$Record.controller;pairTag=$pairTag;
            protocol='VerifiedHomeStarterHostV1';version=$version;source=$Candidate.SourceSha;seedSha=(Get-CafeStarterSeedSHA $image);
            manifestSha=(Get-CafeStarterSeedSHA $Candidate.ManifestBytes);packageSha=(Get-CafeStarterSeedSHA $Candidate.PackageBytes);
            proofSha=(Get-CafeStarterSeedSHA $Candidate.ProofBytes)}
        Add-Type -AssemblyName System.Security
        $clear=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $pending -Compress))
        $entropy=Get-CafeStarterSeedPendingEntropy $target $pending.owner $pending.controller $pairTag
        try{$sealed=[Security.Cryptography.ProtectedData]::Protect($clear,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
        finally{[Array]::Clear($clear,0,$clear.Length)}
        $stage=Join-Path $Managed ('.starter-first-'+[guid]::NewGuid().ToString('N'))
        Assert-CafeStarterSeedPath $stage -Directory -MayBeMissing
        if([IO.Directory]::Exists($stage)){return 'NotVacantOrOwned'}
        $slots=Join-Path $stage 'slots';$seedPath=Join-Path $slots $version
        $null=[IO.Directory]::CreateDirectory($stage)
        $made=$true
        $null=[IO.Directory]::CreateDirectory($seedPath)
        foreach($name in $script:SeedFiles){
            $path=Join-Path $seedPath $name
            Write-NewCafeStarterSeedFile $path $assets[$name]
            if((Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $path $limits[$name])) -cne (Get-CafeStarterSeedSHA $assets[$name])){
                throw 'Starter seed copy did not match verified bytes.'
            }
        }
        & $script:Runtime {param($dir,$root,$r,$v) Write-CafeStarterAcceptedCoordinates $dir $root $r $v} $seedPath $target $Record $Candidate
        Write-NewCafeStarterSeedFile (Join-Path $stage 'starter-first-pending.v1') $sealed
        if((Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile (Join-Path $stage 'starter-first-pending.v1') 12KB)) -cne
           (Get-CafeStarterSeedSHA $sealed)){throw 'Starter pending record failed readback.'}
        if(-not (& $CanCommit) -or -not (Test-CafeStarterSeedVacant $Managed $Remote) -or
           (Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $Pair.Name 16KB)) -cne $pairTag){return 'NotVacantOrOwned'}
        $topLeaves=@([IO.Directory]::EnumerateFileSystemEntries($stage)|Select-Object -First 3|ForEach-Object {[IO.Path]::GetFileName($_)})
        $slotLeaves=@([IO.Directory]::EnumerateFileSystemEntries($slots)|Select-Object -First 2|ForEach-Object {[IO.Path]::GetFileName($_)})
        $fixedFiles=@($script:SeedFiles)+@('starter-accepted.v1')
        $files=@([IO.Directory]::EnumerateFileSystemEntries($seedPath)|Select-Object -First 6|ForEach-Object {[IO.Path]::GetFileName($_)})
        if($topLeaves.Count -ne 2 -or 'slots' -cnotin $topLeaves -or 'starter-first-pending.v1' -cnotin $topLeaves -or
           $slotLeaves.Count -ne 1 -or $slotLeaves[0] -cne $version -or $files.Count -ne $fixedFiles.Count -or
           @($files|Where-Object {$_ -cnotin $fixedFiles}).Count){return 'UnexpectedStageInventory'}
        foreach($directory in @($stage,$slots,$seedPath)){Assert-CafeStarterSeedPath $directory -Directory}
        # Atomic create-only publication. No live starter-enrollment.v1.
        [IO.Directory]::Move($stage,$target)
        $made=$false
        return [pscustomobject]@{Status='DormantSeedPreparedNotActivated';Version=$version;SourceSha=$Candidate.SourceSha}
    }catch{return 'Unavailable'}
    finally{
        if($made){
            # Only fixed leaves in our own freshly generated staging path.
            try{
                foreach($dir in @($stage,$slots,$seedPath)){
                    if([IO.Directory]::Exists($dir)){Assert-CafeStarterSeedPath $dir -Directory}
                }
                if([IO.Directory]::Exists($seedPath)){
                    foreach($name in (@($script:SeedFiles)+@('starter-accepted.v1'))){[IO.File]::Delete((Join-Path $seedPath $name))}
                    [IO.Directory]::Delete($seedPath,$false)
                }
                if([IO.Directory]::Exists($slots)){[IO.Directory]::Delete($slots,$false)}
                [IO.File]::Delete((Join-Path $stage 'starter-first-pending.v1'))
                [IO.Directory]::Delete($stage,$false)
            }catch{} # Preserve unknown files rather than recursively removing anything.
        }
    }
}

function Test-CafeStarterSeedIdle {
    if((& $script:Sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return $false}
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$current=$self.SessionId}finally{$self.Dispose()}
    foreach($game in @(Get-Process cs2 -ErrorAction SilentlyContinue)){
        try{if(-not $game.HasExited -and $game.SessionId -eq $current){return $false}}finally{$game.Dispose()}
    }
    return $true
}

function Test-CafeStarterSeedAuthority($Boot,$Context,$Record,[switch]$Dormant,$Diagnostic){
    try{
        if($Diagnostic){$Diagnostic.Reason='BootLeaseRejected'}
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.HandoffLock -isnot [IO.FileStream] -or
           -not $Boot.HandoffLock.CanWrite -or $Boot.HandoffLock.Name -ine (Join-Path $Context.Root 'github-home-handoff.lock') -or
           $Boot.StillOwnsRoute -isnot [scriptblock] -or -not (& $Boot.StillOwnsRoute)){return $false}
        if($Diagnostic){$Diagnostic.Reason='HeldRuntimeRejected'}
        $slot=$Boot.Slot
        if(-not $slot -or $slot.Status -cne 'RetainedProofVerifiedHeld' -or $slot.Family -cne 'Home'){return $false}
        foreach($path in @($slot.AgentPath,$slot.LauncherPath)){
            if(@($slot.Handles|Where-Object {
                $_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $path
            }).Count -ne 1){return $false}
        }
        if($Diagnostic){$Diagnostic.Reason='OwnerRejected'}
        if(-not (& $script:SignIn {param($u) Test-CafeHomeHandoffOwner $u} $Record.owner)){return $false}
        if($Diagnostic){$Diagnostic.Reason='DesktopNotIdle'}
        if(-not (Test-CafeStarterSeedIdle)){return $false}
        if($Diagnostic){$Diagnostic.Reason='HomeModeRejected'}
        $cafe=[IO.Path]::GetDirectoryName($Context.Root)
        $settings=$script:Utf8.GetString((Read-CafeStarterSeedFile (Join-Path $cafe 'DeviceSettings.json') 1MB))|ConvertFrom-Json
        if($settings.Environment -cne 'HomePC'){return $false}
        $remote=Join-Path ([IO.Path]::GetDirectoryName($Context.Root)) 'HomeRemote'
        if($Diagnostic){$Diagnostic.Reason='SeedNotVacantOrBound'}
        if($Dormant){
            $target=Join-Path $Context.Root 'HomeStarter'
            return ([IO.Directory]::Exists($target) -and (Test-CafeStarterDormantBoundState $target $remote))
        }
        return (Test-CafeStarterSeedVacant $Context.Root $remote)
    }catch{if($Diagnostic){$Diagnostic.Reason='SeedAuthorityException';$Diagnostic.Failure=$_};return $false}
}

function Prepare-CafeGitHubStarterFirstEnrollment {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$VerifiedHomeBoot,[Parameter(Mandatory)][string]$Version,
          [Parameter(Mandatory)][string]$ReleaseDirectory,[scriptblock]$AlreadyApproved,[hashtable]$ApprovedUnpublishedPilot)
    # Local managed Settings only. A build-only pilot also needs a separate
    # independent exact-byte approval and signed tag provenance; never fall
    # back to it when normal immutable discovery fails.
    if($ApprovedUnpublishedPilot -and (-not $AlreadyApproved -or -not (& $AlreadyApproved))){return 'NotApproved'}
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive -or
       [Threading.Thread]::CurrentThread.ApartmentState -ne [Threading.ApartmentState]::STA){return 'NotAuthorized'}
    $pair=$null;$idle=$null;$controller=$null
    try{
        $context=& $script:SignIn {Get-CafeHomeSignInJournalContext}
        $boot=$VerifiedHomeBoot
        if(-not $boot -or $boot.Record.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $boot.Record.controller -cnotmatch '\A[a-f0-9]{64}\z'){return 'NotAuthorized'}
        $record=& $script:SignIn {param($c,$o,$d) Read-CafeGitHubHomeBootReceipt $c $o $d} $context $boot.Record.owner $boot.Record.controller
        if(-not (Test-CafeStarterSeedAuthority $boot $context $record)){return 'NotAuthorized'}
        $controllerPath=Join-Path $context.Root 'entry\CafeManagedUpdateHost.exe'
        Assert-CafeStarterSeedPath $controllerPath
        $controller=[IO.FileStream]::new($controllerPath,'Open','Read','Read')
        if((Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $controllerPath 24MB)) -cne $record.controller){return 'NotAuthorized'}
        $remote=Join-Path ([IO.Path]::GetDirectoryName($context.Root)) 'HomeRemote'
        $pairPath=Join-Path $remote 'Device.json'
        Assert-CafeStarterSeedPath $pairPath
        $beforePair=Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $pairPath 16KB)
        $candidate=& $script:Runtime {
            param($v,$floor,$dir,$r,$pilot)
            $proof=@{Version=$v;MinimumVersion=$floor;ReleaseDirectory=$dir;VerifierPath=$r.verifierPath;
                     TrustedRootPath=$r.rootPath;IndependentVerifierSha256=$r.verifier;IndependentRootSha256=$r.root}
            if($pilot){
                Open-CafeGitHubRuntimeInputs -Family Starter -SourceSha $pilot.SourceSha -ApprovedStarterPilot $pilot @proof
            }else{
                Open-CafeVerifiedImmutableStarterInputs @proof
            }
        } $Version $script:StarterFloor $ReleaseDirectory $record $ApprovedUnpublishedPilot
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        if((Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $pairPath 16KB)) -cne $beforePair -or
           -not [CafeBootstrapIdentity]::SingleRegular($pair.SafeFileHandle) -or
           -not (Test-CafeStarterSeedAuthority $boot $context $record)){return 'NotAuthorized'}
        if($AlreadyApproved){if(-not (& $AlreadyApproved)){return 'NotApproved'}}
        else{
            Add-Type -AssemblyName System.Windows.Forms
            $message='Prepare the independently verified Home Starter for this Windows account? It will not run or enable remote Start Agent yet. Cafe, the paired Home Agent, and Windows sign-in stay unchanged.'
            if([Windows.Forms.MessageBox]::Show($message,'Prepare Home Starter','YesNo','Question','Button2') -ne [Windows.Forms.DialogResult]::Yes){return 'NotApproved'}
        }
        $fencePath=Join-Path $context.Root 'activity.lock'
        Assert-CafeStarterSeedPath $fencePath -MayBeMissing
        $idle=[IO.FileStream]::new($fencePath,'OpenOrCreate','ReadWrite','None')
        if(-not [CafeBootstrapIdentity]::SingleRegular($idle.SafeFileHandle) -or
           -not (Test-CafeStarterSeedAuthority $boot $context $record)){return 'NotAuthorized'}
        $migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -PassThru -DisableNameChecking
        $migrationPolicy=& $migration {param($m,$r,$o,$p,$c) Get-CafeStarterMigrationIdentity $m $r $o $p $c} $context.Root $remote $record.owner $beforePair $record.controller
        if((& $migration {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $migrationPolicy) -cnotin @('NoLegacy','HistoricalRetiredReviewed')){return 'LegacyMigrationReviewUnavailable'}
        $check={Test-CafeStarterSeedAuthority $boot $context $record}
        return (Publish-CafeStarterDormantSeedAtRoot $context.Root $remote $record $candidate $pair $check)
    }catch{return 'Unavailable'}
    finally{
        if($idle){$idle.Dispose()}
        if($pair){$pair.Dispose()}
        if($controller){$controller.Dispose()}
    }
}


function Open-CafeStarterRetainedDormantAtRoot([string]$Managed,[string]$Remote,$Record,[IO.FileStream]$Pair,[scriptblock]$Verify,[scriptblock]$Recheck) {
    # A held, independently verified seed is preparation, not authority to
    # enable the optional listener or create an active enrollment.
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    $ok=$false
    try{
        $target=Join-Path $Managed 'HomeStarter'
        if($Remote -ine (Join-Path ([IO.Path]::GetDirectoryName($Managed)) 'HomeRemote') -or
           [IO.Path]::GetFileName($Managed) -cne 'Managed' -or
           $Record.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $Record.controller -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not $Pair -or -not $Pair.CanRead -or $Pair.CanWrite -or $Pair.Name -ine (Join-Path $Remote 'Device.json') -or
           -not (& $Recheck)){return}
        foreach($dir in @($Managed,$Remote,$target)){Assert-CafeStarterSeedPath $dir -Directory}
        if(-not (Test-CafeStarterDormantBoundState $target $Remote)){return}
        $pending=Join-Path $target 'starter-first-pending.v1'
        Assert-CafeStarterSeedPath $pending
        $p=[IO.FileStream]::new($pending,'Open','Read','Read')
        $held.Add($p)
        $pairTag=Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $Pair.Name 16KB)
        if(-not [CafeBootstrapIdentity]::SingleRegular($Pair.SafeFileHandle)){return}
        $sealed=Read-CafeStarterSeedFile $pending 12KB
        $entropy=Get-CafeStarterSeedPendingEntropy $target $Record.owner $Record.controller $pairTag
        Add-Type -AssemblyName System.Security
        $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        try{
            $raw=$script:Utf8.GetString($clear)
            $read=ConvertFrom-Json -InputObject $raw
            $receipt=[ordered]@{schema=1;scope='CafeGitHubHomeStarterDormantSeed';owner=$Record.owner;controller=$Record.controller;pairTag=$pairTag;
                protocol='VerifiedHomeStarterHostV1';version=[string]$read.version;source=[string]$read.source;seedSha=[string]$read.seedSha;
                manifestSha=[string]$read.manifestSha;packageSha=[string]$read.packageSha;proofSha=[string]$read.proofSha}
            if((ConvertTo-Json -InputObject $receipt -Compress) -cne $raw){return}
        }finally{[Array]::Clear($clear,0,$clear.Length)}
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $receipt.version
        if($receipt.source -cnotmatch '\A[a-f0-9]{40}\z'){return}
        $pins=@{'cafe-starter-runtime.manifest.json'=$receipt.manifestSha;'cafe-starter-runtime.zip'=$receipt.packageSha;
                'runtime-proof.jsonl'=$receipt.proofSha;'CafeHomeStartBroker.exe'=$receipt.seedSha}
        $slot=Join-Path (Join-Path $target 'slots') $receipt.version
        Assert-CafeStarterSeedPath $slot -Directory
        $fixedFiles=@($script:SeedFiles)+@('starter-accepted.v1')
        $files=@([IO.Directory]::EnumerateFileSystemEntries($slot)|Select-Object -First 6|ForEach-Object {[IO.Path]::GetFileName($_)})
        if($files.Count -ne $fixedFiles.Count -or @($files|Where-Object {$_ -cnotin $fixedFiles}).Count){return}
        foreach($leaf in $script:SeedFiles){
            $file=Join-Path $slot $leaf
            Assert-CafeStarterSeedPath $file
            $handle=[IO.FileStream]::new($file,'Open','Read','Read')
            $held.Add($handle)
            $digest=Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $file 16MB)
            if($pins[$leaf] -cne $digest){return}
        }
        $proof=& $Verify $receipt.version $slot $receipt.source
        if(-not $proof -or $proof.Family -cne 'Starter' -or $proof.SourceSha -cne $receipt.source -or $proof.Version -cne $receipt.version -or
           (Get-CafeStarterSeedSHA $proof.ManifestBytes) -cne $receipt.manifestSha -or
           (Get-CafeStarterSeedSHA $proof.PackageBytes) -cne $receipt.packageSha -or
           (Get-CafeStarterSeedSHA $proof.ProofBytes) -cne $receipt.proofSha -or
           (Get-CafeStarterSeedSHA $proof.Payload['CafeHomeStartBroker.exe']) -cne $receipt.seedSha -or
           -not (& $Recheck) -or -not (Test-CafeStarterDormantBoundState $target $Remote)){return}
        $result=[pscustomobject]@{Status='DormantSeedProofVerifiedHeld';Family='Starter';Version=$receipt.version;SourceSha=$receipt.source;
                                   Exe=$held[$held.Count-1];ExeSha=$receipt.seedSha;Receipt=$receipt;Handles=$held}
        $result|Add-Member ScriptMethod Dispose {foreach($f in $this.Handles){$f.Dispose()}}
        $ok=$true
        return $result
    }catch{return}
    finally{if(-not $ok){foreach($f in $held){$f.Dispose()}}}
}

function Test-CafeStarterDormantBoundState([string]$Target,[string]$Remote){
    if(Test-CafeLegacyStarterBlocksNewSetup $Remote){return $false}
    & $script:Core {
        param($t,$h)
        foreach($p in @((Join-Path $t 'StarterOff'),(Join-Path $t 'starter-enrollment.v1'),(Join-Path $t 'starter-update-state.v1'),
                        (Join-Path $h 'UnpairPending'))){
            if(Test-CafeManagedExists $p){return $false}
        }
        return $true
    } $Target $Remote
}


function Test-CafeGitHubStarterDormantNativeReady($VerifiedHomeBoot){
    # Private readiness gate. Reverify retained proof from the dormant slot
    # and run only the same image's no-dispatch prepare-check opcode.
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
    $pair=$null;$candidate=$null;$activity=$null;$controller=$null
    try{
        $boot=$VerifiedHomeBoot
        $context=& $script:SignIn {Get-CafeHomeSignInJournalContext}
        $record=& $script:SignIn {param($c,$o,$d) Read-CafeGitHubHomeBootReceipt $c $o $d} $context $boot.Record.owner $boot.Record.controller
        if(-not (Test-CafeStarterSeedAuthority $boot $context $record -Dormant)){return 'NotAuthorized'}
        $controllerPath=Join-Path $context.Root 'entry\CafeManagedUpdateHost.exe'
        Assert-CafeStarterSeedPath $controllerPath
        $controller=[IO.FileStream]::new($controllerPath,'Open','Read','Read')
        if((Get-CafeStarterSeedSHA (Read-CafeStarterSeedFile $controllerPath 24MB)) -cne $record.controller){return 'NotAuthorized'}
        $remote=Join-Path ([IO.Path]::GetDirectoryName($context.Root)) 'HomeRemote'
        $pairPath=Join-Path $remote 'Device.json'
        $activityPath=Join-Path $context.Root 'activity.lock'
        Assert-CafeStarterSeedPath $pairPath
        Assert-CafeStarterSeedPath $activityPath -MayBeMissing
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        $activity=[IO.FileStream]::new($activityPath,'OpenOrCreate','ReadWrite','None')
        if(-not [CafeBootstrapIdentity]::SingleRegular($activity.SafeFileHandle)){return 'NotAuthorized'}
        $still={Test-CafeStarterSeedAuthority $boot $context $record -Dormant}
        $verify={
            param($v,$dir)
            & $script:Runtime {
                param($v,$floor,$dir,$r)
                $inputs=@{Version=$v;MinimumVersion=$floor;ReleaseDirectory=$dir;VerifierPath=$r.verifierPath;
                          TrustedRootPath=$r.rootPath;IndependentVerifierSha256=$r.verifier;IndependentRootSha256=$r.root}
                Open-CafeVerifiedImmutableStarterInputs @inputs
            } $v $script:StarterFloor $dir $record
        }
        $candidate=Open-CafeStarterRetainedDormantAtRoot $context.Root $remote $record $pair $verify $still
        if(-not $candidate){return 'NotVerified'}
        $probe=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterNativeProbe.psm1') -PassThru -DisableNameChecking
        return (& $probe {param($s,$r) Invoke-CafeHeldStarterReadinessProbe $s $r} $candidate $still)
    }catch{return 'Unavailable'}
    finally{
        if($candidate){$candidate.Dispose()}
        if($activity){$activity.Dispose()}
        if($pair){$pair.Dispose()}
        if($controller){$controller.Dispose()}
    }
}

# Private controller operation: no independent script/CLI/dashboard entry.
Export-ModuleMember -Function @()
