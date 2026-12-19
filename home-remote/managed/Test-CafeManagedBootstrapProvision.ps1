#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -Force -DisableNameChecking
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeBootstrapProvisionFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
[void][IO.Directory]::CreateDirectory($fixture)
$utf8=[Text.UTF8Encoding]::new($false)
$source=Join-Path $fixture 'source'
$mods=Join-Path $source 'home-remote\managed'
[void][IO.Directory]::CreateDirectory($mods)
$bundle=Join-Path $fixture 'bundle'
$alternate=Join-Path $fixture 'alternate'
$root=Join-Path $fixture 'Managed'
[void][IO.Directory]::CreateDirectory($root)
$public=Join-Path $fixture 'ephemeral-pub.xml'
$private=Join-Path $fixture 'ephemeral-private.xml'
$installedKey=Join-Path $root 'publisher-key.xml'
$metaName='cafe-bootstrap.manifest.json'
$sigName='cafe-bootstrap.manifest.sig'
$testKey=$null
function Assert-True([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function Assert-Failure([scriptblock]$Command,[string]$Pattern){
    try{& $Command | Out-Null}
    catch{if($_.Exception.Message -notlike ('*'+$Pattern+'*')){throw};return}
    throw ('Expected failure: '+$Pattern)
}
function Install-Fixture([string]$From,[string]$Fingerprint) {
    & $module {param($rootDir,$bundleDir,$digest) Install-CafeBootstrapAtRoot $rootDir $bundleDir $digest} $root $From $Fingerprint
}
function Sign-FixtureManifest([byte[]]$Bytes) {
    [IO.File]::WriteAllBytes((Join-Path $bundle $metaName),$Bytes)
    [IO.File]::WriteAllBytes((Join-Path $bundle $sigName),$testKey.SignData($Bytes,[Security.Cryptography.HashAlgorithmName]::SHA256,
        [Security.Cryptography.RSASignaturePadding]::Pkcs1))
}
try{
    $opts=New-Object Security.Cryptography.CspParameters(24)
    $opts.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $testKey=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$opts)
    [IO.File]::WriteAllText($public,$testKey.ToXmlString($false),$utf8)
    [IO.File]::WriteAllText($private,$testKey.ToXmlString($true),$utf8)
    [IO.File]::Copy($public,$installedKey)
    $pin=(Get-FileHash -LiteralPath $public).Hash.ToLowerInvariant()
    $manifest=New-CafeManagedBootstrapBundle -SourceDirectory $repo -OutputDirectory $bundle -PublicKeyPath $public -SigningKeyPath $private
    $wanted=if($manifest.profile -ceq 'open-cafe'){10}else{8}
    Assert-True ($manifest.schema -eq 1 -and $manifest.files.Count -eq $wanted) 'Expected only exact known profile assets.'
    Assert-True ((Get-ChildItem -LiteralPath $bundle -Force).Count -eq $wanted+2) 'No publisher key or other file ships inside the bundle.'
    Assert-True ((Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $public -PublisherKeySha256 $pin).profile -ceq $manifest.profile) 'Offline bundle verifies.'
    Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $public -PublisherKeySha256 ('0'*64)} 'fingerprint mismatch'
    Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $private -PublisherKeySha256 ((Get-FileHash $private).Hash.ToLowerInvariant())} 'Invalid publisher key type'
    Assert-True ((Install-Fixture $bundle $pin).Status -ceq 'Provisioned') 'Validated data atomically published only in disposable bootstrap root.'
    Assert-True ((Install-Fixture $bundle $pin).Status -ceq 'AlreadyProvisioned') 'Identical bootstrap checks idempotently without replacement.'

    # Exercise the actual trusted host verifier and both trigger routes with a
    # mocked dispatch. No native scheduler, process adapter, or feed can run.
    $hostCalls=[Collections.Generic.List[string]]::new()
    $localIdle={param($p) return ($p.EndsWith('\Managed'))}
    $stub={
        param($p,$boot,$trigger,$check)
        $hostCalls.Add($trigger)
        $writeDenied=$false
        try {
            $writer=[IO.FileStream]::new((Join-Path $boot 'CafeManagedCore.psm1'),'Open','Write','None')
            $writer.Dispose()
        } catch [IO.IOException] {$writeDenied=$true}
        if(-not $writeDenied -or -not (& $check $p)){throw 'Trusted dispatch or input closure was not protected.'}
        return [pscustomobject]@{Status='FixtureDispatch'}
    }.GetNewClosure()
    foreach($trigger in @('Startup','Scheduled')){
        $out=& $module {param($p,$finger,$t,$i,$d) Invoke-CafeManagedUpdateHostAtRoot $p $finger $t $i $d} $root $pin $trigger $localIdle $stub
        Assert-True ($out.Status -ceq 'FixtureDispatch') 'Verified host failed to reach its bounded dispatch.'
    }
    Assert-True (($hostCalls -join ',') -ceq 'Startup,Scheduled') 'Each eligible trigger dispatched once.'
    Assert-Failure {& $module {param($p,$i,$d) Invoke-CafeManagedUpdateHostAtRoot $p ('0'*64) 'Startup' $i $d} $root $localIdle $stub} 'fingerprint mismatch'
    $lockedCore=Join-Path $root 'bootstrap\CafeManagedCore.psm1'
    $priorCore=[IO.File]::ReadAllBytes($lockedCore)
    [IO.File]::AppendAllText($lockedCore,'# changed verified dependency',$utf8)
    try{
        Assert-Failure {& $module {param($p,$finger,$i,$d) Invoke-CafeManagedUpdateHostAtRoot $p $finger 'Scheduled' $i $d} $root $pin $localIdle $stub} 'payload integrity'
    }finally{[IO.File]::WriteAllBytes($lockedCore,$priorCore)}
    Assert-True ($hostCalls.Count -eq 2) 'Rejected trust paths reached the lifecycle adapter.'
    $oldTest=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        Assert-True ((Invoke-CafeManagedHomeUpdateHost -PublisherKeySha256 $pin -RunTrigger Startup -LocalRouteIdleCheck {throw 'native policy reached'}).Status -ceq 'Disabled') 'Test mode entered native update host.'
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$oldTest}

    $installedManifest=Join-Path $root ('bootstrap\'+$metaName)
    $before=(Get-FileHash -LiteralPath $installedManifest).Hash
    foreach($entry in $manifest.files){
        $name=$entry.name
        [IO.File]::Copy((Join-Path $repo ('home-remote\managed\'+$name)),(Join-Path $mods $name))
    }
    [IO.File]::Copy((Join-Path $repo 'cafe.bat'),(Join-Path $source 'cafe.bat'))
    [IO.File]::Copy((Join-Path $repo 'home-remote\HomeRemote.ps1'),(Join-Path $source 'home-remote\HomeRemote.ps1'))
    $allowedAlt=Join-Path $mods 'CafeManagedSetup.psm1'
    [IO.File]::AppendAllText($allowedAlt,"# alternate fixture"+[Environment]::NewLine,$utf8)
    $null=New-CafeManagedBootstrapBundle -SourceDirectory $source -OutputDirectory $alternate -PublicKeyPath $public -SigningKeyPath $private
    Assert-Failure {Install-Fixture $alternate $pin} 'cannot be replaced in place'
    Assert-True ((Get-FileHash -LiteralPath $installedManifest).Hash -ceq $before) 'Replacement never overwrites the first installed bundle.'
    $pinSource=Join-Path $mods 'CafeManagedCore.psm1'
    $pinBytes=[IO.File]::ReadAllBytes($pinSource)
    [IO.File]::AppendAllText($pinSource,'# changed core fixture',$utf8)
    Assert-Failure {New-CafeManagedBootstrapBundle -SourceDirectory $source -OutputDirectory (Join-Path $fixture 'bad-pin') -PublicKeyPath $public -SigningKeyPath $private} 'Shared runtime bootstrap pin mismatch'
    [IO.File]::WriteAllBytes($pinSource,$pinBytes)

    # Exercise the bridge format before/after extra files are integrated. Its two pins are mandatory.
    if($manifest.profile -ceq 'base'){
        $first='CafeManagedOpenCafeHandoff.psm1'
        $second='Start-CafeManagedOpenCafeHandoff.ps1'
        [IO.File]::WriteAllText((Join-Path $mods $first),('# inert fixture module'+[char]10),$utf8)
        Assert-Failure {New-CafeManagedBootstrapBundle -SourceDirectory $source -OutputDirectory (Join-Path $fixture 'partial-bridge') -PublicKeyPath $public -SigningKeyPath $private} 'included together'
        [IO.File]::WriteAllText((Join-Path $mods $second),('# inert fixture script'+[char]10),$utf8)
        Assert-Failure {New-CafeManagedBootstrapBundle -SourceDirectory $source -OutputDirectory (Join-Path $fixture 'missing-bridge-pins') -PublicKeyPath $public -SigningKeyPath $private} 'requires both runtime pins'
        foreach($leaf in @($first,$second)){
            $hash=(Get-FileHash -LiteralPath (Join-Path $mods $leaf)).Hash.ToLowerInvariant()
            [IO.File]::AppendAllText((Join-Path $source 'home-remote\HomeRemote.ps1'),([char]10+("'$leaf'='$hash'")+[char]10),$utf8)
        }
        $bridge=New-CafeManagedBootstrapBundle -SourceDirectory $source -OutputDirectory (Join-Path $fixture 'bridge') -PublicKeyPath $public -SigningKeyPath $private
        Assert-True ($bridge.profile -ceq 'open-cafe' -and $bridge.files.Count -eq 10) 'Both exact bridge leaves verify as a closed profile.'
    }

    $metadata=[IO.File]::ReadAllBytes((Join-Path $bundle $metaName))
    $sig=[IO.File]::ReadAllBytes((Join-Path $bundle $sigName))
    $sig[0]=$sig[0] -bxor 1
    [IO.File]::WriteAllBytes((Join-Path $bundle $sigName),$sig)
    Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $public -PublisherKeySha256 $pin} 'signature rejected'
    $sig[0]=$sig[0] -bxor 1
    [IO.File]::WriteAllBytes((Join-Path $bundle $sigName),$sig)
    $changed=Join-Path $bundle 'CafeManagedCore.psm1'
    $original=[IO.File]::ReadAllBytes($changed)
    [IO.File]::AppendAllText($changed,'# corrupted',$utf8)
    Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $public -PublisherKeySha256 $pin} 'payload integrity'
    [IO.File]::WriteAllBytes($changed,$original)
    $extra=Join-Path $bundle 'publisher-key.xml'
    [IO.File]::Copy($public,$extra)
    Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $public -PublisherKeySha256 $pin} 'directory entries'
    [IO.File]::Delete($extra)
    $parentCopy=Join-Path $fixture 'hardlink-source'
    [IO.File]::Move($changed,$parentCopy)
    $null=New-Item -ItemType HardLink -Path $changed -Target $parentCopy
    Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $public -PublisherKeySha256 $pin} 'single-link'
    [IO.File]::Delete($changed)
    [IO.File]::Move($parentCopy,$changed)
    $alias=Join-Path $fixture 'bundle-link'
    try{
        $null=New-Item -ItemType Junction -Path $alias -Target $bundle
        Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $alias -PublicKeyPath $public -PublisherKeySha256 $pin} 'Links'
    }finally{if(Test-Path -LiteralPath $alias){[IO.Directory]::Delete($alias)}}
    $bad=$utf8.GetString($metadata) | ConvertFrom-Json
    $bad.files[0].name='../escape.psm1'
    Sign-FixtureManifest ($utf8.GetBytes(($bad | ConvertTo-Json -Depth 5 -Compress)))
    Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $public -PublisherKeySha256 $pin} 'Invalid bootstrap file declaration'
    $duplicate=$utf8.GetString($metadata).Replace('{"schema":1,','{"schema":1,"schema":1,')
    Sign-FixtureManifest ($utf8.GetBytes($duplicate))
    Assert-Failure {Test-CafeManagedBootstrapBundle -BundleDirectory $bundle -PublicKeyPath $public -PublisherKeySha256 $pin} 'field count'
    [IO.File]::WriteAllBytes((Join-Path $bundle $metaName),$metadata)
    [IO.File]::WriteAllBytes((Join-Path $bundle $sigName),$sig)
    Write-Output 'Trusted bootstrap package and provisioning fixtures passed; no installed files changed.'
}finally{
    if($null -ne $testKey){$testKey.Dispose()}
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
       $item.Name -ceq $ticket -and $item.Parent.FullName.TrimEnd('\','/') -ieq $temp){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
    }
}
