#Requires -Version 5.1
$ErrorActionPreference='Stop'
$src=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($src,[ref]$tokens,[ref]$errors)
if($errors){throw 'HomeRemote.ps1 does not parse.'}
foreach($fn in @('Test-HomeManagedSafeItem','Open-HomeManagedSetupInput','Read-HomeManagedSetupInput','Get-HomeManagedSetupDigest','Get-HomeManagedSetupApproval')){
    $node=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn},$true)
    if(-not $node){throw ('Missing setup test boundary: '+$fn)}
    . ([scriptblock]::Create($node.Extent.Text))
}
$settings=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeRemoteSettings'},$true)
if(-not $settings.Extent.Text.Contains('$switchManaged.Text=''Switch to managed Cafe''') -or
   -not $settings.Extent.Text.Contains('Start-HomeManagedSetupFromSettings $LauncherPath')){throw 'The local Settings action is not wired.'}
$launcher=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Start-HomeManagedSetupFromSettings'},$true)
if(-not $launcher.Extent.Text.Contains('[Diagnostics.ProcessStartInfo]::new($exe,''--home-migrate'')') -or
   -not $launcher.Extent.Text.Contains('InstallerNotAvailable')){throw 'Installer does not use the fixed local migration route.'}
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('CafeHomeSetupApproval-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($tmp)
$utf=[Text.UTF8Encoding]::new($false)
$key=Join-Path $tmp 'home-setup-publisher.xml'
$meta=Join-Path $tmp 'home-setup-controller.json'
$sig=Join-Path $tmp 'home-setup-controller.sig'
$fake=Join-Path $tmp 'CafeManagedUpdateHost.exe'
$rsa=[Security.Cryptography.RSACng]::new(3072)
function Save-FixturePolicy([string]$Scope) {
    $record=@{schema=1;scope=$Scope;version='2026.12.19.13';sha256=(Get-FileHash -LiteralPath $fake).Hash.ToLowerInvariant();bytes=(Get-Item -LiteralPath $fake).Length}
    $bytes=$utf.GetBytes(($record|ConvertTo-Json -Compress))
    [IO.File]::WriteAllBytes($meta,$bytes)
    [IO.File]::WriteAllBytes($sig,$rsa.SignData($bytes,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
}
function Assert-Approval([bool]$Allowed,[string]$Pin) {
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $match=$null
        try{$match=Get-HomeManagedSetupApproval $tmp $Pin $handles}catch{}
        if([bool]($match -ceq $fake) -ne $Allowed){throw 'Home setup approval did not match the expected decision.'}
        if($Allowed -and $handles.Count -ne 4){throw 'A verified file was not held through launch authorization.'}
    }finally{foreach($handle in $handles){$handle.Dispose()}}
}
try{
    [IO.File]::WriteAllText($key,$rsa.ToXmlString($false),$utf)
    [IO.File]::WriteAllBytes($fake,[byte[]](1,2,3,4))
    $pin=(Get-FileHash -LiteralPath $key).Hash.ToLowerInvariant()
    Save-FixturePolicy 'CafeHomeMigrationController'
    Assert-Approval $true $pin
    Assert-Approval $false ('0'*64)
    [IO.File]::WriteAllBytes($fake,[byte[]](1,2,3,5))
    Assert-Approval $false $pin
    Save-FixturePolicy 'InternetCafeSetup'
    Assert-Approval $false $pin
    Save-FixturePolicy 'CafeHomeMigrationController'
    [IO.File]::Delete($sig)
    Assert-Approval $false $pin
    'PASS: local setup control, exact signed purpose, held bytes, wrong publisher, changed EXE and missing signature refusal.'
}finally{
    $rsa.Dispose()
    foreach($f in @($key,$meta,$sig,$fake)){[IO.File]::Delete($f)}
    [IO.Directory]::Delete($tmp,$false)
}