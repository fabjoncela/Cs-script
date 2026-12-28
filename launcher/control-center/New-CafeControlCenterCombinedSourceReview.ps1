#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Fixed composition from exact historical retained source. No caller source,
# metadata, pin, executable or launch accepted.
function Read-Normalized([string]$Path){
    $text=[Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($Path))
    if(-not $text -or $text[0] -eq [char]0xfeff -or $text -match '\r(?!\n)'){throw 'Noncanonical review source.'}
    return $text.Replace(([string][char]13+[char]10),[string][char]10)
}
function Replace-ExactlyOnce([string]$Text,[string]$Needle,[string]$Replacement){
    $first=$Text.IndexOf($Needle,[StringComparison]::Ordinal)
    if($first -lt 0 -or $Text.IndexOf($Needle,$first+$Needle.Length,[StringComparison]::Ordinal) -ge 0){throw 'Combined review source anchor mismatch.'}
    return $Text.Substring(0,$first)+$Replacement+$Text.Substring($first+$Needle.Length)
}
function Read-Region([string]$Text,[string]$Begin,[string]$End){
    $first=$Text.IndexOf($Begin,[StringComparison]::Ordinal)
    if($first -lt 0 -or $Text.IndexOf($Begin,$first+$Begin.Length,[StringComparison]::Ordinal) -ge 0){throw 'Ambiguous review region start.'}
    $last=$Text.IndexOf($End,[StringComparison]::Ordinal)
    if($last -le $first -or $Text.IndexOf($End,$last+$End.Length,[StringComparison]::Ordinal) -ge 0){throw 'Ambiguous review region end.'}
    return $Text.Substring($first,$last-$first)
}
$base=Read-Normalized (Join-Path $PSScriptRoot 'CafeControlCenter.ps1')
$encoding=[Text.UTF8Encoding]::new($false)
$sha=[Security.Cryptography.SHA256]::Create()
try{$digest=[BitConverter]::ToString($sha.ComputeHash($encoding.GetBytes($base))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
if($digest -cne '362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'){throw 'Canonical retained Center changed; review required.'}
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Review output directory must be new.'}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$temp=Join-Path $parent ('CafeCenterCombinedSource-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($temp)
try{
    $activityDir=Join-Path $temp 'activity';$statusDir=Join-Path $temp 'status'
    $activityBuild=& (Join-Path $PSScriptRoot 'New-CafeControlCenterActivitySourceReview.ps1') -OutputDirectory $activityDir
    $statusBuild=& (Join-Path $PSScriptRoot 'New-CafeControlCenterHomeStatusSourceReview.ps1') -OutputDirectory $statusDir
    if($activityBuild.Status -cne 'SourceReviewOnlyNoAdmission' -or $statusBuild.Status -cne 'SourceReviewOnlyNoAdmission'){throw 'Unexpected source admission.'}
    $activity=Read-Normalized (Join-Path $activityDir 'CafeControlCenterActivity-ReviewOnly.ps1')
    $status=Read-Normalized (Join-Path $statusDir 'CafeControlCenterHomeStatus-ReviewOnly.ps1')
    $guard='if(-not $NoShow){throw "Review-only Center source is not installable."};if(-not $NoShow){'
    $oldGuard='if(-not $NoShow){'
    $oldActivity=Read-Region $base 'function Get-CafeCenterActivityComponent(' '# BEGIN SHARED STATUSPROVIDER'
    $newActivity=Read-Region $activity 'function Get-CafeCenterActivityComponent(' '# BEGIN SHARED STATUSPROVIDER'
    $oldStatus=Read-Region $base '# BEGIN SHARED STATUSWORKER' '# END SHARED STATUSWORKER'
    $newStatus=Read-Region $status '# BEGIN SHARED STATUSWORKER' '# END SHARED STATUSWORKER'
    # Require exact reconstruction outside both nonoverlapping regions.
    if((Replace-ExactlyOnce (Replace-ExactlyOnce $activity $newActivity $oldActivity) $guard $oldGuard) -cne $base -or
       (Replace-ExactlyOnce (Replace-ExactlyOnce $status $newStatus $oldStatus) $guard $oldGuard) -cne $base){throw 'Review source escaped its fixed region.'}
    $next=Replace-ExactlyOnce (Replace-ExactlyOnce $base $oldActivity $newActivity) $oldStatus $newStatus
    # Import only exact reviewed nonexecuting eligibility functions. The
    # source also contains an operational handoff; never compile that part.
    $repair=Read-Normalized (Join-Path $PSScriptRoot 'CafeControlCenterCore46RepairReview.ps1')
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$repairDigest=[BitConverter]::ToString($sha.ComputeHash($encoding.GetBytes($repair))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($repairDigest -cne '45900c5950a9f1efa8389528371c787dce10d981db903378396f63f2b38905e7'){throw 'Core eligibility source changed; review required.'}
    $tokens=$null;$errors=$null
    $repairAst=[Management.Automation.Language.Parser]::ParseInput($repair,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Core eligibility source did not parse.'}
    $eligibleNames=@('Get-CafeCenterCore46RepairCatalog','Test-CafeCenterCore46RepairPlan','Test-CafeCenterCore46RepairCmdLiteral','Test-CafeCenterCore46RepairDirectory','Get-CafeCenterCore46RepairEligibility')
    $statements=@($repairAst.EndBlock.Statements)
    if($statements.Count -ne 10){throw 'Unexpected Core repair source closure.'}
    $eligibility=@()
    for($i=0;$i -lt $eligibleNames.Count;$i++){
        if($statements[$i] -isnot [Management.Automation.Language.FunctionDefinitionAst] -or $statements[$i].Name -cne $eligibleNames[$i]){throw 'Unexpected eligibility function.'}
        $eligibility+= $statements[$i].Extent.Text
    }
    $prefix=($eligibility -join [string][char]10)+[string][char]10
    $next=Replace-ExactlyOnce $next 'function Start-CafeCenterStatusJob(' ($prefix+'function Start-CafeCenterStatusJob(')
    $old='''Set-CafeCenterRetainedHomeStatusReview'')'
    $new=$old.Substring(0,$old.Length-1)+','+ (($eligibleNames|ForEach-Object {"'"+$_+"'"}) -join ',')+')'
    $next=Replace-ExactlyOnce $next $old $new
    $old='            $rows'
    # Exact worker return position, not arbitrary UI or status rows.
    $needle=$old+[string][char]10+'        }.ToString()).AddArgument($Root).AddArgument($Now).AddArgument([bool]$IncludeRetainedProof)'
    $review=@(
        '            if($deep -and $rows.Count -eq 1 -and $rows[0].Id -ceq ''cafe'' -and $rows[0].ReasonCode -ceq ''CoreRuntimeVerified''){',
        '                $eligible=Get-CafeCenterCore46RepairEligibility $root',
        '                $wording=if($eligible -ceq ''Core46RepairEligible''){''Exact entry eligible''}elseif($eligible -ceq ''CoreRepairRecoveryRequired''){''Recovery required''}else{''Unavailable''}',
        '                $rows[0].Health += ''; Core repair eligibility (review only): ''+$wording',
        '            }'
    ) -join [string][char]10
    $next=Replace-ExactlyOnce $next $needle ($review+[string][char]10+$needle)
    # Existing deep verification footer button, no new action or permission.
    $old='            $header.Text=if($deep){''Checking retained Core proof...''}else{''Checking local components...''}'
    $next=Replace-ExactlyOnce $next $old ('            $header.Text=if($deep){if($deepButton.Text -ceq ''Verify Home versions''){''Checking retained Home proof...''}else{''Checking retained Core proof...''}}else{''Checking local components...''}')
    $old='                $deepButton.Visible=($ui.Rows.Count -eq 1 -and $ui.Rows[0].PSObject.Properties[''ReasonCode''] -and @(''CoreEntryVerified'',''CoreRuntimeVerified'') -ccontains [string]$ui.Rows[0].ReasonCode)'
    $new=@(
        '                $coreDeep=($ui.Rows.Count -eq 1 -and $ui.Rows[0].PSObject.Properties[''ReasonCode''] -and @(''CoreEntryVerified'',''CoreRuntimeVerified'') -ccontains [string]$ui.Rows[0].ReasonCode)',
        '                $homeDeep=($ui.Rows.Count -eq 4 -and ($ui.Rows.Id -join '','') -ceq ''cafe,agent,controller,starter'' -and $ui.Rows[0].PSObject.Properties[''ReasonCode''] -and @(''HomeRuntimeUnverified'',''HomeRuntimeVerified'') -ccontains [string]$ui.Rows[0].ReasonCode)',
        '                $deepButton.Text=if($homeDeep){''Verify Home versions''}else{''Verify Core version''}',
        '                $deepButton.AccessibleName=if($homeDeep){''Verify retained Home runtime version''}else{''Verify retained Core runtime version''}',
        '                $deepButton.Visible=($coreDeep -or $homeDeep)'
    ) -join [string][char]10
    $next=Replace-ExactlyOnce $next $old $new
    $next=Replace-ExactlyOnce $next $oldGuard $guard
    $bytes=$encoding.GetBytes($next)
    if($bytes.Length -gt 128KB){throw 'Combined source exceeds companion size ceiling.'}
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($next,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Combined source did not parse.'}
    $null=[IO.Directory]::CreateDirectory($target)
    $f=[IO.FileStream]::new((Join-Path $target 'CafeControlCenterCombined-ReviewOnly.ps1'),'CreateNew','Write','None')
    try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
    [pscustomobject]@{Status='SourceReviewOnlyNoAdmission';Bytes=$bytes.Length}
}finally{
    $item=Get-Item -LiteralPath $temp -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CafeCenterCombinedSource-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $temp -Recurse -Force}
}
