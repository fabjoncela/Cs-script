# Closed diagnostic grammar mirrors the fixed native host. Never render
# arbitrary native output, exit numbers, paths, exceptions or stderr text.
function Get-CafeHolderNativeFailure([string]$Text,[int]$ExitCode){
 if($Text.Length -gt 256){return 'Native output outside bounds'}
 if($ExitCode -eq 71 -and $Text -cmatch '\A\{"schema":1,"status":"InstalledProofUnavailable","reason":"(?<reason>OwnerDesktop|Mode|IndependentState|CompanionProofs|ControllerProof|RuntimeProof|RetainedProof|BoundScope|CommitSnapshot|StatusTransport|ScopeFence|ScopeRecheck|Projection|SelectionProof)"\}\r\n\z'){
  return ('Native proof unavailable: '+$Matches.reason)
 }
 if($ExitCode -eq 69){return 'Native owner admission unavailable'}
 if($ExitCode -eq 70){return 'Native containment or capture unavailable'}
 if($ExitCode -eq 72){return 'Native bundle or host unavailable'}
 return 'Native proof did not complete successfully'
}
