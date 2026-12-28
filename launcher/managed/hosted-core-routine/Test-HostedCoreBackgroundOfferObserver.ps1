#Requires -Version 5.1
# Native compile/fail-closed smoke; no visible window, installed launcher,
# artifact staging, or network.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$path=Join-Path $PSScriptRoot 'Invoke-HostedCoreBackgroundOfferTrial.ps1'
$source=[IO.File]::ReadAllText($path)
$tokens=$null;$errors=$null
[void][Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Background acceptance fixture failed parsing.'}
$native=[regex]::Match($source,'(?s)Add-Type -TypeDefinition @"\r?\n(.*?)\r?\n"@')
if(-not $native.Success){throw 'Native observer source missing.'}
Add-Type -TypeDefinition $native.Groups[1].Value
Add-Type -AssemblyName System.Windows.Forms
$form=[Windows.Forms.Form]::new()
try{
    $h=$form.Handle
    $fixturePid=[uint32][Diagnostics.Process]::GetCurrentProcess().Id
    if([CafeHostedBackgroundOfferUi]::Find($h,$fixturePid,'Checking for verified Cafe updates...',$false) -ne [IntPtr]::Zero -or
       [CafeHostedBackgroundOfferUi]::ClickLabel($h,$fixturePid) -or [CafeHostedBackgroundOfferUi]::ClickButton($h,$fixturePid) -or [CafeHostedBackgroundOfferUi]::CloseOwnedWindow($h,$fixturePid,'CafeLauncher | CS2 Setup Center')){
        throw 'Hidden or missing native controls unexpectedly actionable.'
    }
}finally{$form.Dispose()}
. $path
$refused=$false
try{Invoke-HostedCoreBackgroundOfferTrial BackgroundDecline '2026.12.24.6' ('a'*40) '2026.12.24.8' ('b'*40) 'inert' 'inert' 'S-1-5-21-1-2-3-1000' @{}}
catch{$refused=$_.Exception.Message -match 'disposable standard-user profile'}
if(-not $refused){throw 'Non-disposable profile was not rejected before all work.'}
'PASS: native exact observer compiled, hidden/missing controls rejected, ordinary profile rejected before proof or file work.'
