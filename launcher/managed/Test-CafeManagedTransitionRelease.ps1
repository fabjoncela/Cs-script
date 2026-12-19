#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTransitionRelease.psm1') -DisableNameChecking -PassThru -Force
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$fixture=Join-Path $base ('CafeTransitionToolFixture-'+[guid]::NewGuid().ToString('N'))
$utf8=[Text.UTF8Encoding]::new($false,$true)
function Assert-True([bool]$Condition,[string]$Reason){if(-not $Condition){throw $Reason}}
function Expect-Failure([scriptblock]$Run,[string]$Pattern){
    try{& $Run}catch{if($_.Exception.Message -match $Pattern){return};throw}
    throw 'Invalid input was accepted.'
}
function Get-Digest([string]$Path){return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Invoke-FixtureGeneration($Plan,[scriptblock]$Verify){
    & $mod {param($p,$v) Invoke-CafeTransitionBuild $p $v} $Plan $Verify
}
try{
    $assets=Join-Path $fixture 'assets'
    [void][IO.Directory]::CreateDirectory($assets)
    $allow=& $mod {$script:Layout}
    $pins=@{}
    foreach($field in $allow.Keys){
        $path=Join-Path $assets $allow[$field][0]
        [IO.File]::WriteAllText($path,('Inert fixture '+$field),$utf8)
        $pins[$field]=Get-Digest $path
    }
    $keyPath=Join-Path $assets 'publisher-key.xml'
    $options=New-Object Security.Cryptography.CspParameters(24)
    $options.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$options)
    try{
        [IO.File]::WriteAllText($keyPath,$rsa.ToXmlString($false),$utf8)
        $pins.Publisher=Get-Digest $keyPath
    }finally{$rsa.Dispose()}
    $template=Join-Path $repo 'cafe.bat'
    $original=Get-Digest $template
    $baseText=[IO.File]::ReadAllText($template,$utf8)
    # Published portable launchers already contain a policy. Build only the
    # disposable templates from a blank catalog, using the same parser as
    # the generator. The real source and generator remain read-only here.
    $release=[regex]::Match($baseText,'(?m)^# CAFE_RELEASE=([0-9.]+)\r $fixture 'seed-template.bat';$target=Join-Path $fixture 'target-template.bat'
    $pattern='(?m)^# CAFE_RELEASE=[0-9.]+(?=\r$)'
    [IO.File]::WriteAllText($seed,($baseText -replace $pattern,'# CAFE_RELEASE=2026.12.19.9'),$utf8)
    [IO.File]::WriteAllText($target,($baseText -replace $pattern,'# CAFE_RELEASE=2026.12.19.10'),$utf8)
    $plan=@{Seed=$seed;From='2026.12.19.9';SeedPin=(Get-Digest $seed);Target=$target;To='2026.12.19.10';
        TargetPin=(Get-Digest $target);Assets=$assets;Pins=$pins;Source=('a'*40);Signer=('b'*40);Output=(Join-Path $fixture 'receipt')}
    $state=@{Calls=0}
    $verifier={
        param($dir,$locked,$p)
        $state.Calls++
        if($dir -ine $assets -or $p.To -cne '2026.12.19.10' -or $locked.Count -ne 8){return $false}
        $tag=Join-Path $dir 'CafeManagedSetup.exe'
        $h=$null
        try{$h=[IO.FileStream]::new($tag,'Open','Write','ReadWrite');return $false}
        catch [IO.IOException]{return (($_.Exception.HResult -band 65535) -eq 32)}
        finally{if($h){$h.Dispose()}}
    }.GetNewClosure()
    $out=Invoke-FixtureGeneration $plan $verifier
    Assert-True ($out.Status -ceq 'PreparedForReview' -and $state.Calls -eq 1) 'Expected exactly one local proof check.'
    $catalog=Get-Content -LiteralPath (Join-Path $plan.Output 'catalog.json') -Raw|ConvertFrom-Json
    Assert-True ($catalog.schema -eq 1 -and ($catalog.PSObject.Properties.Name -join ',') -ceq
        'schema,scheme,reviewOnly,seedVersion,targetVersion,setupTag,workflowSourceCommit,workflowSignerCommit,seedTemplateSha256,targetSignedRuntimeBatSha256,setupPins,portableSeedSha256,portableTargetSha256') 'Legacy catalog schema and order changed.'
    foreach($lane in @('seed','target')){
        $outBat=Join-Path $plan.Output ($lane+'\cafe.bat')
        $version=if($lane -ceq 'seed'){$plan.From}else{$plan.To}
        $field=if($lane -ceq 'seed'){'portableSeedSha256'}else{'portableTargetSha256'}
        Assert-True ((Get-Digest $outBat) -ceq $catalog.$field) 'Catalog does not match generated BAT.'
        $t=[IO.File]::ReadAllText($outBat,$utf8)
        $function=& $mod {param($t,$v) (Get-TransitionBatAst $t $v).Catalog.Extent.Text} $t $version
        . ([scriptblock]::Create($function))
        if($lane -ceq 'seed'){
            Assert-True ($t.Contains('CAFE_TRANSITION_EXACT_TARGET_V1') -and $t.Contains($catalog.portableTargetSha256)) 'Seed does not bind the exact replacement.'
        }else{
            Assert-True (-not $t.Contains('CAFE_TRANSITION_EXACT_TARGET_V1') -and -not $t.Contains($catalog.portableTargetSha256)) 'Replacement must not carry its own digest.'
        }
        # A generated policy must never be overwritten by a second build.
        Expect-Failure {& $mod {param($text,$v,$to,$p) Write-TransitionPins $text $v $to $p} $t $version $plan.To $pins} 'already has a policy'
        $accept=Get-CafeManagedSetupPins $plan.To
        Assert-True ($accept.Count -eq 9 -and $accept.Scheme -ceq 'GitHubAttestation' -and $accept.Installer -ceq $pins.Installer) 'Wrong embedded setup policy.'
        Assert-True ($null -eq (Get-CafeManagedSetupPins '2026.12.19.11')) 'Catalog authorized an unknown version.'
        Remove-Item Function:Get-CafeManagedSetupPins
    }
    Assert-True ((Get-Digest $template) -ceq $original -and (Get-Digest $target) -ceq $plan.TargetPin) 'Source checkout or managed runtime template changed.'
    Expect-Failure {Invoke-FixtureGeneration $plan $verifier} 'new output'
    $plan.Output=Join-Path $fixture 'must-not-exist'
    Expect-Failure {Invoke-FixtureGeneration $plan {$false}} 'provenance'
    Assert-True (-not [IO.Directory]::Exists($plan.Output)) 'Failed proof emitted a deliverable.'
    $plan.To='2026.12.19.11'
    Expect-Failure {Invoke-FixtureGeneration $plan $verifier} 'version'
    $plan.To='2026.12.19.10'
    $saved=$pins.Proof;$pins.Proof='0'*64
    Expect-Failure {Invoke-FixtureGeneration $plan $verifier} 'approved bytes'
    $pins.Proof=$saved
    $saved=$plan.TargetPin;$plan.TargetPin='0'*64
    Expect-Failure {Invoke-FixtureGeneration $plan $verifier} 'approved bytes'
    $plan.TargetPin=$saved
    Assert-True (-not [IO.Directory]::Exists($plan.Output)) 'A nonmatching asset or version emitted output.'
    'PASS: exact portable seed and target, static pin catalog, version isolation, CRLF/native parse, preserved runtime, held input hashes, proof/overwrite/version refusal.'

    # The separate .15/.14 lane accepts a real signed core ZIP and shared-entry
    # generation built offline with a disposable publisher. The built EXE is
    # inspected as metadata only; its entry point is never run.
    $source=Join-Path $fixture 'signed-fixture-source'
    $fixtureManaged=Join-Path $source 'home-remote\managed'
    $fixtureLauncher=Join-Path $source 'launcher\managed'
    [void][IO.Directory]::CreateDirectory($fixtureManaged)
    [void][IO.Directory]::CreateDirectory($fixtureLauncher)
    $managed=Join-Path $repo 'home-remote\managed'
    [IO.File]::Copy((Join-Path $managed 'CafeManagedCore.psm1'),(Join-Path $fixtureManaged 'CafeManagedCore.psm1'))
    [IO.File]::Copy((Join-Path $PSScriptRoot 'Resolve-CafeSharedEntry.ps1'),(Join-Path $fixtureLauncher 'Resolve-CafeSharedEntry.ps1'))
    $runtimeBat=Join-Path $source 'cafe.bat'
    $seed14=Join-Path $fixture 'seed14-template.bat'
    $portable15=Join-Path $fixture 'portable15-template.bat'
    $text14=$baseText -replace $pattern,'# CAFE_RELEASE=2026.12.19.14'
    [IO.File]::WriteAllText($runtimeBat,$text14,$utf8)
    [IO.File]::WriteAllText($seed14,$text14,$utf8)
    [IO.File]::WriteAllText($portable15,($baseText -replace $pattern,'# CAFE_RELEASE=2026.12.19.15'),$utf8)
    $runtime14=Join-Path $fixture 'runtime-14'
    $otherRuntime14=Join-Path $fixture 'different-runtime-14'
    $shared14=Join-Path $fixture 'shared-entry-14'
    $standaloneKey=Join-Path $fixture 'disposable-private.xml'
    $testRsa=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$options)
    try{
        [IO.File]::WriteAllText($standaloneKey,$testRsa.ToXmlString($true),$utf8)
        [IO.File]::WriteAllText($keyPath,$testRsa.ToXmlString($false),$utf8)
        $null=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $source -OutputDirectory $runtime14 -PublicKeyPath $keyPath -SigningKeyPath $standaloneKey
        $boot=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force -PassThru
        $null=& $boot {
            param($src,$out,$pub,$key)
            New-CafeManagedBootstrapBundle -SharedEntry -SourceDirectory $src -OutputDirectory $out -PublicKeyPath $pub -SigningKeyPath $key
        } $source $shared14 $keyPath $standaloneKey
        # A second independently valid .14 ZIP, built under the same fixture
        # publisher, still must not match the installer bundled with the first.
        [IO.File]::AppendAllText($runtimeBat,("# other trusted fixture bytes"+[char]13+[char]10),$utf8)
        $null=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $source -OutputDirectory $otherRuntime14 -PublicKeyPath $keyPath -SigningKeyPath $standaloneKey
    }finally{$testRsa.Dispose();[IO.File]::Delete($standaloneKey)}
    foreach($dir in @($runtime14,$otherRuntime14)){[IO.File]::Copy($keyPath,(Join-Path $dir 'publisher-key.xml'))}
    $pins.Publisher=Get-Digest $keyPath
    $compiled=& (Join-Path $PSScriptRoot 'New-CafeManagedInstaller.ps1') -RuntimeDirectory $runtime14 -SharedEntryDirectory $shared14 `
        -PublisherPublicKeyPath $keyPath -IndependentPublisherPin $pins.Publisher -ExpectedVersion '2026.12.19.14' `
        -OutputDirectory (Join-Path $fixture 'unsigned-fixture-installer') -IncludeForegroundUpdate
    [IO.File]::Copy($compiled.Path,(Join-Path $assets 'CafeManagedSetup.exe'),$true)
    $pins.Installer=Get-Digest (Join-Path $assets 'CafeManagedSetup.exe')
    $layout=& $mod {$script:Runtime14Layout}
    function New-FixtureRuntimePins([string]$Runtime,[string]$Shared){
        $approved=@{}
        foreach($kind in @('runtime','generation')){
            $meta=if($kind -ceq 'runtime'){ @{id=489311513;tag_name='cafe-core-runtime-v2026.12.19.14'} }else{ @{id=489311602;tag_name='cafe-shared-entry-v2026.12.19.14'} }
            $meta.url='https://api.github.com/repos/fabjoncela/Cs-script/releases/'+$meta.id
            $folder=if($kind -ceq 'runtime'){$Runtime}else{$Shared}
            $meta.draft=$false;$meta.prerelease=$false;$meta.immutable=$true
            $meta.assets=@(foreach($field in $layout.Keys){
                $spec=$layout[$field]
                if($spec[0] -cne $kind -or $spec[1] -ceq 'github-release.json'){continue}
                $file=Get-Item -LiteralPath (Join-Path $folder $spec[1])
                $approved[$field]=Get-Digest $file.FullName
                @{name=$file.Name;size=$file.Length;state='uploaded';digest=('sha256:'+$approved[$field])}
            })
            $response=$folder+'-release.json'
            [IO.File]::WriteAllText($response,($meta | ConvertTo-Json -Compress -Depth 4),$utf8)
            $approved[$(if($kind -ceq 'runtime'){'RuntimeRelease'}else{'SharedEntryRelease'})]=Get-Digest $response
        }
        return $approved
    }
    $runtimePins=New-FixtureRuntimePins $runtime14 $shared14
    $differentPins=New-FixtureRuntimePins $otherRuntime14 $shared14
    $splitPlan=@{Seed=$seed14;From='2026.12.19.14';SeedPin=(Get-Digest $seed14);Target=$portable15;To='2026.12.19.15';
        TargetPin=(Get-Digest $portable15);Assets=$assets;Pins=$pins;Source=('a'*40);Signer=('b'*40);Output=(Join-Path $fixture 'review-split');
        Runtime14=@{RuntimeDirectory=$runtime14;SharedEntryDirectory=$shared14;Pins=$runtimePins;
            RuntimeReleaseEvidence=($runtime14+'-release.json');SharedEntryReleaseEvidence=($shared14+'-release.json')}}
    $out=Invoke-FixtureGeneration $splitPlan {param($dir,$held,$p) return ($p.To -ceq '2026.12.19.15' -and $held.Count -eq 8)}
    $newCatalog=Get-Content -LiteralPath (Join-Path $splitPlan.Output 'catalog.json') -Raw | ConvertFrom-Json
    Assert-True ($out.Status -ceq 'PreparedForReview' -and $out.SignedRuntimeVersion -ceq '2026.12.19.14' -and
        $newCatalog.schema -eq 2 -and $newCatalog.reviewOnly -eq $true -and $newCatalog.targetVersion -ceq '2026.12.19.15' -and
        $newCatalog.setupTag -ceq 'cafe-managed-setup-v2026.12.19.15' -and $newCatalog.reusedRuntime.profile -ceq 'shared-entry' -and
        $newCatalog.targetPortableTemplateSha256 -ceq $splitPlan.TargetPin -and
        $newCatalog.targetPortableTemplateSha256 -cne $newCatalog.reusedRuntime.launcherSha256 -and
        $newCatalog.reusedRuntime.approvedPins.Package -ceq $runtimePins.Package) 'Split catalog falsely identifies the portable .15 payload as the signed runtime or changes the runtime identity.'
    Assert-True ((Get-Digest (Join-Path $splitPlan.Output 'target\cafe.bat')) -ceq $newCatalog.portableTargetSha256 -and
        (Get-Digest (Join-Path $splitPlan.Output 'seed\cafe.bat')) -ceq $newCatalog.portableSeedSha256) 'Split output bytes differ from the catalog.'
    $splitPlan.Output=Join-Path $fixture 'rejected-split'
    $t=$splitPlan.TargetPin;$splitPlan.TargetPin=$newCatalog.reusedRuntime.launcherSha256
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'approved bytes'
    $splitPlan.TargetPin=$t
    $runtimePins.Package='0'*64
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'approved bytes'
    $runtimePins.Package=$newCatalog.reusedRuntime.approvedPins.Package
    $p=$runtimePins.Publisher;$runtimePins.Publisher='0'*64
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'same independently approved publisher'
    $runtimePins.Publisher=$p
    $releaseJson=$runtime14+'-release.json'
    $api=[IO.File]::ReadAllText($releaseJson,$utf8)
    [IO.File]::WriteAllText($releaseJson,$api.Replace('"immutable":true','"immutable":false'),$utf8)
    $runtimePins.RuntimeRelease=Get-Digest $releaseJson
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'immutable published'
    [IO.File]::WriteAllText($releaseJson,$api,$utf8)
    $runtimePins.RuntimeRelease=Get-Digest $releaseJson
    $splitPlan.Runtime14.RuntimeDirectory=$otherRuntime14;$splitPlan.Runtime14.Pins=$differentPins
    $splitPlan.Runtime14.RuntimeReleaseEvidence=$otherRuntime14+'-release.json'
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'does not embed the exact'
    $splitPlan.Runtime14.RuntimeDirectory=$runtime14;$splitPlan.Runtime14.Pins=$runtimePins
    $splitPlan.Runtime14.RuntimeReleaseEvidence=$runtime14+'-release.json'
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$false}} 'provenance'
    Assert-True (-not [IO.Directory]::Exists($splitPlan.Output)) 'A rejected .15/.14 input produced output.'
    Assert-True ((Get-Digest $portable15) -ceq $splitPlan.TargetPin -and (Get-Digest $seed14) -ceq $splitPlan.SeedPin) 'Split source templates changed.'
    'PASS: .15 portable and setup pins separate from signed .14 runtime/profile, actual EXE resource binding, proof/tamper/publisher/nonimmutable/wrong-runtime refusal.'
}finally{
    if([IO.Directory]::Exists($fixture)){
        $item=Get-Item -LiteralPath $fixture -Force
        if($item.Parent.FullName -ine $base -or $item.Name -cnotmatch '^CafeTransitionToolFixture-[a-f0-9]{32}$' -or
           ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing cleanup outside the test fixture.'}
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
).Groups[1].Value
    $parsed=& $mod {param($text,$version) Get-TransitionBatAst $text $version} $baseText $release
    $extent=$parsed.Catalog.Extent
    $blank=@('function Get-CafeManagedSetupPins([string]$Version) {','    return $null','}') -join ([string][char]13+[char]10)
    $baseText=$baseText.Remove($parsed.Offset+$extent.StartOffset,$extent.Text.Length).Insert($parsed.Offset+$extent.StartOffset,$blank)
    $seed=Join-Path $fixture 'seed-template.bat';$target=Join-Path $fixture 'target-template.bat'
    $pattern='(?m)^# CAFE_RELEASE=[0-9.]+(?=\r$)'
    [IO.File]::WriteAllText($seed,($baseText -replace $pattern,'# CAFE_RELEASE=2026.12.19.9'),$utf8)
    [IO.File]::WriteAllText($target,($baseText -replace $pattern,'# CAFE_RELEASE=2026.12.19.10'),$utf8)
    $plan=@{Seed=$seed;From='2026.12.19.9';SeedPin=(Get-Digest $seed);Target=$target;To='2026.12.19.10';
        TargetPin=(Get-Digest $target);Assets=$assets;Pins=$pins;Source=('a'*40);Signer=('b'*40);Output=(Join-Path $fixture 'receipt')}
    $state=@{Calls=0}
    $verifier={
        param($dir,$locked,$p)
        $state.Calls++
        if($dir -ine $assets -or $p.To -cne '2026.12.19.10' -or $locked.Count -ne 8){return $false}
        $tag=Join-Path $dir 'CafeManagedSetup.exe'
        $h=$null
        try{$h=[IO.FileStream]::new($tag,'Open','Write','ReadWrite');return $false}
        catch [IO.IOException]{return (($_.Exception.HResult -band 65535) -eq 32)}
        finally{if($h){$h.Dispose()}}
    }.GetNewClosure()
    $out=Invoke-FixtureGeneration $plan $verifier
    Assert-True ($out.Status -ceq 'PreparedForReview' -and $state.Calls -eq 1) 'Expected exactly one local proof check.'
    $catalog=Get-Content -LiteralPath (Join-Path $plan.Output 'catalog.json') -Raw|ConvertFrom-Json
    Assert-True ($catalog.schema -eq 1 -and ($catalog.PSObject.Properties.Name -join ',') -ceq
        'schema,scheme,reviewOnly,seedVersion,targetVersion,setupTag,workflowSourceCommit,workflowSignerCommit,seedTemplateSha256,targetSignedRuntimeBatSha256,setupPins,portableSeedSha256,portableTargetSha256') 'Legacy catalog schema and order changed.'
    foreach($lane in @('seed','target')){
        $outBat=Join-Path $plan.Output ($lane+'\cafe.bat')
        $version=if($lane -ceq 'seed'){$plan.From}else{$plan.To}
        $field=if($lane -ceq 'seed'){'portableSeedSha256'}else{'portableTargetSha256'}
        Assert-True ((Get-Digest $outBat) -ceq $catalog.$field) 'Catalog does not match generated BAT.'
        $t=[IO.File]::ReadAllText($outBat,$utf8)
        $function=& $mod {param($t,$v) (Get-TransitionBatAst $t $v).Catalog.Extent.Text} $t $version
        . ([scriptblock]::Create($function))
        if($lane -ceq 'seed'){
            Assert-True ($t.Contains('CAFE_TRANSITION_EXACT_TARGET_V1') -and $t.Contains($catalog.portableTargetSha256)) 'Seed does not bind the exact replacement.'
        }else{
            Assert-True (-not $t.Contains('CAFE_TRANSITION_EXACT_TARGET_V1') -and -not $t.Contains($catalog.portableTargetSha256)) 'Replacement must not carry its own digest.'
        }
        $accept=Get-CafeManagedSetupPins $plan.To
        Assert-True ($accept.Count -eq 9 -and $accept.Scheme -ceq 'GitHubAttestation' -and $accept.Installer -ceq $pins.Installer) 'Wrong embedded setup policy.'
        Assert-True ($null -eq (Get-CafeManagedSetupPins '2026.12.19.11')) 'Catalog authorized an unknown version.'
        Remove-Item Function:Get-CafeManagedSetupPins
    }
    Assert-True ((Get-Digest $template) -ceq $original -and (Get-Digest $target) -ceq $plan.TargetPin) 'Source checkout or managed runtime template changed.'
    Expect-Failure {Invoke-FixtureGeneration $plan $verifier} 'new output'
    $plan.Output=Join-Path $fixture 'must-not-exist'
    Expect-Failure {Invoke-FixtureGeneration $plan {$false}} 'provenance'
    Assert-True (-not [IO.Directory]::Exists($plan.Output)) 'Failed proof emitted a deliverable.'
    $plan.To='2026.12.19.11'
    Expect-Failure {Invoke-FixtureGeneration $plan $verifier} 'version'
    $plan.To='2026.12.19.10'
    $saved=$pins.Proof;$pins.Proof='0'*64
    Expect-Failure {Invoke-FixtureGeneration $plan $verifier} 'approved bytes'
    $pins.Proof=$saved
    $saved=$plan.TargetPin;$plan.TargetPin='0'*64
    Expect-Failure {Invoke-FixtureGeneration $plan $verifier} 'approved bytes'
    $plan.TargetPin=$saved
    Assert-True (-not [IO.Directory]::Exists($plan.Output)) 'A nonmatching asset or version emitted output.'
    'PASS: exact portable seed and target, static pin catalog, version isolation, CRLF/native parse, preserved runtime, held input hashes, proof/overwrite/version refusal.'

    # The separate .15/.14 lane accepts a real signed core ZIP and shared-entry
    # generation built offline with a disposable publisher. The built EXE is
    # inspected as metadata only; its entry point is never run.
    $source=Join-Path $fixture 'signed-fixture-source'
    $fixtureManaged=Join-Path $source 'home-remote\managed'
    $fixtureLauncher=Join-Path $source 'launcher\managed'
    [void][IO.Directory]::CreateDirectory($fixtureManaged)
    [void][IO.Directory]::CreateDirectory($fixtureLauncher)
    $managed=Join-Path $repo 'home-remote\managed'
    [IO.File]::Copy((Join-Path $managed 'CafeManagedCore.psm1'),(Join-Path $fixtureManaged 'CafeManagedCore.psm1'))
    [IO.File]::Copy((Join-Path $PSScriptRoot 'Resolve-CafeSharedEntry.ps1'),(Join-Path $fixtureLauncher 'Resolve-CafeSharedEntry.ps1'))
    $runtimeBat=Join-Path $source 'cafe.bat'
    $seed14=Join-Path $fixture 'seed14-template.bat'
    $portable15=Join-Path $fixture 'portable15-template.bat'
    $text14=$baseText -replace $pattern,'# CAFE_RELEASE=2026.12.19.14'
    [IO.File]::WriteAllText($runtimeBat,$text14,$utf8)
    [IO.File]::WriteAllText($seed14,$text14,$utf8)
    [IO.File]::WriteAllText($portable15,($baseText -replace $pattern,'# CAFE_RELEASE=2026.12.19.15'),$utf8)
    $runtime14=Join-Path $fixture 'runtime-14'
    $otherRuntime14=Join-Path $fixture 'different-runtime-14'
    $shared14=Join-Path $fixture 'shared-entry-14'
    $standaloneKey=Join-Path $fixture 'disposable-private.xml'
    $testRsa=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$options)
    try{
        [IO.File]::WriteAllText($standaloneKey,$testRsa.ToXmlString($true),$utf8)
        [IO.File]::WriteAllText($keyPath,$testRsa.ToXmlString($false),$utf8)
        $null=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $source -OutputDirectory $runtime14 -PublicKeyPath $keyPath -SigningKeyPath $standaloneKey
        $boot=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force -PassThru
        $null=& $boot {
            param($src,$out,$pub,$key)
            New-CafeManagedBootstrapBundle -SharedEntry -SourceDirectory $src -OutputDirectory $out -PublicKeyPath $pub -SigningKeyPath $key
        } $source $shared14 $keyPath $standaloneKey
        # A second independently valid .14 ZIP, built under the same fixture
        # publisher, still must not match the installer bundled with the first.
        [IO.File]::AppendAllText($runtimeBat,("# other trusted fixture bytes"+[char]13+[char]10),$utf8)
        $null=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $source -OutputDirectory $otherRuntime14 -PublicKeyPath $keyPath -SigningKeyPath $standaloneKey
    }finally{$testRsa.Dispose();[IO.File]::Delete($standaloneKey)}
    foreach($dir in @($runtime14,$otherRuntime14)){[IO.File]::Copy($keyPath,(Join-Path $dir 'publisher-key.xml'))}
    $pins.Publisher=Get-Digest $keyPath
    $compiled=& (Join-Path $PSScriptRoot 'New-CafeManagedInstaller.ps1') -RuntimeDirectory $runtime14 -SharedEntryDirectory $shared14 `
        -PublisherPublicKeyPath $keyPath -IndependentPublisherPin $pins.Publisher -ExpectedVersion '2026.12.19.14' `
        -OutputDirectory (Join-Path $fixture 'unsigned-fixture-installer') -IncludeForegroundUpdate
    [IO.File]::Copy($compiled.Path,(Join-Path $assets 'CafeManagedSetup.exe'),$true)
    $pins.Installer=Get-Digest (Join-Path $assets 'CafeManagedSetup.exe')
    $layout=& $mod {$script:Runtime14Layout}
    function New-FixtureRuntimePins([string]$Runtime,[string]$Shared){
        $approved=@{}
        foreach($kind in @('runtime','generation')){
            $meta=if($kind -ceq 'runtime'){ @{id=489311513;tag_name='cafe-core-runtime-v2026.12.19.14'} }else{ @{id=489311602;tag_name='cafe-shared-entry-v2026.12.19.14'} }
            $meta.url='https://api.github.com/repos/fabjoncela/Cs-script/releases/'+$meta.id
            $folder=if($kind -ceq 'runtime'){$Runtime}else{$Shared}
            $meta.draft=$false;$meta.prerelease=$false;$meta.immutable=$true
            $meta.assets=@(foreach($field in $layout.Keys){
                $spec=$layout[$field]
                if($spec[0] -cne $kind -or $spec[1] -ceq 'github-release.json'){continue}
                $file=Get-Item -LiteralPath (Join-Path $folder $spec[1])
                $approved[$field]=Get-Digest $file.FullName
                @{name=$file.Name;size=$file.Length;state='uploaded';digest=('sha256:'+$approved[$field])}
            })
            $response=$folder+'-release.json'
            [IO.File]::WriteAllText($response,($meta | ConvertTo-Json -Compress -Depth 4),$utf8)
            $approved[$(if($kind -ceq 'runtime'){'RuntimeRelease'}else{'SharedEntryRelease'})]=Get-Digest $response
        }
        return $approved
    }
    $runtimePins=New-FixtureRuntimePins $runtime14 $shared14
    $differentPins=New-FixtureRuntimePins $otherRuntime14 $shared14
    $splitPlan=@{Seed=$seed14;From='2026.12.19.14';SeedPin=(Get-Digest $seed14);Target=$portable15;To='2026.12.19.15';
        TargetPin=(Get-Digest $portable15);Assets=$assets;Pins=$pins;Source=('a'*40);Signer=('b'*40);Output=(Join-Path $fixture 'review-split');
        Runtime14=@{RuntimeDirectory=$runtime14;SharedEntryDirectory=$shared14;Pins=$runtimePins;
            RuntimeReleaseEvidence=($runtime14+'-release.json');SharedEntryReleaseEvidence=($shared14+'-release.json')}}
    $out=Invoke-FixtureGeneration $splitPlan {param($dir,$held,$p) return ($p.To -ceq '2026.12.19.15' -and $held.Count -eq 8)}
    $newCatalog=Get-Content -LiteralPath (Join-Path $splitPlan.Output 'catalog.json') -Raw | ConvertFrom-Json
    Assert-True ($out.Status -ceq 'PreparedForReview' -and $out.SignedRuntimeVersion -ceq '2026.12.19.14' -and
        $newCatalog.schema -eq 2 -and $newCatalog.reviewOnly -eq $true -and $newCatalog.targetVersion -ceq '2026.12.19.15' -and
        $newCatalog.setupTag -ceq 'cafe-managed-setup-v2026.12.19.15' -and $newCatalog.reusedRuntime.profile -ceq 'shared-entry' -and
        $newCatalog.targetPortableTemplateSha256 -ceq $splitPlan.TargetPin -and
        $newCatalog.targetPortableTemplateSha256 -cne $newCatalog.reusedRuntime.launcherSha256 -and
        $newCatalog.reusedRuntime.approvedPins.Package -ceq $runtimePins.Package) 'Split catalog falsely identifies the portable .15 payload as the signed runtime or changes the runtime identity.'
    Assert-True ((Get-Digest (Join-Path $splitPlan.Output 'target\cafe.bat')) -ceq $newCatalog.portableTargetSha256 -and
        (Get-Digest (Join-Path $splitPlan.Output 'seed\cafe.bat')) -ceq $newCatalog.portableSeedSha256) 'Split output bytes differ from the catalog.'
    $splitPlan.Output=Join-Path $fixture 'rejected-split'
    $t=$splitPlan.TargetPin;$splitPlan.TargetPin=$newCatalog.reusedRuntime.launcherSha256
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'approved bytes'
    $splitPlan.TargetPin=$t
    $runtimePins.Package='0'*64
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'approved bytes'
    $runtimePins.Package=$newCatalog.reusedRuntime.approvedPins.Package
    $p=$runtimePins.Publisher;$runtimePins.Publisher='0'*64
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'same independently approved publisher'
    $runtimePins.Publisher=$p
    $releaseJson=$runtime14+'-release.json'
    $api=[IO.File]::ReadAllText($releaseJson,$utf8)
    [IO.File]::WriteAllText($releaseJson,$api.Replace('"immutable":true','"immutable":false'),$utf8)
    $runtimePins.RuntimeRelease=Get-Digest $releaseJson
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'immutable published'
    [IO.File]::WriteAllText($releaseJson,$api,$utf8)
    $runtimePins.RuntimeRelease=Get-Digest $releaseJson
    $splitPlan.Runtime14.RuntimeDirectory=$otherRuntime14;$splitPlan.Runtime14.Pins=$differentPins
    $splitPlan.Runtime14.RuntimeReleaseEvidence=$otherRuntime14+'-release.json'
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$true}} 'does not embed the exact'
    $splitPlan.Runtime14.RuntimeDirectory=$runtime14;$splitPlan.Runtime14.Pins=$runtimePins
    $splitPlan.Runtime14.RuntimeReleaseEvidence=$runtime14+'-release.json'
    Expect-Failure {Invoke-FixtureGeneration $splitPlan {$false}} 'provenance'
    Assert-True (-not [IO.Directory]::Exists($splitPlan.Output)) 'A rejected .15/.14 input produced output.'
    Assert-True ((Get-Digest $portable15) -ceq $splitPlan.TargetPin -and (Get-Digest $seed14) -ceq $splitPlan.SeedPin) 'Split source templates changed.'
    'PASS: .15 portable and setup pins separate from signed .14 runtime/profile, actual EXE resource binding, proof/tamper/publisher/nonimmutable/wrong-runtime refusal.'
}finally{
    if([IO.Directory]::Exists($fixture)){
        $item=Get-Item -LiteralPath $fixture -Force
        if($item.Parent.FullName -ine $base -or $item.Name -cnotmatch '^CafeTransitionToolFixture-[a-f0-9]{32}$' -or
           ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing cleanup outside the test fixture.'}
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
