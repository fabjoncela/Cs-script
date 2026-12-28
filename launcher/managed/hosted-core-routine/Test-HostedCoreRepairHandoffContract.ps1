#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$supervisor=Join-Path $PSScriptRoot 'Test-CafeHostedCoreSetup.ps1';$child=Join-Path $PSScriptRoot 'Invoke-CafeHostedCoreSetupChild.ps1';$trial=Join-Path $PSScriptRoot 'Invoke-HostedCoreRepairHandoffTrial.ps1'
$asts=@(foreach($f in @($supervisor,$child,$trial)){$e=$null;$a=[Management.Automation.Language.Parser]::ParseFile($f,[ref]$null,[ref]$e);if($e.Count){throw 'Repair hosted fixture script parse failed.'};$a})
$grammar=@($asts[0].FindAll({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.StartsWith('^(?:PHASE|PASS|FAIL): ')},$true))
$rows=@($asts[2].FindAll({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value -cmatch '^(?:PHASE|PASS): '},$true)|ForEach-Object Value)
if($grammar.Count -ne 1 -or $rows.Count -ne 5 -or @($rows|Where-Object {$_ -cmatch $grammar[0].Value}).Count -ne $rows.Count){throw 'Repair phase/receipt outside supervisor grammar.'}
$receipt=@($rows|Where-Object {$_ -cmatch '^PASS: '});if($receipt.Count -ne 1 -or @($asts[0].FindAll({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value -ceq $receipt[0]},$true)).Count -ne 1){throw 'Exact parent/child repair receipt missing.'}
$gate=@($asts[0].FindAll({param($n)$n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($extraReceipt -and $safe -cnotcontains ')},$true));if($gate.Count -ne 1){throw 'Supervisor exact receipt gate missing.'}
$extraReceipt=$receipt[0];$safe=$rows;& ([scriptblock]::Create($gate[0].Extent.Text));$safe=@($rows|Where-Object {$_ -cne $extraReceipt});$failed=$false;try{& ([scriptblock]::Create($gate[0].Extent.Text))}catch{$failed=$true};if(-not $failed){throw 'Missing repair receipt accepted.'}
$p=@{ApprovedSource='not-a-file';SetupDirectory='not-a-file';RuntimeDirectory='not-a-file';FirstSource='d0f715540e22993ba20dcfc0cc760745d97ca7f1';FirstVersion='2026.12.24.6';Published=$true;Scenario='RepairHandoff';RepairSource=('a'*40);RepairDirectory='not-a-file';RestoreDirectory='not-a-file';RepairSha256=('b'*64);RepairProofSha256=('c'*64);RestoreSha256=('d'*64);RestoreProofSha256=('e'*64)}
$envs=@{GITHUB_ACTIONS='true';RUNNER_ENVIRONMENT='github-hosted';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_REPOSITORY='fabjoncela/Cs-script';GITHUB_REF='refs/heads/main';GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-routine-pilot.yml@refs/heads/main';CAFE_HOSTED_TEST_INSTALL_APPROVED='true'}
$saved=@{}
try{
    foreach($k in $envs.Keys){$saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process');[Environment]::SetEnvironmentVariable($k,$envs[$k],'Process')}
    $failed=$false;try{& $supervisor @p}catch{$failed=$_.Exception.Message -match 'restricted to the reviewed, disposable hosted Windows job'};if(-not $failed){throw 'Unrelated routine workflow reached repair fixture.'}
    $env:GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-repair-handoff-smoke.yml@refs/heads/main'
    foreach($bad in @(@{Published=$false},@{FirstVersion='2026.12.24.2'},@{FirstSource=('f'*40)},@{RepairDirectory=''},@{RestoreDirectory=''})){
        $q=$p.Clone();foreach($k in $bad.Keys){$q[$k]=$bad[$k]};$failed=$false;try{& $supervisor @q}catch{$failed=$_.Exception.Message -match 'exact approved repair handoff acceptance inputs'};if(-not $failed){throw 'Wrong fixture coordinates reached work boundary.'}
    }
    $env:GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-repair5-handoff-smoke.yml@refs/heads/main'
    $five=$p.Clone();$five.FirstVersion='2026.12.24.5';$five.FirstSource='9d8281df616ec13e469eecd5aeff0606e859205e'
    foreach($bad in @(@{FirstSource=$p.FirstSource},@{Published=$false},@{RepairDirectory=''})){
        $q=$five.Clone();foreach($k in $bad.Keys){$q[$k]=$bad[$k]};$failed=$false;try{& $supervisor @q}catch{$failed=$_.Exception.Message -match 'exact approved repair handoff acceptance inputs'};if(-not $failed){throw 'Wrong .5 source reached work boundary.'}
    }
    $failed=$false;try{& $supervisor @p}catch{$failed=$_.Exception.Message -match 'restricted to the reviewed, disposable hosted Windows job'};if(-not $failed){throw 'Cross-version workflow accepted.'}
}finally{foreach($k in $saved.Keys){[Environment]::SetEnvironmentVariable($k,$saved[$k],'Process')}}
$exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$result=@(& $exe -NoProfile -NonInteractive -File $child -ExpectedSid 'S-1-5-21-1-2-3-1000' -FirstSource $p.FirstSource -FirstVersion $p.FirstVersion -Published -Scenario RepairHandoff -RepairSource $p.RepairSource -RepairSha256 $p.RepairSha256 -RepairProofSha256 $p.RepairProofSha256 -RestoreSha256 $p.RestoreSha256 -RestoreProofSha256 $p.RestoreProofSha256)
if($LASTEXITCODE -eq 0 -or $result -cnotcontains 'FAIL: standard user identity'){throw 'Non-fixture owner reached repair path.'};$global:LASTEXITCODE=0
'PASS: exact repair standalone workflow, default-No observer receipt grammar, absence rejection and wrong-owner guard.'

# Compile the exact interop closure without creating any dialog or touching a real owner PC.
$native=@($asts[2].FindAll({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.Contains('public static class CafeRepairSmokeNative')},$true))
if($native.Count -ne 1){throw 'Exact native result observer missing.'}
Add-Type -TypeDefinition $native[0].Value
if([CafeRepairSmokeNative]::AcknowledgeExactResult(0,'not an owner') -cne 'InvalidResultIdentity'){throw 'Invalid native result identity accepted.'}
$trialText=[IO.File]::ReadAllText($trial)
foreach($required in @('resultOwner=[uint32]$pidWitness','terminal.Count -eq 1 -and $terminal[0] -ceq $expected','ReadText(child) == expected','GetDlgItem(hwnd,6)','GetDlgItem(hwnd,7)','IsWindowVisible(yes)','IsWindowVisible(no)','PostMessage(hwnd,0x0010')){if(-not $trialText.Contains($required)){throw 'Exact result identity or consent boundary missing.'}}
# The .5 predecessor uses a blocking verified update dialog before opening.
# Preserve that real consent: narrowly decline only exact known current
# release offers in the disposable verified old owner startup process.
$oldOfferNative=@($asts[1].FindAll({param($n)($n -is [Management.Automation.Language.ExpandableStringExpressionAst] -or $n -is [Management.Automation.Language.StringConstantExpressionAst]) -and $n.Value.Contains('public static class CafeRetainedFiveConsent')},$true))
if($oldOfferNative.Count -ne 1){throw 'Exact old offer native observer missing.'}
Add-Type -TypeDefinition $oldOfferNative[0].Value
$childText=[IO.File]::ReadAllText($child)
foreach($required in @("cafe-core-runtime-2026\.12\.24\.5","Verified Cafe Update","Choose No to open the current copy.","0x534B0007",'$no[0].GetCurrentPattern','-and $pidWitness -eq $row.ProcessId')){
    if(-not $childText.Contains($required)){throw 'Old retained offer consent boundary missing.'}
}
if($childText.Contains('$yes[0].GetCurrentPattern')){throw 'Old update Yes automation forbidden.'}