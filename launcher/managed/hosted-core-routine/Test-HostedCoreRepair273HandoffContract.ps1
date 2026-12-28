#Requires -Version 5.1
# Inert exact contract check; never invoke the supervisor or companion.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$asts=@{}
foreach($leaf in 'Test-CafeHostedCoreSetup.ps1','Invoke-CafeHostedCoreSetupChild.ps1','Invoke-HostedCoreRepair273HandoffTrial.ps1'){
    $tokens=$null;$errors=$null
    $asts[$leaf]=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $leaf),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Hosted repair source did not parse.'}
}
$Repair273Review=$true;$Published=$true;$Scenario='RepairHandoff'
$Entry273Review=$false;$Manual282Review=$false;$IndependentStartupReview=$false;$MatchedStartupReview=$false
$DiagnosticStagesReview=$false;$RequireFreshBackend=$false;$CombinedFunctionalReview=$false;$Post370ComparisonReview=$false
$FirstVersion='2026.12.26.10';$FirstSource='d02cce218c6dd93d3a8d885b1a891c10ec77b261'
$RepairSource='a1c1e4e56539af55f92d3adf8cf2d95a1efbf3df';$RepairDirectory='review-only';$RestoreDirectory='review-only'
$RepairSha256='db057c218276123f483594cdc5d33bab004ddbcad4977b30b6ff079e540432d8'
$RepairProofSha256='4f141cf9f8ec3c5e7cde811e434628991844bed3ea54776cb23ef68ef29ca1fb'
$RestoreSha256='5bf083e827d0aaae1fcb06d161c8b052b096219f1269ee82d69337b88be3a98d'
$RestoreProofSha256='304bef92b0a3f6d2025c28f78c30ff4f8f5a872f517ac04dd3dd28f6f0fae6fa'
$envNames=@('GITHUB_ACTOR','GITHUB_TRIGGERING_ACTOR','GITHUB_RUN_ATTEMPT')
$old=@{};foreach($key in $envNames){$old[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
function Reject-Guard([scriptblock]$Guard){
    $rejected=$false;try{& $Guard}catch{$rejected=$true}
    if(-not $rejected){throw 'Unexpected repair review input accepted.'}
}
try{
    $env:GITHUB_ACTOR='fabjoncela';$env:GITHUB_TRIGGERING_ACTOR='fabjoncela';$env:GITHUB_RUN_ATTEMPT='1'
    foreach($leaf in 'Test-CafeHostedCoreSetup.ps1','Invoke-CafeHostedCoreSetupChild.ps1'){
        $hits=@($asts[$leaf].FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($Repair273Review -and') -and $n.Extent.Text.Contains('Wrong exact Core 27.3 repair handoff')},$true))
        if($hits.Count -ne 1){throw 'Exact repair review gate missing.'}
        $guard=[scriptblock]::Create($hits[0].Extent.Text)
        & $guard
        $FirstVersion='2026.12.27.3';Reject-Guard $guard;$FirstVersion='2026.12.26.10'
        $Manual282Review=$true;Reject-Guard $guard;$Manual282Review=$false
        $RepairSource='0'*40;Reject-Guard $guard;$RepairSource='a1c1e4e56539af55f92d3adf8cf2d95a1efbf3df'
        $Published=$false;Reject-Guard $guard;$Published=$true
        if($leaf -ceq 'Test-CafeHostedCoreSetup.ps1'){
            $env:GITHUB_RUN_ATTEMPT='2';Reject-Guard $guard;$env:GITHUB_RUN_ATTEMPT='1'
            $env:GITHUB_TRIGGERING_ACTOR='other';Reject-Guard $guard;$env:GITHUB_TRIGGERING_ACTOR='fabjoncela'
        }
    }
}finally{foreach($key in $envNames){[Environment]::SetEnvironmentVariable($key,$old[$key],'Process')}}
$super=$asts['Test-CafeHostedCoreSetup.ps1'];$trial=$asts['Invoke-HostedCoreRepair273HandoffTrial.ps1']
$labels=@($super.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.StartsWith('^(?:PHASE|PASS|FAIL): ')},$true))
if($labels.Count -ne 1){throw 'Expected exact closed log grammar.'}
$producer=@($trial.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true)|ForEach-Object Value)
$consumer=@($super.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst]},$true)|ForEach-Object Value)
foreach($label in 'PASS: exact repair No, Yes and Restore preserved the selected Core runtime and existing shortcut.','PASS: exact Core 27.3 repair and restore companion native DLL proofs verified.','PHASE: actual default No left exact entry and receipt unchanged','PHASE: actual repair Yes opened retained verified Core through existing shortcut'){
    if($label -cnotmatch $labels[0].Value -or $producer -cnotcontains $label -or $consumer -cnotcontains $label){throw 'Exact repair proof or success label differs.'}
}
'PASS: exact owner-only repair supervisor and child coordinates, unchanged historical route, and closed proof and attended result receipts; no invocation.'
