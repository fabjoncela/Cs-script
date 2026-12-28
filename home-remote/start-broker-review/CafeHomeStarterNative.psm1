#Requires -Version 5.1
# Reviewed local adapter, not yet included in a signed install.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Provision=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Core=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedCore.psm1') -DisableNameChecking -PassThru
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security

function Get-CafeStarterNativeLogonSid([IntPtr]$Token) {
    if(-not ('CafeHomeStarterLogon' -as [type])){
        Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Principal;
public static class CafeHomeStarterLogon {
    [StructLayout(LayoutKind.Sequential)]
    private struct Group { public IntPtr Sid; public uint Attributes; }
    [StructLayout(LayoutKind.Sequential)]
    private struct SingleGroup { public uint Count; public Group First; }
    [DllImport("advapi32.dll", SetLastError=true)]
    private static extern bool GetTokenInformation(IntPtr token, int kind, IntPtr data, int length, out int needed);
    public static string Read(IntPtr token) {
        const int TokenLogonSid = 28;
        const uint LogonId = 0xC0000000;
        int needed;
        GetTokenInformation(token, TokenLogonSid, IntPtr.Zero, 0, out needed);
        if (needed < Marshal.SizeOf(typeof(SingleGroup)) || needed > 8192) throw new InvalidOperationException("No native logon SID.");
        IntPtr buffer = Marshal.AllocHGlobal(needed);
        try {
            if (!GetTokenInformation(token, TokenLogonSid, buffer, needed, out needed))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            var result = (SingleGroup)Marshal.PtrToStructure(buffer, typeof(SingleGroup));
            if (result.Count != 1 || result.First.Sid == IntPtr.Zero || (result.First.Attributes & LogonId) != LogonId)
                throw new InvalidOperationException("Ambiguous native logon SID.");
            return new SecurityIdentifier(result.First.Sid).Value;
        } finally { Marshal.FreeHGlobal(buffer); }
    }
}
"@ -ErrorAction Stop
    }
    $sid=[CafeHomeStarterLogon]::Read($Token)
    if($sid -cnotmatch '\AS-1-5-5-[0-9]+-[0-9]+\z'){throw 'Unrecognized exact native Windows logon SID.'}
    return $sid
}

function Get-CafeStarterCurrentIdentity {
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if(-not [Environment]::UserInteractive -or $self.SessionId -le 0 -or $id.IsSystem -or -not $id.IsAuthenticated -or
           ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Starter requires a non-elevated interactive Windows owner.'
        }
        $logon=Get-CafeStarterNativeLogonSid $id.Token
        return [pscustomobject]@{Owner=$id.User.Value;Logon=$logon;Session=[int]$self.SessionId;ProcessId=$self.Id}
    }finally{$self.Dispose();$id.Dispose()}
}

function Get-CafeStarterBootScope($Identity) {
    # Windows can reuse session assignments on a later boot; don't let a
    # protected previous-boot Quit record re-arm this signed-in session.
    $records=@(Get-CimInstance -ClassName Win32_OperatingSystem -Property LastBootUpTime -OperationTimeoutSec 3 -ErrorAction Stop)
    if($records.Count -ne 1 -or $records[0].LastBootUpTime -isnot [DateTime]){throw 'No exact native boot witness.'}
    $boot=$records[0].LastBootUpTime.ToUniversalTime()
    if($boot.Ticks -le 0 -or $boot -gt [DateTime]::UtcNow){throw 'Unusable native boot witness.'}
    $ticks=$boot.Ticks.ToString([Globalization.CultureInfo]::InvariantCulture)
    $bound=$script:Utf8.GetBytes('CafeHomeStarterBoot.1|'+$ticks+'|'+$Identity.Owner+'|'+$Identity.Logon+'|'+$Identity.Session)
    $hash=& $script:Core {param($b) Get-CafeManagedSHA $b} $bound
    return $hash.Substring(0,16)
}

