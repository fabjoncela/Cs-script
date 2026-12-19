#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('HomeMigrate','HomeSignIn','HomeDesktop','Scheduled')][string]$Operation)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:ShowUi = $Operation -cin @('HomeMigrate','HomeDesktop')

function Show-CafeControllerMessage([string]$Message,[switch]$Confirm){
    Add-Type -AssemblyName System.Windows.Forms
    $kind=if($Confirm){[Windows.Forms.MessageBoxButtons]::YesNo}else{[Windows.Forms.MessageBoxButtons]::OK}
    $default=if($Confirm){[Windows.Forms.MessageBoxDefaultButton]::Button2}else{[Windows.Forms.MessageBoxDefaultButton]::Button1}
    return [Windows.Forms.MessageBox]::Show($Message,'Cafe Home setup',$kind,[Windows.Forms.MessageBoxIcon]::Information,$default)
}
function Test-CafeControllerActiveDesktop([int]$Session) {
    try {
        if(-not ('CafeLauncher.ManagedHome.ControllerDesktop' -as [type])){
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
namespace CafeLauncher.ManagedHome {
public static class ControllerDesktop {
    [DllImport("wtsapi32.dll", CharSet=CharSet.Unicode)]
    static extern bool WTSQuerySessionInformation(IntPtr server,int session,int info,out IntPtr data,out int size);
    [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr data);
    [DllImport("user32.dll")] static extern IntPtr OpenInputDesktop(uint flags,bool inherit,uint access);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    static extern bool GetUserObjectInformation(IntPtr obj,int index,StringBuilder text,int length,out int needed);
    public static bool IsUnlocked(int session) {
        IntPtr data; int size;
        if(!WTSQuerySessionInformation(IntPtr.Zero,session,8,out data,out size) || data==IntPtr.Zero) return false;
        try {if(size<4 || Marshal.ReadInt32(data)!=0) return false;} finally {WTSFreeMemory(data);}
        IntPtr desktop=OpenInputDesktop(0,false,1);
        if(desktop==IntPtr.Zero) return false;
        try {
            var name=new StringBuilder(128); int need;
            return GetUserObjectInformation(desktop,2,name,name.Capacity*2,out need) &&
                String.Equals(name.ToString(),"Default",StringComparison.OrdinalIgnoreCase);
        } finally {CloseDesktop(desktop);}
    }
}
}
'@
        }
        return [CafeLauncher.ManagedHome.ControllerDesktop]::IsUnlocked($Session)
    }catch{return $false}
}
function Test-CafeNativeControllerParent($Process,[string]$Expected,[string]$ExpectedArgument,[string]$OwnerSid) {
    $self=Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId='+$Process.Id) -OperationTimeoutSec 3
    if(-not $self -or $self.ParentProcessId -le 0){return $false}
    $parent=Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId='+$self.ParentProcessId) -OperationTimeoutSec 3
    if(-not $parent -or $parent.SessionId -ne $Process.SessionId -or $parent.ExecutablePath -ine $Expected -or
       $parent.CreationDate -gt $self.CreationDate -or $null -eq $parent.CommandLine){return $false}
    $escaped=[regex]::Escape($Expected)
    $prefix='\A(?:"(?i:'+$escaped+')"|(?i:'+$escaped+'))[ \t]+'
    if($parent.CommandLine -cnotmatch ($prefix+[regex]::Escape($ExpectedArgument)+'\z')){return $false}
    $sid=Invoke-CimMethod -InputObject $parent -MethodName GetOwnerSid -OperationTimeoutSec 3
    return ($sid.ReturnValue -eq 0 -and $sid.Sid -ceq $OwnerSid)
}
function Test-CafeControllerHome([string]$Root){
    try{
        $base=[IO.Path]::GetDirectoryName($Root)
        $homeRemote=Join-Path $base 'HomeRemote'
        $device=Join-Path $homeRemote 'Device.json'
        $settings=Join-Path $base 'DeviceSettings.json'
        # No reads of the device credential store. Check presence and path only.
        foreach($file in @($device,$settings)){
            for($p=$file;$p;$p=[IO.Path]::GetDirectoryName($p)){
                $a=[IO.File]::GetAttributes($p)
                if(($a -band [IO.FileAttributes]::ReparsePoint) -or
                    [bool]($a -band [IO.FileAttributes]::Directory) -ne ($p -ine $file)){return $false}
            }
        }
        try{$null=[IO.File]::GetAttributes((Join-Path $homeRemote 'UnpairPending'));return $false}catch [IO.FileNotFoundException]{}
        $f=[IO.FileStream]::new($settings,'Open','Read','Read')
        try{
            if($f.Length -lt 1 -or $f.Length -gt 1MB){return $false}
            $t=[IO.StreamReader]::new($f,[Text.UTF8Encoding]::new($false,$true))
            try{$mode=$t.ReadToEnd()|ConvertFrom-Json -ErrorAction Stop}finally{$t.Dispose()}
            return ($mode.Environment -ceq 'HomePC')
        }finally{$f.Dispose()}
    }catch{return $false}
}
function Test-CafeLegacyProcessIdle([int]$Session,[int]$ControllerPid,[string]$Launcher,[Management.Automation.FunctionInfo]$ActiveDesktop){
    try{
        if(-not (& $ActiveDesktop $Session) -or (Get-Process -Name cs2 -ErrorAction SilentlyContinue)){return $false}
        $filter="SessionId=$Session AND (Name='powershell.exe' OR Name='cmd.exe')"
        foreach($app in Get-CimInstance -ClassName Win32_Process -Filter $filter -OperationTimeoutSec 3){
            if($app.ProcessId -eq $ControllerPid){continue}
            $line=[string]$app.CommandLine
            if(-not $line -or $line.Length -gt 65536){return $false}
            if($line.IndexOf($Launcher,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or
               $line -match 'CAFE_RESTART_SIGNAL|POWERSHELL_GUI'){return $false}
            $encoded=[regex]::Match($line,'(?i)(?:^|\s)-(?:EncodedCommand|enc)\s+["]?([A-Za-z0-9+/=]+)')
            if($encoded.Success){
                $child=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded.Groups[1].Value))
                if($child -match '\bCAFE_(?:HOME|WEB)_ACTION\b|POWERSHELL_GUI'){return $false}
            }
        }
        return $true
    }catch{return $false}
}
function Test-CafeOldTrayNotRunning([string]$OwnerSid){
    $mutex=$null;$held=$false
    try{
        $mutex=[Threading.Mutex]::new($false,('Local\CafeHomeRemote-'+$OwnerSid))
        try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
        return $held
    }catch{return $false}
    finally{if($held){$mutex.ReleaseMutex()};if($mutex){$mutex.Dispose()}}
}

