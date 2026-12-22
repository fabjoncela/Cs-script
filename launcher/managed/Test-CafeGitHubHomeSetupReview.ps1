#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dir=Join-Path $base ('CafeHomeSetupReviewFixture-'+[guid]::NewGuid().ToString('N'))
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSetupReview.psm1') -PassThru -DisableNameChecking
function Reject([scriptblock]$Action,[string]$Label){
    $rejected=$false
    try{$null=& $Action}catch{$rejected=$true}
    if(-not $rejected){throw ('Accepted invalid review setup: '+$Label)}
}
try{
    $built=& (Join-Path $PSScriptRoot 'New-CafeGitHubHomeSetupReview.ps1') -OutputDirectory $dir
    if($built.Status -cne 'HomeSetupReviewArchiveNeedsAttestation' -or $built.ActivationAuthorized -or
       @(Get-ChildItem -LiteralPath $dir -Force).Count -ne 1){throw 'Unexpected review outputs.'}
    $bytes=[IO.File]::ReadAllBytes($built.ArchivePath)
    $parsed=& $m {param($b,$v,$sha) Read-CafeGitHubHomeSetupArchive $b $v $sha} $bytes $built.Version $built.SourceSha
    if($parsed.Count -ne $built.Files -or -not $parsed.ContainsKey('CafeManagedUpdateHost.exe')){throw 'Home controller closure missing.'}
    Reject {& $m {param($b,$v) Read-CafeGitHubHomeSetupArchive $b $v ('0'*40)} $bytes $built.Version} 'wrong commit'
    Reject {& $m {param($b,$sha) Read-CafeGitHubHomeSetupArchive $b '2099.01.01.1' $sha} $bytes $built.SourceSha} 'wrong version'
    Reject {& $m {param($v,$s) Get-CafeGitHubHomeSetupReviewProofPolicy $v $s $s 'refs/heads/main'} $built.Version $built.SourceSha} 'non-review source'
    $mutated=Join-Path $dir 'invalid.zip'
    [IO.File]::WriteAllBytes($mutated,$bytes)
    $f=[IO.FileStream]::new($mutated,'Open','ReadWrite','None')
    $zip=$null
    try{
        $zip=[IO.Compression.ZipArchive]::new($f,[IO.Compression.ZipArchiveMode]::Update,$true)
        $zip.GetEntry('home-setup.json').Delete()
        $unknown=$zip.CreateEntry('../home-setup.json')
        $s=$unknown.Open()
        try{$s.WriteByte(1)}finally{$s.Dispose()}
    }finally{if($zip){$zip.Dispose()};$f.Dispose()}
    $wrong=[IO.File]::ReadAllBytes($mutated)
    Reject {& $m {param($b,$v,$sha) Read-CafeGitHubHomeSetupArchive $b $v $sha} $wrong $built.Version $built.SourceSha} 'redirected ZIP entry'
    'PASS: closed Home first-switch review archive, exact source and version, malformed inventory rejection. No installation was attempted.'
}finally{
    if([IO.Directory]::Exists($dir) -and [IO.Path]::GetDirectoryName($dir) -ieq $base -and
       [IO.Path]::GetFileName($dir) -cmatch '\ACafeHomeSetupReviewFixture-[a-f0-9]{32}$' -and
       ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        foreach($name in @('cafe-home-setup-review.zip','invalid.zip')){[IO.File]::Delete((Join-Path $dir $name))}
        [IO.Directory]::Delete($dir,$false)
    }
}