function Test-CafeStarterDesktop([int]$Session) {
    try{
        if(-not ('CafeHomeStarterDesktop' -as [type])){
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class CafeHomeStarterDesktop {
    [StructLayout(LayoutKind.Sequential)]
    private struct SessionRow { public int SessionId; public IntPtr Name; public int State; }
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool WTSEnumerateSessions(IntPtr server, int reserved, int version, out IntPtr rows, out int count);
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool WTSQuerySessionInformation(IntPtr server, int session, int info, out IntPtr data, out int size);
    [DllImport("wtsapi32.dll")] private static extern void WTSFreeMemory(IntPtr data);
    [DllImport("user32.dll")] private static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
    [DllImport("user32.dll")] private static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool GetUserObjectInformation(IntPtr obj, int index, StringBuilder text, int length, out int needed);
    public static bool IsOnlyActiveUnlocked(int requested) {
        IntPtr rows; int count;
        if (!WTSEnumerateSessions(IntPtr.Zero, 0, 1, out rows, out count) || rows == IntPtr.Zero) return false;
        try {
            if (count < 1 || count > 1024) return false;
            int size = Marshal.SizeOf(typeof(SessionRow));
            bool found = false;
            for (int i = 0; i < count; i++) {
                var row = (SessionRow)Marshal.PtrToStructure(IntPtr.Add(rows, i * size), typeof(SessionRow));
                if (row.SessionId == 0 || row.State == 6 || row.State == 9) continue; // service, listener, down
                // Deliberately conservative: another active, disconnected,
                // or not-understood desktop defers, without reading its user.
                if (row.SessionId != requested || row.State != 0 || found) return false;
                found = true;
            }
            if (!found) return false;
        } finally { WTSFreeMemory(rows); }
        IntPtr data; int length;
        if (!WTSQuerySessionInformation(IntPtr.Zero, requested, 8, out data, out length) || data == IntPtr.Zero) return false;
        try { if (length < 4 || Marshal.ReadInt32(data) != 0) return false; }
        finally { WTSFreeMemory(data); }
        IntPtr desktop = OpenInputDesktop(0, false, 1);
        if (desktop == IntPtr.Zero) return false;
        try {
            var name = new StringBuilder(128); int needed;
            return GetUserObjectInformation(desktop, 2, name, name.Capacity * 2, out needed) &&
                String.Equals(name.ToString(), "Default", StringComparison.OrdinalIgnoreCase);
        } finally { CloseDesktop(desktop); }
    }
}
'@ -ErrorAction Stop
        }
        return [CafeHomeStarterDesktop]::IsOnlyActiveUnlocked($Session)
    }catch{return $false}
}

function Get-CafeStarterWorkerState([string]$OwnerSid){
    # Proves only the ordinary tray's named gate in this Windows session;
    # callers must require desktop census and the exact lifecycle witness too.
    try{
        $m=[Threading.Mutex]::OpenExisting('Local\CafeHomeRemote-'+$OwnerSid)
        try{
            $held=$false
            try{$held=$m.WaitOne(0)}
            catch [Threading.AbandonedMutexException]{$held=$true}
            if(-not $held){return 'Active'}
            # An extant but abandoned/unclaimed mutex is ambiguous.
            $m.ReleaseMutex()
            return 'Unknown'
        }finally{$m.Dispose()}
    }catch [Threading.WaitHandleCannotBeOpenedException]{return 'NotObserved'}
    catch{return 'Unknown'}
}

function Test-CafeStarterNoCS2 {
    try{
        $apps=[Diagnostics.Process]::GetProcessesByName('cs2')
        try{return ($apps.Length -eq 0)}
        finally{foreach($app in $apps){$app.Dispose()}}
    }catch{return $false}
}

