#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedOfflineRelease.psm1') -DisableNameChecking
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$tmp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeOfflineReleaseFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $tmp $ticket
[void][IO.Directory]::CreateDirectory($fixture)
$src=Join-Path $fixture 'checkout'
$key=$null
$utf8=[Text.UTF8Encoding]::new($false)
$public=Join-Path $fixture 'ephemeral-public.xml'
$private=Join-Path $fixture 'ephemeral-private.xml'
$output=Join-Path $fixture 'prepared'
$evidence=Join-Path $fixture 'github-fixture.json'
$previous=Join-Path $fixture 'runner-latest-before.json'
function Assert-True([bool]$Value,[string]$Message){if(-not $Value){throw $Message}}
function Assert-Fails([scriptblock]$Command,[string]$Text){
    try{& $Command | Out-Null}catch{if($_.Exception.Message -notlike ('*'+$Text+'*')){throw};return}
    throw ('Expected failure: '+$Text)
}
function Save-Evidence($Data,[string]$Path) {
    [IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Data -Depth 8 -Compress),$utf8)
}
function Set-FixtureGit([string[]]$Arguments){
    & git -C $src @Arguments
    if($LASTEXITCODE -ne 0){throw 'Could not configure disposable Git fixture.'}
}
try{
    & git clone --quiet --no-local --no-tags $repo $src
    if($LASTEXITCODE -ne 0){throw 'Could not clone local fixture.'}
    $commit=(& git -C $src rev-parse HEAD)
    Set-FixtureGit @('switch','-C','main',$commit)
    Set-FixtureGit @('remote','set-url','origin','https://github.com/fabjoncela/Cs-script.git')
    Set-FixtureGit @('update-ref','refs/remotes/origin/main',$commit)
    $header=@(Get-Content -LiteralPath (Join-Path $src 'cafe.bat') -TotalCount 32 | Where-Object {$_ -cmatch '^# CAFE_RELEASE='})
    $version=$header[0].Substring(15)
    $tag='cafe-home-runtime-v'+$version
    $title='Cafe Home Runtime '+$version
    $opts=New-Object Security.Cryptography.CspParameters(24)
    $opts.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $key=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$opts)
    [IO.File]::WriteAllText($private,$key.ToXmlString($true),$utf8)
    [IO.File]::WriteAllText($public,$key.ToXmlString($false),$utf8)
    $pin=(Get-FileHash -LiteralPath $public).Hash.ToLowerInvariant()
    $prepare=@{SourceDirectory=$src;OutputDirectory=$output;ReviewedCommit=$commit;ReleaseTag=$tag;ReleaseTitle=$title
        SigningKeyPath=$private;PublicKeyPath=$public;PublisherKeySha256=$pin;ApprovedForPreparation=$true}
    $prepare.ApprovedForPreparation=$false
    Assert-Fails {New-CafeManagedReleasePreparation @prepare} 'explicit preparation approval'
    $prepare.ApprovedForPreparation=$true
    $prepare.ReleaseTitle='Wrong title'
    Assert-Fails {New-CafeManagedReleasePreparation @prepare} 'tag and title'
    $prepare.ReleaseTitle=$title
    $prepare.ReleaseTag='latest'
    Assert-Fails {New-CafeManagedReleasePreparation @prepare} 'tag and title'
    $prepare.ReleaseTag=$tag
    Set-FixtureGit @('switch','-c','reject')
    Assert-Fails {New-CafeManagedReleasePreparation @prepare} 'checked-out main'
    Set-FixtureGit @('switch','main')
    $prepare.ReviewedCommit='0'*40
    Assert-Fails {New-CafeManagedReleasePreparation @prepare} 'must match exactly'
    $prepare.ReviewedCommit=$commit
    $prepare.SigningKeyPath=Join-Path $fixture 'missing-key.xml'
    Assert-Fails {New-CafeManagedReleasePreparation @prepare} 'offline signing key is required'
    $prepare.SigningKeyPath=$private
    $dirty=Join-Path $src 'temporary-dirty-fixture.txt'
    [IO.File]::WriteAllText($dirty,'fixture',$utf8)
    Assert-Fails {New-CafeManagedReleasePreparation @prepare} 'clean release checkout'
    [IO.File]::Delete($dirty)
    $plan=New-CafeManagedReleasePreparation @prepare
    Assert-True ($plan.reviewedCommit -ceq $commit -and $plan.tag -ceq $tag -and $plan.runtimeAssets.Count -eq 3) 'Build signed runtime and bootstrap with a local publication plan.'
    Assert-True ((Get-ChildItem -LiteralPath (Join-Path $output 'runtime') -Force).Count -eq 3) 'Runtime release folder contains only the three exact public assets.'
    Assert-True (Test-Path -LiteralPath (Join-Path $output 'bootstrap\cafe-bootstrap.manifest.sig')) 'Bootstrap has an independent detached signature.'
    Assert-Fails {New-CafeManagedReleasePreparation @prepare} 'new release output'

    $latest=[ordered]@{id=1;tag_name='cafelauncher-web-runner-v1.2.3';draft=$false;prerelease=$false;assets=@(
        @{id=2;name='CafeLauncherWebRunner.exe';size=123456;state='uploaded';digest=('sha256:'+('a'*64))}
        @{id=3;name='CafeLauncherWebRunner.exe.sha256';size=109;state='uploaded';digest=('sha256:'+('b'*64))}
        @{id=4;name='CafeLauncherWebRunner.release.json';size=200;state='uploaded';digest=('sha256:'+('c'*64))}
    )}
    Save-Evidence $latest $previous
    $data=@{schema=1;repository='fabjoncela/Cs-script';mainCommit=$commit;immutabilityEnabled=$true;latest=$latest
        tagStatus=404;tagRef=$null;tagCommit=$null;releaseStatus=404;release=$null}
    $gate=@{PreparationDirectory=$output;EvidencePath=$evidence;PreviousLatestPath=$previous;PublicKeyPath=$public
        ReviewedCommit=$commit;PublisherKeySha256=$pin}
    Save-Evidence $data $evidence
    Assert-True ((Test-CafeManagedReleasePublicationGate @gate -Phase Fresh).Status -ceq 'VerifiedFresh') 'Explicit authenticated not-found evidence plus preserved baseline means fresh slot.'
    $data.immutabilityEnabled=$false
    Save-Evidence $data $evidence
    Assert-Fails {Test-CafeManagedReleasePublicationGate @gate -Phase Fresh} 'immutability was not verified'
    $data.immutabilityEnabled=$true
    $data.tagStatus=403
    Save-Evidence $data $evidence
    Assert-Fails {Test-CafeManagedReleasePublicationGate @gate -Phase Fresh} 'not proven empty'
    $data.tagStatus=200
    $data.tagRef='refs/tags/'+$tag
    $data.tagCommit=$commit
    $data.releaseStatus=200
    $data.release=@{id=33;tag_name=$tag;name=$title;prerelease=$false;draft=$true;immutable=$false
        assets=@(foreach($item in $plan.runtimeAssets){@{name=$item.name;state='uploaded';size=$item.bytes;digest=('sha256:'+$item.sha256)}})}
    Save-Evidence $data $evidence
    Assert-Fails {Test-CafeManagedReleasePublicationGate @gate -Phase Fresh} 'not proven empty'
    Assert-True ((Test-CafeManagedReleasePublicationGate @gate -Phase Draft).Status -ceq 'VerifiedDraft') 'Draft matches independent confirmed Git tag and exact uploaded asset bytes.'
    $data.release.name='Unexpected'
    Save-Evidence $data $evidence
    Assert-Fails {Test-CafeManagedReleasePublicationGate @gate -Phase Draft} 'name, tag, target commit or state'
    $data.release.name=$title
    $data.release.assets[0].digest='sha256:'+('9'*64)
    Save-Evidence $data $evidence
    Assert-Fails {Test-CafeManagedReleasePublicationGate @gate -Phase Draft} 'uploaded asset hash'
    $data.release.assets[0].digest='sha256:'+$plan.runtimeAssets[0].sha256
    $data.release.draft=$false
    Save-Evidence $data $evidence
    Assert-Fails {Test-CafeManagedReleasePublicationGate @gate -Phase Published} 'immutable published state'
    $data.release.immutable=$true
    Save-Evidence $data $evidence
    Assert-True ((Test-CafeManagedReleasePublicationGate @gate -Phase Published).Status -ceq 'VerifiedPublished') 'Only stable immutable named release plus untouched Latest passes.'
    $latest.assets[0].id=99
    Save-Evidence $data $evidence
    Assert-Fails {Test-CafeManagedReleasePublicationGate @gate -Phase Published} 'download identity changed'
    $latest.assets[0].id=2
    $latest.tag_name=$tag
    Save-Evidence $data $evidence
    Assert-Fails {Test-CafeManagedReleasePublicationGate @gate -Phase Published} 'Latest could not be verified'
    Write-Output 'Offline release preparation and evidence fixture passed. All GitHub responses were simulated.'
}finally{
    if($null -ne $key){$key.Dispose()}
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
       $item.Name -ceq $ticket -and $item.Parent.FullName.TrimEnd('\','/') -ieq $tmp){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
    }
}
