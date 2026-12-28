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
# Fixed separate immutable candidate; never overwrite the original holder.
$script:LastVerifiedDigest='981217abbd5a73ff688a1de8f3e91843ca56f43f986ef037e5e4eae35efabab1'
$script:LastVerifiedPins=[ordered]@{}
foreach($name in $script:Pins.Keys){$script:LastVerifiedPins[$name]=$script:Pins[$name]}
$script:LastVerifiedPins['CafeControlCenterStatusOnlyHolder.ps1']=@(29763,$script:LastVerifiedDigest)
$script:LastVerifiedPins['holder-proof.jsonl']=@(11145,'5ad9d46eca42828ff950ef2ff93b842a212925aa70d7db1b15bff43bfa3f4d6d')
function Get-HolderAdmissionVariant([bool]$LastVerified){
 if($LastVerified){return @{Digest=$script:LastVerifiedDigest;Pins=$script:LastVerifiedPins;Source='e9ec21e91af89806f794bdec2910613b127c1b90';LinkName='Cafe Control Center - Last verified status.lnk'}}
 @{Digest=$script:HolderDigest;Pins=$script:Pins;Source='4e9eac292928bd2e5c479562b1f4bc85e3663e44';LinkName='Cafe Control Center - Verified status.lnk'}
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
    (Get-HolderAdmissionSha $script:Utf.GetBytes($leaseCode)) -cne 'cb74ddd0620ff5f802526f252b48ad32b93e0734752fae92184c6aeb58877e8e'){throw 'Exact native admission source differs.'}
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
function Get-HolderAdmissionVerifiedLinkIdentity($Shell,[string]$Path,[string]$Digest,[string]$Exe,[string]$Arguments,[string]$Slot){
 $flags=[Reflection.BindingFlags]'Static,NonPublic';$instance=[Reflection.BindingFlags]'Instance,NonPublic'
 $f=$script:Lease[0].GetMethod('ReadProof',$flags).Invoke($null,@($Path,$Digest,[int]65536))
 try{
  if(-not (& $script:Install {param($s,$p,$e,$a,$d) Test-CenterShortcut $s $p $e $a $d} $Shell $Path $Exe $Arguments $Slot)){throw 'Exact held shortcut metadata rejected.'}
  $script:Lease[0].GetProperty('Identity',$instance).GetValue($f,$null)
 }finally{$f.Dispose()}
}
function Publish-HolderAdmissionExactLink([string]$From,[string]$To,[string]$Digest,[string]$Identity){
 $flags=[Reflection.BindingFlags]'Static,NonPublic';$instance=[Reflection.BindingFlags]'Instance,NonPublic'
 $f=$script:Lease[0].GetMethod('DeleteOriginalLink',$flags).Invoke($null,@($From,$Identity,$Digest))
 try{if(-not [bool]$script:Lease[0].GetMethod('RenameHeldLink',$instance).Invoke($f,@($From,$To))){throw 'Exact separate no-replace shortcut publication refused.'}}finally{$f.Dispose()}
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
function Get-HolderAdmissionProofInputs([string]$HolderDirectory,[string]$CompanionDirectory,[string]$HostDirectory,[string]$TrustDirectory,[bool]$LastVerified=$false){
 $variant=Get-HolderAdmissionVariant $LastVerified
 Initialize-HolderAdmissionNative
 $files=@{};$paths=@{};$fences=[Collections.Generic.List[IDisposable]]::new();$trust=@{}
 try{
  foreach($spec in @(@($HolderDirectory,@('CafeControlCenterStatusOnlyHolder.ps1','holder-proof.jsonl')),@($CompanionDirectory,@('CafeControlCenter.ps1','control-center-proof.jsonl')),@($HostDirectory,@('CafeControlCenterInstalledProof.exe','installed-proof-manifest.json','approved-plan.json','installed-proof-host-proof.jsonl')))){
   $dir=[IO.Path]::GetFullPath($spec[0]);$fence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($dir);$fences.Add($fence)
   foreach($name in $spec[1]){
    $p=Join-Path $dir $name;$f=[IO.FileStream]::new($p,'Open','Read','Read');$files[$name]=$f;$paths[$name]=$p;$pin=$variant.Pins[$name]
    if(-not $fence.ExactFile($f,$p) -or $f.Length -ne $pin[0] -or (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $f 4MB)) -cne $pin[1]){throw 'Exact holder admission asset differs.'}
   }
  }
  $tp=@{'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab');'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}
  $tf=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold([IO.Path]::GetFullPath($TrustDirectory));$fences.Add($tf)
  foreach($name in $tp.Keys){$p=Join-Path $TrustDirectory $name;$f=[IO.FileStream]::new($p,'Open','Read','Read');$trust[$name]=$f;if(-not $tf.ExactFile($f,$p) -or $f.Length -ne $tp[$name][0] -or (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $f 128MB)) -cne $tp[$name][1]){throw 'Independent trust differs.'}}
  $gh=$trust['gh.exe'].Name;$sig=Get-AuthenticodeSignature -LiteralPath $gh
  if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature rejected.'}
  foreach($item in @(
   @('CafeControlCenterStatusOnlyHolder.ps1','holder-proof.jsonl','cafe-control-center-installed-proof-build.yml','refs/heads/main',$variant.Source),
   @('CafeControlCenter.ps1','control-center-proof.jsonl','cafe-managed-github-release.yml','refs/tags/cafe-github-home-v2026.12.28.3','70cb16f564936c81d009321f788422ed452706c2'),
   @('CafeControlCenterInstalledProof.exe','installed-proof-host-proof.jsonl','cafe-control-center-installed-proof-build.yml','refs/heads/main','ea260cffa19eb941e955d941ac7b31de20de76db'),
   @('installed-proof-manifest.json','installed-proof-host-proof.jsonl','cafe-control-center-installed-proof-build.yml','refs/heads/main','ea260cffa19eb941e955d941ac7b31de20de76db'),
   @('approved-plan.json','installed-proof-host-proof.jsonl','cafe-control-center-installed-proof-build.yml','refs/heads/main','ea260cffa19eb941e955d941ac7b31de20de76db'))){
   & $gh attestation verify $paths[$item[0]] --bundle $paths[$item[1]] --custom-trusted-root $trust['trusted-root.jsonl'].Name --repo 'fabjoncela/Cs-script' --signer-workflow ('fabjoncela/Cs-script/.github/workflows/'+$item[2]) --signer-digest $item[4] --source-ref $item[3] --source-digest $item[4] --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com | Out-Null
   if($LASTEXITCODE){throw 'Exact independent admission subject rejected.'}
  }
  foreach($f in $fences){if(-not $f.Matches()){throw 'Admission path changed.'}}
  $bytes=[ordered]@{}
  foreach($name in $variant.Pins.Keys){$b=Read-HolderAdmissionHeld $files[$name] 4MB;if((Get-HolderAdmissionSha $b) -cne $variant.Pins[$name][1]){throw 'Admission asset changed.'};$bytes[$name]=$b}
  return $bytes
 }finally{foreach($f in $files.Values){$f.Dispose()};foreach($f in $trust.Values){$f.Dispose()};foreach($f in $fences){$f.Dispose()}}
}
function Write-HolderAdmissionNew([string]$Path,[byte[]]$Bytes){
 $f=[IO.FileStream]::new($Path,'CreateNew','Write','None')
 try{$f.Write($Bytes,0,$Bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
}
function Test-HolderAdmissionSlot([string]$Directory,$Bytes,[bool]$ProofOnly=$false,[bool]$LastVerified=$false){
 $variant=Get-HolderAdmissionVariant $LastVerified
 try{
  $names=@(if($ProofOnly){'holder-proof.jsonl'}else{$variant.Pins.Keys|Where-Object {$_ -cne 'holder-proof.jsonl'}})
  if(@(Get-ChildItem -LiteralPath $Directory -Force).Count -ne $names.Count){return $false}
  $fence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($Directory)
  try{foreach($name in $names){$p=Join-Path $Directory $name;$f=[IO.FileStream]::new($p,'Open','Read','Read');try{if(-not $fence.ExactFile($f,$p) -or (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $f 4MB)) -cne $variant.Pins[$name][1]){return $false}}finally{$f.Dispose()}};return $fence.Matches()}finally{$fence.Dispose()}
 }catch{return $false}
}
function Open-HolderAdmissionExactSlots([string]$Slot,[string]$ProofSlot,[bool]$LastVerified=$false){
 $variant=Get-HolderAdmissionVariant $LastVerified
 $holds=[Collections.Generic.List[IDisposable]]::new()
 try{
  foreach($spec in @(@($Slot,@($variant.Pins.Keys|Where-Object {$_ -cne 'holder-proof.jsonl'})),@($ProofSlot,@('holder-proof.jsonl')))){
   $fence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($spec[0]);$holds.Add($fence)
   if(@(Get-ChildItem -LiteralPath $spec[0] -Force).Count -ne $spec[1].Count){throw 'Exact retained slot inventory differs.'}
   foreach($name in $spec[1]){
    $p=Join-Path $spec[0] $name;$f=[IO.FileStream]::new($p,'Open','Read','Read');$holds.Add($f)
    if(-not $fence.ExactFile($f,$p) -or (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $f 4MB)) -cne $variant.Pins[$name][1]){throw 'Exact retained slot bytes differ.'}
   }
   if(-not $fence.Matches()){throw 'Exact slot path differs.'}
  }
  return ,$holds
 }catch{foreach($h in $holds){$h.Dispose()};throw}
}
function Confirm-HolderAdmissionPublishedLink($Shell,[string]$Link,[string]$Digest,[string]$Identity,[string]$Exe,[string]$Arguments,[string]$Slot){
 $result=[pscustomobject]@{Status='HolderStagedLinkUnconfirmed';LinkDigest=$Digest;LinkIdentity=$Identity;OperationAuthority='None'}
 try{if((Get-HolderAdmissionVerifiedLinkIdentity $Shell $Link $Digest $Exe $Arguments $Slot) -ceq $Identity){$result.Status='HolderStaged'}}catch{}
 $result
}
function Stage-HolderAdmissionSlot([string]$Parent,$Bytes,[bool]$ProofOnly=$false,[bool]$LastVerified=$false){
 $variant=Get-HolderAdmissionVariant $LastVerified
 & $script:Install {param($p) Assert-CenterInstallPath $p $true -AllowMissing} $Parent
 $null=[IO.Directory]::CreateDirectory($Parent)
 $fence=Open-HolderAdmissionDirectoryGuard $Parent
 try{
  $target=Join-Path $Parent $variant.Digest
  if(Test-Path -LiteralPath $target){if(-not (Test-HolderAdmissionSlot $target $Bytes $ProofOnly $LastVerified)){throw 'Existing holder slot conflicts.'};return $target}
  # Held ancestors intentionally refuse directory renames. Create only the
  # distinct digest slot with CreateNew leaves; no link until exact closure.
  # An interrupted partial slot stays unselected and is never overwritten.
  $null=[IO.Directory]::CreateDirectory($target)
  $targetGuard=Open-HolderAdmissionDirectoryGuard $target
  try{
   if(@(Get-ChildItem -LiteralPath $target -Force).Count){throw 'Fresh holder slot not empty.'}
   $names=@(if($ProofOnly){'holder-proof.jsonl'}else{$variant.Pins.Keys|Where-Object {$_ -cne 'holder-proof.jsonl'}})
   foreach($name in $names){Write-HolderAdmissionNew (Join-Path $target $name) $Bytes[$name]}
   if(-not(Test-HolderAdmissionSlot $target $Bytes $ProofOnly $LastVerified) -or -not(Test-HolderAdmissionDirectoryGuard $fence) -or -not(Test-HolderAdmissionDirectoryGuard $targetGuard)){throw 'Final holder slot unconfirmed.'}
  }finally{Close-HolderAdmissionDirectoryGuard $targetGuard}
  return $target
 }finally{Close-HolderAdmissionDirectoryGuard $fence}
}
function New-HolderAdmissionArguments([string]$Path,[string]$Digest,[bool]$Fixture,[bool]$LastVerified=$false){
 # Production uses fixed exact reviewed argument builder. Fixture tests the
 # same generated wrapper against its inert temp path; never launch it.
 $builder=if($LastVerified){'New-CafeCenterLastVerifiedHolderEntryArgumentsReview'}else{'New-CafeCenterHolderEntryArgumentsReview'}
 if(-not $Fixture){return & $builder $Path $Digest}
 $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
 $prod=Join-Path $local ('CafeLauncher\ControlCenter\StatusOnlyHolder\'+$Digest+'\CafeControlCenterStatusOnlyHolder.ps1')
 (& $builder $prod $Digest).Replace($prod.Replace("'","''"),$Path.Replace("'","''"))
}
function Stage-HolderAdmissionAt([string]$Root,[string]$Programs,$Bytes,[bool]$Fixture=$false,[bool]$LastVerified=$false){
 $variant=Get-HolderAdmissionVariant $LastVerified
 $center=Join-Path $Root 'ControlCenter';$holderParent=Join-Path $center 'StatusOnlyHolder';$proofParent=Join-Path $center 'StatusOnlyHolderProofs'
 $link=Join-Path $Programs $variant.LinkName
 if(Test-Path -LiteralPath $link){throw 'Existing separate holder shortcut preserved; review required.'}
 $cf=Open-HolderAdmissionDirectoryGuard $center;$pf=$null
 try{$pf=Open-HolderAdmissionDirectoryGuard $Programs}catch{Close-HolderAdmissionDirectoryGuard $cf;throw}
 $shell=$null;$lnk=$null;$slotHolds=$null
 try{
  $slot=Stage-HolderAdmissionSlot $holderParent $Bytes $false $LastVerified
  $proofSlot=Stage-HolderAdmissionSlot $proofParent $Bytes $true $LastVerified
  $slotHolds=Open-HolderAdmissionExactSlots $slot $proofSlot $LastVerified
  $entry=Join-Path $slot 'CafeControlCenterStatusOnlyHolder.ps1'
  $argsText=New-HolderAdmissionArguments $entry $variant.Digest $Fixture $LastVerified
  if($argsText.Length -gt 1023){throw 'Separate holder shortcut arguments too long.'}
  $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
  $tmp=Join-Path $Programs ('.CafeHolder-'+[guid]::NewGuid().ToString('N')+'.lnk')
  $shell=New-Object -ComObject WScript.Shell;$lnk=$shell.CreateShortcut($tmp)
  $lnk.TargetPath=$exe;$lnk.Arguments=$argsText;$lnk.WorkingDirectory=$slot;$lnk.Description='Cafe Control Center (verified)';$lnk.WindowStyle=1;$lnk.Hotkey='';$lnk.Save()
  [void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk);$lnk=$null
  $digest=(Get-FileHash -LiteralPath $tmp).Hash.ToLowerInvariant()
  $id=Get-HolderAdmissionVerifiedLinkIdentity $shell $tmp $digest $exe $argsText $slot
  if(-not(Test-HolderAdmissionDirectoryGuard $cf) -or -not(Test-HolderAdmissionDirectoryGuard $pf) -or (-not $Fixture -and -not(Test-HolderAdmissionIdle $Root))){throw 'Separate holder shortcut rejected.'}
  Publish-HolderAdmissionExactLink $tmp $link $digest $id
  # The handle-bound no-replace rename published only the previously validated
  # object. Preserve its rollback receipt even if postpublication observation fails.
  $result=Confirm-HolderAdmissionPublishedLink $shell $link $digest $id $exe $argsText $slot
  if(-not(Test-HolderAdmissionSlot $slot $Bytes $false $LastVerified) -or -not(Test-HolderAdmissionSlot $proofSlot $Bytes $true $LastVerified) -or -not(Test-HolderAdmissionDirectoryGuard $cf) -or -not(Test-HolderAdmissionDirectoryGuard $pf)){$result.Status='HolderStagedScopeUnconfirmed'}
  $result
 }finally{if($slotHolds){foreach($h in $slotHolds){$h.Dispose()}};if($lnk){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk)};if($shell){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)};Close-HolderAdmissionDirectoryGuard $pf;Close-HolderAdmissionDirectoryGuard $cf}
}
function Remove-HolderAdmissionIdleLink([string]$Root,[string]$Link,[string]$Digest,[string]$Identity,[bool]$Fixture){
 if(-not $Fixture -and -not(Test-HolderAdmissionIdle $Root)){return $false}
 Remove-HolderAdmissionExactLink $Link $Digest $Identity
 return $true
}
function Confirm-HolderAdmissionRemovalScope([string]$Result,[string]$Before,[scriptblock]$ReadSnapshot){
 if($Result -cne 'HolderShortcutRemoved; exact holder slot/proof retained'){return $Result}
 try{if($Before -cne (& $ReadSnapshot)){return 'HolderShortcutRemovedScopeUnconfirmed'}}catch{return 'HolderShortcutRemovedScopeUnconfirmed'}
 return $Result
}
function Remove-HolderAdmissionAt([string]$Root,[string]$Programs,[string]$Digest,[string]$Identity,[bool]$Fixture=$false,[bool]$LastVerified=$false){
 $variant=Get-HolderAdmissionVariant $LastVerified
 $center=Join-Path $Root 'ControlCenter';$slot=Join-Path (Join-Path $center 'StatusOnlyHolder') $variant.Digest
 $entry=Join-Path $slot 'CafeControlCenterStatusOnlyHolder.ps1';$link=Join-Path $Programs $variant.LinkName
 $cf=Open-HolderAdmissionDirectoryGuard $center;$pf=$null
 try{$pf=Open-HolderAdmissionDirectoryGuard $Programs}catch{Close-HolderAdmissionDirectoryGuard $cf;throw};$shell=$null;$slotHolds=$null
 try{
  $proofSlot=Join-Path (Join-Path $center 'StatusOnlyHolderProofs') $variant.Digest
  $slotHolds=Open-HolderAdmissionExactSlots $slot $proofSlot $LastVerified
  $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe';$argsText=New-HolderAdmissionArguments $entry $variant.Digest $Fixture $LastVerified
  $shell=New-Object -ComObject WScript.Shell
  if(-not (& $script:Install {param($s,$p,$e,$a,$d) Test-CenterShortcut $s $p $e $a $d} $shell $link $exe $argsText $slot) -or -not(Test-HolderAdmissionDirectoryGuard $cf) -or -not(Test-HolderAdmissionDirectoryGuard $pf)){throw 'Separate holder rollback metadata rejected.'}
  if((Get-HolderAdmissionNativeIdentity $link $Digest) -cne $Identity){throw 'Separate holder rollback identity differs.'}
  if(-not(Remove-HolderAdmissionIdleLink $Root $link $Digest $Identity $Fixture)){return 'Deferred or not idle'}
  if(Test-Path -LiteralPath $link){throw 'Separate holder rollback unconfirmed.'}
  if(-not(Test-HolderAdmissionSlot $slot $null $false $LastVerified) -or -not(Test-HolderAdmissionSlot $proofSlot $null $true $LastVerified)){return 'HolderShortcutRemovedScopeUnconfirmed'}
  'HolderShortcutRemoved; exact holder slot/proof retained'
 }finally{if($slotHolds){foreach($h in $slotHolds){$h.Dispose()}};if($shell){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)};Close-HolderAdmissionDirectoryGuard $pf;Close-HolderAdmissionDirectoryGuard $cf}
}
$script:DesktopLoaded=$false
function Test-CafeCenterHolderAdmissionDesktop([int]$Session) {
    try{
        if(-not $script:DesktopLoaded){
            if('CafeCenterHolderAdmissionDesktop' -as [type]){return $false}
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class CafeCenterHolderAdmissionDesktop {
    [StructLayout(LayoutKind.Sequential)]
    private struct SessionRow { public int SessionId; public IntPtr Name; public int State; }
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool WTSEnumerateSessions(IntPtr server, int reserved, int version, out IntPtr rows, out int count);
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool WTSQuerySessionInformation(IntPtr server, int session, int info, out IntPtr data, out int size);
    [DllImport("wtsapi32.dll")] private static extern void WTSFreeMemory(IntPtr data);
    [DllImport("user32.dll")] private static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
    [DllImport("user32.dll")] private static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool GetUserObjectInformation(IntPtr obj, int index, StringBuilder text, int length, out int needed);
    public static bool IsOnlyActiveUnlocked(int requested) {
        IntPtr rows; int count;
        if (!WTSEnumerateSessions(IntPtr.Zero, 0, 1, out rows, out count) || rows == IntPtr.Zero) return false;
        try {
            if (count < 1 || count > 1024) return false;
            int size = Marshal.SizeOf(typeof(SessionRow));
            bool found = false;
            for (int i = 0; i < count; i++) {
                var row = (SessionRow)Marshal.PtrToStructure(IntPtr.Add(rows, i * size), typeof(SessionRow));
                if (row.SessionId == 0 || row.State == 6 || row.State == 9) continue; // service, listener, down
                // Deliberately conservative: another active, disconnected,
                // or not-understood desktop defers, without reading its user.
                if (row.SessionId != requested || row.State != 0 || found) return false;
                found = true;
            }
            if (!found) return false;
        } finally { WTSFreeMemory(rows); }
        IntPtr data; int length;
        if (!WTSQuerySessionInformation(IntPtr.Zero, requested, 8, out data, out length) || data == IntPtr.Zero) return false;
        try { if (length < 4 || Marshal.ReadInt32(data) != 0) return false; }
        finally { WTSFreeMemory(data); }
        IntPtr desktop = OpenInputDesktop(0, false, 1);
        if (desktop == IntPtr.Zero) return false;
        try {
            var name = new StringBuilder(128); int needed;
            return GetUserObjectInformation(desktop, 2, name, name.Capacity * 2, out needed) &&
                String.Equals(name.ToString(), "Default", StringComparison.OrdinalIgnoreCase);
        } finally { CloseDesktop(desktop); }
    }
}
'@ -ErrorAction Stop
            $script:DesktopLoaded=$true
        }
        return [CafeCenterHolderAdmissionDesktop]::IsOnlyActiveUnlocked($Session)
    }catch{return $false}
}

