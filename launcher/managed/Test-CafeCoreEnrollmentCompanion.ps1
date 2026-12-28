#Requires -Version 5.1
$ErrorActionPreference='Stop'
$checkout=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$portable=[IO.File]::ReadAllBytes((Join-Path $checkout 'cafe.bat'))
if($portable.Length -gt 1000000){throw 'Portable Cafe exceeds 1,000,000 bytes.'}
$exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$temp=Join-Path ([IO.Path]::GetTempPath()) ('CafeEnrollmentBuildTest-'+[guid]::NewGuid().ToString('N'))
$dirs=@((Join-Path $temp 'one'),(Join-Path $temp 'two'))
$out=$null
try{
 $out=foreach($dir in $dirs){
  $null=[IO.Directory]::CreateDirectory($dir)
  $path=Join-Path $dir 'Setup-Managed-Cafe.cmd'
  & $exe -NoProfile -File (Join-Path $PSScriptRoot 'New-CafeCoreEnrollmentCompanion.ps1') -OutputPath $path | Out-Null
  if($LASTEXITCODE -ne 0){throw 'Native companion build failed.'}
  $path
 }
 if((Get-FileHash -LiteralPath $out[0]).Hash -cne (Get-FileHash -LiteralPath $out[1]).Hash){throw 'Non-reproducible output.'}
 $lines=[IO.File]::ReadAllLines($out[0]);$i=[Array]::IndexOf($lines,'# CAFE_ENROLLMENT_PAYLOAD')
 if($i -lt 0){throw 'Missing payload marker.'}
 $header=$lines[0..($i-1)] -join [Environment]::NewLine
 if($header -match 'ExecutionPolicy|Invoke-WebRequest|curl|runas|Start-Service'){throw 'Unexpected companion startup instruction.'}
 $payload=$lines[($i+1)..($lines.Length-1)] -join [Environment]::NewLine
 $errors=$null
 $null=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$null,[ref]$errors)
 if($errors.Count){throw 'Companion payload parse failed.'}
 if(([regex]::Matches($payload,'\[Windows.Forms.MessageBoxButtons\]::YesNo')).Count -ne 1 -or
    $payload -notmatch 'MessageBoxDefaultButton\]::Button2' -or $payload -notmatch 'Install -Confirm:\$false' -or
    $payload -notmatch "route.Family -cne 'Core'"){
    throw 'Companion first-consent or route guard changed.'
 }
 $main=[Text.Encoding]::UTF8.GetString($portable)
 $click=[regex]::Match($main,'(?ms)\$script:CafeCoreSetupButton\.Add_Click\(\{(.+?)^\}\)')
 if(-not $click.Success -or $click.Value -notmatch 'CORE-FIRST-ENROLLMENT.md#switch-from-portable-cafe' -or
    $click.Value -match 'Invoke-CafeTrusted|Invoke-WebRequest|\.cmd|\.ps1'){
    throw 'Portable Settings must not bootstrap or execute enrollment.'
 }
 'PASS: deterministic native companion build, one default-No confirmation, verified-Core-only handoff and bounded portable BAT.'
}finally{
 foreach($dir in $dirs){
  $path=Join-Path $dir 'Setup-Managed-Cafe.cmd'
  if([IO.File]::Exists($path)){[IO.File]::Delete($path)}
  if([IO.Directory]::Exists($dir)){[IO.Directory]::Delete($dir,$false)}
 }
 if([IO.Directory]::Exists($temp)){[IO.Directory]::Delete($temp,$false)}
}
