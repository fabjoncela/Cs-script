#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ExactOperatorSource)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
function Check($Condition,[string]$Message){if(-not $Condition){throw $Message}}
$source=Join-Path $PSScriptRoot 'Repair-Managed-Cafe27_3.ps1'
$err=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$err)
Check (-not $err.Count) 'Repair handoff syntax failed.'
# Parse definitions only, never execute the top-level attended repair in a fixture.
$definitions=$ast.FindAll({param($a)$a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -in @('Get-RepairCoordinates','Get-RepairModulePins','Get-RepairWindowsModulePins','Convert-RepairPinnedWindowsModule','Copy-RepairBoundedBytes')},$false)
Check ($definitions.Count -eq 5) 'Expected closed repair catalog and exact conversion.'
foreach($d in $definitions){. ([scriptblock]::Create($d.Extent.Text))}
$old=Get-RepairCoordinates '2026.12.26.10';$new=Get-RepairCoordinates '2026.12.27.3'
Check ($old.Source -ceq 'd02cce218c6dd93d3a8d885b1a891c10ec77b261' -and $new.Source -ceq '0b714a60df57955614bf17aba59e5b1bd0802832') 'Wrong approved source.'
Check ($old.Archive -ceq '2fc683c87506e6fc71632ed666589ddcc185635eeeb5b3e3185aef97ff82dd05' -and $old.Proof -ceq '0db1cdd7e39d2ef5596a62c1ee97320674792f70830010d0c70d3881f1a0250b' -and
    $new.Archive -ceq '2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154' -and $new.Proof -ceq 'e5782bf84918e3cfc5ced3fb5b9532af9bd008102a0c691dbc9043a4648403c4') 'Wrong approved public bytes.'
