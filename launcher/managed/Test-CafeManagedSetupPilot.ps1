#Requires -Version 5.1
$ErrorActionPreference='Stop'
$script=Join-Path $PSScriptRoot 'Invoke-CafeManagedSetupPilot.ps1'
$temp=[IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetTempPath()) ('CafePilotReject-'+[guid]::NewGuid().ToString('N'))))
[void][IO.Directory]::CreateDirectory($temp)
$file=Join-Path $temp 'CafeManagedSetup.exe'
function Assert-Refused([string]$Expected){
    try{& $script -BundleDirectory $temp;throw 'Setup unexpectedly ran.'}
    catch{if($_.Exception.Message -notlike $Expected){throw}}
}
try{
    [IO.File]::WriteAllBytes($file,[byte[]]::new(31))
    Assert-Refused '*Unexpected Cafe pilot asset size*'
    # Known file size alone must not be enough to execute or load a module.
    [IO.File]::WriteAllBytes($file,[byte[]]::new(363008))
    Assert-Refused '*does not match the reviewed release*'
    Write-Host 'PASS: pilot entry point rejected both wrong-size and same-size wrong-digest assets without network or installation.'
}finally{
    [IO.File]::Delete($file)
    [IO.Directory]::Delete($temp,$false)
}
