#Requires -Version 5.1
param([Parameter(Mandatory)][string]$FixtureRoot)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_REF -cne 'refs/heads/codex/home-runtime-disposable-trial'){
    throw 'Run only on the hosted disposable trial branch.'
}
$controllerSource='e1b31205b7c4f3648d8d0b21d524a42f2368a692'
$controllerPin='14bc76aa9f9d8e717f46ae1a5d3572340b8910885d4218e5af939507cc74dd09'
$baselineSource='9f46632a0b61415518f274b73a0b5c134a2ee215'
$candidateSource='14699275c94ab5f3da0546ad7f9bb010a2e743d9'
$controllerPath=Join-Path $FixtureRoot 'controller/CafeManagedUpdateHost.exe'
$controllerProof=Join-Path $FixtureRoot 'controller/controller-proof.jsonl'
function Assert-Hash($Path,$Hash){
    if((Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant() -cne $Hash){throw "Fixture input digest mismatch: $([IO.Path]::GetFileName($Path))"}
}
Assert-Hash $controllerPath $controllerPin
$trusted=Join-Path $FixtureRoot 'trust'
$null=New-Item -ItemType Directory $trusted
$verifier=Join-Path $trusted 'gh.exe'
Copy-Item -LiteralPath (Get-Command gh.exe -CommandType Application).Source -Destination $verifier
$rootPath=Join-Path $trusted 'trusted-root.jsonl'
$lines=& $verifier attestation trusted-root
if($LASTEXITCODE -or -not $lines){throw 'GitHub trusted root unavailable.'}
[IO.File]::WriteAllLines($rootPath,[string[]]$lines,[Text.UTF8Encoding]::new($false))
& $verifier attestation verify $controllerPath --bundle $controllerProof --custom-trusted-root $rootPath --repo fabjoncela/Cs-script --signer-workflow 'fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml' --signer-digest $controllerSource --source-ref 'refs/tags/cafe-github-home-v2026.12.24.17' --source-digest $controllerSource --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com
if($LASTEXITCODE){throw 'Retained .17 controller proof rejected.'}

# Use the exact PowerShell resources from the proof-verified binary.
$closure=Join-Path $FixtureRoot 'controller-resources'
$null=New-Item -ItemType Directory $closure
$image=[Reflection.Assembly]::ReflectionOnlyLoad([IO.File]::ReadAllBytes($controllerPath))
foreach($resource in $image.GetManifestResourceNames()){
    if($resource -ceq 'CafeHomeController.Maintenance.v2'){continue}
    if($resource -cnotmatch '\ACafeHomeController\.([A-Za-z0-9-]+\.ps(?:1|m1))\z'){throw 'Unexpected controller resource name.'}
    $stream=$image.GetManifestResourceStream($resource)
    $out=[IO.FileStream]::new((Join-Path $closure $Matches[1]),'CreateNew','Write','None')
    try{$stream.CopyTo($out)}finally{$out.Dispose();$stream.Dispose()}
}
$baseDir=Join-Path $FixtureRoot 'baseline'
$null=New-Item -ItemType Directory $baseDir
$baseHashes=[ordered]@{
    'cafe-home-runtime.manifest.json'='76788ca46125cc5d40f76208147723311874362a5887ffdb7a57174aed2e311e'
    'cafe-home-runtime.zip'='3da68475aeb26e7378deb367a53d5462b9e3f14368d6820f453691940d15354d'
    'runtime-proof.jsonl'='02c377ee8ec67c74746612948a3a075d581000dd069395de85265782519f60f3'
}
foreach($name in $baseHashes.Keys){
    $path=Join-Path $baseDir $name
    Invoke-WebRequest -Uri "https://github.com/fabjoncela/Cs-script/releases/download/cafe-github-home-v2026.12.24.18/$name" -UseBasicParsing -OutFile $path
    Assert-Hash $path $baseHashes[$name]
}
$candidateDir=Join-Path $FixtureRoot 'candidate'
Assert-Hash (Join-Path $candidateDir 'cafe-home-runtime.manifest.json') $env:CAFE_TRIAL_MANIFEST
Assert-Hash (Join-Path $candidateDir 'cafe-home-runtime.zip') $env:CAFE_TRIAL_ZIP
Assert-Hash (Join-Path $candidateDir 'runtime-proof.jsonl') $env:CAFE_TRIAL_PROOF
$null=Import-Module (Join-Path $closure 'CafeManagedGitHubRuntimeAttestation.psm1') -DisableNameChecking
$trust=@{Family='Home';VerifierPath=$verifier;TrustedRootPath=$rootPath;MinimumVersion='2025.01.01.1';
    IndependentVerifierSha256=(Get-FileHash -LiteralPath $verifier).Hash.ToLowerInvariant();
    IndependentRootSha256=(Get-FileHash -LiteralPath $rootPath).Hash.ToLowerInvariant()}
$slots=Join-Path $FixtureRoot ('CafeGitHubStage-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory $slots
function Open-TrialArtifact($Directory,$Version,$Source){
    $stage=Save-CafeGitHubRuntimePilotSlot @trust -SourceSha $Source -Version $Version -ReleaseDirectory $Directory -ReviewDirectory $slots
    if($stage.Status -cne 'ProofVerifiedSlotNotActivated'){throw 'Genuine Home artifact staging failed.'}
    $m=Get-Content -LiteralPath (Join-Path $stage.Directory 'cafe-home-runtime.manifest.json') -Raw | ConvertFrom-Json
    $slot=@{Family='Home';Status='RetainedProofVerifiedHeld';Version=$Version;SourceSha=$Source}
    $slot.AgentPath=Join-Path $stage.Directory 'HomeRemote.ps1'
    $slot.LauncherPath=Join-Path $stage.Directory 'cafe.bat'
    $slot.Handles=@([IO.File]::OpenRead($slot.AgentPath),[IO.File]::OpenRead($slot.LauncherPath))
    $slot.LauncherSha256=($m.files | Where-Object name -ceq 'cafe.bat').sha256
    foreach($file in $m.files){Assert-Hash (Join-Path $stage.Directory $file.name) $file.sha256}
    $slot|Add-Member ScriptMethod Dispose {} # The outer harness owns the leases across both isolated trials.
    return $slot
}
$old=Open-TrialArtifact $baseDir '2026.12.24.18' $baselineSource
$new=Open-TrialArtifact $candidateDir '2026.12.24.21' $candidateSource
$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($new.AgentPath,[ref]$null,[ref]$parseErrors)
$health=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Confirm-HomeGitHubTrayUpdate'},$true)
if($parseErrors -or -not $health){throw 'Exact candidate trial health function missing.'}
$healthScript=Join-Path $FixtureRoot 'fixture-health.ps1'
$fixtureExecution=@'
param($Boot,$Fixture)
function Write-HomeGitHubTrayTrialDiagnostic($Managed,$Step,$Code,$Failure){}
function Test-HomeGitHubAgentDispatch($Managed,[switch]$VerifyRelease){[bool]$VerifyRelease}
function Test-HomeAgentCS2Session {$false}
function Read-HomeConfig {@{Origin='test-only';Token='test-only'}}
function Call-Home($Origin,$Token,$Route,$Payload){
    if($Origin -cne 'test-only' -or $Token -cne 'test-only' -or $Route -cne '/device/v2/poll' -or
       $Payload.ready -ne $false -or @($Payload.allowed).Count){throw 'Unsafe simulated poll.'}
    $Fixture.Polls++
    @{job=$null}
}
Confirm-HomeGitHubTrayUpdate @{GitHubStartupOnly=$true;GitHubBoot=$Boot;Version=$Boot.Slot.Version} $null
'@
$header='param($Boot,$Fixture)'
[IO.File]::WriteAllText($healthScript,$fixtureExecution.Replace($header,($header+[Environment]::NewLine+$health.Extent.Text)))
$controller=Import-Module (Join-Path $closure 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
$stateModule=Import-Module (Join-Path $closure 'CafeManagedGitHubHomeUpdateState.psm1') -PassThru -DisableNameChecking
try{
    & $controller {
        param($fixtureRoot,$old,$new,$pin,$trust,$healthScript,$stateModule)
        $script:TrialFixture=@{Candidate=$new;Health=$healthScript;Calls=[Collections.Generic.List[string]]::new();Polls=0}
        function script:Test-CafeManagedCS2Idle {$true}
        function script:Test-CafeGitHubHomeDesktopFree {$true}
        function script:Save-CafeGitHubHomeUpdateCandidate {
            param($CurrentVersion,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256)
            if([version]$CurrentVersion -ge [version]$script:TrialFixture.Candidate.Version){return 'UpToDate'}
            return $script:TrialFixture.Candidate
        }
        function script:Invoke-CafeGitHubHomeTrayFromVerifiedBoot($Boot){
            $script:TrialFixture.Calls.Add($Boot.Slot.Version)
            if($Boot.UpdateTrial -and -not (& $script:TrialFixture.Health $Boot $script:TrialFixture)){
                return 'VerifiedTrayTrialFailed'
            }
            return 'VerifiedTrayClosed'
        }
        foreach($slot in @($old,$new)){
            $tray=Read-CafeVerifiedGitHubHomeTray $slot ([IO.Path]::GetDirectoryName($slot.AgentPath))
            if($tray -is [string] -or -not $tray.SupportsUpdateTrial){throw 'Existing controller rejected held V1 tray/trial.'}
            $null=[scriptblock]::Create((Read-CafeGitHubHomeDesktopPayload $slot))
        }
        $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        foreach($case in @('success','rollback')){
            $root=Join-Path $fixtureRoot ($case+'/Managed')
            $remote=Join-Path $fixtureRoot ($case+'/HomeRemote')
            $null=[IO.Directory]::CreateDirectory($root)
            $null=[IO.Directory]::CreateDirectory($remote)
            [IO.File]::WriteAllText((Join-Path $remote 'Device.json'),'{"fixture":true}')
            $routeFile=Join-Path $root 'synthetic-route.txt'
            [IO.File]::WriteAllText($routeFile,'test-only exact route')
            $lock=[IO.FileStream]::new((Join-Path $root 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
            $pair=Get-CafeControllerPairDigest @{Root=$root}
            $route=(Get-FileHash -LiteralPath $routeFile).Hash
            try{
                $record=@{owner=$owner;controller=$pin;version=$old.Version;source=$old.SourceSha;
                    verifierPath=$trust.VerifierPath;rootPath=$trust.TrustedRootPath;
                    verifier=$trust.IndependentVerifierSha256;root=$trust.IndependentRootSha256}
                $stateArgs=@{Root=$root;Lock=$lock;Enrollment=$record}
                $state=& $stateModule {param($p) Update-CafeGitHubHomeSelection @p -Operation Read} $stateArgs
                $boot=[pscustomobject]@{Slot=$old;HandoffLock=$lock;Record=$record;UpdateState=$state;UpdateTrial=$null;
                    StillOwnsRoute=({(Get-FileHash -LiteralPath $routeFile).Hash -ceq $route}.GetNewClosure())}
                $script:TrialFixture.Calls.Clear()
                $script:TrialFixture.Polls=0
                if($case -ceq 'rollback'){
                    $intent=New-CafeLocalRollbackTrialApproval $boot $new $pair ([DateTime]::UtcNow.Ticks)
                    $receipt=Join-Path $root 'github-home-local-rollback-trial.v1'
                    Publish-CafeControllerRebindFile $receipt (Protect-CafeLocalRollbackTrial $root $intent)
                }
                $result=Invoke-CafeGitHubHomeUpdateAtSignIn $boot
                $actual=& $stateModule {param($p) Update-CafeGitHubHomeSelection @p -Operation Read} $stateArgs
                if($result -cne 'VerifiedTrayClosed' -or $script:TrialFixture.Polls -ne 1 -or
                   $actual.Pending -or $actual.High -cne $new.Version -or
                   (Get-CafeControllerPairDigest @{Root=$root}) -cne $pair -or -not (& $boot.StillOwnsRoute)){
                    throw "Incorrect $case transaction or fixture identity."
                }
                if($case -ceq 'success'){
                    if($actual.Active -cne $new.Version -or $actual.Source -cne $new.SourceSha -or
                       ($script:TrialFixture.Calls -join ',') -cne $new.Version){throw 'Candidate was not confirmed.'}
                }else{
                    if($actual.Active -cne $old.Version -or $actual.Source -cne $old.SourceSha -or
                       ($script:TrialFixture.Calls -join ',') -cne ($new.Version+','+$old.Version) -or
                       [IO.File]::Exists($receipt) -or -not [IO.File]::Exists((Join-Path $root ('github-home-local-rollback-used-'+$intent.id+'.v1')))){
                        throw 'Old selection was not restored after the one-use rollback trial.'
                    }
                }
                "PASS $case. Active $($actual.Active) from $($actual.Source), high-water $($actual.High). Synthetic pair and route unchanged."
            }finally{$lock.Dispose()}
        }
    } $FixtureRoot $old $new $controllerPin $trust $healthScript $stateModule
}finally{foreach($handle in @($old.Handles)+@($new.Handles)){$handle.Dispose()}}
Assert-Hash $controllerPath $controllerPin
"PASS retained .17 controller resources, SHA-256 $controllerPin, with attested $($new.Version). The native EXE and task were not invoked."
