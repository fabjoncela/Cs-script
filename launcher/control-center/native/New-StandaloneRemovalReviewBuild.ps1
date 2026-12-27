#Requires -Version 5.1
# Private disarmed source compiler. No owner scope, registry or removal.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Destination,[switch]$DisposableFixture)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dest=[IO.Path]::GetFullPath($Destination)
if($dest -cne $Destination -or [IO.Path]::GetDirectoryName($dest) -ine $temp -or
    [IO.Path]::GetFileName($dest) -cnotmatch '\ACafeCenterStandaloneRemovalBuild-[a-f0-9]{32}\z' -or (Test-Path -LiteralPath $dest)){throw 'Fresh fixed disposable build path required.'}
$null=New-Item -Path $dest -ItemType Directory -ErrorAction Stop
if([IO.File]::GetAttributes($dest) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected disposable build path.'}
$core=Join-Path $PSScriptRoot 'StandaloneRemovalCore.cs'
$anchorCore=Join-Path $PSScriptRoot 'StandaloneRemovalOwnerAnchorCore.cs'
$hostSource=Join-Path $PSScriptRoot 'StandaloneRemovalBuildHost.cs'
$fixture=Join-Path $PSScriptRoot 'StandaloneRemovalIntegrationFixture.cs'
$sourceFiles=@($core,$anchorCore,$hostSource)
$held=[Collections.Generic.List[IO.FileStream]]::new()
try{
    foreach($source in $sourceFiles){$held.Add([IO.FileStream]::new($source,'Open','Read','Read'))}
    $policy=[ordered]@{
        schema=1;capability='StandaloneCenterRemovalReviewOnly';repository='fabjoncela/Cs-script'
        productionAdmission=$false;retainedGenesisBinding='Unavailable';operationAuthority='None'
        companionVersion='2026.12.24.19';companionSource='a3323f66df81db23c45a3857ba7a2725e009bb72'
        companionSha256='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
        companionProofSha256='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'
        independentCompanionVersion='2026.12.24.20';independentCompanionSource='0795b7cd9282787942d2544cf980adb0000d6f00'
        independentCompanionProofSha256='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'
        sources=@($sourceFiles|ForEach-Object {[ordered]@{name=[IO.Path]::GetFileName($_);bytes=(Get-Item -LiteralPath $_).Length;sha256=(Get-FileHash -LiteralPath $_).Hash.ToLowerInvariant()}})
    }
    $manifest=Join-Path $dest 'standalone-removal-policy.json'
    [IO.File]::WriteAllText($manifest,(ConvertTo-Json -InputObject $policy -Depth 5 -Compress),[Text.UTF8Encoding]::new($false,$true))
    $held.Add([IO.FileStream]::new($manifest,'Open','Read','Read'))
    $manifestSha=(Get-FileHash -LiteralPath $manifest).Hash.ToLowerInvariant()
    $pin=Join-Path $dest 'StandaloneRemovalPolicyPin.cs'
    [IO.File]::WriteAllText($pin,('namespace CafeLauncher.CenterStandalone { internal static class StandaloneRemovalPolicyPin { internal const string Sha="'+$manifestSha+'"; } }'),[Text.UTF8Encoding]::new($false,$true))
    $held.Add([IO.FileStream]::new($pin,'Open','Read','Read'))
    $exe=Join-Path $dest 'CafeCenterStandaloneRemoval.exe'
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:exe /platform:x64 /r:System.Security.dll "/out:$exe" "/resource:$manifest,CafeCenterStandaloneRemoval.Policy" $core $anchorCore $hostSource $pin
    if($LASTEXITCODE -ne 0){throw 'Disarmed helper compile failed.'}
    # Only bundle integrity and fixed pre-observation refusal; never a live
    # removal or registration. All unexpected arguments must refuse.
    if((& $exe '--verify-fixed-bundle') -cne 'StandaloneRemovalBundleVerifiedReviewOnly' -or $LASTEXITCODE){throw 'Review bundle mismatch.'}
    if((& $exe '--remove-standalone-center') -cne 'StandaloneRemovalAuthorityUnavailable' -or $LASTEXITCODE -ne 75){throw 'Disarmed helper admitted removal.'}
    $null=& $exe '--remove-standalone-center' 'unexpected';if($LASTEXITCODE -ne 64){throw 'Caller path admitted.'}
    if($DisposableFixture){
        $held.Add([IO.FileStream]::new($fixture,'Open','Read','Read'))
        $fixtureExe=Join-Path $dest 'StandaloneRemovalIntegrationFixture.exe'
        & $csc /nologo /target:exe /platform:x64 /r:System.Security.dll "/out:$fixtureExe" $core $fixture
        if($LASTEXITCODE -ne 0){throw 'Same-core inert fixture compile failed.'}
        & $fixtureExe|ForEach-Object {Write-Host $_}
        if($LASTEXITCODE -ne 0){throw 'Same-core inert registration/removal fixture refused.'}
        $null=& $fixtureExe 'unexpected';if($LASTEXITCODE -ne 64){throw 'Fixture accepted caller args.'}
    }
    $names=@(Get-ChildItem -LiteralPath $dest -Force|Select-Object -ExpandProperty Name)
    $expectedNames=@('CafeCenterStandaloneRemoval.exe','standalone-removal-policy.json','StandaloneRemovalPolicyPin.cs')
    if($DisposableFixture){$expectedNames+=@('StandaloneRemovalIntegrationFixture.exe')}
    if($names.Count -ne $expectedNames.Count -or @($names|Where-Object {$_ -cnotin $expectedNames}).Count){throw 'Unexpected disarmed build inventory.'}
    [pscustomobject]@{Directory=$dest;Executable=$exe;Manifest=$manifest;Sha256=(Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant();ManifestSha256=$manifestSha}
}finally{foreach($f in $held){$f.Dispose()}}
