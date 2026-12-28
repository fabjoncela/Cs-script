#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('2026.12.24.5','2026.12.24.6')][string]$OriginalSetup,
    [Parameter(Mandatory)][ValidateSet('Upgrade','Restore')][string]$Operation,
    [Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference='Stop'
$action=if($Operation -ceq 'Upgrade'){'Repair'}else{'Restore'}
$expected=$action+'-Managed-Cafe-'+$OriginalSetup+'-to-2026.12.24.8.cmd'
$out=[IO.Path]::GetFullPath($OutputPath)
if([IO.Path]::GetFileName($out) -cne $expected){throw ('Use exact handoff filename '+$expected)}
$payload=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Repair-Managed-Cafe24_8.ps1'))
$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$null,[ref]$errors)
if($errors.Count -or $payload -match '[^\x09\x0a\x0d\x20-\x7e]'){throw 'Invalid repair payload.'}
$head=@'
@echo off
setlocal
set "CAFE_REPAIR_SCRIPT=%~f0"
echo Managed Cafe repair verifies existing enrollment and exact GitHub setup files.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -Command "$ErrorActionPreference='Stop'; $l=[IO.File]::ReadAllLines($env:CAFE_REPAIR_SCRIPT); $i=[Array]::IndexOf($l,'# CAFE_REPAIR_PAYLOAD'); if($i -lt 0){throw 'Cafe repair payload missing.'}; & ([scriptblock]::Create(($l[($i+1)..($l.Length-1)] -join [Environment]::NewLine))) -OriginalSetup 'ORIGINAL_SETUP' RESTORE_SWITCH"
exit /b %errorlevel%
# CAFE_REPAIR_PAYLOAD
'@
$head=$head.Replace('ORIGINAL_SETUP',$OriginalSetup).Replace('RESTORE_SWITCH',$(if($Operation -ceq 'Restore'){'-Restore'}else{''}))
$lf=[string][char]10;$eol=[string][char]13+[char]10
$bytes=[Text.Encoding]::ASCII.GetBytes((($head.TrimEnd()+$lf+$payload).Replace($eol,$lf)).Replace($lf,$eol))
$stream=[IO.FileStream]::new($out,'CreateNew','Write','None')
try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
Get-FileHash -LiteralPath $out -Algorithm SHA256
