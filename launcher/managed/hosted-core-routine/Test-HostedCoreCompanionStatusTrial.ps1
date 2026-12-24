#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Invoke-HostedCoreCompanionStatusTrial.ps1')
# Native readonly and constant variable binding regression (valid disposable gate need not open).
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Invoke-HostedCoreCompanionStatusTrial.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Trial parse failed.'}
$readonlyNames=@(Get-Variable | Where-Object { ($_.Options -band [Management.Automation.ScopedItemOptions]::ReadOnly) -or ($_.Options -band [Management.Automation.ScopedItemOptions]::Constant) } | Select-Object -ExpandProperty Name)
$bindings=@($ast.FindAll({param($n)
    $n -is [Management.Automation.Language.AssignmentStatementAst] -or
    $n -is [Management.Automation.Language.ForEachStatementAst] -or
    $n -is [Management.Automation.Language.ParameterAst]
},$true))
foreach($binding in $bindings){
    $target=if($binding -is [Management.Automation.Language.AssignmentStatementAst]){$binding.Left}
    elseif($binding -is [Management.Automation.Language.ForEachStatementAst]){$binding.Variable}else{$binding.Name}
    if($target -is [Management.Automation.Language.VariableExpressionAst] -and $target.VariablePath.UserPath -iin $readonlyNames){throw 'Trial binds a native readonly/constant variable.'}
}
$priorHome=$HOME
if($readonlyNames -inotcontains 'HOME'){throw 'Expected native readonly HOME witness.'}
'PASS: actual trial AST does not bind native readonly constants, including HOME.'
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{$sid=$identity.User.Value}finally{$identity.Dispose()}
$inputs=@{FixtureRoot='C:\not-a-hosted-fixture';CompanionVersion='2026.12.24.19';CompanionSource=('a'*40);CompanionSha256=('b'*64);CompanionProofSha256=('c'*64)}
foreach($candidate in 'S-1-5-21-1-2-3-1001',$sid){
    $failed=$false
    try{Invoke-HostedCoreCompanionStatusTrial @inputs -ExpectedSid $candidate}catch{$failed=$_.Exception.Message -ceq 'Expected exact throwaway standard-user Windows profile.'}
    if(-not $failed){throw 'Ordinary/wrong user was not refused before the fixture path.'}
}
'PASS: hosted status trial refuses ordinary/wrong Windows user before path/proof access; no desktop, account, task or installed state touched.'

if($HOME -cne $priorHome){throw 'Native HOME changed.'}
