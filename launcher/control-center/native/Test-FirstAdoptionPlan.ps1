#Requires -Version 5.1
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$fixed=[Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)
$csc=Join-Path $fixed 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$root=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$output=Join-Path $root ('CafeCenterNativePlanFixture-'+[guid]::NewGuid().ToString('N')+'.exe')
$sources=@('FirstAdoptionPlan.cs','FirstAdoptionJournalPlan.cs','TestFirstAdoptionPlan.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
try{
    & $csc /nologo /target:exe "/out:$output" @sources
    if($LASTEXITCODE){throw 'Native planning fixture compilation failed.'}
    & $output
    if($LASTEXITCODE){throw 'Native planning fixture failed.'}
}finally{
    if([IO.File]::Exists($output)){[IO.File]::Delete($output)}
}
