#Requires -Version 5.1
# Source-only credential propagation regression. Never execute the Runner.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=Join-Path $PSScriptRoot 'Test-WebRunnerPublished18AcceptanceReview.ps1'
$tokens=$null;$errors=$null;$ast=[System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw 'Acceptance native parse refused.'}
$clear=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Clear-CafeRunnerWarmupCredential'},$true))
$warm=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-Warmup'},$true))
$invokeClear=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ceq 'Clear-CafeRunnerWarmupCredential'},$true))
$api=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$apiHeaders'},$true))
$proof=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.Extent.Text -match '^&\s+\$trustedGh\s+attestation\s+verify'},$true))
if($clear.Count -ne 1 -or $warm.Count -ne 1 -or $invokeClear.Count -ne 1 -or $api.Count -ne 1 -or $proof.Count -ne 1 -or
   $proof[0].Extent.EndOffset -ge $api[0].Extent.StartOffset -or $api[0].Extent.EndOffset -ge $invokeClear[0].Extent.StartOffset -or
   $invokeClear[0].Extent.EndOffset -ge $warm[0].Extent.StartOffset -or
   $warm[0].Extent.Text -notmatch 'GH_TOKEN' -or $warm[0].Extent.Text -notmatch 'GITHUB_TOKEN'){throw 'Acceptance proof/header/credential scrub/warmup ordering differs.'}
# This test is a fresh disposable process. Do not read, replace or reveal a
# real credential, and only launch an inert child which observes absence.
foreach($name in @('GH_TOKEN','GITHUB_TOKEN')){
    if($null -ne [Environment]::GetEnvironmentVariable($name,'Process')){throw 'Credential propagation fixture requires clean process.'}
    [Environment]::SetEnvironmentVariable($name,'SYNTHETIC-ONLY-NOT-A-REAL-CREDENTIAL','Process')
}
. ([scriptblock]::Create($clear[0].Extent.Text))
Clear-CafeRunnerWarmupCredential
$native=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell/v1.0/powershell.exe'
$child='if($null -ne [Environment]::GetEnvironmentVariable("GH_TOKEN","Process") -or $null -ne [Environment]::GetEnvironmentVariable("GITHUB_TOKEN","Process")){exit 1};exit 0'
$encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($child))
& $native -NoProfile -NonInteractive -EncodedCommand $encoded
if($LASTEXITCODE){throw 'Synthetic read credential propagated into inert child.'}
'PASS: genuine source scrub before all warmups; inert native child receives no synthetic credential.'
