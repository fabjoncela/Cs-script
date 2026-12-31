#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ApprovedSource,[Parameter(Mandatory)][string]$SetupDirectory,[Parameter(Mandatory)][string]$RuntimeDirectory,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$FirstSource,
      [Parameter(Mandatory)][ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$FirstVersion,
      [ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$NextVersion,
      [ValidateSet('Setup','Update','Rollback','EntryMaintenance','BackgroundDecline','BackgroundAccept','BackgroundRollback','BackgroundRecoveryRestore','StatusAcceptance','RepairHandoff')][string]$Scenario='Setup',[string]$NextSource,[string]$NextSetupDirectory,[string]$NextRuntimeDirectory,[switch]$Published,
      [string]$MaintenanceSource,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$OldSetupSha256,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$NewSetupSha256,
      [string]$CompanionDirectory,[string]$CompanionSourceCheckout,[ValidatePattern('\A[a-f0-9]{40}\z')][string]$CompanionSource,[ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$CompanionVersion,
      [ValidatePattern('\A[a-f0-9]{64}\z')][string]$CompanionSha256,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$CompanionProofSha256,
      [string]$RepairDirectory,[string]$RestoreDirectory,[ValidatePattern('\A[a-f0-9]{40}\z')][string]$RepairSource,
      [ValidatePattern('\A[a-f0-9]{64}\z')][string]$RepairSha256,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$RepairProofSha256,
      [ValidatePattern('\A[a-f0-9]{64}\z')][string]$RestoreSha256,[ValidatePattern('\A[a-f0-9]{64}\z')][string]$RestoreProofSha256,[switch]$IndependentStartupReview,[switch]$MatchedStartupReview,[switch]$DiagnosticStagesReview,[switch]$RequireFreshBackend,[switch]$CombinedFunctionalReview,[switch]$Post370ComparisonReview,[switch]$SplashComparisonReview,[switch]$ManagedSplashComparisonReview,[switch]$Manual282Review,[switch]$Manual284Review,[switch]$Published291Review,[switch]$Entry273Review,[switch]$Repair273Review)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$background=$Scenario -cin @('BackgroundDecline','BackgroundAccept','BackgroundRollback','BackgroundRecoveryRestore')
$statusAcceptance=$Scenario -ceq 'StatusAcceptance'
$repairHandoff=$Scenario -ceq 'RepairHandoff'
$workflow=if($Published291Review){'fabjoncela/Cs-script/.github/workflows/cafe-core-published-291-acceptance.yml@refs/heads/main'}elseif($Repair273Review){'fabjoncela/Cs-script/.github/workflows/cafe-core-repair-273-handoff-smoke.yml@refs/heads/main'}elseif($Entry273Review){'fabjoncela/Cs-script/.github/workflows/cafe-core-entry-maintenance-273-review.yml@refs/heads/main'}elseif($IndependentStartupReview){'fabjoncela/Cs-script/.github/workflows/cafe-core-independent-startup-review.yml@refs/heads/main'}elseif($repairHandoff){if($FirstVersion -ceq '2026.12.24.5'){'fabjoncela/Cs-script/.github/workflows/cafe-core-repair5-handoff-smoke.yml@refs/heads/main'}else{'fabjoncela/Cs-script/.github/workflows/cafe-core-repair-handoff-smoke.yml@refs/heads/main'}}elseif($statusAcceptance){'fabjoncela/Cs-script/.github/workflows/cafe-control-center-status-acceptance.yml@refs/heads/main'}elseif($background){'fabjoncela/Cs-script/.github/workflows/cafe-core-background-offer-acceptance.yml@refs/heads/main'}elseif($Scenario -ceq 'EntryMaintenance'){'fabjoncela/Cs-script/.github/workflows/cafe-core-entry-maintenance-acceptance.yml@refs/heads/main'}else{'fabjoncela/Cs-script/.github/workflows/cafe-core-routine-pilot.yml@refs/heads/main'}
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_WORKFLOW_REF -cne $workflow -or
   $env:CAFE_HOSTED_TEST_INSTALL_APPROVED -cne 'true'){
    throw 'This test is restricted to the reviewed, disposable hosted Windows job.'
}
if($Published291Review -and ($Manual282Review -or $Manual284Review -or $Entry273Review -or $Repair273Review -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or $SplashComparisonReview -or $ManagedSplashComparisonReview -or $RequireFreshBackend -or
   $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:CORE_MANUAL_REVIEW -cne 'published291' -or
   $Scenario -cnotin @('Update','Rollback') -or -not $Published -or
   $FirstVersion -cne '2026.12.28.4' -or $FirstSource -cne 'b06dada5f4ddfb99d2c0775122f2371801d10ba8' -or
   $NextVersion -cne '2026.12.29.1' -or $NextSource -cne '1e6552b007500252e623d8bafd2402e7745ea643')){throw 'Wrong exact published Core 29.1 acceptance inputs.'}
if($Repair273Review -and ($env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   -not $Published -or $Scenario -cne 'RepairHandoff' -or $Entry273Review -or $Manual282Review -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $RequireFreshBackend -or $CombinedFunctionalReview -or $Post370ComparisonReview -or
   $FirstVersion -cne '2026.12.26.10' -or $FirstSource -cne 'd02cce218c6dd93d3a8d885b1a891c10ec77b261' -or
   $RepairSource -cne 'a1c1e4e56539af55f92d3adf8cf2d95a1efbf3df' -or -not $RepairDirectory -or -not $RestoreDirectory -or
   $RepairSha256 -cne 'db057c218276123f483594cdc5d33bab004ddbcad4977b30b6ff079e540432d8' -or $RepairProofSha256 -cne '4f141cf9f8ec3c5e7cde811e434628991844bed3ea54776cb23ef68ef29ca1fb' -or
   $RestoreSha256 -cne '5bf083e827d0aaae1fcb06d161c8b052b096219f1269ee82d69337b88be3a98d' -or $RestoreProofSha256 -cne '304bef92b0a3f6d2025c28f78c30ff4f8f5a872f517ac04dd3dd28f6f0fae6fa')){throw 'Wrong exact Core 27.3 repair handoff reviewer.'}
if($Entry273Review -and ($env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   $Scenario -cne 'EntryMaintenance' -or -not $Published -or $Manual282Review -or $RequireFreshBackend -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or
   $FirstVersion -cne '2026.12.26.10' -or $FirstSource -cne 'd02cce218c6dd93d3a8d885b1a891c10ec77b261' -or $NextVersion -cne '2026.12.27.3' -or $NextSource -cne '0b714a60df57955614bf17aba59e5b1bd0802832' -or
   $OldSetupSha256 -cne '2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05' -or $NewSetupSha256 -cne '2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154')){throw 'Wrong exact Core 27.3 entry-maintenance reviewer.'}
# The ordinary routine and exact published 29.1 Rollback jobs derive their outcome contract from
# the actual independently attested prior setup. All named reviews retain
# their exact existing admission and historical receipt requirements.
$routineRollback=$Scenario -ceq 'Rollback' -and -not $Manual282Review -and -not $Manual284Review -and -not $SplashComparisonReview -and -not $IndependentStartupReview -and -not $MatchedStartupReview -and -not $DiagnosticStagesReview -and -not $CombinedFunctionalReview -and -not $Post370ComparisonReview -and -not $Entry273Review -and -not $Repair273Review -and -not $RequireFreshBackend
if($routineRollback -and (-not $Published -or (-not $Published291Review -and $env:CORE_MANUAL_REVIEW -cne 'false') -or $env:GITHUB_RUN_ATTEMPT -cne '1')){throw 'Wrong exact routine Rollback route.'}
$priorReceiptMode='';$priorEntrySha256='';$priorAssetPins=@{}
if($RequireFreshBackend -and -not $DiagnosticStagesReview){throw 'Fresh Backend comparison requires exact diagnostic Setup review.'}
if($CombinedFunctionalReview -and (-not $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $Scenario -cnotin @('Update','Rollback') -or -not $Published -or $FirstVersion -cne '2026.12.24.8' -or $FirstSource -cne '8a22583c9fc90ba2295300de1d1a23c18636175c' -or $NextVersion -cne '2026.12.25.3' -or $NextSource -cne 'e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea')){throw 'Wrong exact combined Core functional reviewer.'}
if($MatchedStartupReview -and (-not $IndependentStartupReview -or $Scenario -cne 'Update')){throw 'Matched startup must use exact independent Update review.'}
$lazyToolsReview=$FirstVersion -ceq '2026.12.26.3' -and $FirstSource -ceq '8c127422582ccfcbebfbd13122978ac5445adf22'
$lazySettingsReview=$FirstVersion -ceq '2026.12.26.4' -and $FirstSource -ceq 'f5965f5388204b7ad6e7909cc6d5fa71f897e79b'
if($Manual282Review -and ($SplashComparisonReview -or $Manual284Review -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:CORE_MANUAL_REVIEW -cne 'true' -or $RequireFreshBackend -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or
   $Scenario -cnotin @('Setup','Update','Rollback') -or
   ($Scenario -ceq 'Setup' -and ($Published -or $FirstVersion -cne '2026.12.28.2' -or $FirstSource -cne 'b32b7c1bc2d9e2c480c648de003afd355829b31d')) -or
   ($Scenario -cne 'Setup' -and (-not $Published -or $FirstVersion -cne '2026.12.27.3' -or $FirstSource -cne '0b714a60df57955614bf17aba59e5b1bd0802832' -or $NextVersion -cne '2026.12.28.2' -or $NextSource -cne 'b32b7c1bc2d9e2c480c648de003afd355829b31d')))){
    throw 'Wrong exact manual Core 28.2 review inputs.'
}
if($Manual284Review -and ($SplashComparisonReview -or $Manual282Review -or $Entry273Review -or $Repair273Review -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:CORE_MANUAL_REVIEW -cne 'true' -or $RequireFreshBackend -or $IndependentStartupReview -or $MatchedStartupReview -or $DiagnosticStagesReview -or $CombinedFunctionalReview -or $Post370ComparisonReview -or
   $Scenario -cnotin @('Setup','Update','Rollback') -or
   ($Scenario -ceq 'Setup' -and ($Published -or $FirstVersion -cne '2026.12.28.4' -or $FirstSource -cne 'b06dada5f4ddfb99d2c0775122f2371801d10ba8')) -or
   ($Scenario -cne 'Setup' -and (-not $Published -or $FirstVersion -cne '2026.12.28.2' -or $FirstSource -cne 'b32b7c1bc2d9e2c480c648de003afd355829b31d' -or $NextVersion -cne '2026.12.28.4' -or $NextSource -cne 'b06dada5f4ddfb99d2c0775122f2371801d10ba8')))){
    throw 'Wrong exact manual Core 28.4 review inputs.'
}
if(($lazyToolsReview -or ($lazySettingsReview -and -not $Manual282Review)) -and (-not $IndependentStartupReview -or -not $DiagnosticStagesReview -or -not $Post370ComparisonReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Scenario -cne 'Setup' -or $Published -or -not $RequireFreshBackend -or $env:GITHUB_ACTOR -cne 'fabjoncela')){throw 'Wrong exact lazy tab comparison reviewer.'}
$splashCandidateSource='75374d24dc44967bd4273fb01dd5d3f04715636a' # Exact merged splash candidate source.
$inlineSplashSource='b06dada5f4ddfb99d2c0775122f2371801d10ba8' # Independently verified Core28.4 retained build.
if($ManagedSplashComparisonReview -and (-not $SplashComparisonReview -or -not $Post370ComparisonReview -or -not $IndependentStartupReview -or -not $DiagnosticStagesReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Manual282Review -or $Manual284Review -or $Entry273Review -or $Repair273Review -or
   $Scenario -cne 'Setup' -or
   -not (($Published -and $FirstVersion -ceq '2026.12.28.4' -and $FirstSource -ceq 'b06dada5f4ddfb99d2c0775122f2371801d10ba8') -or
         (-not $Published -and $FirstVersion -ceq '2026.12.29.1' -and $FirstSource -ceq '1e6552b007500252e623d8bafd2402e7745ea643')) -or -not $RequireFreshBackend -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:CORE_VERSION -cne '2026.12.29.1' -or $env:CORE_SOURCE -cne '1e6552b007500252e623d8bafd2402e7745ea643' -or $env:CORE_BUILD_RUN -cne '52410265135')){throw 'Wrong exact Core 29.1 managed splash comparison reviewer.'}
if($SplashComparisonReview -and -not $ManagedSplashComparisonReview -and ($splashCandidateSource -cnotmatch '\A[a-f0-9]{40}\z' -or -not $Post370ComparisonReview -or -not $IndependentStartupReview -or -not $DiagnosticStagesReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Manual282Review -or $Manual284Review -or $Entry273Review -or $Repair273Review -or
   -not $RequireFreshBackend -or $Scenario -cne 'Setup' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   -not (($Published -and $FirstVersion -ceq '2026.12.28.2' -and $FirstSource -ceq 'b32b7c1bc2d9e2c480c648de003afd355829b31d') -or
         (-not $Published -and $FirstVersion -ceq '2026.12.28.3' -and $FirstSource -ceq $splashCandidateSource) -or
         (-not $Published -and $FirstVersion -ceq '2026.12.28.4' -and $inlineSplashSource -cmatch '\A[a-f0-9]{40}\z' -and $FirstSource -ceq $inlineSplashSource)))){throw 'Wrong exact Core splash comparison reviewer.'}
if($Post370ComparisonReview -and -not $SplashComparisonReview -and (-not $IndependentStartupReview -or -not $DiagnosticStagesReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Scenario -cne 'Setup' -or -not $RequireFreshBackend -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or
       -not (($Published -and $FirstVersion -ceq '2026.12.25.3' -and $FirstSource -ceq 'e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea') -or
             (-not $Published -and (($FirstVersion -ceq '2026.12.26.1' -and $FirstSource -ceq '2a20e9f41fdb992a6cea383fd09bf736663f08a9') -or $lazyToolsReview -or $lazySettingsReview))))){throw 'Wrong exact Post370 comparison reviewer.'}
$compileLayoutReview=$FirstVersion -ceq '2026.12.26.2' -and $FirstSource -ceq 'c097715a23a9bccab2628000fdd68d9982bd74cf'
if($compileLayoutReview -and (-not $IndependentStartupReview -or -not $DiagnosticStagesReview -or $Post370ComparisonReview -or $MatchedStartupReview -or $CombinedFunctionalReview -or $Scenario -cne 'Setup' -or $Published -or -not $RequireFreshBackend -or $env:GITHUB_ACTOR -cne 'fabjoncela')){throw 'Wrong exact compile/layout diagnostic Setup reviewer.'}
if($DiagnosticStagesReview -and -not $Post370ComparisonReview -and -not $compileLayoutReview -and (-not $IndependentStartupReview -or $MatchedStartupReview -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $Scenario -cne 'Setup' -or $Published -or -not (($FirstVersion -ceq '2026.12.25.2' -and $FirstSource -ceq 'f895bb77a3779f3283b8db49dcd044bd4a76672d') -or ($FirstVersion -ceq '2026.12.25.3' -and $FirstSource -ceq 'e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea')))){throw 'Wrong exact diagnostic-stage Setup reviewer.'}
if($IndependentStartupReview -and -not $DiagnosticStagesReview -and -not $CombinedFunctionalReview -and ($env:GITHUB_ACTOR -cne 'fabjoncela' -or $Scenario -cnotin @('Setup','Update','Rollback') -or
    ($Scenario -ceq 'Setup' -and ($Published -or $FirstVersion -cne '2026.12.25.1' -or $FirstSource -cne '2073358624a6a95c0b1f8de0da93d0ad3519f7ec')) -or
    ($Scenario -cne 'Setup' -and (-not $Published -or $FirstVersion -cne '2026.12.24.8' -or $FirstSource -cne '8a22583c9fc90ba2295300de1d1a23c18636175c' -or $NextVersion -cne '2026.12.25.1' -or $NextSource -cne '2073358624a6a95c0b1f8de0da93d0ad3519f7ec')))){
    throw 'Wrong independently reviewed Core startup candidate.'
}
if($background -and (-not $Published -or $FirstVersion -cne '2026.12.24.6' -or $NextVersion -cne '2026.12.24.8' -or
   $NextSource -cnotmatch '\A[a-f0-9]{40}\z' -or $NextSource -ceq $FirstSource -or -not $NextSetupDirectory -or -not $NextRuntimeDirectory -or -not $MaintenanceSource -or -not $OldSetupSha256 -or -not $NewSetupSha256)){
    throw 'Expected exact independently approved background acceptance inputs.'
}
if($statusAcceptance -and (-not $Published -or $FirstVersion -cne '2026.12.24.6' -or $FirstSource -cne 'd0f715540e22993ba20dcfc0cc760745d97ca7f1' -or
   -not $CompanionVersion -or [version]$CompanionVersion -le [version]'2026.12.24.18' -or -not $CompanionSource -or $CompanionSource -ceq $FirstSource -or
   -not $CompanionDirectory -or -not $CompanionSourceCheckout -or -not $CompanionSha256 -or -not $CompanionProofSha256)){
    throw 'Expected exact approved companion status acceptance inputs.'
}
if($repairHandoff -and -not $Repair273Review -and (-not $Published -or -not (($FirstVersion -ceq '2026.12.24.6' -and $FirstSource -ceq 'd0f715540e22993ba20dcfc0cc760745d97ca7f1') -or ($FirstVersion -ceq '2026.12.24.5' -and $FirstSource -ceq '9d8281df616ec13e469eecd5aeff0606e859205e')) -or -not $RepairSource -or -not $RepairDirectory -or -not $RestoreDirectory -or -not $RepairSha256 -or -not $RepairProofSha256 -or -not $RestoreSha256 -or -not $RestoreProofSha256)){
    throw 'Expected exact approved repair handoff acceptance inputs.'
}
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$p=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $p.SessionId -eq 0 -or
       -not ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        throw 'Hosted runner lacks an interactive supervisor for standard-user execution.'
    }
}finally{$p.Dispose();$id.Dispose()}
$sha=$FirstSource
$source=(Resolve-Path -LiteralPath $ApprovedSource).ProviderPath
if((git -C $source rev-parse HEAD) -cne $sha -or @(git -C $source status --porcelain).Count -ne 0){throw 'Wrong independently approved bootstrap checkout.'}
$set=(Resolve-Path -LiteralPath $SetupDirectory).ProviderPath
$run=(Resolve-Path -LiteralPath $RuntimeDirectory).ProviderPath
if(@([IO.Directory]::EnumerateFileSystemEntries($set)).Count -ne 2 -or @([IO.Directory]::EnumerateFileSystemEntries($run)).Count -ne 3){
    throw 'Unexpected setup or runtime artifact inventory.'
}
$folder=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)) ('CafeCoreHostedPilot-'+[guid]::NewGuid().ToString('N'))
if([IO.Directory]::Exists($folder)){throw 'Unexpected existing fixture folder.'}
$null=[IO.Directory]::CreateDirectory($folder)
$sourceFiles=@(
    'launcher\managed\CafeManagedGitHubCoreSetup.psm1','launcher\managed\CafeManagedInstallerAttestation.psm1',
    'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1','launcher\managed\CafeManagedGitHubRuntimeAttestation.psm1',
    'launcher\managed\CafeManagedGitHubReleaseLocator.psm1','launcher\managed\CafeManagedShortcut.psm1',
    'home-remote\managed\CafeManagedCore.psm1'
)
$repoTree=Join-Path $folder 'trusted-checkout'
$setup=Join-Path $folder 'setup'
$runtime=Join-Path $folder 'runtime'
$trust=Join-Path $folder 'independent-trust'
foreach($dir in @($repoTree,$setup,$runtime,$trust)){$null=[IO.Directory]::CreateDirectory($dir)}
foreach($file in $sourceFiles){
    $path=Join-Path $repoTree $file
    $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    Copy-Item -LiteralPath (Join-Path $source $file) -Destination $path
}
foreach($file in @('cafe-core-setup.zip','core-setup-proof.jsonl')){Copy-Item -LiteralPath (Join-Path $set $file) -Destination $setup}
foreach($file in @('cafe-core-runtime.manifest.json','cafe-core-runtime.zip','runtime-proof.jsonl')){Copy-Item -LiteralPath (Join-Path $run $file) -Destination $runtime}

