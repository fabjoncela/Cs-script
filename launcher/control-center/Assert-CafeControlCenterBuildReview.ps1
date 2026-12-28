#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$RepositoryRoot,
      [Parameter(Mandatory)][string]$Repository,
      [Parameter(Mandatory)][string]$TagRef,
      [Parameter(Mandatory)][string]$EventSourceSha,
      [Parameter(Mandatory)][string]$ApprovedSourceSha,
      [Parameter(Mandatory)][string]$ApprovedCompanionSha256,
      [Parameter(Mandatory)][string]$Confirmation)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($Repository -cne 'fabjoncela/Cs-script' -or $Confirmation -cne 'BUILD-ONLY-NO-PUBLISH' -or
   $EventSourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or $ApprovedSourceSha -cne $EventSourceSha -or
   $ApprovedCompanionSha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Independent build approval coordinates rejected.'}
if($TagRef -cnotmatch '\Arefs/tags/cafe-github-control-center-v([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})\z'){throw 'Expected exact independent Control Center tag.'}
$version=$Matches[1]
[DateTime]$date=[DateTime]::MinValue
if(-not [DateTime]::TryParseExact($version.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)){throw 'Invalid independent build date.'}
$repo=[IO.Path]::GetFullPath($RepositoryRoot)
if(-not [IO.Directory]::Exists($repo)){throw 'Expected reviewed Git checkout.'}
$git=(Get-Command git.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
function Git-One([string[]]$Arguments){
    $result=@(& $git -C $repo @Arguments)
    if($LASTEXITCODE -ne 0 -or $result.Count -ne 1){throw 'Unexpected reviewed Git identity result.'}
    return [string]$result[0]
}
$head=Git-One @('rev-parse','HEAD')
$tag=Git-One @('rev-parse',($TagRef+'^{commit}'))
if($head -cne $ApprovedSourceSha -or $tag -cne $head){throw 'Checkout, event and approved tag source differ.'}
& $git -C $repo merge-base --is-ancestor $head refs/remotes/origin/main
if($LASTEXITCODE -ne 0){throw 'Tagged source is not on reviewed main.'}
$dirty=@(& $git -C $repo status --porcelain --untracked-files=all)
if($LASTEXITCODE -ne 0 -or $dirty.Count){throw 'Reviewed checkout is not clean.'}
$relative='launcher/control-center/CafeControlCenter.ps1'
$blob=Git-One @('rev-parse',('HEAD:'+$relative))
if($blob -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Unexpected Git companion blob identity.'}
$tree=Git-One @('ls-tree','HEAD','--',$relative)
if($tree -cne ("100644 blob "+$blob+[char]9+$relative)){throw 'Expected ordinary committed companion.'}
# Read binary bytes directly from the committed blob: PowerShell's normal
# pipeline decodes stdout and could silently alter CRLF, BOM or final newline.
$info=[Diagnostics.ProcessStartInfo]::new($git,('cat-file blob '+$blob))
$info.WorkingDirectory=$repo;$info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
$p=[Diagnostics.Process]::Start($info);$memory=[IO.MemoryStream]::new()
try{
    $buffer=[byte[]]::new(8192)
    while(($n=$p.StandardOutput.BaseStream.Read($buffer,0,$buffer.Length)) -gt 0){
        if($memory.Length+$n -gt 128KB){throw 'Committed companion exceeds limit.'}
        $memory.Write($buffer,0,$n)
    }
    if(-not $p.WaitForExit(10000) -or $p.ExitCode -ne 0){throw 'Committed companion blob unavailable.'}
    $bytes=$memory.ToArray()
}finally{$memory.Dispose();$p.Dispose()}
$utf=[Text.UTF8Encoding]::new($false,$true)
$text=$utf.GetString($bytes)
if(-not $text -or $text[0] -eq [char]0xfeff -or $text.Contains([string][char]13)){throw 'Committed companion must be exact canonical UTF-8/LF.'}
$sha=[Security.Cryptography.SHA256]::Create()
try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
if($actual -cne $ApprovedCompanionSha256){throw 'Committed companion digest differs from explicit approval.'}
# Current checkout builder canonicalizes CRLF; prove it sees the exact blob.
$path=Join-Path $repo ($relative.Replace('/','\'))
$local=$utf.GetString([IO.File]::ReadAllBytes($path)).Replace(([string][char]13+[char]10),[string][char]10)
if($local -cne $text){throw 'Checkout companion differs from committed bytes.'}
[pscustomobject]@{Status='BuildOnlyReviewAccepted';Version=$version;SourceSha=$head;Blob=$blob;CompanionSha256=$actual;CompanionBytes=$bytes.Length}
