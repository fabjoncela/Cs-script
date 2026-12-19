#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGenericHomeEnrollment.psm1') -Force -PassThru
$base=Join-Path ([IO.Path]::GetTempPath()) ('CafeGenericRollout-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $base 'Managed'
$entry=Join-Path $root 'entry'
$inputs=Join-Path $root 'home-setup-input'
$release=Join-Path $inputs 'release'
$bootstrap=Join-Path $inputs 'bootstrap'
$key=Join-Path $entry 'home-setup-publisher.xml'
$policy=Join-Path $inputs 'home-setup-rollout-policy.json'
$signature=Join-Path $inputs 'home-setup-rollout-policy.sig'
$rManifest=Join-Path $release 'cafe-home-runtime.manifest.json'
$bManifest=Join-Path $bootstrap 'cafe-bootstrap.manifest.json'
$bat=Join-Path $base 'cafe.bat'
foreach($p in @($entry,$release,$bootstrap)){$null=[IO.Directory]::CreateDirectory($p)}
$handles=[Collections.Generic.List[IO.FileStream]]::new()
$utf=[Text.UTF8Encoding]::new($false)
$rsa=[Security.Cryptography.RSACng]::new(3072)
function Assert-GenericRejected([scriptblock]$Action,[string]$Message){
    $why=$null
    try {$null=& $Action} catch {$why=$_.Exception.Message}
    if($why -notlike ('*'+$Message+'*')){throw "Unexpected fixture rejection: $why"}
}
try{
    [IO.File]::WriteAllText($key,$rsa.ToXmlString($false),$utf)
    [IO.File]::WriteAllText($rManifest,'inert runtime manifest',$utf)
    [IO.File]::WriteAllText($bManifest,'inert bootstrap manifest',$utf)
    [IO.File]::WriteAllText($bat,'@echo inert fixture',$utf)
    $public=(Get-FileHash -LiteralPath $key -Algorithm SHA256).Hash.ToLowerInvariant()
    $supportedBat=(Get-FileHash -LiteralPath $bat -Algorithm SHA256).Hash.ToLowerInvariant()
    $owner='S-1-5-21-101-102-103-1001'
    $controller='a'*64
    $argsFixture='inert reviewed task argument fixture'
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$argPin=[BitConverter]::ToString($sha.ComputeHash($utf.GetBytes($argsFixture))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    $p=[ordered]@{schema=1;scope='CafeHomeGenericRolloutApproval';controllerSha256=$controller;runtimeVersion='2026.12.19.13'
        runtimeManifestSha256=(Get-FileHash -LiteralPath $rManifest -Algorithm SHA256).Hash.ToLowerInvariant()
        homeBootstrapManifestSha256=(Get-FileHash -LiteralPath $bManifest -Algorithm SHA256).Hash.ToLowerInvariant()
        legacy=@([ordered]@{launcherSha256=$supportedBat;signInArgumentsSha256=$argPin})}
    $bytes=$utf.GetBytes((ConvertTo-Json $p -Depth 4 -Compress))
    [IO.File]::WriteAllBytes($policy,$bytes)
    [IO.File]::WriteAllBytes($signature,$rsa.SignData($bytes,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
    $v=& $module {param($r,$pin,$c,$h) Read-CafeGenericHomeRolloutAtRoot $r $pin $c $h} $root $public $controller $handles
    $inputsFixture=@{AuthenticatedRollout=$v;OwnerSid=$owner;VerifiedPairedLauncherPath=$bat;Handles=$handles
        OwnedTaskPresent=$true;ObservedLegacyArguments=$argsFixture}
    Assert-GenericRejected {Get-CafeGenericHomeConsentBytes @inputsFixture -ExplicitConsent:$false} 'Explicit local Home migration consent'
    $receipt=Get-CafeGenericHomeConsentBytes @inputsFixture -ExplicitConsent
    $entropy=$utf.GetBytes(('CafeLauncher.HomeLocalEnrollment.v1:'+$v.RolloutSha256))
    $raw=[Security.Cryptography.ProtectedData]::Unprotect($receipt,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $decoded=$utf.GetString($raw)|ConvertFrom-Json
    if($decoded.ownerSid -cne $owner -or $decoded.legacyLauncherPath -cne $bat -or
       $decoded.legacyLauncherSha256 -cne $supportedBat -or $decoded.legacySignInArgumentsSha256 -cne $argPin -or
       $decoded.ownedTaskPresent -ne $true){throw 'The local receipt did not bind the independently approved legacy route.'}
    $inputsFixture.ObservedLegacyArguments='untrusted task arguments'
    Assert-GenericRejected {Get-CafeGenericHomeConsentBytes @inputsFixture -ExplicitConsent} 'independently approved action'
    $inputsFixture.OwnedTaskPresent=$false
    Assert-GenericRejected {Get-CafeGenericHomeConsentBytes @inputsFixture -ExplicitConsent} 'absent task'
    $inputsFixture.ObservedLegacyArguments=''
    $withoutTask=Get-CafeGenericHomeConsentBytes @inputsFixture -ExplicitConsent
    if(($utf.GetString([Security.Cryptography.ProtectedData]::Unprotect($withoutTask,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)) | ConvertFrom-Json).ownedTaskPresent -ne $false){throw 'Task absence changed.'}
    foreach($h in $handles){$h.Dispose()}
    $handles.Clear()
    [IO.File]::WriteAllText($rManifest,'different runtime manifest',$utf)
    Assert-GenericRejected {& $module {param($r,$pin,$c,$h) Read-CafeGenericHomeRolloutAtRoot $r $pin $c $h} $root $public $controller $handles} 'artifact manifests do not match'
    Write-Output 'PASS: signed static Home rollout admits only independently approved launcher/task bytes and produces a local protected receipt.'
}finally{
    foreach($h in $handles){$h.Dispose()}
    $rsa.Dispose()
    foreach($file in @($key,$policy,$signature,$rManifest,$bManifest,$bat)){[IO.File]::Delete($file)}
    foreach($d in @($entry,$release,$bootstrap,$inputs,$root,$base)){[IO.Directory]::Delete($d,$false)}
    Remove-Module $module
}
