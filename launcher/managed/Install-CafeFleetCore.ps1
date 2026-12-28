#Requires -Version 5.1
# Run only from an independently authenticated fleet bundle. The deployment
# controller must supply the signer, exact version, and user SID from approved
# policy, not from the package. Never run this as SYSTEM or elevated.
[CmdletBinding()]
param([switch]$DeploymentApproved,[string]$ExpectedUserSid,
      [string]$IndependentPublisherPin,[string]$ExpectedVersion,[switch]$ProvisionForegroundUpdate)

Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function New-CafeFleetResult([string]$Status,[int]$ExitCode,[string]$Shortcut='NotAttempted') {
    [pscustomobject]@{Schema=1;Status=$Status;Shortcut=$Shortcut;ExitCode=$ExitCode}
}
function Get-CafeFleetContext([string]$ExpectedSid) {
    if($env:OS -cne 'Windows_NT' -or -not [Environment]::UserInteractive){return $null}
    $identity=$null;$proc=$null
    try{
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        $proc=[Diagnostics.Process]::GetCurrentProcess()
        if($proc.SessionId -eq 0 -or $identity.User.Value -cne $ExpectedSid -or
           $identity.User.Value -in @('S-1-5-18','S-1-5-19','S-1-5-20') -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            return $null
        }
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if($local -and $env:LOCALAPPDATA -ieq $local){return $local}
    }catch{return $null}
    finally{if($proc){$proc.Dispose()};if($identity){$identity.Dispose()}}
}
function Resolve-CafeFleetPath([string]$Path,[bool]$Directory,[switch]$AllowMissing) {
    if($Path -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$' -or [IO.Path]::GetFullPath($Path) -ine $Path -or
       ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Expected a canonical fixed local path.'
    }
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        try{$a=[IO.File]::GetAttributes($p)}
        catch [IO.FileNotFoundException]{if($AllowMissing){continue};throw}
        catch [IO.DirectoryNotFoundException]{if($AllowMissing){continue};throw}
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $Path)){
            throw 'Unsafe Cafe fleet path.'
        }
    }
    return $Path
}
function Test-CafeFleetExists([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
}
function Get-CafeFleetFileHash([string]$Path,[long]$Limit) {
    $file=[IO.FileInfo]::new((Resolve-CafeFleetPath $Path $false))
    if($file.Length -lt 1 -or $file.Length -gt $Limit){throw 'Unexpected Cafe file length.'}
    return (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Test-CafeFleetMode([string]$CafeParent) {
    try{
        $null=Resolve-CafeFleetPath $CafeParent $true -AllowMissing
        if(Test-CafeFleetExists (Join-Path $CafeParent 'HomeRemote\Device.json')){return $false}
        $settings=Join-Path $CafeParent 'DeviceSettings.json'
        if(-not (Test-CafeFleetExists $settings)){return $true}
        $file=[IO.FileInfo]::new((Resolve-CafeFleetPath $settings $false))
        if($file.Length -lt 1 -or $file.Length -gt 1MB){return $false}
        $property=([IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json).PSObject.Properties['Environment']
        return ($property -and $property.Value -ceq 'InternetCafe')
    }catch{return $false}
}
function Get-CafeFleetBundle([string]$ScriptDirectory,[string]$Pin) {
    $root=Resolve-CafeFleetPath ([IO.Path]::GetFullPath((Join-Path $ScriptDirectory '../..'))) $true
    $publisher=Resolve-CafeFleetPath (Join-Path $root 'publisher-key.xml') $false
    if((Get-CafeFleetFileHash $publisher 8192) -cne $Pin){throw 'Bundle publisher did not match fleet policy.'}
    $null=Resolve-CafeFleetPath (Join-Path $root 'home-remote\managed\CafeManagedBootstrapProvision.psm1') $false
    [pscustomobject]@{
        Runtime=(Resolve-CafeFleetPath (Join-Path $root 'runtime') $true)
        Generation=(Resolve-CafeFleetPath (Join-Path $root 'generation') $true)
        Publisher=$publisher
        Installer=(Resolve-CafeFleetPath (Join-Path $root 'launcher\managed\CafeManagedFirstInstall.psm1') $false)
        Shortcut=(Resolve-CafeFleetPath (Join-Path $root 'launcher\managed\CafeManagedShortcut.psm1') $false)
        Core=(Resolve-CafeFleetPath (Join-Path $root 'home-remote\managed\CafeManagedCore.psm1') $false)
    }
}
function Get-CafeFleetRoutePin {
    $nl=[string][char]13+[char]10
    $route=('@echo off','@if not exist "%~dp0..\shared-launch.json" exit /b 31','@"%~dp0verified-cafe.bat"','') -join $nl
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($route))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Get-CafeFleetExisting([string]$Root,$Bundle,[string]$Pin,[string]$Version,$Foreground,[ref]$RecognizedRoute) {
    if(-not (Test-CafeFleetExists $Root)){return 'Missing'}
    try{
        $policy=[IO.FileInfo]::new((Resolve-CafeFleetPath (Join-Path $Root 'shared-launch.json') $false))
        if($policy.Length -gt 256 -or [IO.File]::ReadAllText($policy.FullName) -cne
           ('{"schema":1,"distribution":"InternetCafe","publisherKeySha256":"'+$Pin+'"}') -or
           (Get-CafeFleetFileHash (Join-Path $Root 'publisher-key.xml') 8192) -cne $Pin){return 'UnknownManagedStore'}
        $core=Import-Module -Name $Bundle.Core -DisableNameChecking -Force -PassThru
        $selected=& $core {param($path) Get-CafeManagedCurrent -Root $path -CoreOnly} $Root
        if($selected.Status -cne 'Active' -or -not $selected.Confirmed){return 'UnknownManagedStore'}
        if($selected.Version -cne $Version){return 'ManagedVersionMismatch'}
        $bootstrap=Join-Path $Root 'entry\verified-cafe.bat'
        if((Get-CafeFleetFileHash $bootstrap 4MB) -cne $selected.LauncherSha256){return 'UnknownManagedStore'}
        if(-not $Foreground -and (Get-CafeFleetFileHash (Join-Path $Root 'entry\cafe.bat') 1024) -cne (Get-CafeFleetRoutePin)){
            return 'UnknownManagedStore'
        }
        $header=([IO.File]::ReadAllLines($bootstrap) | Select-Object -First 32) -join [Environment]::NewLine
        $pins=[regex]::Matches($header,'\x24pin=''([a-f0-9]{64})''')
        if($pins.Count -ne 1 -or $header -cnotmatch '(?m)^# CAFE_SHARED_MANAGED_V1\r?$'){return 'UnknownManagedStore'}
        $shared=Join-Path $Root 'shared-bootstrap'
        $resolverPin=$pins[0].Groups[1].Value
        $resolver=Join-Path $shared ($resolverPin+'.ps1')
        if((Get-CafeFleetFileHash $resolver 64KB) -cne $resolverPin){return 'UnknownManagedStore'}
        $pins=[regex]::Matches([IO.File]::ReadAllText($resolver),'(?m)^\s*\x24corePin=''([a-f0-9]{64})''\s*$')
        if($pins.Count -ne 1){return 'UnknownManagedStore'}
        $corePin=$pins[0].Groups[1].Value
        if((Get-CafeFleetFileHash (Join-Path $shared ($corePin+'.psm1')) 128KB) -cne $corePin){return 'UnknownManagedStore'}
        if($Foreground){
            $helper=Resolve-CafeFleetPath (Join-Path $Foreground.Source 'launcher\managed\CafeManagedCoreLaunchProvision.psm1') $false
            $provision=Import-Module $helper -DisableNameChecking -PassThru -Force
            $plan=& $provision {
                param($source,$sid,$pub,$resolver,$bat)
                New-CafeManagedForegroundPlan -AuthenticatedSourceRoot $source -OwnerSid $sid -PublisherPin $pub -ResolverPin $resolver -StableLauncherPin $bat
            } $Foreground.Source $Foreground.Sid $Pin $resolverPin $selected.LauncherSha256
            if((Get-CafeFleetFileHash (Join-Path $Root 'entry\cafe.bat') 8192) -cne $plan.RouterSha256 -or
                -not (& $provision {param($r,$p) Test-CafeManagedForegroundClosure -Root $r -Plan $p} $Root $plan)){
                return 'UnknownManagedStore'
            }
            $RecognizedRoute.Value=$plan.RouterSha256
        }
        return 'Current'
    }catch{return 'UnknownManagedStore'}
}
function Repair-CafeFleetShortcut([string]$Root,$Bundle,[string]$RecognizedRoute) {
    try{
        $m=Import-Module -Name $Bundle.Shortcut -DisableNameChecking -Force -PassThru
        if(-not $RecognizedRoute){$RecognizedRoute=Get-CafeFleetRoutePin}
        $result=& $m {param($r,$pin) Publish-CafeManagedDesktopShortcut -Root $r -PinnedEntrySha256 $pin} $Root $RecognizedRoute
        return $result.Status
    }catch{return 'PublishFailed'}
}
function Invoke-CafeFleetFirstCore($Bundle,[string]$Pin,[string]$Version,$Foreground) {
    $installer=Import-Module -Name $Bundle.Installer -DisableNameChecking -Force -PassThru
    & $installer {
        param($b,$approvedPin,$expectedRelease,$foreground)
        $inputs=@{RuntimeDirectory=$b.Runtime;GenerationDirectory=$b.Generation;PublisherPublicKeyPath=$b.Publisher;
                  IndependentPublisherPin=$approvedPin;ExpectedVersion=$expectedRelease;Confirm=$false}
        if($foreground){
            $inputs.AuthenticatedForegroundSource=$foreground.Source
            $inputs.ForegroundOwnerSid=$foreground.Sid
        }
        Install-CafeManagedFirstCore @inputs
    } $Bundle $Pin $Version $Foreground
}
function Complete-CafeFleetResult([string]$Status,[string]$Shortcut) {
    if($Shortcut -cin @('Created','AlreadyCurrent')){return (New-CafeFleetResult $Status 0 $Shortcut)}
    if($Shortcut -cnotin @('ShortcutConflict','InvalidEntry','UnsafeDesktop','InvalidRoot','PublishFailed','Unsupported')){
        $Shortcut='PublishFailed'
    }
    return (New-CafeFleetResult $Status 2 $Shortcut)
}
function Invoke-CafeFleetCore([bool]$Approved,[string]$ExpectedSid,[string]$Pin,[string]$Version,[string]$ScriptDirectory,[bool]$ForegroundEnabled) {
    if(-not $Approved){return (New-CafeFleetResult 'NotApproved' 20)}
    if($ExpectedSid -cnotmatch '^S-1-\d{1,10}(?:-\d{1,10}){1,14}$' -or
       $Pin -cnotmatch '^[a-f0-9]{64}$' -or $Version -cnotmatch '^\d{4}\.\d{2}\.\d{2}\.\d{1,9}$'){
        return (New-CafeFleetResult 'InvalidPolicy' 20)
    }
    $local=Get-CafeFleetContext $ExpectedSid
    if(-not $local){return (New-CafeFleetResult 'WrongUserContext' 20)}
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
       $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return (New-CafeFleetResult 'IneligibleMode' 20)}
    $cafe=Join-Path $local 'CafeLauncher'
    if(-not (Test-CafeFleetMode $cafe)){return (New-CafeFleetResult 'IneligibleMode' 20)}
    if(@(Get-Process -Name cs2 -ErrorAction SilentlyContinue).Count){return (New-CafeFleetResult 'DeferredBusy' 10)}
    try{$bundle=Get-CafeFleetBundle $ScriptDirectory $Pin}
    catch{return (New-CafeFleetResult 'RejectedBundle' 40)}
    $root=Join-Path $cafe 'Managed'
    $route=$null
    $foreground=$null
    if($ForegroundEnabled){
        if($ExpectedSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){return (New-CafeFleetResult 'InvalidPolicy' 20)}
        $foreground=@{Sid=$ExpectedSid;Source=([IO.Path]::GetFullPath((Join-Path $ScriptDirectory '../..')))}
    }
    try{
        $existing=if($foreground){Get-CafeFleetExisting $root $bundle $Pin $Version $foreground ([ref]$route)}
                  else{Get-CafeFleetExisting $root $bundle $Pin $Version}
        if($existing -ceq 'Missing'){
            $install=if($foreground){Invoke-CafeFleetFirstCore $bundle $Pin $Version $foreground}
                     else{Invoke-CafeFleetFirstCore $bundle $Pin $Version}
            if($install.Status -ceq 'Installed'){return (Complete-CafeFleetResult 'Installed' $install.Shortcut)}
            if($install.Status -ceq 'DeferredBusy'){return (New-CafeFleetResult 'DeferredBusy' 10)}
            if($install.Status -cne 'AlreadyProvisioned'){return (New-CafeFleetResult 'InstallNotCompleted' 40)}
            $existing=if($foreground){Get-CafeFleetExisting $root $bundle $Pin $Version $foreground ([ref]$route)}
                      else{Get-CafeFleetExisting $root $bundle $Pin $Version} # another deployment may have won
        }
        if($existing -ceq 'Current'){
            $shortcut=if($foreground){Repair-CafeFleetShortcut $root $bundle $route}else{Repair-CafeFleetShortcut $root $bundle}
            return (Complete-CafeFleetResult 'AlreadyManaged' $shortcut)
        }
        if($existing -ceq 'ManagedVersionMismatch'){return (New-CafeFleetResult $existing 30)}
        return (New-CafeFleetResult 'UnknownManagedStore' 30)
    }catch{return (New-CafeFleetResult 'InstallNotCompleted' 40)}
}

$result=Invoke-CafeFleetCore ([bool]$DeploymentApproved) $ExpectedUserSid $IndependentPublisherPin $ExpectedVersion $PSScriptRoot ([bool]$ProvisionForegroundUpdate)
Write-Output ($result | ConvertTo-Json -Compress)
exit $result.ExitCode
