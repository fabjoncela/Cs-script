#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Actual process-local hostile/incompatible module search path fixture.
# No installed state, admission, owner host, or control invocation.
$env:PSModulePath=[IO.Path]::Combine([IO.Path]::GetTempPath(),('CafeForeignModulePath-'+[guid]::NewGuid().ToString('N')))
$PSModuleAutoLoadingPreference='None'
. ([IO.Path]::Combine($PSScriptRoot,'Initialize-CafeCenterAttendedHostReview.ps1'))
$expected=[IO.Path]::Combine([Environment]::SystemDirectory,'WindowsPowerShell','v1.0','Modules')
if($env:PSModulePath -ine $expected){throw 'Process-only standard module path not established.'}
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('CafeHostModuleFixture-'+[guid]::NewGuid().ToString('N')+'.txt')
[IO.File]::WriteAllText($fixture,'abc',[Text.UTF8Encoding]::new($false))
try{
 if((Get-FileHash -LiteralPath $fixture).Hash.ToLowerInvariant() -cne 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'){throw 'Genuine standard SHA command differs.'}
 $sig=Get-AuthenticodeSignature -LiteralPath ([IO.Path]::Combine([Environment]::SystemDirectory,'WindowsPowerShell','v1.0','powershell.exe'))
 if($sig.Status -ne 'Valid' -or -not $sig.SignerCertificate){throw 'Standard Authenticode verifier not functional.'}
 if((ConvertFrom-Json '{"value":1}').value -ne 1){throw 'Standard JSON conversion differs.'}
 $module=Import-Module (Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderAdmissionReview.psm1') -PassThru -DisableNameChecking
 if(($module.ExportedFunctions.Keys|Sort-Object) -join ',' -cne 'Install-CafeVerifiedLastVerifiedHolder,Install-CafeVerifiedStatusOnlyHolder,Remove-CafeVerifiedLastVerifiedHolderShortcut,Remove-CafeVerifiedStatusOnlyHolderShortcut,Switch-CafeVerifiedStatusOnlyHolderSelection'){throw 'Admission callable surface differs.'}
 'PASS: clean real WinPS5.1, incompatible process module path, exact system module provenance, real SHA and Authenticode, JSON and unchanged admission import; no owner operation.'
}finally{[IO.File]::Delete($fixture)}