function Read-CafeStarterLocalEnvelope([string]$Root,[string]$Kind,[string]$Owner,[string]$Version){
    if([IO.Path]::GetFileName($Root) -cne 'StartBroker' -or $Kind -cnotin @('consent','lifecycle')){
        throw 'Unknown fixed local starter evidence.'
    }
    $path=Join-Path $Root ('starter-'+$Kind+'.bin')
    $protected=& $script:Provision {param($path) return ,(Read-Artifact $path 4096)} $path
    $entropy=$script:Utf8.GetBytes('CafeHomeStarterLocal.1|'+$Kind+'|'+$Owner+'|'+$Version)
    $raw=[Security.Cryptography.ProtectedData]::Unprotect($protected,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        if($raw.Length -lt 1 -or $raw.Length -gt 2048){throw 'Invalid local starter evidence.'}
        return $script:Utf8.GetString($raw)
    }finally{[Array]::Clear($raw,0,$raw.Length)}
}

function ConvertFrom-CafeStarterLocalRecord([string]$Raw,[string[]]$Fields){
    if(-not $Raw.TrimStart().StartsWith('{')){throw 'Expected local starter evidence object.'}
    return (& $script:Core {
        param($raw,$fields)
        $counts=@{}
        foreach($f in $fields){$counts[$f]=1}
        Assert-CafeManagedJsonKeys $raw $counts
        $record=$raw|ConvertFrom-Json
        if(-not (Test-CafeManagedFields $record $fields)){throw 'Unknown local starter evidence.'}
        return $record
    } $Raw $Fields)
}

function Get-CafeStarterPairTag([string]$HomeRoot){
    return (& $script:Provision {
        param($h)
        if(Test-ArtifactExists (Join-Path $h 'UnpairPending')){throw 'Local Home pairing is being revoked.'}
        $value=Read-Artifact (Join-Path $h 'Device.json') 1MB
        try{return (Get-ArtifactHash $value)}finally{[Array]::Clear($value,0,$value.Length)}
    } $HomeRoot)
}
function Test-CafeStarterLocalSwitch($Policy){
    try{
        return (& $script:Provision {
            param($p,$utf8)
            if(Test-ArtifactExists (Join-Path $p.Root 'StarterOff')){return $false}
            if(Test-ArtifactExists (Join-Path $p.Home 'UnpairPending')){return $false}
            # This review supports only the legacy staged Home agent. A
            # separate managed migration must never leave legacy Start armed.
            if(Test-ArtifactExists (Join-Path (Split-Path -Parent $p.Home) 'Managed\migration.json')){return $false}
            $settings=$utf8.GetString((Read-Artifact (Join-Path (Split-Path -Parent $p.Home) 'DeviceSettings.json') 1MB))|ConvertFrom-Json
            return ($settings.Environment -ceq 'HomePC')
        } $Policy $script:Utf8)
    }catch{return $false}
}
function Get-CafeStarterLocalEligibility($Policy){
    $identity=Get-CafeStarterCurrentIdentity
    if($identity.Owner -cne $Policy.Owner -or $identity.Logon -cne $Policy.Logon -or $identity.Session -ne $Policy.Session -or
       -not (Test-CafeStarterLocalSwitch $Policy) -or (Get-CafeStarterPairTag $Policy.Home) -cne $Policy.PairTag){
        throw 'Local Home starter has been disabled or no longer matches pairing.'
    }
    $raw=Read-CafeStarterLocalEnvelope $Policy.Root 'lifecycle' $Policy.Owner $Policy.Version
    $life=ConvertFrom-CafeStarterLocalRecord $raw @('schema','scope','ownerSid','pairTag','logonSid','sessionId','epoch','status')
    if($life.schema -isnot [int] -or $life.schema -ne 1 -or $life.scope -cne 'CafeHomeStarterLifecycle' -or
       $life.ownerSid -cne $Policy.Owner -or $life.pairTag -cne $Policy.PairTag -or $life.logonSid -cne $Policy.Logon -or
       $life.sessionId -isnot [int] -or $life.sessionId -ne $Policy.Session -or
       $life.epoch -isnot [string] -or $life.epoch -cnotmatch '\A[a-f0-9]{32}\z' -or
       $Policy.BootScope -isnot [string] -or $Policy.BootScope -cnotmatch '\A[a-f0-9]{16}\z' -or
       -not $life.epoch.StartsWith($Policy.BootScope,[StringComparison]::Ordinal)){
        throw 'No compatible exact agent lifecycle witness.'
    }
    $visible=Test-CafeStarterDesktop $Policy.Session
    $agent=Get-CafeStarterWorkerState $Policy.Owner
    # Neither stale status nor a missing mutex alone is ever treated as stopped.
    $stopped=$life.status -is [string] -and $life.status -ceq 'QuitArmed' -and $agent -ceq 'NotObserved'
    return [pscustomobject]@{pairTag=$Policy.PairTag;epoch=$life.epoch;localHomeAllowed=$true;eligibleWindowsSession=$visible
        workerState=$(if($stopped){'StoppedVerified'}else{'Unknown'});noCS2OrJob=(Test-CafeStarterNoCS2);exactSignedLocalStart=$true}
}

