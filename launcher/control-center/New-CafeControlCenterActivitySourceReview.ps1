#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Future source review only. Preserve canonical .19/.20 companion and hosts.
function Read-Normalized([string]$Leaf){
    $text=[Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $Leaf)))
    if(-not $text -or $text[0] -eq [char]0xfeff -or $text -match '\r(?!\n)'){throw 'Noncanonical review source.'}
    return $text.Replace("`r`n","`n")
}
function Replace-ExactlyOnce([string]$Text,[string]$Needle,[string]$Replacement){
    $first=$Text.IndexOf($Needle,[StringComparison]::Ordinal)
    if($first -lt 0 -or $Text.IndexOf($Needle,$first+$Needle.Length,[StringComparison]::Ordinal) -ge 0){throw 'Activity review source anchor mismatch.'}
    return $Text.Substring(0,$first)+$Replacement+$Text.Substring($first+$Needle.Length)
}
$source=Read-Normalized 'CafeControlCenter.ps1'
$encoding=[Text.UTF8Encoding]::new($false)
$sha=[Security.Cryptography.SHA256]::Create()
try{$digest=[BitConverter]::ToString($sha.ComputeHash($encoding.GetBytes($source))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
if($digest -cne '362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'){throw 'Canonical retained Center changed; review required.'}
$helper=Read-Normalized 'CafeControlCenterActivityProjectionReview.ps1'
$next=Replace-ExactlyOnce $source 'function Get-CafeCenterActivity {' ($helper.TrimEnd()+"`n"+'function Get-CafeCenterActivity {')
$old='    if(-not $data -or (Get-CafeCenterField $data ''Schema'') -ne 1 -or @($data.PSObject.Properties.Name).Count -ne 2){return}'
$new=@'
    if(-not $data -or @($data.PSObject.Properties.Name).Count -ne 2 -or @($data.PSObject.Properties.Name|Where-Object {$_ -cnotin @('Schema','Records')}).Count){return}
    $schema=Get-CafeCenterField $data 'Schema'
    if(($schema -isnot [int] -and $schema -isnot [long]) -or $schema -ne 1){return}
'@
$next=Replace-ExactlyOnce $next $old ($new.Replace("`r`n","`n"))
$next=Replace-ExactlyOnce $next '        if(-not $r -or @($r.PSObject.Properties.Name).Count -ne 6){continue}' '        if(-not $r -or @($r.PSObject.Properties.Name).Count -ne 6 -or @($r.PSObject.Properties.Name|Where-Object {$_ -cnotin @(''Utc'',''Component'',''Action'',''Outcome'',''Stage'',''Build'')}).Count){continue}'
$old='        if($component -cne (Get-CafeCenterActivityComponent $action) -or $outcome -cnotin @(''Confirmed'',''Requested'',''Deferred'',''Blocked'',''Failed'',''Unconfirmed'') -or $stage -cnotin @(''Local request'',''Local result'',''Awaiting verification'',''Local safeguard'',''Verification or permission'')){continue}'
$new='        $expectedComponent=Get-CafeCenterActivityComponent $action'+"`n"+'        if(-not $expectedComponent -or $component -cne $expectedComponent -or -not(Test-CafeCenterActivityProjection $action $outcome $stage)){continue}'
$next=Replace-ExactlyOnce $next $old $new
$old='        $result=Get-CafeCenterActivityResult $Action $Outcome -Failed:$Failed'
$next=Replace-ExactlyOnce $next $old ($old+"`n"+'        if(-not (Test-CafeCenterActivityProjection $Action $result.Outcome $result.Stage)){return $false}')
$next=Replace-ExactlyOnce $next 'if(-not $NoShow){' 'if(-not $NoShow){throw "Review-only Center source is not installable."};if(-not $NoShow){'
$bytes=$encoding.GetBytes($next)
if($bytes.Length -gt 128KB){throw 'Review source exceeds existing companion size ceiling.'}
$tokens=$null;$errors=$null
$null=[Management.Automation.Language.Parser]::ParseInput($next,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Generated Activity review source did not parse.'}
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Review output directory must be new.'}
$null=[IO.Directory]::CreateDirectory($target)
$file=[IO.FileStream]::new((Join-Path $target 'CafeControlCenterActivity-ReviewOnly.ps1'),'CreateNew','Write','None')
try{$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
[pscustomobject]@{Status='SourceReviewOnlyNoAdmission';Bytes=$bytes.Length}
