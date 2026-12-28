#Requires -Version 5.1
[CmdletBinding()]
param([string]$CompanionArtifactDirectory,[string]$HostArtifactDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterStatusOnlyHolderFixture-'+[guid]::NewGuid().ToString('N'))
$holder=Join-Path $root 'CafeControlCenterStatusOnlyHolder.ps1'
try{
 $built=& (Join-Path $PSScriptRoot 'New-CafeCenterStatusOnlyHolder.ps1') -OutputDirectory $root
 if($built.Status -cne 'NeedsIndependentHolderAttestation' -or $built.Sha256 -cne '534687a1711c6c6c5c42b709f03d1b377e3c00bc771181746cf92543d0205875' -or $built.Bytes -ne 26301){throw 'Holder build differs.'}
 # Actual disposable COM shortcut metadata only, never launch or change real Programs.
 . (Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderEntryReview.ps1')
 $digest=$built.Sha256;$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
 $entry=Join-Path $local ('CafeLauncher\ControlCenter\StatusOnlyHolder\'+$digest+'\CafeControlCenterStatusOnlyHolder.ps1')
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
 $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($holder,[ref]$tokens,[ref]$errors)
 if($errors.Count){throw 'Holder parser error.'}
 # Parser and projection tests use structural inputs only, never a native
 # installed receipt, operational proof, or a real owner run.
 foreach($name in 'ConvertFrom-CafeHolderReceipt','New-CafeHolderRows'){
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
 $rows=@(New-CafeHolderRows $now)
 if($rows.Count -ne 4 -or $rows[3].Version -cne 'Unknown' -or @($rows|Where-Object Running -cne 'Unknown').Count -or @($rows|Where-Object Startup -cne 'Unknown').Count){throw 'Structural rows promoted live health.'}
 $old=$ErrorActionPreference;$ErrorActionPreference='Continue';try{$normal=& powershell.exe -NoProfile -NonInteractive -File $holder 2>&1;$normalExit=$LASTEXITCODE}finally{$ErrorActionPreference=$old}
 if($normalExit -eq 0 -or ($normal|Out-String) -notmatch 'Independently admitted fixed holder entry required'){throw 'Scratch normal holder launch admitted.'}
 if([bool]$CompanionArtifactDirectory -ne [bool]$HostArtifactDirectory){throw 'Both exact artifact directories are required.'}
 if($CompanionArtifactDirectory){
  foreach($n in 'CafeControlCenter.ps1','control-center-proof.jsonl'){[IO.File]::Copy((Join-Path $CompanionArtifactDirectory $n),(Join-Path $root $n),$false)}
  foreach($n in 'CafeControlCenterInstalledProof.exe','installed-proof-manifest.json','approved-plan.json','installed-proof-host-proof.jsonl'){[IO.File]::Copy((Join-Path $HostArtifactDirectory $n),(Join-Path $root $n),$false)}
  $result=& powershell.exe -NoProfile -NonInteractive -File $holder -VerifyBundleOnly
  if($LASTEXITCODE -or $result -cne 'VerifiedBundleFixtureOnly'){throw 'Actual independent disposable holder bundle failed.'}
  # Tampered proof must refuse before any native host launch.
  $proof=Join-Path $root 'installed-proof-host-proof.jsonl';$data=[IO.File]::ReadAllBytes($proof);$data[0]=$data[0] -bxor 1;[IO.File]::WriteAllBytes($proof,$data)
  $old=$ErrorActionPreference;$ErrorActionPreference='Continue';try{$bad=& powershell.exe -NoProfile -NonInteractive -File $holder -VerifyBundleOnly 2>&1;$badExit=$LASTEXITCODE}finally{$ErrorActionPreference=$old}
  if($badExit -eq 0 -or ($bad|Out-String) -notmatch 'Exact holder input differs'){throw 'Tampered exact holder proof accepted.'}
  'PASS: actual genuine retained companion/host/manifest/plan proof verified; real disposable four-card form stays Unknown/no actions; tampered proof refused. No native owner process.'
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
