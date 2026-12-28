#Requires -Version 5.1
# Native scratch path/ACL and source ordering only. No network, tokens, release
# or actual protected wrapper invocation.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
$source=Join-Path $repo 'web-runner/retained-publisher/Invoke-CafeRunner018ProtectedPublish.ps1'
$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$null)
$text=$ast.Extent.Text
$ordered=@('Exact protected hosted Runner prerequisites unavailable.','CreateDirectory($scratch,$acl)','InstalledSelectionPathFence]::Hold($trust)','Independent hosted Runner CLI signature refused.','cafe_runner_hosted_materialize.py','InstalledSelectionPathFence]::Hold($candidate)','Open-CafeRunnerRetainedReviewBundle','Get-CafeRunnerRetainedProofArgumentReview','& $gh @argv','Invoke-CafeRunner018ProtectedTransaction')
$prior=-1
foreach($mark in $ordered){$next=$text.IndexOf($mark,[StringComparison]::Ordinal);if($next -le $prior){throw 'Protected proof/admission order differs.'};$prior=$next}
if(([regex]::Matches($text,'\bInvoke-CafeRunner018ProtectedTransaction\b')).Count -ne 1){throw 'Transaction can be repeated.'}
Add-Type -Path (Join-Path $repo 'launcher/control-center/native/InstalledSelectionPathFence.cs')
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$scratch=Join-Path $base ('CafeRunnerProtectedPathFixture-'+[guid]::NewGuid().ToString('N'))
$identity=[Security.Principal.WindowsIdentity]::GetCurrent();try{$sid=$identity.User}finally{$identity.Dispose()}
$acl=[Security.AccessControl.DirectorySecurity]::new();$acl.SetOwner($sid);$acl.SetAccessRuleProtection($true,$false)
$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
$null=[IO.Directory]::CreateDirectory($scratch,$acl)
$actual=[IO.Directory]::GetAccessControl($scratch);$rules=@($actual.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
if(-not $actual.AreAccessRulesProtected -or $actual.GetOwner([Security.Principal.SecurityIdentifier]).Value -cne $sid.Value -or $rules.Count -ne 1 -or $rules[0].IdentityReference.Value -cne $sid.Value -or $rules[0].FileSystemRights -ne 'FullControl'){throw 'Exact fixture ACL differed.'}
$trust=Join-Path $scratch 'trust';$candidate=Join-Path $scratch 'candidate';$null=[IO.Directory]::CreateDirectory($trust);$null=[IO.Directory]::CreateDirectory($candidate)
$trusted=Join-Path $trust 'fixture.txt';[IO.File]::WriteAllText($trusted,'trust')
$tf=$null;$cf=$null;$sf=$null;$th=$null;$ch=$null
try{
    $tf=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($trust);$th=[IO.FileStream]::new($trusted,'Open','Read','Read')
    if(-not $tf.ExactFile($th,$trusted)){throw 'Held trust path refused.'}
    # Source acquisition needs to create only new distinct children with trust
    # ancestors already held. This is actual native behavior, not a mock.
    $asset=Join-Path $candidate 'candidate.bin';[IO.File]::WriteAllText($asset,'candidate')
    $receipt=Join-Path $scratch 'receipt.json';[IO.File]::WriteAllText($receipt,'receipt')
    $cf=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($candidate);$sf=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($scratch)
    $ch=[IO.FileStream]::new($asset,'Open','Read','Read')
    if(-not $cf.ExactFile($ch,$asset) -or -not $tf.Matches() -or -not $sf.Matches()){throw 'Candidate path closure failed.'}
    $denied=$false;try{$w=[IO.FileStream]::new($asset,'Open','Write','ReadWrite');$w.Dispose()}catch{$denied=$true};if(-not $denied){throw 'Held candidate write succeeded.'}
    $denied=$false;try{[IO.Directory]::Move($candidate,(Join-Path $scratch 'crossed'))}catch{$denied=$true};if(-not $denied){throw 'Held candidate directory moved.'}
    if(-not $cf.ExactFile($ch,$asset)){throw 'Held identity changed.'}
}finally{if($ch){$ch.Dispose()};if($th){$th.Dispose()};if($cf){$cf.Dispose()};if($sf){$sf.Dispose()};if($tf){$tf.Dispose()}}
'PASS: private ACL, native held ancestor and leaf, fresh materialization under held trust, blocked write/rename and one proof-before-transaction source order; no live action.'
