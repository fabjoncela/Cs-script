#Requires -Version 5.1
[CmdletBinding()]
param([switch]$VerifyBundleOnly,[string]$VerifiedHolderEntryPath,[string]$VerifiedHolderDigest,
 [int]$VerifiedHolderBytes,[string]$VerifiedHolderBuildSource,[string]$VerifiedHolderProofSha256,[int]$VerifiedHolderProofBytes)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Distinct durable status-only candidate. A future separate independent
# holder attestation and owner admission are mandatory; not the canonical
# companion/shortcut and never an operational binding.
$script:DurableUtf=[Text.UTF8Encoding]::new($false,$true)
$script:DurableHolderPlanText=$script:DurableUtf.GetString([Convert]::FromBase64String('__PLAN_B64__'))
$script:DurableHolderPlanSha='__PLAN_SHA__'
$script:DurableInputsSource=$script:DurableUtf.GetString([Convert]::FromBase64String('__INPUTS_B64__'))
$script:DurableDiagnosticSource=$script:DurableUtf.GetString([Convert]::FromBase64String('__DIAGNOSTICS_B64__'))
$script:DurableFenceSource=$script:DurableUtf.GetString([Convert]::FromBase64String('__FENCE_B64__'))
. ([scriptblock]::Create($script:DurableInputsSource))
function New-CafeDurableHolderRows($Display){
 $known=$Display.InstalledProofState -cin @('VerifiedInstalledOnly','LastVerifiedStale')
 $fresh=$Display.InstalledProofState -ceq 'VerifiedInstalledOnly'
 foreach($item in @(@('cafe','Managed Cafe',$Display.InstalledCafe),@('agent','Cafe Home Agent',$Display.InstalledAgent),
    @('controller','Home Controller',$Display.InstalledController),@('starter','Home Starter','Unknown'))){
  $observed=$known -and $item[0] -cne 'starter'
  $health=if($observed){if($fresh){'Installed version verified; live health Unknown'}else{'Last verified (stale); live health Unknown'}}else{'Unknown'}
  if($observed){$health+=' | '+$Display.ObservedUtc}
  [pscustomobject]@{Id=$item[0];Component=$item[1];Version=if($observed){$item[2]}else{'Unknown'};
   Health=$health;Running='Unknown';Startup='Unknown';Update='Not checked';VersionState=if($observed){if($fresh){'VerifiedRuntime'}else{'HistoricalVerified'}}else{'Unavailable'};
   ReasonCode=if($observed){if($fresh){'DurableInstalledVerifiedOnly'}else{'DurableInstalledLastVerified'}}else{'DurableInstalledUnknown'};CheckedUtc=if($observed){$Display.ObservedUtc}else{$null}}
 }
}
function Update-CafeDurableHolderView($State,$View,[long]$Now){
 $d=Get-CafeCenterDurableStatusDisplayReview $State.History $Now
 $State.Rows=@(New-CafeDurableHolderRows $d)
 $View.Header.Text=if($State.History.Outcome -ceq 'Checking'){'Checking installed version proof...'}
   elseif($d.InstalledProofState -ceq 'VerifiedInstalledOnly'){'Installed versions verified; live health Unknown'}
   elseif($d.InstalledProofState -ceq 'LastVerifiedStale'){'Last verified (stale); live health Unknown'}
   elseif($State.History.Outcome -ceq 'NotChecked'){'Installed versions not checked; live health Unknown'}else{'Installed version proof unavailable'}
 $last=if($d.ObservedUtcTicks -gt 0){'; last accepted proof '+$d.ObservedUtc}else{'; no accepted proof this session'}
 $View.Notice.Text='Installed-status Center | '+$d.Diagnostic+$last+'. Live health and controls unavailable.'
 & $View.Model.Reload
 if($View.Cards.Count -ne 4 -or $View.Model.Actions.Count -ne 0 -or $View.Buttons.Count -ne 0){throw 'Unexpected durable status view action or row scope.'}
}
function Add-CafeDurableHolderEvent($State,$View,[string]$Outcome,[long]$Now,[int]$Duration=-1){
 Add-CafeCenterDurableStatusEventReview $State.History $Outcome $Now $Duration
 Update-CafeDurableHolderView $State $View $Now
}
function Add-CafeDurableHolderCapture($State,$View,[string]$Text,[bool]$ErrorPresent,[int]$ExitCode,[long]$Now,[int]$Duration=-1){
 $null=Add-CafeCenterDurableStatusCaptureReview $State.History $Text $ErrorPresent $ExitCode $Now $Duration
 Update-CafeDurableHolderView $State $View $Now
}
function New-CafeDurableHolderDiagnosticsView($State){
 $form=[Windows.Forms.Form]::new();$form.Text='Installed status diagnostics';$form.AccessibleName='Redacted installed status diagnostics';$form.Size=[Drawing.Size]::new(690,420);$form.MinimumSize=[Drawing.Size]::new(420,260);$form.StartPosition='CenterParent'
 $panel=[Windows.Forms.TableLayoutPanel]::new();$panel.Dock='Fill';$panel.ColumnCount=1;$panel.RowCount=2
 [void]$panel.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent',100));[void]$panel.RowStyles.Add([Windows.Forms.RowStyle]::new('AutoSize'))
 $box=[Windows.Forms.TextBox]::new();$box.Multiline=$true;$box.ReadOnly=$true;$box.ScrollBars='Both';$box.WordWrap=$false;$box.Dock='Fill'
 $box.AccessibleName='Bounded redacted status diagnostic log'
 $lines=@(Get-CafeCenterDurableStatusDiagnosticLogReview $State.History)
 $box.Text=if($lines.Count){$lines -join ([string][char]13+[char]10)}else{'No status diagnostics recorded in this window.'}
 $close=[Windows.Forms.Button]::new();$close.Text='Close';$close.AutoSize=$true;$close.DialogResult='Cancel';$close.AccessibleName='Close diagnostics'
 $panel.Controls.Add($box,0,0);$panel.Controls.Add($close,0,1);$form.Controls.Add($panel);$form.CancelButton=$close
 return @{Form=$form;TextBox=$box}
}
function Show-CafeDurableHolderDiagnostics($State,$View){
 $diag=New-CafeDurableHolderDiagnosticsView $State
 try{[void]$diag.Form.ShowDialog($View.Form)}finally{$diag.Form.Dispose()}
}
function New-CafeDurableHolderView($State){
 # Exact already authenticated status-only companion is dot-sourced by the
 # caller, NoShow; no root or adapter is ever supplied to its view.
 $inventory={@($State.Rows)}.GetNewClosure()
 $view=New-CafeCenterForm -Inventory $inventory
 if($view.Model.Actions.Count -ne 0 -or $view.Buttons.Count -ne 0){$view.Form.Dispose();throw 'Unexpected operational durable view.'}
 $view.Form.Text='Cafe Control Center (verified installed status only)'
 $view.DeepCheck.Visible=$false
 # Existing Activity handler is inert without Root. Only this new handler
 # exposes the closed in-memory diagnostics, not installed Activity history.
 $view.Activity.Text='Diagnostics';$view.Activity.AccessibleName='Show redacted installed-status diagnostics';$view.Activity.Visible=$true
 $show=Get-Command Show-CafeDurableHolderDiagnostics -CommandType Function
 $view.Activity.Add_Click({& $show $State $view}.GetNewClosure())
 Update-CafeDurableHolderView $State $view ([DateTime]::UtcNow.Ticks)
 return $view
}
function Stop-CafeDurableHolderCapture($State){
 if($State.Process){
  try{if(-not $State.Process.HasExited){$State.RetryBlocked=$true}}catch{$State.RetryBlocked=$true}
  # Native wrapper bounds and owns child lifetime. No kill/restart/replay.
  try{$State.Process.StandardOutput.Dispose();$State.Process.StandardError.Dispose()}catch{}
  $State.Process.Dispose();$State.Process=$null
 }
}
function Start-CafeDurableHolderCapture($State,$View,$Bundle){
 if(-not $State.Admitted -or $State.Process -or $State.RetryBlocked){return}
 Add-CafeDurableHolderEvent $State $View Checking ([DateTime]::UtcNow.Ticks)
 $View.Refresh.Enabled=$false;$outcome='BundleChanged'
 try{
  Assert-CafeDurableHolderAdmittedBundle $Bundle
  $outcome='StartUnavailable'
  $info=[Diagnostics.ProcessStartInfo]::new($Bundle.Files['CafeControlCenterDurableInstalledProof.exe'].Name,'--verify-durable-installed-selection')
  $info.WorkingDirectory=[IO.Path]::GetDirectoryName($info.FileName);$info.UseShellExecute=$false;$info.CreateNoWindow=$true
  $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
  $info.StandardOutputEncoding=[Text.UTF8Encoding]::new($false,$true);$info.StandardErrorEncoding=[Text.UTF8Encoding]::new($false,$true)
  $State.Clock=[Diagnostics.Stopwatch]::StartNew();$State.RetryBlocked=$true;$State.Process=[Diagnostics.Process]::Start($info)
  if(-not $State.Process){throw 'Durable proof did not start.'};$State.RetryBlocked=$false
  $outcome='TransportUnavailable'
  $State.Buffer=[char[]]::new(257);$State.Count=0;$State.Eof=$false;$State.Error=[char[]]::new(1)
  $State.Read=$State.Process.StandardOutput.ReadAsync($State.Buffer,0,$State.Buffer.Length)
  $State.ErrorRead=$State.Process.StandardError.ReadAsync($State.Error,0,1)
 }catch{Stop-CafeDurableHolderCapture $State;Add-CafeDurableHolderEvent $State $View $outcome ([DateTime]::UtcNow.Ticks);$View.Refresh.Enabled= -not $State.RetryBlocked}
}
function Update-CafeDurableHolderCapture($State,$View,$Bundle){
 $now=[DateTime]::UtcNow.Ticks
 if(-not $State.Process){
  if($State.History.Fresh -and (Get-CafeCenterDurableStatusDisplayReview $State.History $now).InstalledProofState -cne 'VerifiedInstalledOnly'){
   Add-CafeDurableHolderEvent $State $View Stale $now
  }
  return
 }
 $done=$false;$capture=$false;$outcome='TransportUnavailable';$text='';$exit=0
 try{
  # Native child deadline 65s; holder is bounded independently at 75s.
  if($State.Clock.ElapsedMilliseconds -ge 75000){$outcome='Timeout';throw 'Durable proof timed out.'}
  if(-not $State.Eof -and $State.Read.IsCompleted){
   $n=$State.Read.GetAwaiter().GetResult()
   if($n -eq 0){$State.Eof=$true}else{
    $State.Count+=$n;if($State.Count -gt 256){$outcome='OutputTooLong';throw 'Durable proof output too long.'}
    $State.Read=$State.Process.StandardOutput.ReadAsync($State.Buffer,$State.Count,$State.Buffer.Length-$State.Count)
   }
  }
  if($State.ErrorRead.IsCompleted -and $State.ErrorRead.GetAwaiter().GetResult() -ne 0){$outcome='NativeError';throw 'Durable proof emitted error text.'}
  if($State.Eof -and $State.Process.HasExited -and $State.ErrorRead.IsCompleted){
   $outcome='BundleChanged';Assert-CafeDurableHolderAdmittedBundle $Bundle
   $text=[string]::new($State.Buffer,0,$State.Count);$exit=$State.Process.ExitCode;$capture=$true;$done=$true
  }
 }catch{$done=$true}
 if($done){
  $elapsed=[int][Math]::Min(120000,$State.Clock.ElapsedMilliseconds)
  Stop-CafeDurableHolderCapture $State
  $now=[DateTime]::UtcNow.Ticks
  if($capture){Add-CafeDurableHolderCapture $State $View $text $false $exit $now $elapsed}
  else{Add-CafeDurableHolderEvent $State $View $outcome $now $elapsed}
  $View.Refresh.Enabled= -not $State.RetryBlocked
 }
}
function Open-CafeDurableHolderSelfProof([string]$Directory,[string]$EntryPath,[string]$Digest,[int]$Bytes,
 [string]$ProofDirectory,[string]$BuildSource,[string]$ProofDigest,[int]$ProofBytes,[string]$TrustDirectory){
 # Admit the holder itself independently BEFORE reading the prospective
 # host/companion. A missing or wrong companion can then show a fixed Unknown
 # form only after actual self proof, not after caller-supplied digest alone.
 $bundle=@{Files=@{};Pins=@{};Fences=[Collections.Generic.List[IDisposable]]::new()}
 try{
  $type='CafeLauncher.CenterNative.InstalledSelectionPathFence' -as [type]
  $hf=$type::Hold($Directory);$bundle.Fences.Add($hf)
  $pf=$type::Hold($ProofDirectory);$bundle.Fences.Add($pf)
  $tf=$type::Hold($TrustDirectory);$bundle.Fences.Add($tf)
  Assert-CafeDurableHolderDirectory $ProofDirectory @('durable-holder-proof.jsonl') $pf
  $bundle.Files['CafeControlCenterDurableStatusHolder.ps1']=Open-CafeDurableHolderExact $EntryPath @($Bytes,$Digest) $hf
  $bundle.Pins['CafeControlCenterDurableStatusHolder.ps1']=@{Pin=@($Bytes,$Digest);Fence=$hf}
  $bundle.Files['durable-holder-proof.jsonl']=Open-CafeDurableHolderExact (Join-Path $ProofDirectory 'durable-holder-proof.jsonl') @($ProofBytes,$ProofDigest) $pf
  $bundle.Pins['durable-holder-proof.jsonl']=@{Pin=@($ProofBytes,$ProofDigest);Fence=$pf}
  $tp=Get-CafeDurableHolderKnownTrustPins
  foreach($name in $tp.Keys){
   $pin=$tp[$name];$bundle.Files[$name]=Open-CafeDurableHolderExact (Join-Path $TrustDirectory $name) $pin $tf
   $bundle.Pins[$name]=@{Pin=$pin;Fence=$tf}
  }
  $sig=Get-AuthenticodeSignature -LiteralPath $bundle.Files['gh.exe'].Name
  if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature refused.'}
  Verify-CafeDurableHolderSubject $bundle 'CafeControlCenterDurableStatusHolder.ps1' 'durable-holder-proof.jsonl' 'cafe-control-center-durable-status-holder-build.yml' 'refs/heads/main' $BuildSource
  Assert-CafeDurableHolderHeld $bundle
  return $bundle
 }catch{Close-CafeDurableHolderInputs $bundle;throw}
}
function Assert-CafeDurableHolderAdmittedBundle($Bundle){
 if(-not $Bundle.SelfProof){throw 'Separate admitted holder proof unavailable.'}
 Assert-CafeDurableHolderHeld $Bundle.SelfProof
 Assert-CafeDurableHolderHeld $Bundle
}
function New-CafeDurableHolderUnavailableView {
 # Only used after independent self proof, never load an unverified
 # companion merely to show refusal. All text is fixed and non-sensitive.
 Add-Type -AssemblyName System.Windows.Forms
 Add-Type -AssemblyName System.Drawing
 $form=[Windows.Forms.Form]::new();$form.Text='Cafe Control Center (installed status unavailable)';$form.StartPosition='CenterScreen';$form.Size=[Drawing.Size]::new(570,350)
 $form.MinimumSize=[Drawing.Size]::new(430,280);$form.AccessibleName='Installed status proof unavailable'
 $box=[Windows.Forms.TextBox]::new();$box.Multiline=$true;$box.ReadOnly=$true;$box.ScrollBars='Vertical';$box.Dock='Fill'
 $box.AccessibleName='Closed status refusal category'
 $box.Text=@('Installed versions unavailable','Managed Cafe: Unknown','Cafe Home Agent: Unknown','Home Controller: Unknown','Home Starter: Unknown','','Diagnostic: BundleChanged','The companion or native status bundle is unavailable or did not verify.','No live health or controls; no retry was started.') -join ([string][char]13+[char]10)
 $close=[Windows.Forms.Button]::new();$close.Text='Close';$close.DialogResult='Cancel';$close.Dock='Bottom';$form.CancelButton=$close
 $form.Controls.Add($box);$form.Controls.Add($close)
 return @{Form=$form;TextBox=$box}
}
function Show-CafeDurableHolderUnavailable {
 $fallback=New-CafeDurableHolderUnavailableView
 try{[void]$fallback.Form.ShowDialog()}finally{$fallback.Form.Dispose()}
}
# BEGIN DISTINCT ENTRY
$bundle=$null;$selfBundle=$null;$view=$null;$timer=$null;$diagModule=$null;$state=$null
try{
 if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Windows PowerShell 5.1 required.'}
 $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
 $trust=Join-Path $local 'CafeLauncher\GitHubTrust\Home'
 if($VerifyBundleOnly){
  if($VerifiedHolderEntryPath -or $VerifiedHolderDigest -or $VerifiedHolderBytes -or $VerifiedHolderBuildSource -or $VerifiedHolderProofSha256 -or $VerifiedHolderProofBytes){throw 'Fixture cannot accept admitted holder coordinates.'}
  $directory=[IO.Path]::GetFullPath($PSScriptRoot)
  $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
  if([IO.Path]::GetDirectoryName($directory) -ine $temp -or [IO.Path]::GetFileName($directory) -cnotmatch '\ACafeCenterDurableHolderFixture-[a-f0-9]{32}\z'){throw 'Fixed disposable holder fixture required.'}
 }else{
  if(-not (Test-CafeDurableHolderInputHash $VerifiedHolderDigest 64) -or -not (Test-CafeDurableHolderInputHash $VerifiedHolderBuildSource 40) -or
     -not (Test-CafeDurableHolderInputHash $VerifiedHolderProofSha256 64) -or -not (Test-CafeDurableHolderInputNumber $VerifiedHolderBytes 1 256KB) -or
     -not (Test-CafeDurableHolderInputNumber $VerifiedHolderProofBytes 1 4MB) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){throw 'Separate independently admitted durable holder required.'}
  $expected=Join-Path $local ('CafeLauncher\ControlCenter\DurableStatusHolder\'+$VerifiedHolderDigest+'\CafeControlCenterDurableStatusHolder.ps1')
  if($VerifiedHolderEntryPath -ine $expected -or [IO.Path]::GetFullPath($VerifiedHolderEntryPath) -ine $VerifiedHolderEntryPath){throw 'Separate independently admitted durable holder required.'}
  $directory=[IO.Path]::GetDirectoryName($expected)
  $proofDirectory=Join-Path $local ('CafeLauncher\ControlCenter\DurableStatusHolderProofs\'+$VerifiedHolderDigest)
 }
 Initialize-CafeDurableHolderFence $script:DurableFenceSource
 if(-not $VerifyBundleOnly){$selfBundle=Open-CafeDurableHolderSelfProof $directory $expected $VerifiedHolderDigest $VerifiedHolderBytes $proofDirectory $VerifiedHolderBuildSource $VerifiedHolderProofSha256 $VerifiedHolderProofBytes $trust}
 try{
  $plan=ConvertFrom-CafeDurableHolderPlanReview $script:DurableHolderPlanText $script:DurableHolderPlanSha
  $bundle=Open-CafeDurableHolderInputsReview $plan $directory $directory $trust -CombinedHolder
  $bundle.SelfProof=$selfBundle
  if(-not $VerifyBundleOnly){Assert-CafeDurableHolderAdmittedBundle $bundle}
  # Only held independently verified exact companion bytes enter the UI.
  $diagModule=New-Module -ScriptBlock ([scriptblock]::Create($script:DurableDiagnosticSource))
  Import-Module $diagModule -DisableNameChecking
  . ([scriptblock]::Create($script:DurableUtf.GetString((Read-CafeDurableHolderHeldBytes $bundle.Files['CafeControlCenter.ps1'] 128KB)))) -NoShow
  $state=@{History=(New-CafeCenterDurableStatusHistoryReview $bundle.Manifest.controller.version);Rows=@();Process=$null;RetryBlocked=$false;Admitted=(-not $VerifyBundleOnly)}
  $state.Rows=@(New-CafeDurableHolderRows (Get-CafeCenterDurableStatusDisplayReview $state.History ([DateTime]::UtcNow.Ticks)))
  $view=New-CafeDurableHolderView $state
 }catch{
  if(-not $selfBundle){throw}
  Assert-CafeDurableHolderHeld $selfBundle
  Show-CafeDurableHolderUnavailable
  return
 }
 if($VerifyBundleOnly){
  $view.Form.CreateControl();$view.Form.PerformLayout()
  if($view.Cards.Count -ne 4 -or @($state.Rows|Where-Object Version -cne 'Unknown').Count -or $state.Admitted -or $state.Process){throw 'Disposable holder form escaped Unknown state.'}
  'VerifiedDurableHolderBundleAndFormReviewOnly';return
 }
 $timer=[Windows.Forms.Timer]::new();$timer.Interval=100
 $start=Get-Command Start-CafeDurableHolderCapture -CommandType Function;$update=Get-Command Update-CafeDurableHolderCapture -CommandType Function
 $view.Refresh.Add_Click({& $start $state $view $bundle}.GetNewClosure())
 $timer.Add_Tick({& $update $state $view $bundle}.GetNewClosure())
 $view.Form.Add_Shown({$timer.Start();& $start $state $view $bundle}.GetNewClosure())
 try{[void]$view.Form.ShowDialog()}finally{$timer.Stop()}
}finally{
 if($state){Stop-CafeDurableHolderCapture $state}
 if($timer){$timer.Dispose()};if($view){$view.Form.Dispose()}
 if($diagModule){Remove-Module $diagModule -ErrorAction SilentlyContinue}
 Close-CafeDurableHolderInputs $bundle
 Close-CafeDurableHolderInputs $selfBundle
}
