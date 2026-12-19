#Requires -Version 5.1
# Review verifier only: no process, scheduled task, network or Settings integration.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$managed=Join-Path $PSScriptRoot '..\managed'
$script:Core=Import-Module (Join-Path $managed 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$script:Provision=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Open-CafeHomeStartBrokerApproval([string]$Root,[string]$PublisherPin,[string]$ExpectedVersion){
    $file=$null
    $accepted=$false
    try{
        $p=$script:Provision
        $directory=& $p {param($path) Resolve-Artifact $path $true} $Root
        if([IO.Path]::GetFileName($directory) -cne 'StartBroker'){throw 'Unexpected broker directory.'}
        $descriptor=& $p {
            param($d,$pin)
            $keyBytes=Read-Artifact (Join-Path $d 'starter-publisher.xml') 8192
            $manifest=Read-Artifact (Join-Path $d 'starter-capability.json') 4096
            $signature=Read-Artifact (Join-Path $d 'starter-capability.sig') 512
            if((Get-ArtifactHash $keyBytes) -cne $pin){throw 'Unapproved starter publisher.'}
            $key=Read-PublisherKey $keyBytes $false
            try{
                if($key.KeySize -lt 3072 -or $signature.Length -ne ($key.KeySize / 8) -or
                   -not $key.VerifyData($manifest,$signature,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){
                    throw 'Starter capability signature did not verify.'
                }
            }finally{$key.Dispose()}
            return ,$manifest
        } $directory $PublisherPin
        $raw=$script:Utf8.GetString($descriptor)
        if(-not $raw.TrimStart().StartsWith('{')){throw 'Expected exact starter capability object.'}
        $fields=@('schema','scope','action','version','sha256','bytes')
        $cap=& $script:Core {
            param($text,$fields)
            $counts=@{}
            foreach($name in $fields){$counts[$name]=1}
            Assert-CafeManagedJsonKeys $text $counts
            $data=$text|ConvertFrom-Json
            if(-not (Test-CafeManagedFields $data $fields) -or -not (Test-CafeManagedInteger $data.schema 1 1) -or
               -not (Test-CafeManagedInteger $data.bytes 128 16MB) -or $data.version -isnot [string]){
                throw 'Invalid starter capability fields.'
            }
            $null=Get-CafeManagedVersion $data.version
            return $data
        } $raw $fields
        if($cap.scope -isnot [string] -or $cap.scope -cne 'CafeHomeStartBroker' -or
           $cap.action -isnot [string] -or $cap.action -cne 'start-home-agent' -or $cap.version -cne $ExpectedVersion -or
           $cap.sha256 -isnot [string] -or $cap.sha256 -cnotmatch '\A[a-f0-9]{64}\z'){
            throw 'Starter capability does not match the approved exact version or start-only scope.'
        }
        $exe=& $p {param($d) Resolve-Artifact (Join-Path $d 'CafeHomeStartBroker.exe') $false} $directory
        $file=[IO.FileStream]::new($exe,'Open','Read','Read')
        if(-not [CafeBootstrapIdentity]::SingleRegular($file.SafeFileHandle) -or $file.Length -ne $cap.bytes -or
           $file.ReadByte() -ne 0x4d -or $file.ReadByte() -ne 0x5a){throw 'Starter is not the exact expected regular executable.'}
        $header=[IO.BinaryReader]::new($file,[Text.Encoding]::ASCII,$true)
        try{
            $file.Position=0x3c
            $peOffset=$header.ReadInt32()
            if($peOffset -lt 64 -or $peOffset -gt ($file.Length-4)){throw 'Invalid starter executable constitution.'}
            $file.Position=$peOffset
            if($header.ReadUInt32() -ne 0x00004550){throw 'Invalid starter executable PE signature.'}
        }finally{$header.Dispose()}
        $file.Position=0
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($file)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($digest -cne $cap.sha256){throw 'Starter executable changed.'}
        $accepted=$true
        return [pscustomobject]@{Scope='CafeHomeStartBroker';Action='start-home-agent';Version=$cap.version;Executable=$exe;Lease=$file}
    }finally{if($file -and -not $accepted){$file.Dispose()}}
}

function Open-CafeHomeStartBroker {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$AuthorizedWindowsOwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ExpectedInstalledVersion,
        [Parameter(Mandatory)][switch]$ExplicitLocalOptIn
    )
    # Only a trusted local installer/controller could supply the consent and pin.
    # This exported verifier doesn't install a task, start the binary, or
    # establish Windows session eligibility to service a remote request.
    if(-not $ExplicitLocalOptIn -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){
        throw 'An explicit local Home start opt-in is required.'
    }
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $process=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.IsSystem -or $id.User.Value -cne $AuthorizedWindowsOwnerSid -or $process.SessionId -eq 0 -or
           ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Starter approval requires the ordinary paired Windows user.'
        }
    }finally{$process.Dispose();$id.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){throw 'Could not verify the local Windows profile.'}
    $cafeProfile=Join-Path $local 'CafeLauncher'
    $homeRoot=Join-Path $cafeProfile 'HomeRemote'
    & $script:Provision {
        param($cafeProfile,$homeDirectory,$utf8)
        if(Test-ArtifactExists (Join-Path $homeDirectory 'UnpairPending')){throw 'Home Remote is being unpaired.'}
        $null=Resolve-Artifact (Join-Path $homeDirectory 'Device.json') $false
        $settings=$utf8.GetString((Read-Artifact (Join-Path $cafeProfile 'DeviceSettings.json') 1MB))|ConvertFrom-Json
        if($settings.Environment -cne 'HomePC'){throw 'Starter approval is only for Home PC mode.'}
    } $cafeProfile $homeRoot $script:Utf8
    return (Open-CafeHomeStartBrokerApproval (Join-Path $homeRoot 'StartBroker') $IndependentPublisherPin $ExpectedInstalledVersion)
}

Export-ModuleMember -Function Open-CafeHomeStartBroker
