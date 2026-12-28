#Requires -Version 5.1
[CmdletBinding()]
param([string]$ExactReviewRoot)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
function Check($Condition,[string]$Message){if(-not $Condition){throw $Message}}
$source=Join-Path $PSScriptRoot 'Repair-Managed-Cafe24_8.ps1'
$err=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$err)
Check (-not $err.Count) 'Repair handoff syntax failed.'
# Parse definitions only, never execute the top-level attended repair in a fixture.
$definitions=$ast.FindAll({param($a)$a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -in @('Get-RepairCoordinates','Get-RepairModulePins','Get-RepairWindowsModulePins','Convert-RepairPinnedWindowsModule')},$false)
Check ($definitions.Count -eq 4) 'Expected closed repair catalog and exact conversion.'
foreach($d in $definitions){. ([scriptblock]::Create($d.Extent.Text))}
$old5=Get-RepairCoordinates '2026.12.24.5';$old6=Get-RepairCoordinates '2026.12.24.6';$new=Get-RepairCoordinates '2026.12.24.8'
Check ($old5.Source -cne $old6.Source -and $new.Source -ceq '8a22583c9fc90ba2295300de1d1a23c18636175c') 'Wrong approved versions.'
$rejected=$false;try{$null=Get-RepairCoordinates '2026.12.24.2'}catch{$rejected=$true};Check $rejected 'Unapproved original version accepted.'
$rejected=$false;try{$null=Get-RepairCoordinates '2026.12.24.7'}catch{$rejected=$true};Check $rejected 'Never-published version accepted.'
$text=[IO.File]::ReadAllText($source)
Check (([regex]::Matches($text,'\[Windows.Forms.MessageBoxButtons\]::YesNo')).Count -eq 1 -and $text.Contains('MessageBoxDefaultButton]::Button2')) 'Expected one default-No consent.'
Check ($text.IndexOf('if($choice -ne [Windows.Forms.DialogResult]::Yes){return}') -lt $text.IndexOf('$gh=Hold-RepairFile') -and $text.IndexOf('$gh=Hold-RepairFile') -lt $text.IndexOf('$module=Import-Module -Name $modulePath')) 'Trust or mutation before consent.'
Check ($text.Contains('ExplicitConsent=$true;Confirm=$false')  -and $text.Contains(".Status -ne 'Valid'")) 'Explicit consent or trust changed.'
Check ($text.Contains('EnrollmentVersion=$old.Version;EnrollmentSourceSha=$old.Source;MinimumVersion=') -and $text.Contains('ExistingEntryNotVerified') -and $text.Contains('DeferredBusy')) 'Missing exact original enrollment or refusal status.'
Check ($text -notmatch 'ExecutionPolicy|runas|Start-Process|Start-Service|Remove-Item|Invoke-Expression|Invoke-WebRequest') 'Unexpected alternate execution or mutation.'
Check ((Get-RepairModulePins).Count -eq 7 -and (Get-RepairWindowsModulePins).Count -eq 7 -and -not @(Compare-Object ((Get-RepairModulePins).Keys|Sort-Object) ((Get-RepairWindowsModulePins).Keys|Sort-Object)).Count) 'Operator closure file set changed.'
$rejected=$false;try{$null=Convert-RepairPinnedWindowsModule ([byte[]]@(65,10)) 'launcher/managed/CafeManagedCoreEntryMaintenance.psm1'}catch{$rejected=$true};Check $rejected 'Unknown raw bytes accepted.'
$rejected=$false;try{$null=Convert-RepairPinnedWindowsModule ([byte[]]@(65,10)) 'unknown.psm1'}catch{$rejected=$true};Check $rejected 'Unknown module accepted.'
function Get-ExactMarkerPattern([string]$Text){
    $errors=$null;$a=[Management.Automation.Language.Parser]::ParseInput($Text,[ref]$null,[ref]$errors)
    if($errors.Count){throw 'Operator parse failed.'}
    $rows=@($a.FindAll({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.StartsWith('(?m)^') -and $n.Value.Contains('CAFE_CORE_ENTRY_MAINTENANCE_V1')},$true))
    if($rows.Count -ne 1){throw 'Expected exact marker regex.'};return $rows[0].Value
}
$markerSource=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeManagedCoreEntryMaintenance.psm1')).Replace("`r`n","`n")
$lfPattern=Get-ExactMarkerPattern $markerSource;$crlfPattern=Get-ExactMarkerPattern ($markerSource.Replace("`n","`r`n"))
Check ($lfPattern -ceq $crlfPattern) 'Current operator marker pattern changes with source line endings.'
foreach($p in @($lfPattern,$crlfPattern)){
    foreach($eol in @("`n","`r`n")){Check (("before"+$eol+'        # CAFE_CORE_ENTRY_MAINTENANCE_V1'+$eol+'after') -cmatch $p) 'Exact marker should verify for both line endings.'}
    foreach($bad in @('prefix # CAFE_CORE_ENTRY_MAINTENANCE_V1','# CAFE_CORE_ENTRY_MAINTENANCE_V1_unapproved','# cafe_core_entry_maintenance_v1')){Check ($bad -cnotmatch $p) 'Unapproved marker accepted.'}
}
'PASS: fixed .5/.6 original coordinates, unpublished/unknown rejection, exact pins, one default-No consent, no execution prior to proof.'
'PASS: fixed marker pattern accepts exact CRLF and LF lines, rejects prefix/suffix/case impostors, and is source-line-ending invariant.'
$build=Join-Path ([IO.Path]::GetTempPath()) ('CafeRepairBuild-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($build)
try{
    $dirs=@((Join-Path $build 'one'),(Join-Path $build 'two'))
    foreach($dir in $dirs){$null=[IO.Directory]::CreateDirectory($dir)}
    foreach($version in @($old5.Version,$old6.Version)){
        foreach($operation in @('Upgrade','Restore')){
            $prefix=if($operation -ceq 'Upgrade'){'Repair'}else{'Restore'}
            $name=$prefix+'-Managed-Cafe-'+$version+'-to-2026.12.24.8.cmd'
            $out=@(foreach($dir in $dirs){$f=Join-Path $dir $name;& (Join-Path $PSScriptRoot 'New-CafeCoreRepairHandoff24_8.ps1') -OriginalSetup $version -Operation $operation -OutputPath $f|Out-Null;$f})
            Check ((Get-FileHash $out[0]).Hash -ceq (Get-FileHash $out[1]).Hash) 'Repair handoff build is not deterministic.'
            $lines=[IO.File]::ReadAllLines($out[0]);$i=[Array]::IndexOf($lines,'# CAFE_REPAIR_PAYLOAD');Check ($i -gt 0) 'Missing repair payload marker.'
            $head=$lines[0..($i-1)] -join "`r`n"
            Check ($head.Contains("-OriginalSetup '$version'") -and ($head.Contains('-Restore') -eq ($operation -ceq 'Restore')) -and $head -notmatch 'ExecutionPolicy|runas|curl|Invoke-WebRequest|%\*') 'Repair handoff startup is not fixed.'
            Check ((($lines[($i+1)..($lines.Length-1)] -join "`n").TrimEnd()) -ceq ($text.Replace("`r`n","`n").TrimEnd())) 'Repair handoff payload changed.'
            foreach($f in $out){[IO.File]::Delete($f)}
        }
    }
    'PASS: four reproducible fixed double-click handoffs, exact version and operation; no runtime script parameters from caller.'
}finally{
    foreach($dir in $dirs){if([IO.Directory]::Exists($dir) -and -not @(Get-ChildItem -LiteralPath $dir -Force).Count){[IO.Directory]::Delete($dir,$false)}}
    if([IO.Directory]::Exists($build) -and -not @(Get-ChildItem -LiteralPath $build -Force).Count){[IO.Directory]::Delete($build,$false)}
}
if(-not $ExactReviewRoot){return}
# Optional exact public artifacts already independently downloaded by release review.
# Reconstruct the operator closure exactly as raw GitHub delivers it; test hash pins,
# native offline proof and native transaction with inert disposable state only.
$folder=Join-Path ([IO.Path]::GetTempPath()) ('CafeExactRepairTrial-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($folder)
$utf=[Text.UTF8Encoding]::new($false);$operator=Join-Path $folder 'operator';$null=[IO.Directory]::CreateDirectory($operator)
$m=$null
try{
    $current=Join-Path $ExactReviewRoot 'Cafe-Core24.8-IndependentReview-2026.12.24'
    $pins=Get-RepairModulePins
    $probe=Join-Path $ExactReviewRoot 'Cafe-CoreRepair24.8-CompanionReview/raw-download-probe'
    $oldRawOperator=$null;$oldWindowsOperator=$null
    foreach($n in $pins.Keys){
        $from=Join-Path (Join-Path $current 'source') $n;$to=Join-Path $operator $n
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
        $downloaded=Join-Path $probe $n
        $raw=if([IO.File]::Exists($downloaded)){[IO.File]::ReadAllBytes($downloaded)}else{$utf.GetBytes([IO.File]::ReadAllText($from).Replace("`r`n","`n"))}
        $bytes=Convert-RepairPinnedWindowsModule $raw $n
        [IO.File]::WriteAllBytes($to,$bytes)
        Check ((Get-FileHash -LiteralPath $to).Hash.ToLowerInvariant() -ceq (Get-RepairWindowsModulePins)[$n] -and (Get-FileHash -LiteralPath $from).Hash -ceq (Get-FileHash -LiteralPath $to).Hash) 'Exact previously tested Windows operator bytes differ.'
        if($n -ceq 'launcher/managed/CafeManagedCoreEntryMaintenance.psm1'){$oldRawOperator=$utf.GetString($raw);$oldWindowsOperator=$utf.GetString($bytes)}
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive=[IO.Compression.ZipFile]::OpenRead((Join-Path $current 'PublicSetup/cafe-core-setup.zip'))
    try{$reader=[IO.StreamReader]::new($archive.GetEntry('launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1').Open());try{$candidate=$reader.ReadToEnd()}finally{$reader.Dispose()}}finally{$archive.Dispose()}
    Check ($candidate -cnotmatch (Get-ExactMarkerPattern $oldRawOperator) -and $candidate -cmatch (Get-ExactMarkerPattern $oldWindowsOperator) -and $candidate -cmatch $lfPattern -and $candidate -cmatch $crlfPattern) 'Expected original raw refusal and exact Windows/fixed marker acceptance not reproduced.'
    'PASS: genuine .24.8 raw LF marker refusal reproduced; independently exact Windows bytes and new explicit pattern accept actual .24.8 CRLF setup marker.'
    $m=Import-Module (Join-Path $operator 'launcher/managed/CafeManagedCoreEntryMaintenance.psm1') -Force -PassThru -DisableNameChecking
    $gh=Join-Path $current 'trust/gh.exe';$tr=Join-Path $current 'trust/trusted-root.jsonl'
    $trust=@{VerifierPath=$gh;TrustedRootPath=$tr;IndependentVerifierSha256='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';IndependentRootSha256='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'}
    $approved=@{}
    foreach($spec in @($old5,$old6,$new)){
        # Folder naming uses Core24.N, not just the final component.
        $p=Join-Path $ExactReviewRoot ('Cafe-Core'+$spec.Version.Substring(5).Replace('12.','')+'-IndependentReview-2026.12.24')
        $path=Join-Path $p 'PublicSetup/cafe-core-setup.zip';$proof=Join-Path $p 'PublicSetup/core-setup-proof.jsonl'
        Check ((Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -ceq $spec.Archive -and (Get-FileHash -LiteralPath $proof).Hash.ToLowerInvariant() -ceq $spec.Proof) 'Exact public setup proof coordinates differ.'
        $args=$trust.Clone();$args.ArchivePath=$path;$args.ProofPath=$proof;$args.Version=$spec.Version;$args.ApprovedSourceSha=$spec.Source
        $approved[$spec.Version]=& $m {param($a,$h) Get-VerifiedEntryMaintenanceSetup $a $h} $args $spec.Archive
    }
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    foreach($spec in @($old5,$old6)){
        $parent=Join-Path $folder ('case-'+$spec.Version);$root=Join-Path $parent 'Managed';$null=[IO.Directory]::CreateDirectory($root)
        $policy=@{Version=$spec.Version;MinimumVersion='2026.12.19.14';ApprovedSourceSha=$spec.Source;IndependentVerifierSha256=$trust.IndependentVerifierSha256;IndependentRootSha256=$trust.IndependentRootSha256}
        $oldPlan=& $m {param($p,$o,$pol,$f) New-EntryMaintenancePlanFromSetup $p $o $pol $f} $parent $owner $policy $approved[$spec.Version]
        $newPlan=& $m {param($p,$o,$pol,$f) New-EntryMaintenancePlanFromSetup $p $o $pol $f} $parent $owner $policy $approved[$new.Version]
        $map=& $m {param($p) Get-EntryMaintenancePlanMap $p} $oldPlan
        foreach($key in $map.Keys){$path=Join-Path $root $key;$null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path));[IO.File]::WriteAllBytes($path,[byte[]]$map[$key])}
        $ctx=& $m {param($r,$o) Get-EntryMaintenanceContext $r $o} $root $owner
        $receipt=& $m {param($r,$o,$h) Get-EntryMaintenanceReceipt $r $o $h $null} $root $owner $oldPlan.Digest
        [IO.File]::WriteAllBytes($ctx.Receipt,$receipt);[IO.File]::WriteAllText($ctx.State,'opaque fixture state');$shortcut=Join-Path $parent 'Cafe.lnk';[IO.File]::WriteAllText($shortcut,'opaque fixture shortcut')
        $stateHash=(Get-FileHash $ctx.State).Hash;$shortcutHash=(Get-FileHash $shortcut).Hash
        $oi=$spec.Version+'|'+$spec.Source+'|'+$spec.Archive;$ni=$new.Version+'|'+$new.Source+'|'+$new.Archive
        $result=& $m {param($c,$a,$b,$oi,$ni) Invoke-EntryMaintenanceTransaction $c $a $b $oi $ni Upgrade {$true} {$true} {param($direction)$true}} $ctx $oldPlan $newPlan $oi $ni
        Check ($result -ceq 'CoreEntryUpgraded') ('Expected genuine setup entry upgrade: '+$result)
        Check ((Get-FileHash (Join-Path $root 'entry/cafe.bat')).Hash.ToLowerInvariant() -ceq $newPlan.Digest) 'Wrong selected entry closure.'
        $result=& $m {param($c,$a,$b,$oi,$ni) Invoke-EntryMaintenanceTransaction $c $a $b $oi $ni Restore {$true} {$true} {param($direction)$true}} $ctx $oldPlan $newPlan $oi $ni
        Check ($result -ceq 'PreviousEntryRestored') 'Expected exact restore.'
        Check ((Get-FileHash (Join-Path $root 'entry/cafe.bat')).Hash.ToLowerInvariant() -ceq $oldPlan.Digest -and (Get-FileHash $ctx.State).Hash -ceq $stateHash -and (Get-FileHash $shortcut).Hash -ceq $shortcutHash) 'Entry, state or shortcut restore mismatch.'
        'PASS: exact '+$spec.Version+' -> .24.8 native verified setup closure and restore in disposable fixture; state and shortcut unchanged.'
    }
}finally{
    if($m){Remove-Module $m -ErrorAction SilentlyContinue}
    # Unique disposable scratch only; reject any path outside intended temp root.
    $full=[IO.Path]::GetFullPath($folder);$tmp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($tmp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -match '^CafeExactRepairTrial-[a-f0-9]{32}$'){Remove-Item -LiteralPath $full -Recurse -Force}
}
