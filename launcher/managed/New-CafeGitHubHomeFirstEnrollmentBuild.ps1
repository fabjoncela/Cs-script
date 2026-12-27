#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory,[Parameter(Mandatory)][string]$RuntimeVersion,[Parameter(Mandatory)][string]$RuntimeSourceSha,
    [Parameter(Mandatory)][string]$MinimumRuntimeVersion,[Parameter(Mandatory)][string]$RuntimeManifestSha256,[Parameter(Mandatory)][string]$RuntimeZipSha256,
    [Parameter(Mandatory)][string]$RuntimeProofSha256,[Parameter(Mandatory)][string]$ControllerSha256,[Parameter(Mandatory)][string]$ControllerProofSha256,[switch]$FutureAuto49Review)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$sha=git -C $repo rev-parse HEAD
if($LASTEXITCODE -or $sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected exact committed source.'}
$dirty=@(git -C $repo status --porcelain)
if($LASTEXITCODE -or $dirty.Count){throw 'Expected clean checkout.'}
$marker=[regex]::Matches([IO.File]::ReadAllText((Join-Path $repo 'cafe.bat')),'(?m)^# CAFE_RELEASE=([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})\r?$')
if($marker.Count -ne 1){throw 'Expected one setup version marker.'}
$plan=[ordered]@{setupVersion=$marker[0].Groups[1].Value;setupSourceSha=$sha;runtimeVersion=$RuntimeVersion;runtimeSourceSha=$RuntimeSourceSha
    minimumRuntimeVersion=$MinimumRuntimeVersion;runtimeManifestSha256=$RuntimeManifestSha256;runtimeZipSha256=$RuntimeZipSha256
    runtimeProofSha256=$RuntimeProofSha256;controllerSha256=$ControllerSha256;controllerProofSha256=$ControllerProofSha256}
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeFirstEnrollmentBuild.psm1') -PassThru -DisableNameChecking
& $m {param($p) Assert-CafeHomeEnrollmentActivationVersion $p} $plan
$names=@(& $m {param($future) Get-CafeHomeFirstEnrollmentInventory -FutureAuto49Review:$future} ([bool]$FutureAuto49Review))
$entries=@{}
foreach($name in $names){
    $path=Join-Path $repo $name
    for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $a=[IO.File]::GetAttributes($p)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or [bool]($a -band [IO.FileAttributes]::Directory) -ne ($p -ine $path)){throw 'Unsafe operator source.'}
    }
    $entries[$name]=[IO.File]::ReadAllBytes($path)
    if($entries[$name].Length -gt 2MB){throw 'Operator leaf too large.'}
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Operator source parse failure.'}
    # Check all source-local literal module references that resolve in the
    # checkout. Dynamic host/bootstrap imports remain separately verified at use.
    foreach($node in $ast.FindAll({param($a) $a -is [Management.Automation.Language.StringConstantExpressionAst] -and $a.Value -match '\.psm1$'},$true)){
        if($node.Value -notmatch '^Cafe.*\.psm1$|^\.\.[/\\].*\.psm1$'){continue}
        $ref=[IO.Path]::GetFullPath((Join-Path ([IO.Path]::GetDirectoryName($path)) $node.Value))
        if([IO.File]::Exists($ref) -and $ref.StartsWith(($repo+[IO.Path]::DirectorySeparatorChar),[StringComparison]::OrdinalIgnoreCase)){
            $relative=$ref.Substring($repo.Length+1).Replace([char]92,[char]47)
            if($relative -cnotin $names){throw 'Unreviewed operator module dependency.'}
        }
    }
}
$json=& $m {param($pl,$items,$future) Get-CafeHomeEnrollmentManifest $pl $items -FutureAuto49Review:$future} $plan $entries ([bool]$FutureAuto49Review)
$target=[IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory))
if(Test-Path -LiteralPath $target){throw 'Output already exists.'}
for($p=[IO.Path]::GetDirectoryName($target);$p;$p=[IO.Path]::GetDirectoryName($p)){
    $a=[IO.File]::GetAttributes($p)
    if(($a -band [IO.FileAttributes]::ReparsePoint) -or -not ($a -band [IO.FileAttributes]::Directory)){throw 'Unsafe output parent.'}
}
$null=[IO.Directory]::CreateDirectory($target)
$out=Join-Path $target $(if($FutureAuto49Review){'cafe-home-first-enrollment-auto49-review.zip'}else{'cafe-home-first-enrollment-build.zip'})
$entries['home-enrollment.json']=[Text.UTF8Encoding]::new($false,$true).GetBytes($json)
Add-Type -AssemblyName System.IO.Compression
$f=[IO.FileStream]::new($out,'CreateNew','ReadWrite','None');$zip=$null
try{
    $zip=[IO.Compression.ZipArchive]::new($f,[IO.Compression.ZipArchiveMode]::Create,$true)
    foreach($name in @('home-enrollment.json')+$names){
        $entry=$zip.CreateEntry($name,[IO.Compression.CompressionLevel]::Optimal);$entry.ExternalAttributes=0
        $stream=$entry.Open()
        try{$bytes=$entries[$name];$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
    }
}finally{if($zip){$zip.Dispose()};$f.Dispose()}
$parsed=& $m {param($bytes,$pl,$future) Read-CafeHomeFirstEnrollmentArchive $bytes $pl -FutureAuto49Review:$future} ([IO.File]::ReadAllBytes($out)) $plan ([bool]$FutureAuto49Review)
[pscustomobject]@{Status=if($FutureAuto49Review){'HomeFirstEnrollmentAuto49ReviewOnly'}else{'HomeFirstEnrollmentBuildNeedsAttestation'};ActivationAuthorized=$false;ArchivePath=$out;Plan=$plan;Files=$parsed.Count}
