#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderInputsReview.ps1')
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderHostedContextReview.ps1')
Assert-CafeDurableHolderHostedContext $false
if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Windows PowerShell 5.1 holder proof readback required.'}
if($env:GH_TOKEN -or $env:GITHUB_TOKEN){throw 'Unexpected credential in durable holder proof readback.'}
$directory=[IO.Path]::GetFullPath($env:HOLDER_DIR)
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$size=0
if($directory -ine $env:HOLDER_DIR -or [IO.Path]::GetDirectoryName($directory) -ine $temp -or
   [IO.Path]::GetFileName($directory) -cnotmatch '\ACafeCenterDurableHolderBuild-[a-f0-9]{32}\z' -or
   -not (Test-CafeDurableHolderInputHash $env:HOLDER_SHA 64) -or
   $env:HOLDER_BYTES -cnotmatch '\A[1-9][0-9]{0,5}\z' -or -not [int]::TryParse($env:HOLDER_BYTES,[ref]$size) -or
   -not (Test-CafeDurableHolderInputNumber $size 1 256KB)){throw 'Exact held holder readback coordinates refused.'}
# actions/attest writes one actual bundle in hosted scratch, not a caller
# supplied proof. Hold exact bounded bytes until copying, then verify actual
# holder subject independently with enrolled pinned CLI and root.
$proofSource=[IO.Path]::GetFullPath($env:BUNDLE)
$runnerTemp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')
if([IO.Path]::GetFullPath($env:BUNDLE.Replace('/','\')) -ine $proofSource -or $env:BUNDLE -match '(?:^|[/\\])\.\.?(?:[/\\]|$)' -or -not $proofSource.StartsWith($runnerTemp+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Exact hosted attestation bundle unavailable.'}
$utf=[Text.UTF8Encoding]::new($false,$true)
$fenceSource=$utf.GetString([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'native/InstalledSelectionPathFence.cs'))).Replace(([string][char]13+[char]10),[string][char]10)
Initialize-CafeDurableHolderFence $fenceSource
$ft='CafeLauncher.CenterNative.InstalledSelectionPathFence' -as [type]
$bundle=@{Files=@{};Pins=@{};Fences=[Collections.Generic.List[IDisposable]]::new()}
$sourceHeld=$null;$sourceFence=$null
try{
 $hf=$ft::Hold($directory);$bundle.Fences.Add($hf)
 Assert-CafeDurableHolderDirectory $directory @('CafeControlCenterDurableStatusHolder.ps1') $hf
 $asset='CafeControlCenterDurableStatusHolder.ps1';$assetPin=@($size,$env:HOLDER_SHA)
 $bundle.Files[$asset]=Open-CafeDurableHolderExact (Join-Path $directory $asset) $assetPin $hf
 $bundle.Pins[$asset]=@{Pin=$assetPin;Fence=$hf}
 $sourceFence=$ft::Hold([IO.Path]::GetDirectoryName($proofSource));$sourceHeld=[IO.FileStream]::new($proofSource,'Open','Read','Read')
 if(-not $sourceFence.ExactFile($sourceHeld,$proofSource)){throw 'Exact hosted attestation bundle unavailable.'}
 $bytes=Read-CafeDurableHolderHeldBytes $sourceHeld 4MB
 $proof='durable-holder-proof.jsonl';$proofPath=Join-Path $directory $proof
 $out=[IO.FileStream]::new($proofPath,'CreateNew','Write','None')
 try{$out.Write($bytes,0,$bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
 $proofPin=@($bytes.Length,(Get-CafeDurableHolderSha $bytes))
 $bundle.Files[$proof]=Open-CafeDurableHolderExact $proofPath $proofPin $hf
 $bundle.Pins[$proof]=@{Pin=$proofPin;Fence=$hf}
 $trust=Join-Path $env:RUNNER_TEMP 'CafeCenterDurableHolderInputs\trust';$tf=$ft::Hold($trust);$bundle.Fences.Add($tf)
 $tp=Get-CafeDurableHolderKnownTrustPins
 Assert-CafeDurableHolderDirectory $trust @($tp.Keys) $tf
 foreach($name in $tp.Keys){
  $pin=$tp[$name];$bundle.Files[$name]=Open-CafeDurableHolderExact (Join-Path $trust $name) $pin $tf
  $bundle.Pins[$name]=@{Pin=$pin;Fence=$tf}
 }
 $sig=Get-AuthenticodeSignature -LiteralPath $bundle.Files['gh.exe'].Name
 if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature refused.'}
 Verify-CafeDurableHolderSubject $bundle $asset $proof 'cafe-control-center-durable-status-holder-build.yml' 'refs/heads/main' $env:APPROVED_HOLDER_SOURCE
 Assert-CafeDurableHolderHeld $bundle
 if(-not $sourceFence.Matches() -or -not $sourceFence.ExactFile($sourceHeld,$proofSource) -or (Get-CafeDurableHolderHeldHash $sourceHeld) -cne $proofPin[1]){throw 'Hosted attestation bundle identity changed.'}
 Assert-CafeDurableHolderDirectory $directory @($asset,$proof) $hf
 'PASS: independently verified exact holder build-only subject and closed two-file retained inventory; no publication, installation or authority.'
}finally{
 if($sourceHeld){$sourceHeld.Dispose()};if($sourceFence){$sourceFence.Dispose()}
 Close-CafeDurableHolderInputs $bundle
}