if($Scenario -cin @('Update','Rollback') -or $background){
    if($NextSource -cnotmatch '\A[a-f0-9]{40}\z' -or -not $NextVersion -or [version]$NextVersion -le [version]$FirstVersion){
        throw 'Expected exact approved higher Core source.'
    }
    $nextSet=(Resolve-Path -LiteralPath $NextSetupDirectory).ProviderPath
    $nextRun=(Resolve-Path -LiteralPath $NextRuntimeDirectory).ProviderPath
    if(@([IO.Directory]::EnumerateFileSystemEntries($nextSet)).Count -ne 2 -or @([IO.Directory]::EnumerateFileSystemEntries($nextRun)).Count -ne 3){
        throw 'Unexpected next Core artifact inventory.'
    }
    $outSet=Join-Path $folder 'next-setup'
    $outRun=Join-Path $folder 'next-runtime'
    $null=[IO.Directory]::CreateDirectory($outSet)
    $null=[IO.Directory]::CreateDirectory($outRun)
    foreach($file in @('cafe-core-setup.zip','core-setup-proof.jsonl')){Copy-Item -LiteralPath (Join-Path $nextSet $file) -Destination $outSet}
    foreach($file in @('cafe-core-runtime.manifest.json','cafe-core-runtime.zip','runtime-proof.jsonl')){Copy-Item -LiteralPath (Join-Path $nextRun $file) -Destination $outRun}
    $trial=if($background){'Invoke-HostedCoreBackgroundOfferTrial.ps1'}else{'Invoke-HostedCoreUpgradeTrial.ps1'}
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $trial) -Destination $folder
    if($MatchedStartupReview){Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-HostedCoreMatchedStartupTrial.ps1') -Destination $folder}
}

