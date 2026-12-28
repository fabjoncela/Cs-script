
# Windows PS5.1 fixture: production BAT header + harmless test body; no installed code runs.
$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$orig=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$utf8=[Text.UTF8Encoding]::new($false)
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeSharedEntry-Fixture-'+[guid]::NewGuid().ToString('N')
$root=Join-Path $temp $name
$local=Join-Path $root 'profile'
$store=Join-Path $local 'CafeLauncher\Managed'
$bootstrap=Join-Path $store 'shared-bootstrap'
$trigger=Join-Path $root 'entry-result.txt'
$policy=Join-Path $store 'shared-launch.json'
$null=[IO.Directory]::CreateDirectory($bootstrap)
$oldLocal=$env:LOCALAPPDATA
function Assert($condition,[string]$message){if(-not $condition){throw $message}}
function Run-Entry([string]$bat,[bool]$TestMode) {
    [IO.File]::Delete($trigger)
    $p=[Diagnostics.ProcessStartInfo]::new()
    $p.FileName=Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
    $p.Arguments='/d /v:off /s /c ""'+$bat+'""'
    $p.UseShellExecute=$false;$p.CreateNoWindow=$true
    $p.EnvironmentVariables['LOCALAPPDATA']=$local
    $p.EnvironmentVariables['TEMP']=$root
    $p.EnvironmentVariables['CAFE_ENTRY_FIXTURE']=$trigger
    if($TestMode){$p.EnvironmentVariables['CAFE_LAUNCHER_TEST_MODE']='1'}
    else{$p.EnvironmentVariables.Remove('CAFE_LAUNCHER_TEST_MODE')}
    $process=[Diagnostics.Process]::Start($p)
    try{if(-not $process.WaitForExit(10000)){throw 'Fixture entry did not exit.'}}
    finally{$process.Dispose()}
    if([IO.File]::Exists($trigger)){return [IO.File]::ReadAllText($trigger)}
}
try{
    $mark='# POWERSHELL_GUI'+[char]13+[char]10
    $prefix=$orig.Substring(0,$orig.IndexOf($mark)+$mark.Length)
    # Keep the real routing implementation; replace only the final GUI-error presentation.
    $prefix=[regex]::Replace($prefix,'(?s)try \{ Add-Type -AssemblyName System\.Windows\.Forms; \[void\]\[System\.Windows\.Forms\.MessageBox\]::Show\(\$msg,''CafeLauncher Startup Error''\) \} catch \{\}','')
    $body='[IO.File]::WriteAllText($env:CAFE_ENTRY_FIXTURE,[IO.Path]::GetFileName($env:CAFE_SCRIPT))'
    $regular=Join-Path $root 'cafe.bat'
    $renamed=Join-Path $root 'Cafe (2).bat'
    foreach($bat in @($regular,$renamed)){[IO.File]::WriteAllText($bat,$prefix+$body,$utf8)}
    Copy-Item -LiteralPath (Join-Path $repo 'cafe-test.bat') -Destination $root
    Assert ((Run-Entry $regular $false) -ceq 'cafe.bat') 'Unprovisioned fresh entry should retain the legacy mode.'
    Assert ((Run-Entry $renamed $false) -ceq 'Cafe (2).bat') 'Unprovisioned duplicate entry changed behavior.'
    [IO.File]::WriteAllText($policy,'{}',$utf8)
    Assert (-not (Run-Entry $renamed $false)) 'A provisioned broken entry ran the duplicate payload.'
    Assert ((Run-Entry (Join-Path $root 'cafe-test.bat') $false) -ceq 'cafe.bat') 'Test wrapper consulted the managed selector.'
    $gen1=[regex]::Match($orig,('\x24pin=''([a-f0-9]{64})''')).Groups[1].Value
    Assert ($gen1.Length -eq 64) 'Missing first entry generation pin.'
    $resolverPath=Join-Path $bootstrap ($gen1+'.ps1')
    [IO.File]::WriteAllText($resolverPath,'throw "tampered module ran"',$utf8)
    Assert (-not (Run-Entry $regular $false)) 'Substituted bootstrap permitted a legacy fallback.'
    $err=Get-Content -LiteralPath (Join-Path $root 'CafeLauncher-startup-error.log') -Raw
    Assert ($err -like '*could not be verified*' -and $err -notlike '*tampered module ran*') 'Unverified resolver was executed.'

    $resolverSource=Join-Path $PSScriptRoot 'Resolve-CafeSharedEntry.ps1'
    $coreSource=Join-Path $repo 'home-remote/managed/CafeManagedCore.psm1'
    $coreCode=[IO.File]::ReadAllText($coreSource).Replace((([string][char]13)+[char]10),[string][char]10)
    $resolverCode=[IO.File]::ReadAllText($resolverSource).Replace((([string][char]13)+[char]10),[string][char]10)
    [IO.File]::WriteAllText($resolverPath,$resolverCode,$utf8)
    $core1=[regex]::Match($resolverCode,('\x24corePin=''([a-f0-9]{64})''')).Groups[1].Value
    Assert ($core1.Length -eq 64) 'Missing first Core generation pin.'
    [IO.File]::WriteAllText((Join-Path $bootstrap ($core1+'.psm1')),$coreCode,$utf8)
    function Install-FixtureGeneration([string]$Extension,[string]$Value){
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($Value))).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        [IO.File]::WriteAllText((Join-Path $bootstrap ($digest+$Extension)),$Value,$utf8)
        return $digest
    }
    $env:LOCALAPPDATA=$local
    $keyPath=Join-Path $store 'publisher-key.xml'
    [IO.File]::WriteAllText($keyPath,'fixture only, not a signing key',$utf8)
    $key=(Get-FileHash -Algorithm SHA256 -LiteralPath $keyPath).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText($policy,('{"schema":1,"distribution":"HomePC","publisherKeySha256":"'+$key+'"}'),$utf8)
    $settings=Join-Path ([IO.Path]::GetDirectoryName($store)) 'DeviceSettings.json'
    [IO.File]::WriteAllText($settings,'{"Environment":"InternetCafe"}',$utf8)
    Assert (-not (Run-Entry $regular $false)) 'Internet Cafe was routed to a Home bundle.'
    $err=Get-Content -LiteralPath (Join-Path $root 'CafeLauncher-startup-error.log') -Raw
    Assert ($err -like '*device mode does not match*') 'Internet Cafe lacked an explicit distribution blocker.'
    [IO.File]::WriteAllText($settings,'{"Environment":"HomePC"}',$utf8)
    $homeMarker=Join-Path $store 'migration.json'
    [IO.File]::WriteAllText($homeMarker,('{"schema":1,"publisherKeySha256":"'+('0'*64)+'"}'),$utf8)
    Assert (-not (Run-Entry $regular $false)) 'Launch marker also opted into Home migration.'
    $err=Get-Content -LiteralPath (Join-Path $root 'CafeLauncher-startup-error.log') -Raw
    Assert ($err -like '*not Home Remote migration approval*') 'Independent Home trust gate was not used.'
    [IO.File]::WriteAllText($homeMarker,('{"schema":1,"publisherKeySha256":"'+$key+'"}'),$utf8)
    Assert (-not (Run-Entry $regular $false)) 'A missing verified current version fell back to portable.'
    $err=Get-Content -LiteralPath (Join-Path $root 'CafeLauncher-startup-error.log') -Raw
    Assert ($err -like '*No confirmed managed release*') 'Trusted resolver did not run via the original entry.'
    $commitPrefix='{"schema":2,"publisherKeySha256":"'+$key+'","homeRouteIntentSha256":"'
    [IO.File]::WriteAllText($homeMarker,($commitPrefix+('a'*64)+'"}'),$utf8)
    Assert (-not (Run-Entry $regular $false)) 'Home commit did not require a verified active version.'
    $err=Get-Content -LiteralPath (Join-Path $root 'CafeLauncher-startup-error.log') -Raw
    Assert ($err -like '*No confirmed managed release*') 'Original entry did not accept the bound Home commit format.'
    [IO.File]::WriteAllText($homeMarker,($commitPrefix+('G'*64)+'"}'),$utf8)
    Assert (-not (Run-Entry $regular $false)) 'Malformed Home commit was accepted.'
    $err=Get-Content -LiteralPath (Join-Path $root 'CafeLauncher-startup-error.log') -Raw
    Assert ($err -like '*not Home Remote migration approval*') 'Malformed Home commit did not fail closed.'

    # Exercise the real BAT header against signed core-only releases and a blank profile.
    [IO.File]::Delete($settings)
    [IO.File]::Delete($homeMarker)
    $signer=[Security.Cryptography.RSA]::Create(2048)
    $privateKey=Join-Path $root 'fixture-signing.xml'
    try{
        [IO.File]::WriteAllText($keyPath,$signer.ToXmlString($false),$utf8)
        [IO.File]::WriteAllText($privateKey,$signer.ToXmlString($true),$utf8)
    }finally{$signer.Dispose()}
    $key=(Get-FileHash -Algorithm SHA256 -LiteralPath $keyPath).Hash.ToLowerInvariant()
    $bootstrapModule=Import-Module (Join-Path $repo 'home-remote/managed/CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force -PassThru
    $signedGeneration=Join-Path $root 'shared-generation'
    $generation=& $bootstrapModule {param($r,$out,$priv,$pub)
        New-CafeManagedBootstrapBundle -SharedEntry -SourceDirectory $r -OutputDirectory $out -SigningKeyPath $priv -PublicKeyPath $pub
    } $repo $signedGeneration $privateKey $keyPath
    Assert ($generation.profile -ceq 'shared-entry' -and $generation.files.Count -eq 2) 'Shared installer signed more than the two exact bootstrap files.'
    $installed=& $bootstrapModule {param($loc,$bundle,$finger) Install-CafeSharedEntryAtRoot $loc $bundle $finger} $store $signedGeneration $key
    Assert ($installed.Status -ceq 'GenerationReady' -and $installed.ResolverSha256 -ceq $gen1 -and $installed.CoreSha256 -ceq $core1) 'Signed installer did not verify the generation and existing publisher.'
    Assert (-not (Test-Path -LiteralPath (Join-Path $store 'current.json'))) 'Generation provisioning must not activate a package.'
    $resolverAsset=Join-Path $signedGeneration 'Resolve-CafeSharedEntry.ps1'
    [IO.File]::AppendAllText($resolverAsset,'# changed between build and install')
    $rejected=$false
    try{$null=& $bootstrapModule {param($loc,$bundle,$finger) Install-CafeSharedEntryAtRoot $loc $bundle $finger} $store $signedGeneration $key}catch{$rejected=$true}
    Assert $rejected 'Unsigned changes to a generation passed provisioning.'
    [IO.File]::WriteAllText($policy,('{"schema":1,"distribution":"InternetCafe","publisherKeySha256":"'+$key+'"}'),$utf8)
    $producer=Join-Path $repo 'home-remote/managed/Release-Package.ps1'
    Import-Module $coreSource -DisableNameChecking -Force
    $sourceDir=Join-Path $root 'source'
    $null=[IO.Directory]::CreateDirectory($sourceDir)
    $sourceBat=Join-Path $sourceDir 'cafe.bat'
    $crlf=[string][char]13+[string][char]10
    $v1='2026.12.18.70'
    $v2='2026.12.18.71'
    $homeOut=Join-Path $root 'home-signed'
    & $producer -SourceDirectory $repo -OutputDirectory $homeOut -SigningKeyPath $privateKey -PublicKeyPath $keyPath | Out-Null
    $homeParams=@{Root=$store;ManifestPath=(Join-Path $homeOut 'cafe-home-runtime.manifest.json');
        SignaturePath=(Join-Path $homeOut 'cafe-home-runtime.manifest.sig');PackagePath=(Join-Path $homeOut 'cafe-home-runtime.zip')}
    Assert ((Stage-CafeManagedRelease @homeParams -CoreOnly).Status -ceq 'InvalidRelease') 'Internet Cafe accepted a real signed Home bundle.'
    foreach($v in @($v1,$v2)){
        $runtimePrefix=$prefix
        if($v -ceq $v2){
            $core2=Install-FixtureGeneration '.psm1' ($coreCode+[char]10+'# reviewed v2 core')
            $gen2=Install-FixtureGeneration '.ps1' ($resolverCode.Replace($core1,$core2))
            Assert ($gen2 -cne $gen1) 'The second release must use a genuinely different resolver.'
            $runtimePrefix=$prefix.Replace($gen1,$gen2)
        }
        $releasePrefix=$runtimePrefix+'# CAFE_RELEASE='+$v+$crlf+'# CAFE_HOME_REMOTE_V1'+$crlf+'# CAFE_SHARED_MANAGED_V1'+$crlf
        $runBody=$body.Replace('[IO.Path]::GetFileName($env:CAFE_SCRIPT)',("'verified "+$v+"'"))
        [IO.File]::WriteAllText($sourceBat,($releasePrefix+$runBody+$crlf),$utf8)
        $out=Join-Path $root ('signed-'+$v)
        $built=& $producer -CoreOnly -SourceDirectory $sourceDir -OutputDirectory $out -SigningKeyPath $privateKey -PublicKeyPath $keyPath
        Assert ($built.files.Count -eq 1 -and $built.files[0].name -ceq 'cafe.bat') 'Core package included another file.'
        $params=@{Root=$store;ManifestPath=(Join-Path $out 'cafe-core-runtime.manifest.json');
            SignaturePath=(Join-Path $out 'cafe-core-runtime.manifest.sig');PackagePath=(Join-Path $out 'cafe-core-runtime.zip')}
        $signed= & $producer -CoreOnly -ReleaseDirectory $out -PublicKeyPath $keyPath -ExpectedTag ('cafe-core-runtime-v'+$v)
        Assert ($signed.distribution -ceq 'InternetCafe') 'Distribution was not in the signed manifest.'
        Assert ((Stage-CafeManagedRelease @params).Status -ceq 'InvalidRelease') 'Home verifier accepted the signed core-only bundle.'
        $staged=Stage-CafeManagedRelease @params -CoreOnly
        Assert ($staged.Status -ceq 'Staged' -and -not $staged.AgentPath) 'Failed to stage the real signed core-only package.'
        Assert (-not (Test-Path -LiteralPath (Join-Path $store ('versions\'+$v+'\HomeRemote.ps1')))) 'Staging wrote a Home Agent.'
        Assert ((Switch-CafeManagedRelease -CoreOnly -Root $store -Version $v -IdleCheck {$true}).Status -ceq 'Activated') 'Failed to activate the core-only release.'
        Assert (-not (Run-Entry $renamed $false)) 'Entry ran an unconfirmed release.'
        Assert ((Confirm-CafeManagedRelease -CoreOnly -Root $store -Version $v).Status -ceq 'Confirmed') 'Failed to confirm the core-only release.'
        Assert ((Run-Entry $renamed $false) -ceq ('verified '+$v)) 'First-generation renamed download did not execute the expected verified release.'
        Assert ((Run-Entry $staged.LauncherPath $false) -ceq ('verified '+$v)) 'Current installed launcher did not use its verified resolver generation.'
        Assert ((Get-CafeManagedCurrent -Root $store).Status -ceq 'InvalidCurrent') 'Default Home selector accepted a core-only release.'
    }
    $activeBat=(Get-CafeManagedCurrent -CoreOnly -Root $store).LauncherPath
    [IO.File]::AppendAllText($activeBat,'tampered',$utf8)
    Assert (-not (Run-Entry $renamed $false)) 'Tampered managed core fell back to portable.'
    Assert ((Rollback-CafeManagedRelease -CoreOnly -Root $store -IdleCheck {$true}).Version -ceq $v1) 'Rollback did not restore the verified core.'
    Assert ((Run-Entry $renamed $false) -ceq ('verified '+$v1)) 'First-generation download did not execute the rolled-back build.'
    Assert ((Run-Entry (Join-Path $root 'cafe-test.bat') $false) -ceq 'cafe.bat') 'Test wrapper tried the core-only path.'
    [IO.File]::WriteAllText($policy,('{"schema":1,"distribution":"HomePC","publisherKeySha256":"'+$key+'"}'),$utf8)
    [IO.File]::WriteAllText($settings,'{"Environment":"HomePC"}',$utf8)
    [IO.File]::WriteAllText($homeMarker,('{"schema":1,"publisherKeySha256":"'+$key+'"}'),$utf8)

    # Isolate only signed-core selection; no key creation or launching verified test payload.
    $version='2026.12.18.1'
    $dir=Join-Path $store ('versions\'+$version)
    $null=[IO.Directory]::CreateDirectory($dir)
    $fixtureBat=Join-Path $dir 'cafe.bat'
    [IO.File]::WriteAllText($fixtureBat,('@echo off'+[char]13+[char]10+'# CAFE_SHARED_MANAGED_V1'+[char]13+[char]10),$utf8)
    $fixtureDigest=(Get-FileHash -Algorithm SHA256 -LiteralPath $fixtureBat).Hash.ToLowerInvariant()
    $source=[IO.File]::ReadAllText($resolverPath)
    $selectionPattern='(?ms)^    \$selection=& \$verifiedModule \{.*?^    \} \$Root \$coreOnly\r?$'
    Assert ([regex]::Matches($source,$selectionPattern).Count -eq 1) 'Find the selection seam for offline fixtures.'
    $source=[regex]::Replace($source,$selectionPattern,'    $selection=$$FixtureSelection')
    $FixtureSelection=[pscustomobject]@{Status='Active';Confirmed=$true;Version=$version;LauncherPath=$fixtureBat;LauncherSha256=$fixtureDigest}
    $resolved=& ([scriptblock]::Create($source)) -Root $store
    try{
        Assert ($resolved.Path -ieq $fixtureBat -and $resolved.Session.CanWrite) 'Verified target did not own the GUI lifetime lease.'
        $blocked=$false
        try{$extra=& ([scriptblock]::Create($source)) -Root $store;if($extra){$extra.Session.Dispose()}}catch{$blocked=$true}
        Assert $blocked 'Second entry acquired the same GUI session.'
    }finally{$resolved.Session.Dispose()}
    $FixtureSelection.LauncherSha256='0'*64
    $rejected=$false
    try{$null=& ([scriptblock]::Create($source)) -Root $store}catch{$rejected=$true}
    Assert $rejected 'The launcher accepted bytes different from the signed hash.'
    'PASS: genuine BAT entry routing, renamed duplicates, test bypass, bootstrap pinning, missing provisioned release and exclusive shared session and signed Internet Cafe staging, mode separation and rollback.'
}finally{
    $env:LOCALAPPDATA=$oldLocal
    $directory=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($directory -and $directory.Name -ceq $name -and $directory.Parent.FullName.TrimEnd('\') -ieq $temp -and ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $directory.FullName -Recurse -Force
    }
}
