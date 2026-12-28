#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
foreach($name in @('Invoke-CafeCenterSameBytesNativeAcceptanceReview.ps1','Prepare-CafeCenterHostedSameBytesFixture.ps1','Invoke-CafeCenterHostedSameBytesFixture.ps1')){
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $name),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw ('Invalid hosted fixture source: '+$name)}
}
$workflow=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '../../.github/workflows/cafe-control-center-native-same-byte-acceptance.yml'))
if($workflow -notmatch "github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main' && inputs.confirmation == 'DISPOSABLE-ONLY-NO-ACTIVATION'" -or
   $workflow -match '(?m)^\s*(contents|actions|id-token|attestations): write' -or $workflow -match '(?m)^\s*(push|schedule):' -or
   $workflow -notmatch 'cafe-control-center-native-same-byte-test-only-' -or $workflow -match 'cafe-control-center-independent-acceptance-'){
    throw 'Hosted test-only workflow scope not preserved.'
}
$prep=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Prepare-CafeCenterHostedSameBytesFixture.ps1'))
$supervisor=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Invoke-CafeCenterHostedSameBytesFixture.ps1'))
foreach($source in @($prep,$supervisor)){
    if(-not $source.Contains("RUNNER_ENVIRONMENT -cne 'github-hosted'") -or -not $source.Contains("GITHUB_EVENT_NAME -cne 'workflow_dispatch'") -or
       -not $source.Contains('DISPOSABLE-ONLY-NO-ACTIVATION')){throw 'Hosted guard missing.'}
}
foreach($pin in @('17796883122','17801700544','17800768833','0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab','5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')){
    if(-not $prep.Contains($pin)){throw 'Exact reviewed input pin missing.'}
}
# Native LocalAccounts bounds are enforced before account creation.
$description=[regex]::Match($supervisor,"-Description '([^']+)'")
$prefix=[regex]::Match($supervisor,'\$account=''([^'']+)''')
if(-not $description.Success -or $description.Groups[1].Value.Length -gt 48){throw 'Fixture account description exceeds native Windows limit.'}
if(-not $prefix.Success -or ($prefix.Groups[1].Value.Length + 8) -gt 20){throw 'Fixture account name exceeds native Windows limit.'}
$native=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Invoke-CafeCenterSameBytesNativeAcceptanceReview.ps1'))
if(-not $native.Contains('ActualPairedAcceptance=$false;ActualOwnerConsent=$false;ProductionActivation=$false') -or -not $native.Contains('$form.AcceptButton=$no;$form.CancelButton=$no')){throw 'Fixture owner/activation boundary missing.'}
'PASS: hosted exact native fixture source, explicit manual read-only workflow and disposable-only consent boundary. No external action or user account created.'