function Test-HolderAdmissionModeText([string]$Text){
    try {
        if($Text.Length -lt 2 -or $Text.Length -gt 1MB -or -not $Text.TrimStart().StartsWith('{',[StringComparison]::Ordinal)){return $false}
        $count=0
        foreach($key in [regex]::Matches($Text,'"(?:[^"\\]|\\.)*"\s*:')){
            $name=($key.Value -replace '\s*:$','').Trim('"')
            # Refuse escaped property keys rather than guess whether they
            # alias an existing Environment key in the JSON parser.
            if($name.IndexOf([char]92) -ge 0){return $false}
            if([string]::Equals($name,'Environment',[StringComparison]::OrdinalIgnoreCase)){
                if(-not [string]::Equals($name,'Environment',[StringComparison]::Ordinal)){return $false}
                $count++
            }
        }
        if($count -ne 1){return $false}
        $mode=ConvertFrom-Json -InputObject $Text -ErrorAction Stop
        return ($mode -isnot [array] -and $mode.Environment -is [string] -and [string]::Equals($mode.Environment,'HomePC',[StringComparison]::Ordinal))
    }catch{return $false}
}
function Test-HolderAdmissionIdle([string]$Root){
 try{
  if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return $false}
  $self=[Diagnostics.Process]::GetCurrentProcess();try{if(-not(Test-CafeCenterHolderAdmissionDesktop $self.SessionId)){return $false}}finally{$self.Dispose()}
  $mode=Join-Path $Root 'DeviceSettings.json';$controller=Join-Path $Root 'Managed\entry\CafeManagedUpdateHost.exe'
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $mode
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $controller
  if((Get-Item -LiteralPath $mode).Length -gt 1MB -or -not(Test-HolderAdmissionModeText (Get-Content -LiteralPath $mode -Raw)) -or (Get-FileHash -LiteralPath $controller).Hash.ToLowerInvariant() -cne '93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'){return $false}
  $p=Join-Path $Root 'HomeRemote\AgentStatus.json'; & $script:Install {param($p) Assert-CenterInstallPath $p $false} $p
  $sf=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold([IO.Path]::GetDirectoryName($p))
  try{$f=[IO.FileStream]::new($p,'Open','Read','Read');try{
   if(-not $sf.ExactFile($f,$p)){return $false}
   $json=$script:Utf.GetString((Read-HolderAdmissionHeld $f 4096)).TrimStart([char]0xfeff)
   if(-not $sf.Matches()){return $false};$r=ConvertFrom-Json -InputObject $json
  }finally{$f.Dispose()}}finally{$sf.Dispose()}
  $now=[DateTime]::UtcNow.Ticks
  if($r.version -ne 1 -or $r.updated -isnot [long] -or $r.updated -gt $now -or $now-$r.updated -gt [TimeSpan]::FromSeconds(10).Ticks -or $r.lastPoll -isnot [long] -or $r.lastPoll -gt $now -or $now-$r.lastPoll -gt [TimeSpan]::FromSeconds(12).Ticks -or
     $r.connection -cne 'online' -or $r.ready -isnot [bool] -or -not $r.ready -or $r.paused -isnot [bool] -or $r.paused -or $r.advancedBusy -isnot [bool] -or $r.advancedBusy){return $false}
  $proc=[Diagnostics.Process]::GetProcessById([int]$r.pid)
  try{return (-not $proc.HasExited -and $proc.ProcessName -ieq 'powershell' -and $proc.SessionId -eq [Diagnostics.Process]::GetCurrentProcess().SessionId -and $proc.StartTime.ToUniversalTime().Ticks -eq [long]$r.started)}finally{$proc.Dispose()}
 }catch{return $false}
}
# Private attended Switch acquisition only. The existing tray's regular
# poll can briefly hold activity.lock; match the reviewed 2500ms/125ms
# desktop acquisition pattern, but never create/repair a missing lock.
# This waits only to begin one operation, not to retry an operation.
function Open-HolderAdmissionSwitchActivityFence([string]$Root,[scriptblock]$Eligibility){
 $clock=[Diagnostics.Stopwatch]::StartNew()
 $path=Join-Path $Root 'Managed\activity.lock'
 do{
  try{if(-not (& $Eligibility)){return @{Status='Deferred';Category='ScopeOrIdleChanged'}}}catch{return @{Status='Deferred';Category='EligibilityUnavailable'}}
  $held=$null
  try{
   & $script:Install {param($p) Assert-CenterInstallPath $p $false} $path
   $held=[IO.FileStream]::new($path,'Open','ReadWrite','None')
  }catch{
   $e=$_.Exception
   while($e.InnerException){$e=$e.InnerException}
   if($e -isnot [IO.IOException] -or $e.HResult -ne -2147024864){return @{Status='Deferred';Category='ExistingActivityLockUnavailable';ExceptionType=$e.GetType().Name;HResult=$e.HResult}}
  }
  if($held){
   $keep=$false
   try{
    # The protected state must still be exact after acquiring the existing
    # activity gate. No desktop/installer lock or other owner work is held
    # during the wait. The caller must own this lease through one Switch.
    if($clock.ElapsedMilliseconds -gt 2500){return @{Status='Deferred';Category='ExistingActivityLockTimeout'}}
    if(-not (& $Eligibility)){return @{Status='Deferred';Category='ScopeOrIdleChanged'}}
    $keep=$true
    return @{Status='Acquired';Held=$held}
   }catch{return @{Status='Deferred';Category='EligibilityUnavailable'}}
   finally{if(-not $keep){$held.Dispose()}}
  }
  $left=2500-$clock.ElapsedMilliseconds
  if($left -le 0){return @{Status='Deferred';Category='ExistingActivityLockTimeout'}}
  Start-Sleep -Milliseconds ([int][Math]::Min(125,$left))
 }while($clock.ElapsedMilliseconds -lt 2500)
 return @{Status='Deferred';Category='ExistingActivityLockTimeout'}
}
function Test-HolderAdmissionSwitchSelection($Paths,[string]$Digest,[string]$LinkDigest,[string]$LinkIdentity){
 $center=Join-Path $Paths.Root 'ControlCenter'
 $slot=Join-Path $center ('StatusOnlyHolder\'+$script:HolderDigest)
 $proof=Join-Path $center ('StatusOnlyHolderProofs\'+$script:HolderDigest)
 $holds=$null;$shell=$null
 try{
  $holds=Open-HolderAdmissionExactSlots $slot $proof
  $shell=New-Object -ComObject WScript.Shell
  $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
  $argsText=New-HolderAdmissionArguments (Join-Path $slot 'CafeControlCenterStatusOnlyHolder.ps1') $script:HolderDigest $false
  if((Get-HolderAdmissionVerifiedLinkIdentity $shell (Join-Path $Paths.Programs 'Cafe Control Center - Verified status.lnk') $LinkDigest $exe $argsText $slot) -cne $LinkIdentity){return $false}
  return (& $script:Install {
   param($r,$p,$digest,$s,$exe)
   $center=Join-Path $r 'ControlCenter';$target=Get-CenterVersionTarget $center $digest
   Assert-CenterInstallPath $target $false
   $file=[IO.FileStream]::new($target,'Open','Read','Read')
   try{(Get-CenterInstallDigest (Read-CenterInstallHeld $file)) -ceq $digest -and (Test-CenterShortcut $s (Join-Path $p 'Cafe Control Center.lnk') $exe (New-CenterShortcutArguments $target $digest) $center)}
   finally{$file.Dispose()}
  } $Paths.Root $Paths.Programs $Digest $shell $exe)
 }catch{return $false}finally{if($shell){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)};if($holds){foreach($h in $holds){$h.Dispose()}}}
}
function Switch-CafeVerifiedStatusOnlyHolderSelection {
 [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
 param([Parameter(Mandatory)][string]$HolderArtifactDirectory,[Parameter(Mandatory)][string]$CompanionArtifactDirectory,
       [Parameter(Mandatory)][string]$HostArtifactDirectory,[Parameter(Mandatory)][string]$PriorCompanionDirectory,
       [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$LinkDigest,
       [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{8}:[a-f0-9]{16}\z')][string]$LinkIdentity,
       [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedScopeSha256,[switch]$Rollback)
 # This dedicated route accepts only the exact admitted .28.3/.19 pair,
 # never arbitrary releases/parameters. Existing generic Switch is unchanged.
 $paths=& $script:Install {Assert-CenterCurrentUser}
 $trust=Join-Path $paths.Root 'GitHubTrust\Home'
 $assets=Get-HolderAdmissionProofInputs $HolderArtifactDirectory $CompanionArtifactDirectory $HostArtifactDirectory $trust
 $newDigest=$script:Pins['CafeControlCenter.ps1'][1];$oldDigest='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
 $oldProof=Join-Path $PriorCompanionDirectory 'control-center-proof.jsonl'
 $oldPath=Join-Path $PriorCompanionDirectory 'CafeControlCenter.ps1'
 $priorFence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold([IO.Path]::GetFullPath($PriorCompanionDirectory))
 $priorFile=$null;$priorProof=$null
 try{
  $priorFile=[IO.FileStream]::new($oldPath,'Open','Read','Read');$priorProof=[IO.FileStream]::new($oldProof,'Open','Read','Read')
  if(-not $priorFence.ExactFile($priorFile,$oldPath) -or -not $priorFence.ExactFile($priorProof,$oldProof) -or
     (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $priorFile 128KB)) -cne $oldDigest -or
     $priorProof.Length -ne 11828 -or (Get-HolderAdmissionSha (Read-HolderAdmissionHeld $priorProof 4MB)) -cne '0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'){throw 'Exact retained prior companion/proof differs.'}
 $oldBytes=& $script:Install {
  param($p,$q,$v,$r,$d)
  Read-CenterVerifiedAsset 'Home' '2026.12.24.19' 'a3323f66df81db23c45a3857ba7a2725e009bb72' $p $q $v $r '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940' $d
 } $oldPath $oldProof (Join-Path $trust 'gh.exe') (Join-Path $trust 'trusted-root.jsonl') $oldDigest
  if(-not $priorFence.Matches()){throw 'Prior companion/proof path changed.'}
 }finally{if($priorProof){$priorProof.Dispose()};if($priorFile){$priorFile.Dispose()};$priorFence.Dispose()}
 if($Rollback){$previous=$newDigest;$target=$oldDigest;$previousBytes=$assets['CafeControlCenter.ps1'];$targetBytes=$oldBytes;$version='2026.12.24.19'}
 else{$previous=$oldDigest;$target=$newDigest;$previousBytes=$oldBytes;$targetBytes=$assets['CafeControlCenter.ps1'];$version='2026.12.28.3'}
 $guard={
  $before=& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root
  $before -and (Get-HolderAdmissionSha $script:Utf.GetBytes([string]$before)) -ceq $ExpectedScopeSha256 -and (Test-HolderAdmissionIdle $paths.Root)
 }
 if(-not (& $guard) -or -not(Test-HolderAdmissionSwitchSelection $paths $previous $LinkDigest $LinkIdentity)){return @{Status='Deferred';Category='ScopeIdleOrSelectionChanged'}}
 # Genuine owner confirmation before taking any activity/desktop/installer
 # lease, so a slow human prompt cannot starve normal Agent readiness.
 if(-not $PSCmdlet.ShouldProcess('Current Windows account',('Select exact independently verified status-only companion '+$version+'; retain other slot'))){return @{Status='NotApproved'}}
 $fence=Open-HolderAdmissionSwitchActivityFence $paths.Root $guard
 if($fence.Status -cne 'Acquired'){return $fence}
 $activity=$fence.Held;$desktop=$null
 try{
  $dp=Join-Path $paths.Root 'Managed\desktop-session.lock'
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $dp
  try{$desktop=[IO.FileStream]::new($dp,'Open','ReadWrite','None')}catch{return @{Status='Deferred';Category='ExistingDesktopSessionLockUnavailable'}}
  if(-not (& $guard) -or -not(Test-HolderAdmissionSwitchSelection $paths $previous $LinkDigest $LinkIdentity) -or -not (& $guard)){return @{Status='Deferred';Category='ScopeIdleOrSelectionChanged'}}
  # Single existing canonical switching transaction. It obtains its own
  # install.lock and rechecks exact previous and new bytes/shortcut. No
  # retry after starting this transaction, no arbitrary action authority.
  $state=& $script:Install {param($r,$p,$b,$d,$o,$od) Switch-CenterAt $r $p $b $d $o $od} $paths.Root $paths.Programs $targetBytes $target $previousBytes $previous
  $scopeOk=$false;$selectedOk=$false
  try{
   $after=& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root
   $scopeOk=($after -and (Get-HolderAdmissionSha $script:Utf.GetBytes([string]$after)) -ceq $ExpectedScopeSha256)
   if($state -ceq 'Selected'){$selectedOk=Test-HolderAdmissionSwitchSelection $paths $target $LinkDigest $LinkIdentity}
  }catch{}
  return @{Status=$state;ScopeUnchanged=[bool]$scopeOk;SelectionConfirmed=[bool]$selectedOk;OperationAuthority='None'}
 }finally{if($desktop){$desktop.Dispose()};$activity.Dispose()}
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
  $activity=$null;$gate=$null;$desktop=$null
  try{
   # Nonblocking existing operation fences, canonical order; never create or
   # force release a live lock. Only verified distinct holder files change.
   $ap=Join-Path $paths.Root 'Managed\activity.lock';$gp=Join-Path $paths.Root 'ControlCenter\install.lock';$dp=Join-Path $paths.Root 'Managed\desktop-session.lock'
   & $script:Install {param($p) Assert-CenterInstallPath $p $false} $ap
   & $script:Install {param($p) Assert-CenterInstallPath $p $false} $gp
   & $script:Install {param($p) Assert-CenterInstallPath $p $false} $dp
   try{$activity=[IO.FileStream]::new($ap,'Open','ReadWrite','None');$gate=[IO.FileStream]::new($gp,'Open','ReadWrite','None');$desktop=[IO.FileStream]::new($dp,'Open','ReadWrite','None')}catch{return 'Deferred or not idle'}
   if(-not(Test-HolderAdmissionIdle $paths.Root) -or ($before -cne (& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root))){return 'Deferred or not idle'}
   $result=Stage-HolderAdmissionAt $paths.Root $paths.Programs $bytes
   try{$after=& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root
    if($before -cne $after){$result.Status='HolderStagedScopeUnconfirmed'}}catch{$result.Status='HolderStagedScopeUnconfirmed'}
   return $result
  }finally{if($desktop){$desktop.Dispose()};if($gate){$gate.Dispose()};if($activity){$activity.Dispose()}}
 }finally{$canonical.Held.Dispose();$canonical.LinkHeld.Dispose()}
}
function Remove-CafeVerifiedStatusOnlyHolderShortcut {
 [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
 param([Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$LinkDigest,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{8}:[a-f0-9]{16}\z')][string]$LinkIdentity)
 $paths=& $script:Install {Assert-CenterCurrentUser};Initialize-HolderAdmissionNative
 $before=& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root
 if(-not $before -or -not(Test-HolderAdmissionIdle $paths.Root)){return 'Deferred or not idle'}
 if(-not $PSCmdlet.ShouldProcess('Current Windows account','Remove only the exact separately staged holder shortcut; retain all verified files')){return 'NotApproved'}
 $activity=$null;$gate=$null;$desktop=$null
 try{
  $ap=Join-Path $paths.Root 'Managed\activity.lock';$gp=Join-Path $paths.Root 'ControlCenter\install.lock';$dp=Join-Path $paths.Root 'Managed\desktop-session.lock'
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $ap
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $gp
   & $script:Install {param($p) Assert-CenterInstallPath $p $false} $dp
  try{$activity=[IO.FileStream]::new($ap,'Open','ReadWrite','None');$gate=[IO.FileStream]::new($gp,'Open','ReadWrite','None');$desktop=[IO.FileStream]::new($dp,'Open','ReadWrite','None')}catch{return 'Deferred or not idle'}
  if(-not(Test-HolderAdmissionIdle $paths.Root) -or ($before -cne (& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root))){return 'Deferred or not idle'}
  $result=Remove-HolderAdmissionAt $paths.Root $paths.Programs $LinkDigest $LinkIdentity
  Confirm-HolderAdmissionRemovalScope $result $before {& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $paths.Root}
 }finally{if($desktop){$desktop.Dispose()};if($gate){$gate.Dispose()};if($activity){$activity.Dispose()}}
}
# New last-verified holder admission keeps exact .28.3 canonical and the
# original holder as independent rollback. Only a new digest slot/link.
function Test-LastVerifiedHolderScope($Paths,[string]$Scope,[string]$OriginalLinkDigest,[string]$OriginalLinkIdentity){
 try{
  $snapshot=& $script:Install {param($r) Get-CafeCenterBindingCommitSnapshot $r {Read-CafeCenterBindingTaskRoute}} $Paths.Root
  if(-not $snapshot -or (Get-HolderAdmissionSha $script:Utf.GetBytes([string]$snapshot)) -cne $Scope -or -not(Test-HolderAdmissionIdle $Paths.Root)){return $false}
  # An open holder keeps its exact bundle leased. Do not stop it; the user
  # may close the read-only window normally before an attended operation.
  if(@(Get-Process -Name powershell -ErrorAction SilentlyContinue|Where-Object {$_.MainWindowTitle -ceq 'Cafe Control Center (verified installed status only)'}).Count){return $false}
  Test-HolderAdmissionSwitchSelection $Paths '2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20' $OriginalLinkDigest $OriginalLinkIdentity
 }catch{return $false}
}
function Invoke-LastVerifiedHolderMutation($Paths,[scriptblock]$Eligibility,[scriptblock]$Operation){
 # The reviewed caller obtains genuine ShouldProcess before this function.
 # Bounded permission-to-begin only; one exact stage/removal, never retry it.
 $fence=Open-HolderAdmissionSwitchActivityFence $Paths.Root $Eligibility
 if($fence.Status -cne 'Acquired'){return $fence}
 $activity=$fence.Held;$install=$null;$desktop=$null
 try{
  $gp=Join-Path $Paths.Root 'ControlCenter\install.lock';$dp=Join-Path $Paths.Root 'Managed\desktop-session.lock'
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $gp
  & $script:Install {param($p) Assert-CenterInstallPath $p $false} $dp
  try{$install=[IO.FileStream]::new($gp,'Open','ReadWrite','None');$desktop=[IO.FileStream]::new($dp,'Open','ReadWrite','None')}catch{return @{Status='Deferred';Category='ExistingInstallOrDesktopLockUnavailable'}}
  if(-not (& $Eligibility)){return @{Status='Deferred';Category='ScopeIdleOrSelectionChanged'}}
  $result=& $Operation
  $confirmed=$false;try{$confirmed=[bool](& $Eligibility)}catch{}
  if($result -is [string]){
   if($result -ceq 'HolderShortcutRemoved; exact holder slot/proof retained' -and -not $confirmed){return 'HolderShortcutRemovedScopeUnconfirmed'}
  }elseif(-not $confirmed){$result.Status='HolderStagedScopeUnconfirmed'}
  return $result
 }finally{if($desktop){$desktop.Dispose()};if($install){$install.Dispose()};$activity.Dispose()}
}
function Install-CafeVerifiedLastVerifiedHolder {
 [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
 param([Parameter(Mandatory)][string]$HolderArtifactDirectory,[Parameter(Mandatory)][string]$CompanionArtifactDirectory,[Parameter(Mandatory)][string]$HostArtifactDirectory,
 [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedScopeSha256,
 [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$OriginalLinkDigest,
 [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{8}:[a-f0-9]{16}\z')][string]$OriginalLinkIdentity)
 $paths=& $script:Install {Assert-CenterCurrentUser}
 $bytes=Get-HolderAdmissionProofInputs $HolderArtifactDirectory $CompanionArtifactDirectory $HostArtifactDirectory (Join-Path $paths.Root 'GitHubTrust\Home') $true
 $guard={Test-LastVerifiedHolderScope $paths $ExpectedScopeSha256 $OriginalLinkDigest $OriginalLinkIdentity}
 if(-not (& $guard)){return @{Status='Deferred';Category='ScopeIdleOrSelectionChanged'}}
 if(-not $PSCmdlet.ShouldProcess('Current Windows account','Stage separately verified last-verified holder; preserve original holder and canonical .28.3')){return @{Status='NotApproved'}}
 Invoke-LastVerifiedHolderMutation $paths $guard {Stage-HolderAdmissionAt $paths.Root $paths.Programs $bytes $false $true}
}
function Remove-CafeVerifiedLastVerifiedHolderShortcut {
 [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
 param([Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$LinkDigest,
 [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{8}:[a-f0-9]{16}\z')][string]$LinkIdentity,
 [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedScopeSha256,
 [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$OriginalLinkDigest,
 [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{8}:[a-f0-9]{16}\z')][string]$OriginalLinkIdentity)
 $paths=& $script:Install {Assert-CenterCurrentUser};Initialize-HolderAdmissionNative
 $guard={Test-LastVerifiedHolderScope $paths $ExpectedScopeSha256 $OriginalLinkDigest $OriginalLinkIdentity}
 if(-not (& $guard)){return @{Status='Deferred';Category='ScopeIdleOrSelectionChanged'}}
 if(-not $PSCmdlet.ShouldProcess('Current Windows account','Remove only the original last-verified holder shortcut; preserve previous holder and all proof slots')){return @{Status='NotApproved'}}
 Invoke-LastVerifiedHolderMutation $paths $guard {Remove-HolderAdmissionAt $paths.Root $paths.Programs $LinkDigest $LinkIdentity $false $true}
}
Export-ModuleMember -Function Install-CafeVerifiedStatusOnlyHolder,Remove-CafeVerifiedStatusOnlyHolderShortcut,Switch-CafeVerifiedStatusOnlyHolderSelection,Install-CafeVerifiedLastVerifiedHolder,Remove-CafeVerifiedLastVerifiedHolderShortcut
