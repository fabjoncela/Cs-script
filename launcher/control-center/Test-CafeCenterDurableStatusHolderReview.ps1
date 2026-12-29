#Requires -Version 5.1
# Hidden disposable source/UI fixture only; no owner path, native capture,
# actual candidate proof, installed state or actual holder admission.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$utf=[Text.UTF8Encoding]::new($false,$true)
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderInputsReview.ps1')
$diag=Import-Module (Join-Path $PSScriptRoot 'CafeCenterDurableStatusDiagnosticsReview.psm1') -Force -PassThru
function Check([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function Refuse([scriptblock]$Body,[string]$Message=''){ $refused=$false;try{$null=& $Body}catch{$refused=(-not $Message -or $_.Exception.Message -ceq $Message)};if(-not $refused){throw 'Expected a closed fixture refusal.'} }
# Import only function definitions, never the output-generation or holder
# entry bodies. This is a fixture, not a production build proof.
function Read-FixtureFunctions([string]$Text){
 $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($Text,[ref]$tokens,[ref]$errors)
 if($errors.Count){throw 'Fixture source failed parse.'}
 return ($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]}|ForEach-Object {$_.Extent.Text}) -join ([string][char]10)
}
$generator=(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'New-CafeCenterDurableStatusHolder.ps1') -Raw)
. ([scriptblock]::Create((Read-FixtureFunctions $generator)))
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$scratch=Join-Path $temp ('CafeCenterDurableHolderSourceFixture-'+[guid]::NewGuid().ToString('N'))
$target=Join-Path $temp ('CafeCenterDurableHolderBuild-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($scratch)
$view=$null;$dv=$null;$fallback=$null
try{
 $hostDir=Join-Path $scratch 'host';$companionDir=Join-Path $scratch 'companion';$trustDir=Join-Path $scratch 'trust'
 foreach($p in @($hostDir,$companionDir,$trustDir)){$null=[IO.Directory]::CreateDirectory($p)}
 $assets=[ordered]@{'CafeControlCenterDurableInstalledProof.exe'=$utf.GetBytes(('INERT-HOST-FIXTURE-'*12));
  'durable-installed.review.json'=$utf.GetBytes('{}');'durable-host-proof.jsonl'=$utf.GetBytes('not-an-attestation')}
 Add-Type -AssemblyName System.IO.Compression
 $zipPath=Join-Path $scratch 'numeric.zip';$holderZip=[IO.FileStream]::new($zipPath,'CreateNew','ReadWrite','None')
 try{
  $zip=[IO.Compression.ZipArchive]::new($holderZip,[IO.Compression.ZipArchiveMode]::Create,$true)
  try{
   foreach($name in $assets.Keys){
    $bytes=$assets[$name];[IO.File]::WriteAllBytes((Join-Path $hostDir $name),$bytes)
    $entry=$zip.CreateEntry($name);$entry.ExternalAttributes=0;$stream=$entry.Open()
    try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
   }
  }finally{$zip.Dispose()}
 }finally{$holderZip.Dispose()}
 $zipBytes=[IO.File]::ReadAllBytes($zipPath)
 $plan=[ordered]@{schema=1;capability='DurableInstalledStatusHolderInputReviewV1';sourceSha=('a'*40);
  runId=123L;artifactId=456L;archiveBytes=$zipBytes.Length;archiveSha256=(Get-CafeDurableHolderSha $zipBytes);files=@(
   foreach($name in $assets.Keys){[ordered]@{name=$name;bytes=$assets[$name].Length;sha256=(Get-CafeDurableHolderSha $assets[$name])}}
  )}
 $planText=ConvertTo-Json -InputObject $plan -Depth 8 -Compress;$planSha=Get-CafeDurableHolderSha ($utf.GetBytes($planText))
 $parsed=ConvertFrom-CafeDurableHolderPlanReview $planText $planSha
 Check ($parsed.files.Count -eq 3 -and $parsed.sourceSha -ceq ('a'*40)) 'Closed plan parse differs.'
 Refuse {ConvertFrom-CafeDurableHolderPlanReview ($planText+' ') $planSha} 'Exact independently reviewed holder-input plan required.'
 foreach($bad in @(
   $planText.Replace('"runId":123','"runId":"123"'),
   $planText.Replace('"schema":1','"schema":1,"schema":1'),
   $planText.Replace('CafeControlCenterDurableInstalledProof.exe','../unexpected.exe'),
   $planText.Replace(('a'*40),('0'*40)),
   $planText.Replace('"archiveBytes":'+$zipBytes.Length,'"archiveBytes":0')
  )){
   Refuse {ConvertFrom-CafeDurableHolderPlanReview $bad (Get-CafeDurableHolderSha ($utf.GetBytes($bad)))}
 }
 $f=[IO.FileStream]::new($zipPath,'Open','Read','Read')
 try{Assert-CafeDurableHolderArchiveReview $parsed $f}
 finally{$f.Dispose()}
 $badPlan=ConvertFrom-Json $planText;$badPlan.files[1].sha256='b'*64
 $f=[IO.FileStream]::new($zipPath,'Open','Read','Read')
 try{Refuse {Assert-CafeDurableHolderArchiveReview $badPlan $f} 'Exact durable archive member differs.'}
 finally{$f.Dispose()}
 # Even a structurally coherent fake plan/archive cannot generate an output:
 # real companion and gh/root proofs are missing. No verifier executes.
 $planPath=Join-Path $scratch 'approved-input.json';[IO.File]::WriteAllText($planPath,$planText,$utf)
 $refused=$false
 try{& (Join-Path $PSScriptRoot 'New-CafeCenterDurableStatusHolder.ps1') -ApprovedPlanPath $planPath -ExpectedApprovedPlanSha256 $planSha -HostArchivePath $zipPath -HostDirectory $hostDir -CompanionDirectory $companionDir -TrustDirectory $trustDir -OutputDirectory $target}catch{$refused=$true}
 Check ($refused -and -not [IO.Directory]::Exists($target)) 'Unattested fixture created holder output.'

 $manifest='{"schema":1,"capability":"DurableInstalledActiveSelectionProofOnlyV1","operationAuthority":"None","controlsEnabled":false,"repository":"fabjoncela/Cs-script","controller":{"version":"2026.12.26.6","sourceSha":"555e0cb0227683f16892f19279eb5c94f964e2f0","exeSha256":"93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894","proofSha256":"2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1"},"selectedCompanion":{"version":"2026.12.28.3","sourceSha":"70cb16f564936c81d009321f788422ed452706c2","tagObjectSha":"70cb16f564936c81d009321f788422ed452706c2","runId":52342283406,"artifactId":18068249691,"archiveBytes":35781,"archiveSha256":"3bb54b4c9f1fb4cfeb2ab3366f43889658cd359c41584c147b16ccffcfe0177d","companionBytes":113793,"companionSha256":"2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20","proofBytes":11804,"proofSha256":"11ed1fd3402f014a08663b54b968d647dccf2a8269b12d0ae60d1704dcda8024"},"verifierSha256":"0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab","trustedRootSha256":"5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940","runtimeProofPolicy":"ExactAuthenticatedActiveSelectionAtCapture","hostClosureSha256":"'+('c'*64)+'"}'
 $m=Assert-CafeDurableHolderManifestReview $manifest
 Check ($m.controller.version -ceq '2026.12.26.6' -and $m.selectedCompanion.version -ceq '2026.12.28.3') 'Manifest lineage differs.'
 foreach($bad in @($manifest.Replace('"controlsEnabled":false','"controlsEnabled":true'),
     $manifest.Replace('2026.12.26.6','2026.12.26.7'),$manifest.Replace('2026.12.28.3','2026.12.28.4'),
     $manifest.Replace('ExactAuthenticatedActiveSelectionAtCapture','LatestRuntime'),$manifest.Replace('"schema":1','"schema":1,"runtimeVersion":"2026.12.28.5"'))){
  Refuse {Assert-CafeDurableHolderManifestReview $bad}
 }
 $template=Read-CafeDurableHolderSource (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolder.Template.ps1')
 $inputs=Read-CafeDurableHolderSource (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderInputsReview.ps1')
 $diagnostics=Read-CafeDurableHolderSource (Join-Path $PSScriptRoot 'CafeCenterDurableStatusDiagnosticsReview.psm1')
 $fence=Read-CafeDurableHolderSource (Join-Path $PSScriptRoot 'native/InstalledSelectionPathFence.cs')
 $generated=New-CafeDurableHolderSourceReview $template $planText $planSha $inputs $diagnostics $fence
 $again=New-CafeDurableHolderSourceReview $template $planText $planSha $inputs $diagnostics $fence
 Check ((Get-CafeDurableHolderSha $generated) -ceq (Get-CafeDurableHolderSha $again)) 'Deterministic holder source differs.'
 $text=$utf.GetString($generated)
 Check ($text.Contains([Convert]::ToBase64String($utf.GetBytes($diagnostics))) -and
        $text.Contains([Convert]::ToBase64String($utf.GetBytes($inputs))) -and $text.Contains('--verify-durable-installed-selection') -and
        $text.Contains('cafe-control-center-durable-status-holder-build.yml') -and $text.Contains('75000')) 'Exact holder source escaped scope.'
 Refuse {New-CafeDurableHolderSourceReview ($template+$template) $planText $planSha $inputs $diagnostics $fence}
 # The generator's fake plan fixture exists only in memory, never written
 # as an installable output. A normal entry with no independent admission
 # must refuse before any host/companion proof access.
 Refuse {& ([scriptblock]::Create($text))} 'Separate independently admitted durable holder required.'

 # Reproduce the actual historical status-only companion source bytes in
 # disposable fixture scratch; this is not independent artifact attestation.
 $actualDir=Join-Path $scratch 'exact-companion-source'
 $result=& (Join-Path $PSScriptRoot 'New-CafeControlCenterStatusOnlyCandidate.ps1') -OutputDirectory $actualDir
 $companionPath=Join-Path $actualDir 'CafeControlCenter.ps1'
 Check ($result.Status -ceq 'NeedsGitHubAttestationStatusOnly' -and $result.SHA256 -ceq '2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20' -and
        (Get-CafeDurableHolderSha ([IO.File]::ReadAllBytes($companionPath))) -ceq $result.SHA256) 'Historical component bytes changed.'
 . ([scriptblock]::Create($utf.GetString([IO.File]::ReadAllBytes($companionPath)))) -NoShow
 . ([scriptblock]::Create((Read-FixtureFunctions $text)))
 $controller='2026.12.26.6'
 $state=@{History=(New-CafeCenterDurableStatusHistoryReview $controller);Rows=@();Process=$null;RetryBlocked=$false;Admitted=$false}
 $state.Rows=@(New-CafeDurableHolderRows (Get-CafeCenterDurableStatusDisplayReview $state.History ([DateTime]::UtcNow.Ticks)))
 $view=New-CafeDurableHolderView $state
 $view.Form.CreateControl();$view.Form.PerformLayout()
 Check ($view.Cards.Count -eq 4 -and $view.Activity.Text -ceq 'Diagnostics' -and $view.Buttons.Count -eq 0 -and $view.Model.Actions.Count -eq 0 -and @($state.Rows|Where-Object Version -cne 'Unknown').Count -eq 0) 'Actual source-only form state differs.'
 Start-CafeDurableHolderCapture $state $view @{}
 Check (-not $state.Process -and -not $state.RetryBlocked) 'Unadmitted fixture reached native start.'
 function SuccessLine([string]$Version,[long]$Ticks){
  '{"schema":1,"status":"DurableInstalledActiveSelectionProofOnlyV1","runtime":"'+$Version+'","agent":"'+$Version+'","controller":"2026.12.26.6","nativeStatus":"Unknown","observedUtcTicks":'+$Ticks+'}'+[char]13+[char]10
 }
 $now=[DateTime]::UtcNow.Ticks
 Add-CafeDurableHolderCapture $state $view (SuccessLine '2026.12.28.4' $now) $false 0 $now 123
 Check ($view.Header.Text -ceq 'Installed versions verified; live health Unknown' -and $view.Cards['cafe'].Details.Text -match '2026\.12\.28\.4' -and $view.Cards['starter'].Details.Text -match 'Version / build: Unknown') 'Actual form did not show verified installed-only fixture.'
 $later=$now+1L
 $failure='{"schema":1,"status":"DurableInstalledStatusUnavailable","reason":"ActivityBusy"}'+[char]13+[char]10
 Add-CafeDurableHolderCapture $state $view $failure $false 71 $later 2500
 Check ($view.Header.Text -ceq 'Last verified (stale); live health Unknown' -and $view.Cards['cafe'].Details.Text -match '2026\.12\.28\.4' -and $view.Notice.Text -match 'Existing local activity fence busy') 'Failure did not preserve actual last verified version and diagnostic.'
 $latest=$later+1L
 Add-CafeDurableHolderCapture $state $view (SuccessLine '2026.12.28.5' $latest) $false 0 $latest 200
 Check ($view.Cards['cafe'].Details.Text -match '2026\.12\.28\.5' -and $view.Cards['agent'].Details.Text -match '2026\.12\.28\.5' -and $view.Cards['controller'].Details.Text -match '2026\.12\.26\.6') 'New runtime fixture did not refresh actual cards.'
 Add-CafeDurableHolderEvent $state $view Stale ($latest+[TimeSpan]::FromSeconds(16).Ticks)
 Add-CafeDurableHolderCapture $state $view 'RAW-PRIVATE-SECRET' $false 71 ($latest+[TimeSpan]::FromSeconds(16).Ticks)
 Check ($view.Header.Text -ceq 'Last verified (stale); live health Unknown' -and $view.Cards['cafe'].Details.Text -match '2026\.12\.28\.5' -and $view.Notice.Text -notmatch 'RAW-PRIVATE') 'Stale actual form overclaimed or leaked.'
 $dv=New-CafeDurableHolderDiagnosticsView $state
 $dv.Form.CreateControl();$dv.Form.PerformLayout()
 Check ($dv.TextBox.ReadOnly -and $dv.TextBox.Text -match 'ActivityBusy.*2500 ms' -and $dv.TextBox.Text -notmatch 'RAW-PRIVATE|SECRET' -and $view.Buttons.Count -eq 0 -and $view.Model.Actions.Count -eq 0) 'Actual read-only diagnostic view differs.'
 $fallback=New-CafeDurableHolderUnavailableView
 $fallback.Form.CreateControl();$fallback.Form.PerformLayout()
 Check ($fallback.TextBox.ReadOnly -and $fallback.TextBox.Text -match 'BundleChanged' -and
        $fallback.TextBox.Text -match 'Managed Cafe: Unknown' -and $fallback.TextBox.Text -match 'Home Starter: Unknown' -and
        $fallback.TextBox.Text -notmatch 'RAW-PRIVATE|SECRET') 'Fixed self-admitted dependency refusal view differs.'
 'PASS: closed holder generation, inert archive/proof refusal, unchanged exact companion source, actual hidden dynamic status and redacted diagnostics; no native capture or installation.'
}finally{
 if($fallback){$fallback.Form.Dispose()};if($dv){$dv.Form.Dispose()};if($view){$view.Form.Dispose()}
 Remove-Module $diag -ErrorAction SilentlyContinue
 # Cleanup only these explicit unique disposable roots; never normal slots.
 foreach($p in @($scratch,$target)){
  if([IO.Directory]::Exists($p)){
   $r=(Resolve-Path -LiteralPath $p -ErrorAction Stop).ProviderPath
   if($r -cne $p -or [IO.Path]::GetDirectoryName($r) -ine $temp -or
      [IO.Path]::GetFileName($r) -cnotmatch '\ACafeCenterDurableHolder(?:SourceFixture|Build)-[a-f0-9]{32}\z' -or
      ([IO.File]::GetAttributes($r) -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected fixture cleanup path.'}
   Remove-Item -LiteralPath $r -Recurse -Force
  }
 }
}
