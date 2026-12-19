#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerApproval.psm1') -Force -PassThru
$base=Join-Path ([IO.Path]::GetTempPath()) ('CafeLocalHomeApproval-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $base 'Managed'
$entry=Join-Path $root 'entry'
$inputs=Join-Path $root 'home-setup-input'
$null=[IO.Directory]::CreateDirectory($entry)
$null=[IO.Directory]::CreateDirectory($inputs)
$launcher=Join-Path $base 'cafe (4).bat'
$exe=Join-Path $entry 'CafeManagedUpdateHost.exe'
$key=Join-Path $entry 'home-setup-publisher.xml'
$manifest=Join-Path $entry 'home-setup-controller.json'
$sig=Join-Path $entry 'home-setup-controller.sig'
$approval=Join-Path $inputs 'home-setup-policy.json'
$approvalSig=Join-Path $inputs 'home-setup-policy.sig'
$utf=[Text.UTF8Encoding]::new($false)
$owner='S-1-5-21-101-102-103-1001'
$rsa=[Security.Cryptography.RSACng]::new(3072)
function Set-FixtureDocument($Value,[string]$Document,[string]$Signature){
    $bytes=$utf.GetBytes((ConvertTo-Json $Value -Compress))
    [IO.File]::WriteAllBytes($Document,$bytes)
    [IO.File]::WriteAllBytes($Signature,$rsa.SignData($bytes,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
}
function Read-FixtureApproval([string]$Sid=$owner){
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        return (& $module {param($r,$pin,$s,$held) Read-CafeHomeLocalApprovalAtRoot $r $pin $s $held} $root $publisher $Sid $handles)
    }finally{foreach($h in $handles){$h.Dispose()}}
}
function Assert-ApprovalReject([scriptblock]$Check,[string]$Reason) {
    $exception=$null
    try {$null=& $Check} catch {$exception=$_.Exception.Message}
    if($exception -notlike ('*'+$Reason+'*')){throw "Wrong rejection: expected '$Reason', got '$exception'."}
}
try{
    [IO.File]::WriteAllBytes($key,$utf.GetBytes($rsa.ToXmlString($false)))
    $publisher=(Get-FileHash -LiteralPath $key -Algorithm SHA256).Hash.ToLowerInvariant()
    $sentinel=[byte[]]@(0x4d,0x5a,5,9)
    [IO.File]::WriteAllBytes($exe,$sentinel)
    $controller=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    $m=[ordered]@{schema=1;scope='CafeHomeMigrationController';version='2026.12.19.13';sha256=$controller;bytes=4}
    $p=[ordered]@{schema=1;scope='CafeHomeLocalSetupApproval';ownerSid=$owner;controllerSha256=$controller
        legacyLauncherPath=$launcher;legacyLauncherSha256=('a'*64);legacySignInArgumentsSha256=('b'*64)
        runtimeVersion='2026.12.19.13';homeBootstrapManifestSha256=('c'*64)}
    Set-FixtureDocument $m $manifest $sig
    Set-FixtureDocument $p $approval $approvalSig
    $result=Read-FixtureApproval
    if($result.OwnerSid -cne $owner -or $result.Legacy -cne $launcher -or $result.ControllerSha256 -cne $controller -or
       $result.Release -cne (Join-Path $inputs 'release') -or $result.Bootstrap -cne (Join-Path $inputs 'bootstrap')){
        throw 'Valid approval did not preserve its exact pins and fixed paths.'
    }
    Assert-ApprovalReject {Read-FixtureApproval 'S-1-5-21-101-102-103-1002'} 'Unexpected native Home approval policy.'
    [IO.File]::WriteAllBytes($exe, [byte[]]@(0x4d,0x5a,5,10))
    Assert-ApprovalReject {Read-FixtureApproval} 'Native controller bytes mismatch.'
    [IO.File]::WriteAllBytes($exe,$sentinel)
    [IO.File]::AppendAllText($approval,' ',$utf)
    Assert-ApprovalReject {Read-FixtureApproval} 'signature mismatch'
    $p['releaseDirectory']='C:\not-permitted'
    Set-FixtureDocument $p $approval $approvalSig
    Assert-ApprovalReject {Read-FixtureApproval} 'Unexpected approval properties.'
    $p.Remove('releaseDirectory')
    $p.legacyLauncherPath=Join-Path $root 'bad\cafe.bat'
    Set-FixtureDocument $p $approval $approvalSig
    Assert-ApprovalReject {Read-FixtureApproval} 'Unexpected native Home approval policy.'
    Write-Output 'PASS: detached Home approval requires the exact host, owner, verified pins and fixed local artifact paths.'
}finally{
    $rsa.Dispose()
    foreach($file in @($exe,$key,$manifest,$sig,$approval,$approvalSig)){[IO.File]::Delete($file)}
    foreach($d in @($entry,$inputs,$root,$base)){[IO.Directory]::Delete($d,$false)}
    Remove-Module $module
}
