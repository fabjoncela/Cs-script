$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
function Assert-Cafe($condition,[string]$message){if(-not $condition){throw $message}}
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -ErrorAction Stop
$github=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHub.psm1') -PassThru -Force -ErrorAction Stop
$producer=Join-Path $PSScriptRoot 'Release-Package.ps1'
$tmp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeManagedLifecycle-'+[Guid]::NewGuid().ToString('N')
$fixture=Join-Path $tmp $ticket
[void][IO.Directory]::CreateDirectory($fixture)
try{
    $install=Join-Path $fixture 'managed'
    [void][IO.Directory]::CreateDirectory($install)
    $csp=New-Object Security.Cryptography.CspParameters(24)
    $csp.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$csp)
    $keyFile=Join-Path $fixture 'disposable-signing-key.xml'
    $pub=Join-Path $install 'publisher-key.xml'
    try{
        [IO.File]::WriteAllText($keyFile,$rsa.ToXmlString($true))
        [IO.File]::WriteAllText($pub,$rsa.ToXmlString($false))
    }finally{$rsa.Dispose()}
    $out1=Join-Path $fixture 'release-1'
    $manifest1=& $producer -SourceDirectory $repo -OutputDirectory $out1 -SigningKeyPath $keyFile -PublicKeyPath $pub
    $name='cafe-home-runtime'
    $empty=Get-CafeManagedCurrent -Root $install
    Assert-Cafe ($empty.Status -eq 'NoCurrent') 'Provisioning a public key must not select a release.'
    $pair1=@{Root=$install;ManifestPath=(Join-Path $out1 "$name.manifest.json");SignaturePath=(Join-Path $out1 "$name.manifest.sig");PackagePath=(Join-Path $out1 "$name.zip")}
    $stage1=Stage-CafeManagedRelease @pair1
    Assert-Cafe ($stage1.Version -eq $manifest1.version) 'Producer output must be accepted by the independent staging core.'
    Assert-Cafe ((Get-CafeManagedCurrent -Root $install).Status -eq 'NoCurrent') 'Staging must not select a release.'
    $null=Switch-CafeManagedRelease -Root $install -Version $manifest1.version -IdleCheck {return $true}
    $current=Get-CafeManagedCurrent -Root $install
    Assert-Cafe ($current.Status -eq 'Active' -and $current.Version -eq $manifest1.version) 'Initial switch must select the verified pair.'
    $null=Confirm-CafeManagedRelease -Root $install -Version $manifest1.version
    Assert-Cafe ((Get-CafeManagedCurrent -Root $install).Confirmed) 'Health confirmation must be visible to the caller.'

    $source2=Join-Path $fixture 'source-2'
    [void][IO.Directory]::CreateDirectory((Join-Path $source2 'home-remote'))
    Copy-Item -LiteralPath (Join-Path $repo 'home-remote/HomeRemote.ps1') -Destination (Join-Path $source2 'home-remote/HomeRemote.ps1')
    $version=[Version]::Parse($manifest1.version)
    $next='{0}.{1}.{2}.{3}' -f $version.Major,$version.Minor.ToString('00'),$version.Build.ToString('00'),($version.Revision+1)
    $bat=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
    $oldLine='# CAFE_RELEASE='+$manifest1.version
    Assert-Cafe ($bat.Contains($oldLine)) 'Fixture launcher needs the release marker.'
    [IO.File]::WriteAllText((Join-Path $source2 'cafe.bat'),$bat.Replace($oldLine,'# CAFE_RELEASE='+$next),[Text.UTF8Encoding]::new($false))
    $out2=Join-Path $fixture 'release-2'
    $manifest2=& $producer -SourceDirectory $source2 -OutputDirectory $out2 -SigningKeyPath $keyFile -PublicKeyPath $pub
    $tag='cafe-home-runtime-v'+$manifest2.version
    $feedAssets=@(foreach($asset in @("$name.manifest.json","$name.manifest.sig","$name.zip")){
        @{name=$asset;state='uploaded';size=(Get-Item -LiteralPath (Join-Path $out2 $asset)).Length;
          browser_download_url='https://never-use-this-address.invalid/'}
    })
    $feed=([Text.UTF8Encoding]::new($false)).GetBytes((ConvertTo-Json -InputObject @(
        @{tag_name=$tag;immutable=$true;draft=$false;prerelease=$false;assets=$feedAssets}
    ) -Depth 5 -Compress))
    # Replace the network transport only inside the disposable test.
    $setFixtureFeed={
        param($releaseDir,$expectedTag,$json,$stem)
        $script:fixtureBundle=$releaseDir
        $script:fixtureTag=$expectedTag
        $script:fixtureFeed=$json
        $script:fixtureStem=$stem
        $script:fixtureDownloadCount=0
        function script:Read-CafeManagedGitHubBytes([Uri]$Uri,[long]$Limit,[string[]]$Hosts){
            if($Uri.AbsoluteUri -ceq 'https://api.github.com/repos/fabjoncela/Cs-script/releases?per_page=100'){
                return ,$script:fixtureFeed
            }
            $expect='https://github.com/fabjoncela/Cs-script/releases/download/'+$script:fixtureTag+'/'
            if(-not $Uri.AbsoluteUri.StartsWith($expect,[StringComparison]::Ordinal)){throw 'Unexpected fixture download URI.'}
            $asset=$Uri.Segments[-1]
            if($asset -cnotin @(($script:fixtureStem+'.zip'),($script:fixtureStem+'.manifest.json'),($script:fixtureStem+'.manifest.sig'))){
                throw 'Unexpected fixture download asset.'
            }
            $script:fixtureDownloadCount++
            return ,([IO.File]::ReadAllBytes((Join-Path $script:fixtureBundle $asset)))
        }
    }
    # Protect the automatic HOME in the module scope just as an inherited
    # read-only host variable is protected. Exercise the real signed Stage
    # entry, while mocking only GitHub's response transport.
    $fixtureHome=Join-Path $fixture 'protected-home'
    & $github {
        param($protectedHome)
        Set-Variable -Name HOME -Scope Script -Value $protectedHome -Option 'ReadOnly,AllScope' -Force
    } $fixtureHome
    & $github $setFixtureFeed $out2 $tag $feed $name
    $staged=Invoke-CafeManagedGitHubStage -Root $install
    Assert-Cafe ($staged.Status -eq 'Staged' -and $staged.Version -eq $manifest2.version) ('Downloader or stager rejected the release: '+$staged.Status)
    Assert-Cafe ((Get-CafeManagedCurrent -Root $install).Version -eq $manifest1.version) 'Download must not activate itself.'
    Assert-Cafe ((& $github { $script:fixtureDownloadCount }) -eq 3) 'Only the three fixed assets may be downloaded.'
    Assert-Cafe ((& $github { $HOME }) -ceq $fixtureHome) 'Managed staging must not overwrite the automatic HOME variable.'
    $null=Switch-CafeManagedRelease -Root $install -Version $manifest2.version -IdleCheck {return $false}
    Assert-Cafe ((Get-CafeManagedCurrent -Root $install).Version -eq $manifest1.version) 'Busy activation must leave the original pair selected.'
    $null=Switch-CafeManagedRelease -Root $install -Version $manifest2.version -IdleCheck {return $true}
    Assert-Cafe ((Get-CafeManagedCurrent -Root $install).Version -eq $manifest2.version) 'An idle switch must change the pair together.'
    Assert-Cafe (-not ((Get-CafeManagedCurrent -Root $install).Confirmed)) 'New release cannot mark itself healthy.'
    $null=Rollback-CafeManagedRelease -Root $install -IdleCheck {return $true}
    $after=Get-CafeManagedCurrent -Root $install
    Assert-Cafe ($after.Version -eq $manifest1.version -and $after.HighWaterVersion -eq $manifest2.version) 'Rollback should restore only the known-good pair and retain the rejected-version threshold.'
    $again=Invoke-CafeManagedGitHubStage -Root $install
    Assert-Cafe ($again.Status -eq 'NoEligibleRelease') 'Do not download the same rejected release again.'
    Assert-Cafe ((& $github { $script:fixtureDownloadCount }) -eq 3) 'Version threshold must be applied before downloads.'
    $coreStore=Join-Path $fixture 'core-managed'
    [void][IO.Directory]::CreateDirectory($coreStore)
    $corePub=Join-Path $coreStore 'publisher-key.xml'
    Copy-Item -LiteralPath $pub -Destination $corePub
    $coreOut=Join-Path $fixture 'core-release'
    $core=& $producer -CoreOnly -SourceDirectory $source2 -OutputDirectory $coreOut -SigningKeyPath $keyFile -PublicKeyPath $corePub
    $coreStem='cafe-core-runtime'
    $coreTag=$coreStem+'-v'+$core.version
    $coreAssets=@(foreach($asset in @("$coreStem.manifest.json","$coreStem.manifest.sig","$coreStem.zip")){
        @{name=$asset;state='uploaded';size=(Get-Item -LiteralPath (Join-Path $coreOut $asset)).Length}
    })
    $mixedFeed=([Text.UTF8Encoding]::new($false)).GetBytes((ConvertTo-Json -InputObject @(
        @{tag_name=$tag;immutable=$true;draft=$false;prerelease=$false;assets=$feedAssets},
        @{tag_name=$coreTag;immutable=$true;draft=$false;prerelease=$false;assets=$coreAssets}
    ) -Depth 5 -Compress))
    & $github $setFixtureFeed $coreOut $coreTag $mixedFeed $coreStem
    $stagedCore=Invoke-CafeManagedGitHubStage -CoreOnly -Root $coreStore
    Assert-Cafe ($stagedCore.Status -ceq 'Staged' -and $stagedCore.Version -ceq $core.version -and -not $stagedCore.AgentPath) 'Core feed did not stage just the verified launcher.'
    Assert-Cafe ((& $github { $script:fixtureDownloadCount }) -eq 3) 'Internet Cafe fetched an unexpected release asset.'
    Assert-Cafe ((Get-CafeManagedCurrent -CoreOnly -Root $coreStore).Status -ceq 'NoCurrent') 'Core download activated itself.'
    Assert-Cafe ((Switch-CafeManagedRelease -CoreOnly -Root $coreStore -Version $core.version -IdleCheck {$true}).Status -ceq 'Activated') 'Core fixture could not activate the staged package.'
    Assert-Cafe ((Confirm-CafeManagedRelease -CoreOnly -Root $coreStore -Version $core.version).Status -ceq 'Confirmed') 'Core fixture could not confirm initial health.'
    & $github { function script:Read-CafeManagedGitHubBytes { throw 'Offline fixture.' } }
    Assert-Cafe ((Invoke-CafeManagedGitHubStage -CoreOnly -Root $coreStore).Status -ceq 'ReleaseFeedUnavailable') 'Offline core feed lacked a clean result.'
    $offline=Get-CafeManagedCurrent -CoreOnly -Root $coreStore
    Assert-Cafe ($offline.Confirmed -and $offline.Version -ceq $core.version -and -not $offline.AgentPath) 'Offline check disturbed the confirmed launcher.'
    'Cafe managed lifecycle checks passed using disposable signed artifacts and a mocked GitHub feed.'
}finally{
    $resolved=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($resolved -and ($resolved.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
       $resolved.Name -ceq $ticket -and $resolved.Parent.FullName.TrimEnd('\','/') -ieq $tmp){
        Remove-Item -LiteralPath $resolved.FullName -Recurse -Force -ErrorAction Stop
    }
}
