#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory,[switch]$LastVerifiedReview)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$utf=[Text.UTF8Encoding]::new($false,$true)
function Normalize([string]$Path){$text=$utf.GetString([IO.File]::ReadAllBytes($Path));if($text[0] -eq [char]0xfeff -or $text -match '\r(?!\n)'){throw 'Noncanonical holder source.'};$text.Replace(([string][char]13+[char]10),[string][char]10)}
function Sha([byte[]]$Bytes){$h=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
$fence=$utf.GetBytes((Normalize (Join-Path $PSScriptRoot 'native/InstalledSelectionPathFence.cs')))
if((Sha $fence) -cne '04b391dc8eb819dbf66c01feafa92aafe02d0105e10ec080fa28dc34d1e57e19'){throw 'Exact native fence source differs.'}
$templateName=if($LastVerifiedReview){'CafeCenterStatusOnlyHolderLastVerified.Template.ps1'}else{'CafeCenterStatusOnlyHolder.Template.ps1'}
$template=Normalize (Join-Path $PSScriptRoot $templateName)
$needle='__FENCE_B64__';if(([regex]::Matches($template,[regex]::Escape($needle))).Count -ne 1){throw 'Holder template anchor changed.'}
$text=$template.Replace($needle,[Convert]::ToBase64String($fence))
$tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Holder source did not parse.'}
$bytes=$utf.GetBytes($text);$sha=Sha $bytes
$expected=if($LastVerifiedReview){'981217abbd5a73ff688a1de8f3e91843ca56f43f986ef037e5e4eae35efabab1'}else{'534687a1711c6c6c5c42b709f03d1b377e3c00bc771181746cf92543d0205875'}
if($sha -cne $expected){throw ('Exact holder subject differs: '+$sha+' '+$bytes.Length)}
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Fresh holder output required.'}
$null=[IO.Directory]::CreateDirectory($target)
$f=[IO.FileStream]::new((Join-Path $target 'CafeControlCenterStatusOnlyHolder.ps1'),'CreateNew','Write','None')
try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
[pscustomobject]@{Status='NeedsIndependentHolderAttestation';Sha256=$sha;Bytes=$bytes.Length}