$exitCode=65
$handles=[Collections.Generic.List[IO.FileStream]]::new()
$identity=$null;$process=$null
try{
    $operationArgs=@{HomeMigrate='--home-migrate';HomeSignIn='--home-sign-in';HomeDesktop='--home-desktop';Scheduled='--scheduled'}
    if($Operation -cnotin $operationArgs.Keys){throw 'Unexpected operation.'}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $process=[Diagnostics.Process]::GetCurrentProcess()
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not [Environment]::UserInteractive -or $process.SessionId -eq 0 -or $identity.IsSystem -or
       ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
       -not $local -or $env:LOCALAPPDATA -ine $local -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){throw 'Unexpected execution context.'}
    $expected=Join-Path $local 'CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe'
    $sid=$identity.User.Value
    if(-not (Test-CafeNativeControllerParent $process $expected $operationArgs[$Operation] $sid)){throw 'Native controller parent was not authenticated.'}
    Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerApproval.psm1') -DisableNameChecking
    $policy=Read-CafeHomeLocalApproval $sid $handles
    if(-not (Test-CafeControllerHome $policy.Root)){throw 'This account is not a paired Home account.'}
    $session=$process.SessionId;$scriptPid=$process.Id
    $homeCheck=Get-Command Test-CafeControllerHome -CommandType Function
    $processCheck=Get-Command Test-CafeLegacyProcessIdle -CommandType Function
    $desktopCheck=Get-Command Test-CafeControllerActiveDesktop -CommandType Function
    $trayCheck=Get-Command Test-CafeOldTrayNotRunning -CommandType Function
    $activityIdle={
        param([string]$r)
        if($r -ine $policy.Root -or -not (& $homeCheck $r)){return $false}
        return (& $processCheck $session $scriptPid $policy.Legacy $desktopCheck)
    }.GetNewClosure()

    if($Operation -ceq 'HomeDesktop'){
        if(-not (Test-CafeControllerActiveDesktop $session)){throw 'The desktop is not unlocked.'}
        Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopTransition.psm1') -DisableNameChecking
        $r=Invoke-CafeManagedHomeDesktopBridge -OwnerSid $sid -LegacyLauncherPath $policy.Legacy -LegacyLauncherSha256 $policy.LegacyPin -PublisherKeySha256 $policy.Pin
        if($r.Status -ceq 'Closed'){$exitCode=0}
        else{$null=Show-CafeControllerMessage 'Cafe could not open the approved Home launcher. No alternate copy was started.'}
    }elseif($Operation -ceq 'HomeSignIn'){
        Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking
        $r=Start-CafeManagedHomeAgentAtSignIn -OwnerSid $sid -IndependentPublisherPin $policy.Pin -InteractiveIdleCheck $activityIdle
        if($r -cin @('BaselineRecorded','AlreadyHandled','AlreadyRunning','LaunchRequested')){$exitCode=0}
    }elseif($Operation -ceq 'Scheduled'){
        Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking
        $r=Invoke-CafeManagedHomeUpdateHost -PublisherKeySha256 $policy.Pin -RunTrigger Scheduled -LocalRouteIdleCheck $activityIdle
        if($r.Status -cnotin @('ManagedHostUnavailable','Disabled')){$exitCode=0}
    }else{
        if(-not (Test-CafeControllerActiveDesktop $session)){throw 'The desktop is not unlocked.'}
        $response=Show-CafeControllerMessage 'Close other Cafe windows and use Quit in the Cafe Home Agent tray when idle. This setup will not close apps, cancel jobs, change pairing or create a startup task. Continue only after Cafe and the old agent are closed.' -Confirm
        if($response -ne [Windows.Forms.DialogResult]::Yes){exit 0}
        if(-not (& $activityIdle $policy.Root) -or -not (& $trayCheck $sid)){
            $null=Show-CafeControllerMessage 'Cafe, the old tray or CS2 may still be in use. No migration started. Close them normally and try again.'
            exit 65
        }
        Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSetupTransaction.psm1') -DisableNameChecking
        Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInTaskRoute.psm1') -DisableNameChecking
        Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopShortcutRoute.psm1') -DisableNameChecking
        $sign=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $sid -ApprovedLegacyArgumentsSha256 $policy.SignInPin -AuthenticatedControllerSha256 $policy.ControllerSha256 -ExplicitConsent
        $desktop=New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid $sid -AuthenticatedControllerSha256 $policy.ControllerSha256 -ExplicitConsent
        if($null -ne (& $desktop.ReadRoute 'Desktop')){throw 'The existing Desktop shortcut cannot be replaced.'}
        $taskBefore=& $sign.ReadRoute 'SignIn'
        if($null -ne $taskBefore){$null=& $sign.PlanRoute 'SignIn' $taskBefore}
        $routes=@{
            ReadRoute={param($n) if($n -ceq 'SignIn'){& $sign.ReadRoute $n}elseif($n -ceq 'Desktop'){& $desktop.ReadRoute $n}else{throw 'Unknown route.'}}.GetNewClosure()
            PlanRoute={param($n,$b) if($n -ceq 'SignIn'){& $sign.PlanRoute $n $b}elseif($n -ceq 'Desktop'){& $desktop.PlanRoute $n $b}else{throw 'Unknown route.'}}.GetNewClosure()
            CompareAndSetRoute={param($n,$e,$p) if($n -ceq 'SignIn'){& $sign.CompareAndSetRoute $n $e $p}elseif($n -ceq 'Desktop'){& $desktop.CompareAndSetRoute $n $e $p}else{return $false}}.GetNewClosure()
        }
        $legacy=@{
            IsEligible={param($root,$old) $root -ieq $policy.Root -and $old -ieq $policy.Legacy -and (& $homeCheck $root)}.GetNewClosure()
            IsIdle=$activityIdle
            CaptureLegacy={
                param($root,$old)
                if($old -ieq $policy.Legacy -and (& $activityIdle $root) -and (& $trayCheck $sid)){
                    return [pscustomobject]@{Root=$root;OwnerSid=$sid;WasRunning=$false}
                }
            }.GetNewClosure()
            ParkLegacy={
                param($snapshot)
                return ($snapshot.OwnerSid -ceq $sid -and -not $snapshot.WasRunning -and
                   (& $activityIdle $snapshot.Root) -and (& $trayCheck $sid))
            }.GetNewClosure()
            RestoreLegacy={
                param($snapshot)
                # The user already quit it, so rollback must not start it.
                return ($snapshot.OwnerSid -ceq $sid -and -not $snapshot.WasRunning)
            }.GetNewClosure()
        }
        $params=@{OwnerSid=$sid;LegacyLauncherPath=$policy.Legacy;LegacyLauncherSha256=$policy.LegacyPin
            PublisherKeyPath=$policy.Key;IndependentPublisherPin=$policy.Pin;ReleaseDirectory=$policy.Release
            ExpectedVersion=$policy.Version;HomeBootstrapDirectory=$policy.Bootstrap;IndependentBootstrapManifestPin=$policy.BootstrapManifestPin
            LegacyAdapter=$legacy;RouteAdapter=$routes;ExplicitConsent=$true;Confirm=$false}
        $r=Invoke-CafeManagedHomeSetupTransaction @params
        if($r.Status -ceq 'Migrated'){
            Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking
            $baseline=Start-CafeManagedHomeAgentAtSignIn -OwnerSid $sid -IndependentPublisherPin $policy.Pin -InteractiveIdleCheck $activityIdle
            if($baseline -cin @('BaselineRecorded','AlreadyHandled','AlreadyRunning')){
                $null=Show-CafeControllerMessage 'Managed Cafe was activated and the existing pairing was kept.'
                $exitCode=0
            }else{$null=Show-CafeControllerMessage 'Managed Cafe was activated, but automatic sign-in startup needs review. Do not repeat migration.'}
        }elseif($r.Committed -or $r.Status -in @('RestoreRequired','RecoveryRequired')){
            $null=Show-CafeControllerMessage 'Home setup needs local recovery review before retrying. No alternate launcher or duplicate agent was started.'
        }else{$null=Show-CafeControllerMessage 'Managed Cafe was not activated. The old launcher remains the intended route.'}
    }
}catch{
    if($script:ShowUi){$null=Show-CafeControllerMessage 'The approved Home controller, local setup approval or current Windows session could not be verified. If setup was interrupted, check recovery before retrying.'}
}finally{
    foreach($h in $handles){$h.Dispose()}
    if($process){$process.Dispose()}
    if($identity){$identity.Dispose()}
}
exit $exitCode
