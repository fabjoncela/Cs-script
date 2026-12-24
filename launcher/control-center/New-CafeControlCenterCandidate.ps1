
#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=[Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'CafeControlCenter.ps1')))
if(-not $source -or $source[0] -eq [char]0xfeff -or $source -match '\r(?!\n)'){throw 'Expected canonical Control Center source.'}
$bytes=[Text.UTF8Encoding]::new($false).GetBytes($source.Replace(([string][char]13+[char]10),[string][char]10))
if($bytes.Length -gt 128KB){throw 'Control Center is too large.'}
$m=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$pin=& $m {$script:ExpectedCompanion}
$actual=& $m {param($b) Get-CenterInstallDigest $b} $bytes
if($actual -cne $pin){throw 'Control Center exact installer pin differs.'}
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Candidate output directory must be new.'}
$null=[IO.Directory]::CreateDirectory($target)
$file=[IO.FileStream]::new((Join-Path $target 'CafeControlCenter.ps1'),'CreateNew','Write','None')
try{$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
[pscustomobject]@{Status='NeedsGitHubAttestation';SHA256=$actual}
