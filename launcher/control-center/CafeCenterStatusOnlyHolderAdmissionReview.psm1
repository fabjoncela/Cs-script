#Requires -Version 5.1
# Exact current reviewed holder staging/rollback. No canonical Switch or
# native host invocation, registration, pairing, task or Agent operation.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Install=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
. (Join-Path $PSScriptRoot 'CafeCenterStatusOnlyHolderEntryReview.ps1')
$script:Utf=[Text.UTF8Encoding]::new($false,$true)
$script:HolderDigest='534687a1711c6c6c5c42b709f03d1b377e3c00bc771181746cf92543d0205875'
$script:Pins=[ordered]@{
 'CafeControlCenterStatusOnlyHolder.ps1'=@(26301,$script:HolderDigest)
 'holder-proof.jsonl'=@(11682,'ebed148fd08b7365f1646e1b949730e266659668012d8dd219f180c4643287f8')
 'CafeControlCenter.ps1'=@(113793,'2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20')
 'control-center-proof.jsonl'=@(11804,'11ed1fd3402f014a08663b54b968d647dccf2a8269b12d0ae60d1704dcda8024')
 'CafeControlCenterInstalledProof.exe'=@(650240,'530be8c41f9ffa073b2deb0d404bb86479675f6187d7ded3ecc9a44e30bd2e8e')
 'installed-proof-manifest.json'=@(1898,'a3db4050f980811b16382d58ffd46da49d2e446efc510d9a614e44a652d39059')
 'approved-plan.json'=@(1699,'0909ded9302b1f51140fd9f768afee9e34f2de3be6af9d01bcf9bdf589f6d8fd')
 'installed-proof-host-proof.jsonl'=@(11845,'60c550464cba0ddef2a8025d6859b98ad47a07c148d187146048be0e86c6515e')
}
function Get-HolderAdmissionSha([byte[]]$Bytes){$sha=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}}
function Read-HolderAdmissionHeld([IO.FileStream]$File,[int]$Limit){
 if($File.Length -lt 1 -or $File.Length -gt $Limit){throw 'Exact admission input length rejected.'}
 $File.Position=0;$bytes=[byte[]]::new([int]$File.Length)
 for($n=0;$n -lt $bytes.Length;$n+=$got){$got=$File.Read($bytes,$n,$bytes.Length-$n);if($got -lt 1){throw 'Truncated admission input.'}}
 $File.Position=0;return ,$bytes
}
function Initialize-HolderAdmissionNative {
 if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Windows PowerShell 5.1 admission required.'}
 if($script:Lease){return}
 if(('CafeLauncher.CenterNative.InstalledSelectionPathFence' -as [type]) -or ('CafeLauncher.CenterStandalone.ExactFileLease' -as [type])){throw 'Unexpected preloaded native admission type.'}
 $fenceCode=$script:Utf.GetString([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'native/InstalledSelectionPathFence.cs'))).Replace(([string][char]13+[char]10),[string][char]10)
 $leaseCode=$script:Utf.GetString([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'native/StandaloneRemovalCore.cs'))).Replace(([string][char]13+[char]10),[string][char]10)
 if((Get-HolderAdmissionSha $script:Utf.GetBytes($fenceCode)) -cne '04b391dc8eb819dbf66c01feafa92aafe02d0105e10ec080fa28dc34d1e57e19' -or
    (Get-HolderAdmissionSha $script:Utf.GetBytes($leaseCode)) -cne '29f386aa4dd90c8bcbf6bd6d4a04b890f05a2c9592cdb04576afefc6190edf27'){throw 'Exact native admission source differs.'}
 Add-Type -TypeDefinition $fenceCode
 $types=Add-Type -TypeDefinition $leaseCode -ReferencedAssemblies System.Security.dll -PassThru
 $script:Lease=@($types|Where-Object FullName -ceq 'CafeLauncher.CenterStandalone.ExactFileLease')
 if($script:Lease.Count -ne 1){throw 'Exact native link lease missing.'}
}
$script:Lease=$null
function Get-HolderAdmissionNativeIdentity([string]$Path,[string]$Digest){
 $flags=[Reflection.BindingFlags]'Static,NonPublic';$instance=[Reflection.BindingFlags]'Instance,NonPublic'
 $f=$script:Lease[0].GetMethod('ReadProof',$flags).Invoke($null,@($Path,$Digest,[int]65536))
 try{$script:Lease[0].GetProperty('Identity',$instance).GetValue($f,$null)}finally{$f.Dispose()}
}
function Remove-HolderAdmissionExactLink([string]$Path,[string]$Digest,[string]$Identity){
 $flags=[Reflection.BindingFlags]'Static,NonPublic';$instance=[Reflection.BindingFlags]'Instance,NonPublic'
 $f=$script:Lease[0].GetMethod('DeleteOriginalLink',$flags).Invoke($null,@($Path,$Identity,$Digest))
 try{if(-not [bool]$script:Lease[0].GetMethod('MarkHeldDelete',$instance).Invoke($f,@())){throw 'Exact separate shortcut deletion not confirmed.'}}finally{$f.Dispose()}
}
function Open-HolderAdmissionDirectoryGuard([string]$Path){
 # Attribute-only native directory leases deny rename/delete of ancestors
 # but permit this closed transaction to create its own new child files.
 $flags=[Reflection.BindingFlags]'Static,NonPublic';$instance=[Reflection.BindingFlags]'Instance,NonPublic'
 $method=$script:Lease[0].GetMethod('Directory',$flags);$identity=$script:Lease[0].GetProperty('Identity',$instance)
 $paths=@();for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){$paths+=@($p)};[Array]::Reverse($paths)
 $rows=[Collections.Generic.List[object]]::new()
 try{foreach($p in $paths){$f=$method.Invoke($null,@($p));$rows.Add(@{Path=$p;Held=$f;Identity=$identity.GetValue($f,$null)})};return ,$rows}catch{foreach($row in $rows){$row.Held.Dispose()};throw}
}
function Test-HolderAdmissionDirectoryGuard($Guard){
 $flags=[Reflection.BindingFlags]'Static,NonPublic';$instance=[Reflection.BindingFlags]'Instance,NonPublic'
 $method=$script:Lease[0].GetMethod('Directory',$flags);$identity=$script:Lease[0].GetProperty('Identity',$instance)
 try{foreach($row in $Guard){$f=$method.Invoke($null,@($row.Path));try{if($identity.GetValue($f,$null) -cne $row.Identity){return $false}}finally{$f.Dispose()}};return $true}catch{return $false}
}
function Close-HolderAdmissionDirectoryGuard($Guard){if($Guard){foreach($row in $Guard){$row.Held.Dispose()}}}
function Get-HolderAdmissionProofInputs([string]$HolderDirectory,[string]$CompanionDirectory,[string]$HostDirectory,[string]$TrustDirectory){
 Initialize-HolderAdmissionNative
 $files=@{};$paths=@{};$fences=[Collections.Generic.List[IDisposable]]::new();$trust=@{}
 try{
  foreach($spec in @(@($HolderDirectory,@('CafeControlCenterStatusOnlyHolder.ps1','holder-proof.jsonl')),@($CompanionDirectory,@('CafeControlCenter.ps1','control-center-proof.jsonl')),@($HostDirectory,@('CafeControlCenterInstalledProof.exe','installed-proof-manifest.json','approved-plan.json','installed-proof-host-proof.jsonl')))){
   $dir=[IO.Path]::GetFullPath($spec[0]);$fence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($dir);$fences.Add($fence)
   foreach($name in $spec[1]){
    $p=Join-Path $dir $name;$f=[IO.FileStream]::new($p,'Open','Read','Read');$files[$name]=$f;$paths[$name]=$p;$pin=$script:Pins[$name]
    if(-not $fence.ExactFile($f,$p) -or $f.Length -ne $pin[0] -or (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $f 4MB)) -cne $pin[1]){throw 'Exact holder admission asset differs.'}
   }
  }
  $tp=@{'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab');'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}
  $tf=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold([IO.Path]::GetFullPath($TrustDirectory));$fences.Add($tf)
  foreach($name in $tp.Keys){$p=Join-Path $TrustDirectory $name;$f=[IO.FileStream]::new($p,'Open','Read','Read');$trust[$name]=$f;if(-not $tf.ExactFile($f,$p) -or $f.Length -ne $tp[$name][0] -or (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $f 128MB)) -cne $tp[$name][1]){throw 'Independent trust differs.'}}
  $gh=$trust['gh.exe'].Name;$sig=Get-AuthenticodeSignature -LiteralPath $gh
  if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature rejected.'}
  foreach($item in @(
   @('CafeControlCenterStatusOnlyHolder.ps1','holder-proof.jsonl','cafe-control-center-installed-proof-build.yml','refs/heads/main','4e9eac292928bd2e5c479562b1f4bc85e3663e44'),
   @('CafeControlCenter.ps1','control-center-proof.jsonl','cafe-managed-github-release.yml','refs/tags/cafe-github-home-v2026.12.28.3','70cb16f564936c81d009321f788422ed452706c2'),
   @('CafeControlCenterInstalledProof.exe','installed-proof-host-proof.jsonl','cafe-control-center-installed-proof-build.yml','refs/heads/main','ea260cffa19eb941e955d941ac7b31de20de76db'),
   @('installed-proof-manifest.json','installed-proof-host-proof.jsonl','cafe-control-center-installed-proof-build.yml','refs/heads/main','ea260cffa19eb941e955d941ac7b31de20de76db'),
   @('approved-plan.json','installed-proof-host-proof.jsonl','cafe-control-center-installed-proof-build.yml','refs/heads/main','ea260cffa19eb941e955d941ac7b31de20de76db'))){
   & $gh attestation verify $paths[$item[0]] --bundle $paths[$item[1]] --custom-trusted-root $trust['trusted-root.jsonl'].Name --repo 'fabjoncela/Cs-script' --signer-workflow ('fabjoncela/Cs-script/.github/workflows/'+$item[2]) --signer-digest $item[4] --source-ref $item[3] --source-digest $item[4] --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com | Out-Null
   if($LASTEXITCODE){throw 'Exact independent admission subject rejected.'}
  }
  foreach($f in $fences){if(-not $f.Matches()){throw 'Admission path changed.'}}
  $bytes=[ordered]@{}
  foreach($name in $script:Pins.Keys){$b=Read-HolderAdmissionHeld $files[$name] 4MB;if((Get-HolderAdmissionSha $b) -cne $script:Pins[$name][1]){throw 'Admission asset changed.'};$bytes[$name]=$b}
  return $bytes
 }finally{foreach($f in $files.Values){$f.Dispose()};foreach($f in $trust.Values){$f.Dispose()};foreach($f in $fences){$f.Dispose()}}
}
function Write-HolderAdmissionNew([string]$Path,[byte[]]$Bytes){
 $f=[IO.FileStream]::new($Path,'CreateNew','Write','None')
 try{$f.Write($Bytes,0,$Bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
}
function Test-HolderAdmissionSlot([string]$Directory,$Bytes,[bool]$ProofOnly=$false){
 try{
  $names=@(if($ProofOnly){'holder-proof.jsonl'}else{$script:Pins.Keys|Where-Object {$_ -cne 'holder-proof.jsonl'}})
  if(@(Get-ChildItem -LiteralPath $Directory -Force).Count -ne $names.Count){return $false}
  $fence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($Directory)
  try{foreach($name in $names){$p=Join-Path $Directory $name;$f=[IO.FileStream]::new($p,'Open','Read','Read');try{if(-not $fence.ExactFile($f,$p) -or (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $f 4MB)) -cne $script:Pins[$name][1]){return $false}}finally{$f.Dispose()}};return $fence.Matches()}finally{$fence.Dispose()}
 }catch{return $false}
}
function Stage-HolderAdmissionSlot([string]$Parent,$Bytes,[bool]$ProofOnly=$false){
 & $script:Install {param($p) Assert-CenterInstallPath $p $true -AllowMissing} $Parent
 $null=[IO.Directory]::CreateDirectory($Parent)
 $fence=Open-HolderAdmissionDirectoryGuard $Parent
 try{
  $target=Join-Path $Parent $script:HolderDigest
  if(Test-Path -LiteralPath $target){if(-not (Test-HolderAdmissionSlot $target $Bytes $ProofOnly)){throw 'Existing holder slot conflicts.'};return $target}
  # Held ancestors intentionally refuse directory renames. Create only the
  # distinct digest slot with CreateNew leaves; no link until exact closure.
  # An interrupted partial slot stays unselected and is never overwritten.
  $null=[IO.Directory]::CreateDirectory($target)
  $targetGuard=Open-HolderAdmissionDirectoryGuard $target
  try{
   if(@(Get-ChildItem -LiteralPath $target -Force).Count){throw 'Fresh holder slot not empty.'}
   $names=@(if($ProofOnly){'holder-proof.jsonl'}else{$script:Pins.Keys|Where-Object {$_ -cne 'holder-proof.jsonl'}})
   foreach($name in $names){Write-HolderAdmissionNew (Join-Path $target $name) $Bytes[$name]}
   if(-not(Test-HolderAdmissionSlot $target $Bytes $ProofOnly) -or -not(Test-HolderAdmissionDirectoryGuard $fence) -or -not(Test-HolderAdmissionDirectoryGuard $targetGuard)){throw 'Final holder slot unconfirmed.'}
  }finally{Close-HolderAdmissionDirectoryGuard $targetGuard}
  return $target
 }finally{Close-HolderAdmissionDirectoryGuard $fence}
}
function New-HolderAdmissionArguments([string]$Path,[string]$Digest,[bool]$Fixture){
 # Production uses fixed exact reviewed argument builder. Fixture tests the
 # same generated wrapper against its inert temp path; never launch it.
 if(-not $Fixture){return New-CafeCenterHolderEntryArgumentsReview $Path $Digest}
 $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
 $prod=Join-Path $local ('CafeLauncher\ControlCenter\StatusOnlyHolder\'+$Digest+'\CafeControlCenterStatusOnlyHolder.ps1')
 (New-CafeCenterHolderEntryArgumentsReview $prod $Digest).Replace($prod.Replace("'","''"),$Path.Replace("'","''"))
}
function Stage-HolderAdmissionAt([string]$Root,[string]$Programs,$Bytes,[bool]$Fixture=$false){
 $center=Join-Path $Root 'ControlCenter';$holderParent=Join-Path $center 'StatusOnlyHolder';$proofParent=Join-Path $center 'StatusOnlyHolderProofs'
 $link=Join-Path $Programs 'Cafe Control Center - Verified status.lnk'
 if(Test-Path -LiteralPath $link){throw 'Existing separate holder shortcut preserved; review required.'}
 $cf=Open-HolderAdmissionDirectoryGuard $center;$pf=$null
 try{$pf=Open-HolderAdmissionDirectoryGuard $Programs}catch{Close-HolderAdmissionDirectoryGuard $cf;throw}
 $shell=$null;$lnk=$null
 try{
  $slot=Stage-HolderAdmissionSlot $holderParent $Bytes
  $null=Stage-HolderAdmissionSlot $proofParent $Bytes $true
  $entry=Join-Path $slot 'CafeControlCenterStatusOnlyHolder.ps1'
  $argsText=New-HolderAdmissionArguments $entry $script:HolderDigest $Fixture
  if($argsText.Length -gt 1023){throw 'Separate holder shortcut arguments too long.'}
  $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
  $tmp=Join-Path $Programs ('.CafeHolder-'+[guid]::NewGuid().ToString('N')+'.lnk')
  $shell=New-Object -ComObject WScript.Shell;$lnk=$shell.CreateShortcut($tmp)
  $lnk.TargetPath=$exe;$lnk.Arguments=$argsText;$lnk.WorkingDirectory=$slot;$lnk.Description='Cafe Control Center (verified)';$lnk.WindowStyle=1;$lnk.Hotkey='';$lnk.Save()
  [void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk);$lnk=$null
  if(-not (& $script:Install {param($s,$p,$e,$a,$d) Test-CenterShortcut $s $p $e $a $d} $shell $tmp $exe $argsText $slot) -or -not(Test-HolderAdmissionDirectoryGuard $cf) -or -not(Test-HolderAdmissionDirectoryGuard $pf)){throw 'Separate holder shortcut rejected.'}
  $digest=(Get-FileHash -LiteralPath $tmp).Hash.ToLowerInvariant();$id=Get-HolderAdmissionNativeIdentity $tmp $digest
  [IO.File]::Move($tmp,$link)
  if(-not (& $script:Install {param($s,$p,$e,$a,$d) Test-CenterShortcut $s $p $e $a $d} $shell $link $exe $argsText $slot)){throw 'Separate holder shortcut unconfirmed.'}
  if((Get-HolderAdmissionNativeIdentity $link $digest) -cne $id){throw 'Separate holder shortcut identity unconfirmed.'}
  [pscustomobject]@{Status='HolderStaged';LinkDigest=$digest;LinkIdentity=$id;OperationAuthority='None'}
 }finally{if($lnk){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk)};if($shell){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)};Close-HolderAdmissionDirectoryGuard $pf;Close-HolderAdmissionDirectoryGuard $cf}
}
function Remove-HolderAdmissionAt([string]$Root,[string]$Programs,[string]$Digest,[string]$Identity,[bool]$Fixture=$false){
 $center=Join-Path $Root 'ControlCenter';$slot=Join-Path (Join-Path $center 'StatusOnlyHolder') $script:HolderDigest
 $entry=Join-Path $slot 'CafeControlCenterStatusOnlyHolder.ps1';$link=Join-Path $Programs 'Cafe Control Center - Verified status.lnk'
 $cf=Open-HolderAdmissionDirectoryGuard $center;$pf=$null
 try{$pf=Open-HolderAdmissionDirectoryGuard $Programs}catch{Close-HolderAdmissionDirectoryGuard $cf;throw};$shell=$null
 try{
  if(-not(Test-HolderAdmissionSlot $slot $null)){throw 'Exact retained holder slot required for rollback.'}
  $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe';$argsText=New-HolderAdmissionArguments $entry $script:HolderDigest $Fixture
  $shell=New-Object -ComObject WScript.Shell
  if(-not (& $script:Install {param($s,$p,$e,$a,$d) Test-CenterShortcut $s $p $e $a $d} $shell $link $exe $argsText $slot) -or -not(Test-HolderAdmissionDirectoryGuard $cf) -or -not(Test-HolderAdmissionDirectoryGuard $pf)){throw 'Separate holder rollback metadata rejected.'}
  if((Get-HolderAdmissionNativeIdentity $link $Digest) -cne $Identity){throw 'Separate holder rollback identity differs.'}
  Remove-HolderAdmissionExactLink $link $Digest $Identity
  if(Test-Path -LiteralPath $link){throw 'Separate holder rollback unconfirmed.'}
  'HolderShortcutRemoved; exact holder slot/proof retained'
 }finally{if($shell){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)};Close-HolderAdmissionDirectoryGuard $pf;Close-HolderAdmissionDirectoryGuard $cf}
}
function Test-HolderAdmissionIdle([string]$Root){
 try{
  if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return $false}
  $mode=Join-Path $Root 'DeviceSettings.json';$controller=Join-Path $Root 'Managed\entry\CafeManagedUpdateHost.exe'
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $mode
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $controller
  if((Get-Content -LiteralPath $mode -Raw|ConvertFrom-Json).Environment -cne 'HomePC' -or (Get-FileHash -LiteralPath $controller).Hash.ToLowerInvariant() -cne '93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'){return $false}
  $p=Join-Path $Root 'HomeRemote\AgentStatus.json';if((Get-Item -LiteralPath $p).Length -gt 4096){return $false};$r=Get-Content -LiteralPath $p -Raw|ConvertFrom-Json
  $now=[DateTime]::UtcNow.Ticks
  if($r.version -ne 1 -or $r.updated -isnot [long] -or $r.updated -gt $now -or $now-$r.updated -gt [TimeSpan]::FromSeconds(10).Ticks -or $r.lastPoll -isnot [long] -or $r.lastPoll -gt $now -or $now-$r.lastPoll -gt [TimeSpan]::FromSeconds(12).Ticks -or
     $r.connection -cne 'online' -or $r.ready -isnot [bool] -or -not $r.ready -or $r.paused -isnot [bool] -or $r.paused -or $r.advancedBusy -isnot [bool] -or $r.advancedBusy){return $false}
  $proc=[Diagnostics.Process]::GetProcessById([int]$r.pid)
  try{return (-not $proc.HasExited -and $proc.ProcessName -ieq 'powershell' -and $proc.SessionId -eq [Diagnostics.Process]::GetCurrentProcess().SessionId -and $proc.StartTime.ToUniversalTime().Ticks -eq [long]$r.started)}finally{$proc.Dispose()}
 }catch{return $false}
}
function Install-CafeVerifiedStatusOnlyHolder {
 [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
 param([Parameter(Mandatory)][string]$HolderArtifactDirectory,[Parameter(Mandatory)][string]$CompanionArtifactDirectory,[Parameter(Mandatory)][string]$HostArtifactDirectory)
 $paths=& $script:Install {Assert-CenterCurrentUser}
 $trust=Join-Path $paths.Root 'GitHubTrust\Home'
 $bytes=Get-HolderAdmissionProofInputs $HolderArtifactDirectory $CompanionArtifactDirectory $HostArtifactDirectory $trust
 $before=& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root
 if(-not $before -or -not(Test-HolderAdmissionIdle $paths.Root)){return 'Deferred or not idle'}
 $canonical=& $script:Install {param($r,$p) Open-CenterBindingSelection $r $p} $paths.Root $paths.Programs
 try{
  if(-not $PSCmdlet.ShouldProcess('Current Windows account','Stage verified separate read-only Center holder shortcut (preserve canonical .19)')){return 'NotApproved'}
  $activity=$null;$gate=$null
  try{
   # Nonblocking existing operation fences, canonical order; never create or
   # force release a live lock. Only verified distinct holder files change.
   $ap=Join-Path $paths.Root 'Managed\activity.lock';$gp=Join-Path $paths.Root 'ControlCenter\install.lock'
   & $script:Install {param($p) Assert-CenterInstallPath $p $false} $ap
   & $script:Install {param($p) Assert-CenterInstallPath $p $false} $gp
   try{$activity=[IO.FileStream]::new($ap,'Open','ReadWrite','None');$gate=[IO.FileStream]::new($gp,'Open','ReadWrite','None')}catch{return 'Deferred or not idle'}
   if(-not(Test-HolderAdmissionIdle $paths.Root) -or ($before -cne (& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root))){return 'Deferred or not idle'}
   $result=Stage-HolderAdmissionAt $paths.Root $paths.Programs $bytes
   $after=& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root
   if($before -cne $after){$result.Status='HolderStagedScopeUnconfirmed'}
   return $result
  }finally{if($gate){$gate.Dispose()};if($activity){$activity.Dispose()}}
 }finally{$canonical.Held.Dispose();$canonical.LinkHeld.Dispose()}
}
function Remove-CafeVerifiedStatusOnlyHolderShortcut {
 [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
 param([Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$LinkDigest,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{8}:[a-f0-9]{16}\z')][string]$LinkIdentity)
 $paths=& $script:Install {Assert-CenterCurrentUser};Initialize-HolderAdmissionNative
 $before=& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root
 if(-not $before -or -not(Test-HolderAdmissionIdle $paths.Root)){return 'Deferred or not idle'}
 if(-not $PSCmdlet.ShouldProcess('Current Windows account','Remove only the exact separately staged holder shortcut; retain all verified files')){return 'NotApproved'}
 $activity=$null;$gate=$null
 try{
  $ap=Join-Path $paths.Root 'Managed\activity.lock';$gp=Join-Path $paths.Root 'ControlCenter\install.lock'
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $ap
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $gp
  try{$activity=[IO.FileStream]::new($ap,'Open','ReadWrite','None');$gate=[IO.FileStream]::new($gp,'Open','ReadWrite','None')}catch{return 'Deferred or not idle'}
  if(-not(Test-HolderAdmissionIdle $paths.Root) -or ($before -cne (& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root))){return 'Deferred or not idle'}
  $result=Remove-HolderAdmissionAt $paths.Root $paths.Programs $LinkDigest $LinkIdentity
  if($before -cne (& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root)){return 'HolderShortcutRemovedScopeUnconfirmed'}
  return $result
 }finally{if($gate){$gate.Dispose()};if($activity){$activity.Dispose()}}
}
Export-ModuleMember -Function Install-CafeVerifiedStatusOnlyHolder,Remove-CafeVerifiedStatusOnlyHolderShortcut
