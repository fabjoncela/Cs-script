#Requires -Version 5.1
param([Parameter(Mandatory)][string]$PublicArchive)
# Disposable actual public artifact fixture. Never accepts owner state.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -ne 'Desktop'){throw 'Windows PowerShell required.'}
if((Get-FileHash -LiteralPath $PublicArchive -Algorithm SHA256).Hash -cne 'EA180CAABE0479F257BE5810951365E5A534F5FA254997BFA6612EF9DB90C737'){throw 'Wrong exact public artifact.'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.Security
$module=Import-Module (Join-Path $PSScriptRoot 'CafeStarterPreservationPreflightReview.psm1') -PassThru -DisableNameChecking
if((& $module {Invoke-CafeDormantPreservationOwnerPreflight $null}) -cne 'NativeBootUnavailableNoAuthority'){throw 'Missing native boot was accepted.'}
# Identity-only negative/positive fixture; never call the operational preflight
# with a synthetic boot. The real boot/slot/owner/fence proofs remain separate.
& $module {
    $known=[ordered]@{'2026.12.29.3'='9449bd0b6ad65732d6f50f78c50e031477f6afef';'2026.12.29.4'='44864d4b460ce5b573ac320661ef494c49543733'}
    $specs=@(foreach($v in $known.Keys){[pscustomobject]@{Version=$v;Source=$known[$v]}})
    if(-not (Test-CafeDormantReviewedHomeBuildCoverage $specs)){throw 'Exact reviewed build coverage refused.'}
    if(Test-CafeDormantReviewedHomeBuildCoverage @($specs[0])){throw 'Missing admitted release proof accepted.'}
    if(Test-CafeDormantReviewedHomeBuildCoverage @($specs[0],$specs[0])){throw 'Duplicate proof spec admitted.'}
    if(Test-CafeDormantReviewedHomeBuildCoverage @($specs[0],$specs[1],[pscustomobject]@{Version='2026.12.29.5';Source=('a'*40)})){throw 'Unreviewed additional proof admitted.'}
    if(Test-CafeDormantReviewedHomeBuildCoverage @($specs[0],[pscustomobject]@{Version=$specs[1].Version;Source=$specs[0].Source})){throw 'Wrong proof source admitted.'}
    foreach($v in $known.Keys){
        $s=$known[$v]
        $boot=[pscustomobject]@{Status='BootRuntimeVerifiedHeld';ControllerReview=$false;UpdateTrial=$false;UpdateState=[pscustomobject]@{Pending=$null;Active=$v;Source=$s};Record=[pscustomobject]@{controller=$script:Controller};Slot=[pscustomobject]@{Version=$v;SourceSha=$s}}
        if((Get-CafeDormantReviewedHomeSource $v) -cne $s -or -not (Test-CafeDormantReviewedHomeBoot $boot)){throw 'Reviewed exact Home baseline refused.'}
        $other=@($known.Keys|Where-Object {$_ -cne $v})[0]
        $boot.UpdateState.Active=$other
        if(Test-CafeDormantReviewedHomeBoot $boot){throw 'Cross-slot version admitted.'}
        $boot.UpdateState.Active=$v;$boot.Slot.SourceSha=$known[$other]
        if(Test-CafeDormantReviewedHomeBoot $boot){throw 'Cross-slot source admitted.'}
        $boot.Slot.SourceSha=$s;$boot.UpdateState.Source=$known[$other]
        if(Test-CafeDormantReviewedHomeBoot $boot){throw 'Stale selection source admitted.'}
        $boot.UpdateState.Source=$s;$boot.UpdateState.Pending='pending'
        if(Test-CafeDormantReviewedHomeBoot $boot){throw 'Pending selection admitted.'}
        $boot.UpdateState.Pending=$null;$boot.Record.controller='a'*64
        if(Test-CafeDormantReviewedHomeBoot $boot){throw 'Wrong Controller admitted.'}
        $boot.Record.controller=$script:Controller;$boot.Slot.SourceSha=@($s,$s)
        if(Test-CafeDormantReviewedHomeBoot $boot){throw 'Malformed source array admitted.'}
        $boot.Slot.SourceSha=$s;$boot.Slot.Version='2026.12.29.5';$boot.UpdateState.Active='2026.12.29.5'
        if(Test-CafeDormantReviewedHomeBoot $boot){throw 'Unreviewed future Home version admitted.'}
    }
    foreach($unknown in @($null,'','2026.12.29.2','2026.12.29.5','2026.12.30.1','2026.12.29.4x',@('2026.12.29.4'))){
        if($null -ne (Get-CafeDormantReviewedHomeSource $unknown)){throw 'Unreviewed or malformed Home version admitted.'}
    }
}

$first=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
# Native scheduler read-only check: exact fixed task in the actual scheduler.
# Never register, start, stop, remove or inspect task actions/credentials.
& $module {
    $missing=-2147024894
    foreach($e in @([IO.FileNotFoundException]::new(),[Runtime.InteropServices.COMException]::new('fixture',$missing))){
        if(-not (Test-CafeDormantMissingStarterTaskException $e)){throw 'Exact missing task HRESULT refused.'}
    }
    foreach($e in @([Runtime.InteropServices.COMException]::new('fixture',2),[Runtime.InteropServices.COMException]::new('fixture',-2147024891),[IO.IOException]::new('fixture',$missing),[UnauthorizedAccessException]::new(),[Exception]::new('fixture',[IO.FileNotFoundException]::new()))){
        if(Test-CafeDormantMissingStarterTaskException $e){throw 'Other task failure admitted as absence.'}
    }
    $folderFixture=[pscustomobject]@{Seen=''}
    $folderFixture|Add-Member ScriptMethod GetTask {param($path)$this.Seen=$path;return [pscustomobject]@{}}
    if((Get-CafeDormantStarterTaskState $folderFixture) -cne 'Present' -or $folderFixture.Seen -cne '\CafeLauncherManagedHomeStarter'){throw 'Present/route fixture mismatch.'}
    $badFolder=[pscustomobject]@{}
    $badFolder|Add-Member ScriptMethod GetTask {param($path)throw [UnauthorizedAccessException]::new()}
    if((Get-CafeDormantStarterTaskState $badFolder) -cne 'Unknown'){throw 'Unknown folder lookup admitted.'}
    $service=New-Object -ComObject Schedule.Service
    $service.Connect()
    $folder=$service.GetFolder('\')
    $taskCommand=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeDormantStarterTaskState',[Management.Automation.CommandTypes]::Function)
    $actual={& $taskCommand $folder}.GetNewClosure()
    if((& $actual) -cne 'Absent'){throw 'Actual WinPS5.1 absent fixed Starter task not proven; do not modify scheduler.'}
}
# Response shape only, no network call or owner credentials.
& $module {
    if((Get-CafeDormantPreflightResult 'LocalProtectedEvidenceVerifiedNoAuthority' $false $true) -cne 'LocalNativeEvidenceVerifiedNoAuthority'){throw 'Local adapter category mismatch'}
    if((Get-CafeDormantPreflightResult 'LocalAndBackendEvidenceVerifiedNoAuthority' $true $true) -cne 'StarterPreservationPreflightOnly'){throw 'Final adapter category mismatch'}
    foreach($case in @(@('LocalProtectedEvidenceVerifiedNoAuthority',$true,$true),@('LocalAndBackendEvidenceVerifiedNoAuthority',$false,$true),@('LocalAndBackendEvidenceVerifiedNoAuthority',$true,$false),@('BackendObservationUnavailableNoAuthority',$true,$true))){
        if((Get-CafeDormantPreflightResult $case[0] $case[1] $case[2]) -cne 'NativeEvidenceUnavailableNoAuthority'){throw 'Wrong adapter category admitted'}
    }
    $n='a'*64;$d='b'*64;$now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $r=[ordered]@{schema=1;kind='starter-registration-observation';registration='Absent';nonce=$n;transitionSha256=$d;observedAt=$now;ttlSeconds=15}
    function TryReply($row,$elapsed){Test-CafeDormantRegistrationReply ([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $row -Compress))) $n $d $elapsed $now}
    if(-not (TryReply $r 123)){throw 'Exact bound reply refused'}
    foreach($name in @('nonce','transitionSha256','registration','ttlSeconds','observedAt')){
        $wrong=[ordered]@{};foreach($key in $r.Keys){$wrong[$key]=$r[$key]};$wrong[$name]='bad';if(TryReply $wrong 1){throw 'Wrong exact reply accepted'}
    }
    $wrong=[ordered]@{};foreach($key in $r.Keys){$wrong[$key]=$r[$key]};$wrong.observedAt=$now-11;if(TryReply $wrong 1){throw 'Stale reply accepted'}
    if(TryReply $r 4501){throw 'Expired monotonic reply accepted'}
    $wrong=[ordered]@{};foreach($key in $r.Keys){$wrong[$key]=$r[$key]};$wrong.registration=@('Absent','Unknown');if(TryReply $wrong 1){throw 'Array-valued registration accepted'}
    $wrong=[ordered]@{};foreach($key in $r.Keys){$wrong[$key]=$r[$key]};$wrong.extra=$true;if(TryReply $wrong 1){throw 'Extra reply field accepted'}
}
$runtime=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$z=[IO.Compression.ZipFile]::OpenRead($PublicArchive)
try{
    $files=@{};$expected=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl')
    if($z.Entries.Count -ne 3){throw 'Wrong artifact inventory.'}
    foreach($e in $z.Entries){
        if($e.FullName -cnotin $expected -or $files.ContainsKey($e.FullName) -or $e.Length -lt 1 -or $e.Length -gt 1MB){throw 'Wrong artifact leaf.'}
        $s=$e.Open();$b=[IO.MemoryStream]::new()
        try{$s.CopyTo($b);$files[$e.FullName]=$b.ToArray()}finally{$s.Dispose();$b.Dispose()}
    }
}finally{$z.Dispose()}
$version='2026.12.23.3';$source='a01fc4b92ea37dda5bf5324fbcc933d8219d64e5'
$candidate=@{Family='Starter';Version=$version;SourceSha=$source;ManifestBytes=$files[$expected[0]];PackageBytes=$files[$expected[1]];ProofBytes=$files[$expected[2]]}
$candidate.Payload=& $runtime {param($m,$p,$v) Read-CafeGitHubStarterCandidateInventory $m $p $v} $candidate.ManifestBytes $candidate.PackageBytes $version
$base=Join-Path ([IO.Path]::GetTempPath()) ('CafeStarterPreservationFixture-'+[guid]::NewGuid().ToString('N'))
$managed=Join-Path $base 'Managed';$remote=Join-Path $base 'HomeRemote';$target=Join-Path $managed 'HomeStarter';$slot=Join-Path $target ('slots\'+$version)
$pair=$null;$cleanup=$false
function Eq($Actual,$Expected,[string]$Message){if($Actual -cne $Expected){throw "$Message ($Actual)"}}
function Observe($record,[scriptblock]$gate){& $module {param($m,$r,$b,$p,$g) Open-CafeDormantPreservationEvidence $m $r $b $p $g} $managed $remote $record $pair $gate}
function Snapshot {
    @([IO.Directory]::EnumerateFiles($target,'*',[IO.SearchOption]::AllDirectories)|Sort-Object|ForEach-Object {([IO.Path]::GetFileName($_))+':'+(Get-FileHash -LiteralPath $_).Hash}) -join '|'
}
try{
    [void][IO.Directory]::CreateDirectory($managed);[void][IO.Directory]::CreateDirectory($remote)
    $pairPath=Join-Path $remote 'Device.json';[IO.File]::WriteAllText($pairPath,'disposable fixture pair, never credentials')
    $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
    $record=@{owner='S-1-5-21-1-2-3-1001';controller='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'}
    $result=& $first {param($m,$r,$b,$c,$p) Publish-CafeStarterDormantSeedAtRoot $m $r $b $c $p {$true}} $managed $remote $record $candidate $pair
    Eq $result.Status 'DormantSeedPreparedNotActivated' 'Fixture preparation failed'
    $opt=Join-Path $target 'starter-opt-in.lock';[IO.File]::WriteAllBytes($opt,[byte[]]::new(0))
    $before=Snapshot
    Eq (Observe $record {$true}) 'LocalProtectedEvidenceVerifiedNoAuthority' 'Exact local evidence refused'
    Eq (Snapshot) $before 'Observation changed evidence'
    Eq (Observe $record {$false}) 'NoAuthority' 'Lost route accepted'
    Eq (Observe $record {$false;$true}) 'NoAuthority' 'Malformed multiple gate outputs accepted'
    Eq (Observe $record {'true'}) 'NoAuthority' 'String truthiness accepted'
    $wrong=$record.Clone();$wrong.owner='S-1-5-21-1-2-3-1002'
    Eq (Observe $wrong {$true}) 'ProtectedEvidenceRefused' 'Foreign owner accepted'
    $wrong=$record.Clone();$wrong.controller='1'*64
    Eq (Observe $wrong {$true}) 'NoAuthority' 'Foreign controller accepted'
    $extra=Join-Path $target 'starter-scoped.v1';[IO.File]::WriteAllText($extra,'inert extra')
    try{Eq (Observe $record {$true}) 'InventoryRefused' 'Scoped root accepted'}finally{[IO.File]::Delete($extra)}
    $hold=[IO.FileStream]::new($opt,'Open','Read','None')
    try{Eq (Observe $record {$true}) 'EvidenceUnavailable' 'Busy lock accepted'}finally{$hold.Dispose()}
    $proof=Join-Path $slot 'runtime-proof.jsonl';$proofBytes=[IO.File]::ReadAllBytes($proof)
    try{$changed=$proofBytes.Clone();$changed[0]=$changed[0] -bxor 1;[IO.File]::WriteAllBytes($proof,$changed);Eq (Observe $record {$true}) 'PublicEvidenceRefused' 'Wrong public proof accepted'}finally{[IO.File]::WriteAllBytes($proof,$proofBytes)}
    $accepted=Join-Path $slot 'starter-accepted.v1';$acceptBytes=[IO.File]::ReadAllBytes($accepted)
    try{[IO.File]::WriteAllBytes($accepted,[byte[]]@(1,2,3));Eq (Observe $record {$true}) 'ProtectedEvidenceRefused' 'Malformed protected receipt accepted'}finally{[IO.File]::WriteAllBytes($accepted,$acceptBytes)}
    Eq (Snapshot) $before 'All observations must preserve original fixture bytes'
    function MarkerCheck {& $module {param($r) Test-CafeDormantRecoveryMarkersAbsent $r} $managed}
    if(-not (MarkerCheck)){throw 'Empty marker set refused'}
    foreach($name in @('github-core-state.v1','github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','github-home-controller-intent.v1','github-home-controller-claim.v1','github-home-controller-helper-migration.v1','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
        $marker=Join-Path $managed $name;[IO.File]::WriteAllBytes($marker,[byte[]]::new(0))
        try{if(MarkerCheck){throw 'Unresolved recovery marker admitted'}}finally{[IO.File]::Delete($marker)}
    }
    if(-not (MarkerCheck)){throw 'Absent markers did not restore observation'}
    # Exercise actual existing-only boot seam on owned disposable paths.
    # Mock only owner/context acquisition; no real task/boot data is present.
    $signIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking -Force
    & $signIn {
        param($root,$owner,$controller)
        function Test-CafeHomeHandoffOwner {return $true}
        function Get-CafeHomeSignInJournalContext {return @{Root=$root;File=(Join-Path $root 'missing-signin.v1')}}
        $lock=Join-Path $root 'github-home-handoff.lock'
        if((Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $owner -AuthenticatedControllerSha256 $controller -ExistingHandoffOnly) -cne 'NotAuthorized' -or [IO.File]::Exists($lock)){throw 'Existing-only accepted non-inspection'}
        if((Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $owner -AuthenticatedControllerSha256 $controller -InspectOnly -ExistingHandoffOnly) -cne 'RecoveryRequired' -or [IO.File]::Exists($lock)){throw 'Missing lock created'}
        [IO.File]::WriteAllBytes($lock,[byte[]]::new(0))
        try{
            $held=[IO.FileStream]::new($lock,'Open','ReadWrite','None')
            try{if((Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $owner -AuthenticatedControllerSha256 $controller -InspectOnly -ExistingHandoffOnly) -cne 'RecoveryRequired'){throw 'Busy existing lock admitted'}}finally{$held.Dispose()}
            if((Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $owner -AuthenticatedControllerSha256 $controller -InspectOnly -ExistingHandoffOnly) -cne 'NoGitHubEnrollment' -or (Get-Item -LiteralPath $lock).Length -ne 0){throw 'Read-only empty fixture boot changed'}
        }finally{[IO.File]::Delete($lock)}
    } $managed $record.owner $record.controller
    $cleanup=$true
    'PASS: exact public artifact and fresh disposable DPAPI canonical local evidence; foreign owner/controller, scoped inventory, busy lock, changed public proof, malformed protected receipt and lost route refused. No authority, no owner data, no Starter execution.'
}finally{
    if($pair){$pair.Dispose()}
    if($cleanup){
        foreach($n in @('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','CafeHomeStartBroker.exe','starter-accepted.v1')){[IO.File]::Delete((Join-Path $slot $n))}
        [IO.Directory]::Delete($slot,$false);[IO.Directory]::Delete((Join-Path $target 'slots'),$false)
        foreach($n in @('starter-first-pending.v1','starter-opt-in.lock')){[IO.File]::Delete((Join-Path $target $n))}
        [IO.Directory]::Delete($target,$false);[IO.Directory]::Delete($managed,$false);[IO.File]::Delete((Join-Path $remote 'Device.json'));[IO.Directory]::Delete($remote,$false);[IO.Directory]::Delete($base,$false)
    }
}
