#Requires -Version 5.1
# Source-only native TEMP/HKCU fixture. It never runs actual Cafe or a
# production uninstall helper; native executable has no caller arguments.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=Join-Path $PSScriptRoot 'native/StandaloneUninstallFenceFixture.cs'
$csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterUninstallFenceBuild-'+[guid]::NewGuid().ToString('N'))
$out=Join-Path $root 'Fixture.exe';$sha=$null
try{
    $null=New-Item -Path $root -ItemType Directory -ErrorAction Stop
    if([IO.File]::GetAttributes($root) -band [IO.FileAttributes]::ReparsePoint){throw 'Native fixture build path redirected.'}
    & $csc /nologo /target:exe /platform:x64 /r:System.Security.dll "/out:$out" $source
    if($LASTEXITCODE -ne 0){throw 'Native inert fixture compilation failed.'}
    $sha=(Get-FileHash -LiteralPath $out).Hash
    & $out
    if($LASTEXITCODE -ne 0){throw 'Native uninstall fixture did not prove registry/path/DPAPI fences.'}
    $null=& $out 'unexpected'
    if($LASTEXITCODE -ne 64){throw 'Unexpected caller-selected fixture route.'}
}finally{
    if($sha -and [IO.File]::Exists($out) -and (Get-FileHash -LiteralPath $out).Hash -ceq $sha){[IO.File]::Delete($out)}
    if([IO.Directory]::Exists($root) -and @(Get-ChildItem -LiteralPath $root -Force).Count -eq 0){[IO.Directory]::Delete($root,$false)}
}
'PASS: compiled native standalone uninstall fence review only.'
exit 0
