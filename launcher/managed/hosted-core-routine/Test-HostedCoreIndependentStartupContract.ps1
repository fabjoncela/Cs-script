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
    $compile=$common.Clone();$compile.DiagnosticStagesReview=$true;$compile.RequireFreshBackend=$true
    $compile.FirstVersion='2026.12.26.2';$compile.FirstSource='c097715a23a9bccab2628000fdd68d9982bd74cf'
    foreach($key in 'Published','MatchedStartupReview','CombinedFunctionalReview'){
        $bad=$compile.Clone();$bad[$key]=$true
        $expected=switch($key){'MatchedStartupReview'{'Matched startup must use exact independent Update review.'};'CombinedFunctionalReview'{'Wrong exact combined Core functional reviewer.'};default{'Wrong exact compile/layout diagnostic Setup reviewer.'}}
        Check $expected $bad
    }
    $bad=$compile.Clone();$bad.RequireFreshBackend=$false;Check 'Wrong exact compile/layout diagnostic Setup reviewer.' $bad
    $bad=$compile.Clone();$bad.FirstSource='0'*40;Check 'Wrong exact diagnostic-stage Setup reviewer.' $bad
    $bad=$compile.Clone();$bad.Post370ComparisonReview=$true;Check 'Wrong exact Post370 comparison reviewer.' $bad
    $env:GITHUB_ACTOR='github-actions[bot]';Check 'Wrong exact compile/layout diagnostic Setup reviewer.' $compile;$env:GITHUB_ACTOR='fabjoncela'
    $lazy=$post.Clone();$lazy.FirstVersion='2026.12.26.3';$lazy.FirstSource='8c127422582ccfcbebfbd13122978ac5445adf22'
    foreach($key in 'Published','Post370ComparisonReview','RequireFreshBackend'){
        $bad=$lazy.Clone();$bad[$key]=($key -ceq 'Published')
        Check 'Wrong exact lazy tab comparison reviewer.' $bad
    }
    $bad=$lazy.Clone();$bad.FirstSource='0'*40;Check 'Wrong exact Post370 comparison reviewer.' $bad
    $bad=$lazy.Clone();$bad.Scenario='Rollback';Check 'Wrong exact lazy tab comparison reviewer.' $bad
    $env:GITHUB_ACTOR='github-actions[bot]';Check 'Wrong exact lazy tab comparison reviewer.' $lazy;$env:GITHUB_ACTOR='fabjoncela'
    $settings=$post.Clone();$settings.FirstVersion='2026.12.26.4';$settings.FirstSource='f5965f5388204b7ad6e7909cc6d5fa71f897e79b'
    foreach($key in 'Published','Post370ComparisonReview','RequireFreshBackend'){
        $bad=$settings.Clone();$bad[$key]=($key -ceq 'Published')
        Check 'Wrong exact lazy tab comparison reviewer.' $bad
    }
    $bad=$settings.Clone();$bad.FirstSource='0'*40;Check 'Wrong exact Post370 comparison reviewer.' $bad
    $bad=$settings.Clone();$bad.Scenario='Rollback';Check 'Wrong exact lazy tab comparison reviewer.' $bad
    $env:GITHUB_ACTOR='github-actions[bot]';Check 'Wrong exact lazy tab comparison reviewer.' $settings;$env:GITHUB_ACTOR='fabjoncela'
    $splash=$post.Clone();$splash.SplashComparisonReview=$true
    $splash.FirstVersion='2026.12.28.3';$splash.FirstSource='0'*40
    Check 'Wrong exact Core splash comparison reviewer.' $splash
    $splash.Post370ComparisonReview=$false;Check 'Wrong exact Core splash comparison reviewer.' $splash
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
    $label.AccessibleDescription='CafeStartupStagesV2 proof=230 startupCompile=120 dashboardLayout=400 source=Backend'
    if((Read-ExactStageDescription $element ([uint32]$PID)) -cne $label.AccessibleDescription){throw 'Exact V2 native footer diagnostic read failed'}
}finally{if($obj -and [Runtime.InteropServices.Marshal]::IsComObject($obj)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($obj)};$label.Dispose();$form.Dispose()}
# Exercise the exact numeric intake used by the real observer, not a copy.
$numbers='entryBeforeProof=10 proof=20 proofToPreflight=30 preflight=40 spawnPrep=50 hostBoot=60 childReverify=70 payloadPrep=80 payloadParse=90 uiShown=100 uiPaint=110 profileSettled=120 checksSettled=130'
$v1='CafeStartupStagesV1 '+$numbers+' source=Backend'
$v2='CafeStartupStagesV2 '+$numbers+' startupCompile=40 dashboardLayout=60 source=Backend'
$parsed=Read-CafeHostedCoreNumericStages $v1 Backend
if($parsed.HasDetail -or $parsed.Values.Count -ne 13 -or $parsed.Values[10] -ne 110){throw 'Exact V1 parser compatibility failed'}
$parsed=Read-CafeHostedCoreNumericStages $v2 Backend
if(-not $parsed.HasDetail -or $parsed.Compile -ne 40 -or $parsed.Layout -ne 60){throw 'Exact V2 parser failed'}
foreach($bad in @($v2.Replace('V2','V1'),$v1.Replace('V1','V2'),$v2.Replace('dashboardLayout=60','dashboardLayout=-1'),$v2.Replace('dashboardLayout=60','dashboardLayout=100'),$v2.Replace('source=Backend','source=GitHubMirror'),$v2.Replace('proof=20','proof=120001'),($v2.Replace('uiPaint=110','uiPaint=120000').Replace('startupCompile=40','startupCompile=120001').Replace('dashboardLayout=60','dashboardLayout=0')),($v2+[char]10))){
    $rejected=$false;try{$null=Read-CafeHostedCoreNumericStages $bad Backend}catch{$rejected=$true}
    if(-not $rejected){throw 'Invalid diagnostic version, missing stage, overlap, source or bound accepted'}
}
# The comparison is first-launch-per-fresh-profile, not a reboot or OS cold
# cache measurement. The historical initial observer remains in the else arm.
$childErrors=$null;$childTokens=$null
$childAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Invoke-CafeHostedCoreSetupChild.ps1'),[ref]$childTokens,[ref]$childErrors)
if($childErrors.Count){throw 'Splash comparison child parser failed'}
$first=@($childAst.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($SplashComparisonReview){') -and $n.Extent.Text.Contains('Measure-HostedCoreMatchedWindow')},$true))
if($first.Count -ne 1 -or $first[0].Clauses[0].Item2.Extent.Text -notmatch 'Measure-HostedCoreMatchedWindow .* 1 -RequireStages -Post370Comparison -SplashComparison' -or
    $first[0].Clauses[0].Item2.Extent.Text -match 'Start-HostedCoreWindowObserver|Process\]::Start' -or
    $first[0].ElseClause.Extent.Text -notmatch 'Start-HostedCoreWindowObserver'){throw 'Splash first shortcut sample is not first actual launch'}
if($childAst.Extent.Text -notmatch 'foreach\(\$i in \$\(if\(\$SplashComparisonReview\)\{2,3\}else\{1,2,3\}\)\)\{Measure-HostedCoreMatchedWindow'){throw 'Splash repeat sample sequence changed'}
if($ast.Extent.Text -notmatch '(?s)Matched exact managed window did not exit.*?if\(\$SplashComparison -and \$Trial -eq 1\).*?PHASE: exact first visible window'){throw 'First-window evidence must follow actual graceful window close'}
# Exercise exact source guards alone. The alternate-credential child is
# deliberately given a clean environment, not the supervisor's GitHub
# variables/tokens. No local account, credential, proof or launch is created.
foreach($leaf in 'Test-CafeHostedCoreSetup.ps1','Invoke-CafeHostedCoreSetupChild.ps1'){
    $e=$null;$t=$null;$a=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $leaf),[ref]$t,[ref]$e)
    $g=@($a.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($SplashComparisonReview -and')},$true))
    if($e.Count -or $g.Count -ne 1){throw 'Missing closed splash guard'}
    $block=[scriptblock]::Create($g[0].Extent.Text)
    $isSupervisor=$leaf -ceq 'Test-CafeHostedCoreSetup.ps1'
    if($isSupervisor){
        foreach($key in 'GITHUB_ACTOR','GITHUB_TRIGGERING_ACTOR','GITHUB_RUN_ATTEMPT'){if(-not $g[0].Extent.Text.Contains('$env:'+$key)){throw 'Supervisor owner-attempt gate missing'}}
        if($a.Extent.Text -notmatch '(?s)\$info\.UserName=\$name.*?\$info\.LoadUserProfile=\$true.*?Windows builds the new profile environment.*?\$worker=\[Diagnostics\.Process\]::Start\(\$info\)'){throw 'Expected alternate credential profile contract missing'}
    }elseif($g[0].Extent.Text -match '\$env:'){throw 'Child role guard depends on supervisor environment'}
    $save=@{};foreach($k in 'GITHUB_ACTOR','GITHUB_TRIGGERING_ACTOR','GITHUB_RUN_ATTEMPT'){$save[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
    try{
        foreach($k in $save.Keys){[Environment]::SetEnvironmentVariable($k,$null,'Process')}
        $SplashComparisonReview=$true;$IndependentStartupReview=$true;$DiagnosticStagesReview=$true;$Post370ComparisonReview=$true;$RequireFreshBackend=$true
        $MatchedStartupReview=$false;$CombinedFunctionalReview=$false;$Manual282Review=$false;$Manual284Review=$false;$Entry273Review=$false;$Repair273Review=$false;$Scenario='Setup'
        $splashCandidateSource='75374d24dc44967bd4273fb01dd5d3f04715636a';$inlineSplashSource='b06dada5f4ddfb99d2c0775122f2371801d10ba8';$Published=$false;$FirstVersion='2026.12.28.3';$FirstSource=$splashCandidateSource
        if($isSupervisor){
            try{& $block;throw 'Unexpected absent supervisor identity admission'}catch{if($_.Exception.Message -cne 'Wrong exact Core splash comparison reviewer.'){throw}}
            $env:GITHUB_ACTOR='fabjoncela';$env:GITHUB_TRIGGERING_ACTOR='fabjoncela';$env:GITHUB_RUN_ATTEMPT='1'
        }
        # The child role gate accepts exact inputs with no GitHub environment;
        # actual standard-user identity, profile and proof guards are separate.
        & $block
        $Published=$true;$FirstVersion='2026.12.28.2';$FirstSource='b32b7c1bc2d9e2c480c648de003afd355829b31d';& $block
        $Manual284Review=$true;try{& $block;throw 'Unexpected mixed manual/comparator admission'}catch{if($_.Exception.Message -cne 'Wrong exact Core splash comparison reviewer.'){throw}};$Manual284Review=$false
        if($isSupervisor){
            $env:GITHUB_RUN_ATTEMPT='2';try{& $block;throw 'Unexpected rerun admission'}catch{if($_.Exception.Message -cne 'Wrong exact Core splash comparison reviewer.'){throw}}
            $env:GITHUB_RUN_ATTEMPT='1'
        }
        $Published=$false;try{& $block;throw 'Unexpected baseline mode admission'}catch{if($_.Exception.Message -cne 'Wrong exact Core splash comparison reviewer.'){throw}}
        # An injected environment cannot grant authority to wrong child source.
        $env:GITHUB_ACTOR='fabjoncela';$env:GITHUB_TRIGGERING_ACTOR='fabjoncela';$env:GITHUB_RUN_ATTEMPT='1'
        $Published=$true;$FirstSource='0'*40;try{& $block;throw 'Unexpected wrong source admission'}catch{if($_.Exception.Message -cne 'Wrong exact Core splash comparison reviewer.'){throw}}
        $Published=$false;$FirstVersion='2026.12.28.4';$FirstSource=$splashCandidateSource;try{& $block;throw 'Unexpected historical source admission for inline splash'}catch{if($_.Exception.Message -cne 'Wrong exact Core splash comparison reviewer.'){throw}}
        $FirstSource=$inlineSplashSource;& $block
        $Manual284Review=$true;try{& $block;throw 'Unexpected mixed inline manual/comparator admission'}catch{if($_.Exception.Message -cne 'Wrong exact Core splash comparison reviewer.'){throw}};$Manual284Review=$false
        $Published=$true;try{& $block;throw 'Unexpected published inline candidate admission'}catch{if($_.Exception.Message -cne 'Wrong exact Core splash comparison reviewer.'){throw}}
    }finally{foreach($k in $save.Keys){[Environment]::SetEnvironmentVariable($k,$save[$k],'Process')}}
}
'PASS: exact supervisor owner/attempt guards and clean-environment alternate-credential child role guards, without account or proof actions.'
# Closed failure classifications only; no actual running process or desktop
# window is accessed by these fixtures.
foreach($row in @(
    @{args=@($false,$false,$false,$false);result='NoMatchedVisibleWindow'},
    @{args=@($false,$false,$false,$true);result='OtherWindowOnly'},
    @{args=@($true,$false,$false,$true);result='MainVisibleNotSelected'},
    @{args=@($false,$true,$false,$false);result='MainOffscreen'},
    @{args=@($true,$false,$true,$true);result='KnownStartupErrorWindow'})){
    $valuesForFailure=$row.args;$actual=Resolve-CafeHostedSplashWindowFailure @valuesForFailure
    if($actual -cne $row.result){throw 'Wrong closed splash failure category'}
}
if((Get-CafeHostedSplashLaunchFailure $false @() 'inert' 'inert') -cne 'PayloadNotObserved' -or
    (Get-CafeHostedSplashLaunchFailure $true @() 'inert' 'inert') -cne 'PayloadNoLongerObserved' -or
    (Get-CafeHostedSplashLaunchFailure $true @(1,2) 'inert' 'inert') -cne 'AmbiguousPayload'){throw 'Wrong closed splash payload category'}
if($ast.Extent.Text -notmatch '(?s)if\(-not \$gui\)\{\s+# One bounded read-only snapshot.*?Get-CafeHostedSplashLaunchFailure.*?throw ''Exact managed startup window absent'''){throw 'Failure diagnosis must not admit a missing main window'}
'PASS: closed splash failure categories and missing-window rejection preserved (source fixtures only).'
'PASS: splash comparison uses first exact measured launch then two repeats; no premeasurement window in its branch (source fixture only).'
'PASS: exact independent and matched startup hosted workflow, owner, version, scenario and source refusals before any file or account work.'

# Exact manual test-mode guards, extracted only; no hosted identity/account/file actions.
foreach($leaf in 'Test-CafeHostedCoreSetup.ps1','Invoke-CafeHostedCoreSetupChild.ps1'){
    $errors=$null;$tokens=$null;$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $leaf),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Manual Core review source parse failed'}
    $guard=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($Manual282Review -and') -and $n.Extent.Text.Contains('Wrong exact manual Core 28.2 review inputs.')},$true))
    if($guard.Count -ne 1){throw 'Exact manual review gate missing or ambiguous'}
    $block=[scriptblock]::Create($guard[0].Extent.Text)
    $save=@{};foreach($k in 'GITHUB_ACTOR','GITHUB_TRIGGERING_ACTOR','GITHUB_RUN_ATTEMPT','CORE_MANUAL_REVIEW'){$save[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
    try{
        $env:GITHUB_ACTOR='fabjoncela';$env:GITHUB_TRIGGERING_ACTOR='fabjoncela';$env:GITHUB_RUN_ATTEMPT='1';$env:CORE_MANUAL_REVIEW='true'
        $Manual282Review=$true;$Manual284Review=$false;$SplashComparisonReview=$false;$IndependentStartupReview=$false;$MatchedStartupReview=$false;$DiagnosticStagesReview=$false;$CombinedFunctionalReview=$false;$Post370ComparisonReview=$false;$RequireFreshBackend=$false
        $NextVersion='2026.12.28.2';$NextSource='b32b7c1bc2d9e2c480c648de003afd355829b31d'
        $FirstVersion=$NextVersion;$FirstSource=$NextSource;$Scenario='Setup';$Published=$false;& $block
        $FirstVersion='2026.12.27.3';$FirstSource='0b714a60df57955614bf17aba59e5b1bd0802832';$Published=$true;$Scenario='Update';& $block;$Scenario='Rollback';& $block
        function Expect-ManualRefusal {try{& $block;throw 'Unexpected manual pass'}catch{if($_.Exception.Message -cne 'Wrong exact manual Core 28.2 review inputs.'){throw}}}
        $badNext=$NextSource;$NextSource='0'*40;Expect-ManualRefusal;$NextSource=$badNext
        $Published=$false;Expect-ManualRefusal;$Published=$true
        $Scenario='RepairHandoff';Expect-ManualRefusal;$Scenario='Update'
        $IndependentStartupReview=$true;Expect-ManualRefusal;$IndependentStartupReview=$false
        $SplashComparisonReview=$true;Expect-ManualRefusal;$SplashComparisonReview=$false
        $Manual284Review=$true;Expect-ManualRefusal;$Manual284Review=$false
        if($leaf -ceq 'Test-CafeHostedCoreSetup.ps1'){
            $env:GITHUB_ACTOR='github-actions[bot]';Expect-ManualRefusal;$env:GITHUB_ACTOR='fabjoncela'
            $env:GITHUB_TRIGGERING_ACTOR='other';Expect-ManualRefusal;$env:GITHUB_TRIGGERING_ACTOR='fabjoncela'
            $env:GITHUB_RUN_ATTEMPT='2';Expect-ManualRefusal;$env:GITHUB_RUN_ATTEMPT='1'
            $env:CORE_MANUAL_REVIEW='false';Expect-ManualRefusal
        }
        $Manual282Review=$false;& $block
    }finally{foreach($k in $save.Keys){[Environment]::SetEnvironmentVariable($k,$save[$k],'Process')}}
}
'PASS: closed manual retained Core review positive exact routes and negative owner/version/mode gates, without invoking them.'

# Separate 28.4 manual test-mode guards, extracted only; no hosted identity/account/file actions.
foreach($leaf in 'Test-CafeHostedCoreSetup.ps1','Invoke-CafeHostedCoreSetupChild.ps1'){
    $errors=$null;$tokens=$null;$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $leaf),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Manual Core review source parse failed'}
    $guard=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($Manual284Review -and') -and $n.Extent.Text.Contains('Wrong exact manual Core 28.4 review inputs.')},$true))
    if($guard.Count -ne 1){throw 'Exact manual review gate missing or ambiguous'}
    $block=[scriptblock]::Create($guard[0].Extent.Text)
    $save=@{};foreach($k in 'GITHUB_ACTOR','GITHUB_TRIGGERING_ACTOR','GITHUB_RUN_ATTEMPT','CORE_MANUAL_REVIEW'){$save[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
    try{
        $env:GITHUB_ACTOR='fabjoncela';$env:GITHUB_TRIGGERING_ACTOR='fabjoncela';$env:GITHUB_RUN_ATTEMPT='1';$env:CORE_MANUAL_REVIEW='true'
        $Manual284Review=$true;$SplashComparisonReview=$false;$Manual282Review=$false;$Entry273Review=$false;$Repair273Review=$false;$IndependentStartupReview=$false;$MatchedStartupReview=$false;$DiagnosticStagesReview=$false;$CombinedFunctionalReview=$false;$Post370ComparisonReview=$false;$RequireFreshBackend=$false
        $NextVersion='2026.12.28.4';$NextSource='b06dada5f4ddfb99d2c0775122f2371801d10ba8'
        $FirstVersion=$NextVersion;$FirstSource=$NextSource;$Scenario='Setup';$Published=$false;& $block
        $FirstVersion='2026.12.28.2';$FirstSource='b32b7c1bc2d9e2c480c648de003afd355829b31d';$Published=$true;$Scenario='Update';& $block;$Scenario='Rollback';& $block
        function Expect-ManualRefusal {try{& $block;throw 'Unexpected manual pass'}catch{if($_.Exception.Message -cne 'Wrong exact manual Core 28.4 review inputs.'){throw}}}
        $badNext=$NextSource;$NextSource='0'*40;Expect-ManualRefusal;$NextSource=$badNext
        $Published=$false;Expect-ManualRefusal;$Published=$true
        $Scenario='RepairHandoff';Expect-ManualRefusal;$Scenario='Update'
        $IndependentStartupReview=$true;Expect-ManualRefusal;$IndependentStartupReview=$false
        $SplashComparisonReview=$true;Expect-ManualRefusal;$SplashComparisonReview=$false
        $Manual282Review=$true;Expect-ManualRefusal;$Manual282Review=$false
        $FirstSource="0"*40;Expect-ManualRefusal;$FirstSource="b32b7c1bc2d9e2c480c648de003afd355829b31d"
        if($leaf -ceq 'Test-CafeHostedCoreSetup.ps1'){
            $env:GITHUB_ACTOR='github-actions[bot]';Expect-ManualRefusal;$env:GITHUB_ACTOR='fabjoncela'
            $env:GITHUB_TRIGGERING_ACTOR='other';Expect-ManualRefusal;$env:GITHUB_TRIGGERING_ACTOR='fabjoncela'
            $env:GITHUB_RUN_ATTEMPT='2';Expect-ManualRefusal;$env:GITHUB_RUN_ATTEMPT='1'
            $env:CORE_MANUAL_REVIEW='false';Expect-ManualRefusal
        }
        $Manual284Review=$false;& $block
    }finally{foreach($k in $save.Keys){[Environment]::SetEnvironmentVariable($k,$save[$k],'Process')}}
}
'PASS: closed manual retained Core review positive exact routes and negative owner/version/mode gates, without invoking them.'

# Run only the exact Windows prior-download validation body with local inert transport.
# Synthetic bytes exercise API pin comparison before download and byte pin after.
$workflow=Join-Path (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))) '.github\workflows\cafe-core-routine-pilot.yml'
$raw=[IO.File]::ReadAllText($workflow)
$m=[regex]::Match($raw,'(?ms)^      - name: Validate prior immutable release assets\r?\n.*?^        run: \|\r?\n(.*?)^      - name: Actual clean standard-user setup, update or rollback')
if(-not $m.Success){throw 'Exact Windows prior validation body missing'}
$body=[scriptblock]::Create($m.Groups[1].Value)
$save=@{};foreach($k in 'PRIOR_VERSION','CORE_MANUAL_REVIEW','EXPECTED_PRIOR'){$save[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
$utf=[Text.UTF8Encoding]::new($false)
$sha=[Security.Cryptography.SHA256]::Create()
try{$good=([BitConverter]::ToString($sha.ComputeHash($utf.GetBytes('local mock bytes')))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
$pins=@{'cafe-github-core-setup-v2026.12.26.10'=@{'cafe-core-setup.zip'=$good;'core-setup-proof.jsonl'=$good};'cafe-github-core-v2026.12.26.10'=@{'cafe-core-runtime.manifest.json'=$good;'cafe-core-runtime.zip'=$good;'runtime-proof.jsonl'=$good}}
$root=[IO.Path]::Combine([IO.Path]::GetTempPath(),('CafePriorPinFixture-'+[guid]::NewGuid().ToString('N')))
$null=[IO.Directory]::CreateDirectory($root)
try{
    $env:PRIOR_VERSION='2026.12.26.10';$env:CORE_MANUAL_REVIEW='true';$env:EXPECTED_PRIOR=$pins|ConvertTo-Json -Compress -Depth 5
    foreach($case in 'Good','WrongApi','WrongBytes'){
        $caseDir=Join-Path $root $case;$null=[IO.Directory]::CreateDirectory($caseDir)
        $working=[Environment]::CurrentDirectory
        [Environment]::CurrentDirectory=$caseDir
        Push-Location $caseDir
        try{
            & {
                $calls=[Collections.Generic.List[string]]::new()
                function gh {
                    $tag=([string]$args[-1]).Split('/')[-1]
                    $assets=@(foreach($name in $pins[$tag].Keys){@{name=$name;digest=('sha256:'+$(if($case -ceq 'WrongApi'){'f'*64}else{$good}));state='uploaded';size=16}})
                    $global:LASTEXITCODE=0
                    @{tag_name=$tag;immutable=$true;draft=$false;prerelease=$true;published_at='today';assets=$assets}|ConvertTo-Json -Compress -Depth 5
                }
                function curl.exe {
                    $path=$args[[Array]::IndexOf($args,'--output')+1]
                    $calls.Add($path)
                    [IO.File]::WriteAllText((Join-Path (Get-Location).Path $path),$(if($case -ceq 'WrongBytes'){'bad'}else{'local mock bytes'}),$utf)
                    $global:LASTEXITCODE=0
                }
                $errorText=''
                try{& $body}catch{$errorText=$_.Exception.Message}
                if($case -ceq 'Good'){if($errorText -or $calls.Count -ne 5){throw ('Prior pin fixture success failed: '+$errorText)}}
                if($case -ceq 'WrongApi'){if($errorText -cne 'Manual reviewed prior asset API digest changed' -or $calls.Count){throw 'Wrong prior API digest was not blocked before download'}}
                if($case -ceq 'WrongBytes'){if($errorText -cne 'Prior public release asset verification failed' -or $calls.Count -ne 1){throw 'Wrong downloaded prior bytes did not fail closed'}}
            }
        }finally{Pop-Location;[Environment]::CurrentDirectory=$working}
    }
}finally{foreach($k in $save.Keys){[Environment]::SetEnvironmentVariable($k,$save[$k],'Process')}}
'PASS: exact Windows prior API digest/bytes gate rejects mismatch before or after inert download.'

# Producer/supervisor label agreement, including the actual bounded log grammar.
# Evaluate only the supervisor's inert receipt expressions, not the hosted test.
$asts=@{}
foreach($leaf in 'Test-CafeHostedCoreSetup.ps1','Invoke-CafeHostedCoreSetupChild.ps1','Invoke-HostedCoreUpgradeTrial.ps1'){
    $tokens=$null;$errors=$null
    $asts[$leaf]=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $leaf),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Hosted receipt source parse failed'}
}
$super=$asts['Test-CafeHostedCoreSetup.ps1']
$labels=@($super.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.StartsWith('^(?:PHASE|PASS|FAIL): ')},$true))
if($labels.Count -ne 1){throw 'Expected exactly one closed hosted log grammar'}
$grammar=$labels[0].Value
$assign=@{}
foreach($name in 'setupReceipt','extraReceipt'){
    $found=@($super.FindAll({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq ('$'+$name)},$true))
    if($found.Count -ne 1){throw 'Expected exactly one supervisor receipt expression'}
    $assign[$name]=[scriptblock]::Create($found[0].Extent.Text+'; $'+$name)
}
$childStrings=@($asts['Invoke-CafeHostedCoreSetupChild.ps1'].FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true)|ForEach-Object Value)
$trialStrings=@($asts['Invoke-HostedCoreUpgradeTrial.ps1'].FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true)|ForEach-Object Value)
$Manual282Review=$true;$Manual284Review=$false;$priorReceiptMode=''
$repairHandoff=$false;$statusAcceptance=$false
foreach($Scenario in 'Setup','Update','Rollback'){
    $Published=$Scenario -cne 'Setup'
    $setupLabel=& $assign.setupReceipt
    $extraLabel=& $assign.extraReceipt
    if($setupLabel -cnotmatch $grammar -or @($childStrings|Where-Object {$_ -ceq $setupLabel}).Count -ne 1){throw 'Setup receipt producer or bounded grammar disagrees'}
    if($Scenario -ceq 'Setup'){
        if($extraLabel){throw 'Setup unexpectedly requires extra receipt'}
    }elseif($extraLabel -cnotmatch $grammar -or @($trialStrings|Where-Object {$_ -ceq $extraLabel}).Count -ne 1){
        throw 'Two-version receipt producer or bounded grammar disagrees'
    }
}
$phase='PHASE: actual dispatched Core failure retained prior and did not reopen'
if($phase -cnotmatch $grammar -or @($trialStrings|Where-Object {$_ -ceq $phase}).Count -ne 1){throw 'Dispatched failure phase disagrees with log filter'}
$Manual282Review=$false;$Manual284Review=$true;$Scenario='Rollback'
if((& $assign.extraReceipt) -cne 'PASS: dispatched failure retained prior without reopen, distinct invocation reopened exact verified prior without retry.'){throw 'Manual 28.4 receipt differs from actual dispatch contract.'}
$Manual284Review=$false;$Scenario='Rollback'
$legacyLabel=& $assign.extraReceipt
if($legacyLabel -cnotmatch $grammar -or @($trialStrings|Where-Object {$_ -ceq $legacyLabel}).Count -ne 1){throw 'Historical rollback receipt changed'}
'PASS: Setup, Update, manual dispatched-failure Rollback and historical Rollback exact producer/supervisor receipts survive the closed log grammar.'
# Evaluate the actual pure prior-member classifier and receipt observation
# functions from the supervisor AST; never execute an install or proof bypass.
foreach($name in 'Get-HostedCorePriorRollbackMode','Assert-HostedCorePriorRollbackObservation'){
    $found=@($super.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    if($found.Count -ne 1){throw 'Expected one pure prior receipt contract.'}
    . ([scriptblock]::Create($found[0].Extent.Text))
}
$member=[IO.File]::ReadAllBytes((Join-Path $PSScriptRoot '..\CafeManagedGitHubCoreFirstInstall.psm1'))
if((Get-HostedCorePriorRollbackMode $member) -cne 'DispatchRetainV1'){throw 'Current real stable-entry source did not expose its dispatch witness.'}
# Parser-only historical shape fixture; not genuine proof or pilot evidence.
$legacySource='function Invoke-CoreLauncherChild($Slot,[string]$WindowLock,$Manual=$null,$Background=$null) {} function Invoke-CoreDesktopSelection {return "PreviousKept"}'
if((Get-HostedCorePriorRollbackMode ([Text.Encoding]::UTF8.GetBytes($legacySource))) -cne 'LegacyReopenV1'){throw 'Historical receipt shape refused.'}
foreach($badMember in @($legacySource.Replace('PreviousKept','PreviousKeptNoReopen'),$legacySource.Replace('$Background=$null','$Background=$null,[ref]$DispatchOutcome'),($legacySource+' function Invoke-CoreLauncherChild {}'),'not a module')){
    $refused=$false;try{$null=Get-HostedCorePriorRollbackMode ([Text.Encoding]::UTF8.GetBytes($badMember))}catch{$refused=$true}
    if(-not $refused){throw 'Unknown prior source shape accepted.'}
}
$priorReceiptMode='DispatchRetainV1'
$dispatchLabel=& $assign.extraReceipt
if($dispatchLabel -ceq $legacyLabel -or $dispatchLabel -cnotmatch $grammar -or @($trialStrings|Where-Object {$_ -ceq $dispatchLabel}).Count -ne 1){throw 'Routine dispatch receipt does not match real producer.'}
Assert-HostedCorePriorRollbackObservation $priorReceiptMode @($phase,$dispatchLabel) $dispatchLabel
$priorReceiptMode='LegacyReopenV1'
if((& $assign.extraReceipt) -cne $legacyLabel){throw 'Routine historical receipt changed.'}
Assert-HostedCorePriorRollbackObservation $priorReceiptMode @($legacyLabel) $legacyLabel
foreach($case in @(
    @{Mode='DispatchRetainV1';Rows=@($dispatchLabel);Receipt=$dispatchLabel},
    @{Mode='DispatchRetainV1';Rows=@($phase,$phase,$dispatchLabel);Receipt=$dispatchLabel},
    @{Mode='DispatchRetainV1';Rows=@($phase,$dispatchLabel,$legacyLabel);Receipt=$dispatchLabel},
    @{Mode='DispatchRetainV1';Rows=@($phase,$legacyLabel);Receipt=$legacyLabel},
    @{Mode='LegacyReopenV1';Rows=@($phase,$legacyLabel);Receipt=$legacyLabel},
    @{Mode='LegacyReopenV1';Rows=@($legacyLabel,$legacyLabel);Receipt=$legacyLabel},
    @{Mode='Unknown';Rows=@($phase,$dispatchLabel);Receipt=$dispatchLabel}
)){
    $refused=$false;try{Assert-HostedCorePriorRollbackObservation $case.Mode $case.Rows $case.Receipt}catch{$refused=$true}
    if(-not $refused){throw 'Contradictory or unobserved routine rollback accepted.'}
}
'PASS: prior rollback mode is derived from actual stable-entry member shape and requires one consistent native observation; no fixture authorizes a proof or install.'
# Exact new lane source-only guard fixtures. No hosted identity/account action.
foreach($leaf in 'Test-CafeHostedCoreSetup.ps1','Invoke-CafeHostedCoreSetupChild.ps1'){
    $e=$null;$t=$null;$a=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $leaf),[ref]$t,[ref]$e)
    $g=@($a.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($ManagedSplashComparisonReview -and')},$true))
    if($e.Count -or $g.Count -ne 1){throw 'Missing exact managed FC comparator guard'}
    $block=[scriptblock]::Create($g[0].Extent.Text);$supervisor=$leaf -ceq 'Test-CafeHostedCoreSetup.ps1'
    $save=@{};foreach($k in 'GITHUB_ACTOR','GITHUB_TRIGGERING_ACTOR','GITHUB_RUN_ATTEMPT','CORE_VERSION','CORE_SOURCE','CORE_BUILD_RUN'){$save[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
    try{
        $ManagedSplashComparisonReview=$true;$SplashComparisonReview=$true;$Post370ComparisonReview=$true;$IndependentStartupReview=$true;$DiagnosticStagesReview=$true;$RequireFreshBackend=$true
        $MatchedStartupReview=$false;$CombinedFunctionalReview=$false;$Manual282Review=$false;$Manual284Review=$false;$Entry273Review=$false;$Repair273Review=$false;$Scenario='Setup'
        $Published=$false;$FirstVersion='2026.12.29.1';$FirstSource='1e6552b007500252e623d8bafd2402e7745ea643'
        foreach($k in $save.Keys){[Environment]::SetEnvironmentVariable($k,$null,'Process')}
        function Expect-ManagedFcRefusal {try{& $block;throw 'Unexpected managed FC admission'}catch{if($_.Exception.Message -cne 'Wrong exact Core 29.1 managed splash comparison reviewer.'){throw}}}
        if($supervisor){
            Expect-ManagedFcRefusal
            $env:GITHUB_ACTOR='fabjoncela';$env:GITHUB_TRIGGERING_ACTOR='fabjoncela';$env:GITHUB_RUN_ATTEMPT='1';$env:CORE_VERSION='2026.12.29.1';$env:CORE_SOURCE=$FirstSource;$env:CORE_BUILD_RUN='52410265135'
        }elseif($g[0].Extent.Text -match '\$env:'){throw 'Managed FC child role depends on supervisor environment'}
        & $block
        $Published=$true;Expect-ManagedFcRefusal
        $FirstVersion='2026.12.28.4';$FirstSource='b06dada5f4ddfb99d2c0775122f2371801d10ba8';& $block
        $Published=$false;Expect-ManagedFcRefusal;$Published=$true
        $SplashComparisonReview=$false;Expect-ManagedFcRefusal;$SplashComparisonReview=$true
        $Manual284Review=$true;Expect-ManagedFcRefusal;$Manual284Review=$false
        $FirstVersion='2026.12.28.2';$FirstSource='b32b7c1bc2d9e2c480c648de003afd355829b31d';Expect-ManagedFcRefusal
        $Published=$false;$FirstVersion='2026.12.29.1';$FirstSource='0'*40;Expect-ManagedFcRefusal
        if($supervisor){$FirstSource='1e6552b007500252e623d8bafd2402e7745ea643';$env:GITHUB_RUN_ATTEMPT='2';Expect-ManagedFcRefusal;$env:GITHUB_RUN_ATTEMPT='1';$env:CORE_BUILD_RUN='1';Expect-ManagedFcRefusal}
    }finally{foreach($k in $save.Keys){[Environment]::SetEnvironmentVariable($k,$save[$k],'Process')}}
}
$e=$null;$t=$null;$a=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Test-CafeHostedCoreSetup.ps1'),[ref]$t,[ref]$e)
$fn=@($a.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-HostedCoreManagedSplashEvidence'},$true))
if($e.Count -or $fn.Count -ne 1){throw 'Missing managed native evidence validator'}
. ([scriptblock]::Create($fn[0].Extent.Text))
function New-ManagedFcRows([string]$Version,[string]$FirstStatus='ObservedBeforeMain',[string]$FirstOwner='Ownerless',[int]$FirstMs=100){
    @("PHASE: native FC $Version run 1 $FirstStatus ms $FirstMs main $FirstOwner","PHASE: native FC $Version run 2 NotObserved ms -1 main Ownerless","PHASE: native FC $Version run 3 Unavailable ms -1 main Ownerless")+@(1..3|ForEach-Object {"PHASE: matched $Version run $_ visible 500 settled 700 source Backend appPaint -1 appChecks -1"})
}
$good=New-ManagedFcRows '2026.12.29.1';if(@(Get-HostedCoreManagedSplashEvidence $good '2026.12.29.1' $false).Count -ne 3){throw 'Exact native observation omitted'}
$baseline=New-ManagedFcRows '2026.12.28.4' 'NotObserved' 'Ownerless' -1;if(@(Get-HostedCoreManagedSplashEvidence $baseline '2026.12.28.4' $true).Count -ne 3){throw 'Baseline without splash must be admitted'}
foreach($bad in @(
    ,(New-ManagedFcRows '2026.12.29.1' 'NotObserved' 'Ownerless' -1)
    ,(New-ManagedFcRows '2026.12.29.1' 'ObservedBeforeMain' 'Owned' 100)
    ,(New-ManagedFcRows '2026.12.29.1' 'ObservedBeforeMain' 'Ownerless' 500)
    ,(New-ManagedFcRows '2026.12.29.1' 'ObservedBeforeMain' 'Ownerless' -1)
    ,($good[0..4])
    ,($good+@($good[0]))
    ,($good -replace 'source Backend','source Mirror')
)){
    $refused=$false;try{$null=Get-HostedCoreManagedSplashEvidence $bad '2026.12.29.1' $false}catch{$refused=$true}
    if(-not $refused){throw 'Malformed or unobserved native managed FC evidence accepted'}
}
'PASS: exact Core29.1 managed FC lane, published 28.4 baseline, first-attempt owner gate, three ownerless main windows and at least one pre-main native witness; fixture only.'
& (Join-Path $PSScriptRoot 'Test-CafeHostedFcNativeObservation.ps1')
