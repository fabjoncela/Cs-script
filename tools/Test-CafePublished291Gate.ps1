#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Pure AST gate test: never invokes either supervisor/child, creates an
# account/profile, downloads files or touches installed Cafe. Only evaluate
# the newly named narrow refusal expression with disposable literal inputs.
$root=Join-Path (Split-Path $PSScriptRoot -Parent) 'launcher/managed/hosted-core-routine'
function Get-ExactGate($leaf){
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root $leaf),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Fixture parse failed'}
    $gates=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($Published291Review -and (',[StringComparison]::Ordinal)},$true))
    if($gates.Count -ne 1){throw 'Missing single exact published acceptance gate'}
    return [scriptblock]::Create($gates[0].Extent.Text)
}
$supervisor=Get-ExactGate 'Test-CafeHostedCoreSetup.ps1'
$child=Get-ExactGate 'Invoke-CafeHostedCoreSetupChild.ps1'
$flags=@('Manual282Review','Manual284Review','Entry273Review','Repair273Review','IndependentStartupReview','MatchedStartupReview','DiagnosticStagesReview','CombinedFunctionalReview','Post370ComparisonReview','SplashComparisonReview','ManagedSplashComparisonReview','RequireFreshBackend')
$vars=@{Published291Review=$true;Published=$true;Scenario='Rollback';FirstVersion='2026.12.28.4';FirstSource='b06dada5f4ddfb99d2c0775122f2371801d10ba8';NextVersion='2026.12.29.1';NextSource='1e6552b007500252e623d8bafd2402e7745ea643';PriorRollbackMode='DispatchRetainV1';PriorEntrySha256=('a'*64)}
foreach($f in $flags){$vars[$f]=$false}
$envs=@{GITHUB_ACTOR='fabjoncela';GITHUB_TRIGGERING_ACTOR='fabjoncela';GITHUB_RUN_ATTEMPT='1';CORE_MANUAL_REVIEW='published291'}
$before=@{};foreach($n in $envs.Keys){$before[$n]=[Environment]::GetEnvironmentVariable($n,'Process')}
function Assert-PureGate([scriptblock]$Gate,[hashtable]$Changes,[bool]$Allowed,[string]$Reason){
    foreach($n in $vars.Keys){Set-Variable -Scope Local -Name $n -Value $vars[$n]}
    foreach($n in $Changes.Keys){Set-Variable -Scope Local -Name $n -Value $Changes[$n]}
    $raised=$false
    try{& $Gate}catch{
        if($_.Exception.Message -cnotmatch '\AWrong exact published Core 29\.1 '){throw}
        $raised=$true
    }
    if($raised -eq $Allowed){throw ('Unexpected gate verdict: '+$Reason)}
}
try{
    foreach($n in $envs.Keys){[Environment]::SetEnvironmentVariable($n,$envs[$n],'Process')}
    foreach($gate in $supervisor,$child){
        Assert-PureGate $gate @{} $true 'exact Rollback'
        Assert-PureGate $gate @{Scenario='Update';PriorRollbackMode='';PriorEntrySha256=''} $true 'exact Update'
        foreach($change in @(@{Scenario='Setup'},@{Published=$false},@{FirstVersion='2026.12.28.2'},@{FirstSource=('b'*40)},@{NextVersion='2026.12.29.2'},@{NextSource=('c'*40)})){
            Assert-PureGate $gate $change $false 'wrong mode/proof'
        }
        foreach($f in $flags){if($gate -eq $child -and $f -ceq 'RequireFreshBackend'){continue};Assert-PureGate $gate @{$f=$true} $false 'conflicting review'}
        Assert-PureGate $gate @{Published291Review=$false;Scenario='Setup';FirstVersion='old'} $true 'old route unchanged by new gate'
    }
    Assert-PureGate $child @{PriorRollbackMode=''} $false 'missing verified prior rollback mode'
    Assert-PureGate $child @{PriorEntrySha256=''} $false 'missing verified prior entry hash'
    foreach($n in $envs.Keys){
        [Environment]::SetEnvironmentVariable($n,'wrong','Process')
        Assert-PureGate $supervisor @{} $false 'wrong owner or first-attempt mode'
        [Environment]::SetEnvironmentVariable($n,$envs[$n],'Process')
    }
} finally {foreach($n in $before.Keys){[Environment]::SetEnvironmentVariable($n,$before[$n],'Process')}}
Write-Host 'PASS: exact published Core 29.1 parent and child refusal expressions; no installer invocation.'
