#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ExactOperatorSource)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
function Check($Condition,[string]$Message){if(-not $Condition){throw $Message}}
$generator=Join-Path $PSScriptRoot 'New-CafeCoreRepairHandoff28_2.ps1'
$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($generator,[ref]$null,[ref]$errors)
Check (-not $errors.Count) 'Fixed generator did not parse.'
$compose=@($ast.FindAll({param($a)$a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -ceq 'Get-CafeCoreRepairPayload28_2'},$false))
Check ($compose.Count -eq 1) 'Missing fixed payload composition.'
. ([scriptblock]::Create($compose[0].Extent.Text))
$payload=Get-CafeCoreRepairPayload28_2 (Join-Path $PSScriptRoot 'Repair-Managed-Cafe27_3.ps1')
$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$null,[ref]$errors)
Check (-not $errors.Count) 'Composed fixed payload did not parse.'
$names=@('Get-RepairCoordinates','Get-RepairModulePins','Get-RepairWindowsModulePins','Convert-RepairPinnedWindowsModule','Write-RepairRecoveryDiagnostic')
$defs=@($ast.FindAll({param($a)$a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -cin $names},$false))
Check ($defs.Count -eq $names.Count) 'Missing closed fixed functions.'
foreach($d in $defs){. ([scriptblock]::Create($d.Extent.Text))}
$old=Get-RepairCoordinates '2026.12.26.10';$new=Get-RepairCoordinates '2026.12.28.2'
Check ($old.Source -ceq 'd02cce218c6dd93d3a8d885b1a891c10ec77b261' -and $old.Archive -ceq '2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05' -and $old.Proof -ceq '0db1cdd7e39d2ef5596a62c1ee97320674792f70830010d0c70d3881f1a0250b' -and
    $new.Source -ceq 'b32b7c1bc2d9e2c480c648de003afd355829b31d' -and $new.Archive -ceq 'c69f7f2496088730e638df392280e3b0014adac96edad8cb2bdf3e13c322c595' -and $new.Proof -ceq '8c58686777279fb9e86946b86c547340ab9dd2991d6623152208357a7d0480b1') 'Wrong immutable setup coordinates.'
foreach($v in @('2026.12.27.3','2026.12.26.9','2026.12.28.3')){
    $rejected=$false;try{$null=Get-RepairCoordinates $v}catch{$rejected=$true};Check $rejected 'Unapproved setup accepted.'
}
$operator=[IO.Path]::GetFullPath($ExactOperatorSource)
Check ((git -C $operator rev-parse HEAD) -ceq 'e6d62ad8c52c0a065755520744959e3b3ace82ee' -and -not $LASTEXITCODE) 'Exact current operator checkout required.'
$utf=[Text.UTF8Encoding]::new($false,$true)
$rawPins=Get-RepairModulePins;$windowsPins=Get-RepairWindowsModulePins
Check ($rawPins.Count -eq 7 -and $windowsPins.Count -eq 7 -and -not @(Compare-Object ($rawPins.Keys|Sort-Object) ($windowsPins.Keys|Sort-Object)).Count) 'Operator closure changed.'
foreach($name in $rawPins.Keys){
    $bytes=[IO.File]::ReadAllBytes((Join-Path $operator $name))
    $raw=$utf.GetBytes($utf.GetString($bytes).Replace("`r`n","`n"))
    $win=Convert-RepairPinnedWindowsModule $raw $name
    Check ([Convert]::ToBase64String($win) -ceq [Convert]::ToBase64String($bytes)) 'Exact Windows operator copy differs.'
}
Check ($payload.Contains('https://raw.githubusercontent.com/fabjoncela/Cs-script/e6d62ad8c52c0a065755520744959e3b3ace82ee') -and
       $payload.Contains('EnrollmentVersion=$old.Version;EnrollmentSourceSha=$old.Source;MinimumVersion=''2026.12.19.14''') -and
       $payload.Contains('ExplicitConsent=$true;Confirm=$false') -and $payload.Contains('MessageBoxDefaultButton]::Button2') -and
       $payload.Contains('$args.RecoveryDiagnostic=[ref]$recoveryDiagnostic') -and $payload.Contains('if($knownResult -ceq ''RecoveryRequired''){Write-RepairRecoveryDiagnostic $recoveryDiagnostic}') -and
       $payload.IndexOf('if($choice -ne [Windows.Forms.DialogResult]::Yes)') -lt $payload.IndexOf('$gh=Hold-RepairFile') -and
       $payload.IndexOf('$gh=Hold-RepairFile') -lt $payload.IndexOf('$module=Import-Module -Name $modulePath')) 'Consent, proof or diagnostic boundary changed.'
