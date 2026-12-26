# Requires ordinary Windows PowerShell only. All negative cases refuse before identity or file work.
$ErrorActionPreference='Stop'
$review=Join-Path $PSScriptRoot 'Test-CafeHostedCoreSetup.ps1'
$common=@{ApprovedSource='NOT-A-PATH';SetupDirectory='NOT-A-PATH';RuntimeDirectory='NOT-A-PATH';FirstVersion='2026.12.25.1';FirstSource='2073358624a6a95c0b1f8de0da93d0ad3519f7ec';IndependentStartupReview=$true}
function Check([string]$reason,[hashtable]$args2){
    try{& $review @args2;throw 'Unexpected pass'}catch{if($_.Exception.Message -cne $reason){throw}}
}
$envs=@{GITHUB_ACTIONS='true';RUNNER_ENVIRONMENT='github-hosted';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_REPOSITORY='fabjoncela/Cs-script';GITHUB_REF='refs/heads/main';GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-independent-startup-review.yml@refs/heads/main';GITHUB_ACTOR='fabjoncela';CAFE_HOSTED_TEST_INSTALL_APPROVED='true'}
$old=@{};foreach($k in $envs.Keys){$old[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
try{
    $env:GITHUB_ACTIONS='false';Check 'This test is restricted to the reviewed, disposable hosted Windows job.' $common
    foreach($k in $envs.Keys){[Environment]::SetEnvironmentVariable($k,$envs[$k],'Process')}
    $env:GITHUB_ACTOR='github-actions[bot]';Check 'Wrong independently reviewed Core startup candidate.' $common
    $env:GITHUB_ACTOR='fabjoncela';$bad=$common.Clone();$bad.FirstSource='0'*40;Check 'Wrong independently reviewed Core startup candidate.' $bad
    $bad=$common.Clone();$bad.Scenario='RepairHandoff';Check 'Wrong independently reviewed Core startup candidate.' $bad
    $bad=$common.Clone();$bad.MatchedStartupReview=$true;Check 'Matched startup must use exact independent Update review.' $bad
    $bad=$common.Clone();$bad.DiagnosticStagesReview=$true;Check 'Wrong exact diagnostic-stage Setup reviewer.' $bad
    $bad=$common.Clone();$bad.RequireFreshBackend=$true;Check 'Fresh Backend comparison requires exact diagnostic Setup review.' $bad
    $bad=$common.Clone();$bad.CombinedFunctionalReview=$true;Check 'Wrong exact combined Core functional reviewer.' $bad
    $post=$common.Clone();$post.Post370ComparisonReview=$true;$post.DiagnosticStagesReview=$true;$post.RequireFreshBackend=$true
    $post.FirstVersion='2026.12.26.1';$post.FirstSource='2a20e9f41fdb992a6cea383fd09bf736663f08a9'
    $bad=$post.Clone();$bad.Published=$true;Check 'Wrong exact Post370 comparison reviewer.' $bad
    $bad=$post.Clone();$bad.FirstSource='0'*40;Check 'Wrong exact Post370 comparison reviewer.' $bad
    $bad=$post.Clone();$bad.RequireFreshBackend=$false;Check 'Wrong exact Post370 comparison reviewer.' $bad
    $bad=$post.Clone();$bad.FirstVersion='2026.12.25.3';$bad.FirstSource='e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea';Check 'Wrong exact Post370 comparison reviewer.' $bad
    $bad=$post.Clone();$bad.Scenario='Rollback';Check 'Wrong exact Post370 comparison reviewer.' $bad
    $env:GITHUB_ACTOR='github-actions[bot]';Check 'Wrong exact Post370 comparison reviewer.' $post;$env:GITHUB_ACTOR='fabjoncela'
    $env:GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-routine-pilot.yml@refs/heads/main';Check 'This test is restricted to the reviewed, disposable hosted Windows job.' $common
}finally{foreach($k in $old.Keys){[Environment]::SetEnvironmentVariable($k,$old[$k],'Process')}}
 . (Join-Path $PSScriptRoot 'Invoke-HostedCoreMatchedStartupTrial.ps1')
try{Measure-HostedCoreMatchedWindow 'INVALID' 'INVALID' 'S-1-5-18' '2026.12.25.1' 1;throw 'Unexpected pass'}catch{if($_.Exception.Message -cne 'Wrong disposable matched startup route'){throw}}
# Native hidden Label: exercise the exact observer's MSAA declaration and
# read function. No UI is shown or actual launcher/setup action invoked.
Add-Type -AssemblyName System.Windows.Forms,Accessibility,UIAutomationClient,UIAutomationTypes
$tokens=$null;$errs=$null;$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Invoke-HostedCoreMatchedStartupTrial.ps1'),[ref]$tokens,[ref]$errs)
if($errs.Count){throw 'Diagnostic observer source invalid'}
$def=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Read-ExactStageDescription'},$true)
$native=$ast.Find({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value -match '^using System;' -and $n.Value -match 'public static class CafeHostedMatchedWindowNativeV1'},$true)
if(-not $def -or -not $native){throw 'Missing exact diagnostic observer definitions'}
if(-not ('CafeHostedMatchedWindowNativeV1' -as [type])){Add-Type -TypeDefinition $native.Value}
. ([scriptblock]::Create($def.Extent.Text))
$form=[Windows.Forms.Form]::new();$label=[Windows.Forms.Label]::new();$obj=$null
try{
    $label.Text='CAFE';$label.AccessibleDescription='CafeStartupStagesV1 proof=230 source=Backend';$form.Controls.Add($label)
    $null=$form.Handle;$h=$label.Handle;$iid=[Guid]'618736e0-3c3d-11cf-810c-00aa00389b71'
    if([CafeHostedMatchedWindowNativeV1]::AccessibleObjectFromWindow($h,[uint32]4294967292,[ref]$iid,[ref]$obj) -ne 0 -or -not $obj -or [string]$obj.accDescription(0) -cne $label.AccessibleDescription){throw 'Exact hidden native MSAA description unavailable'}
    $element=[Windows.Automation.AutomationElement]::FromHandle($h)
    if((Read-ExactStageDescription $element ([uint32]$PID)) -cne $label.AccessibleDescription -or (Read-ExactStageDescription $element ([uint32]($PID+1)))){throw 'Exact footer diagnostic read or wrong-owner refusal failed'}
}finally{if($obj -and [Runtime.InteropServices.Marshal]::IsComObject($obj)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($obj)};$label.Dispose();$form.Dispose()}
'PASS: exact independent and matched startup hosted workflow, owner, version, scenario and source refusals before any file or account work.'
