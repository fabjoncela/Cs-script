#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][ValidateSet('266','274')][string]$Which,
    [Parameter(Mandatory)][string]$RuntimeRoot,[Parameter(Mandatory)][string]$Verifier,[Parameter(Mandatory)][string]$TrustedRoot)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:CAFE_CONTROLLER_DUAL_PROOF_REVIEW -cne 'READONLY-NATIVE-266-274'){throw 'Hosted inert review only.'}
$controller=if($Which -ceq '266'){'93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'}else{'af1a590c1f7094b3dcc4a88a63548578d91d9f687174d7150c3129a81f745c11'}
$controllerVersion=if($Which -ceq '266'){'2026.12.26.6'}else{'2026.12.27.4'}
$fenceSource=Join-Path ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))) 'control-center/native/InstalledSelectionPathFence.cs'
$null=Add-Type -Path $fenceSource
$reader=Import-Module (Join-Path ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))) 'control-center/CafeCenterIndependentActiveSelectionReview.psm1') -PassThru -DisableNameChecking
$h=[IO.FileStream]::new($Path,'Open','Read','Read')
$scratch=Join-Path $env:RUNNER_TEMP ('CafeCenterAuthenticModules-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($scratch);$resources=$null;$signin=$null;$runtimeModule=$null
try{
    $resources=& $reader {param($a,$b,$c) Open-ExactControllerSelectionResources $a $b '782ff8488096a288de4ccdaf4135ab2a235254200120ef72e842793e6e8cfd25' 41 $c ([CafeLauncher.CenterNative.InstalledSelectionPathFence])} $h $controller $scratch
    if(-not $resources.IsExact() -or $resources.Held.Count -ne 39 -or $resources.Files.Count -ne 39){throw 'Exact mixed-controller resource closure unavailable.'}
    # Imports of authentic modules only in disposable hosted session.
    # No owner state, live controller executable, task or process is read.
    $signin=Import-Module (Join-Path $resources.Directory 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
    foreach($name in 'Get-CafeHomeSignInJournalContext','Test-CafeHomeHandoffOwner','Read-CafeGitHubHomeBootReceipt','Read-CafeHomeSignInJournal','Get-CafeHomeSignInPosition','Get-CafeGitHubHomeDesktopPair','Get-CafeControllerPairDigest'){
        if(-not (& $signin {param($n) [bool](Get-Command $n -CommandType Function -ErrorAction SilentlyContinue)} $name)){throw 'Exact controller selection API unavailable.'}
    }
    $runtimeModule=Import-Module (Join-Path $resources.Directory 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
    foreach($r in @(
        @{Version='2026.12.27.1';Source='8f53b2a87694ecf1dbb0303f1e35a24d92ee56eb';Agent='ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98';Launcher='67dfefce74b47d5277435ab5bc376ef0bdb1f4c1956006782398dfc0a0938754'},
        @{Version='2026.12.27.3';Source='0b714a60df57955614bf17aba59e5b1bd0802832';Agent='ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98';Launcher='11ac080ed48d6f07bfbe87e59f6ed248c16780bb9f4bbbd7f68e31d40345984f'},
        @{Version='2026.12.27.4';Source='07d9f528f5ab384edcfeda5dc78a70c07ceaf9f5';Agent='5a32403eaaf3e6742221d7971f4412e7c1d8822bdc66bf45ef3620db11f96835';Launcher='f36acb2c99f9100b6028092d9f52c6f9290ff11a4da0983432ebb3e417382fdd'})){
        $dir=Join-Path $RuntimeRoot $r.Version
        $verified=& $runtimeModule {param($v,$s,$d,$gh,$root) Test-CafeGitHubRuntimeRelease -Family Home -Version $v -MinimumVersion '2026.12.26.10' -SourceSha $s -ReleaseDirectory $d -VerifierPath $gh -TrustedRootPath $root -IndependentVerifierSha256 '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' -IndependentRootSha256 '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'} $r.Version $r.Source $dir $Verifier $TrustedRoot
        if($verified.Status -cne 'VerifiedReviewOnly' -or $verified.Version -cne $r.Version -or $verified.SourceSha -cne $r.Source){throw 'Mixed runtime proof rejected by exact controller resource.'}
        $meta=Get-Content -LiteralPath (Join-Path $dir 'cafe-home-runtime.manifest.json') -Raw|ConvertFrom-Json
        if(@($meta.files|Where-Object {$_.name -ceq 'HomeRemote.ps1' -and $_.sha256 -ceq $r.Agent}).Count -ne 1 -or @($meta.files|Where-Object {$_.name -ceq 'cafe.bat' -and $_.sha256 -ceq $r.Launcher}).Count -ne 1){throw 'Mixed runtime proof subjects differ.'}
        # Inert projection fixture only, never synthesize proof of an owner.
        $now=[DateTime]::UtcNow.Ticks
        $wire=& $reader {param($c,$cv,$rv,$a,$l,$t) Get-IndependentInstalledSelectionReceipt 'ActiveSelectionVerifiedReviewOnly' '{"schema":1,"status":"HomeStatusUnavailable"}' $c $cv $rv $a $l $true ($t-20) $t $t} $controller $controllerVersion $r.Version $r.Agent $r.Launcher $now
        $display=& $reader {param($w,$rv,$cv,$t) Get-IndependentInstalledSelectionDisplayReview $w $rv $cv $t} $wire $r.Version $controllerVersion $now
        if($display.InstalledCafe -cne $r.Version -or $display.InstalledController -cne $controllerVersion -or $display.NativeControllerStatus -cne 'Unknown' -or $display.ControlsEnabled -or $display.AgentHealth -cne 'Unknown'){throw 'Mixed version proof projection conflated installed with live state.'}
        "PASS: exact historical Controller $Which resource reader and immutable runtime $($r.Version) proof; inert display, native status Unknown; actual owner selection not invoked."
    }
}finally{if($runtimeModule){Remove-Module $runtimeModule};if($signin){Remove-Module $signin};if($resources){$resources.Dispose()};$h.Dispose();Remove-Module $reader}
