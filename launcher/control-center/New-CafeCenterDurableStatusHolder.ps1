#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ApprovedPlanPath,[Parameter(Mandatory)][string]$ExpectedApprovedPlanSha256,
 [Parameter(Mandatory)][string]$HostArchivePath,[Parameter(Mandatory)][string]$HostDirectory,
 [Parameter(Mandatory)][string]$CompanionDirectory,[Parameter(Mandatory)][string]$TrustDirectory,
 [Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$utf=[Text.UTF8Encoding]::new($false,$true)
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderInputsReview.ps1')
function Read-CafeDurableHolderSource([string]$Path){
 $text=$utf.GetString([IO.File]::ReadAllBytes($Path))
 if(-not $text -or $text[0] -eq [char]0xfeff -or $text -match '\r(?!\n)'){throw 'Noncanonical durable holder source.'}
 return $text.Replace(([string][char]13+[char]10),[string][char]10)
}
function New-CafeDurableHolderSourceReview([string]$Template,[string]$PlanText,[string]$PlanSha,[string]$Inputs,[string]$Diagnostics,[string]$Fence){
 # Pure source composition only. Actual output path creation additionally
 # requires exact archive and real independent proofs in the fixed entry.
 $null=ConvertFrom-CafeDurableHolderPlanReview $PlanText $PlanSha
 if((Get-CafeDurableHolderSha ($utf.GetBytes($Fence))) -cne '04b391dc8eb819dbf66c01feafa92aafe02d0105e10ec080fa28dc34d1e57e19'){throw 'Exact durable native fence unavailable.'}
 $replacement=[ordered]@{
  '__PLAN_B64__'=[Convert]::ToBase64String($utf.GetBytes($PlanText))
  '__PLAN_SHA__'=$PlanSha
  '__INPUTS_B64__'=[Convert]::ToBase64String($utf.GetBytes($Inputs))
  '__DIAGNOSTICS_B64__'=[Convert]::ToBase64String($utf.GetBytes($Diagnostics))
  '__FENCE_B64__'=[Convert]::ToBase64String($utf.GetBytes($Fence))
 }
 foreach($key in $replacement.Keys){
  if(([regex]::Matches($Template,[regex]::Escape($key))).Count -ne 1){throw 'Durable holder composition anchor mismatch.'}
  $Template=$Template.Replace($key,$replacement[$key])
 }
 $tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($Template,[ref]$tokens,[ref]$errors)
 $bytes=$utf.GetBytes($Template)
 if($errors.Count -or $bytes.Length -gt 256KB -or $Template -match '__[A-Z_]+(?:B64|SHA)__'){throw 'Closed durable holder source refused.'}
 return ,$bytes
}
function Assert-CafeDurableHolderArchiveReview($Plan,[IO.FileStream]$Archive){
 if($Archive.Length -ne $Plan.archiveBytes -or (Get-CafeDurableHolderHeldHash $Archive) -cne $Plan.archiveSha256){throw 'Exact numeric durable archive differs.'}
 Add-Type -AssemblyName System.IO.Compression
 $zip=$null
 try{
  $Archive.Position=0;$zip=[IO.Compression.ZipArchive]::new($Archive,[IO.Compression.ZipArchiveMode]::Read,$true)
  if($zip.Entries.Count -ne 3){throw 'Closed durable host ZIP inventory refused.'}
  $seen=@{}
  foreach($entry in $zip.Entries){
   $row=@($Plan.files|Where-Object name -ceq $entry.FullName)
   if($row.Count -ne 1 -or $seen.ContainsKey($entry.FullName) -or $entry.FullName -cne $entry.Name -or
      $entry.Length -ne $row[0].bytes -or ($entry.ExternalAttributes -band 0xf0000000) -notin @(0,(-2147483648)) -or
      ($entry.ExternalAttributes -band 0x410) -ne 0){throw 'Closed durable host ZIP member refused.'}
   $seen[$entry.FullName]=$true
   $f=$entry.Open();$bytes=[byte[]]::new([int]$row[0].bytes)
   try{for($n=0;$n -lt $bytes.Length;$n+=$got){$got=$f.Read($bytes,$n,$bytes.Length-$n);if($got -lt 1){throw 'Truncated durable archive member.'}};if($f.ReadByte() -ne -1){throw 'Unexpected extra durable archive bytes.'}}
   finally{$f.Dispose()}
   if((Get-CafeDurableHolderSha $bytes) -cne $row[0].sha256){throw 'Exact durable archive member differs.'}
  }
 }finally{if($zip){$zip.Dispose()};$Archive.Position=0}
}
# BEGIN BUILD-ONLY ENTRY
# A caller-specified plan is an independent review coordinate, NOT owner or
# execution approval. Require actual signed, held artifacts before creating
# only a new scratch source file, never a shortcut, release or live host run.
if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Windows PowerShell 5.1 holder generation required.'}
$target=[IO.Path]::GetFullPath($OutputDirectory)
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
if($target -ine $OutputDirectory -or [IO.Path]::GetDirectoryName($target) -ine $temp -or
   [IO.Path]::GetFileName($target) -cnotmatch '\ACafeCenterDurableHolderBuild-[a-f0-9]{32}\z' -or
   [IO.Directory]::Exists($target) -or [IO.File]::Exists($target)){throw 'Fresh fixed durable holder scratch output required.'}
foreach($p in @($ApprovedPlanPath,$HostArchivePath,$HostDirectory,$CompanionDirectory,$TrustDirectory)){
 if([IO.Path]::GetFullPath($p) -ine $p){throw 'Canonical holder review inputs required.'}
}
$fence=Read-CafeDurableHolderSource (Join-Path $PSScriptRoot 'native/InstalledSelectionPathFence.cs')
Initialize-CafeDurableHolderFence $fence
$ft='CafeLauncher.CenterNative.InstalledSelectionPathFence' -as [type]
$pf=$null;$af=$null;$planHeld=$null;$archiveHeld=$null;$bundle=$null;$parentFence=$null
try{
 $pf=$ft::Hold([IO.Path]::GetDirectoryName($ApprovedPlanPath));$planHeld=[IO.FileStream]::new($ApprovedPlanPath,'Open','Read','Read')
 if(-not $pf.ExactFile($planHeld,$ApprovedPlanPath)){throw 'Exact approved holder plan unavailable.'}
 $planText=$utf.GetString((Read-CafeDurableHolderHeldBytes $planHeld 4096))
 $plan=ConvertFrom-CafeDurableHolderPlanReview $planText $ExpectedApprovedPlanSha256
 $af=$ft::Hold([IO.Path]::GetDirectoryName($HostArchivePath));$archiveHeld=Open-CafeDurableHolderExact $HostArchivePath @($plan.archiveBytes,$plan.archiveSha256) $af
 Assert-CafeDurableHolderArchiveReview $plan $archiveHeld
 $bundle=Open-CafeDurableHolderInputsReview $plan $HostDirectory $CompanionDirectory $TrustDirectory
 $template=Read-CafeDurableHolderSource (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolder.Template.ps1')
 $inputs=Read-CafeDurableHolderSource (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderInputsReview.ps1')
 $diag=Read-CafeDurableHolderSource (Join-Path $PSScriptRoot 'CafeCenterDurableStatusDiagnosticsReview.psm1')
 $bytes=New-CafeDurableHolderSourceReview $template $planText $ExpectedApprovedPlanSha256 $inputs $diag $fence
 Assert-CafeDurableHolderHeld $bundle
 if(-not $pf.Matches() -or -not $af.Matches() -or -not $pf.ExactFile($planHeld,$ApprovedPlanPath) -or
    -not $af.ExactFile($archiveHeld,$HostArchivePath) -or (Get-CafeDurableHolderHeldHash $planHeld) -cne $ExpectedApprovedPlanSha256 -or
    (Get-CafeDurableHolderHeldHash $archiveHeld) -cne $plan.archiveSha256){throw 'Exact holder review coordinates changed.'}
 $parentFence=$ft::Hold($temp)
 if(-not $parentFence.Matches() -or [IO.Directory]::Exists($target) -or [IO.File]::Exists($target)){throw 'Fresh holder scratch output unavailable.'}
 $null=[IO.Directory]::CreateDirectory($target)
 $out=[IO.FileStream]::new((Join-Path $target 'CafeControlCenterDurableStatusHolder.ps1'),'CreateNew','Write','None')
 try{$out.Write($bytes,0,$bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
 [pscustomobject]@{Status='NeedsSeparateIndependentHolderAttestationAndOwnerAdmission';Sha256=(Get-CafeDurableHolderSha $bytes);Bytes=$bytes.Length;Authority='None'}
}finally{
 Close-CafeDurableHolderInputs $bundle
 foreach($f in @($archiveHeld,$planHeld,$af,$pf,$parentFence)){if($f){$f.Dispose()}}
}
