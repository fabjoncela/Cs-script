#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$supervisor=Join-Path $PSScriptRoot 'Test-CafeHostedCoreSetup.ps1';$child=Join-Path $PSScriptRoot 'Invoke-CafeHostedCoreSetupChild.ps1'
foreach($path in @($supervisor,$child,(Join-Path $PSScriptRoot 'Invoke-HostedCoreCompanionStatusTrial.ps1'))){
    $t=$null;$e=$null;[void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$t,[ref]$e)
    if($e.Count){throw 'Hosted status script did not parse.'}
}
$params=@{ApprovedSource='not-a-file';SetupDirectory='not-a-file';RuntimeDirectory='not-a-file';FirstSource='d0f715540e22993ba20dcfc0cc760745d97ca7f1';FirstVersion='2026.12.24.6';Published=$true;Scenario='StatusAcceptance';
    CompanionDirectory='not-a-file';CompanionSourceCheckout='not-a-file';CompanionSource=('a'*40);CompanionVersion='2026.12.24.19';CompanionSha256=('b'*64);CompanionProofSha256=('c'*64)}
$environment=@{GITHUB_ACTIONS='true';RUNNER_ENVIRONMENT='github-hosted';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_REPOSITORY='fabjoncela/Cs-script';GITHUB_REF='refs/heads/main';
    GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-routine-pilot.yml@refs/heads/main';CAFE_HOSTED_TEST_INSTALL_APPROVED='true'}
$saved=@{}
try{
    foreach($key in $environment.Keys){$saved[$key]=[Environment]::GetEnvironmentVariable($key,'Process');[Environment]::SetEnvironmentVariable($key,$environment[$key],'Process')}
    $refused=$false
    try{& $supervisor @params}catch{$refused=$_.Exception.Message -match 'restricted to the reviewed, disposable hosted Windows job'}
    if(-not $refused){throw 'Routine workflow was allowed to run status acceptance.'}
    $env:GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-control-center-status-acceptance.yml@refs/heads/main'
    foreach($wrong in @(@{Published=$false},@{FirstVersion='2026.12.24.5'},@{FirstSource=('f'*40)},@{CompanionVersion='2026.12.24.18'},@{CompanionSource=$params.FirstSource},@{CompanionDirectory=''},@{CompanionSourceCheckout=''})){
        $invalid=$params.Clone();foreach($key in $wrong.Keys){$invalid[$key]=$wrong[$key]}
        $refused=$false
        try{& $supervisor @invalid}catch{$refused=$_.Exception.Message -match 'exact approved companion status acceptance inputs'}
        if(-not $refused){throw 'Invalid companion coordinates reached supervisor work boundary.'}
    }
}finally{foreach($key in $saved.Keys){[Environment]::SetEnvironmentVariable($key,$saved[$key],'Process')}}
$exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$result=@(& $exe -NoProfile -NonInteractive -File $child -ExpectedSid 'S-1-5-21-1-2-3-1000' -FirstSource $params.FirstSource -FirstVersion $params.FirstVersion -Published -Scenario StatusAcceptance -CompanionSource $params.CompanionSource -CompanionVersion $params.CompanionVersion -CompanionSha256 $params.CompanionSha256 -CompanionProofSha256 $params.CompanionProofSha256)
if($LASTEXITCODE -eq 0 -or $result -cnotcontains 'FAIL: standard user identity'){throw 'Ordinary account reached disposable child path.'}
$global:LASTEXITCODE=0
'PASS: exact standalone status workflow/coordinates and actual wrong-owner child refusal before fixture work.'
