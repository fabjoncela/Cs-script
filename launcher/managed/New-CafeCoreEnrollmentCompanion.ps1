#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$bat=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$match=[regex]::Match($bat,'(?ms)^# BEGIN CAFE PORTABLE MANAGED REDIRECT\r?\n(.+?)^# END CAFE PORTABLE MANAGED REDIRECT\r?$')
if(-not $match.Success){throw 'Expected validated Cafe redirect helpers.'}
$payload=$match.Groups[1].Value+[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeCoreEnrollment24_2.ps1'))
$tokens=$null;$errors=$null
$null=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$tokens,[ref]$errors)
if($errors.Count -or $payload -match '[^\x09\x0a\x0d\x20-\x7e]'){throw 'Companion payload is invalid.'}
$head=@'
@echo off
setlocal
set "CAFE_ENROLLMENT_SCRIPT=%~f0"
echo Managed Cafe setup uses one confirmation and verifies the public GitHub files.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -Command "$ErrorActionPreference='Stop'; $l=[IO.File]::ReadAllLines($env:CAFE_ENROLLMENT_SCRIPT); $i=[Array]::IndexOf($l,'# CAFE_ENROLLMENT_PAYLOAD'); if($i -lt 0){throw 'Cafe setup payload missing.'}; & ([scriptblock]::Create(($l[($i+1)..($l.Length-1)] -join [Environment]::NewLine)))"
exit /b %errorlevel%
# CAFE_ENROLLMENT_PAYLOAD
'@
$lf=[string][char]10
$eol=[string][char]13+[char]10
$bytes=[Text.Encoding]::ASCII.GetBytes((($head.TrimEnd()+$lf+$payload).Replace($eol,$lf)).Replace($lf,$eol))
$out=[IO.Path]::GetFullPath($OutputPath)
if([IO.Path]::GetFileName($out) -cne 'Setup-Managed-Cafe.cmd'){throw 'Use the exact companion filename Setup-Managed-Cafe.cmd.'}
$stream=[IO.FileStream]::new($out,'CreateNew','Write','None')
try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
Get-FileHash -LiteralPath $out -Algorithm SHA256
