
#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Root)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert-LocalItem([string]$path,[bool]$directory) {
    for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $a=[IO.File]::GetAttributes($p)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($a -band [IO.FileAttributes]::Directory) -ne ($directory -or $p -ine $path)){throw 'Unsafe managed path.'}
    }
}
function Read-LocalBytes([string]$path,[int]$max) {
    Assert-LocalItem $path $false
    $f=[IO.FileStream]::new($path,'Open','Read',([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    try{
        if($f.Length -lt 1 -or $f.Length -gt $max){throw 'Invalid managed file length.'}
        $b=[byte[]]::new([int]$f.Length)
        for($offset=0;$offset -lt $b.Length;$offset+=$count){
            $count=$f.Read($b,$offset,$b.Length-$offset)
            if($count -lt 1){throw 'Truncated managed file.'}
        }
        if($f.ReadByte() -ne -1){throw 'Managed file changed.'}
        return ,$b
    }finally{$f.Dispose()}
}
function Get-Digest([byte[]]$b) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($b)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Enter-SharedLock([string]$name) {
    $path=Join-Path $Root $name
    try{if(([IO.File]::GetAttributes($path)) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)){throw 'Unsafe managed lock.'}}
    catch [IO.FileNotFoundException]{}
    return [IO.FileStream]::new($path,'OpenOrCreate','ReadWrite','None')
}
$expected=[IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'CafeLauncher\Managed'))
if([IO.Path]::GetFullPath($Root) -ine $expected){throw 'Unexpected managed root.'}
$Root=$expected
Assert-LocalItem $Root $true
if([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Root)).DriveType -ne [IO.DriveType]::Fixed){throw 'Expected a fixed local drive.'}
$utf8=[Text.UTF8Encoding]::new($false,$true)
$activity=$null;$session=$null
try{
    $activity=Enter-SharedLock 'activity.lock'
    $policy=$utf8.GetString((Read-LocalBytes (Join-Path $Root 'shared-launch.json') 256))
    $match=[regex]::Match($policy,'\A\{"schema":1,"distribution":"(HomePC|InternetCafe)","publisherKeySha256":"([a-f0-9]{64})"\}\z')
    if(-not $match.Success -or (Get-Digest (Read-LocalBytes (Join-Path $Root 'publisher-key.xml') 8192)) -cne $match.Groups[2].Value){
        throw 'Managed publisher approval is invalid.'
    }
    $distribution=$match.Groups[1].Value
    $coreOnly=$distribution -ceq 'InternetCafe'
    $settingsPath=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'DeviceSettings.json'
    $deviceMode='InternetCafe'
    try{
        $settings=ConvertFrom-Json -InputObject ($utf8.GetString((Read-LocalBytes $settingsPath 1MB)))
        if($settings.Environment -isnot [string] -or $settings.Environment -cnotin @('InternetCafe','HomePC')){
            throw 'Unrecognized Cafe device mode.'
        }
        $deviceMode=$settings.Environment
    }catch [IO.FileNotFoundException]{}
    if($deviceMode -cne $distribution){throw 'Cafe device mode does not match the approved distribution.'}
    if(-not $coreOnly){
        $homeMarker=$utf8.GetString((Read-LocalBytes (Join-Path $Root 'migration.json') 256))
        $homePublisher=$match.Groups[2].Value
        $markerPattern='\A(?:\{"schema":1,"publisherKeySha256":"'+$homePublisher+'"\}|\{"schema":2,"publisherKeySha256":"'+$homePublisher+'","homeRouteIntentSha256":"[a-f0-9]{64}"\})\z'
        if($homeMarker -cnotmatch $markerPattern){
            throw 'The shared launch marker is not Home Remote migration approval.'
        }
    }
    $corePin='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
    $modulePath=Join-Path (Join-Path $Root 'shared-bootstrap') ($corePin+'.psm1')
    $module=$utf8.GetString((Read-LocalBytes $modulePath 131072))
    if($module[0] -eq [char]0xfeff -or $module -match '\r(?!\n)'){throw 'Invalid bootstrap encoding.'}
    $module=$module.Replace(([string][char]13+[string][char]10),[string][char]10)
    if((Get-Digest ($utf8.GetBytes($module))) -cne $corePin){throw 'Managed verifier did not match its launcher pin.'}
    # Use the verified bytes already read, not a second copy at the filename.
    $verifiedModule=New-Module -Name CafeSharedEntryCore -ScriptBlock ([scriptblock]::Create($module))
    $selection=& $verifiedModule {
        param($path,$isCoreOnly)
        Get-CafeManagedCurrent -Root $path -CoreOnly:$isCoreOnly
    } $Root $coreOnly
    if($selection.Status -cne 'Active' -or -not $selection.Confirmed){throw 'No confirmed managed release.'}
    $target=Join-Path (Join-Path (Join-Path $Root 'versions') $selection.Version) 'cafe.bat'
    if($selection.LauncherPath -ine $target){throw 'Unexpected managed launcher path.'}
    $session=Enter-SharedLock 'desktop-session.lock'
    try{
        $null=[IO.File]::GetAttributes((Join-Path $Root 'desktop-handoff-in-doubt.json'))
        throw 'Managed desktop requires local recovery.'
    }catch [IO.FileNotFoundException]{}
    $binary=Read-LocalBytes $target 4MB
    if((Get-Digest $binary) -cne $selection.LauncherSha256){throw 'Managed launcher bytes changed after verification.'}
    $lines=$utf8.GetString($binary) -split '\r\n'
    $header=@($lines|Select-Object -First 32)
    if($header -cnotcontains '# CAFE_SHARED_MANAGED_V1'){throw 'Release does not support the shared managed entry.'}
    $result=[pscustomobject]@{Path=$target;Lines=$lines;Session=$session}
    $session=$null
    return $result
}finally{
    if($session){$session.Dispose()}
    if($activity){$activity.Dispose()}
}
