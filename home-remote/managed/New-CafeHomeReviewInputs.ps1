#Requires -Version 5.1
# Inputs for independent review. No signing, installation or release authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'pull_request' -or
   $env:GITHUB_HEAD_REF -cne 'dot/cafe-managed-stage-coordinated-pins' -or $env:GITHUB_BASE_REF -cne 'main'){
    throw 'Use the isolated Home input review job.'
}
$source=(Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$version='2026.12.19.16'
$pin='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
function Assert-ReviewHash([string]$Path,[string]$Expected){
    if((Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant() -cne $Expected){throw "Review digest differs for $Path"}
}
Assert-ReviewHash (Join-Path $source 'cafe.bat') '76f3f2cdc82f7abe54e3a3ead192ea63b24c8efa206402c9288189deffaee3ad'
Assert-ReviewHash (Join-Path $source 'home-remote\HomeRemote.ps1') '221b449470461d62c47598eced5c300705d566c825e9f61afe37899243de7074'
$stager=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeManagedGitHub.psm1')).Replace(([string][char]13+[char]10),[string][char]10)
$sha=[Security.Cryptography.SHA256]::Create()
try{$digest=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($stager))).Replace('-','').ToLowerInvariant()}
finally{$sha.Dispose()}
if($digest -cne '176d2907485689c303376557c43ac87280ed08170e6ce3e87c604173a0d1a745'){throw 'Unexpected stage module.'}
$review=Join-Path $env:RUNNER_TEMP 'CafeHomeUnsignedReview'
$repeat=Join-Path $env:RUNNER_TEMP 'CafeHomeRepeat'
$null=New-Item -ItemType Directory -Path $review,$repeat
$pub=Join-Path $review 'publisher-key.xml'
$uri='https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/publisher-key.xml'
& (Join-Path ([Environment]::SystemDirectory) 'curl.exe') --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --max-time 40 --max-filesize 8192 --output $pub $uri
if($LASTEXITCODE){throw 'Pinned public key unavailable.'}
Assert-ReviewHash $pub $pin
Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking
$package=Join-Path $PSScriptRoot 'Release-Package.ps1'
foreach($destination in @($review,$repeat)){
    $runtime=Join-Path $destination 'release'
    $bootstrap=Join-Path $destination 'bootstrap'
    $rt=& $package -SourceDirectory $source -PublicKeyPath $pub -OutputDirectory $runtime -PrepareDetached
    $bt=New-CafeManagedBootstrapBundle -SourceDirectory $source -PublicKeyPath $pub -OutputDirectory $bootstrap -PrepareDetached
    if($rt.Version -cne $version -or $rt.Status -cne 'UnsignedNeedsSignature' -or $bt.Status -cne 'UnsignedNeedsSignature' -or
       $rt.Tag -cne ('cafe-home-runtime-v'+$version) -or $bt.PublisherKeySha256 -cne $pin){throw 'Unexpected Home input identity.'}
    $manifest=Get-Content -LiteralPath (Join-Path $bootstrap 'cafe-bootstrap.manifest.json') -Raw|ConvertFrom-Json
    if($manifest.profile -cne 'open-cafe'){throw 'Expected the Home open-cafe bootstrap.'}
    if(@(Get-ChildItem -LiteralPath $destination -Recurse -File -Filter '*.sig').Count){throw 'Detached review acquired a signature.'}
    $rejected=$false
    try{$null=& $package -ReleaseDirectory $runtime -PublicKeyPath $pub -ExpectedTag $rt.Tag}catch{$rejected=$true}
    if(!$rejected){throw 'Unsigned Home runtime was trusted.'}
    $rejected=$false
    try{$null=Test-CafeManagedBootstrapBundle -BundleDirectory $bootstrap -PublicKeyPath $pub -PublisherKeySha256 $pin}catch{$rejected=$true}
    if(!$rejected){throw 'Unsigned Home bootstrap was trusted.'}
}
foreach($file in Get-ChildItem -LiteralPath $repeat -File -Recurse){
    $relative=$file.FullName.Substring($repeat.Length+1)
    Assert-ReviewHash (Join-Path $review $relative) (Get-FileHash -LiteralPath $file.FullName).Hash.ToLowerInvariant()
}
Write-Host ('Unsigned Home runtime manifest SHA-256 '+$rt.ManifestSha256)
Write-Host ('Unsigned Home bootstrap manifest SHA-256 '+$bt.ManifestSha256)
Write-Host 'PASS: detached Home inputs reproduced and unsigned verification refused.'
