#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CoordinatesJson,[Parameter(Mandatory)][string]$ReviewedSource)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert-Keys($Object,[string[]]$Names){
    if($null -eq $Object -or $Object -isnot [pscustomobject]){throw 'CoordinatesSchemaRejected'}
    $actual=@($Object.PSObject.Properties.Name | Sort-Object -CaseSensitive)
    $expected=@($Names | Sort-Object -CaseSensitive)
    if(($actual -join '|') -cne ($expected -join '|')){throw 'CoordinatesSchemaRejected'}
}
function Assert-Digest($Value,[int]$Length){
    if($Value -isnot [string] -or $Value -cnotmatch ('\A[a-f0-9]{'+$Length+'}\z')){throw 'CoordinatesDigestRejected'}
}
function Assert-Version($Value){
    if($Value -isnot [string] -or $Value -cnotmatch '\A[0-9]{4}\.[0-9]{1,2}\.[0-9]{1,2}\.[1-9][0-9]{0,5}\z'){throw 'CoordinatesVersionRejected'}
    try{[version]$Value}catch{throw 'CoordinatesVersionRejected'}
}
function Assert-Release($R,[string]$Family,[string[]]$Assets){
    Assert-Keys $R @('version','tag','source','releaseId','assets')
    $null=Assert-Version $R.version
    Assert-Digest $R.source 40
    if($R.tag -cne ('cafe-github-'+$Family+'-v'+$R.version)){throw 'CoordinatesFamilyRejected'}
    if($R.releaseId -isnot [string] -or $R.releaseId -cnotmatch '\A[1-9][0-9]{0,17}\z'){throw 'CoordinatesReleaseRejected'}
    Assert-Keys $R.assets $Assets
    foreach($name in $Assets){Assert-Digest $R.assets.PSObject.Properties[$name].Value 64}
}
if($CoordinatesJson.Length -gt 12000){throw 'CoordinatesTooLarge'}
Assert-Digest $ReviewedSource 40
try{$C=ConvertFrom-Json -InputObject $CoordinatesJson -ErrorAction Stop}catch{throw 'CoordinatesJsonRejected'}
Assert-Keys $C @('schema','reviewedSource','current','next','companion','trust')
if($C.schema -isnot [int] -or $C.schema -ne 1 -or $C.reviewedSource -cne $ReviewedSource){throw 'CoordinatesSourceRejected'}
$controllerAssets=@('CafeManagedUpdateHost.exe','controller-proof.jsonl','CafeHomeControllerMaintenanceHelper.exe','controller-maintenance-helper-proof.jsonl')
Assert-Release $C.current 'home-controller' $controllerAssets
Assert-Release $C.next 'home-controller' $controllerAssets
Assert-Release $C.companion 'control-center' @('CafeControlCenter.ps1','control-center-proof.jsonl')
if(([version]$C.next.version) -le ([version]$C.current.version) -or $C.current.releaseId -ceq $C.next.releaseId -or $C.current.source -ceq $C.next.source -or
   $C.current.assets.'CafeManagedUpdateHost.exe' -ceq $C.next.assets.'CafeManagedUpdateHost.exe' -or
   $C.current.assets.'CafeHomeControllerMaintenanceHelper.exe' -ceq $C.next.assets.'CafeHomeControllerMaintenanceHelper.exe'){throw 'CoordinatesTransitionRejected'}
if($C.companion.releaseId -cin @($C.current.releaseId,$C.next.releaseId)){throw 'CoordinatesReleaseRejected'}
Assert-Keys $C.trust @('ghSha256','rootSha256')
Assert-Digest $C.trust.ghSha256 64
Assert-Digest $C.trust.rootSha256 64
# Independently supplied pins are only coordinates, not a proof decision.
# Deliberately no download, process execution, task registration, or authority
# until the native disposable setup and actual six-target Stage adapter exist.
[pscustomobject]@{Status='CoordinatesValidatedOnly';ActivationAuthorized=$false;NativeTaskTested=$false;ProofVerified=$false}