foreach($v in '2026.12.24.6','2026.12.27.1','2026.12.27.4'){
    $rejected=$false;try{$null=Get-RepairCoordinates $v}catch{$rejected=$true};Check $rejected 'Unapproved coordinates accepted.'
}
$text=[IO.File]::ReadAllText($source)
Check (([regex]::Matches($text,'\[Windows.Forms.MessageBoxButtons\]::YesNo')).Count -eq 1 -and $text.Contains('MessageBoxDefaultButton]::Button2')) 'Expected one default-No consent.'
$decline=$text.IndexOf('if($choice -ne [Windows.Forms.DialogResult]::Yes){Write-RepairPhase ''Declined'';return}')
Check ($decline -gt 0 -and $decline -lt $text.IndexOf('$gh=Hold-RepairFile') -and $text.IndexOf('$gh=Hold-RepairFile') -lt $text.IndexOf('$module=Import-Module -Name $modulePath')) 'Trust or mutation before consent.'
Check ($text.Contains('ExplicitConsent=$true;Confirm=$false')  -and $text.Contains(".Status -ne 'Valid'")) 'Explicit consent or trust changed.'
Check ($text.Contains('EnrollmentVersion=$old.Version;EnrollmentSourceSha=$old.Source;MinimumVersion=') -and $text.Contains('ExistingEntryNotVerified') -and $text.Contains('DeferredBusy')) 'Missing exact original enrollment or refusal status.'
Check ($text -notmatch 'ExecutionPolicy|runas|Start-Process|Start-Service|Remove-Item|Invoke-Expression|Invoke-WebRequest|Add-Type -Language|\[IO.File\]::Delete|\[IO.Directory\]::Delete') 'Unexpected alternate execution or mutation.'
Check ($text.Contains('--output - ') -and -not $text.Contains('--output $target') -and $text.Contains("'CreateNew','ReadWrite','Read'")) 'Download must write only to held new file.'
Check ($text.Contains('[Reflection.Assembly]::Load($bytes)') -and $text.Contains('CAFE_REPAIR_NATIVE_SHA256') -and $text.Contains('Assert-RepairClosure')) 'Missing embedded native proof or exact closure.'
$in=[IO.MemoryStream]::new([byte[]]@(1,2,3));$out=[IO.MemoryStream]::new()
try{Check ((Copy-RepairBoundedBytes $in $out 3) -eq 3 -and $out.Length -eq 3) 'Exact bounded stream failed.'}finally{$in.Dispose();$out.Dispose()}
$in=[IO.MemoryStream]::new([byte[]]@(1,2,3,4));$out=[IO.MemoryStream]::new()
try{$rejected=$false;try{$null=Copy-RepairBoundedBytes $in $out 3}catch{$rejected=$true};Check ($rejected -and $out.Length -eq 0) 'Over-limit stream wrote bytes.'}finally{$in.Dispose();$out.Dispose()}
Check ((Get-RepairModulePins).Count -eq 7 -and (Get-RepairWindowsModulePins).Count -eq 7 -and -not @(Compare-Object ((Get-RepairModulePins).Keys|Sort-Object) ((Get-RepairWindowsModulePins).Keys|Sort-Object)).Count) 'Operator closure file set changed.'
$rejected=$false;try{$null=Convert-RepairPinnedWindowsModule ([byte[]]@(65,10)) 'launcher/managed/CafeManagedCoreEntryMaintenance.psm1'}catch{$rejected=$true};Check $rejected 'Unknown raw bytes accepted.'
$rejected=$false;try{$null=Convert-RepairPinnedWindowsModule ([byte[]]@(65,10)) 'unknown.psm1'}catch{$rejected=$true};Check $rejected 'Unknown module accepted.'
function Get-ExactMarkerPattern([string]$Text){
    $errors=$null;$a=[Management.Automation.Language.Parser]::ParseInput($Text,[ref]$null,[ref]$errors)
    if($errors.Count){throw 'Operator parse failed.'}
    $rows=@($a.FindAll({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.StartsWith('(?m)^') -and $n.Value.Contains('CAFE_CORE_ENTRY_MAINTENANCE_V1')},$true))
    if($rows.Count -ne 1){throw 'Expected exact marker regex.'};return $rows[0].Value
}
$operatorRoot=[IO.Path]::GetFullPath($ExactOperatorSource)
$operatorCommit=& git -C $operatorRoot rev-parse HEAD
Check ($LASTEXITCODE -eq 0 -and $operatorCommit -ceq '66a2d5ee8e6fbfed61bae6178e26dae0fb999109') 'Exact tested operator checkout required.'
$utf=[Text.UTF8Encoding]::new($false,$true)
$rawPins=Get-RepairModulePins;$windowsPins=Get-RepairWindowsModulePins
foreach($n in $rawPins.Keys){
    # Git checkout CRLF is the tested import image; exact raw LF reconstructed and pinned.
    $win=[IO.File]::ReadAllBytes((Join-Path $operatorRoot $n))
    $raw=$utf.GetBytes($utf.GetString($win).Replace("`r`n","`n"))
    $converted=Convert-RepairPinnedWindowsModule $raw $n
    [byte[]]$actual=$win
    Check ([Convert]::ToBase64String([byte[]]$converted) -ceq [Convert]::ToBase64String($actual)) 'Hosted Windows checkout differs from exact pinned import.'
}
$markerSource=[IO.File]::ReadAllText((Join-Path $operatorRoot 'launcher/managed/CafeManagedCoreEntryMaintenance.psm1')).Replace("`r`n","`n")
$lfPattern=Get-ExactMarkerPattern $markerSource;$crlfPattern=Get-ExactMarkerPattern ($markerSource.Replace("`n","`r`n"))
Check ($lfPattern -ceq $crlfPattern) 'Current operator marker pattern changes with source line endings.'
foreach($p in @($lfPattern,$crlfPattern)){
    foreach($eol in @("`n","`r`n")){Check (("before"+$eol+'        # CAFE_CORE_ENTRY_MAINTENANCE_V1'+$eol+'after') -cmatch $p) 'Exact marker should verify for both line endings.'}
    foreach($bad in @('prefix # CAFE_CORE_ENTRY_MAINTENANCE_V1','# CAFE_CORE_ENTRY_MAINTENANCE_V1_unapproved','# cafe_core_entry_maintenance_v1')){Check ($bad -cnotmatch $p) 'Unapproved marker accepted.'}
}
'PASS: fixed .26.10 original coordinates, unpublished/unknown rejection, exact pins, one default-No consent, no execution prior to proof.'
'PASS: fixed marker pattern accepts exact CRLF and LF lines, rejects prefix/suffix/case impostors, and is source-line-ending invariant.'
$build=Join-Path ([IO.Path]::GetTempPath()) ('CafeRepairBuild-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($build)
$dirs=@();$helper=Join-Path $build 'CafeCoreRepairPathFence27_3.dll'
try{
    $helper=Join-Path $build 'CafeCoreRepairPathFence27_3.dll'
    $pin=(& (Join-Path $PSScriptRoot 'New-CafeCoreRepairNativeFence27_3.ps1') -OutputPath $helper).Hash.ToLowerInvariant()
    $native=[IO.File]::ReadAllBytes($helper)
    $expanded=$text.Replace('CAFE_REPAIR_NATIVE_SHA256',$pin).Replace('CAFE_REPAIR_NATIVE_BASE64',[Convert]::ToBase64String($native))
    $parsed=$null;$a=[Management.Automation.Language.Parser]::ParseInput($expanded,[ref]$null,[ref]$parsed)
    Check (-not $parsed.Count) 'Embedded wrapper parse failed.'
    $init=@($a.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Initialize-RepairNativeFence'},$false))
    Check ($init.Count -eq 1) 'Missing exact embedded native initialization.'
    . ([scriptblock]::Create($init[0].Extent.Text));Initialize-RepairNativeFence
    $rejected=$false;try{Initialize-RepairNativeFence}catch{$rejected=$true};Check $rejected 'Preexisting native helper accepted.'
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl=[Security.AccessControl.DirectorySecurity]::new();$acl.SetAccessRuleProtection($true,$false)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($owner,'FullControl','ContainerInherit, ObjectInherit','None','Allow'))
    $root=Join-Path $build 'native';$leaf=Join-Path $root 'known.bin';$moved=Join-Path $build 'moved';$reserved=Join-Path $root 'optional.psm1'
    $parentFence=[CafeLauncher.CoreRepairNative.RepairPathFence]::Hold($build)
    $fence=$null;$reservedFence=$null;$writer=$null;$bridge=$null;$read=$null
    try{
        $fence=$parentFence.CreateChild($root,$acl.GetSecurityDescriptorBinaryForm())
        # Exercise replacement immediately on the exact original FILE_CREATE
        # handle, before any independent pathname-based inspection.
        $rejected=$false;try{[IO.Directory]::Move($root,$moved);$null=[IO.Directory]::CreateDirectory($root)}catch{$rejected=$true}
        Check ($rejected -and $fence.Matches() -and -not [IO.Directory]::Exists($moved)) 'Created native directory permitted ordinary replacement.'
        $rejected=$false;try{$collision=$parentFence.CreateChild($root,$acl.GetSecurityDescriptorBinaryForm());$collision.Dispose()}catch{$rejected=$true};Check $rejected 'Existing directory collision accepted.'
        $reservedFence=$fence.CreateChild($reserved,$acl.GetSecurityDescriptorBinaryForm())
        $rejected=$false;try{[IO.Directory]::Delete($reserved,$false)}catch{$rejected=$true}
        Check ($rejected -and $reservedFence.Matches() -and -not (Test-Path -LiteralPath $reserved -PathType Leaf)) 'Held optional import sentinel could become a leaf.'
        $writer=[IO.FileStream]::new($leaf,'CreateNew','ReadWrite','Read');$id=$fence.FileIdentity($writer,$leaf)
        $writer.WriteByte(65);$writer.Flush($true)
        $rejected=$false;try{$foreign=[IO.FileStream]::new($leaf,'CreateNew','Write','None');$foreign.Dispose()}catch{$rejected=$true};Check $rejected 'Existing leaf could be replaced.'
        $bridge=[IO.FileStream]::new($leaf,'Open','Read','ReadWrite');Check ($fence.FileIdentity($bridge,$leaf) -ceq $id) 'Bridge identity differs.'
        $writer.Dispose();$writer=$null
        $read=[IO.FileStream]::new($leaf,'Open','Read','Read');$bridge.Dispose();$bridge=$null
        Check ($fence.ExactFile($read,$leaf) -and $fence.FileIdentity($read,$leaf) -ceq $id -and $read.ReadByte() -eq 65) 'Held exact leaf changed.'
        $rejected=$false;try{$other=[IO.FileStream]::new($leaf,'Open','Write','ReadWrite');$other.Dispose()}catch{$rejected=$true};Check $rejected 'Held leaf permits foreign write.'
        $rejected=$false;try{[IO.Directory]::Move($root,$moved)}catch{$rejected=$true};Check ($rejected -and $fence.Matches()) 'Held ancestor permitted rename.'
        Check (-not $fence.ExactFile($read,(Join-Path $root 'foreign.bin'))) 'Foreign leaf accepted.'
    }finally{
        if($read){$read.Dispose()};if($bridge){$bridge.Dispose()};if($writer){$writer.Dispose()}
        if($reservedFence){$reservedFence.Dispose()};if($fence){$fence.Dispose()};$parentFence.Dispose()
        # Fixture-only known inert paths, never the operational scratch.
        if([IO.File]::Exists($leaf)){[IO.File]::Delete($leaf)}
        if([IO.Directory]::Exists($reserved)){[IO.Directory]::Delete($reserved,$false)}
        if([IO.Directory]::Exists($root)){[IO.Directory]::Delete($root,$false)}
    }
    'PASS: embedded exact native helper, create-new collisions, transition identity, leaf write and ancestor rename refusal.'
    $dirs=@((Join-Path $build 'one'),(Join-Path $build 'two'))
    foreach($dir in $dirs){$null=[IO.Directory]::CreateDirectory($dir)}
    foreach($version in @($old.Version)){
        foreach($operation in @('Upgrade','Restore')){
            $prefix=if($operation -ceq 'Upgrade'){'Repair'}else{'Restore'}
            $name=$prefix+'-Managed-Cafe-'+$version+'-to-2026.12.27.3.cmd'
            $out=@(foreach($dir in $dirs){$f=Join-Path $dir $name;& (Join-Path $PSScriptRoot 'New-CafeCoreRepairHandoff27_3.ps1') -OriginalSetup $version -Operation $operation -OutputPath $f -NativeHelperPath $helper -IndependentNativeHelperSha256 $pin|Out-Null;$f})
            Check ((Get-FileHash $out[0]).Hash -ceq (Get-FileHash $out[1]).Hash) 'Repair handoff build is not deterministic.'
            $lines=[IO.File]::ReadAllLines($out[0]);$i=[Array]::IndexOf($lines,'# CAFE_REPAIR_PAYLOAD');Check ($i -gt 0) 'Missing repair payload marker.'
            $head=$lines[0..($i-1)] -join "`r`n"
            Check ($head.Contains("-OriginalSetup '$version'") -and ($head.Contains('-Restore') -eq ($operation -ceq 'Restore')) -and $head -notmatch 'ExecutionPolicy|runas|curl|Invoke-WebRequest|%\*') 'Repair handoff startup is not fixed.'
            Check ((($lines[($i+1)..($lines.Length-1)] -join "`n").TrimEnd()) -ceq ($expanded.Replace("`r`n","`n").TrimEnd())) 'Repair handoff payload changed.'
            foreach($f in $out){[IO.File]::Delete($f)}
        }
    }
    'PASS: two reproducible fixed double-click handoffs, exact version and operation; no runtime script parameters from caller.'
}finally{
    if([IO.File]::Exists($helper)){[IO.File]::Delete($helper)}
    foreach($dir in $dirs){if([IO.Directory]::Exists($dir) -and -not @(Get-ChildItem -LiteralPath $dir -Force).Count){[IO.Directory]::Delete($dir,$false)}}
    if([IO.Directory]::Exists($build) -and -not @(Get-ChildItem -LiteralPath $build -Force).Count){[IO.Directory]::Delete($build,$false)}
}
