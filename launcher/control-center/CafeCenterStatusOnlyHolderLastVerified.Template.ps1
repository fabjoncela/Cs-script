#Requires -Version 5.1
[CmdletBinding()]
param([switch]$VerifyBundleOnly,[string]$VerifiedHolderEntryPath,[string]$VerifiedHolderDigest)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# External independently attested entrypoint required. This holder never
# writes a selection, shortcut, pairing, installed state or permission.
$script:HolderPins=[ordered]@{
 'CafeControlCenter.ps1'=@(113793,'2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20')
 'control-center-proof.jsonl'=@(11804,'11ed1fd3402f014a08663b54b968d647dccf2a8269b12d0ae60d1704dcda8024')
 'CafeControlCenterInstalledProof.exe'=@(650240,'530be8c41f9ffa073b2deb0d404bb86479675f6187d7ded3ecc9a44e30bd2e8e')
 'installed-proof-manifest.json'=@(1898,'a3db4050f980811b16382d58ffd46da49d2e446efc510d9a614e44a652d39059')
 'approved-plan.json'=@(1699,'0909ded9302b1f51140fd9f768afee9e34f2de3be6af9d01bcf9bdf589f6d8fd')
 'installed-proof-host-proof.jsonl'=@(11845,'60c550464cba0ddef2a8025d6859b98ad47a07c148d187146048be0e86c6515e')
}
$script:HolderNativeFenceSource=[Text.UTF8Encoding]::new($false,$true).GetString([Convert]::FromBase64String('__FENCE_B64__'))
function Get-CafeHolderDigest([IO.FileStream]$File){
 $File.Position=0;$sha=[Security.Cryptography.SHA256]::Create()
 try{[BitConverter]::ToString($sha.ComputeHash($File)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose();$File.Position=0}
}
function Open-CafeHolderExact([string]$Path,$Pin,$Fence){
 $f=[IO.FileStream]::new($Path,'Open','Read','Read')
 try{if(-not $Fence.ExactFile($f,$Path) -or $f.Length -ne $Pin[0] -or (Get-CafeHolderDigest $f) -cne $Pin[1]){throw 'Exact holder input differs.'};return ,$f}catch{$f.Dispose();throw}
}
function Read-CafeHolderBytes([IO.FileStream]$File){
 $File.Position=0;$bytes=[byte[]]::new([int]$File.Length)
 for($n=0;$n -lt $bytes.Length;$n+=$got){$got=$File.Read($bytes,$n,$bytes.Length-$n);if($got -lt 1){throw 'Truncated holder input.'}}
 $File.Position=0;return ,$bytes
}
function Assert-CafeHolderHeld($Bundle){
 foreach($item in @(@{Fence=$Bundle.Fence;Files=$Bundle.Files;Pins=$script:HolderPins},@{Fence=$Bundle.TrustFence;Files=$Bundle.Trust;Pins=$Bundle.TrustPins})){
  if(-not $item.Fence.Matches()){throw 'Holder pathname changed.'}
  foreach($name in $item.Pins.Keys){
   $f=$item.Files[$name];$pin=$item.Pins[$name]
   if(-not $item.Fence.ExactFile($f,$f.Name) -or $f.Length -ne $pin[0] -or (Get-CafeHolderDigest $f) -cne $pin[1]){throw 'Holder input changed.'}
  }
 }
}
function Verify-CafeHolderSubject($Bundle,[string]$Asset,[string]$Proof,[string]$Workflow,[string]$Ref,[string]$Source){
 $gh=$Bundle.Trust['gh.exe'].Name;$root=$Bundle.Trust['trusted-root.jsonl'].Name
 & $gh attestation verify $Bundle.Files[$Asset].Name --bundle $Bundle.Files[$Proof].Name --custom-trusted-root $root --repo 'fabjoncela/Cs-script' --signer-workflow ('fabjoncela/Cs-script/'+$Workflow) --signer-digest $Source --source-ref $Ref --source-digest $Source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com | Out-Null
 if($LASTEXITCODE){throw 'Independent holder policy verification failed.'}
}
function Close-CafeHolderBundle($Bundle){
 if($Bundle){foreach($f in $Bundle.Files.Values){$f.Dispose()};foreach($f in $Bundle.Trust.Values){$f.Dispose()};if($Bundle.TrustFence){$Bundle.TrustFence.Dispose()};if($Bundle.Fence){$Bundle.Fence.Dispose()}}
}
function Open-CafeHolderBundle([string]$Directory,[string]$Trust){
 $bundle=@{Fence=$null;TrustFence=$null;Files=@{};Trust=@{};TrustPins=@{
 'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab')
 'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}}
 try{
  if('CafeLauncher.CenterNative.InstalledSelectionPathFence' -as [type]){throw 'Unexpected existing fence type.'}
  Add-Type -TypeDefinition $script:HolderNativeFenceSource
  $bundle.Fence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($Directory)
  $bundle.TrustFence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($Trust)
  $names=@(Get-ChildItem -LiteralPath $Directory -Force|ForEach-Object Name)
  if($names.Count -ne 7 -or @($names|Where-Object {$_ -cin @($script:HolderPins.Keys)+@('CafeControlCenterStatusOnlyHolder.ps1')}).Count -ne 7){throw 'Holder bundle inventory differs.'}
  foreach($name in $script:HolderPins.Keys){$bundle.Files[$name]=Open-CafeHolderExact (Join-Path $Directory $name) $script:HolderPins[$name] $bundle.Fence}
  foreach($name in $bundle.TrustPins.Keys){$bundle.Trust[$name]=Open-CafeHolderExact (Join-Path $Trust $name) $bundle.TrustPins[$name] $bundle.TrustFence}
  $sig=Get-AuthenticodeSignature -LiteralPath $bundle.Trust['gh.exe'].Name
  if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature rejected.'}
  Verify-CafeHolderSubject $bundle 'CafeControlCenter.ps1' 'control-center-proof.jsonl' '.github/workflows/cafe-managed-github-release.yml' 'refs/tags/cafe-github-home-v2026.12.28.3' '70cb16f564936c81d009321f788422ed452706c2'
  foreach($name in 'CafeControlCenterInstalledProof.exe','installed-proof-manifest.json','approved-plan.json'){
   Verify-CafeHolderSubject $bundle $name 'installed-proof-host-proof.jsonl' '.github/workflows/cafe-control-center-installed-proof-build.yml' 'refs/heads/main' 'ea260cffa19eb941e955d941ac7b31de20de76db'
  }
  $utf=[Text.UTF8Encoding]::new($false,$true)
  $manifest=$utf.GetString((Read-CafeHolderBytes $bundle.Files['installed-proof-manifest.json']))|ConvertFrom-Json
  $plan=$utf.GetString((Read-CafeHolderBytes $bundle.Files['approved-plan.json']))|ConvertFrom-Json
  if($manifest.capability -cne 'InstalledStatusOnlySelectionV1' -or $manifest.operationAuthority -cne 'None' -or $manifest.controlsEnabled -isnot [bool] -or $manifest.controlsEnabled -or
     $manifest.runtimeVersion -cne '2026.12.28.2' -or $manifest.controllerVersion -cne '2026.12.26.6' -or $plan.capability -cne $manifest.capability -or
     $plan.selectedCompanion.companionSha256 -cne $script:HolderPins['CafeControlCenter.ps1'][1] -or $manifest.selectedCompanion.companionSha256 -cne $plan.selectedCompanion.companionSha256){throw 'Holder policy scope rejected.'}
  Assert-CafeHolderHeld $bundle;return $bundle
 }catch{Close-CafeHolderBundle $bundle;throw}
}
function ConvertFrom-CafeHolderReceipt([string]$Text,[bool]$ErrorPresent,[int]$ExitCode,[long]$Now){
 if($ErrorPresent -or $ExitCode -ne 0 -or $Text.Length -gt 256 -or $Text -cnotmatch '\A\{"schema":1,"status":"InstalledStatusOnlySelectionV1","runtime":"2026\.12\.28\.2","agent":"2026\.12\.28\.2","controller":"2026\.12\.26\.6","nativeStatus":"(?:Unknown|HomeRuntimeVerified)","observedUtcTicks":(?<ticks>[1-9][0-9]{17})\}\r\n\z'){return}
 $ticks=[long]0
 if(-not [long]::TryParse($Matches.ticks,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$ticks) -or $ticks -gt $Now -or $Now-$ticks -gt [TimeSpan]::FromSeconds(15).Ticks){return}
 return $ticks
}
function Format-CafeHolderObservedUtc([long]$Ticks){
 if($Ticks -le 0){return 'Not observed'}
 [DateTime]::new($Ticks,[DateTimeKind]::Utc).ToString("yyyy-MM-dd HH:mm:ss 'UTC'",[Globalization.CultureInfo]::InvariantCulture)
}
function New-CafeHolderRows([long]$Ticks=0,[bool]$Fresh=$false){
 foreach($item in @(@('cafe','Managed Cafe','2026.12.28.2'),@('agent','Home Agent','2026.12.28.2'),@('controller','Home Controller','2026.12.26.6'),@('starter','Home Starter','Unknown'))){
  $known=$Ticks -gt 0 -and $item[0] -cne 'starter'
  $health=if($known){if($Fresh){'Installed version verified; live health Unknown'}else{'Last verified (stale); live health Unknown'}}else{'Unknown'}
  if($known){$health+=' | '+(Format-CafeHolderObservedUtc $Ticks)}
  [pscustomobject]@{Id=$item[0];Component=$item[1];Version=if($known){$item[2]}else{'Unknown'};Health=$health;Running='Unknown';Startup='Unknown';Update='Not checked';VersionState=if($known){if($Fresh){'VerifiedRuntime'}else{'HistoricalVerified'}}else{'Unavailable'};ReasonCode=if($known){if($Fresh){'InstalledStatusOnlySelectionVerified'}else{'InstalledStatusLastVerifiedStale'}}else{'InstalledStatusUnknown'};CheckedUtc=if($known){[DateTime]::new($Ticks,[DateTimeKind]::Utc).ToString('o')}else{$null}}
 }
}
# Closed redacted outcomes only. Never present raw native stdout/stderr or
# exception text. Accepted proof history is in this window's memory only;
# no persistence, operational authority, live readiness or automatic retries.
function Set-CafeHolderOutcome($State,$View,[ValidateSet('NotChecked','Checking','Verified','Stale','StartUnavailable','BundleChanged','Timeout','OutputTooLong','NativeError','NativeNonzero','InvalidReceipt','TransportUnavailable')][string]$Outcome,[long]$AcceptedTicks=0){
 if($Outcome -ceq 'Verified'){
  if($AcceptedTicks -le 0){throw 'Exact accepted receipt timestamp required.'}
  $State.LastTicks=$AcceptedTicks;$State.Fresh=$true
 }else{$State.Fresh=$false}
 $State.Outcome=$Outcome
 $State.Rows=@(New-CafeHolderRows $State.LastTicks $State.Fresh)
 $label=switch -CaseSensitive ($Outcome){
  'NotChecked'{'Not checked'}
  'Checking'{'Checking'}
  'Verified'{'Verified'}
  'Stale'{'Freshness expired'}
  'StartUnavailable'{'Native start unavailable'}
  'BundleChanged'{'Verified input changed'}
  'Timeout'{'Native proof timed out'}
  'OutputTooLong'{'Native output outside bounds'}
  'NativeError'{'Native proof reported error'}
  'NativeNonzero'{'Native proof did not complete successfully'}
  'InvalidReceipt'{'Native receipt rejected'}
  'TransportUnavailable'{'Native proof transport unavailable'}
 }
 $View.Header.Text=if($Outcome -ceq 'Verified'){'Installed versions verified; live health Unknown'}elseif($Outcome -ceq 'Checking'){'Checking installed version proof...'}elseif($State.LastTicks -gt 0){'Last verified (stale); live health Unknown'}elseif($Outcome -ceq 'NotChecked'){'Installed versions not checked; live health Unknown'}else{'Installed version proof unavailable'}
 $last=if($State.LastTicks -gt 0){'; last accepted proof '+(Format-CafeHolderObservedUtc $State.LastTicks)}else{'; no accepted proof this session'}
 $View.Notice.Text='Status-only Center | '+$label+$last+'. No live health or operational controls.'
 & $View.Model.Reload
}
function Stop-CafeHolderCapture($State){
 if($State.Process){
  try{if(-not $State.Process.HasExited){$State.RetryBlocked=$true}}catch{$State.RetryBlocked=$true}
  # No forced termination or retry. Native host owns its child lifetime.
  try{$State.Process.StandardOutput.Dispose();$State.Process.StandardError.Dispose()}catch{}
  $State.Process.Dispose();$State.Process=$null
 }
}
function Start-CafeHolderCapture($State,$View,$Bundle){
 if($State.Process -or $State.RetryBlocked){return}
 Set-CafeHolderOutcome $State $View Checking
 $View.Refresh.Enabled=$false;$outcome='BundleChanged'
 try{
  Assert-CafeHolderHeld $Bundle
  $outcome='StartUnavailable'
  $info=[Diagnostics.ProcessStartInfo]::new($Bundle.Files['CafeControlCenterInstalledProof.exe'].Name,'--verify-installed-status-only-selection')
  $info.WorkingDirectory=[IO.Path]::GetDirectoryName($info.FileName);$info.UseShellExecute=$false;$info.CreateNoWindow=$true
  $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
  $info.StandardOutputEncoding=[Text.UTF8Encoding]::new($false,$true);$info.StandardErrorEncoding=[Text.UTF8Encoding]::new($false,$true)
  $State.Clock=[Diagnostics.Stopwatch]::StartNew();$State.RetryBlocked=$true;$State.Process=[Diagnostics.Process]::Start($info)
  if(-not $State.Process){throw 'Native proof did not start.'};$State.RetryBlocked=$false
  $outcome='TransportUnavailable'
  $State.Buffer=[char[]]::new(257);$State.Count=0;$State.Eof=$false;$State.Error=[char[]]::new(1)
  $State.Read=$State.Process.StandardOutput.ReadAsync($State.Buffer,0,$State.Buffer.Length)
  $State.ErrorRead=$State.Process.StandardError.ReadAsync($State.Error,0,1)
 }catch{Stop-CafeHolderCapture $State;Set-CafeHolderOutcome $State $View $outcome;$View.Refresh.Enabled= -not $State.RetryBlocked}
}
function Update-CafeHolderCapture($State,$View,$Bundle){
 if(-not $State.Process){
  if($State.Fresh -and ($State.LastTicks -le 0 -or [DateTime]::UtcNow.Ticks -lt $State.LastTicks -or [DateTime]::UtcNow.Ticks-$State.LastTicks -gt [TimeSpan]::FromSeconds(15).Ticks)){Set-CafeHolderOutcome $State $View Stale}
  return
 }
 $done=$false;$ticks=0L;$outcome='TransportUnavailable'
 try{
  if($State.Clock.ElapsedMilliseconds -ge 20000){$outcome='Timeout';throw 'Native proof timed out.'}
  if(-not $State.Eof -and $State.Read.IsCompleted){
   $n=$State.Read.GetAwaiter().GetResult()
   if($n -eq 0){$State.Eof=$true}else{
    $State.Count+=$n;if($State.Count -gt 256){$outcome='OutputTooLong';throw 'Native proof output too long.'}
    $State.Read=$State.Process.StandardOutput.ReadAsync($State.Buffer,$State.Count,$State.Buffer.Length-$State.Count)
   }
  }
  if($State.ErrorRead.IsCompleted -and $State.ErrorRead.GetAwaiter().GetResult() -ne 0){$outcome='NativeError';throw 'Native proof emitted error text.'}
  if($State.Eof -and $State.Process.HasExited -and $State.ErrorRead.IsCompleted){
   $outcome='BundleChanged';Assert-CafeHolderHeld $Bundle
   $outcome=if($State.Process.ExitCode -ne 0){'NativeNonzero'}else{'InvalidReceipt'}
   $value=ConvertFrom-CafeHolderReceipt ([string]::new($State.Buffer,0,$State.Count)) $false $State.Process.ExitCode ([DateTime]::UtcNow.Ticks)
   if($value){$ticks=$value;$outcome='Verified'};$done=$true
  }
 }catch{$done=$true}
 if($done){
  Stop-CafeHolderCapture $State;Set-CafeHolderOutcome $State $View $outcome $ticks
  $View.Refresh.Enabled= -not $State.RetryBlocked
 }
}
# Fixed normal holder entry; genuine fixture verifies artifacts and actual form
# but never launches the native host or reads installed owner selections.
$directory=$null
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
$trust=Join-Path $local 'CafeLauncher\GitHubTrust\Home'
if($VerifyBundleOnly){
 if($VerifiedHolderEntryPath -or $VerifiedHolderDigest){throw 'Fixture cannot accept normal holder coordinates.'}
 $directory=[IO.Path]::GetFullPath($PSScriptRoot)
 $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
 if([IO.Path]::GetDirectoryName($directory) -ine $temp -or [IO.Path]::GetFileName($directory) -cnotmatch '\ACafeCenterStatusOnlyHolderFixture-[a-f0-9]{32}\z'){throw 'Fixed disposable fixture directory required.'}
}else{
 if($VerifiedHolderDigest -cnotmatch '\A[a-f0-9]{64}\z' -or -not $VerifiedHolderEntryPath -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){throw 'Independently admitted fixed holder entry required.'}
 $expected=Join-Path $local ('CafeLauncher\ControlCenter\StatusOnlyHolder\'+$VerifiedHolderDigest+'\CafeControlCenterStatusOnlyHolder.ps1')
 if($VerifiedHolderEntryPath -ine $expected -or [IO.Path]::GetFullPath($VerifiedHolderEntryPath) -ine $VerifiedHolderEntryPath -or (Get-FileHash -LiteralPath $VerifiedHolderEntryPath).Hash.ToLowerInvariant() -cne $VerifiedHolderDigest){throw 'Independently admitted fixed holder entry required.'}
 $directory=[IO.Path]::GetDirectoryName($expected)
}
$bundle=$null;$view=$null;$timer=$null;$state=@{Rows=@(New-CafeHolderRows);LastTicks=0L;Fresh=$false;Outcome='NotChecked';Process=$null;RetryBlocked=$false}
try{
 $bundle=Open-CafeHolderBundle $directory $trust
 $utf=[Text.UTF8Encoding]::new($false,$true)
 . ([scriptblock]::Create($utf.GetString((Read-CafeHolderBytes $bundle.Files['CafeControlCenter.ps1'])))) -NoShow
 $inventory={@($state.Rows)}.GetNewClosure()
 $view=New-CafeCenterForm -Inventory $inventory
 if($view.Model.Actions.Count -ne 0 -or $view.Buttons.Count -ne 0){throw 'Unexpected operational holder control.'}
 $view.Form.Text='Cafe Control Center (verified installed status only)';Set-CafeHolderOutcome $state $view NotChecked
 if($VerifyBundleOnly){
  $view.Form.CreateControl();$view.Form.PerformLayout()
  if($view.Cards.Count -ne 4 -or @($state.Rows|Where-Object Version -cne 'Unknown').Count){throw 'Disposable status-only form did not remain Unknown.'}
  # Structural timestamps are UI fixture data only; no host or installed
  # state is observed. Exercise actual form stale/rejected transitions.
  $t=[DateTime]::UtcNow.AddSeconds(-16).Ticks
  Set-CafeHolderOutcome $state $view Verified $t
  Update-CafeHolderCapture $state $view $bundle
  if($state.Fresh -or $state.LastTicks -ne $t -or $view.Header.Text -cne 'Last verified (stale); live health Unknown' -or $view.Cards['cafe'].Details.Text -notmatch '2026\.12\.28\.2' -or $view.Cards['cafe'].Health.Text -notmatch 'Last verified \(stale\)' -or $view.Cards['starter'].Details.Text -notmatch 'Version / build: Unknown'){throw 'Disposable actual stale transition differs.'}
  Set-CafeHolderOutcome $state $view Checking
  Set-CafeHolderOutcome $state $view InvalidReceipt
  if($state.Fresh -or $state.LastTicks -ne $t -or $view.Notice.Text -notmatch 'Native receipt rejected' -or $view.Buttons.Count -or $view.Model.Actions.Count){throw 'Disposable invalid refresh history differs.'}
  'VerifiedBundleLastVerifiedFixtureOnly';return
 }
 $timer=[Windows.Forms.Timer]::new();$timer.Interval=100
 $start=Get-Command Start-CafeHolderCapture -CommandType Function;$update=Get-Command Update-CafeHolderCapture -CommandType Function
 $view.Refresh.Add_Click({& $start $state $view $bundle}.GetNewClosure())
 $timer.Add_Tick({& $update $state $view $bundle}.GetNewClosure())
 $view.Form.Add_Shown({$timer.Start();& $start $state $view $bundle}.GetNewClosure())
 try{[void]$view.Form.ShowDialog()}finally{$timer.Stop()}
}finally{
 Stop-CafeHolderCapture $state
 if($timer){$timer.Dispose()}
 if($view){$view.Form.Dispose()}
 Close-CafeHolderBundle $bundle
}
