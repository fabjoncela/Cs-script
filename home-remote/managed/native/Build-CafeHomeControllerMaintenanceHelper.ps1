#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory,[switch]$Fixture,[switch]$ReviewCandidate)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($Fixture.IsPresent -eq $ReviewCandidate.IsPresent){throw 'Choose exactly one inert fixture or build-only review candidate.'}
if($ReviewCandidate){
    # Same closed independently verified resource builder as the Home
    # controller, with a distinct fixed helper entry and installer bundle.
    return (& (Join-Path $PSScriptRoot 'Build-CafeManagedUpdateHost.ps1') -OutputDirectory $OutputDirectory -MaintenanceHelperReview)
}
$output=[IO.Path]::GetFullPath($OutputDirectory)
$parent=[IO.Path]::GetDirectoryName($output)
if(-not $parent -or -not [IO.Directory]::Exists($parent) -or (Test-Path -LiteralPath $output)){throw 'Use a new output directory.'}
$framework=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319'
$csc=Join-Path $framework 'csc.exe'
if(-not [IO.File]::Exists($csc)){throw 'Fixed Windows compiler unavailable.'}
$stage=Join-Path $parent ('.cafe-maintenance-helper-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($stage)
$files=[Collections.Generic.List[string]]::new()
$public=Join-Path $stage 'output'
$null=[IO.Directory]::CreateDirectory($public)
$name=if($Fixture){'CafeHomeControllerMaintenanceHelper.Fixture.exe'}else{'CafeHomeControllerMaintenanceHelper.exe'}
$exe=Join-Path $public $name
try{
    $entry='Invoke-CafeHomeControllerMaintenanceHelper.ps1'
    $module='CafeHomeControllerMaintenanceWitness.psm1'
    $sources=@{ }
    $sources[$entry]=if($Fixture){Join-Path $PSScriptRoot ('fixture\'+$entry)}else{Join-Path $PSScriptRoot $entry}
    $sources[$module]=Join-Path $PSScriptRoot $module
    $declarations=[Collections.Generic.List[string]]::new()
    $declarations.Add('namespace CafeLauncher.HomeController { internal static class ControllerBundle { internal static readonly string[][] Files = new string[][] {')
    $argsForBuild=@('/nologo','/noconfig','/target:winexe','/platform:x64','/optimize+','/warnaserror+',
        '/define:CAFE_CONTROLLER_MAINTENANCE_HELPER',('/r:'+(Join-Path $framework 'System.dll')),('/out:'+$exe),
        ('/win32manifest:'+(Join-Path $PSScriptRoot 'CafeManagedUpdateHost.manifest')))
    if($Fixture){$argsForBuild+='/define:CAFE_FIXTURE;CAFE_CONTROLLER_MAINTENANCE_HELPER'}
    foreach($file in @($entry,$module)){
        $source=Get-Item -LiteralPath $sources[$file]
        if($source -isnot [IO.FileInfo] -or ($source.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
           $source.Length -lt 1 -or $source.Length -gt 2MB){throw 'Unsafe fixed helper source.'}
        $copy=Join-Path $stage $file
        $files.Add($copy)
        [IO.File]::Copy($source.FullName,$copy,$false)
        $tokens=$null;$errors=$null
        $null=[Management.Automation.Language.Parser]::ParseFile($copy,[ref]$tokens,[ref]$errors)
        if($errors.Count){throw 'Helper source parser rejected.'}
        $hash=(Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash.ToLowerInvariant()
        $declarations.Add(('new string[] {{ "{0}", "{1}" }},' -f $file,$hash))
        $argsForBuild+=('/resource:{0},CafeHomeController.{1},private' -f $copy,$file)
    }
    $declarations.Add('}; } }')
    $generated=Join-Path $stage 'ControllerBundle.g.cs'
    $files.Add($generated)
    [IO.File]::WriteAllLines($generated,$declarations,[Text.UTF8Encoding]::new($false))
    $argsForBuild+=@((Join-Path $PSScriptRoot 'CafeManagedUpdateHost.cs'),$generated)
    & $csc @argsForBuild
    if($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)){throw 'Native helper compilation failed.'}
    [IO.Directory]::Move($public,$output)
    [pscustomobject]@{Status=if($Fixture){'InertHelperFixture'}else{'HelperReviewCandidateNotActivated'};
        Executable=(Join-Path $output $name);Sha256=(Get-FileHash -LiteralPath (Join-Path $output $name)).Hash.ToLowerInvariant()}
}finally{
    foreach($file in $files){[IO.File]::Delete($file)}
    if([IO.Directory]::Exists($public)){[IO.File]::Delete($exe);[IO.Directory]::Delete($public,$false)}
    [IO.Directory]::Delete($stage,$false)
}
