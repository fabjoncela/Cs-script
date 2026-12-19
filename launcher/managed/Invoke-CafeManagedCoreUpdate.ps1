#Requires -Version 5.1
<#
.SYNOPSIS
Checks the installed .10 Internet Cafe pilot or opts in to one authenticated update.
#>
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
param([switch]$Update)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

$publisher='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
$resolver='cdb9f32e896d84bc0ff4f645badb632852abcf04a7f987544a9fed07cdabbae0'
$entrySha='992b8d4a25c96c6737572a214537d6218ad549ff147dc5c2bf39a4a2db36831a'
$dependencies=[ordered]@{
    'launcher\managed\CafeManagedCoreUpdate.psm1'='cdc7d9750fe861d722f84e48e4b67ed8eeda96848c57b7a5c7548035d137f119'
    'home-remote\managed\CafeManagedCore.psm1'='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
    'home-remote\managed\CafeManagedGitHub.psm1'='f9d83b01f10e35ff7f0b8057a1ac2e662ecfb4490d0a1939dc8cf6946c9db607'
}
$router="@echo off`r`n@if not exist ""%~dp0..\shared-launch.json"" exit /b 31`r`n@""%~dp0verified-cafe.bat""`r`n"

function Test-OperatorPath([string]$Path,[bool]$Directory,[switch]$AllowMissing){
    $p=[IO.Path]::GetFullPath($Path)
    if($p -notmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or
        ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($p))).DriveType -ne [IO.DriveType]::Fixed){throw 'Unsafe local path.'}
    $exists=$true
    for($part=$p;$part;$part=[IO.Path]::GetDirectoryName($part)){
        try{$a=[IO.File]::GetAttributes($part)}
        catch [IO.FileNotFoundException] {if($AllowMissing){$exists=$false;continue};throw}
        catch [IO.DirectoryNotFoundException] {if($AllowMissing){$exists=$false;continue};throw}
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
            ([bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $part -ine $p))){throw 'Unsafe local item.'}
    }
    return $exists
}
function Read-OperatorBytes([string]$Path,[int]$Max){
    $null=Test-OperatorPath $Path $false
    $stream=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{
        if($stream.Length -lt 1 -or $stream.Length -gt $Max){throw 'Unexpected file length.'}
        $data=[byte[]]::new([int]$stream.Length)
        for($n=0;$n -lt $data.Length;$n+=$count){
            $count=$stream.Read($data,$n,$data.Length-$n)
            if($count -lt 1){throw 'Truncated local file.'}
        }
        return ,$data
    }finally{$stream.Dispose()}
}
function Get-OperatorDigest([byte[]]$Data){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Data)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Read-OperatorDependencies([string]$Source,[Collections.IDictionary]$Pinned){
    $null=Test-OperatorPath $Source $true
    $data=[ordered]@{}
    foreach($relative in $Pinned.Keys){
        $bytes=Read-OperatorBytes (Join-Path $Source $relative) 128KB
        # A Windows checkout may use CRLF. Verify and execute the canonical LF
        # bytes, never the unchecked source representation.
        $utf=[Text.UTF8Encoding]::new($false,$true)
        $s=$utf.GetString($bytes)
        if($s[0] -eq [char]0xfeff -or $s -match '\r(?!\n)'){throw 'Unexpected update dependency encoding.'}
        $bytes=$utf.GetBytes($s.Replace(([string][char]13+[string][char]10),[string][char]10))
        if((Get-OperatorDigest $bytes) -cne $Pinned[$relative]){throw 'Reviewed update dependency did not match its pin.'}
        $data[$relative]=$bytes
    }
    return $data
}
function Assert-OperatorStore([string]$Root,[string]$Publisher,[string]$Resolver,[string]$BootstrapEntry){
    $null=Test-OperatorPath $Root $true
    $profile=[IO.Path]::GetDirectoryName($Root)
    if((Test-OperatorPath (Join-Path $profile 'HomeRemote') $true -AllowMissing) -or
        (Test-OperatorPath (Join-Path $Root 'migration.json') $false -AllowMissing)){throw 'Home Mode data is not eligible.'}
    $u=[Text.UTF8Encoding]::new($false,$true)
    $device=Join-Path $profile 'DeviceSettings.json'
    if(Test-OperatorPath $device $false -AllowMissing){
        $settings=$u.GetString((Read-OperatorBytes $device 1MB)) | ConvertFrom-Json
        if($settings.Environment -cne 'InternetCafe'){throw 'This account is not in Internet Cafe mode.'}
    }
    if((Get-OperatorDigest (Read-OperatorBytes (Join-Path $Root 'publisher-key.xml') 8192)) -cne $Publisher -or
        $u.GetString((Read-OperatorBytes (Join-Path $Root 'shared-launch.json') 512)) -cne
        ('{"schema":1,"distribution":"InternetCafe","publisherKeySha256":"'+$Publisher+'"}')){
        throw 'Expected the independently approved Internet Cafe publisher.'
    }
    if((Get-OperatorDigest (Read-OperatorBytes (Join-Path $Root ('shared-bootstrap\'+$Resolver+'.ps1')) 64KB)) -cne $Resolver -or
        (Get-OperatorDigest (Read-OperatorBytes (Join-Path $Root ('shared-bootstrap\'+$dependencies['home-remote\managed\CafeManagedCore.psm1']+'.psm1')) 128KB)) -cne
            $dependencies['home-remote\managed\CafeManagedCore.psm1']){
        throw 'Expected the stable verified Cafe resolver.'
    }
    if($u.GetString((Read-OperatorBytes (Join-Path $Root 'entry\cafe.bat') 512)) -cne $router -or
       (Get-OperatorDigest (Read-OperatorBytes (Join-Path $Root 'entry\verified-cafe.bat') 4MB)) -cne $BootstrapEntry){
        throw 'The installed .10 Cafe entry does not match the reviewed pilot.'
    }
}
function New-OperatorResult([string]$Status,[string]$Version){
    if($Version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z'){$Version=$null}
    $known=@('Ready','Updated','AlreadyCurrent','NoEligibleRelease','NoManagedStore','HomeOrUnrecognizedStore',
        'WrongUserContext','UpdateNotApproved','InputVerificationFailed','CurrentNeedsReview','RepairRequired',
        'PublisherKeyRequired','VerificationFailed','NotApproved','SelectionChanged','DowngradeRejected','ProbeRejected',
        'Busy','DeferredBusy','ReleaseFeedUnavailable','ReleaseDownloadUnavailable','StagingFailed',
        'VersionMismatch','InvalidRelease','InvalidRoot','UntrustedPublisher','VersionConflict','StageFailed','ReleaseVerificationFailed','InvalidUpdateResult','UpdateFailed')
    if($Status -cnotin $known){$Status='InvalidUpdateResult'}
    [pscustomobject]@{Status=$Status;Version=$Version;Changed=$Status -ceq 'Updated'}
}
function Invoke-OperatorIntent([bool]$RunUpdate,[bool]$Approved,[scriptblock]$ReadCurrent,[scriptblock]$Run){
    $current=& $ReadCurrent
    if($current.Status -cne 'Active' -or -not $current.Confirmed){return (New-OperatorResult 'RepairRequired' $current.Version)}
    if(-not $RunUpdate){return (New-OperatorResult 'Ready' $current.Version)}
    if(-not $Approved){return (New-OperatorResult 'UpdateNotApproved' $current.Version)}
    $result=& $Run
    return (New-OperatorResult $result.Status $result.Version)
}

if($env:OS -cne 'Windows_NT' -or -not [Environment]::UserInteractive -or
    $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
    $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){
    return (New-OperatorResult 'WrongUserContext' $null)
}
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$process=[Diagnostics.Process]::GetCurrentProcess()
try{
    if($id.IsSystem -or $process.SessionId -eq 0 -or
        ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        return (New-OperatorResult 'WrongUserContext' $null)
    }
}finally{$process.Dispose();$id.Dispose()}
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
if(-not $local -or $env:LOCALAPPDATA -ine $local){return (New-OperatorResult 'WrongUserContext' $null)}
$root=Join-Path $local 'CafeLauncher\Managed'
try{
    if(-not (Test-OperatorPath $root $true -AllowMissing)){return (New-OperatorResult 'NoManagedStore' $null)}
    Assert-OperatorStore $root $publisher $resolver $entrySha
}catch{return (New-OperatorResult 'HomeOrUnrecognizedStore' $null)}

$owned=[Collections.Generic.List[string]]::new()
$dirs=[Collections.Generic.List[string]]::new()
$loaded=$null
$stage=$null
try{
    # No existing module of these names is allowed to satisfy a pinned import.
    if(Get-Module -Name @('CafeManagedCoreUpdate','CafeManagedCore','CafeManagedGitHub')){
        return (New-OperatorResult 'InputVerificationFailed' $null)
    }
    $repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
    $payload=Read-OperatorDependencies $repo $dependencies
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $null=Test-OperatorPath $temp $true
    $stage=Join-Path $temp ('CafeCoreOperator-'+[guid]::NewGuid().ToString('N'))
    if(Test-OperatorPath $stage $true -AllowMissing){throw 'Operator stage unexpectedly exists.'}
    [void][IO.Directory]::CreateDirectory($stage)
    foreach($short in @('launcher','launcher\managed','home-remote','home-remote\managed')){
        $dir=Join-Path $stage $short
        [void][IO.Directory]::CreateDirectory($dir)
        $dirs.Add($dir)
    }
    foreach($short in $payload.Keys){
        $f=Join-Path $stage $short
        $null=Test-OperatorPath $f $false -AllowMissing
        $handle=[IO.FileStream]::new($f,'CreateNew','Write','None')
        $owned.Add($f)
        try{$handle.Write($payload[$short],0,$payload[$short].Length)}finally{$handle.Dispose()}
    }
    # Recheck the files that will actually be imported and keep them open
    # read-only for the whole operation; no resolution through PSModulePath.
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        foreach($short in $dependencies.Keys){
            $f=Join-Path $stage $short
            $null=Test-OperatorPath $f $false
            $handles.Add([IO.FileStream]::new($f,'Open','Read','Read'))
        }
        $null=Read-OperatorDependencies $stage $dependencies
        $loaded=Import-Module (Join-Path $stage 'launcher\managed\CafeManagedCoreUpdate.psm1') -DisableNameChecking -Force -PassThru
        $readCurrent={
            & $loaded {
                param($r,$pin)
                if(-not (Test-CoreUpdateApproval $r $pin)){return [pscustomobject]@{Status='NotApproved';Version=$null;Confirmed=$false}}
                & $script:core {param($r) Get-CafeManagedCurrent -Root $r -CoreOnly} $r
            } $root $publisher
        }
        $apply={
            try{
                Assert-OperatorStore $root $publisher $resolver $entrySha
                & $loaded {
                    param($pin,$resolver)
                    Invoke-CafeManagedCoreOnlyUpdate -IndependentPublisherPin $pin -StableResolverPin $resolver
                } $publisher $resolver
            }catch{New-OperatorResult 'UpdateFailed' $null}
        }
        $approved=$false
        if($Update){$approved=$PSCmdlet.ShouldProcess('This installed Internet Cafe copy','Check the signed GitHub runtime feed and update once while Cafe and CS2 are closed')}
        return (Invoke-OperatorIntent ([bool]$Update) $approved $readCurrent $apply)
    }finally{foreach($handle in $handles){$handle.Dispose()}}
}catch{return (New-OperatorResult 'InputVerificationFailed' $null)}
finally{
    if($loaded){Remove-Module -ModuleInfo $loaded -Force -ErrorAction SilentlyContinue}
    foreach($file in $owned){try{[IO.File]::Delete($file)}catch{}}
    for($i=$dirs.Count-1;$i -ge 0;$i--){try{[IO.Directory]::Delete($dirs[$i],$false)}catch{}}
    if($stage -and $dirs.Count){try{[IO.Directory]::Delete($stage,$false)}catch{}}
}
