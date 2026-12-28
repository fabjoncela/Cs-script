#Requires -Version 5.1
# Dot-source ONLY at the start of a new, no-profile attended WinPS process.
# Process-local system module resolution; no installation or owner operation.
Set-StrictMode -Version Latest
if($PSVersionTable.PSEdition -cne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1){throw 'Exact Windows PowerShell 5.1 host required.'}
$__cafeHost=[IO.Path]::Combine([Environment]::SystemDirectory,'WindowsPowerShell','v1.0')
if(-not [string]::Equals([IO.Path]::GetFullPath($PSHOME),$__cafeHost,[StringComparison]::OrdinalIgnoreCase)){throw 'Unexpected Windows PowerShell home.'}
$__cafeSelf=[Diagnostics.Process]::GetCurrentProcess()
try{
 if(-not [string]::Equals($__cafeSelf.MainModule.FileName,[IO.Path]::Combine($__cafeHost,'powershell.exe'),[StringComparison]::OrdinalIgnoreCase)){throw 'Unexpected Windows PowerShell executable.'}
}finally{$__cafeSelf.Dispose()}
$__cafeModules=[IO.Path]::Combine($__cafeHost,'Modules')
$__cafeStandard=@('Microsoft.PowerShell.Management','Microsoft.PowerShell.Utility','Microsoft.PowerShell.Security')
foreach($__cafeName in $__cafeStandard){
 $__cafeManifest=[IO.Path]::Combine($__cafeModules,$__cafeName,($__cafeName+'.psd1'))
 # Refuse a redirected standard module or its ancestors, and a previously
 # imported module with the same name from any other location.
 for($__cafePath=$__cafeManifest;$__cafePath;$__cafePath=[IO.Path]::GetDirectoryName($__cafePath)){
  if([IO.File]::GetAttributes($__cafePath) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected standard module path.'}
 }
 foreach($__cafeLoaded in @(Get-Module -Name $__cafeName)){
  if(-not [string]::Equals($__cafeLoaded.Path,$__cafeManifest,[StringComparison]::OrdinalIgnoreCase)){throw 'Unexpected preloaded standard module.'}
 }
}
# Deliberately do not read or persist machine/user environment. A PowerShell
# 7 parent may have inherited a module path incompatible with this 5.1 child.
# These private scripts import their own repository modules by absolute path.
$env:PSModulePath=$__cafeModules
$PSModuleAutoLoadingPreference='ModuleQualified'
foreach($__cafeName in $__cafeStandard){
 $__cafeManifest=[IO.Path]::Combine($__cafeModules,$__cafeName,($__cafeName+'.psd1'))
 Import-Module -Name $__cafeManifest -Force -ErrorAction Stop
}
foreach($__cafeCommand in @(@('Get-FileHash','Microsoft.PowerShell.Utility','Function'),@('Get-AuthenticodeSignature','Microsoft.PowerShell.Security','Cmdlet'),@('ConvertFrom-Json','Microsoft.PowerShell.Utility','Cmdlet'),@('ConvertTo-Json','Microsoft.PowerShell.Utility','Cmdlet'),@('Get-Item','Microsoft.PowerShell.Management','Cmdlet'),@('Get-Content','Microsoft.PowerShell.Management','Cmdlet'),@('Get-Process','Microsoft.PowerShell.Management','Cmdlet'),@('Test-Path','Microsoft.PowerShell.Management','Cmdlet'))){
 $__cafeInfo=Get-Command -Name $__cafeCommand[0] -ErrorAction Stop
 $__cafeManifest=[IO.Path]::Combine($__cafeModules,$__cafeCommand[1],($__cafeCommand[1]+'.psd1'))
 if($__cafeInfo.CommandType.ToString() -cne $__cafeCommand[2] -or -not $__cafeInfo.Module -or -not [string]::Equals($__cafeInfo.Module.Path,$__cafeManifest,[StringComparison]::OrdinalIgnoreCase)){throw 'Unexpected attended verification command provenance.'}
}
# Standard built-ins above are explicitly imported. A subsequent explicitly
# reviewed module may need another standard Windows module by short name.
$PSModuleAutoLoadingPreference='All'
