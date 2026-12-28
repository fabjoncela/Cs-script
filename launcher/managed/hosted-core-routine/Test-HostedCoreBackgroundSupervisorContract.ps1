#Requires -Version 5.1
# Local native negative tests only: do not create an account, open a launcher
# window, read a real profile, stage proof or connect to GitHub.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$supervisor=Join-Path $PSScriptRoot 'Test-CafeHostedCoreSetup.ps1'
$child=Join-Path $PSScriptRoot 'Invoke-CafeHostedCoreSetupChild.ps1'
foreach($path in @($supervisor,$child,(Join-Path $PSScriptRoot 'Invoke-HostedCoreBackgroundOfferTrial.ps1'))){
    $t=$null;$e=$null
    [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$t,[ref]$e)
    if($e.Count){throw 'Hosted background script did not parse.'}
}
$params=@{ApprovedSource='not-a-file';SetupDirectory='not-a-file';RuntimeDirectory='not-a-file';FirstSource=('a'*40);
    FirstVersion='2026.12.24.6';Published=$true;Scenario='BackgroundAccept';NextSource=('b'*40);NextVersion='2026.12.24.8';
    NextSetupDirectory='not-a-file';NextRuntimeDirectory='not-a-file';MaintenanceSource='not-a-file';OldSetupSha256=('1'*64);NewSetupSha256=('2'*64)}
$environment=@{
    GITHUB_ACTIONS='true';RUNNER_ENVIRONMENT='github-hosted';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_REPOSITORY='fabjoncela/Cs-script';
    GITHUB_REF='refs/heads/main';GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-routine-pilot.yml@refs/heads/main';
    CAFE_HOSTED_TEST_INSTALL_APPROVED='true'
}
$saved=@{}
try{
    foreach($key in $environment.Keys){$saved[$key]=[Environment]::GetEnvironmentVariable($key,'Process');[Environment]::SetEnvironmentVariable($key,$environment[$key],'Process')}
    $refused=$false
    try{& $supervisor @params}catch{$refused=$_.Exception.Message -match 'restricted to the reviewed, disposable hosted Windows job'}
    if(-not $refused){throw 'Routine workflow was allowed to run the separate background acceptance scenario.'}
    $env:GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-background-offer-acceptance.yml@refs/heads/main'
    foreach($wrong in @(
        @{Published=$false},
        @{FirstVersion='2026.12.24.5'},
        @{NextVersion='2026.12.24.9'},
        @{NextSource=('a'*40)},
        @{NextSetupDirectory=''},
        @{MaintenanceSource=''}
    )){
        $invalid=$params.Clone()
        foreach($key in $wrong.Keys){$invalid[$key]=$wrong[$key]}
        $refused=$false
        try{& $supervisor @invalid}catch{$refused=$_.Exception.Message -match 'exact independently approved background acceptance inputs'}
        if(-not $refused){throw 'Invalid background coordinates reached the supervisor work boundary.'}
    }
    foreach($missing in @('OldSetupSha256','NewSetupSha256')){
        $invalid=$params.Clone();$invalid.Remove($missing)
        $refused=$false
        try{& $supervisor @invalid}catch{$refused=$_.Exception.Message -match 'exact independently approved background acceptance inputs'}
        if(-not $refused){throw 'Missing exact recovery setup pin reached supervisor work.'}
    }
}finally{foreach($key in $saved.Keys){[Environment]::SetEnvironmentVariable($key,$saved[$key],'Process')}}
$exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$result=@(& $exe -NoProfile -NonInteractive -File $child -ExpectedSid 'S-1-5-21-1-2-3-1000' -FirstSource ('a'*40) -FirstVersion '2026.12.24.6' -Published -Scenario BackgroundAccept -NextSource ('b'*40) -NextVersion '2026.12.24.8' -OldSetupSha256 ('1'*64) -NewSetupSha256 ('2'*64))
if($LASTEXITCODE -eq 0 -or $result -cnotcontains 'FAIL: standard user identity'){throw 'Real profile reached the disposable child background path.'}
# Expected native child refusal is success of this negative test. Clear only
# after confirming the refusal so Actions does not propagate its exit code.
$global:LASTEXITCODE=0
'PASS: exact workflow/coordinates gate and actual ordinary-account child refusal before any fixture work.'
