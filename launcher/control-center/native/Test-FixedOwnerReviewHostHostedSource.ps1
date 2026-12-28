#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
foreach($name in @('Test-FixedOwnerReviewHost.ps1','Prepare-FixedOwnerReviewHostHostedFixture.ps1','Invoke-FixedOwnerReviewHostHostedFixture.ps1')){
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $name),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw ('Invalid fixed-host fixture source: '+$name)}
}
$workflow=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '../../../.github/workflows/cafe-control-center-native-fixed-host-acceptance.yml'))
if($workflow -notmatch "github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main' && inputs.confirmation == 'FIXED-HOST-JOURNAL-ONLY'" -or
   $workflow -match '(?m)^\s*(contents|actions|id-token|attestations): write' -or $workflow -match '(?m)^\s*(push|schedule|pull_request):' -or
   $workflow -notmatch 'cafe-center-fixed-native-host-test-only-' -or $workflow -match 'cafe-control-center-independent-acceptance-'){
    throw 'Fixed-host manual test-only scope not preserved.'
}
$prep=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Prepare-FixedOwnerReviewHostHostedFixture.ps1'))
$supervisor=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Invoke-FixedOwnerReviewHostHostedFixture.ps1'))
foreach($source in @($prep,$supervisor)){
    if(-not $source.Contains("RUNNER_ENVIRONMENT -cne 'github-hosted'") -or -not $source.Contains("GITHUB_EVENT_NAME -cne 'workflow_dispatch'") -or
       -not $source.Contains('DISPOSABLE-ONLY-NO-ACTIVATION') -or -not $source.Contains('FIXED-HOST-JOURNAL-ONLY')){throw 'Fixed-host guarded route missing.'}
}
foreach($pin in @('51674327369','17804750647','d908da6dbeb9c962c2d1527775086029d020bd01','71c03ec84d9656a28a49136f4578d6bcc6940a1a240fb577072d961a7a1a94bd','22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb','ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc')){
    if(-not $prep.Contains($pin)){throw 'Exact controller fixture pin missing.'}
}
$description=[regex]::Match($supervisor,"-Description '([^']+)'")
$prefix=[regex]::Match($supervisor,'\$account=''([^'']+)''')
if(-not $description.Success -or $description.Groups[1].Value.Length -gt 48){throw 'Fixture account description exceeds Windows limit.'}
if(-not $prefix.Success -or ($prefix.Groups[1].Value.Length+8) -gt 20){throw 'Fixture account name exceeds Windows limit.'}
$child=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Test-FixedOwnerReviewHost.ps1'))
foreach($scope in @('ActualPairedAcceptance=$false','ActualOwnerConsent=$false','ProductionActivation=$false','HostedStandardUserVerified=$true','ExpectedOwnerSid','DisposableJournalCommitAndRecoveryVerifiedNotActivated')){
    if(-not $child.Contains($scope)){throw 'Fixture-only receipt boundary missing.'}
}
if($child -notmatch 'GH_TOKEN -or \$env:GITHUB_TOKEN' -or $supervisor -match 'EnvironmentVariables\['){throw 'Fixture child token boundary changed.'}
'PASS: exact guarded hosted fixed-host test-only source, no accounts, downloads, consent or activation.'