# Compare the exact fixed source with the previously exercised native fence
# source. None of the original path guard / download / import definitions can
# change merely because the target setup or diagnostics change.
$oldAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Repair-Managed-Cafe27_3.ps1'),[ref]$null,[ref]$errors)
Check (-not $errors.Count) 'Historical source does not parse.'
$stable=@('Assert-RepairPath','Initialize-RepairNativeFence','Get-RepairParentFence','Hold-RepairFile','New-RepairDirectory','New-RepairStagingPath','Open-RepairNewWriter','Finish-RepairNewWriter','Copy-RepairBoundedBytes','Fetch-RepairFile','Assert-RepairClosure')
foreach($name in $stable){
    $before=@($oldAst.FindAll({param($a)$a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -ceq $name},$false))
    $after=@($ast.FindAll({param($a)$a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -ceq $name},$false))
    Check ($before.Count -eq 1 -and $after.Count -eq 1 -and $before[0].Extent.Text.Replace("`r`n","`n") -ceq $after[0].Extent.Text) 'A retained native fence or proof primitive changed.'
}
# Independently test the only new receipt projection without running a CMD or
# repair. No raw values (including unexpected properties) can reach its output.
$script:observed=[Collections.Generic.List[string]]::new()
function Write-RepairPhase([string]$Phase){$script:observed.Add($Phase)}
$d=[pscustomobject]@{Stage='ReadReceipt';Category='CryptographicFailure';RecoveryStage=$null;RecoveryCategory=$null;Journal='Absent';EntryClosure='Old'}
Write-RepairRecoveryDiagnostic $d
Check ($script:observed[0] -ceq 'RecoveryDiagnostic ReadReceipt CryptographicFailure None None Absent Old') 'Exact closed initial receipt missing.'
$d.Stage='SelectionCas';$d.Category='IoFailure';$d.RecoveryStage='VerifyHealth';$d.RecoveryCategory='HealthNotVerified';$d.Journal='Present';$d.EntryClosure='Mixed'
Write-RepairRecoveryDiagnostic $d
Check ($script:observed[1] -ceq 'RecoveryDiagnostic SelectionCas IoFailure VerifyHealth HealthNotVerified Present Mixed') 'Exact closed recovery receipt missing.'
foreach($field in @('Stage','Category','RecoveryStage','RecoveryCategory','Journal','EntryClosure')){
    $bad=$d.PSObject.Copy();$bad.$field='private\path'
    Write-RepairRecoveryDiagnostic $bad
}
$bad=$d.PSObject.Copy();$bad|Add-Member NoteProperty Extra 'private';Write-RepairRecoveryDiagnostic $bad
$bad=$d.PSObject.Copy();$bad.RecoveryCategory=$null;Write-RepairRecoveryDiagnostic $bad
Write-RepairRecoveryDiagnostic $null
Check ($script:observed.Count -eq 11 -and @($script:observed|Select-Object -Skip 2|Where-Object {$_ -cne 'RecoveryDiagnosticUnavailable'}).Count -eq 0) 'Nonclosed diagnostic leaked or accepted.'
# Build only temporary deterministic command bytes with the reviewed historical
# native helper compiler. These artifacts are never invoked.
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeRepair282Fixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$helper=Join-Path $root 'CafeCoreRepairPathFence27_3.dll'
$dirs=@((Join-Path $root 'one'),(Join-Path $root 'two'))
try{
    $fake=Join-Path $root 'unknown-template.ps1'
    [IO.File]::WriteAllText($fake,'unapproved fixture')
    try{$refused=$false;try{$null=Get-CafeCoreRepairPayload28_2 $fake}catch{$refused=$true};Check $refused 'Altered retained template accepted.'}
    finally{[IO.File]::Delete($fake)}
    $pin=(& (Join-Path $PSScriptRoot 'New-CafeCoreRepairNativeFence27_3.ps1') -OutputPath $helper).Hash.ToLowerInvariant()
    $expanded=$payload.Replace('CAFE_REPAIR_NATIVE_SHA256',$pin).Replace('CAFE_REPAIR_NATIVE_BASE64',[Convert]::ToBase64String([IO.File]::ReadAllBytes($helper)))
    foreach($dir in $dirs){$null=[IO.Directory]::CreateDirectory($dir)}
    foreach($operation in @('Upgrade','Restore')){
        $prefix=if($operation -ceq 'Upgrade'){'Repair'}else{'Restore'}
        $name=$prefix+'-Managed-Cafe-2026.12.26.10-to-2026.12.28.2.cmd'
        $out=@(foreach($dir in $dirs){$f=Join-Path $dir $name;& $generator -OriginalSetup '2026.12.26.10' -Operation $operation -OutputPath $f -NativeHelperPath $helper -IndependentNativeHelperSha256 $pin|Out-Null;$f})
        Check ((Get-FileHash $out[0]).Hash -ceq (Get-FileHash $out[1]).Hash) 'Fixed handoff composition is nondeterministic.'
        $lines=[IO.File]::ReadAllLines($out[0]);$i=[Array]::IndexOf($lines,'# CAFE_REPAIR_PAYLOAD');Check ($i -gt 0) 'Missing exact payload.'
        $head=$lines[0..($i-1)] -join "`r`n"
        Check ($head.Contains("-OriginalSetup '2026.12.26.10'") -and ($head.Contains('-Restore') -eq ($operation -ceq 'Restore')) -and $head -notmatch 'ExecutionPolicy|runas|curl|Invoke-WebRequest|%\*') 'Launcher consent or fixed scope changed.'
        Check ((($lines[($i+1)..($lines.Length-1)] -join "`n").TrimEnd()) -ceq $expanded.Replace("`r`n","`n").TrimEnd()) 'Embedded payload differs from closed composition.'
        foreach($f in $out){[IO.File]::Delete($f)}
    }
}finally{
    if([IO.File]::Exists($helper)){[IO.File]::Delete($helper)}
    foreach($dir in $dirs){if([IO.Directory]::Exists($dir) -and -not @(Get-ChildItem -LiteralPath $dir -Force).Count){[IO.Directory]::Delete($dir,$false)}}
    if([IO.Directory]::Exists($root) -and -not @(Get-ChildItem -LiteralPath $root -Force).Count){[IO.Directory]::Delete($root,$false)}
}
'PASS: exact current fixed companion composition, independent operator closure, inherited native fences, closed recovery diagnostic and deterministic uninvoked Repair/Restore.'
