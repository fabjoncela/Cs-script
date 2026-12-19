#Requires -Version 5.1
$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).ProviderPath
$dir=Join-Path ([IO.Path]::GetTempPath()) ('CafeInstallerFixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
try {
    $secret=Join-Path $dir 'private.xml'
    $pub=Join-Path $dir 'public.xml'
    $key=[Security.Cryptography.RSA]::Create(2048)
    try {
        [IO.File]::WriteAllText($secret,$key.ToXmlString($true))
        [IO.File]::WriteAllText($pub,$key.ToXmlString($false))
    } finally {$key.Dispose()}
    $runtime=Join-Path $dir 'runtime'
    $generation=Join-Path $dir 'generation'
    try {
        $managed=Join-Path $repo 'home-remote/managed'
        $r=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $repo -OutputDirectory $runtime -SigningKeyPath $secret -PublicKeyPath $pub
        Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force
        $null=New-CafeManagedBootstrapBundle -SharedEntry -SourceDirectory $repo -OutputDirectory $generation -SigningKeyPath $secret -PublicKeyPath $pub
    } finally {[IO.File]::Delete($secret)}
    $pin=(Get-FileHash -LiteralPath $pub).Hash.ToLowerInvariant()
    $builder=Join-Path $PSScriptRoot 'New-CafeManagedInstaller.ps1'
    $params=@{RuntimeDirectory=$runtime;SharedEntryDirectory=$generation;PublisherPublicKeyPath=$pub;IndependentPublisherPin=$pin;ExpectedVersion=$r.version}
    $output=Join-Path $dir 'output with spaces'
    $build=& $builder @params -OutputDirectory $output
    if($build.Status -cne 'BuiltUnsigned' -or $build.Distribution -cne 'InternetCafe'){throw 'Unexpected installer report.'}
    $exe=$build.Path
    if((Get-AuthenticodeSignature -LiteralPath $exe).Status -ne 'NotSigned'){throw 'Fixture must not be trusted.'}
    $assembly=[Reflection.Assembly]::ReflectionOnlyLoad([IO.File]::ReadAllBytes($exe))
    $names=@($assembly.GetManifestResourceNames() | Sort-Object)
    $expected=@(0..15 | ForEach-Object {'Cafe.Bundle.'+$_} | Sort-Object)
    if(($names -join ',') -cne ($expected -join ',')){throw 'Unexpected embedded inventory.'}
    $rc=Start-Process -FilePath $exe -ArgumentList '--unexpected' -WindowStyle Hidden -Wait -PassThru
    if($rc.ExitCode -ne 20){throw 'Unexpected argument was not rejected.'}
    $refused=$false
    $params.IndependentPublisherPin='0'*64
    $bad=Join-Path $dir 'bad pin'
    try { $null=& $builder @params -OutputDirectory $bad } catch { $refused=$true }
    if(-not $refused -or (Test-Path -LiteralPath $bad)){throw 'Wrong key was not rejected.'}
    Write-Output 'Managed EXE build, closed resources, unsigned status, argument refusal, and wrong signer pin passed.'
} finally {
    $item=Get-Item -LiteralPath $dir -Force
    if($item.Parent.FullName -ine ([IO.Path]::GetTempPath().TrimEnd('\')) -or
       $item.Name -cnotmatch '^CafeInstallerFixture-[a-f0-9]{32}$' -or
       ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing fixture cleanup outside the test directory.'}
    Remove-Item -LiteralPath $item.FullName -Recurse -Force
}