if($Scenario -ceq 'EntryMaintenance' -or $background){
    if(-not $Published -or (-not $background -and -not $Entry273Review -and ($FirstVersion -cne '2026.12.24.5' -or $NextVersion -cne '2026.12.24.6')) -or ($background -and ($FirstVersion -cne '2026.12.24.6' -or $NextVersion -cne '2026.12.24.8')) -or
       $NextSource -cnotmatch '\A[a-f0-9]{40}\z' -or -not $MaintenanceSource -or -not $OldSetupSha256 -or -not $NewSetupSha256){throw 'Expected exact independently approved stable entry maintenance fixture inputs.'}
    $review=(Resolve-Path -LiteralPath $MaintenanceSource).ProviderPath
    if((git -C $review rev-parse HEAD) -cne $env:GITHUB_SHA -or @(git -C $review status --porcelain).Count -ne 0){throw 'Wrong independently reviewed maintenance operator checkout.'}
    $nextSet=(Resolve-Path -LiteralPath $NextSetupDirectory).ProviderPath
    if(@([IO.Directory]::EnumerateFileSystemEntries($nextSet)).Count -ne 2 -or
       (Get-FileHash -LiteralPath (Join-Path $setup 'cafe-core-setup.zip')).Hash.ToLowerInvariant() -cne $OldSetupSha256 -or
       (Get-FileHash -LiteralPath (Join-Path $nextSet 'cafe-core-setup.zip')).Hash.ToLowerInvariant() -cne $NewSetupSha256){throw 'Unexpected independently approved stable-entry setup inventory.'}
    if(-not $background){
        $outSet=Join-Path $folder 'next-setup';$null=[IO.Directory]::CreateDirectory($outSet)
        foreach($file in @('cafe-core-setup.zip','core-setup-proof.jsonl')){Copy-Item -LiteralPath (Join-Path $nextSet $file) -Destination $outSet}
    }
    $maintenance=Join-Path $folder 'trusted-maintenance'
    foreach($file in ($sourceFiles+@('launcher\managed\CafeManagedCoreEntryMaintenance.psm1'))){
        $dest=Join-Path $maintenance $file
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        Copy-Item -LiteralPath (Join-Path $review $file) -Destination $dest
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-HostedCoreEntryMaintenanceTrial.ps1') -Destination $folder
}

if($statusAcceptance){
    $review=(Resolve-Path -LiteralPath $CompanionSourceCheckout).ProviderPath
    if((git -C $review rev-parse HEAD) -cne $CompanionSource -or @(git -C $review status --porcelain).Count -ne 0){throw 'Wrong independently reviewed companion checkout.'}
    $inputDir=(Resolve-Path -LiteralPath $CompanionDirectory).ProviderPath
    if(@([IO.Directory]::EnumerateFileSystemEntries($inputDir)).Count -ne 2){throw 'Unexpected companion input inventory.'}
    $out=Join-Path $folder 'companion';$null=[IO.Directory]::CreateDirectory($out)
    foreach($spec in @(@('CafeControlCenter.ps1',$CompanionSha256,128KB),@('control-center-proof.jsonl',$CompanionProofSha256,4MB))){
        $from=Join-Path $inputDir $spec[0];$f=Get-Item -LiteralPath $from -ErrorAction Stop
        if($f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $f.Length -lt 1 -or $f.Length -gt $spec[2] -or (Get-FileHash -LiteralPath $from).Hash.ToLowerInvariant() -cne $spec[1]){throw 'Exact companion input mismatch.'}
        Copy-Item -LiteralPath $from -Destination (Join-Path $out $spec[0])
    }
    $trusted=Join-Path $folder 'trusted-companion-checkout'
    foreach($file in 'launcher\control-center\CafeControlCenterInstall.psm1','launcher\managed\CafeManagedInstallerAttestation.psm1'){
        $dest=Join-Path $trusted $file;$null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest));Copy-Item -LiteralPath (Join-Path $review $file) -Destination $dest
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-HostedCoreCompanionStatusTrial.ps1') -Destination $folder
}

