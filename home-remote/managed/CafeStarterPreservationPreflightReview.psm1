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
function Test-CafeDormantRegistrationReply([byte[]]$Bytes,[string]$Nonce,[string]$Scope,[long]$Elapsed,[long]$UtcSeconds){
    try{
        if($Bytes.Length -lt 1 -or $Bytes.Length -gt 1024 -or $Elapsed -lt 0 -or $Elapsed -gt 4500){return $false}
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($Bytes)
        & $script:Core {param($s) Assert-CafeManagedJsonKeys $s @{schema=1;kind=1;registration=1;nonce=1;transitionSha256=1;observedAt=1;ttlSeconds=1}} $text
        $row=ConvertFrom-Json -InputObject $text
        if($row -isnot [pscustomobject] -or @($row.PSObject.Properties).Count -ne 7 -or
           $row.schema -isnot [int] -or $row.schema -ne 1 -or $row.kind -isnot [string] -or $row.kind -cne 'starter-registration-observation' -or
           $row.registration -isnot [string] -or $row.registration -cne 'Absent' -or $row.nonce -isnot [string] -or $row.nonce -cne $Nonce -or $row.transitionSha256 -isnot [string] -or $row.transitionSha256 -cne $Scope -or
           ($row.observedAt -isnot [int] -and $row.observedAt -isnot [long]) -or $row.ttlSeconds -isnot [int] -or $row.ttlSeconds -ne 15){return $false}
        return ($row.observedAt -ge ($UtcSeconds-10) -and $row.observedAt -le ($UtcSeconds+5))
    }catch{return $false}
}
function Read-CafeDormantRegistrationEvidence([IO.FileStream]$Pair,[string]$PairDigest,[string]$Scope,[scriptblock]$Fresh){
    # Fixed positive backend classification only; no challenge mint, body,
    # proxy, redirected request, browser session, persistence or retry.
    $secret=$null;$request=$null;$reply=$null;$stream=$null;$bytes=$null;$buffer=[byte[]]::new(1025)
    try{
        if($Scope -cnotmatch '\A[a-f0-9]{64}\z' -or -not (& $Fresh) -or (Get-CafeDormantEvidenceHash $Pair 1 16KB) -cne $PairDigest){return $false}
        $binding=& $script:Core {
            param($f,$tag)
            $f.Position=0;$bytes=Read-CafeManagedExactStream $f ([int]$f.Length);$f.Position=0
            try{
                if((Get-CafeManagedSHA $bytes) -cne $tag){return}
                $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
                Assert-CafeManagedJsonKeys $text @{origin=1;secret=1;launcher=1;allowed=1}
                $p=ConvertFrom-Json -InputObject $text
                if($p.origin -isnot [string] -or $p.secret -isnot [string] -or $p.secret -cnotmatch '\A(?:[a-fA-F0-9]{2}){1,4096}\z'){return}
                return @{Origin=$p.origin;ProtectedSecret=$p.secret}
            }finally{[Array]::Clear($bytes,0,$bytes.Length)}
        } $Pair $PairDigest
        if(-not $binding){return $false}
        $legacy=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStartBrokerEnrollment.psm1') -PassThru -DisableNameChecking
        # Reuse exact existing origin grammar only; do NOT send its Enroll POST.
        $allowed=& $legacy {param($o) Get-CafeStarterControlExchange Enroll $o} $binding.Origin
        $endpoint=[uri]::new($allowed.Endpoint,'/device/starter/registration-evidence')
        $secret=ConvertTo-SecureString -String $binding.ProtectedSecret -ErrorAction Stop
        if($secret.Length -ne 43){return $false};$secret.MakeReadOnly()
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        $request=[Net.HttpWebRequest]::Create($endpoint);$request.Method='GET';$request.AllowAutoRedirect=$false
        $request.Proxy=$null;$request.UseDefaultCredentials=$false;$request.PreAuthenticate=$false;$request.KeepAlive=$false
        $request.Timeout=4500;$request.ReadWriteTimeout=4500;$request.Accept='application/json'
        $request.Headers['X-Cafe-Starter-Observation-Nonce']=$nonce;$request.Headers['X-Cafe-Starter-Transition-Sha256']=$Scope
        $set={param($literal) $request.Headers['Authorization']='Bearer '+[Runtime.InteropServices.Marshal]::PtrToStringBSTR($literal)}.GetNewClosure()
        & $legacy {param($s,$u) Use-CafeStarterControlBearer $s $u} $secret $set
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $wait={param($pending) $left=4500-$timer.ElapsedMilliseconds;if($left -le 0 -or -not $pending.AsyncWaitHandle.WaitOne([int]$left)){throw 'Bounded observation timed out.'}}.GetNewClosure()
        $pending=$request.BeginGetResponse($null,$null);& $wait $pending;$reply=[Net.HttpWebResponse]$request.EndGetResponse($pending)
        if($reply.StatusCode -ne [Net.HttpStatusCode]::OK -or $reply.ResponseUri.AbsoluteUri -cne $endpoint.AbsoluteUri -or
           $reply.ContentType -cnotmatch '\Aapplication/json(?:;\s*charset=utf-8)?\z' -or $reply.ContentLength -gt 1024){return $false}
        $stream=$reply.GetResponseStream();$count=0
        while($count -lt $buffer.Length){
            $pending=$stream.BeginRead($buffer,$count,$buffer.Length-$count,$null,$null);& $wait $pending;$read=$stream.EndRead($pending)
            if(-not $read){break};$count+=$read
        }
        if($count -gt 1024){return $false};$bytes=[byte[]]::new($count);[Array]::Copy($buffer,$bytes,$count)
        return ((Test-CafeDormantRegistrationReply $bytes $nonce $Scope $timer.ElapsedMilliseconds ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())) -and
                (& $Fresh) -and $timer.ElapsedMilliseconds -le 4500 -and (Get-CafeDormantEvidenceHash $Pair 1 16KB) -ceq $PairDigest)
    }catch{return $false}
    finally{
        if($request){try{$request.Abort()}catch{}};if($stream){$stream.Dispose()};if($reply){$reply.Dispose()};if($secret){$secret.Dispose()};if($bytes){[Array]::Clear($bytes,0,$bytes.Length)};[Array]::Clear($buffer,0,$buffer.Length)
    }
}
function Open-CafeDormantPreservationEvidence([string]$Managed,[string]$Remote,$Record,[IO.FileStream]$Pair,[scriptblock]$Recheck,[switch]$ReadBackend){
    # Private local evidence reader. Its output can never admit a Controller or
    # turn the strict classification Unknown into DormantOnlyProven. The actual
    # native admission, authoritative backend absence and owner consent are not
    # implemented by this disconnected review. No arbitrary verifier callback.
    $root=Join-Path $Managed 'HomeStarter';$slots=Join-Path $root 'slots';$slot=Join-Path $slots $script:Version
    $held=[Collections.Generic.List[IO.FileStream]]::new();$seed=$null
    # Normalize all prior/native rechecks to one exactly typed Boolean.
    $strictRecheck={try{$value=& $Recheck;return ($value -is [bool] -and $value)}catch{return $false}}.GetNewClosure()
    try{
        if($Record.controller -cne $script:Controller -or -not (& $strictRecheck)){return 'NoAuthority'}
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
        $seed=& $script:First {param($m,$r,$b,$p,$v,$g) Open-CafeStarterRetainedDormantAtRoot $m $r $b $p $v $g} $Managed $Remote $Record $Pair $verify $strictRecheck
        if(-not $seed -or $seed.Status -cne 'DormantSeedProofVerifiedHeld' -or $seed.Version -cne $script:Version -or $seed.SourceSha -cne $script:Source){return 'ProtectedEvidenceRefused'}
        if(-not (& $strictRecheck) -or -not (Test-CafeDormantEvidenceNames $root @('slots','starter-first-pending.v1','starter-opt-in.lock')) -or
           -not (Test-CafeDormantEvidenceNames $slots @($script:Version)) -or
           -not (Test-CafeDormantEvidenceNames $slot (@($script:PublicPins.Keys)+@('starter-accepted.v1')))){return 'EvidenceChanged'}
        for($i=0;$i -lt $held.Count;$i++){
            if((Get-CafeDormantEvidenceHash $held[$i] 0 16MB) -cne @($rows.Values)[$i]){return 'EvidenceChanged'}
        }
        # Full opaque outer envelope bytes are retained and observed, not
        # claimed to equal any historical anchor. No hashes/paths/IDs returned.
        if($ReadBackend){
            # Distinct read-only observation scope, not future Controller
            # replacement authority. The exact current full opaque bytes
            # remain held for request, response and final local recheck.
            $pairTag=Get-CafeDormantEvidenceHash $Pair 1 16KB
            $scopeRow=[ordered]@{schema=1;operation='StarterPreservationPreflightOnly';controller=$script:Controller;source=$script:Source;pair=$pairTag;files=$rows}
            $scope=& $script:Core {param($s) Get-CafeManagedSHA ([Text.UTF8Encoding]::new($false,$true).GetBytes($s))} (ConvertTo-Json $scopeRow -Depth 4 -Compress)
            if(-not (Read-CafeDormantRegistrationEvidence $Pair $pairTag $scope $strictRecheck)){return 'BackendObservationUnavailableNoAuthority'}
            if(-not (& $strictRecheck) -or -not (Test-CafeDormantEvidenceNames $root @('slots','starter-first-pending.v1','starter-opt-in.lock')) -or
                -not (Test-CafeDormantEvidenceNames $slots @($script:Version)) -or -not (Test-CafeDormantEvidenceNames $slot (@($script:PublicPins.Keys)+@('starter-accepted.v1')))){return 'EvidenceChanged'}
            for($i=0;$i -lt $held.Count;$i++){if((Get-CafeDormantEvidenceHash $held[$i] 0 16MB) -cne @($rows.Values)[$i]){return 'EvidenceChanged'}}
            return 'LocalAndBackendEvidenceVerifiedNoAuthority'
        }
        return 'LocalProtectedEvidenceVerifiedNoAuthority'
    }catch{return 'EvidenceUnavailable'}
    finally{if($seed){$seed.Dispose()};foreach($h in $held){$h.Dispose()}}
}
function Test-CafeDormantRecoveryMarkersAbsent([string]$Managed){
    # Match the current Center transport gate's known recovery marker set.
    # Do not enumerate unknown directories or create any absent guard.
    try{
        foreach($g in @('github-core-state.v1','github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','github-home-controller-intent.v1','github-home-controller-claim.v1','github-home-controller-helper-migration.v1','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            if(& $script:Core {param($p) Test-CafeManagedExists $p} (Join-Path $Managed $g)){return $false}
        }
        return $true
    }catch{return $false}
}
function Get-CafeDormantPreflightResult($Local,[bool]$ReadBackend,[bool]$Fresh){
    # Closed adapter result dispatch, always read-only and no authority.
    # No caller boolean can make the disconnected review a live preflight.
    if(-not $Fresh -or $Local -isnot [string]){return 'NativeEvidenceUnavailableNoAuthority'}
    if(-not $ReadBackend -and $Local -ceq 'LocalProtectedEvidenceVerifiedNoAuthority'){return 'LocalNativeEvidenceVerifiedNoAuthority'}
    if($ReadBackend -and $Local -ceq 'LocalAndBackendEvidenceVerifiedNoAuthority'){return 'StarterPreservationPreflightOnly'}
    return 'NativeEvidenceUnavailableNoAuthority'
}
function Test-CafeDormantMissingStarterTaskException($Exception){
    # Only the exact native HRESULT from the fixed GetTask call can prove
    # absence; never infer it from low bits, error text, a missing COM service,
    # or any nested/other exception.
    return (($Exception -is [IO.FileNotFoundException] -or $Exception -is [Runtime.InteropServices.COMException]) -and $Exception.HResult -eq -2147024894)
}
function Get-CafeDormantStarterTaskState($Folder){
    try{$null=$Folder.GetTask('\CafeLauncherManagedHomeStarter');return 'Present'}
    catch{if(Test-CafeDormantMissingStarterTaskException $_.Exception){return 'Absent'};return 'Unknown'}
}
# This closed list is independent of the historical Starter and Controller
# pins. Every listed Home revision must have its own immutable verified proof
# at build time and a matching authenticated current held slot at observation.
function Get-CafeDormantReviewedHomeRows {
    [pscustomobject]@{Version='2026.12.29.3';Source='9449bd0b6ad65732d6f50f78c50e031477f6afef'}
    [pscustomobject]@{Version='2026.12.29.4';Source='44864d4b460ce5b573ac320661ef494c49543733'}
}
function Get-CafeDormantReviewedHomeSource($Version){
    if($Version -isnot [string]){return}
    $rows=@(Get-CafeDormantReviewedHomeRows | Where-Object Version -CEQ $Version)
    if($rows.Count -eq 1){return $rows[0].Source}
}
function Test-CafeDormantReviewedHomeBuildCoverage($Specs){
    # Both directions: every admitted runtime has one pinned proof spec,
    # every supplied spec matches one admitted version and source. The caller
    # still independently verifies all three exact immutable proof subjects.
    try{
        $rows=@(Get-CafeDormantReviewedHomeRows);$specRows=@($Specs)
        if($rows.Count -lt 1 -or $specRows.Count -ne $rows.Count){return $false}
        foreach($row in $rows){
            $matches=@($specRows | Where-Object {$_.Version -is [string] -and $_.Version -ceq $row.Version})
            if($matches.Count -ne 1 -or $matches[0].Source -isnot [string] -or $matches[0].Source -cne $row.Source){return $false}
            if((Get-CafeDormantReviewedHomeSource $row.Version) -cne $row.Source){return $false}
        }
        return $true
    }catch{return $false}
}
function Test-CafeDormantReviewedHomeBoot($Boot){
    try{
        if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or $Boot.ControllerReview -or $Boot.UpdateTrial -or
           -not $Boot.UpdateState -or $Boot.UpdateState.Pending -or -not $Boot.Slot -or
           $Boot.Record.controller -cne $script:Controller){return $false}
        if($Boot.Slot.Version -isnot [string] -or $Boot.Slot.SourceSha -isnot [string] -or $Boot.UpdateState.Active -isnot [string] -or
           $Boot.UpdateState.Source -isnot [string] -or $Boot.Record.controller -isnot [string]){return $false}
        $source=Get-CafeDormantReviewedHomeSource $Boot.Slot.Version
        return ($source -is [string] -and $Boot.Slot.SourceSha -ceq $source -and
                $Boot.UpdateState.Active -ceq $Boot.Slot.Version -and $Boot.UpdateState.Source -ceq $source)
    }catch{return $false}
}
function Invoke-CafeDormantPreservationOwnerPreflight($Boot,[switch]$ReadBackend){
    # Future native adapter seam, not an invocation route. An independently
    # admitted Controller/owner helper must supply the actual live held boot,
    # never a deserialized receipt or caller-provided observation map. Even a
    # positive local read does NOT establish backend or mutation authority.
    $activity=$null;$desktop=$null;$pair=$null;$controller=$null
    try{
        if(-not (Test-CafeDormantReviewedHomeBoot $Boot)){return 'NativeBootUnavailableNoAuthority'}
        $signIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
        $migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -PassThru -DisableNameChecking
        $life=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -PassThru -DisableNameChecking
        $context=& $signIn {Get-CafeHomeSignInJournalContext}
        $owner=$Boot.Record.owner
        if(-not (& $signIn {param($o) Test-CafeHomeHandoffOwner $o} $owner)){return 'NativeOwnerUnavailableNoAuthority'}
        $record=& $signIn {param($c,$o,$d) Read-CafeGitHubHomeBootReceipt $c $o $d} $context $owner $script:Controller
        if((ConvertTo-Json $record -Compress) -cne (ConvertTo-Json $Boot.Record -Compress)){return 'NativeBootChangedNoAuthority'}
        $managed=$context.Root
        if($Boot.HandoffLock -isnot [IO.FileStream] -or -not $Boot.HandoffLock.CanWrite -or
           $Boot.HandoffLock.Name -ine (Join-Path $managed 'github-home-handoff.lock')){return 'NativeFenceUnavailableNoAuthority'}
        $remote=Join-Path ([IO.Path]::GetDirectoryName($managed)) 'HomeRemote'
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
        foreach($h in @($Boot.HandoffLock,$activity,$desktop)){if($h -isnot [IO.FileStream] -or -not [CafeBootstrapIdentity]::SingleRegular($h.SafeFileHandle) -or $h.Length -ne 0){return 'NativeFenceUnavailableNoAuthority'}}
        $pairTag=Get-CafeDormantEvidenceHash $pair 1 16KB
        $migrationContext=& $migration {param($m,$r,$o,$p,$c) Get-CafeStarterMigrationIdentity $m $r $o $p $c} $managed $remote $owner $pairTag $script:Controller
        $first=$script:First;$markerCommand=$ExecutionContext.InvokeCommand.GetCommand('Test-CafeDormantRecoveryMarkersAbsent',[Management.Automation.CommandTypes]::Function)
        $gate=[ordered]@{Category='NativeQuiescenceUnavailableNoAuthority'}
        $taskCommand=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeDormantStarterTaskState',[Management.Automation.CommandTypes]::Function)
        $fresh={
            try{
                $gate.Category='NativeQuiescenceSeedRejected'
                if(-not (& $first {param($b,$c,$r) Test-CafeStarterSeedAuthority $b $c $r -Dormant} $Boot $context $record)){return $false}
                $gate.Category='NativeQuiescenceAgentGateUnavailable'
                if(-not (& $life {param($o) Test-CafeInitialOwnerAgentGates $o} $owner)){return $false}
                $gate.Category='NativeQuiescenceRecoveryMarkerGateRefused'
                if(-not (& $markerCommand $managed)){return $false}
                $gate.Category='NativeQuiescenceBrokerGateRefused'
                $list=@([Diagnostics.Process]::GetProcessesByName('CafeHomeStartBroker'))
                try{if($list.Count){return $false}}finally{foreach($p in $list){$p.Dispose()}}
                $gate.Category='NativeQuiescenceTaskUnknown'
                $service=New-Object -ComObject Schedule.Service;$service.Connect();$folder=$service.GetFolder('\')
                $taskState=& $taskCommand $folder
                if($taskState -ceq 'Present'){$gate.Category='NativeQuiescenceTaskPresent';return $false}
                if($taskState -cne 'Absent'){return $false}
                $gate.Category='NativeQuiescenceMigrationGateRefused'
                return ((& $migration {param($m) Get-CafeStarterMigrationEnrollmentGate $m} $migrationContext) -ceq 'HistoricalRetiredReviewed')
            }catch{return $false}
        }.GetNewClosure()
        if(-not (& $fresh)){return $gate.Category}
        $observationClock=[Diagnostics.Stopwatch]::StartNew()
        $local=Open-CafeDormantPreservationEvidence $managed $remote $record $pair $fresh -ReadBackend:$ReadBackend
        $expected=if($ReadBackend){'LocalAndBackendEvidenceVerifiedNoAuthority'}else{'LocalProtectedEvidenceVerifiedNoAuthority'}
        if($local -cne $expected){
            if($local -is [string] -and $local -cin @('NoAuthority','InventoryRefused','PublicEvidenceRefused','ProtectedEvidenceRefused','EvidenceChanged','EvidenceUnavailable','BackendObservationUnavailableNoAuthority')){return $local}
            return 'NativeEvidenceUnavailableNoAuthority'
        }
        if(-not (& $fresh) -or
           (Get-CafeDormantEvidenceHash $pair 1 16KB) -cne $pairTag -or (Get-CafeDormantEvidenceHash $controller 1 32MB) -cne $script:Controller -or $observationClock.ElapsedMilliseconds -gt 10000){return 'NativeEvidenceUnavailableNoAuthority'}
        return (Get-CafeDormantPreflightResult $local ([bool]$ReadBackend) $true)
    }catch{return 'NativeEvidenceUnavailableNoAuthority'}
    finally{foreach($h in @($pair,$desktop,$activity,$controller)){if($h){$h.Dispose()}}}
}
Export-ModuleMember -Function @()