function New-CafeStarterFixedLaunchInfo([string]$Digest) {
    if($Digest -cnotmatch '\A[a-f0-9]{64}\z'){throw 'No approved exact Home agent digest.'}
    $system=[Environment]::GetFolderPath([Environment+SpecialFolder]::System)
    $ps=Join-Path $system 'WindowsPowerShell\v1.0\powershell.exe'
    $null=& $script:Provision {param($path) Resolve-Artifact $path $false} $ps
    # Fixed audited bootstrap, with only the independently approved digest
    # embedded. No request ID, remote string, filename or option is inserted.
    # The child opens/reverifies the exact stage, then executes the file with
    # PowerShell's normal execution-policy behavior. No fallback package.
    $source=@'
$ErrorActionPreference='Stop'
$digest='PINNED_DIGEST'
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
$path=Join-Path $local ('CafeLauncher\HomeRemote\HomeRemote-'+$digest+'.ps1')
for($item=$path;$item;$item=[IO.Path]::GetDirectoryName($item)){
    if([IO.File]::GetAttributes($item) -band [IO.FileAttributes]::ReparsePoint){exit 65}
}
$hold=[IO.FileStream]::new($path,'Open','Read','Read')
try{
    if($hold.Length -lt 1 -or $hold.Length -gt 1MB){exit 65}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($sha.ComputeHash($hold)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($actual -cne $digest){exit 65}
    & $path -Mode Agent -PackageHash $digest
}finally{$hold.Dispose()}
'@
    $code=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($source.Replace('PINNED_DIGEST',$Digest)))
    $start=[Diagnostics.ProcessStartInfo]::new($ps,('-NoLogo -NoProfile -NonInteractive -STA -EncodedCommand '+$code))
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.WorkingDirectory=$system
    foreach($key in @($start.EnvironmentVariables.Keys)){
        if($key -like 'CAFE_*'){$start.EnvironmentVariables.Remove($key)}
    }
    $start.EnvironmentVariables['LOCALAPPDATA']=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $start.EnvironmentVariables['PSModulePath']=Join-Path (Split-Path -Parent $ps) 'Modules'
    $start.EnvironmentVariables['PATH']=$system+';'+(Split-Path -Parent $ps)
    return $start
}

Export-ModuleMember -Function Get-CafeStarterCurrentIdentity,Get-CafeStarterBootScope,Test-CafeStarterDesktop,Get-CafeStarterWorkerState,Test-CafeStarterNoCS2,Read-CafeStarterLocalEnvelope,ConvertFrom-CafeStarterLocalRecord,Get-CafeStarterPairTag,Test-CafeStarterLocalSwitch,Get-CafeStarterLocalEligibility,New-CafeStarterFixedLaunchInfo