if($Repair273Review){
    foreach($item in @(
        @{Source=$RepairDirectory;Dir='repair';Name='Repair-Managed-Cafe-2026.12.26.10-to-2026.12.27.3.cmd';Sha=$RepairSha256;Bytes=34706;Proof=$RepairProofSha256;ProofBytes=11476;Dll='7301044d41548e11ee1bc6cea9095306c06791d9bfdec8f380363ce05d16639c'},
        @{Source=$RestoreDirectory;Dir='restore';Name='Restore-Managed-Cafe-2026.12.26.10-to-2026.12.27.3.cmd';Sha=$RestoreSha256;Bytes=34714;Proof=$RestoreProofSha256;ProofBytes=11531;Dll='19954d2f973a373a014e35c2ffd3c7fe31db808587468a9fe3302504cfac21f1'})){
        $inputDir=(Resolve-Path -LiteralPath $item.Source).ProviderPath
        if(@([IO.Directory]::EnumerateFileSystemEntries($inputDir)).Count -ne 3){throw 'Unexpected exact Core 27.3 repair handoff input inventory.'}
        $out=Join-Path $folder $item.Dir;$null=[IO.Directory]::CreateDirectory($out)
        foreach($spec in @(@($item.Name,$item.Sha,$item.Bytes),@('repair-companion-proof.jsonl',$item.Proof,$item.ProofBytes),@('CafeCoreRepairPathFence27_3.dll',$item.Dll,9216))){
            $from=Join-Path $inputDir $spec[0];$file=Get-Item -LiteralPath $from
            if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -ne $spec[2] -or (Get-FileHash -LiteralPath $from).Hash.ToLowerInvariant() -cne $spec[1]){throw 'Exact Core 27.3 repair handoff input mismatch.'}
            $dest=Join-Path $out $spec[0];Copy-Item -LiteralPath $from -Destination $dest
            if((Get-FileHash -LiteralPath $dest).Hash.ToLowerInvariant() -cne $spec[1]){throw 'Exact staged Core 27.3 repair input changed.'}
        }
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-HostedCoreRepair273HandoffTrial.ps1') -Destination $folder
}elseif($repairHandoff){
    foreach($item in @(@{Source=$RepairDirectory;Dir='repair';Name=('Repair-Managed-Cafe-'+$FirstVersion+'-to-2026.12.24.8.cmd');Sha=$RepairSha256;Proof=$RepairProofSha256},@{Source=$RestoreDirectory;Dir='restore';Name=('Restore-Managed-Cafe-'+$FirstVersion+'-to-2026.12.24.8.cmd');Sha=$RestoreSha256;Proof=$RestoreProofSha256})){
        $inputDir=(Resolve-Path -LiteralPath $item.Source).ProviderPath
        if(@([IO.Directory]::EnumerateFileSystemEntries($inputDir)).Count -ne 2){throw 'Unexpected repair handoff input inventory.'}
        $out=Join-Path $folder $item.Dir;$null=[IO.Directory]::CreateDirectory($out)
        foreach($spec in @(@($item.Name,$item.Sha,128KB),@('repair-companion-proof.jsonl',$item.Proof,4MB))){
            $from=Join-Path $inputDir $spec[0];$file=Get-Item -LiteralPath $from
            if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -lt 1 -or $file.Length -gt $spec[2] -or (Get-FileHash -LiteralPath $from).Hash.ToLowerInvariant() -cne $spec[1]){throw 'Exact repair handoff input mismatch.'}
            Copy-Item -LiteralPath $from -Destination (Join-Path $out $spec[0])
        }
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-HostedCoreRepairHandoffTrial.ps1') -Destination $folder
}
$known=@{
    'gh.exe'=@('0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab',42445624);
    'trusted-root.jsonl'=@('5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940',39441)
}
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($file in $known.Keys){
    $url='https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/'+$file
    $dst=Join-Path $trust $file
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $known[$file][1] --output $dst $url
    if($LASTEXITCODE -or ([IO.FileInfo]::new($dst)).Length -ne $known[$file][1] -or
       (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToLowerInvariant() -cne $known[$file][0]){
        throw 'Independent GitHub verifier/root pins did not match.'
    }
}
if($DiagnosticStagesReview){Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-HostedCoreMatchedStartupTrial.ps1') -Destination $folder}
# Parse verified member bytes, not version order or a child's reported mode.
# This pure classifier never imports or runs the member being classified.
function Get-HostedCorePriorRollbackMode([byte[]]$Bytes){
    if(-not $Bytes -or $Bytes.Length -gt 256KB){throw 'Prior rollback member size differs.'}
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($Bytes)
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Prior rollback member did not parse.'}
    $launcher=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-CoreLauncherChild'},$true))
    $selection=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-CoreDesktopSelection'},$true))
    if($launcher.Count -ne 1 -or $selection.Count -ne 1){throw 'Unknown prior rollback function inventory.'}
    $parameters=@($launcher[0].Parameters)
    if(($parameters.Count -notin @(4,5)) -or ($parameters[0..3].Name.VariablePath.UserPath -join ',') -cne 'Slot,WindowLock,Manual,Background'){throw 'Unknown prior rollback signature.'}
    $launchWords=@($launcher[0].FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true)|ForEach-Object Value)
    $selectWords=@($selection[0].FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true)|ForEach-Object Value)
    if($parameters.Count -eq 5 -and $parameters[4].Name.VariablePath.UserPath -ceq 'DispatchOutcome' -and $parameters[4].StaticType -eq [System.Management.Automation.PSReference] -and
       $launchWords -ccontains 'Dispatched' -and $launchWords -ccontains 'KnownPreDispatchFailure' -and $selectWords -ccontains 'KnownPreDispatchFailure' -and $selectWords -ccontains 'PreviousKeptNoReopen'){
        return 'DispatchRetainV1'
    }
    if($parameters.Count -eq 4 -and $launchWords -cnotcontains 'Dispatched' -and $launchWords -cnotcontains 'KnownPreDispatchFailure' -and $selectWords -cnotcontains 'KnownPreDispatchFailure' -and $selectWords -cnotcontains 'PreviousKeptNoReopen' -and $selectWords -ccontains 'PreviousKept'){
        return 'LegacyReopenV1'
    }
    throw 'Unknown prior rollback contract.'
}
function Get-HostedCoreManagedSplashEvidence([string[]]$Safe,[string]$Version,[bool]$Published){
    if(($Published -and $Version -cne '2026.12.28.4') -or (-not $Published -and $Version -cne '2026.12.29.1')){throw 'Wrong managed FC evidence role'}
    $observed=@($Safe|Where-Object {$_ -cmatch '^PHASE: native FC '})
    if($observed.Count -ne 3){throw 'Missing exact managed FC native observations'}
    $count=0
    foreach($i in 1,2,3){
        $regex='^PHASE: native FC '+[regex]::Escape($Version)+' run '+$i+' (ObservedBeforeMain|NotObserved|Unavailable) ms (-?[0-9]{1,5}) main (Ownerless|Owned|Unavailable)$'
        $rows=@($observed|Where-Object {$_ -cmatch $regex})
        if($rows.Count -ne 1){throw 'Missing unique exact managed FC native observation'}
        $m=[regex]::Match($rows[0],$regex)
        if($m.Groups[3].Value -cne 'Ownerless'){throw 'Managed FC main window not independently ownerless'}
        $timing='^PHASE: matched '+[regex]::Escape($Version)+' run '+$i+' visible ([0-9]{1,5}) settled [0-9]+ source Backend appPaint -?[0-9]+ appChecks -?[0-9]+$'
        $times=@($Safe|Where-Object {$_ -cmatch $timing})
        if($times.Count -ne 1){throw 'Missing exact managed FC visible timing'}
        $visible=[long]([regex]::Match($times[0],$timing).Groups[1].Value);$ms=[long]$m.Groups[2].Value
        if($m.Groups[1].Value -ceq 'ObservedBeforeMain'){
            if($ms -lt 0 -or $ms -ge $visible){throw 'Invalid pre-main managed FC timing'}
            $count++
        }elseif($ms -ne -1){throw 'Unexpected unobserved managed FC timing'}
    }
    if(-not $Published -and $count -lt 1){throw 'No exact managed FC pre-main native witness'}
    return $observed
}
function Assert-HostedCorePriorRollbackObservation([string]$Mode,[string[]]$Safe,[string]$ExpectedReceipt){
    $dispatchLabel='PASS: dispatched failure retained prior without reopen, distinct invocation reopened exact verified prior without retry.'
    $legacyLabel='PASS: genuine next Core failed its Windows launch and the prior verified UI reopened without retry.'
    $phaseLabel='PHASE: actual dispatched Core failure retained prior and did not reopen'
    $observed=@($Safe|Where-Object {$_ -cin @($dispatchLabel,$legacyLabel)})
    $phaseCount=@($Safe|Where-Object {$_ -ceq $phaseLabel}).Count
    if($Mode -cnotin @('LegacyReopenV1','DispatchRetainV1') -or $observed.Count -ne 1 -or $observed[0] -cne $ExpectedReceipt -or
       ($Mode -ceq 'DispatchRetainV1' -and ($ExpectedReceipt -cne $dispatchLabel -or $phaseCount -ne 1)) -or
       ($Mode -ceq 'LegacyReopenV1' -and ($ExpectedReceipt -cne $legacyLabel -or $phaseCount -ne 0))){throw 'Contradictory or duplicate prior rollback receipt.'}
}
if($routineRollback){
    # Freeze the actual immutable release inputs already checked by workflow
    # acquisition, then verify the staged exact copy independently.
    foreach($leaf in 'cafe-core-setup.zip','core-setup-proof.jsonl'){
        $priorAssetPins[$leaf]=(Get-FileHash -LiteralPath (Join-Path $set $leaf) -Algorithm SHA256).Hash
        if((Get-FileHash -LiteralPath (Join-Path $setup $leaf) -Algorithm SHA256).Hash -cne $priorAssetPins[$leaf]){throw 'Prior rollback setup or proof staging changed.'}
    }
    # Same independently pinned verifier/root and fixed setup identity as the
    # child, without installing. Use only returned held, authenticated bytes.
    $priorModule=Import-Module (Join-Path $PSScriptRoot '..\CafeManagedGitHubCoreSetup.psm1') -PassThru -DisableNameChecking
    try{
        $priorInputs=@{ArchivePath=(Join-Path $setup 'cafe-core-setup.zip');ProofPath=(Join-Path $setup 'core-setup-proof.jsonl');Version=$FirstVersion;ApprovedSourceSha=$FirstSource;
            VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');IndependentVerifierSha256=$known['gh.exe'][0];IndependentRootSha256=$known['trusted-root.jsonl'][0]}
        $priorFiles=& $priorModule {param($i) Get-CafeVerifiedCoreSetupFiles $i} $priorInputs
        $priorMember=$priorFiles['launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1']
        if($priorMember -isnot [byte[]]){throw 'Prior setup did not return exact member bytes.'}
        $priorReceiptMode=Get-HostedCorePriorRollbackMode $priorMember
        $digest=[Security.Cryptography.SHA256]::Create()
        try{$priorEntrySha256=[BitConverter]::ToString($digest.ComputeHash($priorMember)).Replace('-','').ToLowerInvariant()}finally{$digest.Dispose()}
    }finally{Remove-Module $priorModule}
    # Readback of the staged prior archive/proof also binds the supervisor's
    # projection to the immutable release bytes validated by the workflow.
    foreach($leaf in 'cafe-core-setup.zip','core-setup-proof.jsonl'){
        if((Get-FileHash -LiteralPath (Join-Path $set $leaf) -Algorithm SHA256).Hash -cne $priorAssetPins[$leaf] -or (Get-FileHash -LiteralPath (Join-Path $setup $leaf) -Algorithm SHA256).Hash -cne $priorAssetPins[$leaf]){throw 'Prior rollback setup or proof changed during projection.'}
    }
}
$childScript=Join-Path $folder 'Invoke-CafeHostedCoreSetupChild.ps1'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-CafeHostedCoreSetupChild.ps1') -Destination $childScript
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Get-HostedCoreBootstrapDiagnostic.ps1') -Destination $folder

$protectedTasks=@('CafeLauncherHomeRemote','CafeLauncherHomeManagedUpdate')
if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protectedTasks}).Count){throw 'Unexpected Home task in clean hosted VM.'}
function Read-HostedBackgroundObserverPhase([string]$Name){
    # This is the exact newly created disposable hosted Windows profile, not
    # the current runner account. Read only its one fixed test trace.
    if($Name -cnotmatch '\ACafeCoreTest[a-f0-9]{8}\z'){return ''}
    try{
        $local=Join-Path ($env:SystemDrive+'\Users') ($Name+'\AppData\Local')
        for($check=$local;$check;$check=[IO.Path]::GetDirectoryName($check)){
            if(([IO.File]::GetAttributes($check) -band [IO.FileAttributes]::ReparsePoint)){return ''}
        }
        $scratch=@([IO.Directory]::GetDirectories($local,'CafeCoreBackgroundFixture-*')|Where-Object {[IO.Path]::GetFileName($_) -cmatch '\ACafeCoreBackgroundFixture-[a-f0-9]{32}\z'})
        if($scratch.Count -ne 1 -or ([IO.File]::GetAttributes($scratch[0]) -band [IO.FileAttributes]::ReparsePoint)){return ''}
        $trace=Join-Path $scratch[0] 'background-current-window-seen.flag.trace'
        if(([IO.File]::GetAttributes($trace) -band [IO.FileAttributes]::ReparsePoint)){return ''}
        $file=[IO.FileStream]::new($trace,'Open','Read','ReadWrite')
        try{
            if($file.Length -lt 1 -or $file.Length -gt 4096){return ''}
            $reader=[IO.StreamReader]::new($file,[Text.Encoding]::ASCII,$false,1024,$true)
            try{$rows=$reader.ReadToEnd() -split '\r?\n'}finally{$reader.Dispose()}
        }finally{$file.Dispose()}
        $allowed=@('ObserverStart','RootObserved','PendingSeen','OfferClickPosted','ConsentDialogSeen','OwnedErrorDialogSeen','YesPosted','NoPosted','ChildExit43','UnexpectedExit','ClosingRoot','RootClosed','ObserverTimeout','CleanupModalCancel','CleanupRootClose','CleanupUnconfirmed','CleanupExited')
        $last=@($rows|Where-Object {$_ -cin $allowed}|Select-Object -Last 4)
        if($last.Count){return ($last -join ',')}
    }catch{}
    return ''
}
$name='CafeCoreTest'+[guid]::NewGuid().ToString('N').Substring(0,8)
$secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
$child=$null
try{
    $child=New-LocalUser -Name $name -Password $secret -Description 'Disposable GitHub-hosted Internet Cafe pilot'
    $sid=$child.SID.Value
    if($sid -cin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})){
        throw 'Test account unexpectedly belongs to Administrators.'
    }
    if($sid -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){
        Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $child
    }
    $acl=Get-Acl -LiteralPath $folder
    $acl.SetAccessRuleProtection($true,$false)
    foreach($adminSid in @('S-1-5-18','S-1-5-32-544')){
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            ([Security.Principal.SecurityIdentifier]::new($adminSid)),
            [Security.AccessControl.FileSystemRights]::FullControl,'ContainerInherit,ObjectInherit','None','Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $child.SID,[Security.AccessControl.FileSystemRights]::ReadAndExecute,'ContainerInherit,ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $folder -AclObject $acl
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $arg='-NoLogo -NoProfile -NonInteractive -STA -File "'+$childScript+'" -ExpectedSid '+$sid+' -FirstSource '+$FirstSource+' -FirstVersion '+$FirstVersion
    if($Published){$arg+= ' -Published'}
    if($IndependentStartupReview){$arg+= ' -IndependentStartupReview'}
    if($MatchedStartupReview){$arg+= ' -MatchedStartupReview'}
    if($DiagnosticStagesReview){$arg+= ' -DiagnosticStagesReview'}
    if($Post370ComparisonReview){$arg+= ' -Post370ComparisonReview'}
    if($SplashComparisonReview){$arg+= ' -SplashComparisonReview'}
    if($ManagedSplashComparisonReview){$arg+= ' -ManagedSplashComparisonReview'}
    if($CombinedFunctionalReview){$arg+= ' -CombinedFunctionalReview'}
    if($Manual282Review){$arg+= ' -Manual282Review'}
    if($Manual284Review){$arg+= ' -Manual284Review'}
    if($Published291Review){$arg+= ' -Published291Review'}
    if($Entry273Review){$arg+=' -Entry273Review'}
    if($Repair273Review){$arg+=' -Repair273Review'}
    if($routineRollback){$arg+=' -PriorRollbackMode '+$priorReceiptMode+' -PriorEntrySha256 '+$priorEntrySha256}


    if($Scenario -cin @('Update','Rollback') -or $background){$arg+= ' -Scenario '+ $Scenario+' -NextSource '+$NextSource+' -NextVersion '+$NextVersion}
    if($Scenario -ceq 'EntryMaintenance'){$arg+=' -Scenario EntryMaintenance -NextSource '+$NextSource+' -NextVersion '+$NextVersion+' -OldSetupSha256 '+$OldSetupSha256+' -NewSetupSha256 '+$NewSetupSha256}
    if($statusAcceptance){$arg+=' -Scenario StatusAcceptance -CompanionSource '+$CompanionSource+' -CompanionVersion '+$CompanionVersion+' -CompanionSha256 '+$CompanionSha256+' -CompanionProofSha256 '+$CompanionProofSha256}
    if($repairHandoff){$arg+=' -Scenario RepairHandoff -RepairSource '+$RepairSource+' -RepairSha256 '+$RepairSha256+' -RepairProofSha256 '+$RepairProofSha256+' -RestoreSha256 '+$RestoreSha256+' -RestoreProofSha256 '+$RestoreProofSha256}
    if($background){$arg+= ' -OldSetupSha256 '+$OldSetupSha256+' -NewSetupSha256 '+$NewSetupSha256}
    $info=[Diagnostics.ProcessStartInfo]::new($ps,$arg)
    $info.UserName=$name
    $info.Domain=$env:COMPUTERNAME
    $info.Password=$secret
    $info.LoadUserProfile=$true
    $info.WorkingDirectory=$folder
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true
    $info.RedirectStandardError=$true
    # Windows builds the new profile environment for this logon; avoid
    # passing the supervisor's workspace variables or any connector token.
    $worker=[Diagnostics.Process]::Start($info)
    if(-not $worker){throw 'Could not start the standard-user profile.'}
    try{
        $worker.BeginErrorReadLine()
        $safe=[Collections.Generic.List[string]]::new()
        $elapsed=[Diagnostics.Stopwatch]::StartNew()
        $line=$worker.StandardOutput.ReadLineAsync()
        $traceClock=[Diagnostics.Stopwatch]::StartNew();$lastTrace=''
        while($elapsed.Elapsed.TotalSeconds -lt $(if($Repair273Review){960}elseif($Scenario -ceq 'EntryMaintenance' -or $background -or $statusAcceptance -or $repairHandoff -or $MatchedStartupReview -or $DiagnosticStagesReview){720}else{420})){
            if($background -and $traceClock.ElapsedMilliseconds -ge 3000){
                $traceClock.Restart()
                $phase=Read-HostedBackgroundObserverPhase $name
                if($phase -and $phase -cne $lastTrace){Write-Host ('PHASE: background observer '+$phase);$lastTrace=$phase}
            }
            if(-not $line.Wait(250)){
                if($worker.HasExited){break}
                continue
            }
            if($null -eq $line.Result){break}
            if($line.Result -cmatch '^(?:PHASE|PASS|FAIL): [A-Za-z0-9 .,:()_-]{1,130}$'){
                if($safe.Count -ge $(if($Repair273Review){45}else{30})){throw 'Unexpected excess standard-user fixture output.'}
                $safe.Add($line.Result)
                Write-Host $line.Result
            }
            $line=$worker.StandardOutput.ReadLineAsync()
        }
        if(-not $worker.HasExited -and -not $worker.WaitForExit(1000)){throw 'Standard-user setup timed out.'}
        $setupReceipt=if($Published){'PASS: public immutable Core release enrolled, Desktop shortcut created and verified Cafe window opened.'}
            else{'PASS: genuine Core setup, current-user Cafe shortcut and real managed Cafe window.'}
        if($worker.ExitCode -ne 0 -or $safe -cnotcontains $setupReceipt){
            throw 'Standard-user test failed or did not report the required observation.'
        }
        $extraReceipt=if($Scenario -ceq 'Update'){'PASS: genuine newer Core UI launched and confirmed with prior verified version retained.'}
            elseif($Scenario -ceq 'Rollback' -and ($Manual282Review -or $Manual284Review -or $priorReceiptMode -ceq 'DispatchRetainV1')){'PASS: dispatched failure retained prior without reopen, distinct invocation reopened exact verified prior without retry.'}
            elseif($Scenario -ceq 'Rollback'){'PASS: genuine next Core failed its Windows launch and the prior verified UI reopened without retry.'}
            elseif($Scenario -cin @('EntryMaintenance','BackgroundRecoveryRestore')){'PASS: exact attended Core stable entry upgrade and restore opened the existing verified runtime through its real shortcut.'}
            elseif($Scenario -ceq 'BackgroundDecline'){'PASS: real verified background banner No kept the current UI and selection.'}
            elseif($Scenario -ceq 'BackgroundAccept'){'PASS: real verified background banner Yes opened and committed the genuine higher UI.'}
            elseif($Scenario -ceq 'BackgroundRollback'){'PASS: real background banner Yes failed its candidate launch and restored the verified prior UI.'}
            elseif($repairHandoff){'PASS: exact repair No, Yes and Restore preserved the selected Core runtime and existing shortcut.'}
            elseif($statusAcceptance){'PASS: offline retained proof, tampered payload refusal, exact restoration and no Home state creation.'}


            else{$null}
        if($statusAcceptance -and $safe -cnotcontains 'PASS: actual Core 24.6 fast entry, deep retained version, stale refusal and one Core row.'){throw 'Missing required fresh and stale status observation.'}
        if($statusAcceptance -and $safe -cnotcontains 'PASS: actual disposable Core create-only repair callback, foreign conflict, Activity blocked and confirmed, no Home controls.'){throw 'Missing required actual Core repair and Activity observation.'}
        if($IndependentStartupReview -and @($safe|Where-Object {$_ -cmatch ('^PHASE: exact first visible window '+[regex]::Escape($FirstVersion)+' observed in [0-9]{1,5} ms$')}).Count -ne 1){throw 'Missing bounded exact first-window observation'}
        if($DiagnosticStagesReview){
            if($RequireFreshBackend -and @($safe|Where-Object {$_ -cmatch '^PHASE: stages [123] prep [0-9]+ parse [0-9]+ shown [0-9]+ paint [0-9]+ profile [0-9]+ checks [0-9]+ source Backend$'}).Count -ne 3){throw 'Matched diagnostic comparison requires three fresh Backend results.'}
            foreach($i in 1,2,3){
                if(@($safe|Where-Object {$_ -cmatch ('^PHASE: stages '+$i+' entry [0-9]+ proof [0-9]+ gap [0-9]+ preflight [0-9]+ spawn [0-9]+ host [0-9]+ reverify [0-9]+$')}).Count -ne 1 -or
                   @($safe|Where-Object {$_ -cmatch ('^PHASE: stages '+$i+' prep [0-9]+ parse [0-9]+ shown [0-9]+ paint [0-9]+ profile [0-9]+ checks [0-9]+ source (Backend|GitHubMirror|LocalFallback|LocalPending)$')}).Count -ne 1 -or
                   @($safe|Where-Object {$_ -cmatch ('^PHASE: matched '+[regex]::Escape($FirstVersion)+' run '+$i+' visible [0-9]+ settled [0-9]+ source (Backend|Mirror|LocalFallback|LocalPending) appPaint -?[0-9]+ appChecks -?[0-9]+$')}).Count -ne 1){throw 'Missing exact bounded diagnostic stage observation'}
            }
        }
        if($RequireFreshBackend){
            # Existing exact per-trial validators ran above. Export only the
            # nine bounded numeric stage/window lines, tied to this source.
            $observed=@($safe|Where-Object {$_ -cmatch '^PHASE: (stages|matched) '})
            if($observed.Count -ne 9){throw 'Unexpected comparison observation count.'}
            $evidence=[ordered]@{version=$FirstVersion;source=$FirstSource;observations=$observed}
            if($ManagedSplashComparisonReview){$evidence['nativeFcObservations']=@(Get-HostedCoreManagedSplashEvidence ($safe.ToArray()) $FirstVersion ([bool]$Published))}
            $detail=@($safe|Where-Object {$_ -cmatch '^PHASE: compile-layout [123] compile [0-9]{1,6} layout [0-9]{1,6}$'})
            if(($compileLayoutReview -or $lazyToolsReview -or $lazySettingsReview) -and $detail.Count -ne 3){throw 'Exact V2 compile/layout evidence is required.'}
            if($detail.Count){
                if($detail.Count -ne 3){throw 'Missing one or more exact compile/layout details'}
                foreach($i in 1,2,3){if(@($detail|Where-Object {$_ -cmatch ('^PHASE: compile-layout '+$i+' compile [0-9]{1,6} layout [0-9]{1,6}$')}).Count -ne 1){throw 'Duplicate or missing compile/layout detail'}}
                $evidence['compileLayoutObservations']=$detail
            }
            $out=Join-Path $env:RUNNER_TEMP ('same-host-core-stages-'+$FirstVersion+'.json')
            [IO.File]::WriteAllText($out,($evidence|ConvertTo-Json -Compress),[Text.UTF8Encoding]::new($false))
        }
        if($MatchedStartupReview){
            foreach($v in '2026.12.24.8','2026.12.25.1'){
                foreach($i in 1,2,3){
                    if(@($safe|Where-Object {$_ -cmatch ('^PHASE: matched '+[regex]::Escape($v)+' run '+$i+' visible [0-9]+ settled [0-9]+ source (Backend|Mirror|LocalFallback|LocalPending) appPaint -?[0-9]+ appChecks -?[0-9]+$')}).Count -ne 1){throw 'Missing matched startup observation'}
                }
            }
            if(@($safe|Where-Object {$_ -cmatch '^PHASE: matched 2026\.12\.24\.8 run 4 visible [0-9]+ settled [0-9]+ source (Backend|Mirror|LocalFallback|LocalPending) appPaint -?[0-9]+ appChecks -?[0-9]+$'}).Count -ne 1 -or $safe -cnotcontains 'PASS: exact matched verified active slot unavailable and retained baseline reopened without retry.'){throw 'Missing actual matched rollback'}
        }
        if(($Manual282Review -or $Manual284Review -or $priorReceiptMode -ceq 'DispatchRetainV1') -and $Scenario -ceq 'Rollback' -and @($safe|Where-Object {$_ -ceq 'PHASE: actual dispatched Core failure retained prior and did not reopen'}).Count -ne 1){throw 'Missing exact dispatched-failure retention observation.'}
        if($routineRollback){
            Assert-HostedCorePriorRollbackObservation $priorReceiptMode $safe $extraReceipt
            foreach($leaf in 'cafe-core-setup.zip','core-setup-proof.jsonl'){
                if((Get-FileHash -LiteralPath (Join-Path $set $leaf) -Algorithm SHA256).Hash -cne $priorAssetPins[$leaf] -or (Get-FileHash -LiteralPath (Join-Path $setup $leaf) -Algorithm SHA256).Hash -cne $priorAssetPins[$leaf]){throw 'Prior rollback setup or proof changed during trial.'}
            }
        }
        if($Repair273Review){
            foreach($required in @('PASS: exact Core 27.3 repair and restore companion native DLL proofs verified.','PHASE: actual default No left exact entry and receipt unchanged','PHASE: actual repair Yes opened retained verified Core through existing shortcut')){
                if(@($safe|Where-Object {$_ -ceq $required}).Count -ne 1){throw 'Missing exact 27.3 repair proof or attended observation.'}
            }
        }
        if($extraReceipt -and $safe -cnotcontains $extraReceipt){throw 'Missing required genuine two-version observation.'}
        if($background -and $Scenario -cne 'BackgroundRecoveryRestore' -and $safe -cnotcontains 'PASS: exact corrected Core stable entry upgraded while retaining its verified runtime and shortcut.'){throw 'Missing genuine corrected entry recovery observation.'}
    }finally{
        if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(3000)}
        $worker.Dispose()
    }
    if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protectedTasks}).Count){throw 'Core setup unexpectedly created a Home task.'}
}finally{
    if($child){Remove-LocalUser -SID $child.SID}
    $secret.Dispose()
    # Disposable hosted VM owns the scratch files, process profile and ACL.
}
