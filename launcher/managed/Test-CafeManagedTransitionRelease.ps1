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
}finally{
    if([IO.Directory]::Exists($fixture)){
        $item=Get-Item -LiteralPath $fixture -Force
        if($item.Parent.FullName -ine $base -or $item.Name -cnotmatch '^CafeTransitionToolFixture-[a-f0-9]{32}$' -or
           ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing cleanup outside the test fixture.'}
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
