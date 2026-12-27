#Requires -Version 5.1
# Native disposable-only owner-anchor transaction fixture.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$native=Join-Path $PSScriptRoot 'native'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterOwnerAnchorFixtureBuild-'+[guid]::NewGuid().ToString('N'))
$out=Join-Path $root 'Fixture.exe';$sha=$null
try{
    $null=New-Item -Path $root -ItemType Directory -ErrorAction Stop
    if([IO.File]::GetAttributes($root) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected inert fixture root.'}
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:exe /platform:x64 /r:System.Security.dll "/out:$out" (Join-Path $native 'StandaloneRemovalCore.cs') (Join-Path $native 'StandaloneRemovalOwnerAnchorCore.cs') (Join-Path $native 'StandaloneRemovalOwnerAnchorFixture.cs')
    if($LASTEXITCODE -ne 0){throw 'Disarmed owner anchor fixture compile failed.'}
    $sha=(Get-FileHash -LiteralPath $out).Hash
    & $out
    if($LASTEXITCODE -ne 0){throw 'Disarmed native owner anchor qualification refused.'}
    $null=& $out 'unexpected'
    if($LASTEXITCODE -ne 64){throw 'Caller input admitted.'}
}finally{
    if($sha -and [IO.File]::Exists($out) -and (Get-FileHash -LiteralPath $out).Hash -ceq $sha){[IO.File]::Delete($out)}
    if([IO.Directory]::Exists($root) -and @(Get-ChildItem -LiteralPath $root -Force).Count -eq 0){[IO.Directory]::Delete($root,$false)}
}
'PASS: exact disarmed native owner anchor and recovery review only.'
exit 0
