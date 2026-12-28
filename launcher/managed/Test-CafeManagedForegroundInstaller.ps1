#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$managed=Join-Path $repo 'home-remote\managed'
$installer=Import-Module (Join-Path $PSScriptRoot 'CafeManagedFirstInstall.psm1') -DisableNameChecking -PassThru
$boot=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCoreLaunchProvision.psm1') -DisableNameChecking -PassThru
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$fixture=Join-Path $parent ('CafeForegroundInstaller-'+[guid]::NewGuid().ToString('N'))
$u=[Text.UTF8Encoding]::new($false)
$envBefore=@{Local=$env:LOCALAPPDATA;Test=$env:CAFE_LAUNCHER_TEST_MODE;Managed=$env:CAFE_MANAGED_LAUNCH;Verified=$env:CAFE_SHARED_VERIFIED_PAYLOAD}
function Assert-True([bool]$v,[string]$m){if(-not $v){throw $m}}
function Digest([string]$p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Invoke-FixtureInstall([string]$Root,[string]$UpdateAssets,[ref]$RouteHash){
    & $installer {
        param($root,$runtime,$gen,$public,$pin,$version,$source,$sid,$route)
        Install-CafeFirstCoreAtRoot -Root $root -RuntimeDirectory $runtime -GenerationDirectory $gen -PublisherBytes $public -PublisherPin $pin -Version $version -CanActivate {$true} -ForegroundSource $source -ForegroundOwnerSid $sid -PublishedRouteDigest $route
    } $Root $runtime $generation ([IO.File]::ReadAllBytes($public)) $publisher $version $UpdateAssets $sid $RouteHash
}
function Invoke-FixtureEncodedRoute([string]$Code,[string]$Working,[string]$Local,[string]$Receipt){
    $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Code))
    $start=[Diagnostics.ProcessStartInfo]::new($exe,('-NoLogo -NoProfile -NonInteractive -STA -EncodedCommand '+$encoded))
    $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.WorkingDirectory=$Working
    $start.EnvironmentVariables['LOCALAPPDATA']=$Local
    $start.EnvironmentVariables['CAFE_TOOL_FIXTURE_RECEIPT']=$Receipt
    $p=[Diagnostics.Process]::Start($start)
    try{
        if(-not $p.WaitForExit(10000)){try{$p.Kill()}catch{};throw 'Fixture-only bootstrap did not exit.'}
        return $p.ExitCode
    }finally{$p.Dispose()}
}
try{
    [void][IO.Directory]::CreateDirectory($fixture)
    $runtime=Join-Path $fixture 'runtime';$generation=Join-Path $fixture 'shared-generation'
    $private=Join-Path $fixture 'fixture-only-signing.xml';$public=Join-Path $fixture 'public.xml'
    $otp=New-Object Security.Cryptography.CspParameters(24)
    $otp.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$otp)
    try{
        [IO.File]::WriteAllText($private,$rsa.ToXmlString($true),$u)
        [IO.File]::WriteAllText($public,$rsa.ToXmlString($false),$u)
    }finally{$rsa.Dispose()}
    try{
        $msg=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $repo -OutputDirectory $runtime -SigningKeyPath $private -PublicKeyPath $public
        $null=& $boot {
            param($r,$b,$s,$p)
            New-CafeManagedBootstrapBundle -SourceDirectory $r -OutputDirectory $b -PublicKeyPath $p -SigningKeyPath $s -SharedEntry
        } $repo $generation $private $public
    }finally{[IO.File]::Delete($private)}
    $version=$msg.version;$publisher=Digest $public;$sid='S-1-5-21-111111111-222222222-333333333-1001'
    $defaultBundle=Join-Path $fixture 'bundle-default';$futureBundle=Join-Path $fixture 'bundle-foreground';$bin=Join-Path $fixture 'unsigned-review'
    foreach($choice in @($false,$true)){
        $where=if($choice){$futureBundle}else{$defaultBundle}
        $bundle=& (Join-Path $PSScriptRoot 'New-CafeFleetBundle.ps1') -RuntimeDirectory $runtime -SharedEntryDirectory $generation -PublisherPublicKeyPath $public -IndependentPublisherPin $publisher -ExpectedVersion $version -OutputDirectory $where -IncludeForegroundUpdate:$choice
        Assert-True ($bundle.Status -ceq 'VerifiedBundle' -and $bundle.ForegroundUpdate -eq $choice -and
            $bundle.FileSha256.Count -eq $(if($choice){19}else{16})) 'Closed bundle did not keep default inventory.'
    }
    $built=& (Join-Path $PSScriptRoot 'New-CafeManagedInstaller.ps1') -RuntimeDirectory $runtime -SharedEntryDirectory $generation -PublisherPublicKeyPath $public -IndependentPublisherPin $publisher -ExpectedVersion $version -OutputDirectory $bin -IncludeForegroundUpdate
    Assert-True ($built.Status -ceq 'BuiltUnsigned' -and $built.ForegroundUpdate) 'Future authenticated-setup candidate did not compile.'
    # Metadata only: no installer process, entry point or assembly code executes.
    $a=[Reflection.Assembly]::ReflectionOnlyLoad([IO.File]::ReadAllBytes($built.Path))
    $constants=$a.GetType('SetupPayload').GetField('ProvisionForeground',[Reflection.BindingFlags]'NonPublic,Static')
    Assert-True ($constants.GetRawConstantValue() -eq $true -and @($a.GetManifestResourceNames()).Count -eq 19) 'Compiled profile/closed resource count does not match.'

    $env:CAFE_LAUNCHER_TEST_MODE=$null;$env:CAFE_MANAGED_LAUNCH=$null;$env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
    $defaultLocal=Join-Path $fixture 'default-profile'
    $defaultRoot=Join-Path $defaultLocal 'CafeLauncher\Managed'
    $env:LOCALAPPDATA=$defaultLocal
    [void][IO.Directory]::CreateDirectory($defaultLocal)
    $defaultRoute=$null
    Assert-True ((Invoke-FixtureInstall $defaultRoot '' ([ref]$defaultRoute)) -ceq 'Installed') 'Disposable default install failed.'
    $defaultEntry=Join-Path $defaultRoot 'entry\cafe.bat'
    Assert-True ((Digest $defaultEntry) -ceq $defaultRoute -and -not [IO.Directory]::Exists((Join-Path $defaultRoot 'foreground'))) 'Default route changed or acquired the updater.'
    Assert-True ((Invoke-FixtureInstall $defaultRoot $futureBundle ([ref]$defaultRoute)) -ceq 'AlreadyProvisioned' -and (Digest $defaultEntry) -ceq $defaultRoute) 'Existing default install was overwritten.'
    $local=Join-Path $fixture 'opted-in-profile'
    $root=Join-Path $local 'CafeLauncher\Managed'
    [void][IO.Directory]::CreateDirectory($local)
    $env:LOCALAPPDATA=$local
    $route=$null
    Assert-True ((Invoke-FixtureInstall $root $futureBundle ([ref]$route)) -ceq 'Installed') 'Disposable opt-in install failed.'
    $entry=Join-Path $root 'entry\cafe.bat'
    $stable=Digest (Join-Path $root 'entry\verified-cafe.bat')
    $resolver=Digest (Join-Path $generation 'Resolve-CafeSharedEntry.ps1')
    $plan=& $provision {
        param($source,$sid,$pub,$res,$bat)
        New-CafeManagedForegroundPlan -AuthenticatedSourceRoot $source -OwnerSid $sid -PublisherPin $pub -ResolverPin $res -StableLauncherPin $bat
    } $futureBundle $sid $publisher $resolver $stable
    Assert-True (($route -ceq $plan.RouterSha256) -and ((Digest $entry) -ceq $route) -and
        (Test-CafeManagedForegroundClosure -Root $root -Plan $plan)) 'Generated route or installed helper bytes diverged.'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $root ('versions\'+$version+'\HomeRemote.ps1')))) 'Home Agent unexpectedly provisioned.'

    # Use a second disposable closure with a harmless launcher stub. Only in
    # this fixture replace known-folder lookup after decoding the generated route.
    $spy=Join-Path $futureBundle 'launcher\managed\CafeManagedCoreLaunchUpdate.psm1'
    [IO.File]::WriteAllText($spy,@'
function Start-CafeManagedCoreWithUpdate([string]$OwnerSid,[string]$IndependentPublisherPin,[string]$StableResolverPin,[string]$StableLauncherSha256,[string]$IndependentStageScriptSha256){
 [IO.File]::WriteAllText($env:CAFE_TOOL_FIXTURE_RECEIPT,($OwnerSid+'|'+$IndependentPublisherPin+'|'+$StableResolverPin+'|'+$StableLauncherSha256+'|'+$IndependentStageScriptSha256))
 [pscustomobject]@{Status='Closed'}
}
Export-ModuleMember -Function Start-CafeManagedCoreWithUpdate
'@,$u)
    $spyPlan=& $provision {
        param($source,$sid,$pub,$res,$bat)
        New-CafeManagedForegroundPlan -AuthenticatedSourceRoot $source -OwnerSid $sid -PublisherPin $pub -ResolverPin $res -StableLauncherPin $bat
    } $futureBundle $sid $publisher $resolver $stable
    $spyLocal=Join-Path $fixture 'route-fixture-profile'
    $spyRoot=Join-Path $spyLocal 'CafeLauncher\Managed\foreground'
    foreach($leaf in $spyPlan.Files.Keys){
        $target=Join-Path $spyRoot $leaf
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        [IO.File]::WriteAllBytes($target,$spyPlan.Files[$leaf])
    }
    $match=[regex]::Match([Text.Encoding]::ASCII.GetString($spyPlan.Router),' -EncodedCommand ([A-Za-z0-9+/=]+)\r\n')
    $originalCode=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($match.Groups[1].Value))
    $fixtureCode=$originalCode.Replace("[Environment]::GetFolderPath('LocalApplicationData')",'$env:LOCALAPPDATA')
    Assert-True ($fixtureCode -cne $originalCode) 'Fixture-only known-folder substitution did not occur.'
    $receipt=Join-Path $fixture 'spy-result.txt'
    Assert-True ((Invoke-FixtureEncodedRoute $fixtureCode $fixture $spyLocal $receipt) -eq 0) 'Pinned closure did not invoke fixture controller.'
    $expected=@($sid,$publisher,$resolver,$stable,$spyPlan.Pins['launcher\managed\Stage-CafeManagedCoreLaunchUpdate.ps1']) -join '|'
    Assert-True ([IO.File]::ReadAllText($receipt) -ceq $expected) 'Wrong owner/runtime/stage input reached the pinned controller.'
    [IO.File]::Delete($receipt)
    [IO.File]::AppendAllText((Join-Path $spyRoot 'home-remote\managed\CafeManagedGitHub.psm1'),'# tampered fixture')
    Assert-True ((Invoke-FixtureEncodedRoute $fixtureCode $fixture $spyLocal $receipt) -eq 31 -and -not [IO.File]::Exists($receipt)) 'Tampered dependency was allowed to execute.'
    'PASS: default 16/foreground 19 closed assets, optional native build metadata, pending opt-in route, installed-pilot refusal, actual SHA-bound router and tamper refusal.'
}finally{
    $env:LOCALAPPDATA=$envBefore.Local;$env:CAFE_LAUNCHER_TEST_MODE=$envBefore.Test
    $env:CAFE_MANAGED_LAUNCH=$envBefore.Managed;$env:CAFE_SHARED_VERIFIED_PAYLOAD=$envBefore.Verified
    if([IO.Directory]::Exists($fixture)){
        $i=Get-Item -LiteralPath $fixture -Force
        if($i.Parent.FullName -ine $parent -or $i.Name -cnotmatch '^CafeForegroundInstaller-[a-f0-9]{32}$' -or
           ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing to clean outside disposable fixture.'}
        Remove-Item -LiteralPath $i.FullName -Recurse -Force
    }
}
