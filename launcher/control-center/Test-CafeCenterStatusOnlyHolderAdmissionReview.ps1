#Requires -Version 5.1
[CmdletBinding()]
param([string]$HolderArtifactDirectory,[string]$CompanionArtifactDirectory,[string]$HostArtifactDirectory,[string]$LastVerifiedArtifactDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(-not ($HolderArtifactDirectory -or $CompanionArtifactDirectory -or $HostArtifactDirectory -or $LastVerifiedArtifactDirectory)){
 # Ordinary PR gate only: parser/exported attended surface, no real assets,
 # no installed owner state, no proof or stage/rollback invocation.
 $p=Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderAdmissionReview.psm1'
 $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($p,[ref]$tokens,[ref]$errors)
 if($errors.Count){throw 'Holder admission parser failed.'}
 $m=Import-Module $p -PassThru -DisableNameChecking
 try{
  $names=@($m.ExportedFunctions.Keys|Sort-Object)
  if(($names -join ',') -cne 'Install-CafeVerifiedLastVerifiedHolder,Install-CafeVerifiedStatusOnlyHolder,Remove-CafeVerifiedLastVerifiedHolderShortcut,Remove-CafeVerifiedStatusOnlyHolderShortcut,Switch-CafeVerifiedStatusOnlyHolderSelection'){throw 'Unexpected admission callable surface.'}
  foreach($name in $names){$f=$m.ExportedFunctions[$name];if(-not $f.Parameters.ContainsKey('WhatIf') -or -not $f.Parameters.ContainsKey('Confirm')){throw 'Attended admission guard missing.'}}
  foreach($name in 'Install-CafeVerifiedLastVerifiedHolder','Remove-CafeVerifiedLastVerifiedHolderShortcut'){
   $fn=@($ast.FindAll({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name},$true))
   if($fn.Count -ne 1 -or $fn[0].Extent.Text.IndexOf('$PSCmdlet.ShouldProcess') -lt 0 -or $fn[0].Extent.Text.IndexOf('$PSCmdlet.ShouldProcess') -ge $fn[0].Extent.Text.IndexOf('Invoke-LastVerifiedHolderMutation')){throw 'Last-verified genuine consent order differs.'}
  }
 }finally{Remove-Module $m -ErrorAction SilentlyContinue}
 'PASS: source-only admission parser and exact attended callable surface; no actual proof or stage.'
 return
}
if(-not ($HolderArtifactDirectory -and $CompanionArtifactDirectory -and $HostArtifactDirectory)){throw 'All exact artifact directories required.'}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterStatusOnlyAdmissionFixture-'+[guid]::NewGuid().ToString('N'))
$center=Join-Path $root 'ControlCenter';$programs=Join-Path $root 'Programs'
$null=[IO.Directory]::CreateDirectory($center);$null=[IO.Directory]::CreateDirectory($programs)
if([IO.File]::GetAttributes($root) -band [IO.FileAttributes]::ReparsePoint){throw 'Unsafe fixture root'}
$old=Join-Path $programs 'Cafe Control Center.lnk'
$base=Join-Path $center 'CafeControlCenter.ps1'
[IO.File]::WriteAllText($old,'inert old canonical sentinel');[IO.File]::WriteAllText($base,'inert old retained sentinel')
$oldSha=(Get-FileHash -LiteralPath $old).Hash;$baseSha=(Get-FileHash -LiteralPath $base).Hash
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderAdmissionReview.psm1') -PassThru -DisableNameChecking
try{
 $trust=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\GitHubTrust\Home'
 # Actual genuine artifact bytes; no synthetic authority or native owner process.
 $result=& $m {param($r,$p,$h,$c,$n,$t)
  $bytes=Get-HolderAdmissionProofInputs $h $c $n $t
  Stage-HolderAdmissionAt $r $p $bytes $true
 } $root $programs $HolderArtifactDirectory $CompanionArtifactDirectory $HostArtifactDirectory $trust
 if($result.Status -cne 'HolderStaged' -or $result.OperationAuthority -cne 'None'){throw 'Actual fixture holder stage failed.'}
 $link=Join-Path $programs 'Cafe Control Center - Verified status.lnk'
 if(-not(Test-Path -LiteralPath $link) -or (Get-FileHash -LiteralPath $old).Hash -cne $oldSha -or (Get-FileHash -LiteralPath $base).Hash -cne $baseSha){throw 'Canonical fixture changed.'}
 if($LastVerifiedArtifactDirectory){
  $crossProof=$false;try{& $m {param($h,$c,$n,$t) Get-HolderAdmissionProofInputs $h $c $n $t $true} $HolderArtifactDirectory $CompanionArtifactDirectory $HostArtifactDirectory $trust|Out-Null}catch{$crossProof=$_.Exception.Message -ceq 'Exact holder admission asset differs.'}
  if(-not $crossProof){throw 'Original holder proof accepted as new holder.'}
  $new=& $m {param($r,$p,$h,$c,$n,$t)
   $bytes=Get-HolderAdmissionProofInputs $h $c $n $t $true
   Stage-HolderAdmissionAt $r $p $bytes $true $true
  } $root $programs $LastVerifiedArtifactDirectory $CompanionArtifactDirectory $HostArtifactDirectory $trust
  if($new.Status -cne 'HolderStaged' -or $new.OperationAuthority -cne 'None'){throw 'New actual holder stage failed.'}
  $newLink=Join-Path $programs 'Cafe Control Center - Last verified status.lnk'
  $oldLinkHash=(Get-FileHash -LiteralPath $link).Hash.ToLowerInvariant()
  if(-not(Test-Path -LiteralPath $newLink) -or $oldLinkHash -cne $result.LinkDigest){throw 'Previous holder was changed.'}
  $cross=$false;try{& $m {param($r,$p,$d,$i) Remove-HolderAdmissionAt $r $p $d $i $true $true} $root $programs $result.LinkDigest $result.LinkIdentity|Out-Null}catch{$cross=$true}
  if(-not $cross -or -not(Test-Path -LiteralPath $newLink)){throw 'Crossed original/new holder rollback accepted.'}
  $rolled=& $m {param($r,$p,$d,$i) Remove-HolderAdmissionAt $r $p $d $i $true $true} $root $programs $new.LinkDigest $new.LinkIdentity
  if($rolled -cne 'HolderShortcutRemoved; exact holder slot/proof retained' -or (Test-Path -LiteralPath $newLink) -or (Get-FileHash -LiteralPath $link).Hash.ToLowerInvariant() -cne $result.LinkDigest){throw 'New exact rollback changed previous holder.'}
  $retained=& $m {param($r)
   $variant=Get-HolderAdmissionVariant $true;$slot=Join-Path $r ('ControlCenter\StatusOnlyHolder\'+$variant.Digest);$proof=Join-Path $r ('ControlCenter\StatusOnlyHolderProofs\'+$variant.Digest)
   $holds=Open-HolderAdmissionExactSlots $slot $proof $true
   try{$true}finally{foreach($h in $holds){$h.Dispose()}}
  } $root
  if(-not $retained){throw 'New exact proof slot lost.'}
  'PASS: genuine second holder proof, distinct real native COM link, crossed original/new receipt refusal, exact second-link rollback preserves original holder and canonical sentinel.'
 }
 # Native publication rejects a crossed same-byte source object and refuses
 # replacing an existing destination. These are real disposable link files.
 $race=& $m {param($p,$original)
  $from=Join-Path $p 'rename-race-from.lnk';$away=Join-Path $p 'rename-race-away.lnk';$to=Join-Path $p 'rename-race-to.lnk'
  [IO.File]::Copy($original,$from);$d=(Get-FileHash -LiteralPath $from).Hash.ToLowerInvariant();$id=Get-HolderAdmissionNativeIdentity $from $d
  [IO.File]::Move($from,$away);[IO.File]::Copy($away,$from)
  $crossed=$false;try{Publish-HolderAdmissionExactLink $from $to $d $id}catch{$crossed=$true}
  if(-not $crossed -or (Test-Path -LiteralPath $to)){throw 'Crossed source publication accepted.'}
  [IO.File]::Delete($from);[IO.File]::Move($away,$from);[IO.File]::Copy($original,$to)
  $destId=Get-HolderAdmissionNativeIdentity $to $d
  $conflict=$false;try{Publish-HolderAdmissionExactLink $from $to $d $id}catch{$conflict=$true}
  if(-not $conflict -or (Get-HolderAdmissionNativeIdentity $to $d) -cne $destId -or (Get-HolderAdmissionNativeIdentity $from $d) -cne $id){throw 'Destination no-replace failed.'}
  [IO.File]::Delete($to);Publish-HolderAdmissionExactLink $from $to $d $id
  if((Test-Path -LiteralPath $from) -or (Get-HolderAdmissionNativeIdentity $to $d) -cne $id){throw 'Held identity publication failed.'}
  # Postpublication uncertainty retains only the actually published ID/digest,
  # not the identity of a foreign same-byte replacement.
  [IO.File]::Move($to,$away);[IO.File]::Copy($away,$to)
  $shell=New-Object -ComObject WScript.Shell
  try{$receipt=Confirm-HolderAdmissionPublishedLink $shell $to $d $id 'wrong' 'wrong' 'wrong'}finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
  if($receipt.Status -cne 'HolderStagedLinkUnconfirmed' -or $receipt.LinkDigest -cne $d -or $receipt.LinkIdentity -cne $id -or -not(Test-Path -LiteralPath $to)){throw 'Unconfirmed publication receipt lost.'}
  # Actual WTS predicate must refuse session zero; no owner capture or action.
  if(Test-CafeCenterHolderAdmissionDesktop 0){throw 'Session-zero desktop accepted.'}
  'PASS'
 } $programs $link
 if($race -cne 'PASS'){throw 'Native publication fixture failed.'}
 # Slot/proof leases actually prevent deletion/replacement of exact leaves.
 $heldCheck=& $m {param($r)
  $slot=Join-Path $r ('ControlCenter\StatusOnlyHolder\'+$script:HolderDigest)
  $proof=Join-Path $r ('ControlCenter\StatusOnlyHolderProofs\'+$script:HolderDigest)
  $holds=Open-HolderAdmissionExactSlots $slot $proof
  try{foreach($p in @((Join-Path $slot 'CafeControlCenter.ps1'),(Join-Path $proof 'holder-proof.jsonl'))){
   $blocked=$false;try{[IO.File]::Move($p,($p+'.moved'))}catch{$blocked=$true}
   if(-not $blocked){throw 'Held exact slot/proof escaped.'}
  };'PASS'}finally{foreach($h in $holds){$h.Dispose()}}
 } $root
 if($heldCheck -cne 'PASS'){throw 'Exact slot/proof lease fixture failed.'}
 # Existing shortcut is never overwritten, even by identical input.
 $conflict=$false;try{& $m {param($r,$p) Stage-HolderAdmissionAt $r $p $null $true} $root $programs|Out-Null}catch{$conflict=$_.Exception.Message -ceq 'Existing separate holder shortcut preserved; review required.'}
 if(-not $conflict){throw 'Existing holder shortcut not preserved.'}
 # Same-byte replacement with different original native identity refuses.
 $saved=Join-Path $programs 'original-fixture.lnk';[IO.File]::Move($link,$saved);[IO.File]::Copy($saved,$link,$false)
 $rejected=$false;try{& $m {param($r,$p,$d,$i) Remove-HolderAdmissionAt $r $p $d $i $true} $root $programs $result.LinkDigest $result.LinkIdentity|Out-Null}catch{$rejected=$_.Exception.Message -ceq 'Separate holder rollback identity differs.'}
 if(-not $rejected -or -not (Test-Path -LiteralPath $saved) -or -not (Test-Path -LiteralPath $link)){throw 'Same-byte replacement rollback accepted.'}
 # Fixture cleanup of its own replacement; restore original fixture object.
 [IO.File]::Delete($link);[IO.File]::Move($saved,$link)
 # The exact final delete helper refuses non-idle state on an inert
 # fixture root without borrowing fixture bypass; the original stays intact.
 $idleNegative=& $m {param($r,$l,$d,$i)
  $removed=Remove-HolderAdmissionIdleLink $r $l $d $i $false
  (-not $removed -and (Get-HolderAdmissionNativeIdentity $l $d) -ceq $i)
 } $root $link $result.LinkDigest $result.LinkIdentity
 if(-not $idleNegative){throw 'Final idle refusal failed.'}
 $rollback=& $m {param($r,$p,$d,$i) Remove-HolderAdmissionAt $r $p $d $i $true} $root $programs $result.LinkDigest $result.LinkIdentity
 if($rollback -cne 'HolderShortcutRemoved; exact holder slot/proof retained' -or (Test-Path -LiteralPath $link) -or (Get-FileHash -LiteralPath $old).Hash -cne $oldSha -or (Get-FileHash -LiteralPath $base).Hash -cne $baseSha){throw 'Exact fixture rollback failed.'}
 # Snapshot read exception after real exact deletion must not lose
 # the known deletion outcome or report fully confirmed scope.
 $scope=& $m {param($r)
  Confirm-HolderAdmissionRemovalScope $r 'prior' {throw 'Fixture post-snapshot fault'}
 } $rollback
 if($scope -cne 'HolderShortcutRemovedScopeUnconfirmed'){throw 'Post-delete scope uncertainty lost.'}
 $deferred=& $m {Confirm-HolderAdmissionRemovalScope 'Deferred or not idle' 'prior' {throw 'Must not read on deferral'}}
 if($deferred -cne 'Deferred or not idle'){throw 'Deferral wrongly classified as deletion.'}
 'PASS: actual genuine five-subject proof, exact separate seven-file holder + proof slot, real COM link, held native link rename/no-replace, crossed source and postpublish receipt refusal, slot/proof lease, session-zero rejection, final idle refusal, post-delete snapshot uncertainty, exact link rollback; canonical sentinel unchanged.'
}finally{Remove-Module $m -ErrorAction SilentlyContinue}
# Retain isolated fixture evidence. No recursive by-name cleanup after leases.
