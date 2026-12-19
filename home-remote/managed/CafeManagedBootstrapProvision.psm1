#Requires -Version 5.1
# Standalone offline packaging, verification and fixed-store provisioning.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Base=@('CafeManagedCore.psm1','CafeManagedDesktop.psm1','CafeManagedGitHub.psm1','CafeManagedMigration.psm1',
    'CafeManagedSetup.psm1','CafeManagedSupervisor.psm1','CafeManagedWindowsLifecycle.psm1','Start-CafeManagedDesktop.ps1')
$script:Bridge=@('CafeManagedOpenCafeHandoff.psm1','Start-CafeManagedOpenCafeHandoff.ps1')
$script:SharedEntry=@('CafeManagedCore.psm1','Resolve-CafeSharedEntry.ps1')
$script:Meta='cafe-bootstrap.manifest.json'
$script:Sig='cafe-bootstrap.manifest.sig'

function Resolve-Artifact([string]$Path,[bool]$Directory,[bool]$AllowMissing=$false) {
    $resolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if($resolved -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z'){throw 'Expected fixed local path.'}
    $full=[IO.Path]::GetFullPath($resolved).TrimEnd('\')
    $drive=[IO.Path]::GetPathRoot($full)
    if(-not $drive -or $full -ieq $drive.TrimEnd('\') -or [IO.DriveInfo]::new($drive).DriveType -ne [IO.DriveType]::Fixed){throw 'Expected fixed local drive.'}
    for($cursor=$full;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
        try{$attrs=[IO.File]::GetAttributes($cursor)}
        catch [IO.FileNotFoundException]{if($AllowMissing -and $cursor -ieq $full){continue};throw}
        catch [IO.DirectoryNotFoundException]{if($AllowMissing -and $cursor -ieq $full){continue};throw}
        if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($attrs -band [IO.FileAttributes]::Directory) -ne ($Directory -or $cursor -ine $full)){throw 'Links and unexpected file types are forbidden.'}
    }
    return $full
}

function Test-ArtifactExists([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
}

function Read-Artifact([string]$Path,[int]$Limit) {
    if(-not ('CafeBootstrapIdentity' -as [type])){
        Add-Type -TypeDefinition '
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class CafeBootstrapIdentity {
    [StructLayout(LayoutKind.Sequential)]
    private struct Info {
        public uint Attributes, CreatedLow, CreatedHigh, AccessedLow, AccessedHigh,
            WrittenLow, WrittenHigh, Volume, SizeHigh, SizeLow, Links, IdHigh, IdLow;
    }
    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern bool GetFileInformationByHandle(SafeFileHandle h, out Info i);
    public static bool SingleRegular(SafeFileHandle h) {
        Info i; return GetFileInformationByHandle(h,out i) && (i.Attributes & 0x410) == 0 && i.Links == 1;
    }
}' -ErrorAction Stop
    }
    $file=[IO.FileStream]::new((Resolve-Artifact $Path $false),[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if(-not [CafeBootstrapIdentity]::SingleRegular($file.SafeFileHandle)){throw 'Expected a regular single-link file.'}
        if($file.Length -lt 1 -or $file.Length -gt $Limit){throw 'Artifact size exceeds its limit.'}
        $bytes=[byte[]]::new([int]$file.Length)
        for($offset=0;$offset -lt $bytes.Length;){
            $read=$file.Read($bytes,$offset,$bytes.Length-$offset)
            if($read -le 0){throw 'Unexpected end of file.'}
            $offset+=$read
        }
        if($file.ReadByte() -ne -1){throw 'Artifact size changed.'}
        return ,$bytes
    }finally{$file.Dispose()}
}

function Get-ArtifactHash([byte[]]$Bytes) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function ConvertTo-Canonical([byte[]]$Bytes) {
    $lf=[string][char]10
    $cr=[string][char]13
    $text=$script:Utf8.GetString($Bytes).TrimStart([char]0xfeff).Replace(($cr+$lf),$lf).Replace($cr,$lf)
    return ,$script:Utf8.GetBytes($text)
}

function Read-PublisherKey([byte[]]$Bytes,[bool]$Private) {
    # Authorize the strict ordinary .NET RSAKeyValue shape before letting .NET parse it.
    # This grammar disallows private fields for verification, declarations, DTD or attributes.
    $xml=$script:Utf8.GetString($Bytes).TrimStart([char]0xfeff).Trim()
    $fields=@('Modulus','Exponent')
    if($Private){$fields+=@('P','Q','DP','DQ','InverseQ','D')}
    $shape='\A<RSAKeyValue>\s*'+ (($fields | ForEach-Object {'<'+$_+'>[A-Za-z0-9+/=]+</'+$_+'>\s*'}) -join '') + '</RSAKeyValue>\z'
    if($xml -cnotmatch $shape){throw 'Invalid publisher key type or format.'}
    $key=[Security.Cryptography.RSA]::Create()
    try{
        $key.FromXmlString($xml)
        if($key.KeySize -notin @(2048,3072,4096) -or [Convert]::ToBase64String($key.ExportParameters($false).Exponent) -cne 'AQAB'){
            throw 'Unsupported publisher key parameters.'
        }
        return $key
    }catch{$key.Dispose();throw 'Invalid publisher key or unsupported parameters.'}
}
function Get-BootstrapNames([string]$Profile) {
    if($Profile -ceq 'shared-entry'){return $script:SharedEntry}
    if($Profile -ceq 'base'){return $script:Base}
    if($Profile -ceq 'open-cafe'){return @($script:Base+$script:Bridge)}
    throw 'Unknown bootstrap profile.'
}
function Assert-SourcePins([byte[]]$Bat,[byte[]]$Agent,[hashtable]$Hashes,[string]$Profile) {
    $batText=$script:Utf8.GetString((ConvertTo-Canonical $Bat))
    $agentText=$script:Utf8.GetString((ConvertTo-Canonical $Agent))
    if($batText -cnotmatch '(?m)^# CAFE_MANAGED_LAUNCH_V1$' -or $agentText -cnotmatch '(?m)^# CAFE_MANAGED_AGENT_V1$'){throw 'Incompatible managed runtime source.'}
    $pinned=@{}
    foreach($source in @($batText,$agentText)){
        $group=[regex]::Matches($source,'(?ms)^[ \t]*# BEGIN SHARED MANAGED BOOTSTRAP PINS[^\n]*\n(.+?)^[ \t]*# END SHARED MANAGED BOOTSTRAP PINS[ \t]*$')
        if($group.Count -ne 1){throw 'Missing shared bootstrap pins.'}
        foreach($name in @('CafeManagedCore.psm1','CafeManagedMigration.psm1')){
            $pin=[regex]::Matches($group[0].Groups[1].Value,("(?m)^[ \t]*'"+[regex]::Escape($name)+"'[ \t]*=[ \t]*'([a-f0-9]{64})'[ \t]*;?[ \t]*$"))
            if($pin.Count -ne 1 -or $pin[0].Groups[1].Value -cne $Hashes[$name]){throw 'Shared runtime bootstrap pin mismatch.'}
        }
        foreach($pin in [regex]::Matches($source,"(?m)^[ \t]*'(CafeManaged[A-Za-z]+\.psm1|Start-CafeManaged[A-Za-z]+\.ps1)'[ \t]*=[ \t]*'([a-f0-9]{64})'[ \t]*;?[ \t]*$")){
            $name=$pin.Groups[1].Value
            if($name -cnotin @($Hashes.Keys) -or $pin.Groups[2].Value -cne $Hashes[$name]){throw 'A runtime bootstrap pin is missing or does not match.'}
            $pinned[$name]=$true
        }
    }
    if($Profile -ceq 'open-cafe'){
        foreach($leaf in $script:Bridge){if(-not $pinned[$leaf]){throw 'The Open Cafe bridge requires both runtime pins.'}}
    }
}
function Assert-BootstrapFields($Object,[string[]]$Names) {
    if($Object -isnot [pscustomobject] -or @($Object.PSObject.Properties.Name).Count -ne $Names.Count){throw 'Manifest fields do not match schema.'}
    foreach($name in $Names){if($name -cnotin $Object.PSObject.Properties.Name){throw 'Manifest fields do not match schema.'}}
}

function Read-BootstrapBundle([string]$Directory,[byte[]]$Public,[string]$Fingerprint) {
    if($Fingerprint -cnotmatch '\A[a-f0-9]{64}\z' -or (Get-ArtifactHash $Public) -cne $Fingerprint){throw 'Independent publisher fingerprint mismatch.'}
    $directory=Resolve-Artifact $Directory $true
    $manifest=Read-Artifact (Join-Path $directory $script:Meta) 8192
    $signature=Read-Artifact (Join-Path $directory $script:Sig) 512
    $key=Read-PublisherKey $Public $false
    try{
        if($signature.Length -ne $key.KeySize/8 -or -not $key.VerifyData($manifest,$signature,
            [Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){
            throw 'Bootstrap signature rejected.'
        }
    }finally{$key.Dispose()}
    $raw=$script:Utf8.GetString($manifest)
    $counts=@{}
    foreach($field in [regex]::Matches($raw,'"(?:[^"\\]|\\.)*"\s*:')){
        $name=$field.Value.Substring(1,$field.Value.LastIndexOf('"')-1)
        if($name -cnotin @('schema','profile','publisherKeySha256','files','name','sha256','bytes')){throw 'Unexpected manifest field.'}
        $counts[$name]=[int]$counts[$name]+1
    }
    $meta=$raw | ConvertFrom-Json
    Assert-BootstrapFields $meta @('schema','profile','publisherKeySha256','files')
    if(($meta.schema -isnot [int] -and $meta.schema -isnot [long]) -or $meta.schema -ne 1 -or
       $meta.profile -isnot [string] -or $meta.publisherKeySha256 -isnot [string] -or
       $meta.publisherKeySha256 -cne $Fingerprint -or $meta.files -isnot [array]){throw 'Invalid bootstrap manifest.'}
    $names=@(Get-BootstrapNames $meta.profile)
    if($meta.files.Count -ne $names.Count){throw 'Unexpected bootstrap file count.'}
    foreach($name in @('schema','profile','publisherKeySha256','files')){if($counts[$name] -ne 1){throw 'Unexpected manifest field count.'}}
    foreach($name in @('name','sha256','bytes')){if($counts[$name] -ne $names.Count){throw 'Unexpected manifest field count.'}}
    $all=@($names+@($script:Meta,$script:Sig))
    $items=@([IO.Directory]::EnumerateFileSystemEntries($directory) | Select-Object -First ($all.Count+1) | ForEach-Object {[IO.Path]::GetFileName($_)})
    if($items.Count -ne $all.Count){throw 'Unexpected bootstrap directory entries.'}
    foreach($name in $all){if($name -cnotin $items){throw 'Unexpected bootstrap directory entry.'}}
    $payload=@{}
    foreach($item in $meta.files){
        Assert-BootstrapFields $item @('name','sha256','bytes')
        if($item.name -isnot [string] -or $item.name -cnotin $names -or $payload.ContainsKey($item.name) -or
           $item.sha256 -isnot [string] -or $item.sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
           ($item.bytes -isnot [int] -and $item.bytes -isnot [long]) -or $item.bytes -lt 1 -or $item.bytes -gt 256KB){
            throw 'Invalid bootstrap file declaration.'
        }
        $bytes=Read-Artifact (Join-Path $directory $item.name) 256KB
        if($bytes.Length -ne $item.bytes -or (Get-ArtifactHash $bytes) -cne $item.sha256 -or
           (Get-ArtifactHash (ConvertTo-Canonical $bytes)) -cne $item.sha256){throw 'Bootstrap payload integrity check failed.'}
        $payload.Add($item.name,$bytes)
    }
    return [pscustomobject]@{Metadata=$meta;Payload=$payload;Manifest=$manifest;Signature=$signature;Digest=(Get-ArtifactHash $manifest)}
}

function Write-Artifact([string]$Path,[byte[]]$Bytes) {
    $file=[IO.FileStream]::new($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$file.Write($Bytes,0,$Bytes.Length);$file.Flush($true)}
    finally{$file.Dispose()}
}
function Publish-BootstrapDirectory([string]$Destination,$Bundle,[byte[]]$Public,[string]$Pin,[switch]$PrepareDetached) {
    $scratch=Join-Path ([IO.Path]::GetDirectoryName($Destination)) ('.cafe-bootstrap-stage-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($scratch)
    $moved=$false
    try{
        foreach($name in $Bundle.Payload.Keys){Write-Artifact (Join-Path $scratch $name) $Bundle.Payload[$name]}
        Write-Artifact (Join-Path $scratch $script:Meta) $Bundle.Manifest
        if($PrepareDetached){
            [IO.Directory]::Move($scratch,$Destination)
            $moved=$true
            return [pscustomobject]@{Status='UnsignedNeedsSignature';ManifestSha256=(Get-ArtifactHash $Bundle.Manifest);PublisherKeySha256=$Pin}
        }
        Write-Artifact (Join-Path $scratch $script:Sig) $Bundle.Signature
        $verified=Read-BootstrapBundle $scratch $Public $Pin
        if($verified.Digest -cne (Get-ArtifactHash $Bundle.Manifest)){throw 'Bootstrap staging changed.'}
        [IO.Directory]::Move($scratch,$Destination)
        $moved=$true
        return $verified.Metadata
    }finally{
        if(-not $moved){
            foreach($name in @($Bundle.Payload.Keys)+@($script:Meta,$script:Sig)){[IO.File]::Delete((Join-Path $scratch $name))}
            [IO.Directory]::Delete($scratch)
        }
    }
}

function New-CafeManagedBootstrapBundle {
    [CmdletBinding(DefaultParameterSetName='Build')]
    param([Parameter(Mandatory)][string]$SourceDirectory,[Parameter(Mandatory)][string]$OutputDirectory,
          [Parameter(Mandatory,ParameterSetName='Build')][string]$SigningKeyPath,
          [Parameter(Mandatory,ParameterSetName='Prepare')][switch]$PrepareDetached,
          [Parameter(Mandatory)][string]$PublicKeyPath,[switch]$SharedEntry)
    $source=Resolve-Artifact $SourceDirectory $true
    $managed=Resolve-Artifact (Join-Path $source 'home-remote\managed') $true
    $output=Resolve-Artifact $OutputDirectory $true $true
    if(Test-ArtifactExists $output){throw 'Choose a new bootstrap output directory.'}
    $null=Resolve-Artifact ([IO.Path]::GetDirectoryName($output)) $true
    if($SharedEntry){$profile='shared-entry'}
    else{
        $bridge=@($script:Bridge | Where-Object {Test-ArtifactExists (Join-Path $managed $_)})
        if($bridge.Count -ne 0 -and $bridge.Count -ne $script:Bridge.Count){throw 'Open Cafe leaves must be included together.'}
        $profile=if($bridge.Count -gt 0){'open-cafe'}else{'base'}
    }
    $payload=@{}
    $hashes=@{}
    $files=@(foreach($name in (Get-BootstrapNames $profile)){
        $sourceFile=if($SharedEntry -and $name -ceq 'Resolve-CafeSharedEntry.ps1'){
            Join-Path $source 'launcher\managed\Resolve-CafeSharedEntry.ps1'
        }else{Join-Path $managed $name}
        $bytes=ConvertTo-Canonical (Read-Artifact $sourceFile 256KB)
        $hash=Get-ArtifactHash $bytes
        $payload.Add($name,$bytes)
        $hashes.Add($name,$hash)
        [ordered]@{name=$name;sha256=$hash;bytes=$bytes.Length}
    })
    $launcher=Read-Artifact (Join-Path $source 'cafe.bat') 4MB
    if($SharedEntry){
        $batText=$script:Utf8.GetString((ConvertTo-Canonical $launcher))
        $resolver=$script:Utf8.GetString($payload['Resolve-CafeSharedEntry.ps1'])
        $callerPin=[regex]::Matches($batText,"\x24pin='([a-f0-9]{64})'; \x24bootstrap=")
        $corePin=[regex]::Matches($resolver,"(?m)^    \x24corePin='([a-f0-9]{64})'$")
        if($callerPin.Count -ne 1 -or $corePin.Count -ne 1 -or
           $callerPin[0].Groups[1].Value -cne $hashes['Resolve-CafeSharedEntry.ps1'] -or
           $corePin[0].Groups[1].Value -cne $hashes['CafeManagedCore.psm1']){
            throw 'Shared bootstrap pins are missing or do not match the reviewed Cafe entry.'
        }
    }else{Assert-SourcePins $launcher (Read-Artifact (Join-Path $source 'home-remote\HomeRemote.ps1') 2MB) $hashes $profile}
    $public=Read-Artifact $PublicKeyPath 8192
    $pin=Get-ArtifactHash $public
    if($PSCmdlet.ParameterSetName -eq 'Prepare' -and -not $PrepareDetached){throw 'Detached output requires explicit preparation.'}
    $private=$null
    $pub=$null
    $key=$null
    try{
        $pub=Read-PublisherKey $public $false
        $json=ConvertTo-Json -InputObject ([ordered]@{schema=1;profile=$profile;publisherKeySha256=$pin;files=$files}) -Depth 5 -Compress
        $manifest=$script:Utf8.GetBytes($json+[char]10)
        if($PrepareDetached){
            return (Publish-BootstrapDirectory $output @{Payload=$payload;Manifest=$manifest} $public $pin -PrepareDetached)
        }
        $private=Read-Artifact $SigningKeyPath 8192
        $key=Read-PublisherKey $private $true
        if($key.ToXmlString($false) -cne $pub.ToXmlString($false)){throw 'Signing key does not match publisher.'}
        $signature=$key.SignData($manifest,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
        return (Publish-BootstrapDirectory $output @{Payload=$payload;Manifest=$manifest;Signature=$signature} $public $pin)
    }finally{
        if($null -ne $key){$key.Dispose()}
        if($null -ne $pub){$pub.Dispose()}
        if($null -ne $private){[Array]::Clear($private,0,$private.Length)}
    }
}
function Test-CafeManagedBootstrapBundle {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$BundleDirectory,[Parameter(Mandatory)][string]$PublicKeyPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256)
    return (Read-BootstrapBundle $BundleDirectory (Read-Artifact $PublicKeyPath 8192) $PublisherKeySha256).Metadata
}
function Install-CafeBootstrapAtRoot([string]$Root,[string]$BundleDirectory,[string]$PublisherKeySha256) {
    # Private fixture boundary; the only exported installer uses the fixed per-user store.
    $Root=Resolve-Artifact $Root $true
    $key=Read-Artifact (Join-Path $Root 'publisher-key.xml') 8192
    $bundle=Read-BootstrapBundle $BundleDirectory $key $PublisherKeySha256
    if($bundle.Metadata.profile -ceq 'shared-entry'){throw 'Use the separate shared generation provisioner.'}
    $destination=Resolve-Artifact (Join-Path $Root 'bootstrap') $true $true
    if(Test-ArtifactExists $destination){
        $installed=Read-BootstrapBundle $destination $key $PublisherKeySha256
        if($installed.Digest -cne $bundle.Digest){throw 'Existing bootstrap cannot be replaced in place.'}
        return [pscustomobject]@{Status='AlreadyProvisioned';Profile=$bundle.Metadata.profile}
    }
    $null=Publish-BootstrapDirectory $destination $bundle $key $PublisherKeySha256
    return [pscustomobject]@{Status='Provisioned';Profile=$bundle.Metadata.profile}
}
function Install-CafeManagedBootstrap {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$BundleDirectory,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256)
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){throw 'Test mode cannot provision a bootstrap.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local){throw 'Local application data is unavailable.'}
    $root=Join-Path $local 'CafeLauncher\Managed'
    $null=Test-CafeManagedBootstrapBundle -BundleDirectory $BundleDirectory -PublicKeyPath (Join-Path $root 'publisher-key.xml') -PublisherKeySha256 $PublisherKeySha256
    if($PSCmdlet.ShouldProcess('Fixed per-user Cafe store','Provision verified bootstrap only if absent')){
        Install-CafeBootstrapAtRoot $root $BundleDirectory $PublisherKeySha256
    }
}
function Install-CafeSharedEntryAtRoot([string]$Root,[string]$BundleDirectory,[string]$PublisherKeySha256) {
    # Only a signed, two-file generation can write here. This is not enrollment,
    # does not create the trust key or marker, and never changes current.json.
    $Root=Resolve-Artifact $Root $true
    $key=Read-Artifact (Join-Path $Root 'publisher-key.xml') 8192
    $bundle=Read-BootstrapBundle $BundleDirectory $key $PublisherKeySha256
    if($bundle.Metadata.profile -cne 'shared-entry'){throw 'Expected a signed shared entry bundle.'}
    $payload=$bundle.Payload
    $coreHash=Get-ArtifactHash $payload['CafeManagedCore.psm1']
    $resolverHash=Get-ArtifactHash $payload['Resolve-CafeSharedEntry.ps1']
    $resolver=$script:Utf8.GetString($payload['Resolve-CafeSharedEntry.ps1'])
    $corePin=[regex]::Matches($resolver,"(?m)^    \x24corePin='([a-f0-9]{64})'$")
    if($corePin.Count -ne 1 -or $corePin[0].Groups[1].Value -cne $coreHash){throw 'Generation core pin mismatch.'}
    $directory=Resolve-Artifact (Join-Path $Root 'shared-bootstrap') $true $true
    [void][IO.Directory]::CreateDirectory($directory)
    $lock=[IO.FileStream]::new((Resolve-Artifact (Join-Path $directory 'provision.lock') $false $true),'OpenOrCreate','ReadWrite','None')
    try{
        $items=[ordered]@{}
        $items.Add(($coreHash+'.psm1'),$payload['CafeManagedCore.psm1'])
        $items.Add(($resolverHash+'.ps1'),$payload['Resolve-CafeSharedEntry.ps1'])
        # Do not modify a generation in place. Move each identical content-addressed
        # file atomically; publish the resolver only after its dependency exists.
        foreach($child in $items.Keys){
            $data=$items[$child]
            $target=Resolve-Artifact (Join-Path $directory $child) $false $true
            if(-not (Test-ArtifactExists $target)){
                $stage=Join-Path $directory ('.stage-'+[guid]::NewGuid().ToString('N'))
                try{Write-Artifact $stage $data;[IO.File]::Move($stage,$target)}
                finally{[IO.File]::Delete($stage)}
            }
            if((Get-ArtifactHash (Read-Artifact $target 256KB)) -cne (Get-ArtifactHash $data)){throw 'Existing generation bytes do not match; repair locally.'}
        }
        return [pscustomobject]@{Status='GenerationReady';ResolverSha256=$resolverHash;CoreSha256=$coreHash}
    }finally{$lock.Dispose()}
}
function Install-CafeSharedEntryGeneration {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$BundleDirectory,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256)
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){throw 'Test mode cannot provision a generation.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local){throw 'Local application data is unavailable.'}
    $root=Join-Path $local 'CafeLauncher\Managed'
    if($PSCmdlet.ShouldProcess('Fixed per-user Cafe store','Install verified launcher generation without replacing prior generations')){
        Install-CafeSharedEntryAtRoot $root $BundleDirectory $PublisherKeySha256
    }
}

# Review-only host entry. The caller is the independently trusted local bootstrap;
# the ordinary tray and pairing flows do not import or invoke this entry.
function Invoke-CafeManagedUpdateHostAtRoot([string]$Root,[string]$PublisherKeySha256,[string]$RunTrigger,
        [scriptblock]$LocalRouteIdleCheck,[scriptblock]$Dispatch) {
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    try {
        $Root=Resolve-Artifact $Root $true
        $keyPath=Resolve-Artifact (Join-Path $Root 'publisher-key.xml') $false
        $bootstrap=Resolve-Artifact (Join-Path $Root 'bootstrap') $true
        $handles.Add([IO.FileStream]::new($keyPath,'Open','Read','Read'))
        $public=Read-Artifact $keyPath 8192
        $bundle=Read-BootstrapBundle $bootstrap $public $PublisherKeySha256
        if($bundle.Metadata.profile -cnotin @('base','open-cafe')){throw 'This entry requires the signed Home bootstrap.'}
        foreach($name in @($bundle.Payload.Keys)+@($script:Meta,$script:Sig)){
            $path=Resolve-Artifact (Join-Path $bootstrap $name) $false
            $handles.Add([IO.FileStream]::new($path,'Open','Read','Read'))
        }
        # Keep exact verified file contents unreplaceable until module imports and
        # the bounded supervisor transaction return. Revalidate after acquiring handles.
        $locked=Read-BootstrapBundle $bootstrap $public $PublisherKeySha256
        if($locked.Digest -cne $bundle.Digest){throw 'Home bootstrap changed during verification.'}
        return (& $Dispatch $Root $bootstrap $RunTrigger $LocalRouteIdleCheck)
    } finally {
        foreach($handle in $handles){$handle.Dispose()}
    }
}

function Invoke-CafeManagedHomeUpdateHost {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256,
        [Parameter(Mandatory)][ValidateSet('Startup','Scheduled')][string]$RunTrigger,
        [Parameter(Mandatory)][scriptblock]$LocalRouteIdleCheck
    )
    # Publisher pin and local eligibility callback come only from the trusted
    # installed controller. Never load this module via the portable BAT or a timer
    # in the ordinary tray. A controller must have established ownership first.
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){
        return [pscustomobject]@{Status='Disabled'}
    }
    $session=[Diagnostics.Process]::GetCurrentProcess()
    try {if($session.SessionId -eq 0){return [pscustomobject]@{Status='Disabled'}}}
    finally {$session.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local){return [pscustomobject]@{Status='Disabled'}}
    $root=Join-Path $local 'CafeLauncher\Managed'
    try {
        Invoke-CafeManagedUpdateHostAtRoot $root $PublisherKeySha256 $RunTrigger $LocalRouteIdleCheck {
            param($VerifiedRoot,$VerifiedBootstrap,$Trigger,$TrustedLocalIdle)
            $desktop=Import-Module (Join-Path $VerifiedBootstrap 'CafeManagedDesktop.psm1') -PassThru -DisableNameChecking -ErrorAction Stop
            $native=Import-Module (Join-Path $VerifiedBootstrap 'CafeManagedWindowsLifecycle.psm1') -PassThru -DisableNameChecking -ErrorAction Stop
            $supervisor=Import-Module (Join-Path $VerifiedBootstrap 'CafeManagedSupervisor.psm1') -PassThru -DisableNameChecking -ErrorAction Stop
            $composedIdle={
                param($store)
                # External policy accounts for legacy handoff and Windows desktop
                # availability. Require a real boolean and fail closed on uncertainty.
                $clear=& $TrustedLocalIdle $store
                if($clear -isnot [bool] -or -not $clear){return $false}
                $pendingUnpair=Join-Path ([IO.Path]::GetDirectoryName($store)) 'HomeRemote\UnpairPending'
                try {$null=[IO.File]::GetAttributes($pendingUnpair);return $false}
                catch [IO.FileNotFoundException] {}
                return (& $desktop {param($p) Test-CafeManagedDesktopSessionIdle -Root $p} $store)
            }.GetNewClosure()
            $adapter=& $native {param($p,$idle) New-CafeManagedWindowsLifecycle -Root $p -InteractiveIdleCheck $idle} $VerifiedRoot $composedIdle
            # No AllowColdStart, ad hoc restart, or custom stage/URL in the
            # trusted host entry. The supervisor governs cadence, authenticated
            # post-update health and rollback; it never runs a remote job itself.
            & $supervisor {param($p,$l,$t) Invoke-CafeManagedSupervisor -Root $p -Lifecycle $l -RunTrigger $t} $VerifiedRoot $adapter $Trigger
        }
    }catch {
        # Do not include paths/exception text in a future app-facing result.
        return [pscustomobject]@{Status='ManagedHostUnavailable'}
    }
}

Export-ModuleMember -Function New-CafeManagedBootstrapBundle,Test-CafeManagedBootstrapBundle,Install-CafeManagedBootstrap,Install-CafeSharedEntryGeneration,Invoke-CafeManagedHomeUpdateHost
