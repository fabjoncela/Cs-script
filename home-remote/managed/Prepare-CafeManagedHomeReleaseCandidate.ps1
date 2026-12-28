#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string]$PublisherPublicKeyPath,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$Version
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$utf=[Text.UTF8Encoding]::new($false)
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$sourceCommit=(& git -C $repo rev-parse HEAD)
if($LASTEXITCODE -ne 0 -or $sourceCommit -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected a Git source commit.'}
$changes=@(& git -C $repo status --porcelain)
if($LASTEXITCODE -ne 0 -or $changes.Count){throw 'Build from a clean, committed source checkout.'}
$release=@([IO.File]::ReadAllLines((Join-Path $repo 'cafe.bat'))|Select-Object -First 32|Where-Object {$_ -cmatch '\A# CAFE_RELEASE='})
if($release.Count -ne 1 -or $release[0] -cne ('# CAFE_RELEASE='+$Version)){throw 'Wrong Cafe release version.'}
$target=[IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory))
if(Test-Path -LiteralPath $target){throw 'Use a new output directory.'}
$parent=[IO.Path]::GetDirectoryName($target)
if(-not [IO.Directory]::Exists($parent)){throw 'Expected an existing output parent.'}
Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeHomeSetupControllerPackage.psm1') -DisableNameChecking
$pin='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
if((Get-FileHash -LiteralPath $PublisherPublicKeyPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $pin){
    throw 'Expected the independently pinned existing Home publisher public key.'
}
$null=[IO.Directory]::CreateDirectory($target)
$native=Join-Path $target 'native'
$controller=Join-Path $target 'controller'
$runtime=Join-Path $target 'runtime'
$bootstrap=Join-Path $target 'bootstrap'
$installer=Join-Path $target 'installer'
$hostBuild=& (Join-Path $PSScriptRoot 'native\Build-CafeManagedUpdateHost.ps1') -ReleaseCandidate -OutputDirectory $native
if($hostBuild.Status -cne 'UnsignedReleaseCandidate'){throw 'Expected exact native controller candidate bytes.'}
$null=New-CafeHomeSetupControllerPackage -ControllerPath $hostBuild.Executable -PublisherPath $PublisherPublicKeyPath -Version $Version -OutputDirectory $controller
$null=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $repo -OutputDirectory $runtime -PublicKeyPath $PublisherPublicKeyPath -PrepareDetached
$null=New-CafeManagedBootstrapBundle -SourceDirectory $repo -OutputDirectory $bootstrap -PublicKeyPath $PublisherPublicKeyPath -PrepareDetached
$null=[IO.Directory]::CreateDirectory($installer)
$installFiles=@(
    'Install-CafeManagedHomeBaseline.ps1','CafeManagedHomeInstallPreflight.psm1','CafeManagedHomeCleanEnrollment.psm1',
    'CafeManagedCore.psm1','CafeManagedMigration.psm1','CafeManagedBootstrapProvision.psm1','CafeManagedGitHub.psm1',
    'CafeManagedSupervisor.psm1','CafeManagedWindowsLifecycle.psm1','CafeManagedHomeSessionObservation.psm1',
    'CafeManagedTaskPlan.psm1','CafeManagedTaskApply.psm1','CafeManagedHomeDesktopShortcutRoute.psm1'
)
foreach($name in $installFiles){
    $source=Get-Item -LiteralPath (Join-Path $PSScriptRoot $name)
    if($source -isnot [IO.FileInfo] -or ($source.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected installer source.'}
    [IO.File]::Copy($source.FullName,(Join-Path $installer $name),$false)
}
$parts=[ordered]@{}
foreach($item in @(
    'controller\home-setup-controller.json','runtime\cafe-home-runtime.manifest.json','bootstrap\cafe-bootstrap.manifest.json',
    'controller\CafeManagedUpdateHost.exe','runtime\cafe-home-runtime.zip','controller\home-setup-publisher.xml'
)){
    $parts.Add(($item.Replace('\','/')),(Get-FileHash -LiteralPath (Join-Path $target $item) -Algorithm SHA256).Hash.ToLowerInvariant())
}
foreach($name in $installFiles){
    $parts.Add(('installer/'+$name),(Get-FileHash -LiteralPath (Join-Path $installer $name) -Algorithm SHA256).Hash.ToLowerInvariant())
}
$info=[ordered]@{schema=1;status='UnsignedReviewCandidate';version=$Version;sourceCommit=$sourceCommit;sha256=$parts}
[IO.File]::WriteAllText((Join-Path $target 'unsigned-build-record.json'),(ConvertTo-Json -InputObject $info -Depth 4),$utf)
[pscustomobject]@{Status=$info.status;Version=$Version;OutputDirectory=$target;SourceCommit=$sourceCommit}
