#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$sha=(git -C $repo rev-parse HEAD)
if($LASTEXITCODE -or $sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected exact Git source.'}
$dirty=@(git -C $repo status --porcelain)
if($LASTEXITCODE -or $dirty.Count){throw 'Build from a clean committed checkout.'}
$launcher=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$markers=[regex]::Matches($launcher,'(?m)^# CAFE_RELEASE=([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})\r?$')
if($markers.Count -ne 1){throw 'Expected one Cafe version.'}
$version=$markers[0].Groups[1].Value
$utf8=[Text.UTF8Encoding]::new($false,$true)
$policy=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSetupReview.psm1') -PassThru -DisableNameChecking
$inputNames=@(& $policy {Get-CafeHomeSetupInventory})
$target=[IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory))
if(Test-Path -LiteralPath $target){throw 'Output directory already exists.'}
$parent=[IO.Path]::GetDirectoryName($target)
for($p=$parent;$p;$p=[IO.Path]::GetDirectoryName($p)){
    $a=[IO.File]::GetAttributes($p)
    if(($a -band [IO.FileAttributes]::ReparsePoint) -or -not ($a -band [IO.FileAttributes]::Directory)){throw 'Invalid review output parent.'}
}
$null=[IO.Directory]::CreateDirectory($target)
$native=Join-Path $target '.review-native'
$managed=Join-Path $repo 'home-remote\managed'
$exe=Join-Path $native 'CafeManagedUpdateHost.exe'
$out=Join-Path $target 'cafe-home-setup-review.zip'
$zip=$null;$file=$null
try{
    $result=& (Join-Path $managed 'native\Build-CafeManagedUpdateHost.ps1') -OutputDirectory $native -ReleaseCandidate
    if($result.Status -cne 'UnsignedReleaseCandidate' -or $result.Executable -ine $exe){throw 'Expected exact review controller build.'}
    Add-Type -AssemblyName System.IO.Compression
    $file=[IO.FileStream]::new($out,'CreateNew','ReadWrite','None')
    $zip=[IO.Compression.ZipArchive]::new($file,[IO.Compression.ZipArchiveMode]::Create,$true)
    foreach($name in $inputNames){
        $bytes=if($name -ceq 'home-setup.json'){
            ,($utf8.GetBytes((ConvertTo-Json -Compress -InputObject ([ordered]@{schema=1;scope='CafeHomeFirstSwitchReview';version=$version;sourceSha=$sha;activationAuthorized=$false}))))
        }else{
            $item=if($name -ceq 'CafeManagedUpdateHost.exe'){$exe}else{Join-Path $managed $name}
            $info=Get-Item -LiteralPath $item
            if($info -isnot [IO.FileInfo] -or ($info.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected Home setup source.'}
            ,([IO.File]::ReadAllBytes($item))
        }
        $entry=$zip.CreateEntry($name,[IO.Compression.CompressionLevel]::Optimal)
        $entry.ExternalAttributes=0
        $stream=$entry.Open()
        try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
    }
}finally{
    if($zip){$zip.Dispose()}
    if($file){$file.Dispose()}
    if([IO.File]::Exists($exe)){[IO.File]::Delete($exe)}
    if([IO.Directory]::Exists($native)){[IO.Directory]::Delete($native,$false)}
}
$archive=[IO.File]::ReadAllBytes($out)
$checked=& $policy {param($bytes,$v,$commit) Read-CafeGitHubHomeSetupArchive $bytes $v $commit} $archive $version $sha
[pscustomobject]@{Status='HomeSetupReviewArchiveNeedsAttestation';Version=$version;SourceSha=$sha;ArchivePath=$out;Files=$checked.Count;ActivationAuthorized=$false}
