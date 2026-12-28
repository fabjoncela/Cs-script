#Requires -Version 5.1
[CmdletBinding()]
param([string]$HolderArtifactDirectory,[string]$CompanionArtifactDirectory,[string]$HostArtifactDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(-not ($HolderArtifactDirectory -or $CompanionArtifactDirectory -or $HostArtifactDirectory)){
 # Ordinary PR gate only: parser/exported attended surface, no real assets,
 # no installed owner state, no proof or stage/rollback invocation.
 $p=Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderAdmissionReview.psm1'
 $tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseFile($p,[ref]$tokens,[ref]$errors)
 if($errors.Count){throw 'Holder admission parser failed.'}
 $m=Import-Module $p -PassThru -DisableNameChecking
 try{
  $names=@($m.ExportedFunctions.Keys|Sort-Object)
  if(($names -join ',') -cne 'Install-CafeVerifiedStatusOnlyHolder,Remove-CafeVerifiedStatusOnlyHolderShortcut'){throw 'Unexpected admission callable surface.'}
  foreach($name in $names){$f=$m.ExportedFunctions[$name];if(-not $f.Parameters.ContainsKey('WhatIf') -or -not $f.Parameters.ContainsKey('Confirm')){throw 'Attended admission guard missing.'}}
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
 # Existing shortcut is never overwritten, even by identical input.
 $conflict=$false;try{& $m {param($r,$p) Stage-HolderAdmissionAt $r $p $null $true} $root $programs|Out-Null}catch{$conflict=$_.Exception.Message -ceq 'Existing separate holder shortcut preserved; review required.'}
 if(-not $conflict){throw 'Existing holder shortcut not preserved.'}
 # Same-byte replacement with different original native identity refuses.
 $saved=Join-Path $programs 'original-fixture.lnk';[IO.File]::Move($link,$saved);[IO.File]::Copy($saved,$link,$false)
 $rejected=$false;try{& $m {param($r,$p,$d,$i) Remove-HolderAdmissionAt $r $p $d $i $true} $root $programs $result.LinkDigest $result.LinkIdentity|Out-Null}catch{$rejected=$_.Exception.Message -ceq 'Separate holder rollback identity differs.'}
 if(-not $rejected -or -not (Test-Path -LiteralPath $saved) -or -not (Test-Path -LiteralPath $link)){throw 'Same-byte replacement rollback accepted.'}
 # Fixture cleanup of its own replacement; restore original fixture object.
 [IO.File]::Delete($link);[IO.File]::Move($saved,$link)
 $rollback=& $m {param($r,$p,$d,$i) Remove-HolderAdmissionAt $r $p $d $i $true} $root $programs $result.LinkDigest $result.LinkIdentity
 if($rollback -cne 'HolderShortcutRemoved; exact holder slot/proof retained' -or (Test-Path -LiteralPath $link) -or (Get-FileHash -LiteralPath $old).Hash -cne $oldSha -or (Get-FileHash -LiteralPath $base).Hash -cne $baseSha){throw 'Exact fixture rollback failed.'}
 'PASS: actual genuine five-subject proof, exact separate seven-file holder + proof slot, real COM link, existing/crossed identity refusal and exact link rollback; canonical sentinel unchanged.'
}finally{Remove-Module $m -ErrorAction SilentlyContinue}
# Retain isolated fixture evidence. No recursive by-name cleanup after leases.
