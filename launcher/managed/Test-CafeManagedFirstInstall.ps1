#Requires -Version 5.1
# Offline Windows fixture. Never opens the real Cafe app, Desktop or user store.
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$installer=Import-Module (Join-Path $PSScriptRoot 'CafeManagedFirstInstall.psm1') -DisableNameChecking -Force -PassThru
$bootstrap=Import-Module (Join-Path $repo 'home-remote/managed/CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force -PassThru
$core=Import-Module (Join-Path $repo 'home-remote/managed/CafeManagedCore.psm1') -DisableNameChecking -Force -PassThru
$producer=Join-Path $repo 'home-remote/managed/Release-Package.ps1'
$name='CafeFirstInstallFixture-'+[guid]::NewGuid().ToString('N')
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$fixture=Join-Path $temp $name
$local=Join-Path $fixture 'profile'
$parent=Join-Path $local 'CafeLauncher'
$root=Join-Path $parent 'Managed'
$null=[IO.Directory]::CreateDirectory($parent)
$origin=$env:LOCALAPPDATA
$testMode=$env:CAFE_LAUNCHER_TEST_MODE
$managedMode=$env:CAFE_MANAGED_LAUNCH
$verifiedPayload=$env:CAFE_SHARED_VERIFIED_PAYLOAD
$v1='2026.12.19.71'
$v2='2026.12.19.72'
$encoding=[Text.UTF8Encoding]::new($false)
$flag=Join-Path $fixture 'result.txt'
function Assert($s,[string]$m){if(-not $s){throw $m}}
function Assert-Refused([scriptblock]$Action,[string]$Reason){
    $problem=''
    try{$null=& $Action}catch{$problem=$_.Exception.Message}
    Assert ($problem -like $Reason) ('Unexpected install result: '+$problem)
    Assert (-not [IO.Directory]::Exists($root)) 'Failed attempt published a managed root.'
}
function Run-Launcher([string]$File){
    [IO.File]::Delete($flag)
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
    $info.Arguments='/d /v:off /s /c ""'+$File+'""'
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.EnvironmentVariables['LOCALAPPDATA']=$local
    $info.EnvironmentVariables['TEMP']=$fixture
    $info.EnvironmentVariables['CAFE_FIRST_INSTALL_FIXTURE']=$flag
    $p=[Diagnostics.Process]::Start($info)
    try{if(-not $p.WaitForExit(15000)){throw 'Harmless BAT fixture did not exit.'}}finally{$p.Dispose()}
    if([IO.File]::Exists($flag)){[IO.File]::ReadAllText($flag)}
}
function Invoke-Setup($release,$pin,$version,$idle){
    & $installer {
        param($root,$release,$bundle,$key,$pin,$version,$idle)
        Install-CafeFirstCoreAtRoot -Root $root -RuntimeDirectory $release -GenerationDirectory $bundle `
            -PublisherBytes $key -PublisherPin $pin -Version $version -CanActivate $idle
    } $root $release $bundle $publicBytes $pin $version $idle
}
try{
    $env:LOCALAPPDATA=$local
    $env:CAFE_LAUNCHER_TEST_MODE=$null
    $env:CAFE_MANAGED_LAUNCH=$null
    $env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
    $public=Join-Path $fixture 'fixture-publisher.xml'
    $private=Join-Path $fixture 'fixture-not-for-production.xml'
    $key=[Security.Cryptography.RSA]::Create(2048)
    try{
        [IO.File]::WriteAllText($public,$key.ToXmlString($false),$encoding)
        [IO.File]::WriteAllText($private,$key.ToXmlString($true),$encoding)
    }finally{$key.Dispose()}
    $publicBytes=[IO.File]::ReadAllBytes($public)
    $pin=(Get-FileHash -LiteralPath $public -Algorithm SHA256).Hash.ToLowerInvariant()
    $bundle=Join-Path $fixture 'generation'
    $null=& $bootstrap {
        param($source,$bundle,$private,$public)
        New-CafeManagedBootstrapBundle -SharedEntry -SourceDirectory $source -OutputDirectory $bundle -SigningKeyPath $private -PublicKeyPath $public
    } $repo $bundle $private $public
    $crlf="`r`n"
    $lava=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
    $stop=$lava.IndexOf('# POWERSHELL_GUI'+$crlf)
    Assert ($stop -gt 0) 'Production BAT marker missing.'
    $header=$lava.Substring(0,$stop+('# POWERSHELL_GUI'+$crlf).Length)
    $header=[regex]::Replace($header,'(?s)try \{ Add-Type -AssemblyName System\.Windows\.Forms; \[void\]\[System\.Windows\.Forms\.MessageBox\]::Show\(\$msg,''CafeLauncher Startup Error''\) \} catch \{\}','')
    $portable=Join-Path $fixture 'Cafe (4).bat'
    [IO.File]::WriteAllText($portable,$header+'[IO.File]::WriteAllText($env:CAFE_FIRST_INSTALL_FIXTURE,''portable'')'+$crlf,$encoding)
    $source=Join-Path $fixture 'fixture-source'
    $null=[IO.Directory]::CreateDirectory($source)
    $releases=@{}
    foreach($v in @($v1,$v2)){
        $src=Join-Path $source 'cafe.bat'
        $data=$header+'# CAFE_RELEASE='+$v+$crlf+'# CAFE_SHARED_MANAGED_V1'+$crlf+
            '# CAFE_HOME_REMOTE_V1'+$crlf+'[IO.File]::WriteAllText($env:CAFE_FIRST_INSTALL_FIXTURE,'''+$v+''')'+$crlf
        [IO.File]::WriteAllText($src,$data,$encoding)
        $r=Join-Path $fixture ('release-'+$v)
        $null=& $producer -CoreOnly -SourceDirectory $source -OutputDirectory $r -SigningKeyPath $private -PublicKeyPath $public
        $releases.Add($v,$r)
    }
    Assert ((Run-Launcher $portable) -ceq 'portable') 'Portable baseline not verified.'
    Assert-Refused {Invoke-Setup $releases[$v1] ('0'*64) $v1 {$true}} '*independently approved pin*'
    Assert-Refused {Invoke-Setup $releases[$v1] $pin $v2 {$true}} '*did not match the approved version*'
    $sigPath=Join-Path $releases[$v1] 'cafe-core-runtime.manifest.sig'
    $sig=[IO.File]::ReadAllBytes($sigPath)
    $altered=[byte[]]$sig.Clone()
    $altered[0]=$altered[0] -bxor 1
    [IO.File]::WriteAllBytes($sigPath,$altered)
    Assert-Refused {Invoke-Setup $releases[$v1] $pin $v1 {$true}} '*signed runtime was invalid*'
    [IO.File]::WriteAllBytes($sigPath,$sig)
    $settings=Join-Path $parent 'DeviceSettings.json'
    [IO.File]::WriteAllText($settings,'{"Environment":"HomePC"}',$encoding)
    Assert-Refused {Invoke-Setup $releases[$v1] $pin $v1 {$true}} '*Only Internet Cafe*'
    [IO.File]::Delete($settings)
    Assert ((Invoke-Setup $releases[$v1] $pin $v1 {$false}) -ceq 'DeferredBusy') 'Busy setup ran.'
    Assert ((Run-Launcher $portable) -ceq 'portable') 'Failed install damaged fallback.'
    Assert ((Invoke-Setup $releases[$v1] $pin $v1 {$true}) -ceq 'Installed') 'Signed core installation failed.'
    $entry=Join-Path $root 'entry\cafe.bat'
    Assert ((Run-Launcher $entry) -ceq $v1) 'The installed shortcut target could not launch signed Cafe.'
    Assert ((Run-Launcher $portable) -ceq $v1) 'Renamed BAT did not choose the same signed version.'
    Assert (-not (Test-Path (Join-Path $root "versions\$v1\HomeRemote.ps1"))) 'Internet Cafe staged a Home Agent.'
    Assert ((Invoke-Setup $releases[$v1] $pin $v1 {$true}) -ceq 'AlreadyProvisioned') 'Reinstall replaced the store.'
    $second=& $core {
        param($root,$runtime)
        Stage-CafeManagedRelease -Root $root -CoreOnly -ManifestPath (Join-Path $runtime 'cafe-core-runtime.manifest.json') `
            -SignaturePath (Join-Path $runtime 'cafe-core-runtime.manifest.sig') -PackagePath (Join-Path $runtime 'cafe-core-runtime.zip')
    } $root $releases[$v2]
    Assert ($second.Status -ceq 'Staged') 'Second signed release did not stage.'
    Assert ((& $core {param($r,$v) Switch-CafeManagedRelease -Root $r -CoreOnly -Version $v -IdleCheck {$true}} $root $v2).Status -ceq 'Activated') 'Second release did not activate.'
    Assert ((& $core {param($r,$v) Confirm-CafeManagedRelease -Root $r -CoreOnly -Version $v} $root $v2).Status -ceq 'Confirmed') 'Second release did not confirm.'
    Assert ((Run-Launcher $entry) -ceq $v2) 'Unchanged shortcut target did not follow the updated version.'
    Assert ((& $core {param($r,$v) Rollback-CafeManagedRelease -Root $r -CoreOnly -ExpectedCurrentVersion $v -IdleCheck {$true}} $root $v2).Version -ceq $v1) 'Signed rollback did not restore the first version.'
    Assert ((Run-Launcher $entry) -ceq $v1) 'Unchanged shortcut target did not follow rollback.'
    'PASS: signed first installation, wrong signer/version, tampering, Home exclusion, legacy fallback, genuine BAT entry, signed second-version selection and rollback.'
}finally{
    $env:LOCALAPPDATA=$origin
    $env:CAFE_LAUNCHER_TEST_MODE=$testMode
    $env:CAFE_MANAGED_LAUNCH=$managedMode
    $env:CAFE_SHARED_VERIFIED_PAYLOAD=$verifiedPayload
    $own=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($own -and $own.Name -ceq $name -and $own.Parent.FullName.TrimEnd('\') -ieq $temp -and
       ($own.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $fixture -Recurse -Force}
}
