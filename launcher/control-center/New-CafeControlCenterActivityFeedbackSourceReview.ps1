#Requires -Version 5.1
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Future source-review only. No change to canonical .19 or previously
# reconstructed #389/#392 combined subject. Never reuse their proof for this.
function Replace-ExactlyOnce([string]$Text,[string]$Old,[string]$New){
    $at=$Text.IndexOf($Old,[StringComparison]::Ordinal)
    if($at -lt 0 -or $Text.IndexOf($Old,$at+$Old.Length,[StringComparison]::Ordinal) -ge 0){throw 'Activity feedback anchor differs.'}
    return $Text.Substring(0,$at)+$New+$Text.Substring($at+$Old.Length)
}
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Review output directory must be new.'}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$temp=Join-Path $parent ('CafeCenterActivityFeedbackSource-'+[guid]::NewGuid().ToString('N'))
try{
    $built=& (Join-Path $PSScriptRoot 'New-CafeControlCenterCombinedSourceReview.ps1') -OutputDirectory $temp
    if($built.Status -cne 'SourceReviewOnlyNoAdmission' -or $built.Bytes -ne 113945){throw 'Exact combined review source required.'}
    $path=Join-Path $temp 'CafeControlCenterCombined-ReviewOnly.ps1';$bytes=[IO.File]::ReadAllBytes($path)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($digest -cne '0cf5af629c0f2ef86026ef1f8b8956891e5b02030fb105ecc6b6b867d4e5d015'){throw 'Exact combined review digest differs.'}
    $utf=[Text.UTF8Encoding]::new($false,$true);$text=$utf.GetString($bytes)
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
    $show=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Show-CafeCenterActivity'})
    if($errors.Count -or $show.Count -ne 1){throw 'Exact Activity dialog source missing.'}
    $replacement=$utf.GetString([IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'CafeControlCenterActivityDialogFeedbackReview.txt'))).Replace(([string][char]13+[char]10),[string][char]10).TrimEnd([char]10)
    $next=Replace-ExactlyOnce $text $show[0].Extent.Text $replacement
    $tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($next,[ref]$tokens,[ref]$errors)
    $out=$utf.GetBytes($next)
    if($errors.Count -or $out.Length -gt 128KB){throw 'Invalid Activity feedback review source.'}
    $null=[IO.Directory]::CreateDirectory($target)
    $f=[IO.FileStream]::new((Join-Path $target 'CafeControlCenterActivityFeedback-ReviewOnly.ps1'),'CreateNew','Write','None')
    try{$f.Write($out,0,$out.Length);$f.Flush($true)}finally{$f.Dispose()}
    [pscustomobject]@{Status='SourceReviewOnlyNoAdmission';Bytes=$out.Length}
}finally{
    $i=Get-Item -LiteralPath $temp -ErrorAction SilentlyContinue
    if($i -and $i.Parent.FullName.TrimEnd('\') -ieq $parent -and $i.Name -match '^CafeCenterActivityFeedbackSource-[a-f0-9]{32}$' -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $temp -Recurse -Force}
}
