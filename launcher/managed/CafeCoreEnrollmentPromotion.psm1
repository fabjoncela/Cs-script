#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert-CafeCoreEnrollmentReleaseIdentity {
 [CmdletBinding()]
 param([Parameter(Mandatory)]$Release,[Parameter(Mandatory)][string]$Tag,
       [Parameter(Mandatory)][string]$Title,[Parameter(Mandatory)][string]$Notes,
       [Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][bool]$Draft)
 if($Release.id -isnot [long] -and $Release.id -isnot [int] -or $Release.id -le 0 -or
    $Release.tag_name -cne $Tag -or $Release.name -cne $Title -or $Release.body -cne $Notes -or
    $Release.target_commitish -cnotin @('main',$Source) -or
    $Release.draft -isnot [bool] -or $Release.draft -ne $Draft -or
    $Release.prerelease -isnot [bool] -or -not $Release.prerelease -or
    $Release.immutable -isnot [bool] -or $Release.immutable -eq $Draft -or
    ($Draft -and $Release.published_at) -or (-not $Draft -and -not $Release.published_at)){
  throw 'Release identity, target, note or state mismatch.'
 }
}
function Select-CafeCoreEnrollmentDraft {
 [CmdletBinding()]
 param([AllowEmptyCollection()][object[]]$Releases,[Parameter(Mandatory)][string]$Tag,
       [Parameter(Mandatory)][string]$Title,[Parameter(Mandatory)][string]$Notes,
       [Parameter(Mandatory)][string]$Source)
 # GitHub may not resolve a draft by tag. A release with the expected title
 # but another tag is ambiguous; do not create a replacement in that case.
 $matches=@($Releases|Where-Object {$_.tag_name -ceq $Tag -or $_.name -ceq $Title})
 if($matches.Count -gt 1){throw 'Multiple matching releases or drafts.'}
 if($matches.Count -eq 0){return $null}
 Assert-CafeCoreEnrollmentReleaseIdentity $matches[0] $Tag $Title $Notes $Source $true
 return [long]$matches[0].id
}
function Assert-CafeCoreEnrollmentAssets {
 [CmdletBinding()]
 param([Parameter(Mandatory)]$Release,[Parameter(Mandatory)][hashtable]$Files)
 if($Files.Count -ne 2 -or @($Release.assets).Count -ne 2){throw 'Incomplete or unexpected release asset inventory.'}
 $seen=@{};$ids=@{}
 foreach($a in $Release.assets){
  if($a.id -isnot [long] -and $a.id -isnot [int] -or $a.id -le 0 -or $ids.ContainsKey($a.id) -or
     $a.name -cnotin $Files.Keys -or $seen.ContainsKey($a.name) -or $a.state -cne 'uploaded' -or
     $a.digest -cne ('sha256:'+$Files[$a.name].Hash) -or $a.size -ne $Files[$a.name].Size){
   throw 'Release asset identity, size or digest mismatch.'
  }
  $ids[$a.id]=$true;$seen[$a.name]=$true
 }
}
Export-ModuleMember -Function Assert-CafeCoreEnrollmentReleaseIdentity,Select-CafeCoreEnrollmentDraft,Assert-CafeCoreEnrollmentAssets
