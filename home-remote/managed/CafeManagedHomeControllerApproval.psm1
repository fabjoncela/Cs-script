#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:PublisherPin = '150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'

function Assert-CafeControllerPath([string]$Path,[bool]$Directory) {
    if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>"|%!?*^&]+\z' -or
       [IO.Path]::GetFullPath($Path) -ine $Path -or
       ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Expected a fixed local controller path.'
    }
    for($part=$Path;$part;$part=[IO.Path]::GetDirectoryName($part)){
        $attr=[IO.File]::GetAttributes($part)
        if(($attr -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($attr -band [IO.FileAttributes]::Directory) -ne ($Directory -or $part -ine $Path)){
            throw 'A controller input was redirected.'
        }
    }
}

function Get-CafeControllerFile([string]$Path,[int]$Max,[Collections.Generic.List[IO.FileStream]]$Handles){
    Assert-CafeControllerPath $Path $false
    $reader=[IO.FileStream]::new($Path,'Open','Read','Read')
    $Handles.Add($reader)
    if($reader.Length -lt 1 -or $reader.Length -gt $Max){throw 'A controller input exceeds its size limit.'}
    $buffer=[byte[]]::new([int]$reader.Length)
    for($i=0;$i -lt $buffer.Length;){
        $n=$reader.Read($buffer,$i,$buffer.Length-$i)
        if($n -eq 0){throw 'A controller input changed length.'}
        $i+=$n
    }
    if($reader.ReadByte() -ne -1){throw 'A controller input changed length.'}
    return ,$buffer
}

function Get-CafeControllerDigest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}

function Test-CafeControllerHex($Value) {return ($Value -is [string] -and $Value -cmatch '\A[a-f0-9]{64}\z')}
function Read-CafeHomeLocalApprovalAtRoot($Root,[string]$PublisherPin,[string]$OwnerSid,[Collections.Generic.List[IO.FileStream]]$Handles){
    $entry=Join-Path $Root 'entry'
    $inputs=Join-Path $Root 'home-setup-input'
    $key=Join-Path $entry 'home-setup-publisher.xml'
    $controller=Join-Path $entry 'CafeManagedUpdateHost.exe'
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $public=Get-CafeControllerFile $key 8192 $Handles
    if((Get-CafeControllerDigest $public) -cne $PublisherPin){throw 'Publisher fingerprint mismatch.'}
    $xml=$utf.GetString($public).TrimStart([char]0xfeff).Trim()
    if($xml -cnotmatch '\A<RSAKeyValue>\s*<Modulus>[A-Za-z0-9+/=\s]+</Modulus>\s*<Exponent>AQAB</Exponent>\s*</RSAKeyValue>\z'){
        throw 'The controller requires public-only RSA XML.'
    }
    $manifest=Get-CafeControllerFile (Join-Path $entry 'home-setup-controller.json') 4096 $Handles
    $signature=Get-CafeControllerFile (Join-Path $entry 'home-setup-controller.sig') 512 $Handles
    $approval=Get-CafeControllerFile (Join-Path $inputs 'home-setup-policy.json') 8192 $Handles
    $approvedSignature=Get-CafeControllerFile (Join-Path $inputs 'home-setup-policy.sig') 512 $Handles
    $rsa=[Security.Cryptography.RSACng]::new()
    try{
        $rsa.FromXmlString($xml)
        if($rsa.KeySize -lt 3072 -or $signature.Length -ne ($rsa.KeySize / 8) -or
           $approvedSignature.Length -ne ($rsa.KeySize / 8) -or
           -not $rsa.VerifyData($manifest,$signature,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1) -or
           -not $rsa.VerifyData($approval,$approvedSignature,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){
            throw 'Controller or local approval signature mismatch.'
        }
    }finally{$rsa.Dispose()}
    $m=$utf.GetString($manifest)|ConvertFrom-Json -ErrorAction Stop
    $p=$utf.GetString($approval)|ConvertFrom-Json -ErrorAction Stop
    Assert-CafeHomeApprovalFields $m @('schema','scope','version','sha256','bytes')
    Assert-CafeHomeApprovalFields $p @('schema','scope','ownerSid','controllerSha256','legacyLauncherPath','legacyLauncherSha256','legacySignInArgumentsSha256','runtimeVersion','homeBootstrapManifestSha256')
    if($m.schema -isnot [int] -or $m.schema -ne 1 -or $m.scope -cne 'CafeHomeMigrationController' -or
       $m.version -isnot [string] -or $m.version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       -not (Test-CafeControllerHex $m.sha256) -or ($m.bytes -isnot [int] -and $m.bytes -isnot [long]) -or
       $p.schema -isnot [int] -or $p.schema -ne 1 -or $p.scope -cne 'CafeHomeLocalSetupApproval' -or
       $p.ownerSid -isnot [string] -or $p.ownerSid -cne $OwnerSid -or
       $p.legacyLauncherPath -isnot [string] -or $p.legacyLauncherPath -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>"|%!?*^&]+\\[cC][aA][fF][eE][A-Za-z0-9 ._()-]*\.[bB][aA][tT]\z' -or
       $p.legacyLauncherPath.StartsWith(($Root+'\'),[StringComparison]::OrdinalIgnoreCase) -or
       $p.runtimeVersion -isnot [string] -or $p.runtimeVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       -not (Test-CafeControllerHex $p.legacyLauncherSha256) -or -not (Test-CafeControllerHex $p.legacySignInArgumentsSha256) -or
       -not (Test-CafeControllerHex $p.homeBootstrapManifestSha256) -or
       $p.controllerSha256 -isnot [string] -or $p.controllerSha256 -cne $m.sha256){
        throw 'Unexpected native Home approval policy.'
    }
    $bytes=Get-CafeControllerFile $controller 32MB $Handles
    if($bytes.Length -ne $m.bytes -or (Get-CafeControllerDigest $bytes) -cne $m.sha256){throw 'Native controller bytes mismatch.'}
    return [pscustomobject]@{OwnerSid=$OwnerSid;Root=$Root;Key=$key;Pin=$PublisherPin;Controller=$controller
        ControllerSha256=$m.sha256;Legacy=$p.legacyLauncherPath;LegacyPin=$p.legacyLauncherSha256
        SignInPin=$p.legacySignInArgumentsSha256;Version=$p.runtimeVersion;BootstrapManifestPin=$p.homeBootstrapManifestSha256
        Release=(Join-Path $inputs 'release');Bootstrap=(Join-Path $inputs 'bootstrap')}
}

function Assert-CafeHomeApprovalFields($Object,[string[]]$Names) {
    if($Object -isnot [pscustomobject] -or @($Object.PSObject.Properties.Name).Count -ne $Names.Count){
        throw 'Unexpected approval properties.'
    }
    foreach($name in $Names){
        if($name -cnotin $Object.PSObject.Properties.Name){throw 'Required approval property absent.'}
    }
}

function Read-CafeHomeLocalApproval([string]$OwnerSid,[Collections.Generic.List[IO.FileStream]]$Handles){
    if($OwnerSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){throw 'Unexpected owner.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){throw 'Unexpected local profile.'}
    return (Read-CafeHomeLocalApprovalAtRoot (Join-Path $local 'CafeLauncher\Managed') $script:PublisherPin $OwnerSid $Handles)
}

Export-ModuleMember -Function Read-CafeHomeLocalApproval
