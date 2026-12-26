#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Future source review ONLY: do not replace existing immutable .19 bytes or
# update installer pins. Emit a single self-contained REVIEW source file in a
# fresh scratch directory, not an installable candidate or accepted proof.
function Read-Normalized([string]$Leaf){
    $bytes=[IO.File]::ReadAllBytes((Join-Path $PSScriptRoot $Leaf))
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    if(-not $text -or $text[0] -eq [char]0xfeff -or $text -match '\r(?!\n)'){throw 'Noncanonical review source.'}
    return $text.Replace("`r`n","`n")
}
$source=Read-Normalized 'CafeControlCenter.ps1'
$encoding=[Text.UTF8Encoding]::new($false)
$sha=[Security.Cryptography.SHA256]::Create()
try{$digest=[BitConverter]::ToString($sha.ComputeHash($encoding.GetBytes($source))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
if($digest -cne '362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'){throw 'Canonical retained Center changed; review required.'}
$worker=Read-Normalized 'CafeControlCenterStatusWorker.ps1'
function Replace-ExactlyOnce([string]$Text,[string]$Needle,[string]$Replacement){
    $first=$Text.IndexOf($Needle,[StringComparison]::Ordinal)
    if($first -lt 0 -or $Text.IndexOf($Needle,$first+$Needle.Length,[StringComparison]::Ordinal) -ge 0){throw 'Review source anchor mismatch.'}
    return $Text.Substring(0,$first)+$Replacement+$Text.Substring($first+$Needle.Length)
}
$next=Replace-ExactlyOnce $worker "'Get-CafeCenterVerifiedCoreRuntimeStatus')" "'Get-CafeCenterVerifiedCoreRuntimeStatus','Get-CafeCenterStatusFreshness','ConvertFrom-CafeCenterHomeStatusReceipt','Get-CafeCenterHomeStatusReviewProjection','ConvertFrom-CafeCenterHomeTransportOutput','Read-CafeCenterFixedHomeStatusProcess','Test-CafeCenterHomeTransportMode','Get-CafeCenterHeldHomeStatusReview','Get-CafeCenterIndependentHomeStatusAdmissionReview','Test-CafeCenterIndependentHomeStatusAdmissionReview','Set-CafeCenterRetainedHomeStatusReview')"
$next=Replace-ExactlyOnce $next "            `$rows=@(Get-CafeCenterVerifiedStatus -Root `$root -Now `$time)" "            `$started=[DateTime]::UtcNow.Ticks`n            `$rows=@(Get-CafeCenterVerifiedStatus -Root `$root -Now `$time)`n            if(`$deep){Set-CafeCenterRetainedHomeStatusReview `$rows `$root `$started}"
$next=Replace-ExactlyOnce $next "            # Deep retained proof is attempted only for a verified Core entry.`n            # Home standalone/controller proof adapter remains independently reviewed." "            # Deep proof remains separated by mode; Home has no admitted controller yet."
$parts=@((Read-Normalized 'CafeControlCenterHomeStatusConsumerReview.ps1'),(Read-Normalized 'CafeControlCenterHomeStatusTransportReview.ps1'),(Read-Normalized 'CafeControlCenterHomeStatusWorkerReview.ps1'),$next)
$future=Replace-ExactlyOnce $source $worker ($parts -join "`n")
$future=Replace-ExactlyOnce $future 'if(-not $NoShow){' 'if(-not $NoShow){throw "Review-only Center source is not installable."};if(-not $NoShow){'
$bytes=$encoding.GetBytes($future)
if($bytes.Length -gt 128KB){throw 'Review source exceeds existing companion size ceiling.'}
$tokens=$null;$errors=$null
$null=[Management.Automation.Language.Parser]::ParseInput($future,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Generated review source did not parse.'}
$target=[IO.Path]::GetFullPath($OutputDirectory)
if(Test-Path -LiteralPath $target){throw 'Review output directory must be new.'}
$null=[IO.Directory]::CreateDirectory($target)
$file=[IO.FileStream]::new((Join-Path $target 'CafeControlCenterHomeStatus-ReviewOnly.ps1'),'CreateNew','Write','None')
try{$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
[pscustomobject]@{Status='SourceReviewOnlyNoAdmission';Bytes=$bytes.Length}
