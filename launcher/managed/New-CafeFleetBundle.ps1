#Requires -Version 5.1
# Offline packager: package only previously signed artifacts from a reviewed
# checkout. Never receives a private key, publishes, or installs anything.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RuntimeDirectory,
    [Parameter(Mandatory)][string]$SharedEntryDirectory,
    [Parameter(Mandatory)][string]$PublisherPublicKeyPath,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
    [Parameter(Mandatory)][ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$ExpectedVersion,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$IncludeForegroundUpdate
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$utf8=[Text.UTF8Encoding]::new($false,$true)

function Verify-FleetLocalItem([string]$Path,[bool]$Directory,[switch]$NewLeaf){
    if($Path -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$'){throw 'Use a fixed, drive-qualified path.'}
    $path=[IO.Path]::GetFullPath($Path)
    if(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($path))).DriveType -ne [IO.DriveType]::Fixed){throw 'Use a fixed drive.'}
    for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        try{$a=[IO.File]::GetAttributes($p)}
        catch [IO.FileNotFoundException]{if($NewLeaf -and $p -ceq $path){continue};throw}
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $path)){
            throw 'Redirected or unexpected bundle path.'
        }
    }
    return $path
}
function Copy-FleetBytes([string]$Source,[string]$Target,[int]$Maximum){
    $path=Verify-FleetLocalItem $Source $false
    $inputStream=[IO.FileStream]::new($path,'Open','Read','Read')
    try{
        if($inputStream.Length -lt 1 -or $inputStream.Length -gt $Maximum){throw 'Invalid Cafe bundle asset size.'}
        $outputStream=[IO.FileStream]::new($Target,'CreateNew','Write','None')
        try{$inputStream.CopyTo($outputStream)}finally{$outputStream.Dispose()}
    }finally{$inputStream.Dispose()}
}
function Get-FleetHash([string]$Path){return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()}

