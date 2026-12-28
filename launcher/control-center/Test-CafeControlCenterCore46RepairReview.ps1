#Requires -Version 5.1
# Pure/disposable source review. Never invoke the companion or live eligibility.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
function Check([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function Reject([scriptblock]$Action,[string]$Message){$bad=$false;try{$null=& $Action}catch{$bad=$true};Check $bad $Message}
$source=Join-Path $PSScriptRoot 'CafeControlCenterCore46RepairReview.ps1'
$tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
Check ($errors.Count -eq 0) 'Repair source parse failed'
Check (@($ast.EndBlock.Statements|Where-Object {$_ -isnot [Management.Automation.Language.FunctionDefinitionAst]}).Count -eq 0) 'Unexpected top-level repair execution'
. $source
Check (Test-CafeCenterCore46RepairCmdLiteral 'C:\Users\Normal Name\AppData\Local\Temp\Repair.cmd') 'Ordinary literal CMD path rejected'
foreach($evil in @('C:\Users\%TEMP%\Repair.cmd','C:\Users\!TEMP!\Repair.cmd','C:\Users\a&b\Repair.cmd','C:\Users\a^b\Repair.cmd','C:\Users\a(b)\Repair.cmd','C:\Users\a|b\Repair.cmd','C:\Users\a"b\Repair.cmd','C:\Users\name:stream\Repair.cmd')){
    Check (-not(Test-CafeCenterCore46RepairCmdLiteral $evil)) 'Expanded or interpreted CMD path accepted'
}
$c=Get-CafeCenterCore46RepairCatalog
$owner='S-1-5-21-1-2-3-1001'
$plan=@{Owner=$owner;Version=$c.Version;Source=$c.Source;Minimum=$c.Minimum;GhPin=$c.GhPin;RootPin=$c.RootPin;Pins=$c.Pins.Clone()}
Check (Test-CafeCenterCore46RepairPlan $plan $owner) 'Exact old plan rejected'
foreach($key in 'Owner','Version','Source','Minimum','GhPin','RootPin'){
    $bad=$plan.Clone();$bad[$key]='changed'
    Check (-not(Test-CafeCenterCore46RepairPlan $bad $owner)) "Wrong plan accepted: $key"
}
$bad=$plan.Clone();$bad['extra']='not part of original enrollment';Check (-not(Test-CafeCenterCore46RepairPlan $bad $owner)) 'Extra plan key accepted'
$bad=$plan.Clone();$bad.Pins=$plan.Pins.Clone();$bad.Pins['launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1']='a2b34ccf6fbb6a59e086cce7a0ae2642ae7b61e6caea1743613b648475ee2a5e'
Check (-not(Test-CafeCenterCore46RepairPlan $bad $owner)) 'Already repaired .24.8 closure with .24.6 origin accepted'
foreach($name in $c.Pins.Keys){
    $bad=$plan.Clone();$bad.Pins=$plan.Pins.Clone();$bad.Pins.Remove($name);Check (-not(Test-CafeCenterCore46RepairPlan $bad $owner)) 'Incomplete old closure accepted'
    $bad=$plan.Clone();$bad.Pins=$plan.Pins.Clone();$bad.Pins[$name]='0'*64;Check (-not(Test-CafeCenterCore46RepairPlan $bad $owner)) 'Wrong old closure accepted'
}
Check (-not(Test-CafeCenterCore46RepairPlan $plan 'S-1-5-21-1-2-3-1002')) 'Foreign owner accepted'
# Extract only the actual existing verified Center lease functions; never
# execute the Center UI or load a user's state/receipt.
$center=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'CafeControlCenter.ps1'),[ref]$tokens,[ref]$errors)
Check ($errors.Count -eq 0) 'Center source parse failed'
foreach($name in 'Test-CafeCenterFile','Get-CafeCenterExactDigest'){
    $defs=@($center.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
    Check ($defs.Count -eq 1) 'Missing exact source helper'
    . ([scriptblock]::Create($defs[0].Extent.Text))
}
$folder=Join-Path ([IO.Path]::GetTempPath()) ('CafeCore46RepairFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($folder)
$file=Join-Path $folder 'held.bin';$h=$null
try{
    [IO.File]::WriteAllBytes($file,[byte[]]@(1,2,3))
    $sha=(Get-FileHash -LiteralPath $file).Hash.ToLowerInvariant()
    $h=Open-CafeCenterCore46RepairHeldFile $file $sha 3
    Reject { $writer=[IO.FileStream]::new($file,'Open','Write','ReadWrite');$writer.Dispose() } 'Held repair bytes were writable'
    Reject {[IO.File]::Delete($file)} 'Held repair bytes were deletable'
    $h.Dispose();$h=$null
    Reject {Open-CafeCenterCore46RepairHeldFile $file ('0'*64) 3} 'Wrong exact asset hash accepted'
    Reject {Open-CafeCenterCore46RepairHeldFile $file $sha 4} 'Wrong exact asset length accepted'
    Reject {Open-CafeCenterCore46RepairHeldFile (Join-Path $folder 'missing.bin') $sha 3} 'Missing asset accepted'
    # Fixed download catalogue refuses arbitrary paths/size before touching a file or network.
    $owned=[Collections.Generic.List[string]]::new()
    Reject {Receive-CafeCenterCore46RepairAsset $folder 'Other.cmd' 3 $owned} 'Arbitrary repair download accepted'
    Reject {Receive-CafeCenterCore46RepairAsset $folder $c.Cmd 3 $owned} 'Wrong repair asset size accepted'
    Check ($owned.Count -eq 0) 'Rejected download touched a scratch file'
    # Explicit foreign root is rejected before reading any actual Cafe state.
    Check ((Get-CafeCenterCore46RepairEligibility $folder) -ceq 'CoreRepairUnavailable') 'Foreign-root eligibility was not blocked'
}finally{if($h){$h.Dispose()};if([IO.File]::Exists($file)){[IO.File]::Delete($file)};[IO.Directory]::Delete($folder)}
$prefix=@('REPAIR_PHASE: ConsentAccepted','REPAIR_PHASE: TrustVerified','REPAIR_PHASE: OperatorFilesVerified','REPAIR_PHASE: SetupFilesVerified','REPAIR_PHASE: OperatorImported')
Check ((Read-CafeCenterCore46RepairTerminal @('REPAIR_PHASE: Declined') 0) -ceq 'CoreEntryRepairDeclined') 'Native decline not recognized'
Check ((Read-CafeCenterCore46RepairTerminal ($prefix+@('REPAIR_PHASE: TransactionReturned CoreEntryUpgraded')) 0) -ceq 'CoreEntryRepairReported') 'Exact operator report not recognized'
Check ((Read-CafeCenterCore46RepairTerminal ($prefix+@('REPAIR_PHASE: TransactionReturned DeferredBusy')) 0) -ceq 'CoreEntryRepairDeferred') 'Operator busy refusal not recognized'
Check ((Read-CafeCenterCore46RepairTerminal ($prefix+@('REPAIR_PHASE: TransactionReturned RecoveryRequired')) 0) -ceq 'CoreRepairRecoveryRequired') 'Operator recovery refusal not recognized'
foreach($bad in @(
    ,@()
    ,@('REPAIR_PHASE: TransactionReturned CoreEntryUpgraded')
    ,($prefix+@('REPAIR_PHASE: TransactionReturned CoreEntryUpgraded','REPAIR_PHASE: Failed'))
    ,($prefix+@('REPAIR_PHASE: TransactionReturned PreviousEntryRestored'))
    ,($prefix+@('REPAIR_PHASE: TransactionReturned CoreEntryUpgraded' + [char]10))
)){
    Check ((Read-CafeCenterCore46RepairTerminal $bad 0) -ceq 'CoreEntryRepairUnconfirmed') 'Uncertain result misreported'
}
Check ((Read-CafeCenterCore46RepairTerminal ($prefix+@('REPAIR_PHASE: TransactionReturned CoreEntryUpgraded')) 1) -ceq 'CoreEntryRepairUnconfirmed') 'Nonzero exit accepted'
# Verify source seam dependency/ordering without launching it.
$invoke=@($ast.EndBlock.Statements|Where-Object {$_.Name -ceq 'Invoke-CafeCenterCore46RepairHandoff'})[0].Extent.Text
Check ($invoke.IndexOf('Get-CafeCenterCore46RepairEligibility') -lt $invoke.IndexOf('Receive-CafeCenterCore46RepairAsset') -and
       $invoke.IndexOf('attestation verify') -lt $invoke.LastIndexOf('Get-CafeCenterCore46RepairEligibility') -and
       $invoke.LastIndexOf('Get-CafeCenterCore46RepairEligibility') -lt $invoke.IndexOf('[Diagnostics.Process]::Start')) 'Consent handoff proof/eligibility ordering changed'
Check ($invoke.Contains('/d /v:off /s /c') -and $invoke.IndexOf('Test-CafeCenterCore46RepairCmdLiteral $cmd') -lt $invoke.IndexOf('[Diagnostics.Process]::Start')) 'Literal CMD check/delayed expansion refusal missing'
Check ($invoke -notmatch 'Confirm\s*=|Confirm:\$false|runas|SendKeys|Invoke-Expression|ExecutionPolicy|\.Kill\(') 'Forbidden native consent bypass or forced operator stop'
Check ($c.Tag -ceq 'cafe-github-core-entry-repair-v2026.12.24.6-to-2026.12.24.8' -and $c.CmdSha -ceq '644e821e943cc3d02c260f2a1f57a593f62d71a9b6e9f943f607193e2027735e' -and $c.ProofSha -ceq '4204f59ba85db4fba6daf9a30b0fa273715c3be50f5359107b2da3bbf5737713') 'Exact public companion pins changed'
'PASS: exact original Core .24.6 closure eligibility, foreign owner/root, repaired closure refusal, held file refusal, fixed asset route, precise native result and source-only consent ordering; no repair launched.'
