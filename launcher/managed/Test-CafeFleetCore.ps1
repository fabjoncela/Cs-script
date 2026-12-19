#Requires -Version 5.1
# Wrapper policy/exit fixture only: no real Cafe paths, launchers, or Desktop are written.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest

$entry=Join-Path $PSScriptRoot 'Install-CafeFleetCore.ps1'
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($entry,[ref]$null,[ref]$errors)
if($errors.Count){throw ($errors[0].Message)}
# Load function definitions without executing the entry point's exit statement.
$names=@('New-CafeFleetResult','Get-CafeFleetRoutePin','Complete-CafeFleetResult','Invoke-CafeFleetCore')
foreach($node in $ast.EndBlock.Statements){
    if($node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -cin $names){
        . ([scriptblock]::Create($node.Extent.Text))
    }
}
if($names.Count -ne @($names|Where-Object {Get-Command -Name $_ -ErrorAction SilentlyContinue}).Count){
    throw 'A required fleet wrapper function was not loaded.'
}
$fixture=@{
 Context=$true;Mode=$true;Busy=$false;BundleAccepted=$true;State='Missing';NextState='Missing';
 Outcome='Installed';Shortcut='Created';InstallCalls=0;BundleCalls=0;RepairCalls=0;StateCalls=0
}
function Get-CafeFleetContext([string]$ExpectedSid){if($fixture.Context){return 'C:\CafeFleetFixture'}}
function Test-CafeFleetMode([string]$CafeParent){return $fixture.Mode}
function Get-Process {param([string]$Name,$ErrorAction) if($fixture.Busy){[pscustomobject]@{Name='cs2'}}}
function Get-CafeFleetBundle([string]$ScriptDirectory,[string]$Pin){
    $fixture.BundleCalls++
    if(-not $fixture.BundleAccepted){throw 'Synthetic unapproved bundle.'}
    [pscustomobject]@{Fixture=$true}
}
function Get-CafeFleetExisting([string]$Root,$Bundle,[string]$Pin,[string]$Version){
    $fixture.StateCalls++
    if($fixture.StateCalls -eq 1){return $fixture.State}
    return $fixture.NextState
}
function Invoke-CafeFleetFirstCore($Bundle,[string]$Pin,[string]$Version){
    $fixture.InstallCalls++
    [pscustomobject]@{Status=$fixture.Outcome;Shortcut=$fixture.Shortcut}
}
function Repair-CafeFleetShortcut([string]$Root,$Bundle){$fixture.RepairCalls++;return $fixture.Shortcut}
function Assert-Result($Actual,[string]$Status,[int]$Code,[string]$Shortcut='NotAttempted'){
    if($Actual.Status -cne $Status -or $Actual.ExitCode -ne $Code -or $Actual.Shortcut -cne $Shortcut){
        throw ('Unexpected fleet result: '+($Actual|ConvertTo-Json -Compress))
    }
}
function Invoke-TestCase {
    $fixture.StateCalls=0
    Invoke-CafeFleetCore $true 'S-1-5-21-1-2-3-1001' ('a'*64) '2026.12.19.4' 'C:\Ignored'
}
$modes=@('CAFE_LAUNCHER_TEST_MODE','CAFE_MANAGED_LAUNCH','CAFE_SHARED_VERIFIED_PAYLOAD')
$saved=@{}
foreach($name in $modes){$saved[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
try{
    foreach($name in $modes){[Environment]::SetEnvironmentVariable($name,$null,'Process')}
    Assert-Result (Invoke-CafeFleetCore $false 'S-1-5-21-1-2-3-1001' ('a'*64) '2026.12.19.4' 'C:\Ignored') NotApproved 20
    Assert-Result (Invoke-CafeFleetCore $true 'S-1-5-21-1-2-3-1001' 'manifest-input' '2026.12.19.4' 'C:\Ignored') InvalidPolicy 20
    $fixture.Context=$false
    Assert-Result (Invoke-TestCase) WrongUserContext 20
    $fixture.Context=$true
    $fixture.Mode=$false
    Assert-Result (Invoke-TestCase) IneligibleMode 20
    $fixture.Mode=$true
    $env:CAFE_LAUNCHER_TEST_MODE='1'
    Assert-Result (Invoke-TestCase) IneligibleMode 20
    $env:CAFE_LAUNCHER_TEST_MODE=$null
    $fixture.Busy=$true
    Assert-Result (Invoke-TestCase) DeferredBusy 10
    $fixture.Busy=$false
    if($fixture.BundleCalls){throw 'An unapproved, busy, or ineligible attempt touched the bundle.'}

    $fixture.BundleAccepted=$false
    Assert-Result (Invoke-TestCase) RejectedBundle 40
    $fixture.BundleAccepted=$true
    $fixture.State='UnknownManagedStore'
    Assert-Result (Invoke-TestCase) UnknownManagedStore 30
    $fixture.State='ManagedVersionMismatch'
    Assert-Result (Invoke-TestCase) ManagedVersionMismatch 30
    if($fixture.InstallCalls -or $fixture.RepairCalls){throw 'An unknown or mismatched store was touched.'}
    $fixture.State='Current'
    $fixture.Shortcut='AlreadyCurrent'
    Assert-Result (Invoke-TestCase) AlreadyManaged 0 AlreadyCurrent
    $fixture.Shortcut='ShortcutConflict'
    Assert-Result (Invoke-TestCase) AlreadyManaged 2 ShortcutConflict
    if($fixture.InstallCalls -or $fixture.RepairCalls -ne 2){throw 'A healthy rerun must use the shortcut helper only.'}
    $fixture.State='Missing'
    $fixture.Outcome='Installed'
    $fixture.Shortcut='Created'
    Assert-Result (Invoke-TestCase) Installed 0 Created
    $fixture.Shortcut='ShortcutConflict'
    Assert-Result (Invoke-TestCase) Installed 2 ShortcutConflict
    $fixture.Outcome='AlreadyProvisioned'
    $fixture.NextState='UnknownManagedStore'
    Assert-Result (Invoke-TestCase) UnknownManagedStore 30
    $fixture.NextState='Current'
    $fixture.Shortcut='Created'
    Assert-Result (Invoke-TestCase) AlreadyManaged 0 Created

    # Verify the repair pin uses the same exact fixed CMD router as first install.
    $errors=$null
    $installer=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'CafeManagedFirstInstall.psm1'),[ref]$null,[ref]$errors)
    if($errors.Count){throw ($errors[0].Message)}
    $router=$installer.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.AssignmentStatementAst] -and $_.Left.Extent.Text -ceq '$routerText'
    }
    if(@($router).Count -ne 1){throw 'Could not identify the stable router definition.'}
    $text=& {param($assignment) . ([scriptblock]::Create($assignment));$routerText} $router.Extent.Text
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$expected=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($text))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    if((Get-CafeFleetRoutePin) -cne $expected){throw 'Fleet route repair does not use the first installer pin.'}
    'PASS: explicit approval, user/mode and busy gates, bad bundle, unknown-store no-overwrite, exact reruns, shortcut conflict and install-race handling.'
}finally{
    foreach($name in $modes){[Environment]::SetEnvironmentVariable($name,$saved[$name],'Process')}
}
