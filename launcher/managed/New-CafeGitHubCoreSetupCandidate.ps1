#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory,
      [ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$CorePackageVersion)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$sha=(git -C $repo rev-parse HEAD)
if($LASTEXITCODE -or $sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected one exact source commit.'}
$dirty=@(git -C $repo status --porcelain)
if($LASTEXITCODE -or $dirty.Count){throw 'Build from a clean, committed checkout.'}
$launcher=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$marks=[regex]::Matches($launcher,'(?m)^# CAFE_RELEASE=([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})\r?$')
if($marks.Count -ne 1){throw 'Expected exactly one Cafe release marker.'}
$version=$marks[0].Groups[1].Value
if($CorePackageVersion){
    if([version]$CorePackageVersion -le [version]$version){throw 'The Core setup version must be newer than the source launcher.'}
    $version=$CorePackageVersion
}
$setup=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreSetup.psm1') -PassThru -DisableNameChecking
$names=@(& $setup {Get-CafeGitHubCoreSetupNames})
$utf8=[Text.UTF8Encoding]::new($false,$true)
$target=[IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory))
if(Test-Path -LiteralPath $target){throw 'OutputDirectory must be new.'}
for($p=[IO.Path]::GetDirectoryName($target);$p;$p=[IO.Path]::GetDirectoryName($p)){
    $flags=[IO.File]::GetAttributes($p)
    if(($flags -band [IO.FileAttributes]::ReparsePoint) -or -not ($flags -band [IO.FileAttributes]::Directory)){
        throw 'Invalid output parent directory.'
    }
}
$files=[ordered]@{}
foreach($name in $names){
    if($name -ceq 'core-setup.json'){
        $text=& $setup {param($v,$s) Get-CafeGitHubCoreSetupIdentity $v $s} $version $sha
        $files[$name]=[byte[]]$utf8.GetBytes($text)
    }else{
        $path=Join-Path $repo $name.Replace('/','\')
        for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            $attr=[IO.File]::GetAttributes($p)
            if(($attr -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($attr -band [IO.FileAttributes]::Directory) -ne ($p -ine $path)){throw 'Unsafe Core setup source.'}
        }
        $data=[IO.File]::ReadAllBytes($path)
        if($data.Length -lt 1 -or $data.Length -gt 256KB){throw 'Unexpected Core setup source size.'}
        $errorList=$null
        $null=[Management.Automation.Language.Parser]::ParseInput($utf8.GetString($data),[ref]$null,[ref]$errorList)
        if($errorList.Count){throw 'A Core installer source file failed Windows PowerShell parsing.'}
        $files[$name]=$data
    }
}
Add-Type -AssemblyName System.IO.Compression
$memory=[IO.MemoryStream]::new()
try{
    $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Create,$true)
    try{
        foreach($name in $names){
            $member=$zip.CreateEntry($name,[IO.Compression.CompressionLevel]::Optimal)
            $member.ExternalAttributes=0
            $member.LastWriteTime=[DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
            $f=$member.Open()
            try{$f.Write($files[$name],0,$files[$name].Length)}finally{$f.Dispose()}
        }
    }finally{$zip.Dispose()}
    $bytes=$memory.ToArray()
}finally{$memory.Dispose()}
$checked=& $setup {param($b,$v,$s) Read-CafeGitHubCoreSetupArchive $b $v $s} $bytes $version $sha
$null=[IO.Directory]::CreateDirectory($target)
$out=Join-Path $target 'cafe-core-setup.zip'
$f=[IO.FileStream]::new($out,'CreateNew','Write','None')
try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
[pscustomobject]@{Status='CoreSetupArchiveNeedsAttestation';Version=$version;SourceSha=$sha;
    Tag=('cafe-github-core-v'+$version);ArchivePath=$out;Files=$checked.Count}
