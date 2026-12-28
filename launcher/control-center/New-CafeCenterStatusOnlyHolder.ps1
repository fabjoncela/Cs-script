#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory,[switch]$LastVerifiedReview,[switch]$ClosedDiagnosticsReview)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$utf=[Text.UTF8Encoding]::new($false,$true)
function Normalize([string]$Path){$text=$utf.GetString([IO.File]::ReadAllBytes($Path));if($text[0] -eq [char]0xfeff -or $text -match '\r(?!\n)'){throw 'Noncanonical holder source.'};$text.Replace(([string][char]13+[char]10),[string][char]10)}
function Sha([byte[]]$Bytes){$h=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
$fence=$utf.GetBytes((Normalize (Join-Path $PSScriptRoot 'native/InstalledSelectionPathFence.cs')))
if((Sha $fence) -cne '04b391dc8eb819dbf66c01feafa92aafe02d0105e10ec080fa28dc34d1e57e19'){throw 'Exact native fence source differs.'}
if($ClosedDiagnosticsReview -and -not $LastVerifiedReview){throw 'Closed diagnostics requires last-verified review.'}
$templateName=if($LastVerifiedReview){'CafeCenterStatusOnlyHolderLastVerified.Template.ps1'}else{'CafeCenterStatusOnlyHolder.Template.ps1'}
$template=Normalize (Join-Path $PSScriptRoot $templateName)
if($ClosedDiagnosticsReview){
 function Replace-Exact([string]$Text,[string]$From,[string]$To){
  if(([regex]::Matches($Text,[regex]::Escape($From))).Count -ne 1){throw 'Closed diagnostics template anchor changed.'}
  $Text.Replace($From,$To)
 }
 $helper=Normalize (Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderClosedDiagnostics.Review.ps1')
 $template=Replace-Exact $template 'function Format-CafeHolderObservedUtc(' ($helper+"`n"+'function Format-CafeHolderObservedUtc(')
 $template=Replace-Exact $template '[long]$AcceptedTicks=0){' '[long]$AcceptedTicks=0,[string]$NativeFailure=''''){'
 $template=Replace-Exact $template "  'NativeNonzero'{'Native proof did not complete successfully'}" @'
  'NativeNonzero'{
   if($NativeFailure -cmatch '\A(?:Native proof unavailable: (?:OwnerDesktop|Mode|IndependentState|CompanionProofs|ControllerProof|RuntimeProof|RetainedProof|BoundScope|CommitSnapshot|StatusTransport|ScopeFence|ScopeRecheck|Projection|SelectionProof)|Native owner admission unavailable|Native containment or capture unavailable|Native bundle or host unavailable)\z'){$NativeFailure}
   else{'Native proof did not complete successfully'}
  }
'@
 $template=Replace-Exact $template '$done=$false;$ticks=0L;$outcome=' '$nativeFailure='''';$done=$false;$ticks=0L;$outcome='
 $template=Replace-Exact $template '$value=ConvertFrom-CafeHolderReceipt' 'if($outcome -ceq ''NativeNonzero''){$nativeFailure=Get-CafeHolderNativeFailure ([string]::new($State.Buffer,0,$State.Count)) $State.Process.ExitCode};$value=ConvertFrom-CafeHolderReceipt'
 $template=Replace-Exact $template 'Set-CafeHolderOutcome $State $View $outcome $ticks' 'Set-CafeHolderOutcome $State $View $outcome $ticks $nativeFailure'
 $template=Replace-Exact $template 'Set-CafeHolderOutcome $state $view InvalidReceipt' 'Set-CafeHolderOutcome $state $view NativeNonzero 0 (Get-CafeHolderNativeFailure (''{"schema":1,"status":"InstalledProofUnavailable","reason":"ScopeFence"}''+"`r`n") 71)'
 $template=Replace-Exact $template "-notmatch 'Native receipt rejected'" "-notmatch 'Native proof unavailable: ScopeFence'"
 $template=$template.Replace(([string][char]13+[char]10),[string][char]10)
}
$needle='__FENCE_B64__';if(([regex]::Matches($template,[regex]::Escape($needle))).Count -ne 1){throw 'Holder template anchor changed.'}
$text=$template.Replace($needle,[Convert]::ToBase64String($fence))
$tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Holder source did not parse.'}
$bytes=$utf.GetBytes($text);$sha=Sha $bytes
$expected=if($ClosedDiagnosticsReview){'8171345a0dffead15386aee2c0c88762b68f30e36022aa2c86070a44bc5b82e0'}elseif($LastVerifiedReview){'981217abbd5a73ff688a1de8f3e91843ca56f43f986ef037e5e4eae35efabab1'}else{'534687a1711c6c6c5c42b709f03d1b377e3c00bc771181746cf92543d0205875'}
if($sha -cne $expected){throw ('Exact holder subject differs: '+$sha+' '+$bytes.Length)}
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Fresh holder output required.'}
$null=[IO.Directory]::CreateDirectory($target)
$f=[IO.FileStream]::new((Join-Path $target 'CafeControlCenterStatusOnlyHolder.ps1'),'CreateNew','Write','None')
try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
[pscustomobject]@{Status='NeedsIndependentHolderAttestation';Sha256=$sha;Bytes=$bytes.Length}
