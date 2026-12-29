# Requires WinPS5.1. Pure fixed plan/held-input helpers. No owner state, native
# status invocation, installation, shortcut, provider mutation or publication.
function Get-CafeDurableHolderSha([byte[]]$Bytes){
 $h=[Security.Cryptography.SHA256]::Create()
 try{[BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
}
function Test-CafeDurableHolderInputNumber($Value,[long]$Minimum,[long]$Maximum){
 return (($Value -is [int] -or $Value -is [long]) -and $Value -ge $Minimum -and $Value -le $Maximum)
}
function Test-CafeDurableHolderInputHash($Value,[int]$Length){
 return ($Value -is [string] -and $Value -cmatch ('\A[a-f0-9]{'+$Length+'}\z') -and $Value -cne ('0'*$Length))
}
function ConvertFrom-CafeDurableHolderPlanReview([string]$Text,[string]$ExpectedSha){
 $utf=[Text.UTF8Encoding]::new($false,$true)
 if($Text.Length -lt 2 -or $Text.Length -gt 4096 -or -not (Test-CafeDurableHolderInputHash $ExpectedSha 64) -or
    (Get-CafeDurableHolderSha ($utf.GetBytes($Text))) -cne $ExpectedSha){throw 'Exact independently reviewed holder-input plan required.'}
 try{$p=ConvertFrom-Json -InputObject $Text -ErrorAction Stop}catch{throw 'Closed durable holder-input plan refused.'}
 if($p -isnot [pscustomobject] -or ($p.PSObject.Properties.Name -join ',') -cne 'schema,capability,sourceSha,runId,artifactId,archiveBytes,archiveSha256,files' -or
    (ConvertTo-Json -InputObject $p -Depth 8 -Compress) -cne $Text -or -not (Test-CafeDurableHolderInputNumber $p.schema 1 1) -or
    $p.capability -isnot [string] -or $p.capability -cne 'DurableInstalledStatusHolderInputReviewV1' -or
    -not (Test-CafeDurableHolderInputHash $p.sourceSha 40) -or
    -not (Test-CafeDurableHolderInputNumber $p.runId 1 ([long]::MaxValue)) -or
    -not (Test-CafeDurableHolderInputNumber $p.artifactId 1 ([long]::MaxValue)) -or
    -not (Test-CafeDurableHolderInputNumber $p.archiveBytes 1 8MB) -or
    -not (Test-CafeDurableHolderInputHash $p.archiveSha256 64) -or $p.files -isnot [array] -or $p.files.Count -ne 3){throw 'Closed durable holder-input plan refused.'}
 $names=@('CafeControlCenterDurableInstalledProof.exe','durable-installed.review.json','durable-host-proof.jsonl')
 $minimum=@(128,2,1);$maximum=@(8MB,16KB,4MB)
 for($i=0;$i -lt $names.Count;$i++){
  $row=$p.files[$i]
  if($row -isnot [pscustomobject] -or ($row.PSObject.Properties.Name -join ',') -cne 'name,bytes,sha256' -or
     $row.name -isnot [string] -or $row.name -cne $names[$i] -or
     -not (Test-CafeDurableHolderInputNumber $row.bytes $minimum[$i] $maximum[$i]) -or
     -not (Test-CafeDurableHolderInputHash $row.sha256 64)){throw 'Closed durable holder-input inventory refused.'}
 }
 return $p
}
function Get-CafeDurableHolderKnownCompanionPins {
 return [ordered]@{'CafeControlCenter.ps1'=@(113793,'2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20')
    'control-center-proof.jsonl'=@(11804,'11ed1fd3402f014a08663b54b968d647dccf2a8269b12d0ae60d1704dcda8024')}
}
function Get-CafeDurableHolderKnownTrustPins {
 return [ordered]@{'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab')
    'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}
}
function Assert-CafeDurableHolderManifestReview([string]$Text){
 if($Text.Length -lt 2 -or $Text.Length -gt 16384){throw 'Durable host manifest refused.'}
 try{$m=ConvertFrom-Json -InputObject $Text -ErrorAction Stop}catch{throw 'Durable host manifest refused.'}
 if($m -isnot [pscustomobject] -or ($m.PSObject.Properties.Name -join ',') -cne 'schema,capability,operationAuthority,controlsEnabled,repository,controller,selectedCompanion,verifierSha256,trustedRootSha256,runtimeProofPolicy,hostClosureSha256' -or
    (ConvertTo-Json -InputObject $m -Depth 10 -Compress) -cne $Text -or -not (Test-CafeDurableHolderInputNumber $m.schema 1 1) -or
    $m.capability -cne 'DurableInstalledActiveSelectionProofOnlyV1' -or $m.operationAuthority -cne 'None' -or
    $m.controlsEnabled -isnot [bool] -or $m.controlsEnabled -or $m.repository -cne 'fabjoncela/Cs-script' -or
    $m.verifierSha256 -cne '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' -or
    $m.trustedRootSha256 -cne '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940' -or
    $m.runtimeProofPolicy -cne 'ExactAuthenticatedActiveSelectionAtCapture' -or
    -not (Test-CafeDurableHolderInputHash $m.hostClosureSha256 64)){throw 'Durable host manifest refused.'}
 $controller='{"version":"2026.12.26.6","sourceSha":"555e0cb0227683f16892f19279eb5c94f964e2f0","exeSha256":"93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894","proofSha256":"2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1"}'
 $companion='{"version":"2026.12.28.3","sourceSha":"70cb16f564936c81d009321f788422ed452706c2","tagObjectSha":"70cb16f564936c81d009321f788422ed452706c2","runId":52342283406,"artifactId":18068249691,"archiveBytes":35781,"archiveSha256":"3bb54b4c9f1fb4cfeb2ab3366f43889658cd359c41584c147b16ccffcfe0177d","companionBytes":113793,"companionSha256":"2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20","proofBytes":11804,"proofSha256":"11ed1fd3402f014a08663b54b968d647dccf2a8269b12d0ae60d1704dcda8024"}'
 if((ConvertTo-Json -InputObject $m.controller -Depth 4 -Compress) -cne $controller -or
    (ConvertTo-Json -InputObject $m.selectedCompanion -Depth 4 -Compress) -cne $companion){throw 'Fixed durable controller/companion identity refused.'}
 return $m
}
function Initialize-CafeDurableHolderFence([string]$Source){
 $utf=[Text.UTF8Encoding]::new($false,$true)
 if((Get-CafeDurableHolderSha ($utf.GetBytes($Source))) -cne '04b391dc8eb819dbf66c01feafa92aafe02d0105e10ec080fa28dc34d1e57e19' -or
    ('CafeLauncher.CenterNative.InstalledSelectionPathFence' -as [type])){throw 'Exact native holder fence unavailable.'}
 Add-Type -TypeDefinition $Source -ErrorAction Stop
}
function Get-CafeDurableHolderHeldHash([IO.FileStream]$File){
 $File.Position=0;$h=[Security.Cryptography.SHA256]::Create()
 try{[BitConverter]::ToString($h.ComputeHash($File)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose();$File.Position=0}
}
function Read-CafeDurableHolderHeldBytes([IO.FileStream]$File,[int]$Maximum){
 if($File.Length -lt 1 -or $File.Length -gt $Maximum){throw 'Bounded durable input unavailable.'}
 $File.Position=0;$buf=[byte[]]::new([int]$File.Length)
 try{for($n=0;$n -lt $buf.Length;$n+=$got){$got=$File.Read($buf,$n,$buf.Length-$n);if($got -lt 1){throw 'Truncated durable input.'}};if($File.ReadByte() -ne -1){throw 'Durable input length changed.'};return ,$buf}
 finally{$File.Position=0}
}
function Assert-CafeDurableHolderDirectory([string]$Directory,[string[]]$Names,$Fence){
 if([IO.Path]::GetFullPath($Directory) -ine $Directory -or -not $Fence.Matches()){throw 'Exact durable input directory unavailable.'}
 $entries=@([IO.Directory]::EnumerateFileSystemEntries($Directory)|ForEach-Object {[IO.Path]::GetFileName($_)})
 if($entries.Count -ne $Names.Count -or @($entries|Where-Object {$_ -cnotin $Names}).Count){throw 'Closed durable input directory inventory refused.'}
}
function Open-CafeDurableHolderExact([string]$Path,$Pin,$Fence){
 $f=[IO.FileStream]::new($Path,'Open','Read','Read')
 try{
  if(-not $Fence.ExactFile($f,$Path) -or $f.Length -ne $Pin[0] -or (Get-CafeDurableHolderHeldHash $f) -cne $Pin[1]){throw 'Exact held durable input differs.'}
  return ,$f
 }catch{$f.Dispose();throw}
}
function Assert-CafeDurableHolderHeld($Bundle){
 foreach($fence in $Bundle.Fences){if(-not $fence.Matches()){throw 'Durable input ancestry changed.'}}
 foreach($name in $Bundle.Pins.Keys){
  $f=$Bundle.Files[$name];$entry=$Bundle.Pins[$name]
  if(-not $entry.Fence.ExactFile($f,$f.Name) -or $f.Length -ne $entry.Pin[0] -or (Get-CafeDurableHolderHeldHash $f) -cne $entry.Pin[1]){throw 'Held durable subject changed.'}
 }
}
function Close-CafeDurableHolderInputs($Bundle){
 if($Bundle){foreach($f in $Bundle.Files.Values){$f.Dispose()};foreach($f in $Bundle.Fences){$f.Dispose()}}
}
function Verify-CafeDurableHolderSubject($Bundle,[string]$Asset,[string]$Proof,[string]$Workflow,[string]$Ref,[string]$Source){
 $gh=$Bundle.Files['gh.exe'].Name;$root=$Bundle.Files['trusted-root.jsonl'].Name
 # Fixed call sites below; no arbitrary caller workflow or subject.
 & $gh attestation verify $Bundle.Files[$Asset].Name --bundle $Bundle.Files[$Proof].Name --custom-trusted-root $root --repo 'fabjoncela/Cs-script' --signer-workflow ('fabjoncela/Cs-script/.github/workflows/'+$Workflow) --signer-digest $Source --source-ref $Ref --source-digest $Source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com 2>$null | Out-Null
 if($LASTEXITCODE){throw 'Independent durable subject proof refused.'}
}
function Open-CafeDurableHolderInputsReview($Plan,[string]$HostDirectory,[string]$CompanionDirectory,[string]$TrustDirectory,[switch]$CombinedHolder){
 # Build candidate input directories (3 and 2 exact files) or already staged
 # separately admitted six-file holder slot. Trust remains a fixed pin.
 $bundle=@{Files=@{};Pins=@{};Fences=[Collections.Generic.List[IDisposable]]::new();Manifest=$null}
 try{
  $pathFenceType='CafeLauncher.CenterNative.InstalledSelectionPathFence' -as [type]
  if(-not $pathFenceType){throw 'Exact native holder fence unavailable.'}
  $hp=[ordered]@{};foreach($row in $Plan.files){$hp[$row.name]=@($row.bytes,$row.sha256)}
  $cp=Get-CafeDurableHolderKnownCompanionPins;$tp=Get-CafeDurableHolderKnownTrustPins
  $hf=$pathFenceType::Hold($HostDirectory);$bundle.Fences.Add($hf)
  if($CombinedHolder){
   if($HostDirectory -ine $CompanionDirectory){throw 'Combined holder directory mismatch.'}
   Assert-CafeDurableHolderDirectory $HostDirectory (@($hp.Keys)+@($cp.Keys)+@('CafeControlCenterDurableStatusHolder.ps1')) $hf
   $cf=$hf
  }else{
   if($HostDirectory -ieq $CompanionDirectory){throw 'Separate candidate input directories required.'}
   $cf=$pathFenceType::Hold($CompanionDirectory);$bundle.Fences.Add($cf)
   Assert-CafeDurableHolderDirectory $HostDirectory @($hp.Keys) $hf
   Assert-CafeDurableHolderDirectory $CompanionDirectory @($cp.Keys) $cf
  }
  $tf=$pathFenceType::Hold($TrustDirectory);$bundle.Fences.Add($tf)
  foreach($item in @(@{Dir=$HostDirectory;Pins=$hp;Fence=$hf},@{Dir=$CompanionDirectory;Pins=$cp;Fence=$cf},@{Dir=$TrustDirectory;Pins=$tp;Fence=$tf})){
   foreach($name in $item.Pins.Keys){
    $pin=$item.Pins[$name];$bundle.Files[$name]=Open-CafeDurableHolderExact (Join-Path $item.Dir $name) $pin $item.Fence
    $bundle.Pins[$name]=@{Pin=$pin;Fence=$item.Fence}
   }
  }
  $sig=Get-AuthenticodeSignature -LiteralPath $bundle.Files['gh.exe'].Name
  if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier signature refused.'}
  Verify-CafeDurableHolderSubject $bundle 'CafeControlCenter.ps1' 'control-center-proof.jsonl' 'cafe-managed-github-release.yml' 'refs/tags/cafe-github-home-v2026.12.28.3' '70cb16f564936c81d009321f788422ed452706c2'
  foreach($name in @('CafeControlCenterDurableInstalledProof.exe','durable-installed.review.json')){
   Verify-CafeDurableHolderSubject $bundle $name 'durable-host-proof.jsonl' 'cafe-control-center-durable-status-build.yml' 'refs/heads/main' $Plan.sourceSha
  }
  $utf=[Text.UTF8Encoding]::new($false,$true)
  $bundle.Manifest=Assert-CafeDurableHolderManifestReview ($utf.GetString((Read-CafeDurableHolderHeldBytes $bundle.Files['durable-installed.review.json'] 16KB)))
  Assert-CafeDurableHolderHeld $bundle
  return $bundle
 }catch{Close-CafeDurableHolderInputs $bundle;throw}
}
