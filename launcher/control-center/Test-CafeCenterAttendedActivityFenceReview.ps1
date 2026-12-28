#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Actual disposable lock sharing, no installed state or owner operation.
Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Threading;
public static class CafeCenterActivityFenceFixture {
 public static void ReleaseLater(FileStream stream,int ms){
  ThreadPool.QueueUserWorkItem(delegate(object ignored){Thread.Sleep(ms);stream.Dispose();});
 }
}
"@
# Source AST must keep genuine ShouldProcess before any acquisition and
# the one existing switching transaction, with exact proof verification first.
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderAdmissionReview.psm1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Switch source does not parse.'}
$fn=@($ast.FindAll({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Switch-CafeVerifiedStatusOnlyHolderSelection'},$true))
if($fn.Count -ne 1){throw 'Exact dedicated Switch source missing.'}
$text=$fn[0].Extent.Text
$ordered=@('Get-HolderAdmissionProofInputs','Read-CenterVerifiedAsset','$PSCmdlet.ShouldProcess','Open-HolderAdmissionSwitchActivityFence','ExistingDesktopSessionLockUnavailable','Switch-CenterAt')
$prior=-1
foreach($mark in $ordered){$next=$text.IndexOf($mark,[StringComparison]::Ordinal);if($next -le $prior){throw 'Proof, consent, activity, desktop and operation order changed.'};$prior=$next}
if(([regex]::Matches($text,'\bSwitch-CenterAt\b')).Count -ne 1){throw 'Dedicated Switch may repeat native operation.'}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterActivityWaitFixture-'+[guid]::NewGuid().ToString('N'))
$managed=Join-Path $root 'Managed';$null=[IO.Directory]::CreateDirectory($managed)
$path=Join-Path $managed 'activity.lock'
[IO.File]::WriteAllText($path,'fixture',[Text.UTF8Encoding]::new($false))
$before=(Get-FileHash -LiteralPath $path).Hash
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderAdmissionReview.psm1') -PassThru -DisableNameChecking
try{
 $h=[IO.FileStream]::new($path,'Open','ReadWrite','None')
 [CafeCenterActivityFenceFixture]::ReleaseLater($h,450)
 $watch=[Diagnostics.Stopwatch]::StartNew()
 $r=& $m {param($root) Open-HolderAdmissionSwitchActivityFence $root {$true}} $root
 if($r.Status -cne 'Acquired' -or $r.Held -isnot [IO.FileStream] -or -not $r.Held.CanWrite -or $watch.ElapsedMilliseconds -lt 300 -or $watch.ElapsedMilliseconds -gt 3000){throw 'Actual transient sharing retry refused or unbounded.'}
 try{$blocked=$false;try{$foreign=[IO.FileStream]::new($path,'Open','Read','None');$foreign.Dispose()}catch{$blocked=$true};if(-not $blocked){throw 'Returned lease not exclusive.'}}finally{$r.Held.Dispose()}
 $h=[IO.FileStream]::new($path,'Open','ReadWrite','None')
 try{
  $watch.Restart();$r=& $m {param($root) Open-HolderAdmissionSwitchActivityFence $root {$true}} $root
  if($r.Status -cne 'Deferred' -or $r.Category -cne 'ExistingActivityLockTimeout' -or $watch.ElapsedMilliseconds -lt 2200 -or $watch.ElapsedMilliseconds -gt 3500 -or -not $h.CanWrite){throw 'Persistent owner lock not safely deferred.'}
 }finally{$h.Dispose()}
 # Eligibility changes after its first check, while acquiring free lock.
 $r=& $m {param($root)
  $count=@{Value=0};$guard={$count.Value++;$count.Value -eq 1}.GetNewClosure()
  Open-HolderAdmissionSwitchActivityFence $root $guard
 } $root
 if($r.Status -cne 'Deferred' -or $r.Category -cne 'ScopeOrIdleChanged'){throw 'Changed post-acquisition eligibility accepted.'}
 $h=[IO.FileStream]::new($path,'Open','ReadWrite','None');$h.Dispose()
 if((Get-FileHash -LiteralPath $path).Hash -cne $before){throw 'Fixture lock bytes changed.'}
 [IO.File]::Delete($path)
 $watch.Restart();$r=& $m {param($root) Open-HolderAdmissionSwitchActivityFence $root {$true}} $root
 if($r.Status -cne 'Deferred' -or $r.Category -cne 'ExistingActivityLockUnavailable' -or [IO.File]::Exists($path) -or $watch.ElapsedMilliseconds -gt 1000){throw 'Missing lock created or retried.'}
 'PASS: real short sharing release, held exclusive lease, bounded persistent refusal, changed eligibility releases gate, missing lock not created/retried.'
}finally{Remove-Module $m -ErrorAction SilentlyContinue}
