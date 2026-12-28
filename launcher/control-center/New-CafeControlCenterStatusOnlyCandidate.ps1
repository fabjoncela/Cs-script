#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Build-only status-only subject; never changes canonical .19, bindings or owner state.
function Replace-One([string]$Text,[string]$Old,[string]$New){
    $i=$Text.IndexOf($Old,[StringComparison]::Ordinal)
    if($i -lt 0 -or $Text.IndexOf($Old,$i+$Old.Length,[StringComparison]::Ordinal) -ge 0){throw 'Status-only composition anchor mismatch.'}
    $Text.Substring(0,$i)+$New+$Text.Substring($i+$Old.Length)
}
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Candidate output directory must be new.'}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$temp=Join-Path $parent ('CafeCenterStatusOnlyCandidate-'+[guid]::NewGuid().ToString('N'))
try{
    $module=Import-Module (Join-Path $PSScriptRoot 'CafeCenterCombinedQualificationReview.psm1') -PassThru -DisableNameChecking
    try{$review=& $module {param($r) New-CafeCenterCombinedQualificationReview -OutputDirectory $r} $temp}
    finally{Remove-Module $module}
    if($review.Status -cne 'CombinedSourceReconstructedReviewOnly' -or $review.OperationalBuildAllowed -or $review.ControllerAdmission -cne 'NotAdmitted'){throw 'Unexpected source qualification.'}
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    $next=$encoding.GetString([IO.File]::ReadAllBytes((Join-Path $temp 'CafeControlCenterCombined-ReviewOnly.ps1')))
    $next=Replace-One $next 'param([switch]$NoShow,[hashtable]$LocalActions)' 'param([switch]$NoShow)'
    $next=Replace-One $next 'if(-not $NoShow){throw "Review-only Center source is not installable."};if(-not $NoShow){' 'if(-not $NoShow){'
    $old='$view=New-CafeCenterForm -Root $root -Actions $(if($PSBoundParameters.ContainsKey(''LocalActions'')){$LocalActions}else{@{}}) -ResolveStandaloneActions:(-not $PSBoundParameters.ContainsKey(''LocalActions''))'
    $next=Replace-One $next $old '$view=New-CafeCenterForm -Root $root'
    $old='    param([scriptblock]$Inventory,[hashtable]$Actions=@{},[string]$Root,[switch]$ResolveStandaloneActions)'
    $next=Replace-One $next $old ($old+[string][char]10+'    $Actions=@{};$ResolveStandaloneActions=$false # Status-only candidate never grants an action.')
    $next=Replace-One $next '$form.Text=''Cafe Control Center''' '$form.Text=''Cafe Control Center (status only)'''
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($next,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Status-only source did not parse.'}
    $bytes=$encoding.GetBytes($next)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($bytes.Length -gt 128KB){throw 'Status-only companion exceeds size limit.'}
    if($digest -cne '2e6be2c98435872e89a9f9bcbb258faaf98aa0f697138b8bfdbdf8f732060e20'){throw ('Status-only subject differs: '+$digest+' '+$bytes.Length)}
    $null=[IO.Directory]::CreateDirectory($target)
    $f=[IO.FileStream]::new((Join-Path $target 'CafeControlCenter.ps1'),'CreateNew','Write','None')
    try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
    [pscustomobject]@{Status='NeedsGitHubAttestationStatusOnly';SHA256=$digest;Bytes=$bytes.Length}
}finally{
    $item=Get-Item -LiteralPath $temp -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -match '^CafeCenterStatusOnlyCandidate-[a-f0-9]{32}$' -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $temp -Recurse -Force}
}