$output=Verify-FleetLocalItem $OutputDirectory $true -NewLeaf
if([IO.Directory]::Exists($output)){throw 'Choose a fresh deployment output directory.'}
$runtime=Verify-FleetLocalItem $RuntimeDirectory $true
$generation=Verify-FleetLocalItem $SharedEntryDirectory $true
$stage=Join-Path ([IO.Path]::GetDirectoryName($output)) ('.cafe-fleet-stage-'+[guid]::NewGuid().ToString('N'))
$toolFiles=@(
 'launcher/managed/Install-CafeFleetCore.ps1',
 'launcher/managed/Update-CafeFleetCore.ps1',
 'launcher/managed/CafeManagedCoreUpdate.psm1',
 'launcher/managed/CafeManagedFirstInstall.psm1',
 'launcher/managed/CafeManagedShortcut.psm1',
 'home-remote/managed/CafeManagedCore.psm1',
 'home-remote/managed/CafeManagedGitHub.psm1',
 'home-remote/managed/CafeManagedBootstrapProvision.psm1'
)
if($IncludeForegroundUpdate){
    $toolFiles+=@('launcher/managed/CafeManagedCoreLaunchProvision.psm1',
                 'launcher/managed/CafeManagedCoreLaunchUpdate.psm1',
                 'launcher/managed/Stage-CafeManagedCoreLaunchUpdate.ps1')
}
$runtimeFiles=@('cafe-core-runtime.zip','cafe-core-runtime.manifest.json','cafe-core-runtime.manifest.sig')
$generationFiles=@('cafe-bootstrap.manifest.json','cafe-bootstrap.manifest.sig','CafeManagedCore.psm1','Resolve-CafeSharedEntry.ps1')
$files=@{}
$owned=[Collections.Generic.List[string]]::new()
$dirs=[Collections.Generic.List[string]]::new()
try{
    foreach($dir in @('','launcher','launcher/managed','home-remote','home-remote/managed','runtime','generation')){
        $path=if($dir){Join-Path $stage $dir}else{$stage}
        [void][IO.Directory]::CreateDirectory($path)
        $dirs.Add($path)
    }
    foreach($name in $toolFiles){
        $out=Join-Path $stage $name
        $owned.Add($out)
        Copy-FleetBytes (Join-Path $repo $name) $out 256KB
    }
    foreach($name in $runtimeFiles){
        $out=Join-Path $stage ('runtime/'+$name)
        $owned.Add($out)
        Copy-FleetBytes (Join-Path $runtime $name) $out 8MB
    }
    foreach($name in $generationFiles){
        $out=Join-Path $stage ('generation/'+$name)
        $owned.Add($out)
        Copy-FleetBytes (Join-Path $generation $name) $out 256KB
    }
    $public=Join-Path $stage 'publisher-key.xml'
    $owned.Add($public)
    Copy-FleetBytes $PublisherPublicKeyPath $public 8192
    if((Get-FleetHash $public) -cne $IndependentPublisherPin){throw 'Cafe publisher key does not match the independent pin.'}
    $managed=Join-Path $repo 'home-remote/managed'
    # Use the reviewed local verifiers, not a module selected by an input bundle.
    $provision=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -Force -PassThru
    $boot=& $provision {
        param($p,$key,$pin)
        Test-CafeManagedBootstrapBundle -BundleDirectory $p -PublicKeyPath $key -PublisherKeySha256 $pin
    } (Join-Path $stage 'generation') $public $IndependentPublisherPin
    if($boot.profile -cne 'shared-entry'){throw 'Expected only the signed shared-entry generation.'}
    $release=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -ReleaseDirectory (Join-Path $stage 'runtime') `
        -PublicKeyPath $public -ExpectedTag ('cafe-core-runtime-v'+$ExpectedVersion)
    if($release.version -cne $ExpectedVersion -or $release.distribution -cne 'InternetCafe'){
        throw 'Unexpected Cafe core version/distribution.'
    }
    $verifier=(Join-Path $stage 'home-remote/managed/CafeManagedCore.psm1')
    $generationCore=(Join-Path $stage 'generation/CafeManagedCore.psm1')
    if($utf8.GetString([IO.File]::ReadAllBytes($verifier)).Replace("`r`n","`n") -cne
       $utf8.GetString([IO.File]::ReadAllBytes($generationCore)).Replace("`r`n","`n")){
        throw 'The reviewed installer and the signed generation use different verifiers.'
    }
    # Inspect the signed BAT as data, using the closed ZIP layout validated above.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip=[IO.Compression.ZipFile]::OpenRead((Join-Path $stage 'runtime/cafe-core-runtime.zip'))
    try{
        $entry=$zip.GetEntry('cafe.bat')
        if(-not $entry -or $entry.Length -gt 4MB){throw 'Verified core launcher is missing.'}
        $reader=[IO.StreamReader]::new($entry.Open(),$utf8)
        try{$header=for($n=0;$n -lt 32 -and -not $reader.EndOfStream;$n++){$reader.ReadLine()}}
        finally{$reader.Dispose()}
    }finally{$zip.Dispose()}
    $resolverPin=Get-FleetHash (Join-Path $stage 'generation/Resolve-CafeSharedEntry.ps1')
    if($header -cnotcontains '# CAFE_SHARED_MANAGED_V1' -or -not ($header -cmatch ('\x24pin='''+$resolverPin+''''))){
        throw 'The signed runtime and signed resolver are not the same generation.'
    }
    foreach($asset in $owned){$files[$asset.Substring($stage.Length+1).Replace('\','/')]=Get-FleetHash $asset}
    # Receipt is returned to the release operator, never bundled as a trust anchor.
    [IO.Directory]::Move($stage,$output)
    [pscustomobject]@{Version=$ExpectedVersion;FileSha256=$files;Status='VerifiedBundle';Distribution='InternetCafe';StableResolverSha256=$resolverPin;ForegroundUpdate=[bool]$IncludeForegroundUpdate}
}finally{
    if([IO.Directory]::Exists($stage)){
        foreach($asset in $owned){try{[IO.File]::Delete($asset)}catch{}}
        for($i=$dirs.Count-1;$i -ge 0;$i--){try{[IO.Directory]::Delete($dirs[$i],$false)}catch{}}
    }
}
