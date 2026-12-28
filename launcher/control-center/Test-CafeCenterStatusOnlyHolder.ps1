#Requires -Version 5.1
[CmdletBinding()]
param([string]$CompanionArtifactDirectory,[string]$HostArtifactDirectory,[switch]$LastVerifiedReview,[switch]$ClosedDiagnosticsReview)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterStatusOnlyHolderFixture-'+[guid]::NewGuid().ToString('N'))
$holder=Join-Path $root 'CafeControlCenterStatusOnlyHolder.ps1'
try{
 $built=& (Join-Path $PSScriptRoot 'New-CafeCenterStatusOnlyHolder.ps1') -OutputDirectory $root -LastVerifiedReview:$LastVerifiedReview -ClosedDiagnosticsReview:$ClosedDiagnosticsReview
 $expected=if($ClosedDiagnosticsReview){'8171345a0dffead15386aee2c0c88762b68f30e36022aa2c86070a44bc5b82e0'}elseif($LastVerifiedReview){'981217abbd5a73ff688a1de8f3e91843ca56f43f986ef037e5e4eae35efabab1'}else{'534687a1711c6c6c5c42b709f03d1b377e3c00bc771181746cf92543d0205875'}
 $length=if($ClosedDiagnosticsReview){31410}elseif($LastVerifiedReview){29763}else{26301}
 if($built.Status -cne 'NeedsIndependentHolderAttestation' -or $built.Sha256 -cne $expected -or $built.Bytes -ne $length){throw 'Holder build differs.'}
 # Actual disposable COM shortcut metadata only, never launch or change real Programs.
 . (Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderEntryReview.ps1')
 $digest=$built.Sha256;$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
 $entry=Join-Path $local ('CafeLauncher\ControlCenter\StatusOnlyHolder\'+$digest+'\CafeControlCenterStatusOnlyHolder.ps1')
 if($LastVerifiedReview){
  $refused=$false;try{New-CafeCenterHolderEntryArgumentsReview $entry $digest|Out-Null}catch{$refused=$true}
  if(-not $refused){throw 'New candidate incorrectly admitted by old wrapper.'}
 }else{
 $argsText=New-CafeCenterHolderEntryArgumentsReview $entry $digest
 if(-not $argsText.Contains('-VerifiedHolderEntryPath $p -VerifiedHolderDigest $h') -or $argsText.Length -gt 1023){throw 'Holder argument closure invalid.'}
 $refused=$false;try{New-CafeCenterHolderEntryArgumentsReview $holder $digest|Out-Null}catch{$refused=$true}
 if(-not $refused){throw 'Noncanonical holder wrapper admitted.'}
 $shortcut=Join-Path $root 'holder-fixture.lnk';$shell=New-Object -ComObject WScript.Shell;$lnk=$null
 try{
  $lnk=$shell.CreateShortcut($shortcut);$lnk.TargetPath=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe';$lnk.Arguments=$argsText;$lnk.WorkingDirectory=$root;$lnk.Save()
  [void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk);$lnk=$shell.CreateShortcut($shortcut)
  if($lnk.Arguments -cne $argsText){throw 'Actual COM holder shortcut truncated its verifier.'}
 }finally{if($lnk){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk)};[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell);if([IO.File]::Exists($shortcut)){[IO.File]::Delete($shortcut)}}
 }
 $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($holder,[ref]$tokens,[ref]$errors)
 if($errors.Count){throw 'Holder parser error.'}
 # Parser and projection tests use structural inputs only, never a native
 # installed receipt, operational proof, or a real owner run.
 $functions=@('ConvertFrom-CafeHolderReceipt','New-CafeHolderRows')
 if($LastVerifiedReview){$functions+=@('Format-CafeHolderObservedUtc','Set-CafeHolderOutcome','Update-CafeHolderCapture')}
 if($ClosedDiagnosticsReview){$functions+='Get-CafeHolderNativeFailure'}
 foreach($name in $functions){
  $fn=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
  if($fn.Count -ne 1){throw 'Unexpected holder function identity.'};. ([scriptblock]::Create($fn[0].Extent.Text))
 }
 $now=[DateTime]::UtcNow.Ticks
 $shape='{"schema":1,"status":"InstalledStatusOnlySelectionV1","runtime":"2026.12.28.2","agent":"2026.12.28.2","controller":"2026.12.26.6","nativeStatus":"Unknown","observedUtcTicks":'+$now+'}'+"`r`n"
 if((ConvertFrom-CafeHolderReceipt $shape $false 0 $now) -ne $now){throw 'Closed fixture receipt rejected.'}
 foreach($bad in @($shape.Replace('InstalledStatusOnlySelectionV1','InstalledActiveSelectionProofOnlyV1'),$shape.Replace('2026.12.28.2','2026.12.27.4'),($shape+'extra'),$shape.Replace([string]$now,[string]($now-[TimeSpan]::FromSeconds(16).Ticks)),$shape.Replace([string]$now,[string]($now+1)))){
  if(ConvertFrom-CafeHolderReceipt $bad $false 0 $now){throw 'Invalid structural receipt accepted.'}
 }
 if((ConvertFrom-CafeHolderReceipt $shape $true 0 $now) -or (ConvertFrom-CafeHolderReceipt $shape $false 71 $now)){throw 'Native failure promoted.'}
 $rows=@(if($LastVerifiedReview){New-CafeHolderRows $now $true}else{New-CafeHolderRows $now})
 if($rows.Count -ne 4 -or $rows[3].Version -cne 'Unknown' -or @($rows|Where-Object Running -cne 'Unknown').Count -or @($rows|Where-Object Startup -cne 'Unknown').Count){throw 'Structural rows promoted live health.'}
 if($LastVerifiedReview){
  $view=@{Header=@{Text=''};Notice=@{Text=''};Model=@{Reload={}}}
  $state=@{Rows=@(New-CafeHolderRows);LastTicks=0L;Fresh=$false;Outcome='NotChecked';Process=$null;RetryBlocked=$false}
  Set-CafeHolderOutcome $state $view InvalidReceipt
  if($state.LastTicks -ne 0 -or @($state.Rows|Where-Object Version -cne 'Unknown').Count -or $view.Notice.Text -notmatch 'no accepted proof'){throw 'Invalid first capture invented history.'}
  $t=$now-[TimeSpan]::FromSeconds(16).Ticks
  Set-CafeHolderOutcome $state $view Verified $t
  Update-CafeHolderCapture $state $view $null
  if($state.Fresh -or $state.LastTicks -ne $t -or $state.Rows[0].Version -cne '2026.12.28.2' -or $state.Rows[2].Version -cne '2026.12.26.6' -or $state.Rows[3].Version -cne 'Unknown' -or $state.Rows[0].Health -notmatch 'Last verified \(stale\)' -or $view.Header.Text -notmatch 'Last verified \(stale\)'){throw 'Structural stale history differs.'}
  foreach($failure in 'StartUnavailable','BundleChanged','Timeout','OutputTooLong','NativeError','NativeNonzero','InvalidReceipt','TransportUnavailable'){
   Set-CafeHolderOutcome $state $view Checking
   Set-CafeHolderOutcome $state $view $failure
   if($state.Fresh -or $state.LastTicks -ne $t -or $state.Rows[0].Version -cne '2026.12.28.2' -or $state.Rows[0].Health -notmatch 'UTC' -or @($state.Rows|Where-Object Running -cne 'Unknown').Count -or @($state.Rows|Where-Object Startup -cne 'Unknown').Count){throw 'Failed refresh erased/authorized history.'}
  }
  $refused=$false;try{Set-CafeHolderOutcome $state $view 'Untrusted raw error'}catch{$refused=$true}
  if(-not $refused){throw 'Unclosed diagnostics category accepted.'}
  if($ClosedDiagnosticsReview){
   $reason='{"schema":1,"status":"InstalledProofUnavailable","reason":"ScopeFence"}'+"`r`n"
   $label=Get-CafeHolderNativeFailure $reason 71
   if($label -cne 'Native proof unavailable: ScopeFence'){throw 'Closed native gate lost.'}
   Set-CafeHolderOutcome $state $view NativeNonzero 0 $label
   if($view.Notice.Text -notmatch 'ScopeFence' -or $state.LastTicks -ne $t -or $state.Fresh){throw 'Closed gate projection differed.'}
   foreach($bad in @($reason.Replace('ScopeFence','UntrustedSecretPath'),($reason+'extra'),$reason.Replace('ScopeFence','scopefence'))){
    if((Get-CafeHolderNativeFailure $bad 71) -cne 'Native proof did not complete successfully'){throw 'Unclosed native output reported.'}
   }
   if((Get-CafeHolderNativeFailure $reason 0) -cne 'Native proof did not complete successfully' -or (Get-CafeHolderNativeFailure '' 69) -cne 'Native owner admission unavailable' -or (Get-CafeHolderNativeFailure '' 70) -cne 'Native containment or capture unavailable' -or (Get-CafeHolderNativeFailure '' 72) -cne 'Native bundle or host unavailable'){throw 'Native exit classification differed.'}
   Set-CafeHolderOutcome $state $view NativeNonzero 0 'UntrustedSecretPath'
   if($view.Notice.Text -match 'UntrustedSecretPath'){throw 'Unclosed failure label displayed.'}
  }
 }
 $old=$ErrorActionPreference;$ErrorActionPreference='Continue';try{$normal=& powershell.exe -NoProfile -NonInteractive -File $holder 2>&1;$normalExit=$LASTEXITCODE}finally{$ErrorActionPreference=$old}
 if($normalExit -eq 0 -or ($normal|Out-String) -notmatch 'Independently admitted fixed holder entry required'){throw 'Scratch normal holder launch admitted.'}
 if([bool]$CompanionArtifactDirectory -ne [bool]$HostArtifactDirectory){throw 'Both exact artifact directories are required.'}
 if($CompanionArtifactDirectory){
  foreach($n in 'CafeControlCenter.ps1','control-center-proof.jsonl'){[IO.File]::Copy((Join-Path $CompanionArtifactDirectory $n),(Join-Path $root $n),$false)}
  foreach($n in 'CafeControlCenterInstalledProof.exe','installed-proof-manifest.json','approved-plan.json','installed-proof-host-proof.jsonl'){[IO.File]::Copy((Join-Path $HostArtifactDirectory $n),(Join-Path $root $n),$false)}
  $result=& powershell.exe -NoProfile -NonInteractive -File $holder -VerifyBundleOnly
  $fixtureResult=if($LastVerifiedReview){'VerifiedBundleLastVerifiedFixtureOnly'}else{'VerifiedBundleFixtureOnly'}
  if($LASTEXITCODE -or $result -cne $fixtureResult){throw 'Actual independent disposable holder bundle failed.'}
  # Tampered proof must refuse before any native host launch.
  $proof=Join-Path $root 'installed-proof-host-proof.jsonl';$data=[IO.File]::ReadAllBytes($proof);$data[0]=$data[0] -bxor 1;[IO.File]::WriteAllBytes($proof,$data)
  $old=$ErrorActionPreference;$ErrorActionPreference='Continue';try{$bad=& powershell.exe -NoProfile -NonInteractive -File $holder -VerifyBundleOnly 2>&1;$badExit=$LASTEXITCODE}finally{$ErrorActionPreference=$old}
  if($badExit -eq 0 -or ($bad|Out-String) -notmatch 'Exact holder input differs'){throw 'Tampered exact holder proof accepted.'}
  if($LastVerifiedReview){'PASS: actual genuine retained proof, real disposable four-card form starts Unknown, structural accepted/stale/failed-refresh history transitions retain only last proof with no actions; tampered proof refused. No native owner process.'}
  else{'PASS: actual genuine retained companion/host/manifest/plan proof verified; real disposable four-card form stays Unknown/no actions; tampered proof refused. No native owner process.'}
 }
 'PASS: exact source-only holder, normal scratch entry refused, structural receipt rejects wrong scope/error/stale; installed status only.'
}finally{
 # Fixed names in our fresh scratch only; no recursive deletion.
 if([IO.Directory]::Exists($root) -and ([IO.File]::GetAttributes($root)-band [IO.FileAttributes]::ReparsePoint) -eq 0){
  foreach($name in 'CafeControlCenterStatusOnlyHolder.ps1','CafeControlCenter.ps1','control-center-proof.jsonl','CafeControlCenterInstalledProof.exe','installed-proof-manifest.json','approved-plan.json','installed-proof-host-proof.jsonl'){
   $f=Join-Path $root $name;if([IO.File]::Exists($f)){[IO.File]::Delete($f)}
  }
  [IO.Directory]::Delete($root,$false)
 }
}
 # Expected negative child exit codes are already asserted; do not propagate them as fixture failure.
exit 0
