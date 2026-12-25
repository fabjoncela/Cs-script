#Requires -Version 5.1
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$fixed=[Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
$csc=Join-Path $fixed 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$output=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeCenterResourceFixture-'+[guid]::NewGuid().ToString('N')+'.exe')
$paths=@(
 'launcher/control-center/Invoke-CafeCenterIndependentOwnerEnrollmentReview.ps1',
 'launcher/control-center/CafeControlCenterInstall.psm1',
 'launcher/control-center/CafeControlCenterIndependentProof.psm1',
 'launcher/managed/CafeManagedInstallerAttestation.psm1',
 'home-remote/managed/CafeManagedCore.psm1'
)
$resources=@($paths|ForEach-Object { '/resource:'+(Join-Path $repo $_)+',CafeCenterOwnerReview.'+$_.Replace('/','.')+',private' })
$sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','HeldReviewResources.cs','TestReviewResourceClosure.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
try{
    & $csc /nologo /target:exe "/out:$output" @resources @sources
    if($LASTEXITCODE){throw 'Native resource fixture compilation failed.'}
    & $output
    if($LASTEXITCODE){throw 'Native resource fixture failed.'}
}finally{
    if([IO.File]::Exists($output)){[IO.File]::Delete($output)}
}
