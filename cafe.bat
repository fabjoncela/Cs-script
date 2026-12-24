@echo off
set "CAFE_SCRIPT=%~f0"
set "CAFE_RESTART_SIGNAL=%TEMP%\CafeLauncher-restart-%RANDOM%-%RANDOM%.flag"
:CAFE_LAUNCH
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -Command "$lease=$null; try { $env:CAFE_SHARED_VERIFIED_PAYLOAD=$null; $useShared=$false; if($env:CAFE_LAUNCHER_TEST_MODE -cne '1'){ $root=Join-Path $env:LOCALAPPDATA 'CafeLauncher\Managed'; try { $null=[IO.File]::GetAttributes((Join-Path $root 'shared-launch.json')); $useShared=$true } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] {} }; if($useShared){ $pin='d6d48962689ac1e62fa8fd640d07087dbc1c7198954cfabb9df0c9f11c82e0ca'; $bootstrap=Join-Path (Join-Path $root 'shared-bootstrap') ($pin+'.ps1'); for($p=$bootstrap;$p;$p=[IO.Path]::GetDirectoryName($p)){ if(([IO.File]::GetAttributes($p)) -band [IO.FileAttributes]::ReparsePoint){throw 'Managed Cafe bootstrap path is redirected.'} }; $f=[IO.FileStream]::new($bootstrap,'Open','Read','Read'); try { if($f.Length -lt 1 -or $f.Length -gt 65536){throw 'Managed Cafe bootstrap has an invalid length.'}; $reader=[IO.StreamReader]::new($f,[Text.UTF8Encoding]::new($false,$true),$false,4096,$true); try { $source=$reader.ReadToEnd() } finally { $reader.Dispose() } } finally { $f.Dispose() }; if($source[0] -eq [char]0xfeff -or $source -match '\r(?!\n)'){throw 'Managed Cafe bootstrap encoding is invalid.'}; $source=$source.Replace(([string][char]13+[string][char]10),[string][char]10); $sha=[Security.Cryptography.SHA256]::Create(); try { $digest=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($source))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }; if($digest -cne $pin){throw 'Managed Cafe could not be verified. Use the approved local repair; no other copy was opened.'}; $pick=& ([scriptblock]::Create($source)) -Root $root; if(-not $pick -or $pick.Session -isnot [IO.FileStream]){throw 'Managed Cafe did not return a verified session.'}; $lease=$pick.Session; $env:CAFE_SCRIPT=$pick.Path; $env:CAFE_SHARED_VERIFIED_PAYLOAD='1'; $l=[string[]]$pick.Lines } else { $l=[IO.File]::ReadAllLines($env:CAFE_SCRIPT) }; $i=[Array]::IndexOf($l,'# POWERSHELL_GUI'); if($i -lt 0){throw 'PowerShell script marker not found'}; $code=($l[($i+1)..($l.Length-1)] -join [Environment]::NewLine); $t=$null; $er=$null; [void][System.Management.Automation.Language.Parser]::ParseInput($code,[ref]$t,[ref]$er); if($er.Count -gt 0){throw ('PowerShell syntax: '+$er[0].ToString())}; Invoke-Expression $code } catch { $msg=$_.ToString()+' '+$_.ScriptStackTrace; try { [IO.File]::WriteAllText((Join-Path $env:TEMP 'CafeLauncher-startup-error.log'),$msg) } catch {}; try { Add-Content -LiteralPath (Join-Path $env:TEMP 'CafeLauncher.log') -Value ((Get-Date -Format 'HH:mm:ss')+' [ERROR] Launcher startup failed: '+$msg) -Encoding UTF8 } catch {}; try { Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show($msg,'CafeLauncher Startup Error') } catch {} } finally { if($lease){$lease.Dispose()} }"
if exist "%CAFE_RESTART_SIGNAL%" (
    del /q "%CAFE_RESTART_SIGNAL%" >nul 2>&1
    goto CAFE_LAUNCH
)
del /q "%CAFE_RESTART_SIGNAL%" >nul 2>&1
exit /b

# POWERSHELL_GUI
# Notes: launcher/managed/PORTABLE-BAT-NOTES.md.
# CAFE_RELEASE=2026.12.24.2
# CAFE_HOME_REMOTE_V1
# CAFE_MANAGED_LAUNCH_V1
# CAFE_SHARED_MANAGED_V1
# CAFE_UPDATE_MANAGED_PROMPT_V1
# CAFE_HOME_REMOTE_PLAY_V2
# CAFE_HOME_REMOTE_DO_ALL_V1
# CAFE_WEB_DO_ALL_LOGFC_V1

# BEGIN CAFE PORTABLE MANAGED REDIRECT
function Assert-CafeRedirectPath([string]$Path,[bool]$Directory,[bool]$MissingAllowed=$false) {
    if($Path -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$' -or [IO.Path]::GetFullPath($Path) -ine $Path -or
       ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Cafe requires a fixed local path.'
    }
    for($part=$Path;$part;$part=[IO.Path]::GetDirectoryName($part)){
        try{$attrs=[IO.File]::GetAttributes($part)}
        catch [IO.FileNotFoundException]{if($MissingAllowed){continue};throw}
        catch [IO.DirectoryNotFoundException]{if($MissingAllowed){continue};throw}
        if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($attrs -band [IO.FileAttributes]::Directory) -ne ($Directory -or $part -ine $Path)){
            throw 'A Cafe path is redirected or has an unexpected kind.'
        }
    }
}
function Test-CafeRedirectMarker([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);Assert-CafeRedirectPath $Path $false;return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
}
function Open-CafeRedirectReceipt([string]$Path,[string]$EntropyText){
    Assert-CafeRedirectPath $Path $false
    Add-Type -AssemblyName System.Security
    $file=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{
        if($file.Length -lt 1 -or $file.Length -gt 16KB){throw 'Invalid Cafe enrollment receipt length.'}
        $bytes=[byte[]]::new([int]$file.Length)
        $offset=0
        while($offset -lt $bytes.Length){
            $read=$file.Read($bytes,$offset,$bytes.Length-$offset)
            if($read -le 0){throw 'Incomplete Cafe enrollment receipt.'}
            $offset+=$read
        }
        if($file.ReadByte() -ne -1){throw 'Unexpected Cafe enrollment receipt length.'}
        $utf8=[Text.UTF8Encoding]::new($false,$true)
        $clear=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$utf8.GetBytes($EntropyText),
            [Security.Cryptography.DataProtectionScope]::CurrentUser)
        $raw=$utf8.GetString($clear)
        [pscustomobject]@{Raw=$raw;Record=(ConvertFrom-Json -InputObject $raw);Lease=$file}
        $file=$null
    }finally{if($file){$file.Dispose()}}
}
function Get-CafeInstalledRedirect([string]$Root,[string]$Owner){
    $homeMarker=Join-Path $Root 'github-home-active.v1'
    $core=Join-Path $Root 'github-core-portable-redirect.v1'
    $coreState=Join-Path $Root 'github-core-state.v1'
    foreach($barrier in @('github-home-handoff.pending','github-home-controller-rebind.v2','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
        if(Test-CafeRedirectMarker (Join-Path $Root $barrier)){throw 'Cafe managed maintenance or recovery is pending.'}
    }
    $hasHome=Test-CafeRedirectMarker $homeMarker
    $hasCore=Test-CafeRedirectMarker $core
    if(-not $hasHome -and -not $hasCore){return}
    if(($hasHome -and ($hasCore -or (Test-CafeRedirectMarker $coreState))) -or
       ($hasCore -and -not (Test-CafeRedirectMarker $coreState))){throw 'Conflicting Cafe enrollments.'}
    $receipt=$null;$entry=$null
    try{
        if($hasHome){
            $receipt=Open-CafeRedirectReceipt $homeMarker ('CafeGithubHomeBoot-v1|'+$Root.ToUpperInvariant())
            $r=$receipt.Record
            $doc=[ordered]@{schema=2;owner=$Owner;controller=$r.controller;version=$r.version;
                legacy=$r.legacy;minimumVersion=$r.minimumVersion;source=$r.source;verifierPath=$r.verifierPath;
                rootPath=$r.rootPath;verifier=$r.verifier;root=$r.root}
            if($r.schema -eq 3 -and $r.autoUpdates -is [bool] -and $r.autoUpdates){
                $doc.schema=3;$doc.autoUpdates=$true
            }
            if((ConvertTo-Json -InputObject $doc -Compress) -cne $receipt.Raw){throw 'Invalid Home enrollment.'}
            foreach($field in @('controller','legacy','verifier','root')){
                if($r.$field -isnot [string] -or $r.$field -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid Home binding.'}
            }
            if($r.source -isnot [string] -or $r.source -cnotmatch '\A[a-f0-9]{40}\z' -or
               $r.version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
               $r.minimumVersion -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){throw 'Invalid Home identity.'}
            $trust=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'GitHubTrust\Home'
            if($r.verifierPath -ine (Join-Path $trust 'gh.exe') -or $r.rootPath -ine (Join-Path $trust 'trusted-root.jsonl')){
                throw 'Home binding refers to unapproved trust paths.'
            }
            $path=Join-Path $Root 'entry\CafeManagedUpdateHost.exe'
            $digest=$r.controller;$arguments='--home-desktop';$family='Home';$limit=8MB
        }else{
            $receipt=Open-CafeRedirectReceipt $core ('CafeGitHubCorePortableRedirect-v1|'+$Root.ToUpperInvariant())
            $r=$receipt.Record
            $doc=[ordered]@{schema=1;owner=$Owner;family='Core';entrySha256=$r.entrySha256}
            if((ConvertTo-Json -InputObject $doc -Compress) -cne $receipt.Raw -or
               $r.entrySha256 -isnot [string] -or $r.entrySha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid Core entry binding.'}
            $path=Join-Path $Root 'entry\cafe.bat'
            $digest=$r.entrySha256;$arguments='';$family='Core';$limit=16KB
        }
        Assert-CafeRedirectPath $path $false
        $entry=[IO.FileStream]::new($path,'Open','Read','Read')
        if($entry.Length -lt 1 -or $entry.Length -gt $limit){throw 'Invalid Cafe entry length.'}
        $hasher=[Security.Cryptography.SHA256]::Create()
        try{$inUse=[BitConverter]::ToString($hasher.ComputeHash($entry)).Replace('-','').ToLowerInvariant()}finally{$hasher.Dispose()}
        if($inUse -cne $digest){throw 'The enrolled Cafe desktop entry has changed.'}
        [pscustomobject]@{Family=$family;Path=$path;Arguments=$arguments;EntryLease=$entry;ReceiptLease=$receipt.Lease}
        $entry=$null;$receipt=$null
    }finally{if($entry){$entry.Dispose()};if($receipt){$receipt.Lease.Dispose()}}
}
function Start-CafeInstalledRedirectRoute($Route) {
    if($Route.Family -ceq 'Home'){
        Start-Process -FilePath $Route.Path -ArgumentList '--home-desktop' -WorkingDirectory ([IO.Path]::GetDirectoryName($Route.Path)) -WindowStyle Normal -Wait -ErrorAction Stop
    }elseif($Route.Family -ceq 'Core'){
        Start-Process -FilePath $Route.Path -WorkingDirectory ([IO.Path]::GetDirectoryName($Route.Path)) -WindowStyle Hidden -Wait -ErrorAction Stop
    }else{throw 'Unverified Cafe route family.'}
}
function Invoke-CafeInstalledRedirect {
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
       $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1' -or $env:CAFE_WEB_ACTION -or $env:CAFE_HOME_ACTION -or
       $env:CAFE_HOME_PLAY_V2_ACTION -or -not [Environment]::UserInteractive){return $false}
    $route=$null;$identity=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return $false}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        if(-not $identity.IsAuthenticated -or $identity.IsSystem -or -not $identity.User){return $false}
        $root=Join-Path $local 'CafeLauncher\Managed'
        $route=Get-CafeInstalledRedirect $root $identity.User.Value
        if(-not $route){return $false}
        Start-CafeInstalledRedirectRoute $route
        return $true
    }catch{
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show('Managed Cafe could not be opened from this BAT. Use your official Desktop Cafe shortcut or the approved repair. No portable copy was opened.','Cafe')
        return $true
    }finally{
        if($route){$route.EntryLease.Dispose();$route.ReceiptLease.Dispose()}
        if($identity){$identity.Dispose()}
    }
}
# END CAFE PORTABLE MANAGED REDIRECT
if(Invoke-CafeInstalledRedirect){return}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$script:CafeLauncherTestMode=([string]$env:CAFE_LAUNCHER_TEST_MODE -ceq '1')
Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text.RegularExpressions;
using System.Text;
using System.Threading;

public sealed class CafeLauncherUpdateBackgroundWorker : BackgroundWorker {
    private readonly string uri;
    private readonly Func<string, string, string, string, long> timingStart;
    private readonly Action<long, string, int> timingComplete;
    public string ResultText { get; private set; }
    public string ErrorText { get; private set; }
    public string ErrorBody { get; private set; }
    public string RateLimitRemaining { get; private set; }
    public string RateLimitLimit { get; private set; }
    public int HttpStatus { get; private set; }
    public int WorkerThreadId { get; private set; }

    public CafeLauncherUpdateBackgroundWorker(string uri, Func<string, string, string, string, long> timingStart, Action<long, string, int> timingComplete) {
        this.uri = uri;
        this.timingStart = timingStart;
        this.timingComplete = timingComplete;
        DoWork += delegate(object sender, DoWorkEventArgs e) {
            WorkerThreadId = Thread.CurrentThread.ManagedThreadId;
            long timingId = timingStart("HTTP", "GitHub Get", this.uri, "Startup");
            try {
                ServicePointManager.SecurityProtocol = ServicePointManager.SecurityProtocol | SecurityProtocolType.Tls12;
                var request = (HttpWebRequest)WebRequest.Create(this.uri);
                request.Method = "GET";
                request.UserAgent = "CafeLauncher-Updater";
                request.Accept = "application/vnd.github+json";
                request.Timeout = 8000;
                request.ReadWriteTimeout = 8000;
                using (var response = (HttpWebResponse)request.GetResponse())
                using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8)) {
                    HttpStatus = (int)response.StatusCode;
                    RateLimitRemaining = response.Headers["X-RateLimit-Remaining"];
                    RateLimitLimit = response.Headers["X-RateLimit-Limit"];
                    ResultText = reader.ReadToEnd();
                }
                timingComplete(timingId, "Success", HttpStatus);
            } catch (Exception error) {
                var webError = error as WebException;
                var response = webError == null ? null : webError.Response as HttpWebResponse;
                if (response != null) {
                    using (response) {
                        HttpStatus = (int)response.StatusCode;
                        RateLimitRemaining = response.Headers["X-RateLimit-Remaining"];
                        RateLimitLimit = response.Headers["X-RateLimit-Limit"];
                        try {
                            using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8)) {
                                ErrorBody = reader.ReadToEnd();
                            }
                        } catch { }
                    }
                }
                ErrorText = error.Message;
                timingComplete(timingId, "Failed", HttpStatus);
            }
        };
    }
}

public sealed class CafeLiveLogHistoryBackgroundWorker {
    private readonly string path;
    private readonly long snapshotLength;
    private readonly System.Threading.Tasks.Task work;
    public string[] Entries { get; private set; }
    public string ErrorText { get; private set; }
    public bool IsBusy { get { return !work.IsCompleted; } }

    public CafeLiveLogHistoryBackgroundWorker(string path, long snapshotLength) {
        this.path = path;
        this.snapshotLength = snapshotLength;
        Entries = new string[0];
        work = System.Threading.Tasks.Task.Factory.StartNew((Action)delegate {
            try { Entries = ReadEntries(); }
            catch (Exception error) { ErrorText = error.Message; }
        }, System.Threading.CancellationToken.None, System.Threading.Tasks.TaskCreationOptions.None, System.Threading.Tasks.TaskScheduler.Default);
    }

    private string[] ReadEntries() {
        byte[] bytes;
        if (!File.Exists(path)) return new string[0];
        using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
            long end = Math.Min(snapshotLength, file.Length);
            long start = 0;
            long position = end;
            int newlineCount = 0;
            byte[] buffer = new byte[8192];
            bool foundStart = false;
            while (position > 0 && newlineCount <= 2000) {
                int chunkLength = (int)Math.Min(buffer.Length, position);
                position -= chunkLength;
                file.Seek(position, SeekOrigin.Begin);
                int chunkRead = 0;
                while (chunkRead < chunkLength) {
                    int read = file.Read(buffer, chunkRead, chunkLength - chunkRead);
                    if (read <= 0) break;
                    chunkRead += read;
                }
                for (int i = chunkRead - 1; i >= 0; i--) {
                    if (buffer[i] != (byte)'\n') continue;
                    newlineCount++;
                    if (newlineCount > 2000) {
                        start = position + i + 1;
                        foundStart = true;
                        break;
                    }
                }
                if (foundStart) break;
            }
            long length = end - start;
            if (length > Int32.MaxValue) throw new IOException("The log snapshot is too large to read.");
            file.Seek(start, SeekOrigin.Begin);
            bytes = new byte[(int)length];
            int offset = 0;
            while (offset < bytes.Length) {
                int read = file.Read(bytes, offset, bytes.Length - offset);
                if (read <= 0) break;
                offset += read;
            }
            if (offset != bytes.Length) Array.Resize(ref bytes, offset);
        }

        string text = Encoding.UTF8.GetString(bytes).TrimStart('\uFEFF');
        var lines = new List<string>();
        using (var reader = new StringReader(text)) {
            string line;
            while ((line = reader.ReadLine()) != null) lines.Add(line);
        }
        int first = Math.Max(0, lines.Count - 2000);
        var entries = new List<string>();
        var current = new StringBuilder();
        for (int i = first; i < lines.Count; i++) {
            string line = lines[i];
            if (Regex.IsMatch(line, @"^\d{2}:\d{2}:\d{2} \[[A-Z]+\] ")) {
                if (current.Length > 0) entries.Add(Regex.Replace(current.ToString(), @"\s+", " ").Trim());
                current.Clear();
                current.Append(line);
            } else if (current.Length > 0) {
                current.Append(' ').Append(line);
            } else if (!String.IsNullOrWhiteSpace(line)) {
                current.Append(line);
            }
        }
        if (current.Length > 0) entries.Add(Regex.Replace(current.ToString(), @"\s+", " ").Trim());
        return entries.ToArray();
    }
}

public sealed class CafeTimingEntry {
    public long Id { get; set; }
    public string Group { get; set; }
    public string Type { get; set; }
    public string Name { get; set; }
    public string HostPath { get; set; }
    public double StartOffsetMs { get; set; }
    public double ElapsedMs { get; set; }
    public string Outcome { get; set; }
    public int? HttpStatus { get; set; }
    public bool IsComplete { get; set; }
}

public static class CafeTimingTrace {
    private static readonly Stopwatch Clock = Stopwatch.StartNew();
    private static readonly ConcurrentDictionary<long, CafeTimingEntry> Entries = new ConcurrentDictionary<long, CafeTimingEntry>();
    private static readonly ConcurrentQueue<long> EntryOrder = new ConcurrentQueue<long>();
    private const int MaxEntries = 500;
    private static long nextId;
    private static long dashboardReadyTicks = -1;
    private static long startupCompleteTicks = -1;
    private static volatile bool profileDone,updateDone;

    public static long Start(string type, string name, string uri) {
        return Start(type, name, uri, "Later");
    }

    public static long StartLater(string type, string name, string uri) {
        return Start(type, name, uri, "Later");
    }

    public static long Start(string type, string name, string uri, string group) {
        var parsed = ParseUri(uri);
        long id = Interlocked.Increment(ref nextId);
        var entry = new CafeTimingEntry {
            Id = id,
            Group = String.Equals(group, "Startup", StringComparison.Ordinal) ? "Startup" : "Later",
            Type = SafeLabel(type, "Operation"),
            Name = SafeLabel(name, "Unnamed operation"),
            HostPath = parsed,
            StartOffsetMs = Clock.Elapsed.TotalMilliseconds,
            ElapsedMs = 0,
            Outcome = "Running",
            IsComplete = false
        };
        Entries[id] = entry;
        EntryOrder.Enqueue(id);
        while (Entries.Count > MaxEntries) {
            long oldest;
            if (!EntryOrder.TryDequeue(out oldest)) break;
            CafeTimingEntry removed;
            Entries.TryRemove(oldest, out removed);
        }
        return id;
    }

    public static void Complete(long id, string outcome, int httpStatus) {
        CafeTimingEntry entry;
        if (!Entries.TryGetValue(id, out entry)) return;
        entry.ElapsedMs = Math.Max(0, Clock.Elapsed.TotalMilliseconds - entry.StartOffsetMs);
        entry.Outcome = SafeLabel(outcome, "Completed");
        entry.HttpStatus = httpStatus >= 100 && httpStatus <= 599 ? (int?)httpStatus : null;
        entry.IsComplete = true;
    }

    public static void MarkDashboardReady() {
        Interlocked.CompareExchange(ref dashboardReadyTicks, Clock.ElapsedTicks, -1);
    }

    public static void MarkStartupPart(bool profile) {
        if(profile)profileDone=true;else updateDone=true;
        if(profileDone&&updateDone) Interlocked.CompareExchange(ref startupCompleteTicks,Clock.ElapsedTicks,-1);
    }

    public static double? DashboardReadyMs {
        get { long ticks = Interlocked.Read(ref dashboardReadyTicks); return ticks < 0 ? (double?)null : ticks * 1000.0 / Stopwatch.Frequency; }
    }

    public static double? StartupElapsedMs {
        get { long ticks = Interlocked.Read(ref startupCompleteTicks); return (ticks < 0 ? Clock.ElapsedTicks : ticks) * 1000.0 / Stopwatch.Frequency; }
    }

    public static bool StartupIsComplete { get { return Interlocked.Read(ref startupCompleteTicks) >= 0; } }

    public static CafeTimingEntry[] Snapshot() {
        var copy = new List<CafeTimingEntry>(Entries.Values);
        copy.Sort(delegate(CafeTimingEntry a, CafeTimingEntry b) { return a.StartOffsetMs.CompareTo(b.StartOffsetMs); });
        return copy.ToArray();
    }

    private static string SafeLabel(string value, string fallback) {
        if (String.IsNullOrWhiteSpace(value)) return fallback;
        string safe = Regex.Replace(value.Trim(), "[\\r\\n\\t]+", " ");
        return safe.Length > 100 ? safe.Substring(0, 100) : safe;
    }

    private static string ParseUri(string value) {
        Uri uri;
        if (!Uri.TryCreate(value, UriKind.Absolute, out uri)) return "";
        string path = Regex.Replace(uri.AbsolutePath, @"(?i)/[0-9]{6,}(?=/|$)", "/[id]");
        path = Regex.Replace(path, @"(?i)/[0-9a-f]{32,}(?=/|$)", "/[id]");
        return uri.Host + path;
    }
}
'@
[System.Windows.Forms.Application]::EnableVisualStyles()

function Start-CafeTimingOperation {
    param([string]$Type,[string]$Name,[string]$Uri='',[ValidateSet('Startup','Later')][string]$Group='Later')
    return [CafeTimingTrace]::Start($Type,$Name,$Uri,$Group)
}

function Complete-CafeTimingOperation {
    param([long]$Id,[string]$Outcome='Success',[int]$HttpStatus=0)
    [CafeTimingTrace]::Complete($Id,$Outcome,$HttpStatus)
}

function Get-CafeTimingDelegates {
    $startMethod=[CafeTimingTrace].GetMethod('StartLater',[type[]]@([string],[string],[string]))
    $startStartupMethod=[CafeTimingTrace].GetMethod('Start',[type[]]@([string],[string],[string],[string]))
    $completeMethod=[CafeTimingTrace].GetMethod('Complete',[type[]]@([long],[string],[int]))
    return [pscustomobject]@{
        Start=[Delegate]::CreateDelegate([Func[string,string,string,long]],$startMethod)
        StartStartup=[Delegate]::CreateDelegate([Func[string,string,string,string,long]],$startStartupMethod)
        Complete=[Delegate]::CreateDelegate([Action[long,string,int]],$completeMethod)
    }
}

function New-CafeLauncherUpdateWorker {
    param([Parameter(Mandatory=$true)][string]$Uri)
    $timing=Get-CafeTimingDelegates
    return [CafeLauncherUpdateBackgroundWorker]::new($Uri,$timing.StartStartup,$timing.Complete)
}

function Invoke-CafeTimedRequest {
    param([string]$Name,[string]$Uri,[scriptblock]$Request,[ValidateSet('Startup','Later')][string]$Group='Later')
    $timingId=Start-CafeTimingOperation -Type 'HTTP' -Name $Name -Uri $Uri -Group $Group
    $httpStatus=0
    try{
        $result=& $Request
        try{if($null -ne $result.StatusCode){$httpStatus=[int]$result.StatusCode}}catch{}
        Complete-CafeTimingOperation -Id $timingId -Outcome 'Success' -HttpStatus $httpStatus
        return $result
    }catch{
        try{if($_.Exception.Response.StatusCode){$httpStatus=[int]$_.Exception.Response.StatusCode}}catch{}
        Complete-CafeTimingOperation -Id $timingId -Outcome 'Failed' -HttpStatus $httpStatus
        throw
    }
}

$script:CafeLauncherInitializationTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Launcher initialization' -Group Startup

$script:LauncherRunningRelease='unknown'
try{
    $startupSource=[string]$env:CAFE_SCRIPT
    if(-not [string]::IsNullOrWhiteSpace($startupSource) -and (Test-Path -LiteralPath $startupSource -PathType Leaf)){
        $startupVersionMatch=[regex]::Match([IO.File]::ReadAllText($startupSource),'(?m)^# CAFE_RELEASE=(\d{4}\.\d{1,2}\.\d{1,2}\.\d+)\s*$')
        if($startupVersionMatch.Success){$script:LauncherRunningRelease=$startupVersionMatch.Groups[1].Value}
    }
}catch{}

$BG = [System.Drawing.Color]::FromArgb(20,23,30)
$PANEL = [System.Drawing.Color]::FromArgb(31,36,46)
$CARD = [System.Drawing.Color]::FromArgb(39,45,57)
$BLACK = [System.Drawing.Color]::FromArgb(12,15,20)
$BLUE = [System.Drawing.Color]::FromArgb(35,125,245)
$WHITE = [System.Drawing.Color]::FromArgb(240,243,248)
$MUTED = [System.Drawing.Color]::FromArgb(160,170,185)

$script:LogPath = Join-Path $env:TEMP "CafeLauncher.log"
$script:LogBox = $null
$script:LiveLogHydrated = $false
$script:LiveLogHydrating = $false
$script:LiveLogSequence = 0
$script:LiveLogHydrationCutoff = 0
$script:LiveRemoteLogOffset = [long]0
$script:LiveLogPendingEntries = New-Object 'System.Collections.Generic.List[object]'
$script:LiveLogHydrationEntries = [string[]]@()
$script:LiveLogHydrationIndex = 0
$script:LiveLogHydrationWorker = $null
$script:LiveLogHydrationTimer = $null
$script:LiveLogHydrationTimingId = 0
$script:ClearLogsButton = $null
$script:LogFileSyncRoot = New-Object object
$script:SentryDsn = 'https://0d97a16d9ecacc4ebced5dddd7b4aff1@o4512273562402816.ingest.de.sentry.io/4512273566007376'
$script:SentryLogWorker = $null
try {
    $previousLog=@()
    if(-not $env:CAFE_HOME_ACTION -and -not $env:CAFE_HOME_PLAY_V2_ACTION){
        if(Test-Path -LiteralPath $script:LogPath -PathType Leaf){$previousLog=@(Get-Content -LiteralPath $script:LogPath -Tail 2000 -ErrorAction Stop)}
        Set-Content -LiteralPath $script:LogPath -Value $previousLog -Encoding UTF8
    }
} catch {}

function Add-LiveLogLine {
    param([string]$Line,[switch]$NoScroll)
    if(-not $script:LogBox -or $script:LogBox.IsDisposed){return}
    $start=$script:LogBox.TextLength
    $script:LogBox.SelectionStart=$start
    $script:LogBox.SelectionLength=0
    $script:LogBox.SelectionColor=$script:LogBaseColor
    $script:LogBox.SelectionFont=$script:LogBaseFont
    $script:LogBox.AppendText($Line + [Environment]::NewLine)

    $rules=@(
        @{Pattern='^\d{2}:\d{2}:\d{2}';Color=[System.Drawing.Color]::FromArgb(130,145,165)},
        @{Pattern='\[(ERROR|WARN|RESULT|SUMMARY)\]';Color=[System.Drawing.Color]::FromArgb(255,190,105)}
    )
    foreach($rule in $rules){
        foreach($match in [regex]::Matches($Line,$rule.Pattern)){
            $script:LogBox.Select($start+$match.Index,$match.Length)
            $script:LogBox.SelectionColor=$rule.Color
        }
    }
    $messageMatch=[regex]::Match($Line,'\[(ERROR|WARN)\] (.*)$')
    if($messageMatch.Success -and $messageMatch.Groups[2].Length -gt 0){
        $detailColor=if($messageMatch.Groups[1].Value -eq 'ERROR'){[System.Drawing.Color]::FromArgb(255,115,115)}else{[System.Drawing.Color]::FromArgb(255,190,105)}
        $script:LogBox.Select($start+$messageMatch.Groups[2].Index,$messageMatch.Groups[2].Length)
        $script:LogBox.SelectionColor=$detailColor
    }
    $valueRules=@(
        @{Pattern='(?i)\brequested\s*:?[ ]*[^|]+';Color=[System.Drawing.Color]::FromArgb(120,175,255)},
        @{Pattern='(?i)\bactual\s*:?[ ]*[^|]+';Color=[System.Drawing.Color]::FromArgb(100,215,230)},
        @{Pattern='(?i)\btarget\s*:?[ ]*[^|]+';Color=[System.Drawing.Color]::FromArgb(195,150,245)}
    )
    foreach($rule in $valueRules){
        foreach($match in [regex]::Matches($Line,$rule.Pattern)){
            $script:LogBox.Select($start+$match.Index,$match.Length)
            $script:LogBox.SelectionColor=$rule.Color
        }
    }
    $statusColors=@{
        APPLIED=[System.Drawing.Color]::FromArgb(105,220,140)
        SUCCESS=[System.Drawing.Color]::FromArgb(105,220,140)
        FAILED=[System.Drawing.Color]::FromArgb(255,115,115)
        ERROR=[System.Drawing.Color]::FromArgb(255,115,115)
        PARTIAL=[System.Drawing.Color]::FromArgb(255,190,105)
        FALLBACK=[System.Drawing.Color]::FromArgb(255,190,105)
        UNVERIFIED=[System.Drawing.Color]::FromArgb(255,190,105)
        WARN=[System.Drawing.Color]::FromArgb(255,190,105)
        SKIPPED=[System.Drawing.Color]::FromArgb(150,180,220)
        PENDING=[System.Drawing.Color]::FromArgb(150,180,220)
    }
    foreach($status in $statusColors.Keys){
        foreach($match in [regex]::Matches($Line,('(?i)\b'+[regex]::Escape($status)+'\b'))){
            $script:LogBox.Select($start+$match.Index,$match.Length)
            $script:LogBox.SelectionColor=$statusColors[$status]
        }
    }
    foreach($match in [regex]::Matches($Line,'\b(FabMode|ArliMode|ArmlMode|OliMode|BrileMode|Provmode|Apply Graphics|Play \+ Exec|Save Locally|Save & Sync)\b')){
        $script:LogBox.Select($start+$match.Index,$match.Length)
        $script:LogBox.SelectionFont=$script:LogBoldFont
    }

    if(-not $NoScroll){
        $script:LogBox.SelectionStart=$script:LogBox.TextLength
        $script:LogBox.SelectionLength=0
        $script:LogBox.SelectionColor=$script:LogBaseColor
        $script:LogBox.SelectionFont=$script:LogBaseFont
        $script:LogBox.ScrollToCaret()
    }
}

function Complete-LiveLogHistoryHydration {
    if($script:LiveLogHydrationTimer){$script:LiveLogHydrationTimer.Stop()}
    $pending=@()
    [System.Threading.Monitor]::Enter($script:LogFileSyncRoot)
    try {
        $pending=$script:LiveLogPendingEntries.ToArray()
        $script:LiveLogPendingEntries.Clear()
        $script:LiveLogHydrating=$false
        $script:LiveLogHydrated=$true
    }finally{[System.Threading.Monitor]::Exit($script:LogFileSyncRoot)}
    foreach($entry in $pending){Add-LiveLogLine -Line ([string]$entry.Line)}
    if($script:ClearLogsButton -and -not $script:ClearLogsButton.IsDisposed){$script:ClearLogsButton.Enabled=$true}
    if($script:LiveLogHydrationTimingId){Complete-CafeTimingOperation -Id $script:LiveLogHydrationTimingId -Outcome 'Success';$script:LiveLogHydrationTimingId=0}
    if($script:StatusLine -and -not $script:StatusLine.IsDisposed -and $script:StatusLine.Text -eq 'Loading recent logs...'){$script:StatusLine.Text='Logs loaded.'}
}

function Initialize-LiveLogHistory {
    if($script:LiveLogHydrated -or $script:LiveLogHydrating -or -not $script:LogBox -or $script:LogBox.IsDisposed){return}
    $script:LiveLogHydrationTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Retained log load' -Group Later
    try {
        [System.Threading.Monitor]::Enter($script:LogFileSyncRoot)
        try {
            $script:LiveLogHydrating=$true
            $script:LiveLogHydrationCutoff=$script:LiveLogSequence
            $script:LiveLogPendingEntries.Clear()
            $snapshotLength=if(Test-Path -LiteralPath $script:LogPath -PathType Leaf){[int64](Get-Item -LiteralPath $script:LogPath -ErrorAction Stop).Length}else{[int64]0}
            $script:LiveRemoteLogOffset=$snapshotLength
        }finally{[System.Threading.Monitor]::Exit($script:LogFileSyncRoot)}
        $script:LogBox.Clear()
        if($script:StatusLine -and -not $script:StatusLine.IsDisposed){$script:StatusLine.Text='Loading recent logs...'}
        if($script:ClearLogsButton -and -not $script:ClearLogsButton.IsDisposed){$script:ClearLogsButton.Enabled=$false}
        $worker=[CafeLiveLogHistoryBackgroundWorker]::new([string]$script:LogPath,[long]$snapshotLength)
        $script:LiveLogHydrationWorker=$worker
        $script:LiveLogHydrationTimer.Start()
    }catch{
        [System.Threading.Monitor]::Enter($script:LogFileSyncRoot)
        try{$script:LiveLogPendingEntries.Clear();$script:LiveLogHydrating=$false}
        finally{[System.Threading.Monitor]::Exit($script:LogFileSyncRoot)}
        if($script:ClearLogsButton -and -not $script:ClearLogsButton.IsDisposed){$script:ClearLogsButton.Enabled=$true}
        if($script:StatusLine -and -not $script:StatusLine.IsDisposed){$script:StatusLine.Text='Could not load log history; hide and reopen Show Logs to retry.'}
        if($script:LiveLogHydrationTimingId){Complete-CafeTimingOperation -Id $script:LiveLogHydrationTimingId -Outcome 'Failed';$script:LiveLogHydrationTimingId=0}
        Write-Log ('Retained log load could not start: '+$_.Exception.Message) 'WARN'
    }
}

function Write-Log {
    param([string]$Message, [string]$Level = "INFO", [string]$LiveMessage=$null, [string]$FileDetail=$null)
    $line = "{0} [{1}] {2}" -f (Get-Date -Format "HH:mm:ss"), $Level, $Message
    if(-not [string]::IsNullOrWhiteSpace($FileDetail)){$line+=[Environment]::NewLine+$FileDetail}
    $visibleMessage=if($PSBoundParameters.ContainsKey('LiveMessage')){$LiveMessage}else{$Message}
    $liveLine="{0} [{1}] {2}" -f (Get-Date -Format "HH:mm:ss"), $Level, ([regex]::Replace([string]$visibleMessage,'\s+',' ').Trim())
    if($script:StepScope){
        if($Level -eq "ERROR"){$script:StepScopeError=$true}
        elseif($Level -eq "WARN"){$script:StepScopeWarning=$true}
    }
    $appendLive=$false
    [System.Threading.Monitor]::Enter($script:LogFileSyncRoot)
    try {
        try { Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8 } catch {}
        $script:LiveLogSequence++
        $liveSequence=$script:LiveLogSequence
        if($script:LiveLogHydrating){
            $script:LiveLogPendingEntries.Add([pscustomobject]@{Sequence=$liveSequence;Line=$liveLine})
        }elseif($script:LiveLogHydrated -and $liveSequence -gt $script:LiveLogHydrationCutoff){$appendLive=$true}
    }finally{[System.Threading.Monitor]::Exit($script:LogFileSyncRoot)}
    if($script:StatusLine -and -not $script:StatusLine.IsDisposed -and
        $Level -in @('ERROR','WARN','RESULT','SUMMARY')){
        try {
            $messageForStatus=[regex]::Replace([string]$visibleMessage,'\s+',' ').Trim()
            if($script:StatusLine.InvokeRequired){
                [void]$script:StatusLine.BeginInvoke([Action]{
                    $script:StatusLine.Text=$messageForStatus
                })
            }else{
                $script:StatusLine.Text=$messageForStatus
                $script:StatusLine.ForeColor=if($Level -eq 'ERROR'){
                    [System.Drawing.Color]::FromArgb(255,128,128)
                }elseif($Level -eq 'WARN'){
                    [System.Drawing.Color]::FromArgb(255,190,105)
                }else{$MUTED}
            }
        }catch{}
    }
    if ($appendLive -and $script:LogBox -and -not $script:LogBox.IsDisposed) {
        try {
            if ($script:LogBox.InvokeRequired) {
                $null = $script:LogBox.BeginInvoke([Action]{
                    if($script:LiveLogHydrated -and $liveSequence -gt $script:LiveLogHydrationCutoff){
                        Add-LiveLogLine -Line $liveLine
                    }
                })
            } elseif($liveSequence -gt $script:LiveLogHydrationCutoff) {
                Add-LiveLogLine -Line $liveLine
            }
        } catch {}
    }
}

function New-CafeSentryLogWorker {
    if(-not ('CafeSentryLogWorker' -as [type])){
        Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;

public sealed class CafeSentryLogWorker : BackgroundWorker {
    private readonly string dsn;
    private readonly string logPath;
    private readonly string release;
    private readonly Func<string, string, string, long> timingStart;
    private readonly Action<long, string, int> timingComplete;
    public string ReportId { get; private set; }
    public string ErrorText { get; private set; }

    public CafeSentryLogWorker(string dsn, string logPath, string release, Func<string, string, string, long> timingStart, Action<long, string, int> timingComplete) {
        this.dsn = dsn;
        this.logPath = logPath;
        this.release = release;
        this.timingStart = timingStart;
        this.timingComplete = timingComplete;
        DoWork += delegate(object sender, DoWorkEventArgs e) {
            try { Send(); }
            catch (WebException error) {
                var response = error.Response as HttpWebResponse;
                if (response != null) {
                    using (response) {
                        ErrorText = "Sentry returned HTTP " + (int)response.StatusCode + " (" + response.StatusDescription + ").";
                    }
                } else { ErrorText = error.Message; }
            }
            catch (Exception error) { ErrorText = error.Message; }
        };
    }

    private static byte[] Utf8(string value) { return new UTF8Encoding(false).GetBytes(value); }

    private static byte[] ReadLog(string path) {
        using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        using (var copy = new MemoryStream()) {
            file.CopyTo(copy);
            return copy.ToArray();
        }
    }

    private void Send() {
        Uri uri;
        if (!Uri.TryCreate(dsn, UriKind.Absolute, out uri) || uri.Scheme != Uri.UriSchemeHttps)
            throw new InvalidOperationException("The Sentry DSN must be a valid HTTPS URL.");
        string path = uri.AbsolutePath.TrimEnd('/');
        int lastSlash = path.LastIndexOf('/');
        string projectId = path.Substring(lastSlash + 1);
        if (String.IsNullOrEmpty(projectId) || String.IsNullOrEmpty(uri.UserInfo))
            throw new InvalidOperationException("The Sentry DSN is missing its project ID or public key.");
        string publicKey = uri.UserInfo.Split(':')[0];
        string prefix = path.Substring(0, lastSlash);
        var endpoint = new UriBuilder(uri.Scheme, uri.Host, uri.IsDefaultPort ? -1 : uri.Port);
        endpoint.Path = prefix + "/api/" + projectId + "/envelope/";

        byte[] log = ReadLog(logPath);
        string id = Guid.NewGuid().ToString("N");
        string sentAt = DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ss.fffZ", CultureInfo.InvariantCulture);
        byte[] envelopeHeader = Utf8("{\"event_id\":\"" + id + "\",\"sent_at\":\"" + sentAt + "\"}\n");
        byte[] eventBody = Utf8("{\"event_id\":\"" + id + "\",\"timestamp\":\"" + sentAt +
            "\",\"platform\":\"other\",\"level\":\"error\",\"logger\":\"CafeLauncher\",\"message\":\"User sent CafeLauncher logs\",\"release\":\"" +
            release + "\",\"fingerprint\":[\"cafelauncher-log-report\",\"" + id + "\"]}");
        byte[] eventHeader = Utf8("{\"type\":\"event\",\"length\":" + eventBody.Length.ToString(CultureInfo.InvariantCulture) +
            ",\"content_type\":\"application/json\"}\n");
        byte[] attachmentHeader = Utf8("{\"type\":\"attachment\",\"length\":" + log.Length.ToString(CultureInfo.InvariantCulture) +
            ",\"filename\":\"CafeLauncher.log\",\"content_type\":\"text/plain\"}\n");
        byte[] newline = new byte[] { 10 };

        long timingId = timingStart("HTTP", "Sentry log submission", endpoint.Uri.ToString());
        int httpStatus = 0;
        try {
        var request = (HttpWebRequest)WebRequest.Create(endpoint.Uri);
        request.Method = "POST";
        request.ContentType = "application/x-sentry-envelope";
        request.UserAgent = "CafeLauncher-Log-Report";
        request.Headers["X-Sentry-Auth"] = "Sentry sentry_version=7, sentry_client=cafelauncher/1.0, sentry_key=" + publicKey;
        request.AllowAutoRedirect = false;
        request.Timeout = 30000;
        request.ReadWriteTimeout = 30000;
        request.ContentLength = (long)envelopeHeader.Length + eventHeader.Length + eventBody.Length +
            newline.Length + attachmentHeader.Length + log.Length + newline.Length;
        using (var stream = request.GetRequestStream()) {
            stream.Write(envelopeHeader, 0, envelopeHeader.Length);
            stream.Write(eventHeader, 0, eventHeader.Length);
            stream.Write(eventBody, 0, eventBody.Length);
            stream.Write(newline, 0, newline.Length);
            stream.Write(attachmentHeader, 0, attachmentHeader.Length);
            stream.Write(log, 0, log.Length);
            stream.Write(newline, 0, newline.Length);
        }
        using (var response = (HttpWebResponse)request.GetResponse()) {
            httpStatus = (int)response.StatusCode;
            if ((int)response.StatusCode < 200 || (int)response.StatusCode >= 300)
                throw new InvalidOperationException("Sentry returned HTTP " + (int)response.StatusCode + ".");
        }
        timingComplete(timingId, "Success", httpStatus);
        ReportId = id;
        } catch (WebException error) {
            var response = error.Response as HttpWebResponse;
            if (response != null) httpStatus = (int)response.StatusCode;
            timingComplete(timingId, "Failed", httpStatus);
            throw;
        } catch (Exception) {
            timingComplete(timingId, "Failed", httpStatus);
            throw;
        }
    }
}
'@
    }
    $timing=Get-CafeTimingDelegates
    return (New-Object CafeSentryLogWorker($script:SentryDsn,$script:LogPath,$script:LauncherRunningRelease,$timing.Start,$timing.Complete))
}

$script:GitHubRateLimitSnapshot=$null
$script:GitHubRateLimitLabel=$null
$script:CloudReadSource='Checking'
$script:CloudReadSourceLabel=$null
function Set-CafeCloudReadSourceDisplay {
    param([ValidateSet('Checking','Backend','GitHubMirror','LocalFallback','LocalPending')][string]$Source)
    $script:CloudReadSource=$Source
    if($script:CloudReadSourceLabel -and -not $script:CloudReadSourceLabel.IsDisposed){
        switch($Source){
            'Backend' {$script:CloudReadSourceLabel.Text='Read source: Backend API';$script:CloudReadSourceLabel.ForeColor=$script:DashboardPalette.Accent;break}
            'GitHubMirror' {$script:CloudReadSourceLabel.Text='Read source: GitHub fallback';$script:CloudReadSourceLabel.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105);break}
            'LocalFallback' {$script:CloudReadSourceLabel.Text='Read source: Local data';$script:CloudReadSourceLabel.ForeColor=$script:DashboardPalette.Muted;break}
            'LocalPending' {$script:CloudReadSourceLabel.Text='Read source: Local pending edits';$script:CloudReadSourceLabel.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105);break}
            default {$script:CloudReadSourceLabel.Text='Read source: Checking backend';$script:CloudReadSourceLabel.ForeColor=$script:DashboardPalette.Muted}
        }
    }
    if($script:GitHubRateLimitLabel -and -not $script:GitHubRateLimitLabel.IsDisposed){
        $script:GitHubRateLimitLabel.Visible=($Source -eq 'GitHubMirror')
    }
}
function Set-CafeGitHubRateLimitDisplay {
    param([string]$Remaining,[string]$Limit)
    $remainingValue=0;$limitValue=0
    if(-not [int]::TryParse($Remaining,[ref]$remainingValue) -or
       -not [int]::TryParse($Limit,[ref]$limitValue) -or $limitValue -le 0 -or
       $remainingValue -lt 0 -or $remainingValue -gt $limitValue){return}
    $snapshot=[pscustomobject]@{Remaining=$remainingValue;Limit=$limitValue;CheckedAt=[DateTime]::Now}
    $script:GitHubRateLimitSnapshot=$snapshot
    if(-not $script:GitHubRateLimitLabel -or $script:GitHubRateLimitLabel.IsDisposed){return}
    $labelText=("GitHub API: {0}/{1} left`nLast checked {2}" -f $remainingValue,$limitValue,$snapshot.CheckedAt.ToString('HH:mm:ss'))
    try{
        $script:GitHubRateLimitLabel.Text=$labelText
        $script:GitHubRateLimitLabel.ForeColor=if($remainingValue -le 5){[System.Drawing.Color]::FromArgb(255,150,120)}else{$MUTED}
        $script:GitHubRateLimitLabel.Visible=($script:CloudReadSource -eq 'GitHubMirror')
    }catch{}
}
function Update-CafeGitHubRateLimitFromHeaders {
    param($Headers)
    if(-not $Headers){return}
    try{
        Set-CafeGitHubRateLimitDisplay -Remaining ([string]$Headers['X-RateLimit-Remaining']) `
            -Limit ([string]$Headers['X-RateLimit-Limit'])
    }catch{}
}
function Invoke-CafeGitHubRestMethod {
    param([Parameter(Mandatory=$true)][string]$Uri,[string]$Method='Get',
          [hashtable]$Headers=@{},[int]$TimeoutSec=30,[int]$MaximumRedirection=5,
          [string]$ContentType,[object]$Body,[string]$TimingName,
          [ValidateSet('Startup','Later')][string]$TimingGroup='Later')
    $request=@{
        Uri=$Uri;Method=$Method;Headers=$Headers;TimeoutSec=$TimeoutSec
        MaximumRedirection=$MaximumRedirection;UseBasicParsing=$true;ErrorAction='Stop'
    }
    if($ContentType){$request.ContentType=$ContentType}
    if($PSBoundParameters.ContainsKey('Body')){$request.Body=$Body}
    $operationName=if([string]::IsNullOrWhiteSpace($TimingName)){'GitHub '+$Method}else{$TimingName}
    $timingId=Start-CafeTimingOperation -Type 'HTTP' -Name $operationName -Uri $Uri -Group $TimingGroup
    $httpStatus=0
    try{$response=Invoke-WebRequest @request;$httpStatus=[int]$response.StatusCode}
    catch{
        if($_.Exception.Response){Update-CafeGitHubRateLimitFromHeaders -Headers $_.Exception.Response.Headers}
        try{if($_.Exception.Response.StatusCode){$httpStatus=[int]$_.Exception.Response.StatusCode}}catch{}
        Complete-CafeTimingOperation -Id $timingId -Outcome 'Failed' -HttpStatus $httpStatus
        throw
    }
    Complete-CafeTimingOperation -Id $timingId -Outcome 'Success' -HttpStatus $httpStatus
    Update-CafeGitHubRateLimitFromHeaders -Headers $response.Headers
    if([string]::IsNullOrWhiteSpace([string]$response.Content)){return $null}
    try{return ($response.Content | ConvertFrom-Json -ErrorAction Stop)}catch{return [string]$response.Content}
}

$script:StepResults=New-Object 'System.Collections.Generic.List[object]'
$script:RunOutcomes=New-Object 'System.Collections.Generic.List[object]'
$script:StepScope=$null
$script:StepScopeError=$false
$script:StepScopeWarning=$false
$script:ActiveRunName=''
function Set-RunOutcome {
    param([string]$Run,[string]$Setting,[string]$Requested,[string]$Target,
          [ValidateSet('APPLIED','FALLBACK','UNVERIFIED','SKIPPED','FAILED','PENDING')][string]$Status,
          [string]$Actual='',[string]$Detail='')
    if([string]::IsNullOrWhiteSpace($Run)){ $Run='Manual action' }
    foreach($old in @($script:RunOutcomes | Where-Object {$_.Run -eq $Run -and $_.Setting -eq $Setting})){
        [void]$script:RunOutcomes.Remove($old)
    }
    $script:RunOutcomes.Add([pscustomobject]@{
        Run=$Run;Setting=$Setting;Requested=$Requested;Target=$Target;Status=$Status;Actual=$Actual;Detail=$Detail
    })
}
function Clear-RunOutcomes {
    param([string]$Run)
    foreach($old in @($script:RunOutcomes | Where-Object {$_.Run -eq $Run})){
        [void]$script:RunOutcomes.Remove($old)
    }
}
function Set-StepResult {
    param([string]$Run,[string]$Step,[ValidateSet('SUCCESS','PARTIAL','SKIPPED','FAILED','PENDING')][string]$Status,[string]$Detail='')
    foreach($old in @($script:StepResults | Where-Object {$_.Run -eq $Run -and $_.Step -eq $Step})){
        [void]$script:StepResults.Remove($old)
    }
    $script:StepResults.Add([pscustomobject]@{Run=$Run;Step=$Step;Status=$Status;Detail=$Detail})
    Write-Log ($Run+' | '+$Step+' | '+$Status+$(if($Detail){' | '+$Detail}else{''})) 'RESULT'
}
function Start-StepScope {
    param([string]$Run,[string]$Step)
    $script:StepScope=[pscustomobject]@{Run=$Run;Step=$Step}
    $script:StepScopeError=$false
    $script:StepScopeWarning=$false
}
function Complete-StepScope {
    param([string]$Detail='Step finished; consult detailed logs for verification.')
    if(-not $script:StepScope){return}
    $scope=$script:StepScope
    $errorSeen=$script:StepScopeError
    $warnSeen=$script:StepScopeWarning
    $script:StepScope=$null
    $state=if($errorSeen){'FAILED'}elseif($warnSeen){'PARTIAL'}else{'SUCCESS'}
    if($errorSeen){$Detail='One or more errors reported. '+$Detail}
    elseif($warnSeen){$Detail='One or more warnings were reported; step may be partially applied. '+$Detail}
    Set-StepResult -Run $scope.Run -Step $scope.Step -Status $state -Detail $Detail
}
function Get-StepRecoveryAdvice {
    param([string]$Step,[string]$Status)
    if($Status -eq 'PENDING'){
        return 'This action is still running. Keep the launcher open, allow the helper download if prompted, and check LIVE LOGS for completion.'
    }
    if($Status -eq 'PARTIAL'){
        return 'Open LIVE LOGS and review the warnings for this step; verify the affected setting before retrying the profile.'
    }
    switch -Wildcard ($Step) {
        'Windows mouse speed/acceleration' { return 'Check LIVE LOGS for Windows read-back or permission errors, then verify pointer speed and acceleration in Windows Mouse settings.' }
        'NVIDIA settings' { return 'Check LIVE LOGS for the failed display, vibrance, or scaling operation; confirm the NVIDIA driver and requested display mode, then retry.' }
        'Install CS2 *' { return 'Check internet access and the CS2 cfg folder under the active Steam account; confirm the profile CFG URL or local file, then retry.' }
        'Launch apps*' { return 'Check the configured application paths and whether each app is installed; fix the missing path and retry Launch Apps.' }
        'Logitech live DPI' { return 'Check LIVE LOGS for the selected mouse/dongle and DPI read-back; keep the intended mouse connected and retry after helper download finishes.' }
        'Delayed Logitech DPI verification' { return 'Keep the target mouse connected, then retry the profile and confirm the requested DPI in LIVE LOGS.' }
        default { return 'Open LIVE LOGS for the error details for this step, resolve the reported device, permission, file, or network issue, then retry the profile.' }
    }
}
function Write-RunSummary {
    param([string]$Run)
    $items=@($script:StepResults | Where-Object {$_.Run -eq $Run})
    $counts=@{}
    foreach($state in @('SUCCESS','PARTIAL','SKIPPED','FAILED','PENDING')){$counts[$state]=@($items | Where-Object {$_.Status -eq $state}).Count}
    Write-Log ($Run+': '+$counts.SUCCESS+' SUCCESS, '+$counts.PARTIAL+' PARTIAL, '+$counts.SKIPPED+' SKIPPED, '+$counts.FAILED+' FAILED, '+$counts.PENDING+' PENDING') 'SUMMARY'
    foreach($item in @($items | Where-Object {$_.Status -in @('PARTIAL','FAILED','PENDING')})){
        $level=if($item.Status -eq 'FAILED'){'ERROR'}else{'WARN'}
        $detail=if([string]::IsNullOrWhiteSpace([string]$item.Detail)){'No additional error detail was recorded.'}else{[string]$item.Detail}
        $advice=Get-StepRecoveryAdvice -Step ([string]$item.Step) -Status ([string]$item.Status)
        Write-Log ($Run+' | '+$item.Step+' | '+$item.Status+': '+$detail+' Next: '+$advice) $level
    }
    $outcomes=@($script:RunOutcomes | Where-Object {$_.Run -eq $Run})
    foreach($outcome in $outcomes){
        $parts=@($Run+' | '+$outcome.Setting+' | '+$outcome.Status)
        if($outcome.Requested){$parts+=('requested: '+$outcome.Requested)}
        if($outcome.Target){$parts+=('target: '+$outcome.Target)}
        if($outcome.Actual){$parts+=('actual: '+$outcome.Actual)}
        if($outcome.Detail){$parts+=('detail: '+$outcome.Detail)}
        $liveParts=@($outcome.Setting+' - '+$outcome.Status)
        if($outcome.Requested){$liveParts+=('requested '+$outcome.Requested)}
        if($outcome.Target){$liveParts+=('target '+$outcome.Target)}
        if($outcome.Actual){$liveParts+=('actual '+$outcome.Actual)}
        if($outcome.Status -ne 'APPLIED' -and $outcome.Detail){$liveParts+=('detail '+$outcome.Detail)}
        Write-Log -Message ($parts -join ' | ') -Level 'INFO' -LiveMessage ($liveParts -join ' | ')
    }
    $outcomeCounts=@{}
    foreach($state in @('APPLIED','FALLBACK','UNVERIFIED','SKIPPED','FAILED','PENDING')){
        $outcomeCounts[$state]=@($outcomes | Where-Object {$_.Status -eq $state}).Count
    }
    Write-Log ($Run+' settings: '+$outcomeCounts.APPLIED+' APPLIED, '+$outcomeCounts.FALLBACK+' FALLBACK, '+$outcomeCounts.UNVERIFIED+' UNVERIFIED, '+$outcomeCounts.SKIPPED+' SKIPPED, '+$outcomeCounts.FAILED+' FAILED, '+$outcomeCounts.PENDING+' PENDING') 'SUMMARY'
}

Write-Log "Launcher starting."

function Find-App {
    param([string[]]$Paths)
    foreach ($path in $Paths) {
        if ($path -and (Test-Path -LiteralPath $path)) {
            return $path
        }
    }
    return $null
}

function Launch-App {
    param([string[]]$Paths,[string]$Name)
    $path = Find-App -Paths $Paths
    if ($path) {
        try {
            Start-Process -FilePath $path
        } catch {
            Write-Log "Could not launch $Name`: $($_.Exception.Message)" "ERROR"
            [System.Windows.Forms.MessageBox]::Show(
                "Could not launch $Name.`n$($_.Exception.Message)",
                "Cafe Launcher"
            )
        }
    } else {
        Write-Log "$Name was not found on this PC." "WARN"
        [System.Windows.Forms.MessageBox]::Show(
            "$Name was not found on this PC.",
            "Cafe Launcher"
        )
    }
}

function Get-ChromePath {
    return Find-App -Paths @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
    )
}

function Open-FaceitMatchmaking {
    $chrome = Get-ChromePath
    if ($chrome) {
        Start-Process -FilePath $chrome -ArgumentList "https://www.faceit.com/en/matchmaking"
    } else {
        Start-Process "https://www.faceit.com/en/matchmaking"
    }
}

function Open-Spotify {
    $chrome = Get-ChromePath
    if ($chrome) {
        Start-Process -FilePath $chrome -ArgumentList "https://open.spotify.com/"
    } else {
        Start-Process "https://open.spotify.com/"
    }
}

function Assert-LaunchWebsiteUrl {
    param([string]$Url)
    $value=([string]$Url).Trim()
    if($value.Length -gt 2048 -or [string]::IsNullOrWhiteSpace($value) -or $value -match '[\x00-\x1f\x7f]'){throw 'Website must be a valid web URL (max 2048 characters).'}
    $uri=$null
    if(-not [Uri]::TryCreate($value,[UriKind]::Absolute,[ref]$uri) -or $uri.Scheme -notin @('http','https') -or [string]::IsNullOrWhiteSpace($uri.Host) -or -not [string]::IsNullOrEmpty($uri.UserInfo)){throw 'Enter an absolute http:// or https:// URL without login credentials.'}
    return $uri.AbsoluteUri
}

function Get-ProfileLaunchWebsite {
    param([string]$ProfileName)
    $profile=$script:GamingProfiles[$ProfileName]
    if(-not $profile){return 'https://metastack.gg/'}
    try{return Assert-LaunchWebsiteUrl ([string]$profile.LaunchWebsiteUrl)}
    catch{Write-Log "Invalid saved website for $ProfileName; using Metastack." 'WARN';return 'https://metastack.gg/'}
}

function Open-ProfileWebsite {
    param([string]$Url)
    $safeUrl=Assert-LaunchWebsiteUrl $Url
    $chrome=Get-ChromePath
    if($chrome){Start-Process -FilePath $chrome -ArgumentList $safeUrl}
    else{Start-Process $safeUrl}
}

function Open-Metastack {
    $chrome = Get-ChromePath
    if ($chrome) {
        Start-Process -FilePath $chrome -ArgumentList "https://metastack.gg/"
    } else {
        Start-Process "https://metastack.gg/"
    }
}

function Open-MousePointerOptions {
    Start-Process -FilePath "$env:windir\System32\control.exe" -ArgumentList "main.cpl,,2"
}

if (-not ("FabMouseNative" -as [type])) {
    Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class FabMouseNative {
    [DllImport("user32.dll", SetLastError=true)]
    public static extern bool SystemParametersInfo(
        uint action, uint uiParam, IntPtr pvParam, uint flags);
}
"@
}

function Apply-ProfileMouse {
    param(
        [string]$ProfileName = 'FabMode',
        [ValidateRange(1,20)][int]$PointerSpeed = 10,
        [bool]$DisableAcceleration = $true,
        [switch]$SkipPointerOptions,
        [switch]$WebAction
    )
    $mousePath = "HKCU:\Control Panel\Mouse"
    if ($DisableAcceleration) {
        $accelSetting = '0'; $threshold1 = 0; $threshold2 = 0; $acceleration = 0
    } else {
        $accelSetting = '1'; $threshold1 = 6; $threshold2 = 10; $acceleration = 1
    }
    $accelDescription = if ($DisableAcceleration) { 'disabled' } else { 'enabled' }
    Write-Log "$ProfileName mouse settings started."

    try {
        $currentMouse=Get-ItemProperty -Path $mousePath -ErrorAction Stop
        $pointerRegistryMatches=[string]$currentMouse.MouseSensitivity -eq [string]$PointerSpeed
        $accelerationRegistryMatches=[string]$currentMouse.MouseSpeed -eq $accelSetting -and
            [string]$currentMouse.MouseThreshold1 -eq [string]$threshold1 -and
            [string]$currentMouse.MouseThreshold2 -eq [string]$threshold2
        $liveSpeedReadOk=$false
        $liveSpeed=-1
        $liveSpeedPtr=[Runtime.InteropServices.Marshal]::AllocHGlobal(4)
        try {
            [Runtime.InteropServices.Marshal]::WriteInt32($liveSpeedPtr,0)
            $liveSpeedReadOk=[FabMouseNative]::SystemParametersInfo(0x0070,0,$liveSpeedPtr,0)
            if($liveSpeedReadOk){$liveSpeed=[Runtime.InteropServices.Marshal]::ReadInt32($liveSpeedPtr)}
        } finally {[Runtime.InteropServices.Marshal]::FreeHGlobal($liveSpeedPtr)}
        $liveMouseReadOk=$false
        $liveMouse=@(-1,-1,-1)
        $liveMousePtr=[Runtime.InteropServices.Marshal]::AllocHGlobal(12)
        try {
            [Runtime.InteropServices.Marshal]::WriteInt32($liveMousePtr,0,0)
            [Runtime.InteropServices.Marshal]::WriteInt32($liveMousePtr,4,0)
            [Runtime.InteropServices.Marshal]::WriteInt32($liveMousePtr,8,0)
            $liveMouseReadOk=[FabMouseNative]::SystemParametersInfo(0x0003,0,$liveMousePtr,0)
            if($liveMouseReadOk){$liveMouse=@(
                [Runtime.InteropServices.Marshal]::ReadInt32($liveMousePtr,0),
                [Runtime.InteropServices.Marshal]::ReadInt32($liveMousePtr,4),
                [Runtime.InteropServices.Marshal]::ReadInt32($liveMousePtr,8))}
        } finally {[Runtime.InteropServices.Marshal]::FreeHGlobal($liveMousePtr)}
        $liveSpeedMatches=$liveSpeedReadOk -and $liveSpeed -eq $PointerSpeed
        $liveAccelerationMatches=$liveMouseReadOk -and $liveMouse[0] -eq $threshold1 -and
            $liveMouse[1] -eq $threshold2 -and $liveMouse[2] -eq $acceleration
        $pointerAlreadyMatched=$pointerRegistryMatches -and $liveSpeedMatches
        $accelerationAlreadyMatched=$accelerationRegistryMatches -and $liveAccelerationMatches
        if($pointerAlreadyMatched){Write-Log "Windows pointer speed already matched $PointerSpeed in registry and live session; no write was needed."}
        if($accelerationAlreadyMatched){Write-Log "Windows mouse acceleration already matched $accelDescription in registry and live session; no write was needed."}
        if($pointerAlreadyMatched -and $accelerationAlreadyMatched){
            $runName=if($script:ActiveRunName){$script:ActiveRunName}else{$ProfileName}
            $accelActual=if($DisableAcceleration){'disabled'}else{'enabled'}
            Set-RunOutcome -Run $runName -Setting 'Windows pointer speed' -Requested ([string]$PointerSpeed) `
                -Target 'Current Windows user/session' -Status APPLIED -Actual ([string]$liveSpeed) `
                -Detail 'Already matched in the registry and live Windows API; no write was needed.'
            Set-RunOutcome -Run $runName -Setting 'Windows mouse acceleration' -Requested $accelDescription `
                -Target 'Current Windows user/session' -Status APPLIED -Actual $accelActual `
                -Detail 'Already matched in the registry and live Windows API; no write was needed.'
            Write-Log "Windows mouse settings already matched speed $PointerSpeed and acceleration $accelDescription; no registry, session, or broadcast writes were sent."
            if(-not $SkipPointerOptions){Open-MousePointerOptions}
            return
        }
        if(-not $liveSpeedReadOk -or -not $liveMouseReadOk){
            Write-Log 'Could not read all active Windows mouse values for the no-change check; continuing with the normal verified apply.'
        }

        if(-not $pointerRegistryMatches){Set-ItemProperty -Path $mousePath -Name MouseSensitivity -Value ([string]$PointerSpeed) -ErrorAction Stop}
        if(-not $accelerationRegistryMatches){
            Set-ItemProperty -Path $mousePath -Name MouseSpeed -Value $accelSetting -ErrorAction Stop
            Set-ItemProperty -Path $mousePath -Name MouseThreshold1 -Value ([string]$threshold1) -ErrorAction Stop
            Set-ItemProperty -Path $mousePath -Name MouseThreshold2 -Value ([string]$threshold2) -ErrorAction Stop
        }
        if(-not $pointerRegistryMatches -or -not $accelerationRegistryMatches){Write-Log "Only mismatched mouse registry values were written (speed $PointerSpeed; acceleration $accelDescription)."}

        $accelOk=$liveAccelerationMatches
        if($liveAccelerationMatches){
            Write-Log "SPI_SETMOUSE skipped; active acceleration already matched $accelDescription."
        }else{
            $mouseData = [Runtime.InteropServices.Marshal]::AllocHGlobal(12)
            try {
                [Runtime.InteropServices.Marshal]::WriteInt32($mouseData, 0, $threshold1)
                [Runtime.InteropServices.Marshal]::WriteInt32($mouseData, 4, $threshold2)
                [Runtime.InteropServices.Marshal]::WriteInt32($mouseData, 8, $acceleration)
                $accelOk = [FabMouseNative]::SystemParametersInfo(
                    0x0004, 0, $mouseData, 0x03
                )
                if ($accelOk) {
                    Write-Log "Windows accepted SPI_SETMOUSE: acceleration $accelDescription."
                } else {
                    $accelError = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
                    Write-Log "SPI_SETMOUSE failed; Win32 error=$accelError. Registry acceleration values remain saved." "WARN"
                }
            } finally {
                [Runtime.InteropServices.Marshal]::FreeHGlobal($mouseData)
            }
        }

        $apiOk=$liveSpeedMatches
        if($liveSpeedMatches){
            Write-Log "SPI_SETMOUSESPEED skipped; active speed already matched $PointerSpeed."
        }else{
            $apiOk = [FabMouseNative]::SystemParametersInfo(
                0x0071, 0, [IntPtr]$PointerSpeed, 0x03
            )
            if ($apiOk) {
                Write-Log "Windows accepted SPI_SETMOUSESPEED speed $PointerSpeed."
            } else {
                $apiError = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
                Write-Log "SPI_SETMOUSESPEED failed; Win32 error=$apiError. Registry values are saved, but active speed may not have changed." "ERROR"
            }
        }

        $readSpeedPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal(4)
        $speedReadOk = $false
        $actualSpeed = -1
        try {
            [Runtime.InteropServices.Marshal]::WriteInt32($readSpeedPtr, 0)
            $speedReadOk = [FabMouseNative]::SystemParametersInfo(
                0x0070, 0, $readSpeedPtr, 0
            )
            if ($speedReadOk) {
                $actualSpeed = [Runtime.InteropServices.Marshal]::ReadInt32($readSpeedPtr)
                Write-Log "Windows live pointer-speed read-back: $actualSpeed (requested $PointerSpeed)."
            } else {
                $readError = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
                Write-Log "SPI_GETMOUSESPEED read-back failed; Win32 error=$readError." "WARN"
            }
        } finally {
            [Runtime.InteropServices.Marshal]::FreeHGlobal($readSpeedPtr)
        }

        $apiVerified = $apiOk -and $speedReadOk -and ($actualSpeed -eq $PointerSpeed)
        if ($apiOk -and $speedReadOk -and ($actualSpeed -ne $PointerSpeed)) {
            Write-Log "Windows accepted the set call but reports live speed $actualSpeed instead of $PointerSpeed." "ERROR"
        }
        try {
            if (-not ("FabMouseNotify" -as [type])) {
                Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class FabMouseNotify {
    [DllImport("user32.dll", SetLastError=true)]
    public static extern IntPtr SendMessageTimeout(
        IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam,
        uint fuFlags, uint uTimeout, out IntPtr result);
}
"@
            }
            $result = [IntPtr]::Zero
            $notify = [FabMouseNotify]::SendMessageTimeout(
                [IntPtr]0xffff, 0x001A, [IntPtr]::Zero,
                [IntPtr]::Zero, 2, 1000, [ref]$result
            )
            if ($notify -eq [IntPtr]::Zero) {
                Write-Log "Windows settings-change notification did not confirm delivery; registry values remain written." "WARN"
            } else {
                Write-Log "Windows settings-change notification sent."
            }
        } catch {
            Write-Log "Could not broadcast settings-change notification: $($_.Exception.Message)" "WARN"
        }

        $current = Get-ItemProperty -Path $mousePath -ErrorAction Stop
        if ($current.MouseSensitivity -ne [string]$PointerSpeed -or
            $current.MouseSpeed -ne $accelSetting -or
            $current.MouseThreshold1 -ne [string]$threshold1 -or
            $current.MouseThreshold2 -ne [string]$threshold2) {
            throw "Registry verification failed. Current values: sensitivity=$($current.MouseSensitivity), speed=$($current.MouseSpeed), threshold1=$($current.MouseThreshold1), threshold2=$($current.MouseThreshold2)."
        }
        $runName=if($script:ActiveRunName){$script:ActiveRunName}else{$ProfileName}
        Set-RunOutcome -Run $runName -Setting 'Windows pointer speed' -Requested ([string]$PointerSpeed) `
            -Target 'Current Windows user/session' -Status $(if($apiVerified){'APPLIED'}else{'FALLBACK'}) `
            -Actual $(if($speedReadOk){[string]$actualSpeed}else{'unknown'}) `
            -Detail $(if($apiVerified){'Live API read-back matched.'}else{'Registry values were verified; live pointer speed was not confirmed.'})
        Set-RunOutcome -Run $runName -Setting 'Windows mouse acceleration' -Requested $accelDescription `
            -Target 'Current Windows user/session' -Status $(if($accelOk){'APPLIED'}else{'FALLBACK'}) `
            -Actual $(if($accelOk){$accelDescription}else{'registry values saved; active value unconfirmed'}) `
            -Detail $(if($accelOk){'Windows accepted the active-session setting.'}else{'Registry values were verified, but the active-session API failed.'})

        Write-Log "$ProfileName registry verification passed." "INFO"
        if ($apiVerified) {
            Write-Log "$ProfileName applied and verified live pointer speed $PointerSpeed." "INFO"
            if (-not $SkipPointerOptions) { Open-MousePointerOptions }
        } else {
            if(-not $WebAction){[System.Windows.Forms.MessageBox]::Show(
                "$ProfileName saved the registry values, but live pointer speed $PointerSpeed could not be confirmed. Check LIVE LOGS for SPI_SETMOUSESPEED and SPI_GETMOUSESPEED results.",
                "$ProfileName - Apply Warning",
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            ) | Out-Null}
        }
    } catch {
        Write-Log "$ProfileName mouse settings failed: $($_.Exception.Message)" "ERROR"
        if($WebAction){throw}
        [System.Windows.Forms.MessageBox]::Show(
            "$ProfileName mouse settings error:`n$($_.Exception.Message)`n`nSee LIVE LOGS for details.",
            "$ProfileName",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
}

function Apply-FabMode {
    param([switch]$SkipPointerOptions)
    Apply-ProfileMouse -ProfileName 'FabMode' -PointerSpeed 10 -DisableAcceleration $true -SkipPointerOptions:$SkipPointerOptions
}

function Test-CafeHomeCS2Session {
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    foreach($process in @(Get-Process -Name cs2 -ErrorAction SilentlyContinue)){
        try{if(-not $process.HasExited -and $process.SessionId -eq $session){return $true}}catch{}
    }
    return $false
}

function Open-NvidiaControlPanel {
    param([switch]$ReturnStatus,[switch]$HomeRemoteGamingGuard)
    Write-Log "Opening NVIDIA Control Panel (open-only; it does not itself apply requested options)."
    $paths = @(
        "$env:ProgramFiles\NVIDIA Corporation\Control Panel Client\nvcplui.exe",
        "${env:ProgramFiles(x86)}\NVIDIA Corporation\Control Panel Client\nvcplui.exe",
        "$env:windir\System32\nvcplui.exe"
    )

    foreach ($path in $paths) {
        if (Test-Path -LiteralPath $path) {
            try {
                if($HomeRemoteGamingGuard -and (Test-CafeHomeCS2Session)){return 'blocked_cs2'}
                Start-Process -FilePath $path -ErrorAction Stop
                if($ReturnStatus){return $true}
                return
            } catch {}
        }
    }

    try {
        $app = Get-StartApps -ErrorAction Stop |
            Where-Object { $_.Name -match "NVIDIA Control Panel" } |
            Select-Object -First 1

        if ($app -and $app.AppID) {
            if($HomeRemoteGamingGuard -and (Test-CafeHomeCS2Session)){return 'blocked_cs2'}
            Start-Process -FilePath "explorer.exe" `
                -ArgumentList "shell:AppsFolder\$($app.AppID)" `
                -ErrorAction Stop
            if($ReturnStatus){return $true}
            return
        }
    } catch {}

    if($ReturnStatus){return $false}

    Write-Log "NVIDIA Control Panel executable/app not found; opening Store listing." "WARN"
    Start-Process "ms-windows-store://pdp/?ProductId=9NF8H0H7WMLT"
}


$script:NativeHelperInitializationTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Display and NVIDIA helper initialization' -Group Startup
try {
    if (-not ("FabDisplayNative" -as [type])) {
        Add-Type -ErrorAction Stop @"
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;

public static class FabDisplayNative {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)] public byte[] dmUnion;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
        public int dmICMMethod;
        public int dmICMIntent;
        public int dmMediaType;
        public int dmDitherType;
        public int dmReserved1;
        public int dmReserved2;
        public int dmPanningWidth;
        public int dmPanningHeight;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "EnumDisplaySettingsW")]
    public static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "ChangeDisplaySettingsExW")]
    public static extern int ChangeDisplaySettingsEx(string deviceName, ref DEVMODE devMode,
        IntPtr hwnd, uint flags, IntPtr lParam);

    private static DEVMODE NewMode() {
        DEVMODE dm = new DEVMODE();
        dm.dmDeviceName = "";
        dm.dmFormName = "";
        dm.dmUnion = new byte[16];
        dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        return dm;
    }

    private static string ResultName(int code) {
        switch (code) {
            case 0: return "DISP_CHANGE_SUCCESSFUL";
            case 1: return "DISP_CHANGE_RESTART";
            case -1: return "DISP_CHANGE_FAILED";
            case -2: return "DISP_CHANGE_BADMODE";
            case -3: return "DISP_CHANGE_NOTUPDATED";
            case -4: return "DISP_CHANGE_BADFLAGS";
            case -5: return "DISP_CHANGE_BADPARAM";
            case -6: return "DISP_CHANGE_BADDUALVIEW";
            default: return "code " + code;
        }
    }

    // Read-only validation; does not change Windows display settings.
    public static bool IsAdvertisedMode(int w, int h, int hz) {
        const string device = @"\\.\DISPLAY1";
        if(w < 640 || h < 480 || hz < 0) return false;
        DEVMODE current=NewMode();
        if(EnumDisplaySettings(device,-1,ref current) &&
           current.dmBitsPerPel >= 24 && (current.dmDisplayFlags & 2) == 0 &&
           current.dmPelsWidth == w && current.dmPelsHeight == h &&
           (hz == 0 || current.dmDisplayFrequency == hz)) return true;
        for(int i=0;i<4096;i++){
            DEVMODE dm=NewMode();
            if(!EnumDisplaySettings(device,i,ref dm)) break;
            if(dm.dmBitsPerPel < 24 || (dm.dmDisplayFlags & 2) != 0) continue;
            if(dm.dmPelsWidth == w && dm.dmPelsHeight == h &&
               (hz == 0 || dm.dmDisplayFrequency == hz)) return true;
        }
        return false;
    }

    // List of driver-advertised modes for the main Windows display (DISPLAY1).
    public static string GetDisplayModesReport() {
        const string device = @"\\.\DISPLAY1";
        DEVMODE current = NewMode();
        bool hasCurrent = EnumDisplaySettings(device, -1, ref current);
        string active = hasCurrent
            ? current.dmPelsWidth + "x" + current.dmPelsHeight + " @" + current.dmDisplayFrequency + "Hz"
            : "unknown";
        SortedSet<int> requested1080 = new SortedSet<int>();
        SortedSet<int> atCurrent = new SortedSet<int>();
        int count = 0;
        for (int i=0; i<4096; i++) {
            DEVMODE dm = NewMode();
            if (!EnumDisplaySettings(device, i, ref dm)) break;
            if (dm.dmBitsPerPel < 24 || dm.dmDisplayFrequency < 24 ||
                (dm.dmDisplayFlags & 2) != 0) continue;
            count++;
            if (dm.dmPelsWidth == 1920 && dm.dmPelsHeight == 1080)
                requested1080.Add(dm.dmDisplayFrequency);
            if (dm.dmPelsWidth == current.dmPelsWidth && dm.dmPelsHeight == current.dmPelsHeight)
                atCurrent.Add(dm.dmDisplayFrequency);
        }
        if (hasCurrent && current.dmDisplayFrequency >= 24 && current.dmBitsPerPel >= 24 &&
            (current.dmDisplayFlags & 2) == 0) {
            if (current.dmPelsWidth == 1920 && current.dmPelsHeight == 1080)
                requested1080.Add(current.dmDisplayFrequency);
            atCurrent.Add(current.dmDisplayFrequency);
        }
        return device + ": active " + active + "; 1080p Hz (available modes + active): " +
            (requested1080.Count > 0 ? String.Join(", ", requested1080) : "not advertised") +
            "; current-resolution Hz (available modes + active): " +
            (atCurrent.Count > 0 ? String.Join(", ", atCurrent) : "not advertised") +
            "; modes checked=" + count + ".";
    }

    // Selects the maximum rate for one resolution from parallel mode arrays.
    public static int GetHighestRefreshAtResolution(int width, int height, int[] widths, int[] heights, int[] rates) {
        if (widths == null || heights == null || rates == null) return 0;
        int count = Math.Min(widths.Length, Math.Min(heights.Length, rates.Length));
        int highest = 0;
        for (int i=0; i<count; i++)
            if (widths[i] == width && heights[i] == height && rates[i] >= 24 && rates[i] > highest)
                highest = rates[i];
        return highest;
    }

    // Read-only: choose the highest progressive rate the active display advertises at a game resolution.
    public static int GetHighestRefreshForResolution(int width, int height) {
        const string device = @"\\.\DISPLAY1";
        if (width < 640 || height < 480) return 0;
        List<int> widths = new List<int>();
        List<int> heights = new List<int>();
        List<int> rates = new List<int>();
        DEVMODE current = NewMode();
        if (EnumDisplaySettings(device, -1, ref current) && current.dmBitsPerPel >= 24 &&
            current.dmDisplayFrequency >= 24 && current.dmDisplayFrequency <= 600 &&
            (current.dmDisplayFlags & 2) == 0) {
            widths.Add(current.dmPelsWidth); heights.Add(current.dmPelsHeight); rates.Add(current.dmDisplayFrequency);
        }
        for (int i=0; i<4096; i++) {
            DEVMODE dm = NewMode();
            if (!EnumDisplaySettings(device, i, ref dm)) break;
            if (dm.dmBitsPerPel < 24 || dm.dmDisplayFrequency < 24 || dm.dmDisplayFrequency > 600 ||
                (dm.dmDisplayFlags & 2) != 0) continue;
            widths.Add(dm.dmPelsWidth); heights.Add(dm.dmPelsHeight); rates.Add(dm.dmDisplayFrequency);
        }
        return GetHighestRefreshAtResolution(width, height, widths.ToArray(), heights.ToArray(), rates.ToArray());
    }

    public static bool TrySetDisplayMode(int desiredWidth, int desiredHeight, int desiredHz, out string report) {
        const string device = @"\\.\DISPLAY1";
        DEVMODE current = NewMode();
        if (!EnumDisplaySettings(device, -1, ref current)) {
            report = "Cannot read current DISPLAY1 mode; no changes made.";
            return false;
        }
        List<DEVMODE> modes = new List<DEVMODE>();
        List<int> widths = new List<int>();
        List<int> heights = new List<int>();
        List<int> rates = new List<int>();
        if (current.dmBitsPerPel >= 24 && current.dmDisplayFrequency >= 24 &&
            (current.dmDisplayFlags & 2) == 0) {
            modes.Add(current); widths.Add(current.dmPelsWidth); heights.Add(current.dmPelsHeight); rates.Add(current.dmDisplayFrequency);
        }
        int count = 0;
        for (int i=0; i<4096; i++) {
            DEVMODE dm = NewMode();
            if (!EnumDisplaySettings(device, i, ref dm)) break;
            count++;
            if (dm.dmBitsPerPel < 24 || dm.dmDisplayFrequency < 24 ||
                (dm.dmDisplayFlags & 2) != 0) continue;
            modes.Add(dm); widths.Add(dm.dmPelsWidth); heights.Add(dm.dmPelsHeight); rates.Add(dm.dmDisplayFrequency);
        }
        int highest = GetHighestRefreshAtResolution(desiredWidth, desiredHeight, widths.ToArray(), heights.ToArray(), rates.ToArray());
        int selectedWidth = desiredWidth, selectedHeight = desiredHeight;
        bool preferredResolution = highest >= 24;
        if (!preferredResolution) {
            selectedWidth = current.dmPelsWidth; selectedHeight = current.dmPelsHeight;
            highest = GetHighestRefreshAtResolution(selectedWidth, selectedHeight, widths.ToArray(), heights.ToArray(), rates.ToArray());
        }
        if (highest < 24) {
            report = device + " no suitable display mode advertised after checking " + count +
                " modes. Keeping " + current.dmPelsWidth + "x" + current.dmPelsHeight +
                " @" + current.dmDisplayFrequency + "Hz.";
            return false;
        }
        DEVMODE candidate = NewMode();
        bool candidateFound = false;
        foreach (DEVMODE dm in modes) {
            if (dm.dmPelsWidth != selectedWidth || dm.dmPelsHeight != selectedHeight || dm.dmDisplayFrequency != highest) continue;
            if (!candidateFound || dm.dmBitsPerPel > candidate.dmBitsPerPel) { candidate = dm; candidateFound = true; }
        }
        if (!candidateFound) {
            report = device + " could not resolve the selected " + selectedWidth + "x" + selectedHeight + " @" + highest + "Hz mode.";
            return false;
        }
        string choice = candidate.dmPelsWidth + "x" + candidate.dmPelsHeight +
            " @" + candidate.dmDisplayFrequency + "Hz";
        string requested = desiredWidth + "x" + desiredHeight + " (profile refresh " + desiredHz + "Hz)";
        string reason = preferredResolution
            ? "highest advertised refresh at preferred resolution"
            : "preferred resolution unavailable; highest advertised refresh at current resolution";

        // Avoid screen flicker and unnecessary registry writes if mode is already correct.
        if (current.dmPelsWidth == candidate.dmPelsWidth &&
            current.dmPelsHeight == candidate.dmPelsHeight &&
            current.dmDisplayFrequency == candidate.dmDisplayFrequency) {
            report = "Already matched: " + device + " uses " + choice + " (requested " + requested +
                "; " + reason + "). No display-mode write was needed.";
            return true;
        }
        candidate.dmFields |= 0x00040000 | 0x00080000 | 0x00100000 | 0x00400000;
        int test = ChangeDisplaySettingsEx(device, ref candidate, IntPtr.Zero, 0x00000002, IntPtr.Zero);
        if (test != 0) {
            report = "Windows rejected candidate " + choice + " during test: " + ResultName(test) + ". Original mode kept.";
            return false;
        }
        int apply = ChangeDisplaySettingsEx(device, ref candidate, IntPtr.Zero, 0x00000001, IntPtr.Zero);
        if (apply != 0) {
            report = "Windows rejected candidate " + choice + " during apply: " + ResultName(apply) + ".";
            return false;
        }
        DEVMODE after = NewMode();
        if (EnumDisplaySettings(device, -1, ref after)) {
            bool verified = after.dmPelsWidth == candidate.dmPelsWidth &&
                after.dmPelsHeight == candidate.dmPelsHeight &&
                after.dmDisplayFrequency == candidate.dmDisplayFrequency;
            report = device + " " + (verified ? "set and verified " : "read-back mismatch after requesting ") +
                choice + "; requested " + requested + "; " + reason + ".";
            return verified;
        }
        report = "Windows accepted " + choice + " but current mode could not be verified.";
        return false;
    }

    public static bool TrySetDisplay1To1080p360(out string report) {
        return TrySetDisplayMode(1920, 1080, 360, out report);
    }
}
"@
        Write-Log "Display-mode helper loaded."
    }
} catch {
    Write-Log "Display-mode helper could not compile/load: $($_.Exception.Message)" "ERROR"
}

try {
    if (-not ("FabDisplayColorNative" -as [type])) {
        Add-Type -ErrorAction Stop @"
using System;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

public static class FabDisplayColorNative {
    [UnmanagedFunctionPointer(CallingConvention.Winapi, CharSet = CharSet.Ansi)]
    private delegate uint DtcfgEx([In, Out, MarshalAs(UnmanagedType.LPStr)] StringBuilder command);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr LoadLibrary(string fileName);
    [DllImport("kernel32.dll", CharSet = CharSet.Ansi, SetLastError = true)]
    private static extern IntPtr GetProcAddress(IntPtr module, string procedureName);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool FreeLibrary(IntPtr module);
    [DllImport("gdi32.dll", EntryPoint = "CreateDCW", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateDC(string driver, string device, string output, IntPtr initData);
    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern bool DeleteDC(IntPtr hdc);
    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern bool SetDeviceGammaRamp(IntPtr hdc, [In] ushort[] ramp);
    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern bool GetDeviceGammaRamp(IntPtr hdc, [Out] ushort[] ramp);

    private static bool TryReadDtcfgValue(DtcfgEx dtcfg, string command, out double value, out string actual) {
        StringBuilder buffer = new StringBuilder(command, 256);
        uint status = dtcfg(buffer);
        string result = buffer.ToString().Trim();
        value = 0.0;
        actual = result;
        if (status != 0) {
            actual = result + " (dtcfgex status " + status.ToString(CultureInfo.InvariantCulture) + ")";
            return false;
        }
        if (String.Equals(result, command, StringComparison.OrdinalIgnoreCase)) return false;
        MatchCollection matches = Regex.Matches(result, @"[-+]?(?:\d+(?:\.\d*)?|\.\d+)");
        if (matches.Count == 0) return false;
        if (!Double.TryParse(matches[matches.Count - 1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out value)) return false;
        actual = value.ToString("0.###", CultureInfo.InvariantCulture);
        return true;
    }

    private static bool TryDtcfgSet(DtcfgEx dtcfg, string command, out string detail) {
        StringBuilder buffer = new StringBuilder(command, 256);
        uint status = dtcfg(buffer);
        if (status == 0) {
            detail = command;
            return true;
        }
        detail = command + " (dtcfgex status " + status.ToString(CultureInfo.InvariantCulture) + ")";
        return false;
    }

    private static bool TrySetNvidiaControlPanelNeutralValues(out string report) {
        IntPtr module = IntPtr.Zero;
        try {
            module = LoadLibrary("nvcpl.dll");
            if (module == IntPtr.Zero) throw new InvalidOperationException("NVIDIA Control Panel API library nvcpl.dll is unavailable.");
            IntPtr entry = GetProcAddress(module, "dtcfgex");
            if (entry == IntPtr.Zero) throw new InvalidOperationException("This NVIDIA driver does not export the legacy dtcfgex Control Panel API.");
            DtcfgEx dtcfg = (DtcfgEx)Marshal.GetDelegateForFunctionPointer(entry, typeof(DtcfgEx));

            // NVIDIA's legacy dtcfg API uses Windows display index 0 for the current primary display.
            // Read all existing values first: if this legacy driver cannot report them, don't risk
            // changing values that cannot be restored. The getter spellings follow NVIDIA's API manual.
            double oldBrightness, oldContrast, oldGamma;
            string brightness, contrast, gamma;
            bool brightnessReadable = TryReadDtcfgValue(dtcfg, "get_normalize_brightnessvalue 0 all", out oldBrightness, out brightness);
            bool contrastReadable = TryReadDtcfgValue(dtcfg, "get_normalize_contrastvalue 0 all", out oldContrast, out contrast);
            bool gammaReadable = TryReadDtcfgValue(dtcfg, "getgammavalue 0 all", out oldGamma, out gamma);
            if (!brightnessReadable || !contrastReadable || !gammaReadable)
                throw new InvalidOperationException("Legacy NVIDIA dtcfgex could not read the current slider values (brightness=" + brightness + ", contrast=" + contrast + ", gamma=" + gamma + "); no slider changes were attempted.");

            string setDetail;
            bool setOk = TryDtcfgSet(dtcfg, "set_normalize_brightness 0 all 0.5", out setDetail)
                && TryDtcfgSet(dtcfg, "set_normalize_contrast 0 all 0.5", out setDetail)
                && TryDtcfgSet(dtcfg, "setgamma 0 all 1.0", out setDetail);
            if (!setOk) {
                string ignored;
                TryDtcfgSet(dtcfg, "set_normalize_brightness 0 all " + oldBrightness.ToString("0.###", CultureInfo.InvariantCulture), out ignored);
                TryDtcfgSet(dtcfg, "set_normalize_contrast 0 all " + oldContrast.ToString("0.###", CultureInfo.InvariantCulture), out ignored);
                TryDtcfgSet(dtcfg, "setgamma 0 all " + oldGamma.ToString("0.###", CultureInfo.InvariantCulture), out ignored);
                throw new InvalidOperationException("Legacy NVIDIA dtcfgex rejected a neutral slider command (" + setDetail + "); previous values were restored where supported.");
            }

            double actualBrightness, actualContrast, actualGamma;
            bool brightnessOk = TryReadDtcfgValue(dtcfg, "get_normalize_brightnessvalue 0 all", out actualBrightness, out brightness) && Math.Abs(actualBrightness - 0.5) <= 0.01;
            bool contrastOk = TryReadDtcfgValue(dtcfg, "get_normalize_contrastvalue 0 all", out actualContrast, out contrast) && Math.Abs(actualContrast - 0.5) <= 0.01;
            bool gammaOk = TryReadDtcfgValue(dtcfg, "getgammavalue 0 all", out actualGamma, out gamma) && Math.Abs(actualGamma - 1.0) <= 0.01;
            if (!brightnessOk || !contrastOk || !gammaOk) {
                string ignored;
                TryDtcfgSet(dtcfg, "set_normalize_brightness 0 all " + oldBrightness.ToString("0.###", CultureInfo.InvariantCulture), out ignored);
                TryDtcfgSet(dtcfg, "set_normalize_contrast 0 all " + oldContrast.ToString("0.###", CultureInfo.InvariantCulture), out ignored);
                TryDtcfgSet(dtcfg, "setgamma 0 all " + oldGamma.ToString("0.###", CultureInfo.InvariantCulture), out ignored);
                throw new InvalidOperationException("NVIDIA Control Panel read-back did not match brightness 50%, contrast 50%, gamma 1.00 (read: brightness=" + brightness + ", contrast=" + contrast + ", gamma=" + gamma + "); previous values were restored where supported.");
            }
            report = "NVIDIA Control Panel API set and verified brightness 50%, contrast 50%, and gamma 1.00 on the primary display.";
            return true;
        } catch (Exception ex) {
            report = ex.Message;
            return false;
        } finally {
            if (module != IntPtr.Zero) FreeLibrary(module);
        }
    }

    public static bool TrySetDisplay1NeutralColorSettings(out string report) {
        string nvidiaReport;
        if (TrySetNvidiaControlPanelNeutralValues(out nvidiaReport)) {
            report = nvidiaReport;
            return true;
        }
        IntPtr hdc = IntPtr.Zero;
        try {
            hdc = CreateDC("DISPLAY", "\\\\.\\DISPLAY1", null, IntPtr.Zero);
            if (hdc == IntPtr.Zero)
                throw new InvalidOperationException("Could not open DISPLAY1 (Win32 error " + Marshal.GetLastWin32Error() + ").");
            ushort[] ramp = new ushort[768];
            for (int i = 0; i < 256; i++) {
                ushort value = (ushort)(i * 257);
                ramp[i] = value;
                ramp[256 + i] = value;
                ramp[512 + i] = value;
            }
            if (!SetDeviceGammaRamp(hdc, ramp))
                throw new InvalidOperationException("The display driver rejected the neutral gamma ramp (Win32 error " + Marshal.GetLastWin32Error() + ").");
            ushort[] verify = new ushort[768];
            if (!GetDeviceGammaRamp(hdc, verify))
                throw new InvalidOperationException("The display driver accepted the gamma ramp but read-back failed (Win32 error " + Marshal.GetLastWin32Error() + ").");
            for (int i = 0; i < ramp.Length; i++) {
                if (verify[i] != ramp[i]) {
                    throw new InvalidOperationException("Gamma-ramp read-back did not match the neutral desktop color ramp.");
                }
            }
            report = "NVIDIA Control Panel API unavailable or did not verify (" + nvidiaReport + "). DISPLAY1 linear Windows gamma ramp set and read back successfully as the neutral equivalent of brightness 50%, contrast 50%, and gamma 1.00; Control Panel slider values are not verified.";
            return true;
        } catch (Exception ex) {
            report = ex.Message;
            return false;
        } finally {
            if (hdc != IntPtr.Zero) DeleteDC(hdc);
        }
    }
}
"@
        Write-Log "Windows display color helper loaded."
    }
} catch {
    Write-Log "Windows display color helper could not compile/load: $($_.Exception.Message)" "ERROR"
}

try {
    if (-not ("FabNvApi" -as [type])) {
        Add-Type -ErrorAction Stop @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class FabNvApi {
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr NvApiQueryInterface(uint id);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiInitialize();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiUnload();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiEnumDisplayHandle(uint index, out IntPtr handle);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiGetAssociatedDisplayHandle([MarshalAs(UnmanagedType.LPStr)] string displayName, out IntPtr handle);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiGetDvcInfoEx(IntPtr handle, uint outputId, ref DvcInfoEx info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiSetDvcLevelEx(IntPtr handle, uint outputId, ref DvcInfoEx info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiGetDvcInfo(IntPtr handle, uint outputId, ref DvcInfoLegacy info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiSetDvcLevel(IntPtr handle, uint outputId, uint level);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiGetHueInfo(IntPtr handle, uint outputId, ref HueInfo info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiSetHueAngle(IntPtr handle, uint outputId, uint hueAngle);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiGetViewEx(IntPtr handle, ref NvDisplayPathInfo pathInfo, ref uint pathCount, ref uint viewMode);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiSetViewEx(IntPtr handle, ref NvDisplayPathInfo pathInfo, uint viewMode);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDispGetDisplayConfig(ref uint pathCount, IntPtr pathInfo);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDispSetDisplayConfig(uint pathCount, IntPtr pathInfo, uint flags);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDispGetDisplayIdByDisplayName(
        [MarshalAs(UnmanagedType.LPStr)] string displayName, out uint displayId);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDrsCreateSession(out IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDrsDestroySession(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDrsLoadSettings(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDrsSaveSettings(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDrsGetCurrentGlobalProfile(IntPtr session, out IntPtr profile);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDrsGetSetting(IntPtr session, IntPtr profile, uint settingId, IntPtr setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int NvApiDrsSetSetting(IntPtr session, IntPtr profile, IntPtr setting);

    [StructLayout(LayoutKind.Sequential, Pack = 8)]
    private struct NvDisplayConfigPathInfoV2 {
        public uint version;
        public uint sourceId;
        public uint targetInfoCount;
        public IntPtr targetInfo;
        public IntPtr sourceModeInfo;
        public uint adapterFlags;
        public IntPtr osAdapterId;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 8)]
    private struct NvDisplayConfigTargetInfoV2 {
        public uint displayId;
        public IntPtr details;
        public uint targetId;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 8)]
    private struct NvDisplayConfigSourceModeInfoV1 {
        public uint width;
        public uint height;
        public uint colorDepth;
        public int colorFormat;
        public int positionX;
        public int positionY;
        public int spanningOrientation;
        public uint flags;
    }

    // NV_DISPLAYCONFIG_PATH_ADVANCED_TARGET_INFO_V1 is 128 bytes:
    // its 32-byte header is followed by the 96-byte NV_TIMING structure.
    [StructLayout(LayoutKind.Sequential, Pack = 8)]
    private struct NvDisplayConfigAdvancedTargetInfoV1 {
        public uint version;
        public int rotation;
        public int scaling;
        public uint refreshRate1K;
        public uint flags;
        public int connector;
        public int tvFormat;
        public int timingOverride;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 96)]
        public byte[] timing;
    }

    // The extended DVC interface uses the percentage scale shown by NVIDIA
    // Control Panel. Legacy DVC levels are quantized; query their range per driver.
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    private struct DvcInfoEx {
        public uint version;
        public int currentLevel;
        public int minLevel;
        public int maxLevel;
        public int defaultLevel;
    }

    // The legacy DVC structure reports an integer driver range (commonly 0-63).
    // Always query the range; do not assume that every driver uses the same bounds.
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    private struct DvcInfoLegacy {
        public uint version;
        public uint currentLevel;
        public uint minLevel;
        public uint maxLevel;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    private struct HueInfo {
        public uint version;
        public uint currentAngle;
        public uint defaultAngle;
    }

    // NV_DISPLAY_PATH as defined by NVIDIA's NVAPI header. Bitfields are retained
    // in 32-bit containers so the rest of the path layout remains unchanged.
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    private struct NvDisplayPath {
        public uint deviceMask;
        public uint sourceId;
        public uint primaryBits;
        public int connector;
        public uint width;
        public uint height;
        public uint depth;
        public int colorFormat;
        public int rotation;
        public int scaling;
        public uint refreshRate;
        public uint interlacedBits;
        public int tvFormat;
        public uint posx;
        public uint posy;
        public uint trailingBits;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    private struct NvDisplayPathInfo {
        public uint version;
        public uint count;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 4, ArraySubType = UnmanagedType.Struct)]
        public NvDisplayPath[] path;
    }

    private static T Resolve<T>(uint id) where T : class {
        IntPtr p = NvApiQueryInterface(id);
        if (p == IntPtr.Zero) throw new Exception("NVAPI function 0x" + id.ToString("X8") + " is unavailable.");
        return (T)(object)Marshal.GetDelegateForFunctionPointer(p, typeof(T));
    }

    private static IntPtr GetDisplayHandle() {
        NvApiGetAssociatedDisplayHandle getAssociated = Resolve<NvApiGetAssociatedDisplayHandle>(0x35C29134);
        IntPtr handle;
        int status = getAssociated(@"\\.\DISPLAY1", out handle);
        if (status == 0 && handle != IntPtr.Zero) return handle;

        status = getAssociated(@"\\DISPLAY1", out handle);
        if (status == 0 && handle != IntPtr.Zero) return handle;

        NvApiEnumDisplayHandle enumerate = Resolve<NvApiEnumDisplayHandle>(0x9ABDD40D);
        status = enumerate(0, out handle);
        if (status != 0 || handle == IntPtr.Zero)
            throw new Exception("Could not locate an NVIDIA display handle (NVAPI status " + status + ").");
        return handle;
    }

    private static void Initialize(out NvApiUnload unload) {
        NvApiInitialize initialize = Resolve<NvApiInitialize>(0x0150E828);
        unload = Resolve<NvApiUnload>(0xD22BDD7E);
        int status = initialize();
        if (status != 0) throw new Exception("NvAPI_Initialize failed with status " + status + ".");
    }

    public static bool TryCheckNvApiSupport(out string report) {
        NvApiUnload unload = null;
        bool initialized = false;
        string failure = null;
        int unloadStatus = 0;
        try {
            Initialize(out unload);
            initialized = true;
        } catch (Exception ex) {
            failure = ex.Message;
        } finally {
            if (initialized && unload != null) {
                try { unloadStatus = unload(); }
                catch (Exception ex) { failure = "NvAPI_Unload failed: " + ex.Message; }
            }
        }
        if (!initialized) {
            report = "NVAPI initialization failed: " + failure;
            return false;
        }
        if (failure != null || unloadStatus != 0) {
            report = "NVAPI initialized, but cleanup failed" + (failure != null ? ": " + failure : " with status " + unloadStatus) + ".";
            return false;
        }
        report = "NvAPI_Initialize and NvAPI_Unload succeeded.";
        return true;
    }

    public static bool TryCheckDigitalVibranceSupport(out string report) {
        NvApiUnload unload = null;
        bool initialized = false;
        string extendedFailure = "not available";
        try {
            Initialize(out unload);
            initialized = true;
            IntPtr handle = GetDisplayHandle();
            try {
                NvApiGetDvcInfoEx getExtended = Resolve<NvApiGetDvcInfoEx>(0x0E45002D);
                DvcInfoEx extended = new DvcInfoEx();
                extended.version = (uint)(Marshal.SizeOf(typeof(DvcInfoEx)) | 0x10000);
                int rc = getExtended(handle, 0, ref extended);
                if (rc != 0) throw new Exception("extended DVC query status " + rc);
                if (extended.maxLevel <= extended.minLevel) throw new Exception("extended DVC returned an invalid range");
                report = "Extended Digital Vibrance query available (range " + extended.minLevel + "-" + extended.maxLevel + ").";
                return true;
            } catch (Exception ex) {
                extendedFailure = ex.Message;
            }

            NvApiGetDvcInfo getLegacy = Resolve<NvApiGetDvcInfo>(0x4085DE45);
            DvcInfoLegacy legacy = new DvcInfoLegacy();
            legacy.version = (uint)(Marshal.SizeOf(typeof(DvcInfoLegacy)) | 0x10000);
            int legacyStatus = getLegacy(handle, 0, ref legacy);
            if (legacyStatus != 0) throw new Exception("legacy DVC query status " + legacyStatus);
            if (legacy.maxLevel <= legacy.minLevel) throw new Exception("legacy DVC returned an invalid range");
            report = "Extended DVC unavailable (" + extendedFailure + "); legacy Digital Vibrance query available (range " +
                legacy.minLevel + "-" + legacy.maxLevel + ").";
            return true;
        } catch (Exception ex) {
            report = "Digital Vibrance unavailable: extended interface " + extendedFailure + "; legacy interface " + ex.Message + ".";
            return false;
        } finally {
            if (initialized && unload != null) { try { unload(); } catch {} }
        }
    }

    public static bool TryReadDigitalVibrance(out int currentLevel, out int minLevel, out int maxLevel, out string report) {
        NvApiUnload unload = null;
        bool initialized = false;
        currentLevel = -1;
        minLevel = -1;
        maxLevel = -1;
        try {
            Initialize(out unload);
            initialized = true;

            IntPtr handle = GetDisplayHandle();
            NvApiGetDvcInfoEx getInfo = Resolve<NvApiGetDvcInfoEx>(0x0E45002D);
            DvcInfoEx info = new DvcInfoEx();
            info.version = (uint)(Marshal.SizeOf(typeof(DvcInfoEx)) | 0x10000);
            int status = getInfo(handle, 0, ref info);
            if (status != 0)
                throw new Exception("NvAPI_GetDVCInfoEx failed with status " + status + ".");

            currentLevel = info.currentLevel;
            minLevel = info.minLevel;
            maxLevel = info.maxLevel;
            report = "NVIDIA Control Panel Digital Vibrance is " + currentLevel +
                "% (driver range " + minLevel + "-" + maxLevel + "%).";
            return true;
        } catch (Exception ex) {
            report = ex.Message;
            return false;
        } finally {
            if (initialized && unload != null) { try { unload(); } catch {} }
        }
    }

    public static bool TrySetDigitalVibrance(int percentage, out string report) {
        if (percentage < 0 || percentage > 100) { report = "Invalid vibrance percentage"; return false; }
        NvApiUnload unload = null;
        bool initialized = false;
        try {
            Initialize(out unload);
            initialized = true;

            IntPtr handle = GetDisplayHandle();
            NvApiGetDvcInfoEx getInfo = Resolve<NvApiGetDvcInfoEx>(0x0E45002D);
            NvApiSetDvcLevelEx setLevel = Resolve<NvApiSetDvcLevelEx>(0x4A82C2B1);

            DvcInfoEx info = new DvcInfoEx();
            info.version = (uint)(Marshal.SizeOf(typeof(DvcInfoEx)) | 0x10000);
            int status = getInfo(handle, 0, ref info);
            if (status != 0) throw new Exception("NvAPI_GetDVCInfoEx failed with status " + status + ".");
            if (info.maxLevel <= info.minLevel) throw new Exception("NVIDIA returned an invalid Digital Vibrance range.");

            // Map the requested Control Panel percentage onto the driver's
            // extended scale (normally 0-100), not the legacy 0-63 scale.
            int requested = info.minLevel + (int)Math.Round((info.maxLevel - info.minLevel) * (percentage / 100.0));
            if (info.currentLevel == requested) {
                report = "Digital Vibrance already matches " + info.currentLevel +
                    "% (requested " + percentage + "%; driver range " + info.minLevel + "-" + info.maxLevel +
                    "%). No driver write was needed for the NVIDIA display associated with DISPLAY1.";
                return true;
            }
            DvcInfoEx request = info;
            request.currentLevel = requested;
            int setStatus = setLevel(handle, 0, ref request);
            if (setStatus != 0) throw new Exception("NvAPI_SetDVCLevelEx failed with status " + setStatus + ".");

            DvcInfoEx verify = new DvcInfoEx();
            verify.version = (uint)(Marshal.SizeOf(typeof(DvcInfoEx)) | 0x10000);
            int verifyStatus = getInfo(handle, 0, ref verify);
            if (verifyStatus != 0) throw new Exception("Digital Vibrance was set, but extended read-back failed with status " + verifyStatus + ".");
            if (verify.currentLevel != requested)
                throw new Exception("NVIDIA accepted the Digital Vibrance request but reports " + verify.currentLevel + " (requested " + requested + ").");

            report = "Digital Vibrance set and verified at " + verify.currentLevel +
                "% (requested " + percentage + "%; driver range " + verify.minLevel + "-" + verify.maxLevel +
                "%) for the NVIDIA display associated with DISPLAY1.";
            return true;
        } catch (Exception ex) {
            // Older drivers may expose the legacy DVC interface but not the
            // extended percentage-scale interface. Use it only after querying
            // its range and verify the actual value with a second query.
            if (initialized) {
                try {
                    string legacyReport;
                    if (TrySetDigitalVibranceLegacy(GetDisplayHandle(), percentage, out legacyReport)) {
                        report = "Extended Digital Vibrance interface failed (" + ex.Message + "). " + legacyReport;
                        return true;
                    }
                    report = "Digital Vibrance failed: extended interface: " + ex.Message + "; legacy interface: " + legacyReport;
                    return false;
                } catch (Exception legacyEx) {
                    report = "Digital Vibrance failed: extended interface: " + ex.Message + "; legacy interface: " + legacyEx.Message;
                    return false;
                }
            }
            report = "Digital Vibrance failed: " + ex.Message;
            return false;
        } finally {
            if (initialized && unload != null) { try { unload(); } catch {} }
        }
    }

    public static uint MapLegacyDvcPercentage(int percentage, uint minLevel, uint maxLevel) {
        if (percentage < 0 || percentage > 100) throw new ArgumentOutOfRangeException("percentage");
        if (maxLevel <= minLevel) throw new ArgumentException("Legacy Digital Vibrance range must have max greater than min.");
        return minLevel + (uint)Math.Round(
            (maxLevel - minLevel) * (percentage / 100.0), MidpointRounding.AwayFromZero);
    }

    private static bool TrySetDigitalVibranceLegacy(IntPtr handle, int percentage, out string report) {
        try {
            NvApiGetDvcInfo getInfo = Resolve<NvApiGetDvcInfo>(0x4085DE45);
            NvApiSetDvcLevel setLevel = Resolve<NvApiSetDvcLevel>(0x172409B4);
            DvcInfoLegacy info = new DvcInfoLegacy();
            info.version = (uint)(Marshal.SizeOf(typeof(DvcInfoLegacy)) | 0x10000);
            int status = getInfo(handle, 0, ref info);
            if (status != 0) throw new Exception("NvAPI_GetDVCInfo failed with status " + status + ".");
            if (info.maxLevel <= info.minLevel) throw new Exception("NVIDIA returned an invalid legacy Digital Vibrance range.");

            uint requested = MapLegacyDvcPercentage(percentage, info.minLevel, info.maxLevel);
            if (info.currentLevel == requested) {
                report = "Legacy Digital Vibrance already matches requested " + percentage +
                    "% at driver level " + info.currentLevel + " (range " + info.minLevel + "-" + info.maxLevel +
                    "). No driver write was needed.";
                return true;
            }
            int setStatus = setLevel(handle, 0, requested);
            if (setStatus != 0) throw new Exception("NvAPI_SetDVCLevel failed with status " + setStatus + ".");

            DvcInfoLegacy verify = new DvcInfoLegacy();
            verify.version = (uint)(Marshal.SizeOf(typeof(DvcInfoLegacy)) | 0x10000);
            int verifyStatus = getInfo(handle, 0, ref verify);
            if (verifyStatus != 0) throw new Exception("Legacy Digital Vibrance read-back failed with status " + verifyStatus + ".");
            if (verify.currentLevel != requested)
                throw new Exception("NVIDIA reports legacy level " + verify.currentLevel + " (requested " + requested + ").");

            double effectivePercent = ((verify.currentLevel - verify.minLevel) * 100.0) /
                (verify.maxLevel - verify.minLevel);
            report = "Legacy Digital Vibrance set and verified: requested " + percentage +
                "%, driver level " + verify.currentLevel + " (range " + verify.minLevel + "-" +
                verify.maxLevel + "; effective " + effectivePercent.ToString("0.0", System.Globalization.CultureInfo.InvariantCulture) + "%).";
            return true;
        } catch (Exception ex) {
            report = ex.Message;
            return false;
        }
    }

    public static bool TrySetDigitalVibrance75(out string report) {
        return TrySetDigitalVibrance(75, out report);
    }

    // NVIDIA's Hue calls are private NVAPI interfaces; guard them and verify
    // read-back because support can vary across driver versions.
    public static bool TryCheckHueSupport(out uint currentAngle, out uint defaultAngle, out string report) {
        NvApiUnload unload = null;
        bool initialized = false;
        currentAngle = 0;
        defaultAngle = 0;
        try {
            Initialize(out unload);
            initialized = true;
            IntPtr handle = GetDisplayHandle();
            NvApiGetHueInfo getInfo = Resolve<NvApiGetHueInfo>(0x95B64341);
            // Resolve the setter during preflight without changing the display.
            NvApiSetHueAngle setAngle = Resolve<NvApiSetHueAngle>(0xF5A0F22C);
            HueInfo info = new HueInfo();
            info.version = (uint)(Marshal.SizeOf(typeof(HueInfo)) | 0x10000);
            int status = getInfo(handle, 0, ref info);
            if (status != 0) throw new Exception("NvAPI_GetHUEInfo failed with status " + status + ".");
            if (info.currentAngle > 359 || info.defaultAngle > 359)
                throw new Exception("NVIDIA returned a Hue value outside the documented 0-359 degree range.");
            currentAngle = info.currentAngle;
            defaultAngle = info.defaultAngle;
            report = "Hue query/set interfaces detected for the NVIDIA display associated with DISPLAY1 (current " +
                currentAngle + " degrees; driver default " + defaultAngle + " degrees).";
            return true;
        } catch (Exception ex) {
            report = "Hue unavailable: " + ex.Message;
            return false;
        } finally {
            if (initialized && unload != null) { try { unload(); } catch {} }
        }
    }

    public static bool TrySetHueAngle(int hueAngle, out string report) {
        if (hueAngle < -1 || hueAngle > 359) { report = "Invalid hue angle"; return false; }
        NvApiUnload unload = null;
        bool initialized = false;
        try {
            Initialize(out unload);
            initialized = true;
            IntPtr handle = GetDisplayHandle();
            NvApiGetHueInfo getInfo = Resolve<NvApiGetHueInfo>(0x95B64341);
            NvApiSetHueAngle setAngle = Resolve<NvApiSetHueAngle>(0xF5A0F22C);
            HueInfo info = new HueInfo();
            info.version = (uint)(Marshal.SizeOf(typeof(HueInfo)) | 0x10000);
            int status = getInfo(handle, 0, ref info);
            if (status != 0) throw new Exception("NvAPI_GetHUEInfo failed with status " + status + ".");
            uint requestedAngle = hueAngle < 0 ? info.defaultAngle : (uint)hueAngle;
            if (info.currentAngle == requestedAngle) {
                report = "Hue already matches " + requestedAngle + " degrees" +
                    (hueAngle < 0 ? " (the NVIDIA driver default)" : "") + ". No driver write was needed.";
                return true;
            }
            int setStatus = setAngle(handle, 0, requestedAngle);
            if (setStatus != 0) throw new Exception("NvAPI_SetHUEAngle failed with status " + setStatus + ".");
            HueInfo verify = new HueInfo();
            verify.version = (uint)(Marshal.SizeOf(typeof(HueInfo)) | 0x10000);
            int verifyStatus = getInfo(handle, 0, ref verify);
            if (verifyStatus != 0) throw new Exception("Hue was set, but read-back failed with status " + verifyStatus + ".");
            if (verify.currentAngle != requestedAngle)
                throw new Exception("NVIDIA reports hue " + verify.currentAngle + " degrees (requested " + requestedAngle + ").");
            report = hueAngle < 0
                ? "Hue reset to and verified at the NVIDIA driver default: " + verify.currentAngle + " degrees."
                : "Hue set and verified at " + verify.currentAngle + " degrees (driver default " + verify.defaultAngle + ").";
            return true;
        } catch (Exception ex) {
            report = "Hue failed: " + ex.Message;
            return false;
        } finally {
            if (initialized && unload != null) { try { unload(); } catch {} }
        }
    }

    private static IntPtr AllocZeroed(List<IntPtr> allocations, int bytes) {
        IntPtr p = Marshal.AllocHGlobal(bytes);
        byte[] zero = new byte[bytes];
        Marshal.Copy(zero, 0, p, bytes);
        allocations.Add(p);
        return p;
    }

    private static string ScalingStatus(int status) {
        if (status == -159) return "NVAPI_ADVANCED_DISPLAY_TOPOLOGY_REQUIRED";
        if (status == -158) return "NVAPI_SET_NOT_ALLOWED";
        if (status == -9) return "NVAPI_INCOMPATIBLE_STRUCT_VERSION";
        if (status == -5) return "NVAPI_INVALID_ARGUMENT";
        if (status == -104) return "NVAPI_NOT_SUPPORTED";
        if (status == -175) return "NVAPI_ACCESS_DENIED";
        return "NVAPI status " + status;
    }

    // NVDRS_SETTING_V1 from nvapi.h:
    // header(4) + Unicode name(2048 UTF-16 = 4096) + five DWORD fields(20)
    // + two NVDRS_BINARY_SETTING unions(4+4096 bytes each).
    // The original draft used the wrong size and current-value offset.
    private const int DrsSettingSize = 12320;
    private const int DrsSettingIdOffset = 4100;
    private const int DrsSettingTypeOffset = 4104;
    private const int DrsSettingCurrentValueOffset = 8220;

    private static IntPtr NewDrsSetting(uint id, uint? value) {
        IntPtr p = Marshal.AllocHGlobal(DrsSettingSize);
        Marshal.Copy(new byte[DrsSettingSize], 0, p, DrsSettingSize);
        Marshal.WriteInt32(p, 0, DrsSettingSize | (1 << 16));
        Marshal.WriteInt32(p, DrsSettingIdOffset, unchecked((int)id));
        Marshal.WriteInt32(p, DrsSettingTypeOffset, 0); // NVDRS_DWORD_TYPE
        if (value.HasValue) {
            Marshal.WriteInt32(p, DrsSettingCurrentValueOffset, unchecked((int)value.Value));
        }
        return p;
    }

    public static bool TryCheckDriverProfileSupport(out string report) {
        NvApiUnload unload = null;
        NvApiDrsDestroySession destroy = null;
        IntPtr session = IntPtr.Zero;
        bool initialized = false;
        try {
            Initialize(out unload);
            initialized = true;
            NvApiDrsCreateSession create = Resolve<NvApiDrsCreateSession>(0x0694D52E);
            destroy = Resolve<NvApiDrsDestroySession>(0xDAD9CFF8);
            NvApiDrsLoadSettings load = Resolve<NvApiDrsLoadSettings>(0x375DBD6B);
            Resolve<NvApiDrsSaveSettings>(0xFCBC7E14);
            NvApiDrsGetCurrentGlobalProfile getGlobal = Resolve<NvApiDrsGetCurrentGlobalProfile>(0x617BFF9F);
            Resolve<NvApiDrsGetSetting>(0x73BF8338);
            Resolve<NvApiDrsSetSetting>(0x577DD202);
            int status = create(out session);
            if (status != 0 || session == IntPtr.Zero) throw new Exception("DRS_CreateSession status " + status);
            status = load(session);
            if (status != 0) throw new Exception("DRS_LoadSettings status " + status);
            IntPtr profile;
            status = getGlobal(session, out profile);
            if (status != 0 || profile == IntPtr.Zero) throw new Exception("DRS_GetCurrentGlobalProfile status " + status);
            report = "NVIDIA DRS profile query, save, and setting interfaces are available; global profile opened read-only.";
            return true;
        } catch (Exception ex) {
            report = "NVIDIA driver-profile settings unavailable: " + ex.Message + ".";
            return false;
        } finally {
            if (session != IntPtr.Zero && destroy != null) { try { destroy(session); } catch {} }
            if (initialized && unload != null) { try { unload(); } catch {} }
        }
    }

    public static bool TryApplyPerformanceProfile(out string report) {
        NvApiUnload unload = null;
        NvApiDrsDestroySession destroySession = null;
        IntPtr session = IntPtr.Zero;
        IntPtr profile = IntPtr.Zero;
        bool initialized = false;
        List<string> messages = new List<string>();

        // Performance slider equivalent: NVIDIA's official slider table lists
        // Texture filtering = Quality, AA/AF = application-controlled, VSync =
        // force off, Trilinear + Anisotropic optimizations = On.
        // Power management request: prefer maximum performance globally.
        // G-SYNC request: disable globally through driver profile. This does
        // NOT guarantee that the Set up G-SYNC checkbox is visually unchecked.
        uint[] ids = new uint[] {
            0x00CE2691, // QUALITY_ENHANCEMENTS_ID
            0x107EFC5B, // AA_MODE_SELECTOR_ID
            0x10D2BB16, // ANISO_MODE_SELECTOR_ID
            0x00A879CF, // VSYNCMODE_ID
            0x00E73211, // PS_TEXFILTER_ANISO_OPTS2_ID
            0x0084CD70, // PS_TEXFILTER_BILINEAR_IN_ANISO_ID
            0x002ECAF2, // PS_TEXFILTER_DISABLE_TRILIN_SLOPE_ID
            0x1194F158, // VRR_MODE_ID: disabled
            0x1094F1F7, // VRRREQUESTSTATE_ID: disabled
            0x1094F157, // VRR_GLOBAL_FEATURE_ID: disabled
            0x10A879CF, // VRR_APP_OVERRIDE_ID: force off
            0x10A879AC, // VRR_APP_OVERRIDE_REQUEST_STATE_ID: force off
            0x1057EB71 // PREFERRED_PSTATE_ID
        };
        uint[] values = new uint[] {
            0x00000000, // QUALITY_ENHANCEMENTS_QUALITY - NVIDIA slider table
            0x00000000, // AA_MODE_SELECTOR_APP_CONTROL
            0x00000000, // ANISO_MODE_SELECTOR_APP
            0x08416747, // VSYNCMODE_FORCEOFF
            0x00000001, // PS_TEXFILTER_ANISO_OPTS2_ON
            0x00000001, // PS_TEXFILTER_BILINEAR_IN_ANISO_ON
            0x00000000, // leave disable-trilinear-slope OFF
            0x00000000, // VRR_MODE_DISABLED
            0x00000000, // VRRREQUESTSTATE_DISABLED
            0x00000000, // VRR_GLOBAL_FEATURE_DISABLED
            0x00000001, // VRR_APP_OVERRIDE_FORCE_OFF
            0x00000001, // VRR_APP_OVERRIDE_REQUEST_STATE_FORCE_OFF
            0x00000001  // PREFERRED_PSTATE_PREFER_MAX
        };
        string[] names = new string[] {
            "Texture filtering quality = Quality (NVIDIA Performance slider table)",
            "Antialiasing = application controlled",
            "Anisotropic filtering = application controlled",
            "Vertical sync = force off",
            "Anisotropic sample optimization = on",
            "Anisotropic filter optimization = on",
            "Trilinear optimization related driver flag = off",
            "G-SYNC global mode = off",
            "G-SYNC global requested state = disabled",
            "G-SYNC global feature = off",
            "G-SYNC application override = force off",
            "G-SYNC application requested state = force off",
            "Power management mode = Prefer maximum performance"
        };

        try {
            Initialize(out unload);
            initialized = true;
            NvApiDrsCreateSession create = Resolve<NvApiDrsCreateSession>(0x0694D52E);
            destroySession = Resolve<NvApiDrsDestroySession>(0xDAD9CFF8);
            NvApiDrsLoadSettings load = Resolve<NvApiDrsLoadSettings>(0x375DBD6B);
            NvApiDrsSaveSettings save = Resolve<NvApiDrsSaveSettings>(0xFCBC7E14);
            NvApiDrsGetCurrentGlobalProfile global = Resolve<NvApiDrsGetCurrentGlobalProfile>(0x617BFF9F);
            NvApiDrsGetSetting get = Resolve<NvApiDrsGetSetting>(0x73BF8338);
            NvApiDrsSetSetting set = Resolve<NvApiDrsSetSetting>(0x577DD202);

            int result = create(out session);
            if (result != 0 || session == IntPtr.Zero) throw new Exception("DRS_CreateSession status=" + result);
            result = load(session);
            if (result != 0) throw new Exception("DRS_LoadSettings status=" + result);
            result = global(session, out profile);
            if (result != 0 || profile == IntPtr.Zero) throw new Exception("DRS_GetCurrentGlobalProfile status=" + result);

            bool[] accepted = new bool[ids.Length];
            bool anyChanged = false;
            for (int i = 0; i < ids.Length; i++) {
                IntPtr p = IntPtr.Zero;
                try {
                    p = NewDrsSetting(ids[i], null);
                    int getResult = get(session, profile, ids[i], p);
                    uint previousValue = getResult == 0
                        ? unchecked((uint)Marshal.ReadInt32(p, DrsSettingCurrentValueOffset))
                        : UInt32.MaxValue;
                    string previous = getResult == 0
                        ? "0x" + previousValue.ToString("X8")
                        : "not found (status " + getResult + ")";
                    if (getResult == 0 && previousValue == values[i]) {
                        accepted[i] = true;
                        messages.Add("INFO: Already matched " + names[i] + " (" + previous + "); no driver write was needed.");
                        continue;
                    }
                    Marshal.FreeHGlobal(p);
                    p = IntPtr.Zero;
                    p = NewDrsSetting(ids[i], values[i]);
                    int setResult = set(session, profile, p);
                    if (setResult == 0) {
                        accepted[i] = true;
                        anyChanged = true;
                        messages.Add("INFO: Submitted " + names[i] + "; previous=" + previous + ".");
                    } else {
                        messages.Add("WARN: Driver rejected " + names[i] + "; status=" + setResult + ".");
                    }
                } catch (Exception e) {
                    messages.Add("ERROR: " + names[i] + ": " + e.Message);
                } finally {
                    if (p != IntPtr.Zero) Marshal.FreeHGlobal(p);
                }
            }

            bool any = false;
            for (int i=0; i<accepted.Length; i++) if (accepted[i]) any = true;
            if (!any) throw new Exception("NVIDIA driver accepted none of the performance/G-SYNC settings.");

            if (anyChanged) {
                result = save(session);
                if (result != 0) throw new Exception("DRS_SaveSettings failed with status=" + result);
                messages.Add("INFO: NVIDIA global profile saved. Re-loading to verify persisted values.");
            } else {
                messages.Add("INFO: All requested global driver values already matched; skipped the profile save.");
            }

            result = load(session);
            if (result != 0) throw new Exception("DRS_LoadSettings read-back status=" + result);
            result = global(session, out profile);
            if (result != 0 || profile == IntPtr.Zero) throw new Exception("DRS_GetCurrentGlobalProfile read-back status=" + result);

            int verifiedCount = 0;
            for (int i=0; i<ids.Length; i++) {
                if (!accepted[i]) continue;
                IntPtr p = IntPtr.Zero;
                try {
                    p = NewDrsSetting(ids[i], null);
                    int rc = get(session, profile, ids[i], p);
                    if (rc != 0) {
                        messages.Add("WARN: Read-back unavailable for " + names[i] + "; status=" + rc);
                    } else {
                        uint actual = unchecked((uint)Marshal.ReadInt32(p, DrsSettingCurrentValueOffset));
                        if (actual == values[i]) {
                            verifiedCount++;
                            messages.Add("INFO: Verified " + names[i] + ".");
                        } else {
                            messages.Add("ERROR: " + names[i] + " read-back mismatch (0x" + actual.ToString("X8") + ").");
                        }
                    }
                } catch (Exception e) {
                    messages.Add("ERROR: Read-back " + names[i] + ": " + e.Message);
                } finally {
                    if (p != IntPtr.Zero) Marshal.FreeHGlobal(p);
                }
            }

            bool allOk = verifiedCount == ids.Length;
            messages.Insert(0, "INFO: DRS global 3D + power + G-SYNC-off settings verified " +
                verifiedCount + "/" + ids.Length + ".");
            if (!allOk) messages.Add("WARN: Not every global driver setting was verified; inspect NVIDIA Control Panel.");
            report = String.Join("\n", messages.ToArray());
            return allOk;
        } catch (Exception e) {
            messages.Add("ERROR: DRS apply failed: " + e.Message);
            report = String.Join("\n", messages.ToArray());
            return false;
        } finally {
            if (session != IntPtr.Zero && destroySession != null) {
                try { destroySession(session); } catch {}
            }
            if (initialized && unload != null) {
                try { unload(); } catch {}
            }
        }
    }

    public static bool TrySetGpuFullscreenScaling(out string report) {
        return TrySetGpuScalingMode(2, out report);
    }

    public static bool TryCheckGpuScalingSupport(out string report) {
        NvApiUnload unload = null;
        bool initialized = false;
        try {
            Initialize(out unload);
            initialized = true;
            NvApiDispGetDisplayConfig getConfig = Resolve<NvApiDispGetDisplayConfig>(0x11ABCCF8);
            Resolve<NvApiDispSetDisplayConfig>(0x5D8CF8DE);
            uint pathCount = 0;
            int status = getConfig(ref pathCount, IntPtr.Zero);
            if (status != 0) throw new Exception("display configuration query status " + ScalingStatus(status));
            if (pathCount < 1 || pathCount > 64) throw new Exception("unexpected display path count " + pathCount);
            report = "NVAPI display-scaling read/apply interfaces available; " + pathCount + " active display path(s) detected. Apply will validate and verify the requested mode.";
            return true;
        } catch (Exception ex) {
            report = "GPU scaling unavailable: " + ex.Message + ".";
            return false;
        } finally {
            if (initialized && unload != null) { try { unload(); } catch {} }
        }
    }

    public static bool TrySetGpuScalingMode(int requestedScaling, out string report) {
        if (requestedScaling != 2 && requestedScaling != 3 && requestedScaling != 5) {
            report = "Unsupported NVIDIA scaling mode " + requestedScaling + ".";
            return false;
        }
        NvApiUnload unload = null;
        bool initialized = false;
        IntPtr pathArray = IntPtr.Zero;
        List<IntPtr> allocations = new List<IntPtr>();

        try {
            Initialize(out unload);
            initialized = true;

            NvApiDispGetDisplayConfig getConfig =
                Resolve<NvApiDispGetDisplayConfig>(0x11ABCCF8);
            NvApiDispSetDisplayConfig setConfig =
                Resolve<NvApiDispSetDisplayConfig>(0x5D8CF8DE);
            NvApiDispGetDisplayIdByDisplayName getDisplayId =
                Resolve<NvApiDispGetDisplayIdByDisplayName>(0xAE457190);

            uint pathCount = 0;
            int status = getConfig(ref pathCount, IntPtr.Zero);
            if (status != 0)
                throw new Exception("NvAPI_DISP_GetDisplayConfig count query failed: " + ScalingStatus(status) + ".");
            if (pathCount < 1 || pathCount > 64)
                throw new Exception("Unexpected display configuration path count: " + pathCount + ".");

            int pathSize = Marshal.SizeOf(typeof(NvDisplayConfigPathInfoV2));
            int targetSize = Marshal.SizeOf(typeof(NvDisplayConfigTargetInfoV2));
            int sourceModeSize = Marshal.SizeOf(typeof(NvDisplayConfigSourceModeInfoV1));
            int advancedSize = Marshal.SizeOf(typeof(NvDisplayConfigAdvancedTargetInfoV1));
            if (advancedSize != 128)
                throw new Exception("Internal NVAPI advanced-target structure size mismatch (" + advancedSize + " bytes; expected 128).");

            pathArray = AllocZeroed(allocations, checked((int)pathCount * pathSize));
            uint pathVersion = (uint)(pathSize | (2 << 16));
            for (int i = 0; i < pathCount; i++) {
                NvDisplayConfigPathInfoV2 entry = new NvDisplayConfigPathInfoV2();
                entry.version = pathVersion;
                Marshal.StructureToPtr(entry, IntPtr.Add(pathArray, i * pathSize), false);
            }

            uint fetchedCount = pathCount;
            status = getConfig(ref fetchedCount, pathArray);
            if (status != 0)
                throw new Exception("NvAPI_DISP_GetDisplayConfig path query failed: " + ScalingStatus(status) + ".");
            if (fetchedCount != pathCount)
                throw new Exception("Display topology changed during query. Please click Apply NVIDIA Settings again.");

            // Allocate target arrays, source mode records, and advanced target details,
            // following NVIDIA's documented three-pass GetDisplayConfig pattern.
            for (int i = 0; i < pathCount; i++) {
                IntPtr pPath = IntPtr.Add(pathArray, i * pathSize);
                NvDisplayConfigPathInfoV2 entry =
                    (NvDisplayConfigPathInfoV2)Marshal.PtrToStructure(pPath, typeof(NvDisplayConfigPathInfoV2));

                if (entry.targetInfoCount < 1 || entry.targetInfoCount > 32)
                    throw new Exception("Unexpected target count for display path " + i + ": " + entry.targetInfoCount + ".");

                entry.sourceModeInfo = AllocZeroed(allocations, sourceModeSize);
                entry.targetInfo = AllocZeroed(allocations, checked((int)entry.targetInfoCount * targetSize));

                for (int j = 0; j < entry.targetInfoCount; j++) {
                    IntPtr pTarget = IntPtr.Add(entry.targetInfo, j * targetSize);
                    IntPtr details = AllocZeroed(allocations, advancedSize);
                    Marshal.WriteInt32(details, 0, (int)(advancedSize | (1 << 16)));

                    NvDisplayConfigTargetInfoV2 target = new NvDisplayConfigTargetInfoV2();
                    target.details = details;
                    Marshal.StructureToPtr(target, pTarget, false);
                }

                Marshal.StructureToPtr(entry, pPath, false);
            }

            fetchedCount = pathCount;
            status = getConfig(ref fetchedCount, pathArray);
            if (status != 0)
                throw new Exception("NvAPI_DISP_GetDisplayConfig full query failed: " + ScalingStatus(status) + ".");
            if (fetchedCount != pathCount)
                throw new Exception("Display topology changed while reading settings.");

            // Resolve Windows DISPLAY1 to NVIDIA's display ID where possible.
            uint desiredDisplayId = 0;
            int displayNameStatus = getDisplayId(@"\\.\DISPLAY1", out desiredDisplayId);
            bool exactNameResolved = displayNameStatus == 0 && desiredDisplayId != 0;
            int targetPath = -1;
            int targetIndex = -1;

            if (exactNameResolved) {
                for (int i = 0; i < pathCount && targetPath < 0; i++) {
                    NvDisplayConfigPathInfoV2 entry =
                        (NvDisplayConfigPathInfoV2)Marshal.PtrToStructure(
                            IntPtr.Add(pathArray, i * pathSize), typeof(NvDisplayConfigPathInfoV2));
                    for (int j = 0; j < entry.targetInfoCount; j++) {
                        NvDisplayConfigTargetInfoV2 target =
                            (NvDisplayConfigTargetInfoV2)Marshal.PtrToStructure(
                                IntPtr.Add(entry.targetInfo, j * targetSize), typeof(NvDisplayConfigTargetInfoV2));
                        if (target.displayId == desiredDisplayId) {
                            targetPath = i;
                            targetIndex = j;
                            break;
                        }
                    }
                }
            }

            // If driver naming could not be mapped, select the NVIDIA target on
            // the Windows GDI-primary path rather than blindly changing every monitor.
            if (targetPath < 0) {
                for (int i = 0; i < pathCount && targetPath < 0; i++) {
                    NvDisplayConfigPathInfoV2 entry =
                        (NvDisplayConfigPathInfoV2)Marshal.PtrToStructure(
                            IntPtr.Add(pathArray, i * pathSize), typeof(NvDisplayConfigPathInfoV2));
                    if (entry.sourceModeInfo != IntPtr.Zero) {
                        NvDisplayConfigSourceModeInfoV1 source =
                            (NvDisplayConfigSourceModeInfoV1)Marshal.PtrToStructure(
                                entry.sourceModeInfo, typeof(NvDisplayConfigSourceModeInfoV1));
                        if ((source.flags & 1u) != 0 && entry.targetInfoCount > 0) {
                            targetPath = i;
                            targetIndex = 0;
                        }
                    }
                }
            }
            if (targetPath < 0)
                throw new Exception("Could not identify DISPLAY1 or the Windows primary display in NVIDIA's display configuration; no scaling change was made.");

            IntPtr selectedPathPtr = IntPtr.Add(pathArray, targetPath * pathSize);
            NvDisplayConfigPathInfoV2 selectedPath =
                (NvDisplayConfigPathInfoV2)Marshal.PtrToStructure(selectedPathPtr, typeof(NvDisplayConfigPathInfoV2));
            IntPtr selectedTargetPtr = IntPtr.Add(selectedPath.targetInfo, targetIndex * targetSize);
            NvDisplayConfigTargetInfoV2 selectedTarget =
                (NvDisplayConfigTargetInfoV2)Marshal.PtrToStructure(selectedTargetPtr, typeof(NvDisplayConfigTargetInfoV2));

            if (selectedTarget.details == IntPtr.Zero)
                throw new Exception("NVIDIA did not return advanced settings for the selected display.");

            int oldScaling = Marshal.ReadInt32(selectedTarget.details, 8);
            if (oldScaling == requestedScaling) {
                string alreadyName = requestedScaling == 2 ? "GPU full-screen stretch" :
                    requestedScaling == 3 ? "centered, no scaling" : "preserve aspect ratio";
                report = "Already matched: " + alreadyName + " (mode " + requestedScaling +
                    ") is active on the selected NVIDIA display. No scaling write was needed; selected path " +
                    targetPath + ", target " + targetIndex +
                    (exactNameResolved ? ", matched DISPLAY1 by display ID." : ", matched Windows GDI-primary display because DISPLAY1 name could not be mapped.");
                return true;
            }
            Marshal.WriteInt32(selectedTarget.details, 8, requestedScaling);

            // Validate the updated current topology first. This is a dry run and
            // should not change display settings if NVIDIA rejects the configuration.
            status = setConfig(pathCount, pathArray, 0x00000001); // NV_DISPLAYCONFIG_VALIDATE_ONLY
            if (status != 0)
                throw new Exception("NVIDIA rejected the scaling configuration during validation: " + ScalingStatus(status) + ".");

            // Apply the unchanged current topology with only this target's scaling
            // changed; request persistence so the setting can survive sign-in/reboot.
            status = setConfig(pathCount, pathArray, 0x00000002); // NV_DISPLAYCONFIG_SAVE_TO_PERSISTENCE
            if (status != 0)
                throw new Exception("NvAPI_DISP_SetDisplayConfig apply failed: " + ScalingStatus(status) + ".");

            // Query into the same allocated path structures to verify what driver reports.
            fetchedCount = pathCount;
            status = getConfig(ref fetchedCount, pathArray);
            if (status != 0)
                throw new Exception("Scaling was submitted, but verification read failed: " + ScalingStatus(status) + ".");

            selectedPath =
                (NvDisplayConfigPathInfoV2)Marshal.PtrToStructure(selectedPathPtr, typeof(NvDisplayConfigPathInfoV2));
            selectedTargetPtr = IntPtr.Add(selectedPath.targetInfo, targetIndex * targetSize);
            selectedTarget =
                (NvDisplayConfigTargetInfoV2)Marshal.PtrToStructure(selectedTargetPtr, typeof(NvDisplayConfigTargetInfoV2));
            int actualScaling = Marshal.ReadInt32(selectedTarget.details, 8);

            if (actualScaling != requestedScaling)
                throw new Exception("NVIDIA did not retain scaling mode " + requestedScaling + ". Driver reports mode " + actualScaling + " (previous " + oldScaling + ").");

            string scalingName = requestedScaling == 2 ? "GPU full-screen stretch" :
                requestedScaling == 3 ? "centered, no scaling" : "preserve aspect ratio";
            report = "GPU scaling set and verified using NvAPI_DISP_SetDisplayConfig: " + scalingName + " (mode " + requestedScaling + "). Previous mode " +
                oldScaling + "; selected path " + targetPath + ", target " + targetIndex +
                (exactNameResolved ? ", matched DISPLAY1 by display ID." : ", matched Windows GDI-primary display because DISPLAY1 name could not be mapped.");
            return true;
        } catch (Exception ex) {
            report = "GPU full-screen scaling failed: " + ex.Message;
            return false;
        } finally {
            // Release all nested arrays/details before the top-level array.
            for (int i = allocations.Count - 1; i >= 0; i--) {
                try { Marshal.FreeHGlobal(allocations[i]); } catch {}
            }
            if (initialized && unload != null) { try { unload(); } catch {} }
        }
    }
}
"@
        Write-Log "NVIDIA NVAPI helper loaded."
    }
} catch {
    Write-Log "NVIDIA NVAPI helper could not compile/load: $($_.Exception.Message)" "ERROR"
}
Complete-CafeTimingOperation -Id $script:NativeHelperInitializationTimingId -Outcome 'Success'

$script:ColorWatchTimer = $null
$script:ColorWatchLastLevel = $null
$script:ColorWatchLastStatusLog = Get-Date

function Start-ColorWatch {
    if (-not ("FabNvApi" -as [type])) {
        Write-Log "Color Watch could not start because NVAPI helper is unavailable." "ERROR"
        return
    }
    if ($script:ColorWatchTimer) {
        if (-not $script:ColorWatchTimer.Enabled) {
            $script:ColorWatchTimer.Start()
            Write-Log "Color Watch resumed."
        } else {
            Write-Log "Color Watch is already running."
        }
        return
    }

    $script:ColorWatchTimer = New-Object System.Windows.Forms.Timer
    $script:ColorWatchTimer.Interval = 10000
    $script:ColorWatchTimer.Add_Tick({
        try {
            $level = -1
            $minLevel = -1
            $maxLevel = -1
            $readReport = ""
            $readOk = [FabNvApi]::TryReadDigitalVibrance(
                [ref]$level, [ref]$minLevel, [ref]$maxLevel, [ref]$readReport
            )
            if (-not $readOk) {
                Write-Log "Color Watch read failed: $readReport" "WARN"
                return
            }

            $target = $minLevel + [int][Math]::Round(($maxLevel - $minLevel) * 0.75)
            if ($null -eq $script:ColorWatchLastLevel) {
                Write-Log "Color Watch started: current Digital Vibrance=$level; target for 75%=$target (range $minLevel-$maxLevel)."
            } elseif ($level -ne $script:ColorWatchLastLevel) {
                Write-Log "Color Watch detected Digital Vibrance changed from $($script:ColorWatchLastLevel) to $level." "WARN"
            }
            $script:ColorWatchLastLevel = $level

            if ($level -ne $target) {
                Write-Log "Color Watch detected Digital Vibrance is no longer 75%; attempting to restore it." "WARN"
                $setReport = ""
                $setOk = [FabNvApi]::TrySetDigitalVibrance75([ref]$setReport)
                if ($setOk) {
                    Write-Log "Color Watch restored Digital Vibrance: $setReport" "WARN"
                    $script:ColorWatchLastLevel = $target
                } else {
                    Write-Log "Color Watch could not restore Digital Vibrance: $setReport" "ERROR"
                }
            } else {
                $now = Get-Date
                if (($now - $script:ColorWatchLastStatusLog).TotalSeconds -ge 60) {
                    Write-Log "Color Watch: Digital Vibrance remains at driver level $level (75%). If the screen still looks washed out, another color pipeline/display setting is responsible."
                    $script:ColorWatchLastStatusLog = $now
                }
            }
        } catch {
            Write-Log "Color Watch error: $($_.Exception.Message)" "ERROR"
        }
    })
    $script:ColorWatchTimer.Start()
    Write-Log "Color Watch enabled: checks NVIDIA Digital Vibrance every 10 seconds and restores 75% only if the driver reports a different level. Active while this launcher is open."
}


function Get-NvidiaCompatibilityScan {
    param([int]$Width=1920,[int]$Height=1080,[int]$RefreshHz=360)
    $report=New-Object 'System.Collections.Generic.List[string]'
    $result=[ordered]@{NVAPI=$false;DisplayHelper=$false;ExactMode=$false;Vibrance=$false;Hue=$false;DriverProfile=$false;GpuScaling=$false;Report=$report}
    Set-CafeStartupStatus 'Checking NVIDIA hardware...'
    try {
        $adapters=@(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object {$_.Name -match 'NVIDIA'})
        if($adapters.Count -eq 0){$report.Add('No NVIDIA GPU reported by Windows.')}
        foreach($gpu in $adapters){$report.Add(('GPU: '+$gpu.Name+' | NVIDIA driver: '+$gpu.DriverVersion))}
    }catch{$report.Add('GPU / driver version inventory unavailable: '+$_.Exception.Message)}
    $result.DisplayHelper=[bool]('FabDisplayNative' -as [type])
    if($result.DisplayHelper){
        Set-CafeStartupStatus 'Reading available monitor modes...'
        try {
            $result.ExactMode=[FabDisplayNative]::IsAdvertisedMode($Width,$Height,$RefreshHz)
            $report.Add(('Requested '+$Width+'x'+$Height+' @'+$RefreshHz+'Hz: '+
                $(if($result.ExactMode){'available or already active'}else{'not available; trying the highest advertised Hz at the requested resolution, then the current resolution'})))
            $report.Add([FabDisplayNative]::GetDisplayModesReport())
        }catch{
            $report.Add('Monitor mode enumeration unavailable: '+$_.Exception.Message)
            $result.DisplayHelper=$false
        }
    }else{$report.Add('Windows display helper unavailable; resolution change skipped.')}
    $apiDll=Join-Path $env:windir 'System32\nvapi64.dll'
    $apiFile=Test-Path -LiteralPath $apiDll -PathType Leaf
    $nvapiType=[bool]('FabNvApi' -as [type])
    if($nvapiType){
        Set-CafeStartupStatus 'Checking NVIDIA driver support...'
        try{
            $nvapiInitializationReport=''
            $result.NVAPI=[FabNvApi]::TryCheckNvApiSupport([ref]$nvapiInitializationReport)
            if($result.NVAPI){$report.Add('NVAPI availability: initialization succeeded. '+$nvapiInitializationReport)}
            else{$report.Add('NVAPI availability: initialization failed; NVIDIA-only operations will be skipped. '+$nvapiInitializationReport)}
        }catch{$result.NVAPI=$false;$report.Add('NVAPI availability: initialization probe failed; NVIDIA-only operations will be skipped. '+$_.Exception.Message)}
    }else{
        $report.Add('NVAPI availability: embedded NVAPI wrapper unavailable; NVIDIA-only operations will be skipped.')
    }
    if($apiFile){
        try{$report.Add('NVAPI DLL version: '+[Diagnostics.FileVersionInfo]::GetVersionInfo($apiDll).FileVersion)}
        catch{$report.Add('NVAPI DLL version unavailable')}
    }
    if($result.NVAPI){
        Set-CafeStartupStatus 'Checking NVIDIA color support...'
        try{
            $vibranceCapabilityReport=''
            $result.Vibrance=[FabNvApi]::TryCheckDigitalVibranceSupport([ref]$vibranceCapabilityReport)
            if($result.Vibrance){$report.Add('NVIDIA Digital Vibrance capability: available. '+$vibranceCapabilityReport)}
            else{$report.Add('NVIDIA Digital Vibrance capability: unavailable; profile value will be skipped. '+$vibranceCapabilityReport)}
        }catch{$result.Vibrance=$false;$report.Add('NVIDIA Digital Vibrance capability check failed; profile value will be skipped: '+$_.Exception.Message)}
        Set-CafeStartupStatus 'Checking NVIDIA hue support...'
        try{
            [uint32]$hueCurrent=0;[uint32]$hueDefault=0;$hueCapabilityReport=''
            $result.Hue=[FabNvApi]::TryCheckHueSupport([ref]$hueCurrent,[ref]$hueDefault,[ref]$hueCapabilityReport)
            if($result.Hue){$report.Add('NVIDIA Hue capability: available. '+$hueCapabilityReport)}
            else{$report.Add('NVIDIA Hue capability: unavailable; profile Hue settings will be skipped. '+$hueCapabilityReport)}
        }catch{$result.Hue=$false;$report.Add('NVIDIA Hue capability check failed; profile Hue settings will be skipped: '+$_.Exception.Message)}
        Set-CafeStartupStatus 'Checking NVIDIA profile support...'
        try{
            $driverProfileReport=''
            $result.DriverProfile=[FabNvApi]::TryCheckDriverProfileSupport([ref]$driverProfileReport)
            if($result.DriverProfile){$report.Add('NVIDIA driver-profile capability: available. '+$driverProfileReport)}
            else{$report.Add('NVIDIA driver-profile capability: unavailable; performance, power, and G-SYNC profile values will be skipped. '+$driverProfileReport)}
        }catch{$result.DriverProfile=$false;$report.Add('NVIDIA driver-profile capability check failed; settings will be skipped: '+$_.Exception.Message)}
        Set-CafeStartupStatus 'Checking NVIDIA scaling support...'
        try{
            $scalingCapabilityReport=''
            $result.GpuScaling=[FabNvApi]::TryCheckGpuScalingSupport([ref]$scalingCapabilityReport)
            if($result.GpuScaling){$report.Add('NVIDIA GPU-scaling capability: available. '+$scalingCapabilityReport)}
            else{$report.Add('NVIDIA GPU-scaling capability: unavailable; profile scaling value will be skipped. '+$scalingCapabilityReport)}
        }catch{$result.GpuScaling=$false;$report.Add('NVIDIA GPU-scaling capability check failed; profile scaling value will be skipped: '+$_.Exception.Message)}
    }else{
        $report.Add('NVIDIA Digital Vibrance capability: not checked because NVAPI is unavailable; profile value will be skipped.')
        $report.Add('NVIDIA Hue capability: not checked because NVAPI is unavailable; profile value will be skipped.')
        $report.Add('NVIDIA driver-profile capability: not checked because NVAPI is unavailable; settings will be skipped.')
        $report.Add('NVIDIA GPU-scaling capability: not checked because NVAPI is unavailable; profile scaling value will be skipped.')
    }
    Set-CafeStartupStatus 'Checking NVIDIA Control Panel...'
    try {
        $paths=@(
            (Join-Path $env:ProgramFiles 'NVIDIA Corporation\Control Panel Client\nvcplui.exe'),
            (Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'NVIDIA Corporation\Control Panel Client\nvcplui.exe')
        )
        if(@($paths | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf}).Count -gt 0){
            $report.Add('NVIDIA Control Panel: classic desktop')
        }elseif(@(Get-StartApps -ErrorAction Stop | Where-Object {$_.Name -match '^NVIDIA Control Panel$'}).Count -gt 0){
            $report.Add('NVIDIA Control Panel: Microsoft Store / DCH')
        }else{$report.Add('NVIDIA Control Panel not detected (NVAPI is independent)')}
    }catch{$report.Add('NVIDIA Control Panel inventory unavailable')}
    return [pscustomobject]$result
}
function Write-NvidiaCompatibilityScan {
    param([int]$Width=1920,[int]$Height=1080,[int]$RefreshHz=360)
    $scan=Get-NvidiaCompatibilityScan -Width $Width -Height $Height -RefreshHz $RefreshHz
    foreach($line in $scan.Report){Write-Log ('NVIDIA compatibility: '+$line)}
    return $scan
}

function Set-CafeCs2DriverLowLatencyUltra {
    $helperPath=Join-Path $env:TEMP ('CafeLauncher-LowLatency-'+[guid]::NewGuid().ToString('N')+'.ps1')
    $resultPath=[IO.Path]::ChangeExtension($helperPath,'.result')
    $helper=@'
param([Parameter(Mandatory=$true)][string]$ResultPath)
$ErrorActionPreference='Stop'
try {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class CafeLowLatencyNvApi {
    [DllImport("nvapi64.dll", EntryPoint="nvapi_QueryInterface", CallingConvention=CallingConvention.Cdecl)]
    private static extern IntPtr QueryInterface(uint id);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int InitializeFn();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int UnloadFn();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int CreateSessionFn(out IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int LoadSettingsFn(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SaveSettingsFn(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int DestroySessionFn(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int FindApplicationFn(IntPtr session, [MarshalAs(UnmanagedType.LPWStr)] string appName, out IntPtr profile, ref DrsApplicationV4 app);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SetSettingNewFn(IntPtr session, IntPtr profile, IntPtr setting, uint reserved1, uint reserved2);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SetSettingLegacyFn(IntPtr session, IntPtr profile, IntPtr setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetSettingNewFn(IntPtr session, IntPtr profile, uint settingId, IntPtr setting, ref uint reserved);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetSettingLegacyFn(IntPtr session, IntPtr profile, uint settingId, IntPtr setting);

    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode, Pack=4)]
    private struct DrsApplicationV4 {
        public uint version;
        public uint isPredefined;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string appName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string userFriendlyName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string launcher;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string fileInFolder;
        public uint flags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string commandLine;
    }

    private const int SettingSize=12320;
    private const int SettingIdOffset=4100;
    private const int SettingTypeOffset=4104;
    private const int SettingValueOffset=8220;
    private const uint PreRenderedFramesId=0x007BA09E;
    private const uint UltraLowLatencyEnableId=0x10835000;
    private const uint UltraLowLatencyModeId=0x0005F543;

    private static T Resolve<T>(uint id) where T:class {
        IntPtr pointer=QueryInterface(id);
        if(pointer==IntPtr.Zero) throw new Exception("NVAPI function 0x"+id.ToString("X8")+" is unavailable.");
        return (T)(object)Marshal.GetDelegateForFunctionPointer(pointer,typeof(T));
    }

    private static IntPtr NewSetting(uint id, uint value) {
        IntPtr p=Marshal.AllocHGlobal(SettingSize);
        Marshal.Copy(new byte[SettingSize],0,p,SettingSize);
        Marshal.WriteInt32(p,0,SettingSize | (1 << 16));
        Marshal.WriteInt32(p,SettingIdOffset,unchecked((int)id));
        Marshal.WriteInt32(p,SettingTypeOffset,0);
        Marshal.WriteInt32(p,SettingValueOffset,unchecked((int)value));
        return p;
    }

    private static int Set(IntPtr session, IntPtr profile, uint id, uint value) {
        IntPtr p=NewSetting(id,value);
        try {
            IntPtr newer=QueryInterface(0x8A2CF5F5);
            if(newer!=IntPtr.Zero) return ((SetSettingNewFn)Marshal.GetDelegateForFunctionPointer(newer,typeof(SetSettingNewFn)))(session,profile,p,0,0);
            return Resolve<SetSettingLegacyFn>(0x577DD202)(session,profile,p);
        } finally { Marshal.FreeHGlobal(p); }
    }

    private static uint Read(IntPtr session, IntPtr profile, uint id) {
        IntPtr p=NewSetting(id,0);
        try {
            IntPtr newer=QueryInterface(0xEA99498D);
            int status;
            if(newer!=IntPtr.Zero) {
                uint reserved=0;
                status=((GetSettingNewFn)Marshal.GetDelegateForFunctionPointer(newer,typeof(GetSettingNewFn)))(session,profile,id,p,ref reserved);
            } else {
                status=Resolve<GetSettingLegacyFn>(0x73BF8338)(session,profile,id,p);
            }
            if(status!=0) throw new Exception("DRS_GetSetting(0x"+id.ToString("X8")+") returned NVAPI status "+status+".");
            return unchecked((uint)Marshal.ReadInt32(p,SettingValueOffset));
        } finally { Marshal.FreeHGlobal(p); }
    }

    private static IntPtr FindCs2Profile(IntPtr session) {
        DrsApplicationV4 app=new DrsApplicationV4();
        app.version=(uint)(Marshal.SizeOf(typeof(DrsApplicationV4)) | (4 << 16));
        app.appName="cs2.exe";
        app.userFriendlyName=""; app.launcher=""; app.fileInFolder=""; app.commandLine="";
        IntPtr profile;
        int status=Resolve<FindApplicationFn>(0xEEE566B2)(session,"cs2.exe",out profile,ref app);
        if(status!=0 || profile==IntPtr.Zero) throw new Exception("Could not find the NVIDIA driver profile associated with cs2.exe (NVAPI status "+status+").");
        return profile;
    }

    private static IntPtr OpenLoadedSession(out DestroySessionFn destroy) {
        IntPtr session=IntPtr.Zero;
        CreateSessionFn create=Resolve<CreateSessionFn>(0x0694D52E);
        destroy=Resolve<DestroySessionFn>(0xDAD9CFF8);
        int status=create(out session);
        if(status!=0 || session==IntPtr.Zero) throw new Exception("DRS_CreateSession returned NVAPI status "+status+".");
        status=Resolve<LoadSettingsFn>(0x375DBD6B)(session);
        if(status!=0) { destroy(session); throw new Exception("DRS_LoadSettings returned NVAPI status "+status+"."); }
        return session;
    }

    public static string ApplyUltraAndVerify() {
        UnloadFn unload=null;
        bool initialized=false;
        IntPtr session=IntPtr.Zero;
        DestroySessionFn destroy=null;
        try {
            int status=Resolve<InitializeFn>(0x0150E828)();
            if(status!=0) throw new Exception("NvAPI_Initialize returned status "+status+".");
            initialized=true;
            unload=Resolve<UnloadFn>(0xD22BDD7E);
            session=OpenLoadedSession(out destroy);
            IntPtr profile=FindCs2Profile(session);
            uint[] ids={PreRenderedFramesId,UltraLowLatencyEnableId,UltraLowLatencyModeId};
            uint[] values={1,1,2};
            bool anyChanged=false;
            for(int i=0;i<ids.Length;i++) {
                try {
                    if(Read(session,profile,ids[i])==values[i]) continue;
                } catch {}
                status=Set(session,profile,ids[i],values[i]);
                if(status!=0) throw new Exception("DRS_SetSetting(0x"+ids[i].ToString("X8")+") returned NVAPI status "+status+".");
                anyChanged=true;
            }
            if(anyChanged) {
                status=Resolve<SaveSettingsFn>(0xFCBC7E14)(session);
                if(status!=0) throw new Exception("DRS_SaveSettings returned NVAPI status "+status+".");
            }
            destroy(session); session=IntPtr.Zero;
            session=OpenLoadedSession(out destroy);
            profile=FindCs2Profile(session);
            for(int i=0;i<ids.Length;i++) {
                uint actual=Read(session,profile,ids[i]);
                if(actual!=values[i]) throw new Exception("Saved setting 0x"+ids[i].ToString("X8")+" read back as "+actual+", expected "+values[i]+".");
            }
            return anyChanged
                ? "CS2 NVIDIA driver profile Low Latency Mode Ultra values were updated and persisted values were verified (pre-rendered frames=1, Ultra Low Latency enabled=1, mode=2)."
                : "Already matched: CS2 NVIDIA driver profile Low Latency Mode Ultra was already set; no driver writes or profile save were needed (pre-rendered frames=1, Ultra Low Latency enabled=1, mode=2).";
        } finally {
            if(session!=IntPtr.Zero && destroy!=null) { try { destroy(session); } catch {} }
            if(initialized && unload!=null) { try { unload(); } catch {} }
        }
    }
}
"@ -ErrorAction Stop
    $result=[CafeLowLatencyNvApi]::ApplyUltraAndVerify()
    [IO.File]::WriteAllText($ResultPath,"APPLIED`r`n$result",[Text.Encoding]::UTF8)
    exit 0
} catch {
    [IO.File]::WriteAllText($ResultPath,"FAILED`r`n$($_.Exception.Message)",[Text.Encoding]::UTF8)
    exit 1
}
'@
    try {
        [IO.File]::WriteAllText($helperPath,$helper,[Text.Encoding]::UTF8)
        $arguments='-NoProfile -ExecutionPolicy Bypass -File "'+$helperPath+'" -ResultPath "'+$resultPath+'"'
        $isAdmin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $start=@{FilePath='powershell.exe';ArgumentList=$arguments;PassThru=$true;WindowStyle='Hidden';ErrorAction='Stop'}
        if(-not $isAdmin){$start.Verb='RunAs'}
        $process=Start-Process @start
        if(-not $process.WaitForExit(30000)){
            try{$process.Kill()}catch{}
            throw 'The elevated NVIDIA Low Latency helper timed out after 30 seconds.'
        }
        if(-not (Test-Path -LiteralPath $resultPath -PathType Leaf)){
            throw "The NVIDIA Low Latency helper exited with code $($process.ExitCode) without a result."
        }
        $result=[IO.File]::ReadAllText($resultPath,[Text.Encoding]::UTF8).Trim()
        if($result -notmatch '^APPLIED\r?\n'){
            throw (($result -replace '^FAILED\r?\n','') -replace '\s+$','')
        }
        return $result -replace '^APPLIED\r?\n',''
    } catch {
        throw ('CS2 Low Latency Mode Ultra was not applied: '+$_.Exception.Message)
    } finally {
        Remove-Item -LiteralPath $helperPath,$resultPath -Force -ErrorAction SilentlyContinue
    }
}

function Set-CafePhysxAutoSelect {
    $suffix=[Guid]::NewGuid().ToString('N')
    $helperPath=Join-Path $env:TEMP ('CafePhysxAuto-'+$suffix+'.ps1')
    $resultPath=Join-Path $env:TEMP ('CafePhysxAuto-'+$suffix+'.result')
    $helper=@'
param([Parameter(Mandatory=$true)][string]$ResultPath)
$ErrorActionPreference='Stop'
try {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class CafePhysxNvApi {
    [DllImport("nvapi64.dll", EntryPoint="nvapi_QueryInterface", CallingConvention=CallingConvention.Cdecl)]
    private static extern IntPtr QueryInterface(uint id);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int InitializeFn();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int UnloadFn();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int EnumComputeGpusFn(IntPtr topology);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetGpuIdFn(IntPtr physicalGpu, out uint gpuId);

    private static T Resolve<T>(uint id) where T:class {
        IntPtr p=QueryInterface(id);
        if(p==IntPtr.Zero) throw new Exception("NVAPI function 0x"+id.ToString("X8")+" is unavailable.");
        return (T)(object)Marshal.GetDelegateForFunctionPointer(p,typeof(T));
    }

    public static uint GetRecommendedPhysxGpuId(out string report) {
        InitializeFn initialize=Resolve<InitializeFn>(0x0150E828);
        UnloadFn unload=Resolve<UnloadFn>(0xD22BDD7E);
        int initStatus=initialize();
        if(initStatus!=0) throw new Exception("NvAPI_Initialize returned status "+initStatus+".");
        try {
            // NVIDIA's public topology enumeration is deprecated but still present in current drivers.
            // Fail closed if it is removed, ambiguous, or returns no recommended PhysX GPU.
            EnumComputeGpusFn enumerate=Resolve<EnumComputeGpusFn>(0x5786CC6E);
            int entrySize=IntPtr.Size+8;
            int countMax=8;
            int size=8+(entrySize*countMax);
            IntPtr topology=Marshal.AllocHGlobal(size);
            try {
                for(int i=0;i<size;i++) Marshal.WriteByte(topology,i,0);
                Marshal.WriteInt32(topology,0,size | (1<<16));
                int status=enumerate(topology);
                if(status!=0) throw new Exception("NvAPI_GPU_CudaEnumComputeCapableGpus returned status "+status+".");
                int count=Marshal.ReadInt32(topology,4);
                if(count<1 || count>countMax) throw new Exception("NVAPI returned an invalid PhysX GPU count: "+count+".");
                GetGpuIdFn getGpuId=Resolve<GetGpuIdFn>(0x6533EA3E);
                uint recommendedId=0;
                int recommendedCount=0;
                for(int i=0;i<count;i++) {
                    int offset=8+(i*entrySize);
                    IntPtr physicalGpu=Marshal.ReadIntPtr(topology,offset);
                    uint flags=unchecked((uint)Marshal.ReadInt32(topology,offset+IntPtr.Size));
                    if((flags & 0x8)==0) continue;
                    uint gpuId;
                    int idStatus=getGpuId(physicalGpu,out gpuId);
                    if(idStatus!=0) throw new Exception("NvAPI_GetGPUIDfromPhysicalGPU returned status "+idStatus+".");
                    if(gpuId==0) throw new Exception("NVAPI returned GPU ID 0 for the recommended PhysX GPU.");
                    recommendedId=gpuId;
                    recommendedCount++;
                }
                if(recommendedCount!=1) throw new Exception("NVAPI identified "+recommendedCount+" recommended PhysX GPUs; refusing to guess.");
                report="NVAPI recommended PhysX GPU ID="+recommendedId+" (topology flags)";
                return recommendedId;
            } finally { Marshal.FreeHGlobal(topology); }
        } finally { unload(); }
    }
}
"@ -ErrorAction Stop
    $families=@(
        [pscustomobject]@{Nvtweak='SYSTEM\CurrentControlSet\Services\nvlddmkm\Global\NVTweak'; Nvapi='SYSTEM\CurrentControlSet\Services\nvlddmkm\NVAPI'},
        [pscustomobject]@{Nvtweak='SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\Global\NVTweak'; Nvapi='SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\NVAPI'}
    )
    $targetFamilies=@()
    $existingIds=@()
    foreach($family in $families){
        $nvapiKey=$null
        try {
            $nvapiKey=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($family.Nvapi,$false)
            $hasNvtweak=Test-Path -LiteralPath ('Registry::HKEY_LOCAL_MACHINE\'+$family.Nvtweak)
            $hasGpuId=$nvapiKey -and @($nvapiKey.GetValueNames()) -contains 'physxGpuId'
            if($hasNvtweak -or $hasGpuId){
                $targetFamilies+=,$family
                if($hasGpuId){
                    if($nvapiKey.GetValueKind('physxGpuId') -ne [Microsoft.Win32.RegistryValueKind]::Binary){throw ('Existing NVIDIA PhysX GPU ID has an unexpected type at '+$family.Nvapi)}
                    $idBytes=$nvapiKey.GetValue('physxGpuId',$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    if($idBytes -isnot [byte[]] -or $idBytes.Length -ne 4){throw ('Existing NVIDIA PhysX GPU ID has an unexpected size at '+$family.Nvapi)}
                    $id=[BitConverter]::ToUInt32($idBytes,0)
                    if($id -eq 0){throw ('Existing NVIDIA PhysX GPU ID is zero at '+$family.Nvapi)}
                    $existingIds+=,$id
                }
            }
        } finally { if($nvapiKey){$nvapiKey.Dispose()} }
    }
    if($targetFamilies.Count -eq 0){throw 'No supported NVIDIA PhysX registry family was found.'}
    $nvapiReport=''
    $nvapiRoute='recommended GPU'
    try {
        $recommendedGpuId=[CafePhysxNvApi]::GetRecommendedPhysxGpuId([ref]$nvapiReport)
        $gpuIdBytes=[BitConverter]::GetBytes([uint32]$recommendedGpuId)
    } catch {
        $lookupError=$_.Exception.Message
        if($lookupError -match 'refusing to guess|invalid PhysX GPU count|GPU ID 0') { throw }
        if($existingIds.Count -eq 0){throw ('NVAPI could not identify the recommended PhysX GPU and no existing nonzero GPU ID is available; refusing to guess. '+$lookupError)}
        $uniqueExistingIds=@($existingIds | Select-Object -Unique)
        if($uniqueExistingIds.Count -ne 1){throw ('NVAPI lookup is unavailable and NVIDIA PhysX registry families disagree on the selected GPU ID; refusing to guess. '+$lookupError)}
        $existingGpuId=[uint32]$uniqueExistingIds[0]
        $recommendedGpuId=$existingGpuId
        $gpuIdBytes=[BitConverter]::GetBytes([uint32]$existingGpuId)
        $nvapiRoute='existing GPU ID fallback'
        $nvapiReport='NVAPI recommended-GPU lookup unavailable; retaining existing nonzero GPU ID='+$existingGpuId+'. '+$lookupError
    }
    $snapshots=@()
    foreach($family in $targetFamilies){
        $nvapiKey=$null;$nvtweakKey=$null
        try {
            $nvapiKey=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($family.Nvapi,$false)
            $nvtweakKey=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($family.Nvtweak,$false)
            $hasGpuId=$nvapiKey -and @($nvapiKey.GetValueNames()) -contains 'physxGpuId'
            $hasAuto=$nvtweakKey -and @($nvtweakKey.GetValueNames()) -contains 'NvCplPhysxAuto'
            $snapshots+=,[pscustomobject]@{
                Family=$family; HadNvapiKey=($null -ne $nvapiKey); HadNvtweakKey=($null -ne $nvtweakKey)
                HadGpuId=$hasGpuId; PreviousGpuId=if($hasGpuId){$nvapiKey.GetValue('physxGpuId',$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)}else{$null}
                PreviousGpuKind=if($hasGpuId){$nvapiKey.GetValueKind('physxGpuId')}else{$null}
                HadAuto=$hasAuto; PreviousAuto=if($hasAuto){$nvtweakKey.GetValue('NvCplPhysxAuto',$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)}else{$null}
                PreviousAutoKind=if($hasAuto){$nvtweakKey.GetValueKind('NvCplPhysxAuto')}else{$null}
            }
        } finally { if($nvapiKey){$nvapiKey.Dispose()};if($nvtweakKey){$nvtweakKey.Dispose()} }
    }
    try {
            foreach($snapshot in $snapshots){
                $family=$snapshot.Family
                $nvapiWriteKey=$null;$nvtweakWriteKey=$null
                try {
                    $nvapiWriteKey=[Microsoft.Win32.Registry]::LocalMachine.CreateSubKey($family.Nvapi,$true)
                    $nvtweakWriteKey=[Microsoft.Win32.Registry]::LocalMachine.CreateSubKey($family.Nvtweak,$true)
                    if($null -eq $nvapiWriteKey -or $null -eq $nvtweakWriteKey){throw ('Could not open NVIDIA PhysX registry family for writing: '+$family.Nvtweak)}
                    $nvapiWriteKey.SetValue('physxGpuId',$gpuIdBytes,[Microsoft.Win32.RegistryValueKind]::Binary)
                    $nvtweakWriteKey.SetValue('NvCplPhysxAuto',[int]1,[Microsoft.Win32.RegistryValueKind]::DWord)
                    $nvapiWriteKey.Flush();$nvtweakWriteKey.Flush()
                    $actualGpuId=$nvapiWriteKey.GetValue('physxGpuId',$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    $actualAuto=$nvtweakWriteKey.GetValue('NvCplPhysxAuto',$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    if($actualGpuId -isnot [byte[]] -or $actualGpuId.Length -ne 4 -or [BitConverter]::ToUInt32($actualGpuId,0) -ne $recommendedGpuId){throw ('NVIDIA PhysX GPU ID did not match the requested GPU ID after write at '+$family.Nvapi)}
                    if($actualAuto -ne 1){throw ('NVIDIA PhysX Auto-select flag did not read back as 1 at '+$family.Nvtweak)}
                } finally {$nvapiWriteKey.Dispose();$nvtweakWriteKey.Dispose()}
            }
        } catch {
            $writeFailure=$_.Exception.Message
            $rollbackErrors=@()
            foreach($snapshot in $snapshots){
                $family=$snapshot.Family
                $nvapiWriteKey=$null;$nvtweakWriteKey=$null
                try {
                    $nvapiWriteKey=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($family.Nvapi,$true)
                    $nvtweakWriteKey=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($family.Nvtweak,$true)
                    try {
                        if($nvapiWriteKey){if($snapshot.HadGpuId){$nvapiWriteKey.SetValue('physxGpuId',$snapshot.PreviousGpuId,$snapshot.PreviousGpuKind)}else{$nvapiWriteKey.DeleteValue('physxGpuId',$false)};$nvapiWriteKey.Flush()}
                        if($nvtweakWriteKey){if($snapshot.HadAuto){$nvtweakWriteKey.SetValue('NvCplPhysxAuto',$snapshot.PreviousAuto,$snapshot.PreviousAutoKind)}else{$nvtweakWriteKey.DeleteValue('NvCplPhysxAuto',$false)};$nvtweakWriteKey.Flush()}
                    } finally {if($nvapiWriteKey){$nvapiWriteKey.Dispose()};if($nvtweakWriteKey){$nvtweakWriteKey.Dispose()}}
                    if(-not $snapshot.HadNvapiKey){[Microsoft.Win32.Registry]::LocalMachine.DeleteSubKey($family.Nvapi,$false)}
                    if(-not $snapshot.HadNvtweakKey){[Microsoft.Win32.Registry]::LocalMachine.DeleteSubKey($family.Nvtweak,$false)}
                } catch {$rollbackErrors+=,($family.Nvtweak+': '+$_.Exception.Message)}
            }
            if($rollbackErrors.Count -gt 0){
                throw ('PhysX registry update failed: '+$writeFailure+' Rollback errors: '+($rollbackErrors -join '; '))
            }
            throw ('PhysX registry update failed; original values were restored: '+$writeFailure)
        }
        $verifiedPaths=@($snapshots | ForEach-Object {$_.Family.Nvapi+'\physxGpuId and '+$_.Family.Nvtweak+'\NvCplPhysxAuto'}) -join '; '
        $message='PhysX GPU ID='+$recommendedGpuId+' and Auto-select flag=1 written and read back across NVIDIA registry families via '+$nvapiRoute+': '+$verifiedPaths+'. '+$nvapiReport
    [IO.File]::WriteAllText($ResultPath,"APPLIED`r`n$message",[Text.Encoding]::UTF8)
    exit 0
} catch {
    [IO.File]::WriteAllText($ResultPath,"FAILED`r`n$($_.Exception.Message)",[Text.Encoding]::UTF8)
    exit 1
}
'@
    try {
        [IO.File]::WriteAllText($helperPath,$helper,[Text.Encoding]::UTF8)
        $arguments='-NoProfile -ExecutionPolicy Bypass -File "'+$helperPath+'" -ResultPath "'+$resultPath+'"'
        $isAdmin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $start=@{FilePath='powershell.exe';ArgumentList=$arguments;PassThru=$true;WindowStyle='Hidden';ErrorAction='Stop'}
        if(-not $isAdmin){$start.Verb='RunAs'}
        $process=Start-Process @start
        if(-not $process.WaitForExit(30000)){
            try{$process.Kill()}catch{}
            throw 'The elevated NVIDIA PhysX helper timed out after 30 seconds.'
        }
        if(-not (Test-Path -LiteralPath $resultPath -PathType Leaf)){
            throw "The NVIDIA PhysX helper exited with code $($process.ExitCode) without a result."
        }
        $result=[IO.File]::ReadAllText($resultPath,[Text.Encoding]::UTF8).Trim()
        if($result -notmatch '^APPLIED\r?\n'){
            throw (($result -replace '^FAILED\r?\n','') -replace '\s+$','')
        }
        return $result -replace '^APPLIED\r?\n',''
    } catch {
        throw ('NVIDIA PhysX Auto-select was not applied: '+$_.Exception.Message)
    } finally {
        Remove-Item -LiteralPath $helperPath,$resultPath -Force -ErrorAction SilentlyContinue
    }
}

function Apply-NvidiaDesktopColorSettings {
    $runName=if($script:StepScope){$script:StepScope.Run}elseif($script:ActiveRunName){$script:ActiveRunName}else{'Manual desktop color'}
    if ("FabDisplayColorNative" -as [type]) {
        try {
            $colorReport = ""
            $colorOk = [FabDisplayColorNative]::TrySetDisplay1NeutralColorSettings([ref]$colorReport)
            if ($colorOk) {
                foreach($colorSetting in @(
                    @{Name='Desktop brightness';Requested='50% (neutral equivalent)'},
                    @{Name='Desktop contrast';Requested='50% (neutral equivalent)'},
                    @{Name='Desktop gamma';Requested='1.00 (neutral equivalent)'}
                )){
                    Set-RunOutcome -Run $runName -Setting $colorSetting.Name -Requested $colorSetting.Requested -Target 'NVIDIA primary display / Windows gamma-ramp fallback' -Status APPLIED -Actual 'Neutral value read-back verified' -Detail $colorReport
                }
                Write-Log $colorReport
            } else {
                foreach($colorSetting in @(
                    @{Name='Desktop brightness';Requested='50% (neutral equivalent)'},
                    @{Name='Desktop contrast';Requested='50% (neutral equivalent)'},
                    @{Name='Desktop gamma';Requested='1.00 (neutral equivalent)'}
                )){
                    Set-RunOutcome -Run $runName -Setting $colorSetting.Name -Requested $colorSetting.Requested -Target 'NVIDIA primary display / Windows gamma-ramp fallback' -Status FAILED -Detail $colorReport
                }
                Write-Log ("Neutral desktop color ramp was not applied: "+$colorReport) "WARN"
            }
        } catch {
            foreach($colorSetting in @(
                @{Name='Desktop brightness';Requested='50% (neutral equivalent)'},
                @{Name='Desktop contrast';Requested='50% (neutral equivalent)'},
                @{Name='Desktop gamma';Requested='1.00 (neutral equivalent)'}
            )){
                Set-RunOutcome -Run $runName -Setting $colorSetting.Name -Requested $colorSetting.Requested -Target 'NVIDIA primary display / Windows gamma-ramp fallback' -Status FAILED -Detail $_.Exception.Message
            }
            Write-Log "Neutral desktop color ramp apply was not verified: $($_.Exception.Message)" "WARN"
        }
    } else {
        foreach($colorSetting in @(
            @{Name='Desktop brightness';Requested='50% (neutral equivalent)'},
            @{Name='Desktop contrast';Requested='50% (neutral equivalent)'},
            @{Name='Desktop gamma';Requested='1.00 (neutral equivalent)'}
        )){
            Set-RunOutcome -Run $runName -Setting $colorSetting.Name -Requested $colorSetting.Requested -Target 'NVIDIA primary display / Windows gamma-ramp fallback' -Status SKIPPED -Detail 'Windows display color helper is unavailable.'
        }
        Write-Log "Neutral desktop color ramp skipped because the Windows display color helper is unavailable." "WARN"
    }

}

function Apply-NvidiaGamingSettings {
    param(
        [ValidateRange(640,7680)][int]$Width = 1920,
        [ValidateRange(480,4320)][int]$Height = 1080,
        [ValidateRange(30,600)][int]$RefreshHz = 360,
        [ValidateRange(0,100)][int]$Vibrance = 75,
        [ValidateRange(0,359)][int]$Hue = 359,
        [ValidateSet(2,3,5)][int]$ScalingMode = 2
    )
    $runName=if($script:StepScope){$script:StepScope.Run}elseif($script:ActiveRunName){$script:ActiveRunName}else{'Manual NVIDIA'}
    $hueDescription=if($Hue -lt 0){'driver default'}else{"${Hue} degrees"}
    Write-Log "NVIDIA gaming-settings apply started (profile resolution: ${Width}x${Height}; highest advertised refresh; configured refresh ${RefreshHz}Hz; vibrance ${Vibrance}%; hue $hueDescription; applying neutral desktop color settings)."
    $compat=$null
    try{$compat=Write-NvidiaCompatibilityScan -Width $Width -Height $Height -RefreshHz $RefreshHz}
    catch{Write-Log ("NVIDIA preflight unavailable: "+$_.Exception.Message) "WARN"}

    Write-Log "Profile display apply: selecting the highest advertised refresh at ${Width}x${Height}; if unavailable, keep current resolution and select its highest refresh."
    if($null -eq $compat){
        Write-Log "Display resolution/refresh skipped because the compatibility preflight did not complete." "WARN"
        Set-RunOutcome -Run $runName -Setting 'Windows display mode' -Requested "${Width}x${Height} @ highest advertised Hz" -Target 'DISPLAY1' -Status SKIPPED -Detail 'Display capability preflight did not complete.'
    }elseif(-not $compat.DisplayHelper){
        Write-Log "Display resolution/refresh skipped because Windows mode enumeration is unavailable." "WARN"
        Set-RunOutcome -Run $runName -Setting 'Windows display mode' -Requested "${Width}x${Height} @ highest advertised Hz" -Target 'DISPLAY1' -Status SKIPPED -Detail 'Windows display-mode enumeration is unavailable.'
    }elseif ("FabDisplayNative" -as [type]) {
        try {
            $displayReport = ""
            $displayOk = [FabDisplayNative]::TrySetDisplayMode($Width, $Height, $RefreshHz, [ref]$displayReport)
            if ($displayOk) {
                $displayStatus=if($displayReport -match 'preferred resolution unavailable'){'FALLBACK'}else{'APPLIED'}
                $displayActual=if($displayReport -match '(\d+x\d+ @\d+Hz)'){$Matches[1]}else{$displayReport}
                Set-RunOutcome -Run $runName -Setting 'Windows display mode' -Requested "${Width}x${Height} @ highest advertised Hz (profile hint ${RefreshHz} Hz)" -Target 'DISPLAY1' -Status $displayStatus -Actual $displayActual -Detail $displayReport
                if($displayReport -match 'preferred resolution unavailable'){
                    Write-Log $displayReport "WARN"
                }else{
                    Write-Log $displayReport
                }
            } else {
                Set-RunOutcome -Run $runName -Setting 'Windows display mode' -Requested "${Width}x${Height} @ highest advertised Hz" -Target 'DISPLAY1' -Status FAILED -Actual $displayReport -Detail 'Display mode change was not verified.'
                Write-Log $displayReport "WARN"
            }
        } catch {
            Set-RunOutcome -Run $runName -Setting 'Windows display mode' -Requested "${Width}x${Height} @ highest advertised Hz" -Target 'DISPLAY1' -Status FAILED -Detail $_.Exception.Message
            Write-Log "Display resolution/refresh was not applied: $($_.Exception.Message)" "WARN"
        }
    }else{
        Set-RunOutcome -Run $runName -Setting 'Windows display mode' -Requested "${Width}x${Height} @ highest advertised Hz" -Target 'DISPLAY1' -Status SKIPPED -Detail 'Display-mode helper is unavailable.'
    }


    $gSyncFeatureVerified=$false
    if($null -eq $compat -or -not $compat.NVAPI -or -not ("FabNvApi" -as [type])){
        Write-Log "NVIDIA settings skipped because the NVAPI capability preflight did not succeed." "WARN"
        foreach($setting in @('Digital Vibrance','Hue','NVIDIA global 3D/power/G-SYNC profile','CS2 Low Latency Mode','GPU scaling mode')){
            $requested=if($setting -eq 'CS2 Low Latency Mode'){'Ultra'}else{'Profile value'}
            Set-RunOutcome -Run $runName -Setting $setting -Requested $requested -Target 'NVIDIA display/driver' -Status SKIPPED -Detail 'NVAPI capability preflight did not succeed.'
        }
    }else{
        if(-not $compat.Vibrance){
            Write-Log "Digital Vibrance skipped: neither the extended nor legacy driver interface passed its read-only capability check." "WARN"
            Set-RunOutcome -Run $runName -Setting 'Digital Vibrance' -Requested ("${Vibrance}%") -Target 'NVIDIA display associated with DISPLAY1' -Status SKIPPED -Detail 'No supported DVC query interface.'
        }else{
            try {
                $vibranceReport = ""
                $vibranceOk = [FabNvApi]::TrySetDigitalVibrance($Vibrance, [ref]$vibranceReport)
                $vibranceState=if(-not $vibranceOk){'FAILED'}elseif($vibranceReport -match '^Extended Digital Vibrance interface failed'){'FALLBACK'}else{'APPLIED'}
                $vibranceActual=if($vibranceReport -match '(?:at |level )(\d+)(?:%| \()'){$Matches[1]+'%'}else{$vibranceReport}
                Set-RunOutcome -Run $runName -Setting 'Digital Vibrance' -Requested ("${Vibrance}%") -Target 'NVIDIA display associated with DISPLAY1' -Status $vibranceState -Actual $vibranceActual -Detail $vibranceReport
                if ($vibranceOk) {
                    Write-Log $vibranceReport
                } else {
                    Write-Log ("Digital Vibrance was detected, but apply was not verified: "+$vibranceReport) "WARN"
                }
            } catch {
                Set-RunOutcome -Run $runName -Setting 'Digital Vibrance' -Requested ("${Vibrance}%") -Target 'NVIDIA display associated with DISPLAY1' -Status FAILED -Detail $_.Exception.Message
                Write-Log "Digital Vibrance apply was not verified: $($_.Exception.Message)" "WARN"
            }
        }

        if(-not $compat.Hue){
            Write-Log "Hue skipped: the current driver/display did not pass its read-only Hue capability check." "WARN"
            Set-RunOutcome -Run $runName -Setting 'Hue' -Requested $(if($Hue -lt 0){'driver default'}else{"${Hue} degrees"}) -Target 'NVIDIA display associated with DISPLAY1' -Status SKIPPED -Detail 'Hue query/set capability is unavailable.'
        }else{
            try {
                $hueReport = ""
                $hueOk = [FabNvApi]::TrySetHueAngle($Hue, [ref]$hueReport)
                Set-RunOutcome -Run $runName -Setting 'Hue' -Requested $(if($Hue -lt 0){'driver default'}else{"${Hue} degrees"}) -Target 'NVIDIA display associated with DISPLAY1' -Status $(if($hueOk){'APPLIED'}else{'FAILED'}) -Actual $hueReport -Detail $hueReport
                if ($hueOk) { Write-Log $hueReport }
                else { Write-Log ("Hue was detected, but apply was not verified: "+$hueReport) "WARN" }
            } catch {
                Set-RunOutcome -Run $runName -Setting 'Hue' -Requested $(if($Hue -lt 0){'driver default'}else{"${Hue} degrees"}) -Target 'NVIDIA display associated with DISPLAY1' -Status FAILED -Detail $_.Exception.Message
                Write-Log "Hue apply was not verified: $($_.Exception.Message)" "WARN"
            }
        }

        if(-not $compat.DriverProfile){
            Write-Log "Global 3D, power, and G-SYNC driver-profile settings skipped: DRS profile read/save capability is unavailable." "WARN"
            Set-RunOutcome -Run $runName -Setting 'NVIDIA global 3D/power/G-SYNC profile' -Requested 'Performance values; Prefer maximum performance; G-SYNC flags off' -Target 'Global NVIDIA driver profile' -Status SKIPPED -Detail 'DRS read/save capability is unavailable.'
        }else{
            try {
                $performanceReport = ""
                $performanceOk = [FabNvApi]::TryApplyPerformanceProfile([ref]$performanceReport)
                $gSyncFeatureVerified=$performanceReport -match '(?m)^INFO: Verified G-SYNC global feature = off\.$'
                Set-RunOutcome -Run $runName -Setting 'NVIDIA global 3D/power/G-SYNC profile' -Requested 'Performance values; Prefer maximum performance; G-SYNC flags off' -Target 'Global NVIDIA driver profile' -Status $(if($performanceOk){'APPLIED'}else{'FALLBACK'}) -Actual $performanceReport -Detail 'Individual verified and skipped driver flags are included in the detailed result.'
                foreach ($performanceLine in ($performanceReport -split "\r?\n")) {
                    if (-not [string]::IsNullOrWhiteSpace($performanceLine)) {
                        if ($performanceLine.StartsWith("ERROR:")) {
                            Write-Log $performanceLine.Substring(6).Trim() "WARN"
                        } elseif ($performanceLine.StartsWith("WARN:")) {
                            Write-Log $performanceLine.Substring(5).Trim() "WARN"
                        } else {
                            Write-Log $performanceLine.Substring(5).Trim()
                        }
                    }
                }
                if (-not $performanceOk) {
                    Write-Log "Some NVIDIA global 3D/power/G-SYNC-off driver profile settings were unavailable or not verified. See DRS lines." "WARN"
                }
            } catch {
                Set-RunOutcome -Run $runName -Setting 'NVIDIA global 3D/power/G-SYNC profile' -Requested 'Performance values; Prefer maximum performance; G-SYNC flags off' -Target 'Global NVIDIA driver profile' -Status FAILED -Detail $_.Exception.Message
                Write-Log "Global 3D/power/G-SYNC driver-profile settings were not applied: $($_.Exception.Message)" "WARN"
            }
        }

        try{
            $lowLatencyReport=Set-CafeCs2DriverLowLatencyUltra
            Write-Log $lowLatencyReport
            Set-RunOutcome -Run $runName -Setting 'CS2 Low Latency Mode' -Requested 'Ultra' -Target 'NVIDIA profile associated with cs2.exe' -Status APPLIED -Actual 'Ultra; persisted NVAPI values read back' -Detail $lowLatencyReport
        }catch{
            Write-Log $_.Exception.Message 'WARN'
            Set-RunOutcome -Run $runName -Setting 'CS2 Low Latency Mode' -Requested 'Ultra' -Target 'NVIDIA profile associated with cs2.exe' -Status FAILED -Detail $_.Exception.Message
        }

        $scalingName=switch($ScalingMode){2{'Stretch to fill'}3{'Center without scaling'}5{'Keep aspect ratio'}}
        $scalingTarget='NVIDIA display associated with Windows DISPLAY1'
        $scalingRequest="$scalingName (NVAPI mode $ScalingMode)"
        if(-not $compat.GpuScaling){
            $scalingDetail='Read-only GPU scaling capability check failed; no mode change was attempted.'
            Write-Log ("NVIDIA scaling | profile=$runName | requested=$scalingRequest | target=$scalingTarget | status=SKIPPED | detail=$scalingDetail") 'WARN'
            Set-RunOutcome -Run $runName -Setting 'GPU scaling mode' -Requested $scalingRequest -Target $scalingTarget -Status SKIPPED -Detail $scalingDetail
        }else{
            try {
                $scalingReport = ""
                $scalingOk = [FabNvApi]::TrySetGpuScalingMode($ScalingMode, [ref]$scalingReport)
                $scalingStatus=if($scalingOk){'APPLIED'}else{'FAILED'}
                if($scalingOk -and $scalingReport -match 'matched Windows GDI-primary display because DISPLAY1 name could not be mapped'){$scalingStatus='FALLBACK'}
                Write-Log ("NVIDIA scaling | profile=$runName | requested=$scalingRequest | target=$scalingTarget | status=$scalingStatus | result=$scalingReport") $(if($scalingOk){'INFO'}else{'WARN'})
                Set-RunOutcome -Run $runName -Setting 'GPU scaling mode' -Requested $scalingRequest -Target $scalingTarget -Status $scalingStatus -Actual $scalingReport -Detail $scalingReport
            } catch {
                $scalingDetail=$_.Exception.Message
                Write-Log ("NVIDIA scaling | profile=$runName | requested=$scalingRequest | target=$scalingTarget | status=FAILED | detail=$scalingDetail") 'WARN'
                Set-RunOutcome -Run $runName -Setting 'GPU scaling mode' -Requested $scalingRequest -Target $scalingTarget -Status FAILED -Detail $scalingDetail
            }
        }
    }

    Write-Log "NVIDIA Performance-equivalent values were requested through the global driver profile; select the actual preview slider manually if the radio control must also show Performance."
    try {
        $physxReport=Set-CafePhysxAutoSelect
        $physxDetail=$physxReport+' Registry read-back confirms the request was written, but does not confirm the active NVIDIA Control Panel selection.'
        Write-Log ("NVIDIA PhysX | profile=$runName | requested=Auto-select | target=NVIDIA Control Panel > Configure Surround, PhysX | status=UNVERIFIED | result=$physxDetail") 'WARN'
        Set-RunOutcome -Run $runName -Setting 'PhysX processor' -Requested 'Auto-select (recommended)' -Target 'NVIDIA Control Panel > Configure Surround, PhysX' -Status UNVERIFIED -Actual 'PhysX GPU ID and Auto-select flag read back; active selection unknown' -Detail $physxDetail
    } catch {
        $physxDetail=$_.Exception.Message
        Write-Log ("NVIDIA PhysX | profile=$runName | requested=Auto-select | target=NVIDIA driver PhysX configuration | status=FAILED | detail=$physxDetail") 'WARN'
        Set-RunOutcome -Run $runName -Setting 'PhysX processor' -Requested 'Auto-select (recommended)' -Target 'NVIDIA Control Panel > Configure Surround, PhysX' -Status FAILED -Detail $physxDetail
    }
    Write-Log "Still manual: Adjust desktop size and position -> enable override scaling mode set by games and programs."
    Set-RunOutcome -Run $runName -Setting 'Scaling override checkbox' -Requested 'Enabled' -Target 'NVIDIA Control Panel > Adjust desktop size and position' -Status SKIPPED -Detail 'No reliable supported launcher setter; manual change remains required.'
    if($gSyncFeatureVerified){
        Write-Log "G-SYNC is Off in the NVIDIA driver profile and its saved value was verified."
        Set-RunOutcome -Run $runName -Setting 'G-SYNC Control Panel checkbox' -Requested 'Off' -Target 'NVIDIA Control Panel > Set up G-SYNC' -Status APPLIED -Actual 'Off; global G-SYNC feature flag persisted and verified' -Detail 'The driver flag was read back Off; on this workstation that controls the Control Panel G-SYNC state. The checkbox UI is not automated.'
    }else{
        Write-Log "G-SYNC global driver-profile feature was not verified Off; the Control Panel checkbox state is unknown." "WARN"
        Set-RunOutcome -Run $runName -Setting 'G-SYNC Control Panel checkbox' -Requested 'Off' -Target 'NVIDIA Control Panel > Set up G-SYNC' -Status SKIPPED -Detail 'The global G-SYNC feature flag did not read back as Off; Control Panel state was not confirmed.'
    }
    Write-Log "Opening NVIDIA Control Panel. Confirm the PhysX processor dropdown shows Auto-select; the launcher cannot verify that selection. Also check the scaling override checkbox manually." "INFO"
    Open-NvidiaControlPanel
}

function Open-GHub {
    Launch-App -Name "Logitech G HUB" -Paths @(
        "$env:ProgramFiles\LGHUB\lghub.exe",
        "$env:ProgramFiles\LGHUB\lghub_system_tray.exe"
    )
}

function Get-SteamLibraryCachePath {
    if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) { return $null }
    return (Join-Path $env:LOCALAPPDATA 'CafeLauncher\steam-library-cache.json')
}

function Read-SteamLibraryCache {
    $cachePath=Get-SteamLibraryCachePath
    if(-not $cachePath -or -not (Test-Path -LiteralPath $cachePath -PathType Leaf)){return @()}
    try{
        $item=Get-Item -LiteralPath $cachePath -ErrorAction Stop
        if($item.Length -gt 65536){throw 'cache is too large'}
        $cache=Get-Content -LiteralPath $cachePath -Raw -ErrorAction Stop|ConvertFrom-Json -ErrorAction Stop
        if([int]$cache.SchemaVersion -ne 1 -or @($cache.Libraries).Count -gt 64){throw 'cache schema or entry count is invalid'}
        $valid=New-Object 'System.Collections.Generic.List[string]'
        foreach($entry in @($cache.Libraries)){
            $path=[string]$entry
            if([string]::IsNullOrWhiteSpace($path) -or $path -notmatch '^[A-Za-z]:\\'){continue}
            $apps=Join-Path $path 'steamapps'
            if((Test-Path -LiteralPath $path -PathType Container) -and
               (Test-Path -LiteralPath $apps -PathType Container) -and
               -not $valid.Contains($path)){$valid.Add($path)}
        }
        return $valid.ToArray()
    }catch{
        Write-Log ("Ignoring invalid Steam library cache: "+$_.Exception.Message) 'WARN'
        return @()
    }
}

function Write-SteamLibraryCache {
    param([string[]]$Libraries)
    $cachePath=Get-SteamLibraryCachePath
    if(-not $cachePath){return}
    $temporary=$null
    try{
        $directory=Split-Path -Parent $cachePath
        if(-not (Test-Path -LiteralPath $directory -PathType Container)){
            [void](New-Item -ItemType Directory -Path $directory -Force -ErrorAction Stop)
        }
        $unique=@($Libraries|Where-Object{$_}|Select-Object -Unique|Select-Object -First 64)
        $json=@{SchemaVersion=1;UpdatedUtc=[DateTime]::UtcNow.ToString('o');Libraries=$unique}|ConvertTo-Json -Depth 3
        $temporary=$cachePath+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
        [IO.File]::WriteAllText($temporary,$json,(New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $temporary -Destination $cachePath -Force -ErrorAction Stop
    }catch{
        Write-Log ("Could not refresh Steam library cache: "+$_.Exception.Message) 'WARN'
    }finally{
        if($temporary -and (Test-Path -LiteralPath $temporary -PathType Leaf)){
            Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-SteamLibraryRoots {
    $steamInstalls = New-Object 'System.Collections.Generic.List[string]'
    $libraryRoots = New-Object 'System.Collections.Generic.List[string]'
    $seenSteam = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $seenLibrary = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    $cachedRoots=@(Read-SteamLibraryCache)
    foreach($cachedRoot in $cachedRoots){
        if($seenLibrary.Add($cachedRoot)){$libraryRoots.Add($cachedRoot)}
    }
    if($cachedRoots.Count){Write-Log ("Revalidated "+$cachedRoots.Count+' Steam library path(s) from the local cache.')}

    $registryKeys = @(
        'HKCU:\Software\Valve\Steam',
        'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam',
        'HKLM:\SOFTWARE\Valve\Steam'
    )
    $guessSteam = @(
        "${env:ProgramFiles(x86)}\Steam",
        "$env:ProgramFiles\Steam",
        "${env:LOCALAPPDATA}\Steam",
        "${env:SystemDrive}\Steam"
    )
    foreach ($key in $registryKeys) {
        try {
            $props = Get-ItemProperty -LiteralPath $key -ErrorAction Stop
            foreach ($name in @('SteamPath', 'InstallPath', 'SteamExe')) {
                $value = $props.$name
                if (-not [string]::IsNullOrWhiteSpace($value)) {
                    if ($name -eq 'SteamExe') { $value = Split-Path -Parent $value }
                    $guessSteam += $value
                }
            }
        } catch {}
    }

    try {
        $steamProcesses = Get-Process -Name 'steam' -ErrorAction SilentlyContinue
        foreach ($steamProcess in $steamProcesses) {
            if ($steamProcess.Path) { $guessSteam += (Split-Path -Parent $steamProcess.Path) }
        }
    } catch {}

    foreach ($drive in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        if(($drive.DisplayRoot -and [string]$drive.DisplayRoot -match '^\\\\') -or
           ([string]$drive.Root -match '^\\\\')){continue}
        foreach ($folderName in @('SteamLibrary', 'Steam', 'Games\SteamLibrary', 'Games\Steam')) {
            $guessSteam += (Join-Path $drive.Root $folderName)
        }
    }

    foreach ($steamRoot in $guessSteam) {
        if ([string]::IsNullOrWhiteSpace($steamRoot)) { continue }
        $steamRoot = $steamRoot.Replace('/', '\').TrimEnd('\')
        if ((Test-Path -LiteralPath $steamRoot -PathType Container) -and $seenSteam.Add($steamRoot)) {
            $steamInstalls.Add($steamRoot)
        }
    }

    foreach ($steamRoot in $steamInstalls) {
        if ($seenLibrary.Add($steamRoot)) { $libraryRoots.Add($steamRoot) }
        $vdf = Join-Path $steamRoot 'steamapps\libraryfolders.vdf'
        if (-not (Test-Path -LiteralPath $vdf -PathType Leaf)) { continue }
        try {
            $raw = Get-Content -LiteralPath $vdf -Raw -ErrorAction Stop
            $matches = [regex]::Matches($raw, '(?m)^\s*"(?:path|\d+)"\s+"([^"\r\n]+)"')
            foreach ($match in $matches) {
                $root = $match.Groups[1].Value.Replace('\\', '\').Replace('/', '\').TrimEnd('\')
                if ($root -match '^[A-Za-z]:\\' -and
                    (Test-Path -LiteralPath $root -PathType Container) -and
                    $seenLibrary.Add($root)) {
                    $libraryRoots.Add($root)
                }
            }
        } catch {
            Write-Log "Could not read Steam library file $vdf`: $($_.Exception.Message)" "WARN"
        }
    }

    Write-SteamLibraryCache -Libraries $libraryRoots.ToArray()
    return $libraryRoots.ToArray()
}

function Find-CS2ConfigInsideInstall {
    param([Parameter(Mandatory=$true)][string]$InstallRoot)
    $root=[IO.Path]::GetFullPath($InstallRoot).TrimEnd('\')
    $queue=New-Object 'System.Collections.Generic.Queue[object]'
    $queue.Enqueue([pscustomobject]@{Path=$root;Depth=0})
    $visited=0
    $maxDirectories=1200
    $maxDepth=8
    while($queue.Count -gt 0 -and $visited -lt $maxDirectories){
        $current=$queue.Dequeue();$visited++
        if($current.Depth -ge $maxDepth){continue}
        try{$children=@(Get-ChildItem -LiteralPath $current.Path -Directory -Force -ErrorAction Stop)}catch{continue}
        foreach($child in $children){
            if(($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){continue}
            if($child.Name -ieq 'cfg' -and $child.Parent.Name -ieq 'csgo' -and $child.Parent.Parent.Name -ieq 'game'){
                $candidate=[IO.Path]::GetFullPath($child.FullName)
                if($candidate.StartsWith($root+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)){
                    Write-Log ("Found CS2 cfg folder by bounded search inside confirmed install: "+$candidate) 'WARN'
                    return $candidate
                }
            }
            if($visited+$queue.Count -lt $maxDirectories){$queue.Enqueue([pscustomobject]@{Path=$child.FullName;Depth=($current.Depth+1)})}
        }
    }
    if($visited -ge $maxDirectories){Write-Log ("Bounded CS2 folder search stopped after "+$maxDirectories+' directories.') 'WARN'}
    return $null
}

function Get-CS2InstallFromManifest {
    param([Parameter(Mandatory=$true)][string]$LibraryRoot)
    $manifestPath=Join-Path $LibraryRoot 'steamapps\appmanifest_730.acf'
    if(-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)){return $null}
    try{
        $manifest=Get-Item -LiteralPath $manifestPath -ErrorAction Stop
        if($manifest.Length -lt 1 -or $manifest.Length -gt 262144){throw 'manifest size is unexpected'}
        $text=[IO.File]::ReadAllText($manifestPath)
        $appIdMatch=[regex]::Match($text,'(?im)^\s*"appid"\s+"(\d+)"\s*$')
        $installMatch=[regex]::Match($text,'(?im)^\s*"installdir"\s+"([^"\r\n]+)"\s*$')
        if(-not $appIdMatch.Success -or $appIdMatch.Groups[1].Value -cne '730'){
            throw 'manifest appid is missing or is not 730'
        }
        if(-not $installMatch.Success){throw 'manifest installdir is missing'}
        $installDir=$installMatch.Groups[1].Value
        if($installDir -notmatch '^[A-Za-z0-9 _.-]{1,120}$' -or $installDir -in @('.','..')){
            throw 'manifest installdir is not a safe folder name'
        }
        $common=Join-Path (Join-Path $LibraryRoot 'steamapps') 'common'
        $installRoot=[IO.Path]::GetFullPath((Join-Path $common $installDir)).TrimEnd('\')
        $commonPrefix=[IO.Path]::GetFullPath($common).TrimEnd('\')+[IO.Path]::DirectorySeparatorChar
        if(-not $installRoot.StartsWith($commonPrefix,[StringComparison]::OrdinalIgnoreCase)){
            throw 'manifest install path is outside this Steam library'
        }
        $gameRoot=Join-Path $installRoot 'game'
        $csgoRoot=Join-Path $gameRoot 'csgo'
        $binRoot=Join-Path $gameRoot 'bin'
        if(-not (Test-Path -LiteralPath $gameRoot -PathType Container) -or
           -not (Test-Path -LiteralPath $csgoRoot -PathType Container) -or
           -not (Test-Path -LiteralPath $binRoot -PathType Container)){
            throw 'expected CS2 game, game\csgo, or game\bin folder is missing'
        }
        $cfg=Join-Path $csgoRoot 'cfg'
        if(-not (Test-Path -LiteralPath $cfg -PathType Container)){
            $cfg=Find-CS2ConfigInsideInstall -InstallRoot $installRoot
        }
        if(-not $cfg){throw 'CS2 config folder was not found inside the confirmed install'}
        Write-Log ("Validated CS2 app 730 manifest "+$manifestPath+"; install="+$installRoot+"; cfg="+$cfg)
        return [pscustomobject]@{LibraryRoot=$LibraryRoot;InstallRoot=$installRoot;ManifestPath=$manifestPath;ConfigPath=$cfg}
    }catch{
        Write-Log ("Rejected CS2 install metadata in "+$manifestPath+": "+$_.Exception.Message) 'WARN'
        return $null
    }
}

function Find-CS2ConfigFolder {
    param([switch]$NoPrompt,[string[]]$LibraryRoots)
    $roots = if($PSBoundParameters.ContainsKey('LibraryRoots')){,@($LibraryRoots)}else{,@(Get-SteamLibraryRoots)}
    Write-Log "Searching $($roots.Count) Steam library location(s) for a validated CS2 app 730 install."
    $installs=New-Object 'System.Collections.Generic.List[object]'
    foreach ($root in $roots) {
        $install=Get-CS2InstallFromManifest -LibraryRoot $root
        if($install){$installs.Add($install)}
    }
    if($installs.Count -eq 1){return $installs[0].ConfigPath}
    if($installs.Count -gt 1){
        $paths=@($installs|ForEach-Object{$_.ConfigPath})
        Write-Log ("Multiple validated CS2 installations found; refusing to choose automatically: "+($paths -join '; ')) 'WARN'
    }

    if ($NoPrompt) {
        if($installs.Count -gt 1){Write-Log 'CFG install skipped because the CS2 target is ambiguous. Select the intended cfg folder during an interactive install.' 'WARN'}
        else{Write-Log 'No validated CS2 app 730 installation was found; CFG install skipped. Launch CS2 once or select its cfg folder from the interactive installer.' 'WARN'}
        return $null
    }
    Write-Log 'No unique validated CS2 install was found; asking the user to select the CS2 cfg folder.' 'WARN'
    $pick = New-Object System.Windows.Forms.FolderBrowserDialog
    $pick.Description = 'Select the existing CS2 folder ending in game\csgo\cfg'
    $pick.ShowNewFolderButton = $false
    if ($pick.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
    $selected = $pick.SelectedPath.TrimEnd('\')
    if (-not (Test-Path -LiteralPath $selected -PathType Container) -or
        $selected -notmatch '(?i)\\game\\csgo\\cfg$') {
        throw "Selected path is not an existing CS2 game\csgo\cfg folder: $selected"
    }
    $parent=Split-Path -Parent $selected
    if((Split-Path -Leaf $parent) -ine 'csgo' -or
       (Split-Path -Leaf (Split-Path -Parent $parent)) -ine 'game'){
        throw "Selected path does not have the expected CS2 game\csgo\cfg structure: $selected"
    }
    $confirm=[System.Windows.Forms.MessageBox]::Show(
        "Automatic detection could not select a unique verified install:`n`n$selected`n`nUse this exact folder for the CFG install?",
        'Confirm CS2 config folder',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning)
    if($confirm -ne [System.Windows.Forms.DialogResult]::Yes){return $null}
    Write-Log ("User-selected and confirmed CS2 CFG folder: "+$selected) 'WARN'
    return $selected
}
function Assert-ConfigUrl {
    param([string]$Url)
    $uri = $null
    if (-not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -ne 'https' -or $Url.Length -gt 2048 -or
        (($uri.Host -ne 'raw.githubusercontent.com' -or
          $uri.AbsolutePath -notmatch '^/[^/]+/[^/]+/[^/]+/(?:[^/]+/)*[A-Za-z0-9_-]+\.cfg$') -and
         ($uri.Host -ne 'fabjon-hp.tail681ec9.ts.net' -or $uri.Port -ne 10000 -or
          $uri.AbsolutePath -notmatch '^/v1/cfg/[a-z0-9_-]+\.cfg$'))) {
        throw 'Config URL must be the CafeLauncher backend CFG endpoint or a direct HTTPS raw.githubusercontent.com CFG link.'
    }
}

function Get-CafeCfgFileSha256 {
    param([Parameter(Mandatory=$true)][string]$Path)
    $file=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $stream=[IO.File]::OpenRead($file)
    try{
        $sha=[Security.Cryptography.SHA256]::Create()
        try{return ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-','')}
        finally{$sha.Dispose()}
    }finally{$stream.Dispose()}
}

function Confirm-LocalProfileCfgFallback {
    param([Parameter(Mandatory=$true)][string]$CfgName,[Parameter(Mandatory=$true)][string]$Path,
        [string]$Reason='Backend and GitHub mirror are unavailable.',[int]$Revision=0)
    $hash=(Get-CafeCfgFileSha256 -Path $Path).ToLowerInvariant()
    $revisionText=if($Revision -gt 0){[string]$Revision}else{'unknown'}
    $message=($Reason+"`r`n`r`nUse this local CFG for this action? It may be older than the cloud copy.`r`n`r`n"+
        'File: '+$Path+"`r`nLast verified revision: "+$revisionText+"`r`nSHA-256: "+$hash+"`r`n`r`n"+
        'Choose Yes to continue, or No to cancel.')
    $answer=[System.Windows.Forms.MessageBox]::Show($message,'Confirm local CFG','YesNo','Warning','Button2')
    if($answer -ne [System.Windows.Forms.DialogResult]::Yes){return $false}
    Write-Log ($CfgName+' local CFG fallback explicitly confirmed; path='+$Path+'; revision='+$revisionText+'; sha256='+$hash) 'WARN'
    return $true
}

function Get-ProfileCfgSource {
    param([Parameter(Mandatory=$true)][string]$CfgName,[string]$DownloadUrl='',[switch]$CloudPreferred,$CloudSnapshot,[switch]$UseSnapshotOnly)
    if($CfgName -notmatch '^[a-z0-9_-]+\.cfg$'){throw 'Invalid profile CFG filename.'}
    $launcherDir = Split-Path -Parent $env:CAFE_SCRIPT
    if($CloudPreferred){
        $profileName=($script:GamingProfiles.Keys|Where-Object{[string]$script:GamingProfiles[$_].ConfigFile -ceq $CfgName}|Select-Object -First 1)
        if(-not $profileName){throw ('No profile owns CFG '+$CfgName+'.')}
        $cached=Join-Path $env:LOCALAPPDATA ('CafeLauncher\cfg-cache\'+$CfgName)
        $snapshot=$CloudSnapshot
        $cloudError=''
        if(-not $snapshot -and -not $UseSnapshotOnly){
            try{$snapshot=Get-CafeCloudSnapshot -ProfileName ([string]$profileName)}
            catch{$cloudError=$_.Exception.Message}
        }
        if(-not $snapshot -and $UseSnapshotOnly){$cloudError='No verified profile snapshot is available for this action.'}
        if($snapshot){
            if([int]$snapshot.Revision -lt 1 -or [string]$snapshot.Profile.ProfileName -cne [string]$profileName){
                throw 'The supplied cloud snapshot does not match the selected profile.'
            }
            [void](Get-CafeCS2CfgSensitivity -Content ([string]$snapshot.Cfg))
            try{
                $cacheDir=Split-Path -Parent $cached
                if(-not(Test-Path -LiteralPath $cacheDir)){[void](New-Item -ItemType Directory -Path $cacheDir -Force -ErrorAction Stop)}
                $temporary=Join-Path $cacheDir ($CfgName+'.'+[Guid]::NewGuid().ToString('N')+'.tmp')
                try{
                    [IO.File]::WriteAllText($temporary,[string]$snapshot.Cfg,(New-Object Text.UTF8Encoding($false)))
                    Move-Item -LiteralPath $temporary -Destination $cached -Force -ErrorAction Stop
                }finally{if(Test-Path -LiteralPath $temporary){Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue}}
                Write-Log ($CfgName+' loaded from '+$snapshot.Source+' for installation.')
                return [pscustomobject]@{Type='File';Value=$cached;RememberUrl=$false}
            }catch{
                Write-Log ('Could not cache verified '+$CfgName+'; installing from the same in-memory snapshot: '+$_.Exception.Message) 'WARN'
                return [pscustomobject]@{Type='Content';Value=[string]$snapshot.Cfg;RememberUrl=$false}
            }
        }
        Write-Log ('Backend and GitHub mirror CFG read failed: '+$cloudError) 'WARN'
        $fallbackPath=$null
        if(Test-Path -LiteralPath $cached -PathType Leaf){$fallbackPath=$cached}
        if(-not $fallbackPath -and $launcherDir){$localCfg=Join-Path $launcherDir $CfgName;if(Test-Path -LiteralPath $localCfg -PathType Leaf){$fallbackPath=$localCfg}}
        if($fallbackPath){
            if(-not (Confirm-LocalProfileCfgFallback -CfgName $CfgName -Path $fallbackPath -Reason ('Latest cloud CFG could not be verified. '+$cloudError))){
                throw ('Local '+$CfgName+' fallback was declined.')
            }
            return [pscustomobject]@{Type='File';Value=$fallbackPath;RememberUrl=$false}
        }
        throw ('No verified cloud or local '+$CfgName+' is available. '+$cloudError)
    }
    if ($CloudPreferred -and -not [string]::IsNullOrWhiteSpace($DownloadUrl)) {
        Assert-ConfigUrl $DownloadUrl
        return [pscustomobject]@{ Type='Url'; Value=$DownloadUrl; RememberUrl=$false }
    }
    if($launcherDir){
        $localCfg=Join-Path $launcherDir $CfgName
        if(Test-Path -LiteralPath $localCfg -PathType Leaf){
            Write-Log "Found $CfgName next to launcher: $localCfg"
            return [pscustomobject]@{Type='File';Value=$localCfg;RememberUrl=$false}
        }
    }
    if(-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)){
        $cached=Join-Path $env:LOCALAPPDATA ("CafeLauncher\cfg-cache\$CfgName")
        if(Test-Path -LiteralPath $cached -PathType Leaf){
            Write-Log "Using previously cached $CfgName." 'WARN'
            return [pscustomobject]@{Type='File';Value=$cached;RememberUrl=$false}
        }
    }
    if(-not [string]::IsNullOrWhiteSpace($DownloadUrl)){
        Assert-ConfigUrl $DownloadUrl
        return [pscustomobject]@{Type='Url';Value=$DownloadUrl;RememberUrl=$false}
    }
    Write-Log "No source available for $CfgName. Use its profile download URL or place the CFG beside the launcher." 'WARN'
    return $null
}

function Get-FriendConfigFallback {
    param([string]$CfgName, [string]$CfgDirectory)
    $launcherDir = Split-Path -Parent $env:CAFE_SCRIPT
    $cache = Join-Path $env:LOCALAPPDATA ("CafeLauncher\cfg-cache\$CfgName")
    $candidates=New-Object 'System.Collections.Generic.List[string]'
    $candidates.Add($cache)
    if($launcherDir){$candidates.Add((Join-Path $launcherDir $CfgName))}
    if($CfgDirectory){$candidates.Add((Join-Path $CfgDirectory $CfgName))}
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $null
}

function Install-ProfileCfg {
    param(
        [switch]$Silent,
        [Parameter(Mandatory=$true)][string]$CfgName,
        [string]$DownloadUrl = '',
        [switch]$CloudPreferred,
        $CloudSnapshot,
        [switch]$UseSnapshotOnly,
        [string]$CfgDirectory=''
    )
    if ($CfgName -notmatch '^[A-Za-z0-9_-]+\.cfg$') {
        Write-Log "Unsafe config filename rejected: $CfgName" 'ERROR'
        return
    }
    $downloaded = $null
    $staged = $null
    $cloudDownloaded = $false
    try {
        Write-Log "CS2 config installation started: $CfgName."
        $source = Get-ProfileCfgSource -CfgName $CfgName -DownloadUrl $DownloadUrl -CloudPreferred:$CloudPreferred -CloudSnapshot $CloudSnapshot -UseSnapshotOnly:$UseSnapshotOnly
        if (-not $source) {
            Write-Log "CS2 $CfgName installation cancelled; no file or URL selected." 'WARN'
            return $false
        }

        if($CfgDirectory){
            $cfgDirectory=[IO.Path]::GetFullPath($CfgDirectory)
            if(-not (Test-Path -LiteralPath $cfgDirectory -PathType Container) -or
               $cfgDirectory -notmatch '(?i)\\game\\csgo\\cfg$'){
                throw 'The pinned CS2 config directory is invalid.'
            }
            $currentCfgDirectory=Find-CS2ConfigFolder -NoPrompt:$Silent
            if(-not $currentCfgDirectory -or -not [string]::Equals([IO.Path]::GetFullPath($currentCfgDirectory),$cfgDirectory,[StringComparison]::OrdinalIgnoreCase)){
                throw 'The active CS2 config target changed before the profile CFG could be installed.'
            }
        }else{
            $cfgDirectory = Find-CS2ConfigFolder -NoPrompt:$Silent
        }
        if (-not $cfgDirectory) {
            Write-Log "CS2 $CfgName installation cancelled; no CS2 config folder selected." 'WARN'
            return $false
        }

        if ($source.Type -eq 'Content') {
            $downloaded = Join-Path $env:TEMP ("CafeLauncher-{0}-{1}.cfg" -f [IO.Path]::GetFileNameWithoutExtension($CfgName), [Guid]::NewGuid().ToString('N'))
            [IO.File]::WriteAllText($downloaded,[string]$source.Value,(New-Object Text.UTF8Encoding($false)))
            $sourcePath = $downloaded
            $cloudDownloaded = $true
        } elseif ($source.Type -eq 'Url') {
            $downloaded = Join-Path $env:TEMP ("CafeLauncher-{0}-{1}.cfg" -f [IO.Path]::GetFileNameWithoutExtension($CfgName), [Guid]::NewGuid().ToString('N'))
            Write-Log "Downloading $CfgName from $($source.Value)"
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            try {
                $downloadUri=Add-CafeCacheBust -Uri $source.Value
                Invoke-CafeTimedRequest -Name 'Profile CFG download' -Uri $downloadUri -Request {
                    Invoke-WebRequest -Uri $downloadUri -OutFile $downloaded -Headers @{'Cache-Control'='no-cache'} -UseBasicParsing -TimeoutSec 15 -MaximumRedirection 5 -ErrorAction Stop
                } | Out-Null
                $sourcePath = $downloaded
                $cloudDownloaded = [bool]$CloudPreferred
            } catch {
                if (-not $CloudPreferred) { throw }
                Write-Log "Could not download latest ${CfgName}: $($_.Exception.Message)" 'WARN'
                $sourcePath = Get-FriendConfigFallback -CfgName $CfgName -CfgDirectory $cfgDirectory
                if (-not $sourcePath) {
                    throw "GitHub download unavailable and no cached/local $CfgName exists. Skipping this config; other profile steps can continue."
                }
                Write-Log "Using offline fallback for ${CfgName}: $sourcePath" 'WARN'
                $source = [pscustomobject]@{ Type='File'; Value=$sourcePath; RememberUrl=$false }
            }
        } else {
            $sourcePath = $source.Value
        }

        $fileInfo = Get-Item -LiteralPath $sourcePath -ErrorAction Stop
        if ($fileInfo.Length -lt 1 -or $fileInfo.Length -gt 2097152) {
            throw "$CfgName is empty or larger than 2 MB. Installation stopped."
        }
        $buffer = [IO.File]::ReadAllBytes($sourcePath)
        $firstBytes = [Text.Encoding]::UTF8.GetString($buffer, 0, [Math]::Min($buffer.Length, 300)).TrimStart([char[]]@([char]0xFEFF, [char]32, [char]13, [char]10, [char]9))
        if ($firstBytes -match '(?i)^(<!doctype\s+html|<html\b|\{\s*"(?:message|error)"\s*:)') {
            throw 'The download appears to be a webpage/API error rather than a .cfg file. Use a direct raw-file download URL.'
        }
        if ([Array]::IndexOf($buffer, [byte]0) -ge 0) {
            throw 'The source contains NUL bytes and does not appear to be a plain-text CFG.'
        }

        $cfgSensitivity=Get-CafeCS2CfgSensitivity -Content ([IO.File]::ReadAllText($sourcePath))
        Write-Log "$CfgName sensitivity verified: $cfgSensitivity."

        $dest = Join-Path $cfgDirectory $CfgName
        $expected = (Get-CafeCfgFileSha256 -Path $sourcePath)
        $previousHash = if (Test-Path -LiteralPath $dest -PathType Leaf) {
            (Get-CafeCfgFileSha256 -Path $dest)
        } else { $null }
        if ($previousHash -eq $expected) {
            Write-Log "$CfgName already matches the latest source (no replacement/backup needed)."
        } else {
            $staged = Join-Path $cfgDirectory ("{0}.cafe-{1}.tmp" -f $CfgName, [Guid]::NewGuid().ToString('N'))
            Copy-Item -LiteralPath $sourcePath -Destination $staged -ErrorAction Stop
            if ($previousHash) {
                $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
                $backup = Join-Path $cfgDirectory ("{0}.backup-{1}" -f $CfgName, $stamp)
                Copy-Item -LiteralPath $dest -Destination $backup -ErrorAction Stop
                Write-Log "Backed up previous $CfgName to $backup"
            }
            Copy-Item -LiteralPath $staged -Destination $dest -Force -ErrorAction Stop
        }
        $actual = (Get-CafeCfgFileSha256 -Path $dest)
        if ($expected -ne $actual) { throw 'SHA-256 verification failed: installed file does not match the source.' }

        if ($cloudDownloaded -and $downloaded -and (Test-Path -LiteralPath $downloaded -PathType Leaf)) {
            try {
                $cacheDir = Join-Path $env:LOCALAPPDATA 'CafeLauncher\cfg-cache'
                if (-not (Test-Path -LiteralPath $cacheDir)) { New-Item -ItemType Directory -Path $cacheDir -Force -ErrorAction Stop | Out-Null }
                Copy-Item -LiteralPath $downloaded -Destination (Join-Path $cacheDir $CfgName) -Force -ErrorAction Stop
                Write-Log "Verified cloud $CfgName cached for offline use."
            } catch {
                Write-Log "Could not update offline CFG cache: $($_.Exception.Message)" 'WARN'
            }
        }

        if ($source.Type -eq 'Url' -and $source.RememberUrl) {
            try {
                $savedFile = Join-Path $env:LOCALAPPDATA ('CafeLauncher\{0}_cfg_url.txt' -f [IO.Path]::GetFileNameWithoutExtension($CfgName))
                $savedDir = Split-Path -Parent $savedFile
                if (-not (Test-Path -LiteralPath $savedDir)) { New-Item -ItemType Directory -Path $savedDir -Force -ErrorAction Stop | Out-Null }
                Set-Content -LiteralPath $savedFile -Value $source.Value -Encoding UTF8 -ErrorAction Stop
                Write-Log "Saved config download URL for later use on this PC: $savedFile"
            } catch {
                Write-Log "Installed $CfgName, but could not save the download URL: $($_.Exception.Message)" 'WARN'
            }
        }

        Write-Log "CS2 $CfgName installed and SHA-256 verified: $dest"
        if (-not $Silent) {
            [System.Windows.Forms.MessageBox]::Show(
                "$CfgName installed successfully!`n`n$dest`n`nTo load it in CS2: exec $([IO.Path]::GetFileNameWithoutExtension($CfgName))",
                'Cafe Launcher',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information
            ) | Out-Null
        }
        return $true
    } catch {
        Write-Log "CS2 $CfgName installation failed: $($_.Exception.Message)" 'ERROR'
        if (-not $Silent) {
            [System.Windows.Forms.MessageBox]::Show(
                "Could not install ${CfgName}:`n$($_.Exception.Message)",
                'Cafe Launcher',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            ) | Out-Null
        }
        return $false
    } finally {
        foreach ($temporary in @($downloaded, $staged)) {
            if ($temporary -and (Test-Path -LiteralPath $temporary -PathType Leaf)) {
                try { Remove-Item -LiteralPath $temporary -Force -ErrorAction Stop } catch {}
            }
        }
    }
}

# BEGIN SHARED STEAM PRIMARY LOOKUP (keep identical in cafe.bat and HomeRemote.ps1)
function Test-CafeSteamFastPath([string]$Path) {
    # Only probe normal fixed-drive Steam executables in the long-running
    # runspace. Leave unusual installs to the existing timeout-bounded worker.
    if($Path -notmatch '^[A-Za-z]:[\\/].+[\\/]steam\.exe\z'){return $false}
    try{
        $full=[IO.Path]::GetFullPath($Path)
        if(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($full))).DriveType -ne [IO.DriveType]::Fixed){return $false}
        # Check ancestors from the root before touching the target; a junction
        # can lead to a slow or unavailable volume despite a fixed drive letter.
        $root=[IO.Path]::GetPathRoot($full)
        $parent=$root
        $parts=@($full.Substring($root.Length).Split([char]92))
        for($i=0;$i -lt $parts.Count-1;$i++){
            $parent=[IO.Path]::Combine($parent,$parts[$i])
            $item=Get-Item -LiteralPath $parent -Force -ErrorAction Stop
            if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){return $false}
        }
        $file=Get-Item -LiteralPath $full -Force -ErrorAction Stop
        if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){return $false}
        return $true
    }catch{return $false}
}

function Get-CafeSteamPrimaryCandidates {
    param([switch]$LocalOnly)
    $candidates=New-Object 'System.Collections.Generic.List[string]'
    # Prefer the client whose ActiveProcess registry value supplied the user ID.
    # This avoids pairing an active account with another stale Steam install.
    try{
        foreach($process in @(Get-Process -Name 'steam' -ErrorAction Stop)){
            if($LocalOnly){
                if(Test-CafeSteamFastPath $process.Path){return $process.Path}
            }elseif($process.Path -and (Test-Path -LiteralPath $process.Path -PathType Leaf)){$candidates.Add($process.Path)}
        }
    }catch{}
    foreach($key in @('HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam')){
        try{
            $props=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
            foreach($name in @('SteamExe','SteamPath','InstallPath')){
                $value=[string]$props.$name
                if([string]::IsNullOrWhiteSpace($value)){continue}
                if($name -eq 'SteamExe'){$candidate=$value}
                elseif($LocalOnly){$candidate=[IO.Path]::Combine($value,'steam.exe')}
                else{$candidate=Join-Path $value 'steam.exe'}
                if($LocalOnly){
                    if(Test-CafeSteamFastPath $candidate){return $candidate}
                }elseif(Test-Path -LiteralPath $candidate -PathType Leaf){$candidates.Add($candidate)}
            }
        }catch{}
    }
    foreach($candidate in @(
        "${env:ProgramFiles(x86)}\Steam\steam.exe",
        "$env:ProgramFiles\Steam\steam.exe",
        "$env:LOCALAPPDATA\Steam\steam.exe"
    )){
        if($LocalOnly){
            if(Test-CafeSteamFastPath $candidate){return $candidate}
        }elseif($candidate){$candidates.Add($candidate)}
    }
    return $candidates.ToArray()
}

# END SHARED STEAM PRIMARY LOOKUP

function Get-SteamExecutable {
    param([string[]]$LibraryRoots)
    $candidates=New-Object 'System.Collections.Generic.List[string]'
    foreach($candidate in @(Get-CafeSteamPrimaryCandidates)){$candidates.Add($candidate)}
    if(-not $PSBoundParameters.ContainsKey('LibraryRoots')){$LibraryRoots=@(Get-SteamLibraryRoots)}
    foreach ($root in $LibraryRoots) { $candidates.Add((Join-Path $root 'steam.exe')) }
    return Find-App -Paths $candidates.ToArray()
}

function Start-DetectedSteam {
    $steamExe = Get-SteamExecutable
    if ($steamExe) {
        try { Start-Process -FilePath $steamExe -ErrorAction Stop; Write-Log "Steam launched from $steamExe" }
        catch { Write-Log "Steam failed to launch: $($_.Exception.Message)" 'ERROR' }
    } else { Write-Log 'Steam executable not found.' 'WARN' }
}

function Set-CafeStartupStatus {
    param([Parameter(Mandatory=$true)][string]$Message)
    $script:StartupStatusMessage=$Message
    if($script:StartupOverlayLabel -and -not $script:StartupOverlayLabel.IsDisposed){
        $script:StartupOverlayLabel.Text=$Message
        if($script:StartupInventoryRunning){[System.Windows.Forms.Application]::DoEvents()}
    }
}

function Get-PCDiagnostics {
    param([switch]$AsObject)
    if($AsObject){
        $roots=@(Get-SteamLibraryRoots)
        $steam=Get-SteamExecutable -LibraryRoots $roots
        $cs2=$null
        try{$cs2=Find-CS2ConfigFolder -NoPrompt -LibraryRoots $roots}catch{}
        $cs2InstallPath=$null
        if($cs2){
            $cs2InstallPath=Split-Path -Parent (Split-Path -Parent (Split-Path -Parent ([string]$cs2)))
        }
        $activeSteamSession=$false
        try{
            $activeProcess=Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam\ActiveProcess' -ErrorAction Stop
            $activeUser=0L
            if($null -ne $activeProcess.ActiveUser -and [long]::TryParse([string]$activeProcess.ActiveUser,[ref]$activeUser)){
                if($activeUser -lt 0){$activeUser=$activeUser -band 4294967295L}
                $activeSteamSession=($activeUser -gt 0)
            }
        }catch{}
        return [pscustomobject]@{
            SchemaVersion=1
            CheckedUtc=[DateTime]::UtcNow.ToString('o',[Globalization.CultureInfo]::InvariantCulture)
            Steam=[pscustomobject]@{
                Status=$(if($steam){'DETECTED'}else{'NOT_DETECTED'})
                Executable=$(if($steam){[string]$steam}else{$null})
                Libraries=@($roots | ForEach-Object {[string]$_})
                ActiveSessionPresent=[bool]$activeSteamSession
            }
            CS2=[pscustomobject]@{
                Status=$(if($cs2){'DETECTED'}else{'NOT_UNIQUELY_DETECTED'})
                InstallPath=$(if($cs2){[string]$cs2InstallPath}else{$null})
                ConfigPath=$(if($cs2){[string]$cs2}else{$null})
            }
        }
    }
    $lines = New-Object 'System.Collections.Generic.List[string]'
    Set-CafeStartupStatus 'Checking NVIDIA and display...'
    try{$scan=Get-NvidiaCompatibilityScan;foreach($line in $scan.Report){$lines.Add('NVIDIA: '+$line)}}
    catch{$lines.Add('NVIDIA compatibility scan unavailable: '+$_.Exception.Message)}
    $lines.Add("Machine: $env:COMPUTERNAME")
    Set-CafeStartupStatus 'Reading graphics hardware...'
    try {
        $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop |
            Where-Object { $_.Name } | Select-Object -ExpandProperty Name)
        $lines.Add('Graphics: ' + ($(if ($gpus.Count) { $gpus -join '; ' } else { 'Unavailable' })))
    } catch { $lines.Add('Graphics: Could not query GPU details') }
    Set-CafeStartupStatus 'Checking monitor modes...'
    try {
        if ('FabDisplayNative' -as [type]) {
            $lines.Add([FabDisplayNative]::GetDisplayModesReport())
        } else { $lines.Add('Display modes: driver helper unavailable') }
        foreach ($screen in [System.Windows.Forms.Screen]::AllScreens) {
            $lines.Add("Monitor $($screen.DeviceName): $($screen.Bounds.Width)x$($screen.Bounds.Height), primary=$($screen.Primary)")
        }
    } catch { $lines.Add('Display inventory could not be read') }
    Set-CafeStartupStatus 'Reading mouse settings...'
    try {
        $ptr = [Runtime.InteropServices.Marshal]::AllocHGlobal(4)
        try {
            $ok = [FabMouseNative]::SystemParametersInfo(0x0070,0,$ptr,0)
            if ($ok) { $lines.Add('Active Windows pointer speed: ' + [Runtime.InteropServices.Marshal]::ReadInt32($ptr)) }
            else { $lines.Add('Pointer speed API read failed') }
        } finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($ptr) }
        $m = Get-ItemProperty -Path 'HKCU:\Control Panel\Mouse' -ErrorAction Stop
        $lines.Add("Mouse registry: speed=$($m.MouseSensitivity), acceleration=$($m.MouseSpeed), thresholds=$($m.MouseThreshold1)/$($m.MouseThreshold2)")
    } catch { $lines.Add('Mouse settings could not be read') }
    Set-CafeStartupStatus 'Finding Steam and CS2...'
    $roots = @(Get-SteamLibraryRoots)
    $steam = Get-SteamExecutable -LibraryRoots $roots
    $lines.Add('Steam: ' + $(if ($steam) { $steam } else { 'not detected' }))
    $lines.Add('Steam libraries: ' + $(if ($roots.Count) { $roots -join '; ' } else { 'not detected' }))
    $cs2 = Find-CS2ConfigFolder -NoPrompt -LibraryRoots $roots
    $lines.Add('CS2 config: ' + $(if ($cs2) { $cs2 } else { 'not detected' }))
    Set-CafeStartupStatus 'Checking installed apps...'
    $faceit = Find-App -Paths @("$env:ProgramFiles\FACEIT AC\faceitclient.exe", "${env:ProgramFiles(x86)}\FACEIT AC\faceitclient.exe")
    $lines.Add('FACEIT AC: ' + $(if ($faceit) { $faceit } else { 'not detected' }))
    $ghub = Find-App -Paths @("$env:ProgramFiles\LGHUB\lghub.exe", "$env:ProgramFiles\LGHUB\lghub_system_tray.exe")
    $lines.Add('Logitech G HUB: ' + $(if ($ghub) { $ghub } else { 'not detected' }))
    $chrome = Get-ChromePath
    $lines.Add('Chrome: ' + $(if ($chrome) { $chrome } else { 'not detected' }))
    try {
        $nvPanel = Find-App -Paths @("$env:ProgramFiles\NVIDIA Corporation\Control Panel Client\nvcplui.exe", "${env:ProgramFiles(x86)}\NVIDIA Corporation\Control Panel Client\nvcplui.exe")
        if (-not $nvPanel) {
            $storeApp = Get-StartApps -ErrorAction Stop | Where-Object { $_.Name -match '^NVIDIA Control Panel$' } | Select-Object -First 1
            if ($storeApp) { $nvPanel='Installed Store app' }
        }
        $lines.Add('NVIDIA Control Panel: ' + $(if ($nvPanel) { $nvPanel } else { 'not detected' }))
    } catch { $lines.Add('NVIDIA Control Panel: not detected') }
    return ($lines -join [Environment]::NewLine)
}

function Test-CafeHomeManagedSafeItem([string]$Path,[switch]$Directory) {
    try{
        for($cursor=$Path;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
            $attributes=[IO.File]::GetAttributes($cursor)
            if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($attributes -band [IO.FileAttributes]::Directory) -ne ($Directory.IsPresent -or $cursor -ine $Path)){
                return $false
            }
        }
        return $true
    }catch{return $false}
}

function Read-CafeHomeManagedRecord([string]$Path) {
    if(-not (Test-CafeHomeManagedSafeItem $Path)){return}
    $stream=$null
    try{
        $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
        if($stream.Length -lt 1 -or $stream.Length -gt 4096){return}
        $bytes=[byte[]]::new([int]$stream.Length)
        for($offset=0;$offset -lt $bytes.Length;$offset+=$count){
            $count=$stream.Read($bytes,$offset,$bytes.Length-$offset)
            if($count -le 0){return}
        }
        if($stream.ReadByte() -ne -1){return}
        $json=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        if(-not $json.TrimStart().StartsWith('{')){return}
        return ConvertFrom-Json -InputObject $json
    }catch{return}
    finally{if($stream){$stream.Dispose()}}
}

function Get-CafeHomeManagedFileDigest([string]$Path,[switch]$CanonicalBootstrap) {
    if(-not (Test-CafeHomeManagedSafeItem $Path)){return}
    $stream=$null
    $hasher=[Security.Cryptography.SHA256]::Create()
    try{
        $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        if($stream.Length -lt 1 -or $stream.Length -gt 2MB){return}
        if($CanonicalBootstrap){
            $reader=[IO.StreamReader]::new($stream,[Text.UTF8Encoding]::new($false,$true),$false,4096,$true)
            try{$text=$reader.ReadToEnd()}finally{$reader.Dispose()}
            if($text.Length -gt 2MB -or $text[0] -eq [char]0xfeff -or $text -match '\r(?!\n)'){return}
            $normalized=$text.Replace(([string][char]13+[string][char]10),[string][char]10)
            $digest=$hasher.ComputeHash([Text.UTF8Encoding]::new($false).GetBytes($normalized))
        }else{$digest=$hasher.ComputeHash($stream)}
        return [BitConverter]::ToString($digest).Replace('-','').ToLowerInvariant()
    }catch{return}
    finally{if($stream){$stream.Dispose()};$hasher.Dispose()}
}

function Get-CafeHomeManagedBootstrap([string]$Root) {
    # BEGIN SHARED MANAGED BOOTSTRAP PINS (also in cafe.bat)
    $pins=[ordered]@{
        'CafeManagedCore.psm1'='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
        'CafeManagedMigration.psm1'='0481ff1799a1e45544cc37bf1f7bc7cea68f95ffe92b18231bcdb5583cd3c97c'
    }
    # END SHARED MANAGED BOOTSTRAP PINS
    $directory=Join-Path $Root 'bootstrap'
    if(-not (Test-CafeHomeManagedSafeItem $directory -Directory)){return}
    $modules=@()
    foreach($name in $pins.Keys){
        $path=Join-Path $directory $name
        if((Get-CafeHomeManagedFileDigest $path -CanonicalBootstrap) -cne $pins[$name]){return}
        $modules+=@($path)
    }
    return ,$modules
}


function Test-CafeHomeManagedWorkerLease([string]$Root,[ValidateSet('activity.lock','github-home-handoff.lock')][string]$Name='activity.lock') {
    $path=Join-Path $Root $Name
    if(-not (Test-CafeHomeManagedSafeItem $path)){return $false}
    $probe=$null
    try{
        $probe=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        return $false
    }catch{
        for($cause=$_.Exception;$cause;$cause=$cause.InnerException){
            if($cause -is [IO.IOException] -and ($cause.HResult -band 65535) -eq 32){return $true}
        }
        return $false
    }finally{if($probe){$probe.Dispose()}}
}

function Test-CafeHomeGitHubWorkerBinding {
    try{
        $version=$env:CAFE_HOME_MANAGED_VERSION
        $owner=0
        $started=[long]0
        if($env:CAFE_HOME_GITHUB_WORKER -cne '1' -or
           $version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or
           $env:CAFE_HOME_MANAGED_LAUNCHER_SHA -cnotmatch '\A[a-f0-9]{64}\z' -or
           $env:CAFE_HOME_MANAGED_AGENT_PID -cnotmatch '\A[1-9]\d{0,9}\z' -or
           -not [int]::TryParse($env:CAFE_HOME_MANAGED_AGENT_PID,[ref]$owner) -or
           -not [long]::TryParse($env:CAFE_HOME_GITHUB_STARTED,[ref]$started) -or $started -le 0){return $false}
        $local=[Environment]::GetFolderPath('LocalApplicationData')
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return $false}
        $root=Join-Path $local 'CafeLauncher'
        $managed=Join-Path $root 'Managed'
        $bat=Join-Path $root ('GitHubRuntimeIntake\Home\cafe-home-runtime-'+$version+'\cafe.bat')
        if($env:CAFE_SCRIPT -ine $bat -or
           -not (Test-CafeHomeManagedSafeItem (Join-Path $root 'HomeRemote\Device.json')) -or
           (Test-Path -LiteralPath (Join-Path $root 'HomeRemote\UnpairPending')) -or
           -not (Test-CafeHomeManagedWorkerLease $managed) -or
           -not (Test-CafeHomeManagedWorkerLease $managed 'github-home-handoff.lock') -or
           (Get-CafeHomeManagedFileDigest $bat) -cne $env:CAFE_HOME_MANAGED_LAUNCHER_SHA){return $false}
        $row=Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId='+$PID) -OperationTimeoutSec 2 -ErrorAction Stop
        if(-not $row -or $row.ParentProcessId -ne $owner){return $false}
        $parent=[Diagnostics.Process]::GetProcessById($owner)
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{
            return (-not $parent.HasExited -and $parent.ProcessName -ieq 'powershell' -and $self.SessionId -ne 0 -and
                    $parent.SessionId -eq $self.SessionId -and
                    [Math]::Abs($parent.StartTime.ToUniversalTime().Ticks-$started) -le [TimeSpan]::TicksPerMillisecond)
        }finally{$parent.Dispose();$self.Dispose()}
    }catch{return $false}
}

function Test-CafeHomeManagedWorkerBinding {
    if($env:CAFE_HOME_GITHUB_WORKER){return (Test-CafeHomeGitHubWorkerBinding)}
    try{
        $version=$env:CAFE_HOME_MANAGED_VERSION
        $nonce=$env:CAFE_HOME_MANAGED_NONCE
        $owner=0
        if($version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
           $nonce -cnotmatch '\A[a-f0-9]{64}\z' -or
           $env:CAFE_HOME_MANAGED_AGENT_PID -cnotmatch '\A[1-9][0-9]{0,9}\z' -or
           -not [int]::TryParse($env:CAFE_HOME_MANAGED_AGENT_PID,[ref]$owner)){return $false}
        $managedRoot=[IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'CafeLauncher\Managed'))
        $selectedDir=Join-Path (Join-Path $managedRoot 'versions') $version
        $selectedBat=Join-Path $selectedDir 'cafe.bat'
        if($env:CAFE_SCRIPT -ine $selectedBat -or -not (Test-CafeHomeManagedWorkerLease $managedRoot)){return $false}
        $launch=Read-CafeHomeManagedRecord (Join-Path (Join-Path $managedRoot 'runtime') 'agent-launch.json')
        if(-not $launch -or $launch.schema -ne 1 -or $launch.nonce -cne $nonce -or $launch.buildVersion -cne $version -or
           $launch.pid -ne $owner -or ($launch.processStartedUtcTicks -isnot [long] -and $launch.processStartedUtcTicks -isnot [int]) -or
           $launch.agentSha256 -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
        $parent=[Diagnostics.Process]::GetProcessById($owner)
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{
            if($parent.HasExited -or $parent.ProcessName -ine 'powershell' -or $self.SessionId -eq 0 -or
               $parent.SessionId -ne $self.SessionId -or $parent.StartTime.ToUniversalTime().Ticks -ne $launch.processStartedUtcTicks){
                return $false
            }
        }finally{$parent.Dispose();$self.Dispose()}
        $row=Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId='+$PID) -OperationTimeoutSec 2 -ErrorAction Stop
        if(-not $row -or $row.ParentProcessId -ne $owner){return $false}
        $modules=Get-CafeHomeManagedBootstrap $managedRoot
        if(-not $modules -or $modules.Count -ne 2){return $false}
        foreach($module in $modules){Import-Module $module -Scope Local -DisableNameChecking -ErrorAction Stop}
        if(-not (Test-CafeManagedMigrationEnabled -Root $managedRoot)){return $false}
        $selected=Get-CafeManagedCurrent -Root $managedRoot
        return [bool]($selected.Status -ceq 'Active' -and $selected.Confirmed -and $selected.Version -ceq $version -and
            $selected.LauncherPath -ieq $selectedBat -and (Get-CafeHomeManagedFileDigest $selected.AgentPath) -ceq $launch.agentSha256)
    }catch{return $false}
}

if($env:CAFE_HOME_ACTION){
    if($env:CAFE_WEB_ACTION -or $env:CAFE_HOME_PLAY_V2_ACTION){exit 24}
    try{
        $deviceFile=Join-Path $env:LOCALAPPDATA 'CafeLauncher\DeviceSettings.json'
        $remoteFile=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote\Device.json'
        if(-not (Test-Path -LiteralPath $remoteFile -PathType Leaf)){exit 25}
        $deviceState=Get-Content -LiteralPath $deviceFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if($deviceState.Environment -cne 'HomePC'){exit 25}
        if($env:CAFE_HOME_MANAGED_VERSION -or $env:CAFE_HOME_MANAGED_NONCE -or $env:CAFE_HOME_MANAGED_AGENT_PID){
            if(-not (Test-CafeHomeManagedWorkerBinding)){exit 25}
            $managedPairing=Get-Content -LiteralPath $remoteFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            if($env:CAFE_HOME_ACTION -cnotin @($managedPairing.allowed)){exit 25}
        }
        switch -CaseSensitive ($env:CAFE_HOME_ACTION){
            'open-steam' {
                if(Test-CafeHomeCS2Session){exit 26}
                $steamPath=Get-SteamExecutable
                if(-not $steamPath){exit 21}
                if(Test-CafeHomeCS2Session){exit 26}
                Start-Process -FilePath $steamPath -ErrorAction Stop
                exit 20
            }
            'open-nvidia' {
                if(Test-CafeHomeCS2Session){exit 26}
                $nvidia=Open-NvidiaControlPanel -ReturnStatus -HomeRemoteGamingGuard
                if($nvidia -is [string] -and $nvidia -ceq 'blocked_cs2'){exit 26}
                if($nvidia){exit 20}
                exit 21
            }
            'detect-pc' {
                if(Get-SteamExecutable){exit 22}
                exit 23
            }
            default {exit 24}
        }
    }catch{exit 24}
}

function Test-CafeHomeUnlockedDesktop {
    if(-not [Environment]::UserInteractive){return $false}
    try{
        $proc=[Diagnostics.Process]::GetCurrentProcess()
        try{$session=$proc.SessionId}finally{$proc.Dispose()}
        if($session -eq 0){return $false}
        if(-not ('CafeHomeDesktopGate' -as [type])){
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class CafeHomeDesktopGate {
    [DllImport("wtsapi32.dll", CharSet=CharSet.Unicode)]
    private static extern bool WTSQuerySessionInformation(IntPtr server,int session,int info,out IntPtr data,out int size);
    [DllImport("wtsapi32.dll")] private static extern void WTSFreeMemory(IntPtr data);
    [DllImport("user32.dll")] private static extern IntPtr OpenInputDesktop(uint flags,bool inherit,uint access);
    [DllImport("user32.dll")] private static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)]
    private static extern bool GetUserObjectInformation(IntPtr obj,int index,StringBuilder text,int length,out int needed);
    public static bool IsActive(int session) {
        IntPtr data;
        int size;
        if(!WTSQuerySessionInformation(IntPtr.Zero,session,8,out data,out size) || data==IntPtr.Zero) return false;
        try { if(size<4 || Marshal.ReadInt32(data)!=0) return false; }
        finally { WTSFreeMemory(data); }
        IntPtr desktop=OpenInputDesktop(0,false,1);
        if(desktop==IntPtr.Zero) return false;
        try {
            var text=new StringBuilder(128);
            int needed;
            return GetUserObjectInformation(desktop,2,text,text.Capacity*2,out needed) &&
                String.Equals(text.ToString(),"Default",StringComparison.OrdinalIgnoreCase);
        } finally { CloseDesktop(desktop); }
    }
}
'@ -ErrorAction Stop
        }
        return [CafeHomeDesktopGate]::IsActive($session)
    }catch{return $false}
}

function Test-CafeHomePlayConfiguration([string]$Action) {
    try{
        $deviceFile=Join-Path $env:LOCALAPPDATA 'CafeLauncher\DeviceSettings.json'
        $remoteFile=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote\Device.json'
        $deviceState=Get-Content -LiteralPath $deviceFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if($deviceState.Environment -cne 'HomePC'){return $false}
        $pairing=Get-Content -LiteralPath $remoteFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        $allowed=@($pairing.allowed)
        if($Action -ceq 'do-all' -and ('apply-profile' -cnotin $allowed -or 'apply-graphics' -cnotin $allowed -or 'play-exec' -cnotin $allowed -or 'logfc' -cnotin $allowed)){return $false}
        if($Action -cnotin $allowed){return $false}
        if($env:CAFE_HOME_MANAGED_VERSION -or $env:CAFE_HOME_MANAGED_NONCE -or $env:CAFE_HOME_MANAGED_AGENT_PID){
            return (Test-CafeHomeManagedWorkerBinding)
        }
        return ($pairing.launcher -ceq $env:CAFE_SCRIPT)
    }catch{return $false}
}

function Confirm-CafeHomePlayLocalGate([switch]$ChangesMayExist) {
    if(-not $script:CafeHomePlayV2){return}
    if($env:CAFE_HOME_PLAY_V2_ACTION -ceq 'do-all'){
        if($script:CafeHomeDoAllChangesMayExist){$ChangesMayExist=$true}
        if($script:CafeHomeDoAllStage -and (Test-Path -LiteralPath ($script:CafeHomeDoAllStage+'.stop') -PathType Leaf)){
            if($ChangesMayExist){exit 35}
            exit 32
        }
    }
    if(-not (Test-CafeHomePlayConfiguration $env:CAFE_HOME_PLAY_V2_ACTION) -or -not (Test-CafeHomeUnlockedDesktop)){
        if($ChangesMayExist){exit 35}
        exit 34
    }
    if(Test-CafeHomeCS2Session){
        if($ChangesMayExist){exit 35}
        exit 33
    }
}

$script:CafeHomePlayV2=$false
$script:CafeHomeDoAllChangesMayExist=$false
$script:CafeHomeDoAllStage=$null
$script:CafeHomeDoAllDetailV1=$false
$script:CafeHomeDoAllOutcomesV1=$false
$script:CafeHomeDoAllLastDetail=''
if($env:CAFE_HOME_PLAY_V2_ACTION){
    if($env:CAFE_HOME_ACTION -or $env:CAFE_WEB_ACTION -or $env:CAFE_WEB_REQUEST_ID -or
       $env:CAFE_WEB_RUNNER_UPDATED -or $env:CAFE_WEB_PROFILE_REVISION -or $env:CAFE_WEB_PROGRESS_DIR){exit 36}
    if($env:CAFE_HOME_PLAY_V2_ACTION -cnotin @('apply-profile','apply-graphics','play-exec','logfc','rdyrepeek','do-all') -or
       $env:CAFE_HOME_PLAY_V2_ID -cnotmatch '^[A-Za-z0-9_-]{43}$'){exit 36}
    if($env:CAFE_HOME_PLAY_V2_ACTION -ceq 'rdyrepeek'){
        if($env:CAFE_HOME_PLAY_V2_PROFILE -or $env:CAFE_HOME_PLAY_V2_REVISION){exit 36}
    }elseif($env:CAFE_HOME_PLAY_V2_PROFILE -cnotmatch '^(FabMode|ArliMode|BrileMode|ArmlMode|OliMode|Provmode)$' -or
             $env:CAFE_HOME_PLAY_V2_REVISION -cnotmatch '^[1-9][0-9]{0,8}$'){exit 36}
    $script:CafeHomePlayV2=$true
    if($env:CAFE_HOME_PLAY_V2_ACTION -ceq 'do-all'){
        $parent=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote'
        $stage=[string]$env:CAFE_HOME_DO_ALL_STAGE
        if([string]::IsNullOrWhiteSpace($stage)){exit 36}
        if([IO.Path]::GetDirectoryName($stage) -ine $parent -or [IO.Path]::GetFileName($stage) -cnotmatch '^do-all-[a-f0-9]{32}\.stage$'){exit 36}
        $script:CafeHomeDoAllStage=$stage
        $script:CafeHomeDoAllDetailV1=($env:CAFE_HOME_DO_ALL_DETAIL_V1 -ceq '1')
        $script:CafeHomeDoAllOutcomesV1=($env:CAFE_HOME_DO_ALL_OUTCOMES_V1 -ceq '1')
    }
    Confirm-CafeHomePlayLocalGate
}

if($env:CAFE_WEB_ACTION -ceq 'detect-pc'){
    try{
        if($env:CAFE_WEB_ACTION -cne 'detect-pc' -or $env:CAFE_WEB_REQUEST_ID -notmatch '^[A-Za-z0-9_-]{43}$'){
            throw 'Unsupported or invalid CafeLauncher web action context.'
        }
        $resultPath=[string]$env:CAFE_WEB_RESULT_FILE
        $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
        $fullResultPath=[IO.Path]::GetFullPath($resultPath)
        if(-not $fullResultPath.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -or
           [IO.Path]::GetExtension($fullResultPath) -cne '.json'){
            throw 'CafeLauncher web result path is invalid.'
        }
        $diagnostics=Get-PCDiagnostics -AsObject
        $json=ConvertTo-Json -InputObject $diagnostics -Depth 8 -Compress
        [IO.File]::WriteAllText($fullResultPath,$json,(New-Object System.Text.UTF8Encoding($false)))
        exit 0
    }catch{
        try{
            if($env:CAFE_WEB_RESULT_FILE){
                $errorPath=[IO.Path]::GetFullPath([string]$env:CAFE_WEB_RESULT_FILE)
                $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
                if($errorPath.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase)){
                    [IO.File]::WriteAllText($errorPath+'.error','PC detection failed.',(New-Object System.Text.UTF8Encoding($false)))
                }
            }
        }catch{}
        exit 1
    }
}
if($env:CAFE_WEB_ACTION -and $env:CAFE_WEB_ACTION -notin @('play-exec','apply-profile','apply-graphics','do-all','logfc','rdyrepeek')){exit 1}

function Show-PCDiagnostics {
    Write-Log 'PC detection started.'
    $diagnosticsTiming=Start-CafeTimingOperation -Type 'Local' -Name 'PC diagnostics inventory' -Group Later
    try {
        $summary = Get-PCDiagnostics
        foreach ($line in ($summary -split '\r?\n')) { if ($line) { Write-Log ('PC: ' + $line) } }
        Complete-CafeTimingOperation -Id $diagnosticsTiming -Outcome 'Success'
        $diagnosticsTiming=0
        $formDialog = New-Object System.Windows.Forms.Form
        $formDialog.Text='PC Detection - CafeLauncher'
        $formDialog.ClientSize=[System.Drawing.Size]::new(755,445)
        $formDialog.StartPosition='CenterParent'
        $formDialog.BackColor=$BG
        $formDialog.ForeColor=$WHITE
        $formDialog.Font=New-Object System.Drawing.Font('Consolas',10)
        $reportBox = New-Object System.Windows.Forms.TextBox
        $reportBox.Location=[System.Drawing.Point]::new(12,12)
        $reportBox.Size=[System.Drawing.Size]::new(731,385)
        $reportBox.Multiline=$true
        $reportBox.ReadOnly=$true
        $reportBox.ScrollBars='Both'
        $reportBox.WordWrap=$false
        $reportBox.BackColor=$PANEL
        $reportBox.ForeColor=$WHITE
        $reportBox.Text=$summary
        $formDialog.Controls.Add($reportBox)
        $close = New-Object System.Windows.Forms.Button
        $close.Text='Close'
        $close.Location=[System.Drawing.Point]::new(633,404)
        $close.Size=[System.Drawing.Size]::new(110,30)
        $close.Add_Click({ $formDialog.Close() })
        $formDialog.Controls.Add($close)
        [void]$formDialog.ShowDialog($form)
        $formDialog.Dispose()
    } catch {
        if($diagnosticsTiming){Complete-CafeTimingOperation -Id $diagnosticsTiming -Outcome 'Failed'}
        Write-Log "PC detection failed: $($_.Exception.Message)" 'ERROR'
    }
}

function Get-GitBlobSha {
    param([byte[]]$Bytes)
    $head=[Text.Encoding]::ASCII.GetBytes('blob ' + $Bytes.Length + [char]0)
    $blob=New-Object byte[] ($head.Length + $Bytes.Length)
    [Array]::Copy($head,0,$blob,0,$head.Length)
    [Array]::Copy($Bytes,0,$blob,$head.Length,$Bytes.Length)
    $sha=[Security.Cryptography.SHA1]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($blob))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Test-LauncherIsCurrent {
    param([string]$CurrentPath,[string]$RemoteBlobSha)
    if (-not (Test-Path -LiteralPath $CurrentPath -PathType Leaf)) { return $false }
    $bytes=[IO.File]::ReadAllBytes($CurrentPath)
    if ((Get-GitBlobSha -Bytes $bytes) -eq $RemoteBlobSha) { return $true }
    $normalized=[Text.Encoding]::UTF8.GetString($bytes).Replace("`r`n","`n")
    if ((Get-GitBlobSha -Bytes ([Text.Encoding]::UTF8.GetBytes($normalized))) -eq $RemoteBlobSha) { return $true }
    $oneNewline=$normalized.TrimEnd("`n")
    return (Get-GitBlobSha -Bytes ([Text.Encoding]::UTF8.GetBytes($oneNewline))) -eq $RemoteBlobSha
}

function Get-CafeLauncherRelease {
    $runningRelease=[string]$script:LauncherRunningRelease
    if($runningRelease -match '^\d{4}\.\d{1,2}\.\d{1,2}\.\d+$'){return $runningRelease}
    $source=[string]$env:CAFE_SCRIPT
    if([string]::IsNullOrWhiteSpace($source) -or -not(Test-Path -LiteralPath $source -PathType Leaf)){return 'unknown'}
    try{
        $pattern='(?m)^# CAFE_RELEASE=(\d{4}\.\d{1,2}\.\d{1,2}\.\d+)\s*$'
        $match=[regex]::Match([IO.File]::ReadAllText($source),$pattern)
        if($match.Success){return $match.Groups[1].Value}
    }catch{}
    return 'unknown'
}

function Get-CafeUpdateRateLimitMessage {
    param([int]$StatusCode,[string]$ResponseBody,[string]$RateLimitRemaining)
    if($StatusCode -notin @(403,429)){return $null}
    if($RateLimitRemaining -eq '0' -or $ResponseBody -match '(?i)(API rate limit exceeded|rate limit exceeded)'){
        return 'GitHub API quota limit reached. Wait for the quota to reset, then check again. The launcher was not changed.'
    }
    if($ResponseBody -match '(?i)(secondary rate limit|abuse detection|temporarily rate limited)'){
        return 'GitHub is temporarily rate-limiting requests. Wait a few minutes, then check again. The launcher was not changed.'
    }
    return $null
}

function Restart-CafeLauncherAfterUpdate {
    param([Parameter(Mandatory=$true)][string]$Path)
    try{
        if(-not (Test-Path -LiteralPath $Path -PathType Leaf)){throw 'Updated launcher file was not found.'}
        $currentPath=[IO.Path]::GetFullPath($env:CAFE_SCRIPT)
        $restartPath=[IO.Path]::GetFullPath($Path)
        if(-not [string]::Equals($currentPath,$restartPath,[StringComparison]::OrdinalIgnoreCase)){
            throw 'Updated launcher path does not match the running launcher path.'
        }
        $restartSignal=$env:CAFE_RESTART_SIGNAL
        if([string]::IsNullOrWhiteSpace($restartSignal)){throw 'Launcher restart supervisor is unavailable.'}
        [IO.File]::WriteAllText($restartSignal,'restart',[Text.Encoding]::ASCII)
        Write-Log ('Relaunching updated CafeLauncher from '+$Path+'.')
        [System.Windows.Forms.Application]::Exit()
    }catch{
        Write-Log ('Could not relaunch CafeLauncher: '+$_.Exception.Message) 'WARN'
        [void][System.Windows.Forms.MessageBox]::Show(
            "The update is installed, but CafeLauncher could not restart automatically.`n`nClose and open this file manually:`n$Path",
            'Restart CafeLauncher','OK','Warning')
    }
}

# BEGIN CAFE MANAGED GITHUB SETUP
function Get-CafeManagedSetupPins([string]$Version) {
    if($Version -cne '2026.12.19.15'){return}
    return @{
        Scheme='GitHubAttestation'
        Installer='318ac02615cb84768575b193b709afce44bdedf99b42fb27f5eba9e00c5fdf2a'
        Signer='d4de8a0a4d1bad1d6d0303a06cee6451a4cb437c5e77410d3bd915bf337726b5'
        Publisher='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
        Bridge='c2b99bb5c31f397dc2af05533d7600a4893bd5b3dd24bf7438380bcbac66ffcd'
        Verifier='95518958eed8b9d9503d7b1227b0dc137ed2ab17a8fa7789e4b1ec557c26ca73'
        Gh='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
        Root='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
        Proof='6afa4caaafeaa17170d73811b4d38d34d461f62b33e99a714f0ec9f770b39c7b'
    }
}
function Get-CafeManagedSetupOffer([string]$Version,[string]$BatText) {
    try {
        if($script:CafeLauncherTestMode -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
           $env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return}
        if($Version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or
           -not $BatText -or (@(($BatText -split '\r?\n') | Select-Object -First 32) -cnotcontains '# CAFE_UPDATE_MANAGED_PROMPT_V1')){
            return
        }
        $pin=Get-CafeManagedSetupPins $Version
        if($pin -isnot [hashtable]){return}
        $fields=@('Installer','Signer','Publisher','Bridge','Verifier')
        if($pin.ContainsKey('Scheme')){
            if($pin.Scheme -cne 'GitHubAttestation'){return}
            $fields+=@('Gh','Root','Proof')
        }
        $expectedCount=$fields.Count+[int]$pin.ContainsKey('Scheme')
        if($pin.Count -ne $expectedCount){return}
        foreach($field in $fields){
            if($pin[$field] -isnot [string] -or $pin[$field] -cnotmatch '\A[a-f0-9]{64}\z'){return}
        }
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA -or -not [Environment]::UserInteractive){return}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        $process=[Diagnostics.Process]::GetCurrentProcess()
        try {
            if($process.SessionId -eq 0 -or $identity.IsSystem -or
               ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return}
        }finally{$process.Dispose();$identity.Dispose()}
        $cafeProfileRoot=Join-Path $local 'CafeLauncher'
        if((Test-Path -LiteralPath (Join-Path $cafeProfileRoot 'Managed')) -or
           (Test-Path -LiteralPath (Join-Path $cafeProfileRoot 'HomeRemote\Device.json')) -or
           (Get-Process -Name cs2 -ErrorAction SilentlyContinue)){return}
        $settings=Join-Path $cafeProfileRoot 'DeviceSettings.json'
        if(Test-Path -LiteralPath $settings){
            $safeSettings=Assert-CafeSetupAssetPath $settings $false
            $f=[IO.FileInfo]::new($safeSettings)
            if($f.Length -lt 1 -or $f.Length -gt 1MB){return}
            $m=[IO.File]::ReadAllText($safeSettings)|ConvertFrom-Json -ErrorAction Stop
            if($m.Environment -cne 'InternetCafe'){return}
        }
        return @{Version=$Version;Home=$cafeProfileRoot;Pins=$pin}
    }catch{}
}
function Assert-CafeSetupAssetPath([string]$Path,[bool]$Directory,[switch]$Missing) {
    if($Path -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$' -or [IO.Path]::GetFullPath($Path) -ine $Path -or
       ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){throw 'Invalid Cafe setup path.'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        try{$a=[IO.File]::GetAttributes($p)}
        catch [IO.FileNotFoundException]{if($Missing){continue};throw}
        catch [IO.DirectoryNotFoundException]{if($Missing){continue};throw}
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $Path)){throw 'Unsafe Cafe setup path.'}
    }
    return $Path
}
function Get-CafeSetupSha($InputObject) {
    $s=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($s.ComputeHash($InputObject)).Replace('-','').ToLowerInvariant()}
    finally{$s.Dispose()}
}
function Receive-CafeSetupAsset([string]$Version,[string]$Name,[string]$Temp,[long]$Max) {
    $u=[uri]('https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v'+$Version+'/'+$Name)
    $q=[Net.HttpWebRequest]::Create($u)
    $q.UserAgent='CafeLauncher-ManagedSetup';$q.Timeout=6000;$q.ReadWriteTimeout=6000
    $q.MaximumAutomaticRedirections=3;$q.UseDefaultCredentials=$false
    $r=$null;$s=$null;$out=$null
    try{
        $r=$q.GetResponse()
        if($r.ResponseUri.Scheme -cne 'https' -or $r.ContentLength -gt $Max){throw 'Unexpected Cafe setup download.'}
        $s=$r.GetResponseStream();$out=[IO.FileStream]::new($Temp,'CreateNew','Write','None')
        $buf=[byte[]]::new(65536);$total=0
        $clock=[Diagnostics.Stopwatch]::StartNew()
        while(($n=$s.Read($buf,0,$buf.Length)) -gt 0){
            $total+=$n
            if($total -gt $Max -or $clock.Elapsed.TotalSeconds -gt 20){throw 'Setup download exceeded its limit.'}
            $out.Write($buf,0,$n)
        }
    }finally{if($out){$out.Dispose()};if($s){$s.Dispose()};if($r){$r.Dispose()}}
}
function Invoke-CafeManagedSetupHandoff($Offer,[string]$Launcher,[string]$VerifiedReplacementSha,[switch]$AfterVerifiedReplacement) {
    if(-not $Offer){return}
    $open=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        if(-not $AfterVerifiedReplacement -and
           -not (Test-Path -LiteralPath (Join-Path $Offer.Home 'UpdateBridge\pending.json') -PathType Leaf)){return}
        $safeBat=Assert-CafeSetupAssetPath $Launcher $false
        if(([IO.FileInfo]::new($safeBat)).Length -gt 4MB){return}
        $installedSha=(Get-FileHash -LiteralPath $safeBat -Algorithm SHA256).Hash.ToLowerInvariant()
        if($AfterVerifiedReplacement -and ($VerifiedReplacementSha -cnotmatch '\A[a-f0-9]{64}\z' -or $installedSha -cne $VerifiedReplacementSha)){
            throw 'Installed Cafe did not match the verified replacement.'
        }
        $root=Assert-CafeSetupAssetPath (Join-Path $Offer.Home ('UpdateBridgeAssets\'+$Offer.Version+'-'+$Offer.Pins.Installer.Substring(0,16))) $true -Missing
        if($AfterVerifiedReplacement){[void][IO.Directory]::CreateDirectory($root)}
        $null=Assert-CafeSetupAssetPath $root $true
        $inputs=@(
            @{Name='CafeManagedUpdateBridge.psm1';Pin='Bridge';Max=64KB},
            @{Name='publisher-key.xml';Pin='Publisher';Max=8192},
            @{Name='CafeManagedSetup.exe';Pin='Installer';Max=32MB}
        )
        if($Offer.Pins.Scheme -ceq 'GitHubAttestation'){
            $inputs+=@(
                @{Name='CafeManagedInstallerAttestation.psm1';Pin='Verifier';Max=64KB},
                @{Name='setup-policy.json';Pin='Signer';Max=8192},
                @{Name='gh.exe';Pin='Gh';Max=128MB},
                @{Name='trusted-root.jsonl';Pin='Root';Max=2MB},
                @{Name='setup-proof.jsonl';Pin='Proof';Max=4MB}
            )
        }else{
            $inputs+=@(@{Name='CafeManagedInstallerTrust.psm1';Pin='Verifier';Max=64KB})
        }
        foreach($asset in $inputs){
            $p=Assert-CafeSetupAssetPath (Join-Path $root $asset.Name) $false -Missing
            if(-not [IO.File]::Exists($p) -and $AfterVerifiedReplacement){
                $tmp=Join-Path $root ('.download-'+[guid]::NewGuid().ToString('N'))
                try{
                    Receive-CafeSetupAsset $Offer.Version $asset.Name $tmp $asset.Max
                    if((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Offer.Pins[$asset.Pin]){
                        throw 'Cafe setup download did not match approved bytes.'
                    }
                    [IO.File]::Move($tmp,$p)
                }finally{[IO.File]::Delete($tmp)}
            }
            $f=[IO.FileStream]::new((Assert-CafeSetupAssetPath $p $false),'Open','Read','Read')
            $open.Add($f)
            if($f.Length -lt 1 -or $f.Length -gt $asset.Max -or (Get-CafeSetupSha $f) -cne $Offer.Pins[$asset.Pin]){
                throw 'Cafe setup asset did not match the approved pins.'
            }
        }
        $module=Import-Module (Join-Path $root 'CafeManagedUpdateBridge.psm1') -PassThru -DisableNameChecking -Force -ErrorAction Stop
        $args=@{LauncherPath=$Launcher;ExpectedVersion=$Offer.Version;InstalledLauncherSha256=$installedSha;
                AuthenticatedInstallerSha256=$Offer.Pins.Installer;IndependentSignerSha256=$Offer.Pins.Signer;IndependentPublisherSha256=$Offer.Pins.Publisher}
        if($Offer.Pins.Scheme -ceq 'GitHubAttestation'){$args.UseGitHubAttestation=$true}
        if($AfterVerifiedReplacement){
            $r=& $module {param($p) Save-CafeManagedUpdateBridgeReceipt @p -ManagedSetupExplicitlyAccepted -VerifiedUpdateReplaced} $args
        }else{
            $args.InstallerPath=Join-Path $root 'CafeManagedSetup.exe'
            $args.PublisherPublicKeyPath=Join-Path $root 'publisher-key.xml'
            $r=& $module {param($p) Invoke-CafeManagedUpdateBridge @p} $args
        }
        if($r.Status -ceq 'InstallerStarted'){Write-Log 'Verified managed Cafe setup started.' 'INFO'}
        elseif($r.Status -cnotin @('Recorded','NoReceipt')){Write-Log 'Managed setup was not applied; the portable launcher remains available.' 'INFO'}
    }catch{Write-Log 'Managed setup was not applied; the portable launcher remains available.' 'INFO'}
    finally{foreach($file in $open){$file.Dispose()}}
}
function Start-CafeManagedSetupAfterUpdate {
    try{
        $v=Get-CafeLauncherRelease
        if(-not (Get-CafeManagedSetupPins $v)){return}
        if(-not $env:CAFE_SCRIPT){return}
        $source=Assert-CafeSetupAssetPath ([string]$env:CAFE_SCRIPT) $false
        if(([IO.FileInfo]::new($source)).Length -gt 4MB){return}
        $offer=Get-CafeManagedSetupOffer $v ([IO.File]::ReadAllText($source))
        if($offer){Invoke-CafeManagedSetupHandoff $offer $source}
    }catch{}
}
# END CAFE MANAGED GITHUB SETUP

function Request-CafeManagedUpdateNow($Window) {
    if($script:CafeLauncherTestMode -or -not $Window -or $Window.IsDisposed){return}
    if($env:CAFE_MANAGED_LAUNCH -cne '1' -and $env:CAFE_SHARED_VERIFIED_PAYLOAD -cne '1'){return}
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){
        [void][Windows.Forms.MessageBox]::Show('Close CS2 before updating Cafe. No update was requested.','Managed Cafe update');return
    }
    $homeUpdateAvailable=Test-Path Function:Request-CafeGitHubHomeUpdateNow
    $core=Test-Path Function:Request-CafeGitHubCoreUpdateNow
    if($homeUpdateAvailable -eq $core){
        $message=if($script:FaceitDeviceSettings.Environment -ceq 'HomePC'){'This Home controller does not yet support an immediate check. Automatic updates remain unchanged.'}else{'Close Cafe and reopen its official shortcut to check for a verified update.'}
        [void][Windows.Forms.MessageBox]::Show($message,'Managed Cafe update');return
    }
    $message=if($homeUpdateAvailable){'Check for a verified Home update now? Cafe will close. The running Home Agent checks when idle and applies only an eligible verified update. Reopen Cafe from its shortcut after the check.'}else{'Close and reopen Cafe to check for a verified update now? You will be asked before installing a newer version.'}
    if([Windows.Forms.MessageBox]::Show($Window,$message,'Update Managed Cafe','YesNo','Question','Button2') -ne 'Yes'){return}
    $accepted=$false
    try{$accepted=if($homeUpdateAvailable){Request-CafeGitHubHomeUpdateNow}else{Request-CafeGitHubCoreUpdateNow}}catch{}
    if($accepted -is [bool] -and $accepted){
        Write-Log 'Immediate managed update check requested; closing Cafe.'
        $Window.Close()
    }else{
        $message=if($homeUpdateAvailable){'The verified Home Agent is not available for an immediate check. Start it and reopen Cafe, or use its normal automatic update.'}else{'Immediate restart is unavailable. Close Cafe and reopen its official shortcut to check for updates.'}
        [void][Windows.Forms.MessageBox]::Show($message,'Managed Cafe update')
    }
}
function Check-CafeLauncherUpdates {
    param([switch]$Manual,[object]$RemoteMetadata,$Window)
    if($env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){
        Write-Log 'The approved managed installation handles Cafe updates.' 'INFO'
        if($Manual){Request-CafeManagedUpdateNow $Window}
        return
    }
    if($script:CafeLauncherTestMode){
        Write-Log 'Launcher update checks are disabled in TEST BUILD mode.' 'INFO'
        if($Manual){[System.Windows.Forms.MessageBox]::Show('Update checks are disabled for this development test build.','TEST BUILD','OK','Information') | Out-Null}
        return
    }
    $source=$env:CAFE_SCRIPT
    if ([string]::IsNullOrWhiteSpace($source)) {
        if ($Manual) { Write-Log 'Current BAT path not available for updater.' 'WARN' }
        return
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $uri=Add-CafeCacheBust -Uri 'https://api.github.com/repos/fabjoncela/Cs-script/contents/cafe.bat?ref=main'
        $timingGroup=if($Manual){'Later'}else{'Startup'}
        if($PSBoundParameters.ContainsKey('RemoteMetadata')){$remote=$RemoteMetadata}
        else{$remote=Invoke-CafeGitHubRestMethod -Uri $uri -Headers @{'User-Agent'='CafeLauncher-Updater'; 'Accept'='application/vnd.github+json'} -TimeoutSec 8 -TimingGroup $timingGroup}
        if ($remote.path -ne 'cafe.bat' -or $remote.sha -notmatch '^[a-fA-F0-9]{40}$' -or
            [int64]$remote.size -lt 10000 -or [int64]$remote.size -gt 1000000) { throw 'Unexpected update metadata from GitHub.' }
        if ($remote.encoding -ne 'base64' -or [string]::IsNullOrWhiteSpace($remote.content)) {
            throw 'GitHub did not include update version metadata.'
        }
        $remoteText=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($remote.content -replace '\s','')))
        $pattern='(?m)^# CAFE_RELEASE=(\d{4}\.\d{1,2}\.\d{1,2}\.\d+)\s*$'
        $remoteMatch=[regex]::Match($remoteText,$pattern)
        $localMatch=[regex]::Match([IO.File]::ReadAllText($source),$pattern)
        if (-not $remoteMatch.Success) {
            Write-Log 'GitHub main has no release marker (older launcher); skipping downgrade. Upload this new cafe.bat to main first.' 'WARN'
            if ($Manual) { [System.Windows.Forms.MessageBox]::Show('Your current local build is newer than the unversioned GitHub launcher. Upload this BAT to GitHub main to activate self-updates.', 'Update Check', 'OK', 'Information') | Out-Null }
            return
        }
        $remoteRelease=[version]::Parse($remoteMatch.Groups[1].Value)
        $runningReleaseText=Get-CafeLauncherRelease
        $runningRelease=if($runningReleaseText -match '^\d{4}\.\d{1,2}\.\d{1,2}\.\d+$'){[version]::Parse($runningReleaseText)}else{[version]'0.0.0.0'}
        $diskRelease=if ($localMatch.Success) { [version]::Parse($localMatch.Groups[1].Value) } else { [version]'0.0.0.0' }
        if ($remoteRelease -lt $runningRelease) {
            Write-Log "GitHub release $remoteRelease is older than running release $runningRelease; skipping downgrade."
            if ($Manual) { [System.Windows.Forms.MessageBox]::Show("Your running CafeLauncher ($runningRelease) is newer than GitHub ($remoteRelease).", 'Update Check', 'OK', 'Information') | Out-Null }
            return
        }
        $diskCurrent=Test-LauncherIsCurrent -CurrentPath $source -RemoteBlobSha $remote.sha
        if ($diskCurrent -and $remoteRelease -eq $runningRelease) {
            Write-Log "CafeLauncher release $runningRelease matches GitHub main (file SHA verified)."
            if ($Manual) { [System.Windows.Forms.MessageBox]::Show("CafeLauncher is up to date ($runningRelease).", 'Update Check', 'OK', 'Information') | Out-Null }
            return
        }
        if ($diskCurrent) {
            Write-Log "A newer release $remoteRelease is already installed at $source; this open launcher is still running $runningRelease."
            [System.Windows.Forms.MessageBox]::Show(
                "CafeLauncher release $remoteRelease is already installed at:`n$source`n`nClick OK to restart into the newer build.",
                'Newer Build Already Installed','OK','Information') | Out-Null
            Restart-CafeLauncherAfterUpdate -Path $source
            return
        }
        if($diskRelease -gt $remoteRelease){
            Write-Log "A newer local file release $diskRelease is already installed than GitHub main $remoteRelease; this open launcher is still running $runningRelease."
            [System.Windows.Forms.MessageBox]::Show(
                "A newer local CafeLauncher release ($diskRelease) is already installed at:`n$source`n`nClick OK to restart into the newer build.",
                'Newer Build Already Installed','OK','Information') | Out-Null
            Restart-CafeLauncherAfterUpdate -Path $source
            return
        }
        Write-Log 'A newer/different cafe.bat is available on GitHub main.' 'INFO'
        $setupOffer=Get-CafeManagedSetupOffer $remoteMatch.Groups[1].Value $remoteText
        $updatePrompt=if($setupOffer){
            "Update Cafe and set up the official copy and Desktop shortcut?`n`nYes applies the update and starts verified setup. If setup cannot run, Cafe stays portable."
        }else{
            "GitHub has a different CafeLauncher build.`n`nDownload and replace your local BAT? If you choose Yes, CafeLauncher will restart automatically after the update is verified.`n`nNo GitHub login required."
        }
        $reply=[System.Windows.Forms.MessageBox]::Show(
            $updatePrompt,
            'CafeLauncher Update Available',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($reply -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log 'User skipped CafeLauncher update.'; return }
        $temp=Join-Path $env:TEMP ("CafeLauncher-update-{0}.bat" -f [Guid]::NewGuid().ToString('N'))
        try {
            $updateUri=Add-CafeCacheBust -Uri 'https://raw.githubusercontent.com/fabjoncela/Cs-script/main/cafe.bat'
            Invoke-CafeTimedRequest -Name 'Launcher update download' -Uri $updateUri -Group $timingGroup -Request {
                Invoke-WebRequest -Uri $updateUri -OutFile $temp -Headers @{'Cache-Control'='no-cache'} -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop
            } | Out-Null
            $bytes=[IO.File]::ReadAllBytes($temp)
            if ($bytes.Length -ne [int64]$remote.size -or
                (Get-GitBlobSha -Bytes $bytes) -ne $remote.sha) {
                $apiBytes=[Convert]::FromBase64String(($remote.content -replace '\s',''))
                if ($apiBytes.Length -ne [int64]$remote.size -or
                    (Get-GitBlobSha -Bytes $apiBytes) -ne $remote.sha) {
                    throw 'Downloaded BAT failed GitHub blob hash and size verification.'
                }
                [IO.File]::WriteAllBytes($temp,$apiBytes)
                $bytes=$apiBytes
                Write-Log 'Raw GitHub download did not match Contents API metadata; using the verified Contents API payload.' 'WARN'
            }
            $text=[Text.Encoding]::UTF8.GetString($bytes)
            if (-not $text.StartsWith('@echo off') -or -not $text.Contains('# POWERSHELL_GUI')) { throw 'Downloaded launcher structure check failed.' }
            $downloadLines=[IO.File]::ReadAllLines($temp)
            $marker=[Array]::IndexOf($downloadLines,'# POWERSHELL_GUI')
            if ($marker -lt 0 -or $marker -ge ($downloadLines.Length - 1)) { throw 'Update has no valid PowerShell section.' }
            $downloadScript=($downloadLines[($marker+1)..($downloadLines.Length-1)] -join [Environment]::NewLine)
            $parseTokens=$null
            $parseErrors=$null
            [void][System.Management.Automation.Language.Parser]::ParseInput($downloadScript,[ref]$parseTokens,[ref]$parseErrors)
            if ($parseErrors.Count -gt 0) {
                throw ('Refusing update with PowerShell syntax errors: ' + $parseErrors[0].ToString())
            }
            $windowsText=$text.Replace("`r`n","`n").Replace("`r","`n").Replace("`n","`r`n")
            [IO.File]::WriteAllText($temp,$windowsText,(New-Object System.Text.UTF8Encoding($false)))
            $backupDir=Join-Path $env:LOCALAPPDATA 'CafeLauncher\backups'
            if (-not (Test-Path -LiteralPath $backupDir)) { New-Item -ItemType Directory -Path $backupDir -Force -ErrorAction Stop | Out-Null }
            $backup=Join-Path $backupDir ("cafe-before-update-{0}.bat" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
            try {
                $staged=Join-Path (Split-Path -Parent $source) ('.CafeLauncher-update-' + [Guid]::NewGuid().ToString('N') + '.bat')
                try {
                    Copy-Item -LiteralPath $temp -Destination $staged -ErrorAction Stop
                    try {
                        [IO.File]::Replace($staged,$source,$backup)
                    } catch {
                        Copy-Item -LiteralPath $source -Destination $backup -ErrorAction Stop
                        Copy-Item -LiteralPath $staged -Destination $source -Force -ErrorAction Stop
                    }
                } finally {
                    Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
                }
                Write-Log "Update downloaded, syntax-checked, CRLF-normalized and installed at $source; backup: $backup"
                if($setupOffer){
                    $verifiedSetupSha=Get-CafeSetupSha (([Text.UTF8Encoding]::new($false)).GetBytes($windowsText))
                    Invoke-CafeManagedSetupHandoff $setupOffer ([IO.Path]::GetFullPath($source)) -VerifiedReplacementSha $verifiedSetupSha -AfterVerifiedReplacement
                }
                Restart-CafeLauncherAfterUpdate -Path $source
            } catch {
                $dest=Join-Path $env:USERPROFILE 'Downloads\CafeLauncher_latest.bat'
                Copy-Item -LiteralPath $temp -Destination $dest -Force -ErrorAction Stop
                Write-Log "Current BAT could not be overwritten; saved verified update to $dest" 'WARN'
                [System.Windows.Forms.MessageBox]::Show("Your original BAT could not be replaced (read-only/protected folder).`n`nA verified new copy was saved to:`n$dest`n`nOpen that copy next time.", 'Update Downloaded', 'OK', 'Warning') | Out-Null
            }
        } finally { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
    } catch {
        $failure=$_.Exception.Message
        $statusCode=0
        $responseBody=''
        $rateLimitRemaining=''
        $responseProperty=$_.Exception.PSObject.Properties['Response']
        if($responseProperty -and $responseProperty.Value){
            $httpResponse=$responseProperty.Value
            try{$statusCode=[int]$httpResponse.StatusCode}catch{}
            try{$rateLimitRemaining=[string]$httpResponse.Headers['X-RateLimit-Remaining']}catch{}
            try{
                $responseStream=$httpResponse.GetResponseStream()
                if($responseStream){
                    $responseReader=New-Object System.IO.StreamReader($responseStream)
                    try{$responseBody=$responseReader.ReadToEnd()}finally{$responseReader.Dispose()}
                }
            }catch{}
        }
        $quotaMessage=Get-CafeUpdateRateLimitMessage -StatusCode $statusCode -ResponseBody $responseBody -RateLimitRemaining $rateLimitRemaining
        if($quotaMessage){$failure=$quotaMessage;Write-Log "Update check blocked by GitHub API rate limiting (HTTP $statusCode; remaining=$rateLimitRemaining)." 'WARN'}
        else{Write-Log "Update check/download failed; the existing launcher is unchanged where possible: $failure" 'WARN'}
        if ($Manual) { [System.Windows.Forms.MessageBox]::Show("Update check failed: $failure", 'Update Check', 'OK', 'Warning') | Out-Null }
    }
}

function Start-CafeLauncherUpdateCheckAsync {
    if($env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){
        Complete-CafeStartupPart $false
        return
    }
    if($script:CafeLauncherTestMode){
        Write-Log 'Automatic launcher update check skipped in TEST BUILD mode.' 'INFO'
        Complete-CafeStartupPart $false
        return
    }
    if ([string]::IsNullOrWhiteSpace([string]$env:CAFE_SCRIPT)) {
        Complete-CafeStartupPart $false
        return
    }
    if ($script:CafeLauncherUpdateWorker -and $script:CafeLauncherUpdateWorker.IsBusy) { return }
    Start-CafeManagedSetupAfterUpdate
    $dispatchTiming=Start-CafeTimingOperation -Type 'Local' -Name 'Automatic launcher update check dispatch' -Group Startup
    try {
        $uri=Add-CafeCacheBust -Uri 'https://api.github.com/repos/fabjoncela/Cs-script/contents/cafe.bat?ref=main'
        $worker=New-CafeLauncherUpdateWorker -Uri $uri
        $script:CafeLauncherUpdateWorker=$worker
        $worker.Add_RunWorkerCompleted({
            $completedWorker=$script:CafeLauncherUpdateWorker
            $script:CafeLauncherUpdateWorker=$null
            if (-not $completedWorker) { Complete-CafeStartupPart $false;return }
            try {
                if($form -and $form.IsDisposed){return}
                Update-CafeGitHubRateLimitFromHeaders -Headers @{
                    'X-RateLimit-Remaining'=[string]$completedWorker.RateLimitRemaining
                    'X-RateLimit-Limit'=[string]$completedWorker.RateLimitLimit
                }
                if ($completedWorker.ErrorText) {
                    $quotaMessage=Get-CafeUpdateRateLimitMessage -StatusCode $completedWorker.HttpStatus `
                        -ResponseBody $completedWorker.ErrorBody -RateLimitRemaining $completedWorker.RateLimitRemaining
                    if ($quotaMessage) {
                        Write-Log "Automatic launcher update check blocked by GitHub API rate limiting (HTTP $($completedWorker.HttpStatus); remaining=$($completedWorker.RateLimitRemaining))." 'WARN'
                    } else {
                        Write-Log ('Automatic launcher update check failed: '+$completedWorker.ErrorText) 'WARN'
                    }
                    return
                }
                try {
                    $remote=$completedWorker.ResultText | ConvertFrom-Json -ErrorAction Stop
                    Check-CafeLauncherUpdates -RemoteMetadata $remote
                } catch {
                    Write-Log ('Automatic launcher update check failed: '+$_.Exception.Message) 'WARN'
                }
            } finally {
                $completedWorker.Dispose()
                Complete-CafeStartupPart $false
            }
        })
        $worker.RunWorkerAsync()
        Complete-CafeTimingOperation -Id $dispatchTiming -Outcome 'Success'
    } catch {
        Complete-CafeTimingOperation -Id $dispatchTiming -Outcome 'Failed'
        Write-Log ('Automatic launcher update check could not start: '+$_.Exception.Message) 'WARN'
        Complete-CafeStartupPart $false
    }
}

function Launch-ProfileApps {
    param([switch]$SkipGHub,[string]$ProfileName='')
    Start-DetectedSteam

    Launch-App -Name "FACEIT Anti-Cheat" -Paths @(
        "$env:ProgramFiles\FACEIT AC\faceitclient.exe",
        "${env:ProgramFiles(x86)}\FACEIT AC\faceitclient.exe"
    )

    Open-FaceitMatchmaking
    if ($ProfileName) {
        if((Get-Variable -Name GamingProfiles -Scope Script -ErrorAction SilentlyContinue) -and $script:GamingProfiles.Contains($ProfileName) -and [bool]$script:GamingProfiles[$ProfileName].LaunchWebsiteEnabled){
            Open-ProfileWebsite -Url (Get-ProfileLaunchWebsite -ProfileName $ProfileName)
        }
    } else {
        Open-Spotify
    }
    if(-not $SkipGHub){
        Open-GHub
    }else{
        Write-Log 'Profile app launch: skipping Logitech G HUB; mouse DPI is handled by better-logihub.'
    }
    Write-Log "Launch All: opening Mouse Pointer Options."
    Open-MousePointerOptions
}

function Start-FaceitWebsiteForSelectedProfile {
    if($script:FaceitLogfcRunning){return}
    $profileName=[string]$script:SelectedProfile
    if(-not $script:GamingProfiles.Contains($profileName)){
        [void][System.Windows.Forms.MessageBox]::Show('Select a CafeLauncher profile before starting FACEIT.','CafeLauncher FACEIT','OK','Information')
        return
    }
    $settings=Get-FaceitAutomationSettings
    if(Test-FaceitAutomationEnabled -and [bool]$settings.WebsiteAutoLogin){
        [void](Invoke-FaceitProfileLogin -ProfileName $profileName -Purpose website)
    }else{Open-FaceitMatchmaking}
}

function Start-CafeFaceitAntiCheatTile {
    if($script:FaceitLogfcRunning){return}
    $profileName=[string]$script:SelectedProfile
    if($script:GamingProfiles.Contains($profileName) -and (Test-FaceitAutomationEnabled)){
        $settings=Get-FaceitAutomationSettings
        if([bool]$settings.WebsiteAutoLogin -and [bool]$settings.AntiCheatAutoLogin){
            Start-FaceitLogfc -ProfileName $profileName
            return
        }
    }
    Start-FaceitAntiCheatForSelectedProfile -ProfileName $profileName
}

function Start-FaceitAntiCheatForSelectedProfile {
    param([string]$ProfileName=[string]$script:SelectedProfile,[switch]$FromLogfc,[switch]$WebAction,[ref]$LogfcDetail)
    if($script:FaceitLogfcRunning -and -not $FromLogfc){return}
    if(-not $script:GamingProfiles.Contains($profileName)){
        if($FromLogfc){throw 'Unknown CafeLauncher profile.'}
        [void][System.Windows.Forms.MessageBox]::Show('Select a CafeLauncher profile before starting FACEIT Anti-Cheat.','CafeLauncher FACEIT','OK','Information')
        return
    }
    $faceitPath=Find-App -Paths @(
        "$env:ProgramFiles\FACEIT AC\faceitclient.exe",
        "${env:ProgramFiles(x86)}\FACEIT AC\faceitclient.exe"
    )
    if(-not $faceitPath){
        if($FromLogfc){throw 'FACEIT Anti-Cheat is not installed.'}
        Launch-App -Name 'FACEIT Anti-Cheat' -Paths @()
        return
    }
    try{Start-Process -FilePath $faceitPath}
    catch{
        if($FromLogfc){throw 'Could not start FACEIT Anti-Cheat.'}
        Write-Log 'Could not start FACEIT Anti-Cheat.' 'ERROR'
        [void][System.Windows.Forms.MessageBox]::Show('Could not start FACEIT Anti-Cheat.','CafeLauncher FACEIT','OK','Warning')
        return
    }
    $settings=Get-FaceitAutomationSettings
    if(-not(Test-FaceitAutomationEnabled) -or -not [bool]$settings.AntiCheatAutoLogin){return}
    $loginParams=@{ProfileName=$profileName;Purpose="anticheat";AntiCheatPath=$faceitPath;WebAction=$WebAction}
    if($PSBoundParameters.ContainsKey("LogfcDetail")){$loginParams.LogfcDetail=$LogfcDetail}
    $continued=Invoke-FaceitProfileLogin @loginParams
    if($FromLogfc){return [bool]$continued}
}

$script:ProfileDefinitionsTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Profile definitions and state' -Group Startup
$script:GithubRepo = 'fabjoncela/Cs-script'
$script:GithubBranch = 'main'
$script:GithubDeviceFlowClientId = 'Iv23libHoHzpzAPDKmNX'
$script:FabCfgCloudUrl = 'https://fabjon-hp.tail681ec9.ts.net:10000/v1/cfg/fab.cfg'
$script:GamingProfiles = [ordered]@{
    FabMode = @{
        PointerSpeed=10; LogitechDPI=800; DisableAcceleration=$true; ApplyNvidia=$true; ScalingMode=2
        Width=1920; Height=1080; RefreshHz=360; Vibrance=75; Hue=359
        VoicePushToTalkKey=''; ConfigFile='fab.cfg'; CfgDownloadUrl=$script:FabCfgCloudUrl; LaunchApps=$true; LaunchWebsiteEnabled=$true; LaunchWebsiteUrl='https://metastack.gg/'
    }
    ArliMode = @{
        PointerSpeed=10; LogitechDPI=800; DisableAcceleration=$true; ApplyNvidia=$true; ScalingMode=2
        Width=1920; Height=1080; RefreshHz=360; Vibrance=75; Hue=359
        VoicePushToTalkKey=''; ConfigFile='arli.cfg'; CfgDownloadUrl='https://fabjon-hp.tail681ec9.ts.net:10000/v1/cfg/arli.cfg'; LaunchApps=$true; LaunchWebsiteEnabled=$true; LaunchWebsiteUrl='https://metastack.gg/'
    }
    BrileMode = @{
        PointerSpeed=10; LogitechDPI=800; DisableAcceleration=$true; ApplyNvidia=$true; ScalingMode=2
        Width=1920; Height=1080; RefreshHz=360; Vibrance=75; Hue=359
        VoicePushToTalkKey=''; ConfigFile='brile.cfg'; CfgDownloadUrl='https://fabjon-hp.tail681ec9.ts.net:10000/v1/cfg/brile.cfg'; LaunchApps=$true; LaunchWebsiteEnabled=$true; LaunchWebsiteUrl='https://metastack.gg/'
    }
    ArmlMode = @{
        PointerSpeed=10; LogitechDPI=800; DisableAcceleration=$true; ApplyNvidia=$true; ScalingMode=2
        Width=1920; Height=1080; RefreshHz=360; Vibrance=75; Hue=359
        VoicePushToTalkKey=''; ConfigFile='arml.cfg'; CfgDownloadUrl='https://fabjon-hp.tail681ec9.ts.net:10000/v1/cfg/arml.cfg'; LaunchApps=$true; LaunchWebsiteEnabled=$true; LaunchWebsiteUrl='https://metastack.gg/'
    }
    OliMode = @{
        PointerSpeed=10; LogitechDPI=800; DisableAcceleration=$true; ApplyNvidia=$true; ScalingMode=2
        Width=1920; Height=1080; RefreshHz=360; Vibrance=75; Hue=359
        VoicePushToTalkKey=''; ConfigFile='oli.cfg'; CfgDownloadUrl='https://fabjon-hp.tail681ec9.ts.net:10000/v1/cfg/oli.cfg'; LaunchApps=$true; LaunchWebsiteEnabled=$true; LaunchWebsiteUrl='https://metastack.gg/'
    }
    Provmode = @{
        PointerSpeed=8; LogitechDPI=350; DisableAcceleration=$true; ApplyNvidia=$true; ScalingMode=2
        Width=1920; Height=1080; RefreshHz=300; Vibrance=75; Hue=359
        VoicePushToTalkKey=''; ConfigFile='prov.cfg'; CfgDownloadUrl='https://fabjon-hp.tail681ec9.ts.net:10000/v1/cfg/prov.cfg'; LaunchApps=$true; LaunchWebsiteEnabled=$true; LaunchWebsiteUrl='https://metastack.gg/'
    }
}
$script:BackendBaseUrl = 'https://fabjon-hp.tail681ec9.ts.net:10000'
$script:MirrorRawBase = 'https://raw.githubusercontent.com/fabjoncela/cafelauncher-backend-mirror/main'
$script:BackendSnapshots = @{}
$script:BackendRevisions = @{}
$script:BackendRevisionRollbackApprovals = @{}
$script:PendingTarget = @{}
$script:ProfileSettingsPath = Join-Path $env:LOCALAPPDATA 'CafeLauncher\profiles.json'
$script:PendingSync = @{}
$script:PendingCfgSensitivity = @{}
$script:PendingProfileCfgRestore = @{}
$script:VerifiedProfileState = @{}
$script:ProfileRefreshStatus = @{}
$script:GraphicsPresets = [ordered]@{}
foreach ($name in @($script:GamingProfiles.Keys)) { $script:PendingSync[$name] = $false }
Complete-CafeTimingOperation -Id $script:ProfileDefinitionsTimingId -Outcome 'Success'

function ConvertTo-CafeGraphicsPreset {
    param([string]$ProfileName,$Preset)
    if(-not $script:GamingProfiles.Contains($ProfileName) -or $null -eq $Preset -or $null -eq $Preset.Settings){
        throw 'Graphics preset profile/settings are missing.'
    }
    if($Preset.ProfileName -and $Preset.ProfileName -cne $ProfileName){throw 'Graphics preset profile name mismatch.'}
    $rules=[ordered]@{
        Width=@{Min=640;Max=7680};Height=@{Min=480;Max=4320};RefreshHz=@{Min=24;Max=600}
        AspectRatioMode=@{Allowed=@(0,1,2)};Fullscreen=@{Allowed=@(0,1)};MSAASamples=@{Allowed=@(0,2,4,8,16)}
        ShadowQuality=@{Allowed=@(0,1,2,3)};DynamicShadows=@{Allowed=@(0,1)};TextureDetail=@{Allowed=@(0,1,2,3)}
        ShaderQuality=@{Allowed=@(0,1,2)};ParticleDetail=@{Allowed=@(0,1,2,3)};AmbientOcclusion=@{Allowed=@(0,1,2,3)}
        HDRDetail=@{Allowed=@(-1,0,1,2,3)};NvidiaReflex=@{Allowed=@(0,1,2)};TextureFiltering=@{Allowed=@(0,1,2,3,4,5)}
        FSRDetail=@{Allowed=@(0,1,2,3,4)};VSync=@{Allowed=@(0,1)};CMAA=@{Allowed=@(0,1)}
    }
    $settings=[ordered]@{}
    $settingsSource=$Preset.Settings
    foreach($field in $rules.Keys){
        if($settingsSource -is [System.Collections.IDictionary]){
            if(-not $settingsSource.Contains($field)){continue}
            $rawValue=$settingsSource[$field]
        }else{
            $property=$settingsSource.PSObject.Properties[$field]
            if(-not $property){continue}
            $rawValue=$property.Value
        }
        if($null -eq $rawValue){continue}
        $value=0
        if(-not [int]::TryParse([string]$rawValue,[ref]$value)){throw ('Invalid graphics value: '+$field)}
        $rule=$rules[$field]
        if(($rule.ContainsKey('Allowed') -and $value -notin $rule.Allowed) -or
           ($rule.ContainsKey('Min') -and $value -lt $rule.Min) -or
           ($rule.ContainsKey('Max') -and $value -gt $rule.Max)){throw ('Out-of-range graphics value: '+$field)}
        $settings[$field]=$value
    }
    if($settings.Contains('Width') -xor $settings.Contains('Height')){
        throw 'Graphics preset must specify both Width and Height, or neither.'
    }
    if(-not $settings.Contains('Width')){
        $settings['Width']=if($ProfileName -eq 'BrileMode'){1920}else{1280}
        $settings['Height']=if($ProfileName -eq 'BrileMode'){1080}else{960}
    }
    foreach($field in @('AspectRatioMode','Fullscreen','MSAASamples','ShadowQuality','DynamicShadows','TextureDetail','ShaderQuality','ParticleDetail','AmbientOcclusion','HDRDetail','NvidiaReflex','TextureFiltering','FSRDetail','VSync','CMAA')){
        if(-not $settings.Contains($field)){throw ('Graphics preset is missing '+$field+'.')}
    }
    $refreshPolicy=if($Preset.PSObject.Properties['RefreshPolicy'] -and $Preset.RefreshPolicy){[string]$Preset.RefreshPolicy}else{'Highest'}
    if($refreshPolicy -notin @('Highest','Exact')){throw 'RefreshPolicy must be Highest or Exact.'}
    if($refreshPolicy -eq 'Exact' -and -not $settings.Contains('RefreshHz')){throw 'Exact refresh policy requires RefreshHz.'}
    $scaling=if($Preset.PSObject.Properties['ScalingMode'] -and $null -ne $Preset.ScalingMode){[int]$Preset.ScalingMode}else{[int]$script:GamingProfiles[$ProfileName].ScalingMode}
    if($scaling -notin @(2,3,5)){throw 'ScalingMode must be 2, 3, or 5.'}
    return [pscustomobject]@{SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset';RefreshPolicy=$refreshPolicy;ScalingMode=$scaling;Settings=$settings}
}

function Get-CafeActiveSteamVideoFile {
    try{$active=Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam\ActiveProcess' -ErrorAction Stop}
    catch{throw 'Could not read Steam ActiveProcess. Sign in to Steam, then retry capture.'}
    if($null -eq $active.ActiveUser){throw 'Steam has no active signed-in account. Sign in, then retry capture.'}
    $accountNumber=0L
    if(-not [long]::TryParse([string]$active.ActiveUser,[ref]$accountNumber)){throw 'Steam returned an invalid active account ID.'}
    if($accountNumber -lt 0){$accountNumber=$accountNumber -band 4294967295L}
    if($accountNumber -le 0){throw 'Steam has no active signed-in account. Sign in, then retry capture.'}

    $steamProcesses=@(Get-Process -Name 'steam' -ErrorAction SilentlyContinue | Where-Object {$_.Path -and (Test-Path -LiteralPath $_.Path -PathType Leaf)})
    if($steamProcesses.Count -ne 1){throw 'Could not identify exactly one running Steam client. Start Steam and retry capture.'}
    $steamRoot=Split-Path -Parent ([string]$steamProcesses[0].Path)
    if([string]::IsNullOrWhiteSpace($steamRoot)){throw 'Could not determine the running Steam installation path.'}
    $accountId=$accountNumber.ToString([Globalization.CultureInfo]::InvariantCulture)
    $videoPath=Join-Path $steamRoot ('userdata\'+$accountId+'\730\local\cfg\cs2_video.txt')
    return [pscustomobject]@{Path=$videoPath;AccountID=$accountId;SteamRoot=$steamRoot}
}

function ConvertFrom-CafeSteamVdfText {
    param([Parameter(Mandatory=$true)][string]$Text)
    if([string]::IsNullOrWhiteSpace($Text) -or $Text.Length -gt 8388608){throw 'Steam Workshop manifest is empty or exceeds the 8 MB safety limit.'}
    $tokens=New-Object 'System.Collections.Generic.List[object]'
    $i=0
    while($i -lt $Text.Length){
        while($i -lt $Text.Length){
            if([char]::IsWhiteSpace($Text[$i])){$i++;continue}
            if($Text[$i] -eq '/' -and $i+1 -lt $Text.Length -and $Text[$i+1] -eq '/'){
                while($i -lt $Text.Length -and $Text[$i] -ne "`n"){$i++}
                continue
            }
            break
        }
        if($i -ge $Text.Length){break}
        $c=$Text[$i]
        if($c -eq '{' -or $c -eq '}'){
            $tokens.Add([pscustomobject]@{Kind=$(if($c -eq '{'){'Open'}else{'Close'});Value=[string]$c})
            $i++
        }elseif($c -eq '"'){
            $i++
            $builder=New-Object System.Text.StringBuilder
            $closed=$false
            while($i -lt $Text.Length){
                $c=$Text[$i]
                if($c -eq '"'){$closed=$true;$i++;break}
                if($c -eq '\' -and $i+1 -lt $Text.Length -and ($Text[$i+1] -eq '\' -or $Text[$i+1] -eq '"')){
                    [void]$builder.Append($Text[$i+1]);$i+=2;continue
                }
                [void]$builder.Append($c);$i++
            }
            if(-not $closed){throw 'Steam Workshop manifest contains an unterminated quoted value.'}
            $tokens.Add([pscustomobject]@{Kind='Text';Value=$builder.ToString()})
        }else{
            $start=$i
            while($i -lt $Text.Length -and -not [char]::IsWhiteSpace($Text[$i]) -and $Text[$i] -ne '{' -and $Text[$i] -ne '}'){
                if($Text[$i] -eq '/' -and $i+1 -lt $Text.Length -and $Text[$i+1] -eq '/') {break}
                $i++
            }
            if($i -eq $start){throw 'Steam Workshop manifest contains an invalid token.'}
            $tokens.Add([pscustomobject]@{Kind='Text';Value=$Text.Substring($start,$i-$start)})
        }
        if($tokens.Count -gt 200000){throw 'Steam Workshop manifest contains too many tokens.'}
    }
    $root=@{}
    $frames=New-Object 'System.Collections.Generic.List[object]'
    $frames.Add([pscustomobject]@{Node=$root;Pending=$null})
    foreach($token in $tokens){
        $frame=$frames[$frames.Count-1]
        if($token.Kind -eq 'Close'){
            if($frames.Count -le 1){throw 'Steam Workshop manifest has an unexpected closing brace.'}
            if($null -ne $frame.Pending){throw 'Steam Workshop manifest has a key without a value.'}
            $frames.RemoveAt($frames.Count-1)
            continue
        }
        if($token.Kind -eq 'Open'){
            if($null -eq $frame.Pending){throw 'Steam Workshop manifest has an object without a key.'}
            if($frames.Count -ge 65){throw 'Steam Workshop manifest nesting exceeds the safety limit.'}
            $child=@{}
            if($frame.Node.ContainsKey([string]$frame.Pending)){throw ('Steam Workshop manifest repeats a key: '+$frame.Pending)}
            $frame.Node.Add([string]$frame.Pending,$child)
            $frame.Pending=$null
            $frames.Add([pscustomobject]@{Node=$child;Pending=$null})
            continue
        }
        if($token.Kind -ne 'Text'){throw 'Steam Workshop manifest expected text.'}
        if($null -eq $frame.Pending){$frame.Pending=[string]$token.Value;continue}
        if($frame.Node.ContainsKey([string]$frame.Pending)){throw ('Steam Workshop manifest repeats a key: '+$frame.Pending)}
        $frame.Node.Add([string]$frame.Pending,[string]$token.Value)
        $frame.Pending=$null
    }
    if($frames.Count -ne 1){throw 'Steam Workshop manifest has an unclosed object.'}
    if($null -ne $frames[0].Pending){throw 'Steam Workshop manifest has a key without a value.'}
    return ,$root
}

function Get-CafeWorkshopManifestSnapshot {
    param([Parameter(Mandatory=$true)][string]$LibraryRoot,[Parameter(Mandatory=$true)][string]$ActiveAccountID)
    $rootText=$LibraryRoot.Replace('/','\').TrimEnd('\')
    if($rootText.StartsWith('\\?\',[StringComparison]::OrdinalIgnoreCase)){$rootText=$rootText.Substring(4)}
    $root=[IO.Path]::GetFullPath($rootText).TrimEnd('\')
    $manifestPath=Join-Path $root 'steamapps\workshop\appworkshop_730.acf'
    $contentRoot=Join-Path $root 'steamapps\workshop\content\730'
    $snapshot=[ordered]@{LibraryRoot=$root;ManifestPath=$manifestPath;ContentRoot=$contentRoot;ManifestHash=$null;Installed=@{};Trusted=$false;Reason='Workshop manifest is unavailable.'}
    if(-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)){
        if(Test-Path -LiteralPath $contentRoot -PathType Container){$snapshot.Reason='Workshop content exists but the Steam manifest is missing.'}
        return [pscustomobject]$snapshot
    }
    try{
        $file=Get-Item -LiteralPath $manifestPath -ErrorAction Stop
        if($file.Length -lt 1 -or $file.Length -gt 8388608){throw 'manifest size is outside the allowed range'}
        $bytes=[IO.File]::ReadAllBytes($manifestPath)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$hash=([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        $text=[Text.Encoding]::UTF8.GetString($bytes)
        if($text.Length -gt 0 -and [int]$text[0] -eq 0xFEFF){$text=$text.Substring(1)}
        $parsed=ConvertFrom-CafeSteamVdfText -Text $text
        if(-not $parsed.ContainsKey('AppWorkshop') -or $parsed.AppWorkshop -isnot [hashtable]){throw 'AppWorkshop section is missing or malformed'}
        $app=$parsed.AppWorkshop
        if([string]$app.appid -cne '730'){throw 'manifest appid is not CS2 (730)'}
        foreach($flag in @('NeedsDownload','NeedsUpdate')){
            $flagValue=0
            if(-not $app.ContainsKey($flag) -or -not [int]::TryParse([string]$app[$flag],[ref]$flagValue)){
                throw ('manifest '+$flag+' state is missing or invalid')
            }
            if($flagValue -ne 0){throw ('Steam reports Workshop '+$(if($flag -eq 'NeedsDownload'){'downloads'}else{'updates'})+' are pending')}
        }
        foreach($relative in @('steamapps\downloading\730','steamapps\workshop\downloads\730','steamapps\workshop\temp\730')){
            $pendingPath=Join-Path $root $relative
            if(Test-Path -LiteralPath $pendingPath -PathType Container){
                try{$pendingItems=@(Get-ChildItem -LiteralPath $pendingPath -Force -ErrorAction Stop)}catch{throw 'Steam download state could not be checked safely'}
                if($pendingItems.Count){throw 'Steam Workshop/game downloads appear to be in progress'}
            }
        }
        if(-not $app.ContainsKey('WorkshopItemsInstalled') -or $app.WorkshopItemsInstalled -isnot [hashtable]){throw 'WorkshopItemsInstalled section is missing or malformed'}
        $installed=@{}
        foreach($id in $app.WorkshopItemsInstalled.Keys){
            $idText=[string]$id
            [UInt64]$parsedId=0
            if($idText -notmatch '^\d{1,20}$' -or -not [UInt64]::TryParse($idText,[ref]$parsedId) -or $parsedId -eq 0){throw 'manifest contains an invalid installed Workshop ID'}
            $item=$app.WorkshopItemsInstalled[$id]
            if($item -isnot [hashtable]){throw ('installed entry '+$idText+' is malformed')}
            [long]$size=0
            if(-not $item.ContainsKey('size') -or -not [long]::TryParse([string]$item.size,[ref]$size) -or $size -lt 0){throw ('installed entry '+$idText+' has an invalid size')}
            $installed[$idText]=$size
        }
        $snapshot.Installed=$installed
        $snapshot.ManifestHash=$hash
        $snapshot.Trusted=$true
        $snapshot.Reason='Steam Workshop manifest was parsed and reports no pending downloads or updates.'
    }catch{
        $snapshot.Reason=$_.Exception.Message
    }
    return [pscustomobject]$snapshot
}

function Get-CafeWorkshopDirectorySize {
    param([Parameter(Mandatory=$true)][string]$Path)
    $stack=New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push($Path)
    [long]$bytes=0
    $visited=0
    while($stack.Count -gt 0){
        $current=$stack.Pop()
        try{$children=@(Get-ChildItem -LiteralPath $current -Force -ErrorAction Stop)}catch{return [pscustomobject]@{Safe=$false;Bytes=$null;Reason='Item files could not be read.'}}
        foreach($child in $children){
            $visited++
            if($visited -gt 50000){return [pscustomobject]@{Safe=$false;Bytes=$null;Reason='Item exceeds the safe scan limit.'}}
            if(($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){return [pscustomobject]@{Safe=$false;Bytes=$null;Reason='Item contains a reparse point.'}}
            if($child.PSIsContainer){$stack.Push($child.FullName)}else{
                try{$bytes+=[long]$child.Length}catch{return [pscustomobject]@{Safe=$false;Bytes=$null;Reason='Item size could not be read.'}}
            }
        }
    }
    return [pscustomobject]@{Safe=$true;Bytes=$bytes;Reason=$null}
}

function Get-CafeWorkshopCleanupSnapshot {
    param([Parameter(Mandatory=$true)][string[]]$LibraryRoots,[Parameter(Mandatory=$true)][string]$ActiveAccountID,
        [Parameter(Mandatory=$true)][AllowEmptyCollection()][string[]]$SubscribedWorkshopIDs)
    [long]$account=0
    if(-not [long]::TryParse($ActiveAccountID,[ref]$account) -or $account -le 0){throw 'Steam has no verifiable signed-in account. Sign in to Steam, then scan again.'}
    $snapshots=New-Object 'System.Collections.Generic.List[object]'
    $subscriptions=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach($id in $SubscribedWorkshopIDs){
        [UInt64]$parsedId=0
        if([string]$id -notmatch '^\d{1,20}$' -or -not [UInt64]::TryParse([string]$id,[ref]$parsedId) -or $parsedId -eq 0){throw 'Steam returned an invalid subscribed Workshop ID.'}
        [void]$subscriptions.Add([string]$id)
    }
    $entries=New-Object 'System.Collections.Generic.List[object]'
    $seenRoots=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $subscriptionStateComplete=$true
    foreach($libraryRoot in $LibraryRoots){
        if([string]::IsNullOrWhiteSpace($libraryRoot)){continue}
        try{
            $rootText=$libraryRoot.Replace('/','\').TrimEnd('\')
            if($rootText.StartsWith('\\?\',[StringComparison]::OrdinalIgnoreCase)){$rootText=$rootText.Substring(4)}
            $root=[IO.Path]::GetFullPath($rootText).TrimEnd('\')
        }catch{continue}
        if(-not $seenRoots.Add($root)){continue}
        $library=Get-CafeWorkshopManifestSnapshot -LibraryRoot $root -ActiveAccountID $ActiveAccountID
        $snapshots.Add($library)
        if(-not $library.Trusted -and ((Test-Path -LiteralPath $library.ManifestPath -PathType Leaf) -or (Test-Path -LiteralPath $library.ContentRoot -PathType Container))){$subscriptionStateComplete=$false}
        if(-not (Test-Path -LiteralPath $library.ContentRoot -PathType Container)){continue}
        try{$contentRootInfo=Get-Item -LiteralPath $library.ContentRoot -Force -ErrorAction Stop}catch{continue}
        if(($contentRootInfo.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
            $entries.Add([pscustomobject]@{WorkshopID='';LibraryRoot=$root;Path=$library.ContentRoot;Bytes=$null;Status='Unknown — content path is a reparse point';CanRemove=$false;Reason='Content root is not a normal directory.'})
            continue
        }
        try{$folders=@(Get-ChildItem -LiteralPath $library.ContentRoot -Directory -Force -ErrorAction Stop)}catch{continue}
        $folderIDs=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach($folder in $folders){
            $id=[string]$folder.Name
            [UInt64]$parsedId=0
            if($id -notmatch '^\d{1,20}$' -or -not [UInt64]::TryParse($id,[ref]$parsedId) -or $parsedId -eq 0){continue}
            [void]$folderIDs.Add($id)
            $full=[IO.Path]::GetFullPath($folder.FullName)
            $prefix=[IO.Path]::GetFullPath($library.ContentRoot).TrimEnd('\')+[IO.Path]::DirectorySeparatorChar
            if(-not $full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){continue}
            $size=Get-CafeWorkshopDirectorySize -Path $full
            $trusted=$library.Trusted
            $subscribed=$subscriptions.Contains($id)
            $canRemove=$subscriptionStateComplete -and $trusted -and -not $subscribed -and $size.Safe
            $status=if($subscribed){'Keep — subscribed'}elseif(-not $subscriptionStateComplete){'Unknown — local Workshop state incomplete'}elseif(-not $trusted){'Unknown — local Workshop state unverified'}elseif(-not $size.Safe){'Unknown — unsafe or unreadable item'}else{'Removable — not subscribed to by this account'}
            $reason=if($subscribed){'Steamworks reports this item subscribed by the active Steam account.'}elseif(-not $subscriptionStateComplete){'At least one library containing CS2 Workshop state has an unavailable or unverified manifest.'}elseif(-not $trusted){$library.Reason}else{$size.Reason}
            $entries.Add([pscustomobject]@{WorkshopID=$id;LibraryRoot=$root;Path=$full;Bytes=$size.Bytes;Status=$status;IsSubscribed=$subscribed;IsStaleManifest=$false;CanRemove=$canRemove;Reason=$reason})
        }
        if($library.Trusted){
            foreach($id in $library.Installed.Keys){
                if($folderIDs.Contains([string]$id)){continue}
                $subscribed=$subscriptions.Contains([string]$id)
                $canRemove=$subscriptionStateComplete -and -not $subscribed
                $status=if($subscribed){'Keep — subscribed'}elseif(-not $subscriptionStateComplete){'Unknown — subscription state incomplete'}else{'Manifest only — local folder missing'}
                $reason=if($subscribed){'Steamworks reports this item subscribed by the active Steam account.'}elseif(-not $subscriptionStateComplete){'At least one library containing CS2 Workshop state has an unavailable or unverified manifest.'}else{'The local folder is gone, but Steam still has this item in its Workshop manifest.'}
                $missingPath=Join-Path $library.ContentRoot ([string]$id)
                $entries.Add([pscustomobject]@{WorkshopID=[string]$id;LibraryRoot=$root;Path=$missingPath;Bytes=0L;Status=$status;IsSubscribed=$subscribed;IsStaleManifest=$true;CanRemove=$canRemove;Reason=$reason})
            }
        }
    }
    foreach($entry in $entries){
        if($entry.WorkshopID -and $subscriptions.Contains([string]$entry.WorkshopID)){
            $entry.CanRemove=$false
            $entry.Status='Keep — subscribed'
            $entry.Reason='Steamworks reports this item subscribed by the active Steam account.'
        }elseif(-not $subscriptionStateComplete -and $entry.CanRemove){
            $entry.CanRemove=$false
            $entry.Status='Unknown — subscription state incomplete'
            $entry.Reason='At least one library containing CS2 Workshop state has an unavailable or unverified manifest.'
        }
    }
    $signature=New-Object 'System.Collections.Generic.List[string]'
    foreach($library in @($snapshots|Sort-Object LibraryRoot)){$signature.Add(([string]$library.LibraryRoot)+'|'+[string]$library.ManifestHash+'|'+[string]$library.Trusted)}
    $signature.Add('SteamUGCSubscriptions='+(@($subscriptions|Sort-Object) -join ','))
    $signatureText=$signature -join "`n"
    $signatureHash=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($signatureText))
    return [pscustomobject]@{AccountID=$ActiveAccountID;Libraries=@($snapshots.ToArray());Subscriptions=@($subscriptions|Sort-Object);Entries=@($entries.ToArray());ManifestSignature=$signatureHash;ScannedAt=[DateTime]::UtcNow}
}

function Get-CafeSteamSubscribedWorkshopIDs {
    param([Parameter(Mandatory=$true)][string[]]$LibraryRoots,[Parameter(Mandatory=$true)][string]$ActiveAccountID)
    $active=Get-CafeActiveSteamVideoFile
    if([string]$active.AccountID -cne $ActiveAccountID){throw 'The active Steam account changed before the Workshop subscription scan.'}
    $dllPaths=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach($root in $LibraryRoots){
        $install=Get-CS2InstallFromManifest -LibraryRoot $root
        if(-not $install){continue}
        $path=Join-Path $install.InstallRoot 'game\bin\win64\steam_api64.dll'
        if(Test-Path -LiteralPath $path -PathType Leaf){[void]$dllPaths.Add([IO.Path]::GetFullPath($path))}
    }
    if($dllPaths.Count -ne 1){throw 'Could not identify one installed CS2 Steamworks API library for reading the signed-in account subscriptions.'}
    $dllPath=@($dllPaths)[0]
    $helperScript=@'
param([Parameter(Mandatory=$true)][string]$DllPath)
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class CafeSteamWorkshopChildNative {
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool SetDllDirectory(string path);
    public static string Run(string dllPath) {
        if(!SetDllDirectory(System.IO.Path.GetDirectoryName(dllPath))) throw new InvalidOperationException("Could not load the installed CS2 Steamworks API safely.");
        IntPtr errorBuffer=Marshal.AllocHGlobal(1024);
        bool initialized=false;
        try {
            for(int i=0;i<1024;i++) Marshal.WriteByte(errorBuffer,i,0);
            int initResult=SteamAPI_InitFlat(errorBuffer);
            string nativeMessage=Marshal.PtrToStringAnsi(errorBuffer);
            if(initResult!=0) throw new InvalidOperationException("Steam could not provide the signed-in account Workshop list"+(String.IsNullOrEmpty(nativeMessage)?".":": "+nativeMessage));
            initialized=true;
            int user=SteamAPI_GetHSteamUser();
            if(user<=0) throw new InvalidOperationException("Steamworks did not return a signed-in Steam user handle.");
            IntPtr ugc=IntPtr.Zero;
            for(int version=21;version>=14;version--) {
                IntPtr candidate=SteamInternal_FindOrCreateUserInterface(user,String.Format("STEAMUGC_INTERFACE_VERSION{0:D3}",version));
                if(candidate!=IntPtr.Zero) { ugc=candidate; break; }
            }
            if(ugc==IntPtr.Zero) throw new InvalidOperationException("The installed Steamworks runtime does not expose a compatible Workshop interface.");
            uint count=SteamAPI_ISteamUGC_GetNumSubscribedItems(ugc,true);
            if(count>200000) throw new InvalidOperationException("Steam returned an unexpected number of subscribed Workshop items.");
            ulong[] ids=new ulong[count];
            uint returned=SteamAPI_ISteamUGC_GetSubscribedItems(ugc,ids,count,true);
            if(returned!=count) throw new InvalidOperationException("Steam subscription data changed while it was being read; scan again.");
            string[] values=new string[count];
            for(int i=0;i<count;i++) values[i]=ids[i].ToString(System.Globalization.CultureInfo.InvariantCulture);
            return values.Length==0 ? "[]" : "[\""+String.Join("\",\"",values)+"\"]";
        } finally {
            if(initialized) SteamAPI_Shutdown();
            Marshal.FreeHGlobal(errorBuffer);
        }
    }
    [DllImport("steam_api64.dll", CallingConvention=CallingConvention.Cdecl, ExactSpelling=true)] private static extern int SteamAPI_InitFlat(IntPtr errorMessage);
    [DllImport("steam_api64.dll", CallingConvention=CallingConvention.Cdecl, ExactSpelling=true)] private static extern void SteamAPI_Shutdown();
    [DllImport("steam_api64.dll", CallingConvention=CallingConvention.Cdecl, ExactSpelling=true)] private static extern int SteamAPI_GetHSteamUser();
    [DllImport("steam_api64.dll", CallingConvention=CallingConvention.Cdecl, ExactSpelling=true, CharSet=CharSet.Ansi)] private static extern IntPtr SteamInternal_FindOrCreateUserInterface(int user, string version);
    [DllImport("steam_api64.dll", CallingConvention=CallingConvention.Cdecl, ExactSpelling=true)] private static extern uint SteamAPI_ISteamUGC_GetNumSubscribedItems(IntPtr ugc, [MarshalAs(UnmanagedType.I1)] bool includeLocallyDisabled);
    [DllImport("steam_api64.dll", CallingConvention=CallingConvention.Cdecl, ExactSpelling=true)] private static extern uint SteamAPI_ISteamUGC_GetSubscribedItems(IntPtr ugc, [Out] ulong[] ids, uint maxEntries, [MarshalAs(UnmanagedType.I1)] bool includeLocallyDisabled);
}
"@
try {
    [Console]::Out.WriteLine([CafeSteamWorkshopChildNative]::Run($DllPath))
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
'@
    $helperPath=Join-Path ([IO.Path]::GetTempPath()) ('CafeWorkshopSubscriptions-'+[Guid]::NewGuid().ToString('N')+'.ps1')
    $utf8NoBom=New-Object Text.UTF8Encoding($false)
    $process=$null
    try{
        [IO.File]::WriteAllText($helperPath,$helperScript,$utf8NoBom)
        $startInfo=New-Object Diagnostics.ProcessStartInfo
        $startInfo.FileName=Join-Path $PSHOME 'powershell.exe'
        $startInfo.Arguments='-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$helperPath+'" -DllPath "'+$dllPath+'"'
        $startInfo.WorkingDirectory=Split-Path -Parent $dllPath
        $startInfo.UseShellExecute=$false;$startInfo.CreateNoWindow=$true
        $startInfo.RedirectStandardOutput=$true;$startInfo.RedirectStandardError=$true
        $startInfo.EnvironmentVariables['SteamAppId']='730';$startInfo.EnvironmentVariables['SteamGameId']='730'
        $process=New-Object Diagnostics.Process
        $process.StartInfo=$startInfo
        if(-not $process.Start()){throw 'Could not start the isolated Steam subscription reader.'}
        $stdoutTask=$process.StandardOutput.ReadToEndAsync()
        $stderrTask=$process.StandardError.ReadToEndAsync()
        if(-not $process.WaitForExit(30000)){
            try{$process.Kill()}catch{}
            [void]$process.WaitForExit(5000)
            throw 'Steam took too long to return the signed-in account Workshop list.'
        }
        [void]$process.WaitForExit()
        $output=$stdoutTask.GetAwaiter().GetResult().Trim()
        $errorText=$stderrTask.GetAwaiter().GetResult().Trim()
        if($process.ExitCode -ne 0){throw ('Steam could not provide the signed-in account Workshop list'+$(if($errorText){': '+$errorText}else{'.'}))}
        $jsonPattern='^\s*\[(?:\s*"(?<id>\d{1,20})"\s*(?:,\s*"(?<id>\d{1,20})"\s*)*)?\]\s*$'
        $jsonMatch=[regex]::Match($output,$jsonPattern)
        if(-not $jsonMatch.Success){throw 'Steam returned a malformed Workshop subscription list.'}
        $ids=New-Object 'System.Collections.Generic.List[string]'
        foreach($match in [regex]::Matches($output,'"(?<id>\d{1,20})"')){
            [UInt64]$parsedId=0
            if(-not [UInt64]::TryParse($match.Groups['id'].Value,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$parsedId) -or $parsedId -eq 0){throw 'Steam returned an invalid Workshop subscription ID.'}
            $ids.Add($parsedId.ToString([Globalization.CultureInfo]::InvariantCulture))
        }
        $after=Get-CafeActiveSteamVideoFile
        if([string]$after.AccountID -cne $ActiveAccountID){throw 'The active Steam account changed during the Workshop subscription scan.'}
        return @($ids.ToArray()|Sort-Object -Unique)
    }finally{
        if($process){$process.Dispose()}
        if(Test-Path -LiteralPath $helperPath -PathType Leaf){Remove-Item -LiteralPath $helperPath -Force -ErrorAction SilentlyContinue}
    }
}

function ConvertFrom-CafeWorkshopPublishedDetails {
    param([Parameter(Mandatory=$true)]$Response,[Parameter(Mandatory=$true)][string[]]$WorkshopIDs)
    $wanted=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach($id in $WorkshopIDs){[void]$wanted.Add([string]$id)}
    $details=@{}
    foreach($item in @($Response.response.publishedfiledetails)){
        $id=[string]$item.publishedfileid
        if(-not $wanted.Contains($id)){continue}
        $title=[Net.WebUtility]::HtmlDecode([string]$item.title)
        if([string]::IsNullOrWhiteSpace($title)){$title='Workshop item '+$id}
        $description=[Net.WebUtility]::HtmlDecode([string]$item.description)
        $description=$description -replace '(?is)<[^>]*>',' ' -replace '\[/?[A-Za-z]+(?:=[^\]]*)?\]',' '
        $description=[regex]::Replace($description,'\s+',' ').Trim()
        if($description.Length -gt 1200){$description=$description.Substring(0,1197)+'...'}
        $details[$id]=[pscustomobject]@{Title=$title;Description=$description}
    }
    return ,$details
}

function Get-CafeWorkshopPublishedDetails {
    param([Parameter(Mandatory=$true)][AllowEmptyCollection()][string[]]$WorkshopIDs)
    $ids=@($WorkshopIDs|Where-Object{$_ -match '^\d{1,20}$'}|Sort-Object -Unique)
    if(-not $ids.Count){return @{}}
    $allDetails=@{}
    for($offset=0;$offset -lt $ids.Count;$offset+=100){
        $end=[Math]::Min($offset+99,$ids.Count-1)
        $batch=@($ids[$offset..$end])
        $pairs=New-Object 'System.Collections.Generic.List[string]'
        $pairs.Add('itemcount='+[uri]::EscapeDataString([string]$batch.Count))
        for($i=0;$i -lt $batch.Count;$i++){$pairs.Add('publishedfileids['+$i+']='+[uri]::EscapeDataString([string]$batch[$i]))}
        try{
            $workshopUri='https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/'
            $response=Invoke-CafeTimedRequest -Name 'Steam Workshop metadata' -Uri $workshopUri -Request {
                Invoke-RestMethod -Uri $workshopUri -Method Post -ContentType 'application/x-www-form-urlencoded' -Body ($pairs -join '&') -TimeoutSec 8 -ErrorAction Stop
            }
            $batchDetails=ConvertFrom-CafeWorkshopPublishedDetails -Response $response -WorkshopIDs $batch
            foreach($id in $batchDetails.Keys){$allDetails[$id]=$batchDetails[$id]}
        }catch{
            Write-Log ('Steam Workshop names and descriptions were unavailable for one metadata batch: '+$_.Exception.Message) 'WARN'
        }
    }
    return ,$allDetails
}

function Get-CafeWorkshopSelectionEntries {
    param([Parameter(Mandatory=$true)][object[]]$Entries,[switch]$OnlyUnsubscribed)
    if($OnlyUnsubscribed){return @($Entries|Where-Object{$_.CanRemove -and -not $_.IsSubscribed})}
    return @($Entries|Where-Object{$_.CanRemove})
}

function Remove-CafeWorkshopManifestEntries {
    param([Parameter(Mandatory=$true)][string]$Text,[Parameter(Mandatory=$true)][string[]]$WorkshopIDs)
    $parsed=ConvertFrom-CafeSteamVdfText -Text $Text
    if(-not $parsed.ContainsKey('AppWorkshop') -or $parsed.AppWorkshop -isnot [hashtable] -or [string]$parsed.AppWorkshop.appid -cne '730'){
        throw 'Refusing to edit a manifest that is not a valid CS2 Workshop manifest.'
    }
    $wanted=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach($id in $WorkshopIDs){
        [UInt64]$parsedId=0
        if([string]$id -notmatch '^\d{1,20}$' -or -not [UInt64]::TryParse([string]$id,[ref]$parsedId) -or $parsedId -eq 0){throw 'Refusing to edit a manifest using an invalid Workshop ID.'}
        [void]$wanted.Add([string]$id)
    }
    if(-not $wanted.Count){throw 'No Workshop IDs were provided for manifest cleanup.'}

    $tokens=New-Object 'System.Collections.Generic.List[object]'
    $i=0
    while($i -lt $Text.Length){
        while($i -lt $Text.Length){
            if([char]::IsWhiteSpace($Text[$i])){$i++;continue}
            if($Text[$i] -eq '/' -and $i+1 -lt $Text.Length -and $Text[$i+1] -eq '/'){
                while($i -lt $Text.Length -and $Text[$i] -ne "`n"){$i++}
                continue
            }
            break
        }
        if($i -ge $Text.Length){break}
        $start=$i;$c=$Text[$i]
        if($c -eq '{' -or $c -eq '}'){
            $tokens.Add([pscustomobject]@{Kind=$(if($c -eq '{'){'Open'}else{'Close'});Value=[string]$c;Start=$start;End=($i+1)})
            $i++
        }elseif($c -eq '"'){
            $i++;$builder=New-Object System.Text.StringBuilder;$closed=$false
            while($i -lt $Text.Length){
                $c=$Text[$i]
                if($c -eq '"'){$closed=$true;$i++;break}
                if($c -eq '\' -and $i+1 -lt $Text.Length -and ($Text[$i+1] -eq '\' -or $Text[$i+1] -eq '"')){[void]$builder.Append($Text[$i+1]);$i+=2;continue}
                [void]$builder.Append($c);$i++
            }
            if(-not $closed){throw 'Steam Workshop manifest contains an unterminated quoted value.'}
            $tokens.Add([pscustomobject]@{Kind='Text';Value=$builder.ToString();Start=$start;End=$i})
        }else{
            while($i -lt $Text.Length -and -not [char]::IsWhiteSpace($Text[$i]) -and $Text[$i] -ne '{' -and $Text[$i] -ne '}'){
                if($Text[$i] -eq '/' -and $i+1 -lt $Text.Length -and $Text[$i+1] -eq '/') {break}
                $i++
            }
            if($i -eq $start){throw 'Steam Workshop manifest contains an invalid token.'}
            $tokens.Add([pscustomobject]@{Kind='Text';Value=$Text.Substring($start,$i-$start);Start=$start;End=$i})
        }
        if($tokens.Count -gt 200000){throw 'Steam Workshop manifest contains too many tokens.'}
    }
    $stack=New-Object 'System.Collections.Generic.List[object]'
    $stack.Add([pscustomobject]@{Path='';Pending=$null;PendingStart=-1;KeyStart=-1;TargetID=$null})
    $ranges=New-Object 'System.Collections.Generic.List[object]'
    foreach($token in $tokens){
        $frame=$stack[$stack.Count-1]
        if($token.Kind -eq 'Close'){
            if($stack.Count -le 1){throw 'Steam Workshop manifest has an unexpected closing brace.'}
            if($null -ne $frame.Pending){throw 'Steam Workshop manifest has a key without a value.'}
            if($frame.TargetID){$ranges.Add([pscustomobject]@{ID=$frame.TargetID;Start=$frame.KeyStart;End=$token.End})}
            $stack.RemoveAt($stack.Count-1)
        }elseif($token.Kind -eq 'Open'){
            if($null -eq $frame.Pending){throw 'Steam Workshop manifest has an object without a key.'}
            $name=[string]$frame.Pending
            $parentPath=[string]$frame.Path
            $path=if($parentPath){$parentPath+'/'+$name}else{$name}
            $targetID=$null
            if($parentPath -in @('AppWorkshop/WorkshopItemsInstalled','AppWorkshop/WorkshopItemDetails') -and $wanted.Contains($name)){$targetID=$name}
            $keyStart=[int]$frame.PendingStart
            $frame.Pending=$null;$frame.PendingStart=-1
            $stack.Add([pscustomobject]@{Path=$path;Pending=$null;PendingStart=-1;KeyStart=$keyStart;TargetID=$targetID})
        }else{
            if($null -eq $frame.Pending){$frame.Pending=[string]$token.Value;$frame.PendingStart=[int]$token.Start}
            else{$frame.Pending=$null;$frame.PendingStart=-1}
        }
    }
    if($stack.Count -ne 1 -or $null -ne $stack[0].Pending){throw 'Steam Workshop manifest has an unclosed object or incomplete key.'}
    if(-not $ranges.Count){return [pscustomobject]@{Text=$Text;Changed=$false;RemovedIDs=@()}}
    $result=[System.Text.StringBuilder]::new($Text)
    foreach($range in @($ranges|Sort-Object Start -Descending)){$result.Remove([int]$range.Start,[int]($range.End-$range.Start))|Out-Null}
    return [pscustomobject]@{Text=$result.ToString();Changed=$true;RemovedIDs=@($ranges|Select-Object -ExpandProperty ID -Unique)}
}

function Update-CafeWorkshopManifest {
    param([Parameter(Mandatory=$true)][string]$ManifestPath,[Parameter(Mandatory=$true)][string]$ExpectedHash,
        [Parameter(Mandatory=$true)][string[]]$WorkshopIDs)
    if(-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)){throw 'Steam Workshop manifest disappeared before cleanup.'}
    $bytes=[IO.File]::ReadAllBytes($ManifestPath)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$currentHash=([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($currentHash -cne $ExpectedHash){throw 'Steam Workshop manifest changed during cleanup. Nothing else was removed; scan again.'}
    $hasBom=$bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $text=[Text.Encoding]::UTF8.GetString($bytes)
    if($hasBom){$text=$text.Substring(1)}
    $edit=Remove-CafeWorkshopManifestEntries -Text $text -WorkshopIDs $WorkshopIDs
    if(-not $edit.Changed){return [pscustomobject]@{Changed=$false;Hash=$currentHash;BackupPath=$null;RemovedIDs=@()}}
    $backup=$ManifestPath+'.cafelauncher-'+[DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8)+'.bak'
    $temporary=$ManifestPath+'.cafelauncher-'+[Guid]::NewGuid().ToString('N')+'.tmp'
    $replaced=$false
    try{
        $encoding=New-Object Text.UTF8Encoding($hasBom)
        [IO.File]::WriteAllText($temporary,[string]$edit.Text,$encoding)
        $parsedAfter=ConvertFrom-CafeSteamVdfText -Text ([string]$edit.Text)
        if(-not $parsedAfter.ContainsKey('AppWorkshop') -or [string]$parsedAfter.AppWorkshop.appid -cne '730'){
            throw 'Updated Steam Workshop manifest did not pass validation; original is unchanged.'
        }
        [IO.File]::Replace($temporary,$ManifestPath,$backup)
        $replaced=$true
        $updated=[IO.File]::ReadAllBytes($ManifestPath)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$updatedHash=([BitConverter]::ToString($sha.ComputeHash($updated))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        return [pscustomobject]@{Changed=$true;Hash=$updatedHash;BackupPath=$backup;RemovedIDs=@($edit.RemovedIDs)}
    }catch{
        if(-not $replaced -and (Test-Path -LiteralPath $backup -PathType Leaf)){Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue}
        throw
    }finally{
        if(Test-Path -LiteralPath $temporary -PathType Leaf){Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue}
    }
}

function Get-CafeActiveWorkshopContext {
    $active=Get-CafeActiveSteamVideoFile
    $steamProcesses=@(Get-Process -Name 'steam' -ErrorAction SilentlyContinue | Where-Object {$_.Path -and (Test-Path -LiteralPath $_.Path -PathType Leaf)})
    if($steamProcesses.Count -ne 1){throw 'Could not identify exactly one running Steam client. Keep Steam open and retry.'}
    $libraryRoots=@(Get-SteamLibraryRoots)
    $subscriptions=@(Get-CafeSteamSubscribedWorkshopIDs -LibraryRoots $libraryRoots -ActiveAccountID ([string]$active.AccountID))
    return [pscustomobject]@{AccountID=[string]$active.AccountID;SteamRoot=[string]$active.SteamRoot;LibraryRoots=$libraryRoots;SubscriptionIDs=$subscriptions}
}

function Remove-CafeWorkshopItems {
    param([Parameter(Mandatory=$true)]$Preview,[Parameter(Mandatory=$true)]$FreshSnapshot,
        [Parameter(Mandatory=$true)][object[]]$SelectedEntries,[switch]$Confirmed)
    if(-not $Confirmed){throw 'Workshop removal requires an explicit confirmation.'}
    if($Preview.AccountID -cne $FreshSnapshot.AccountID){throw 'The active Steam account changed after the scan. Nothing was removed; scan again.'}
    if($Preview.ManifestSignature -cne $FreshSnapshot.ManifestSignature){throw 'Steam Workshop subscription data changed after the scan. Nothing was removed; scan again.'}
    if(@(Get-Process -Name 'cs2' -ErrorAction SilentlyContinue).Count){throw 'Close CS2 before removing Workshop files.'}
    $results=New-Object 'System.Collections.Generic.List[object]'
    $seenPaths=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $manifestHashes=@{}
    foreach($selection in $SelectedEntries){
        $id=[string]$selection.WorkshopID
        $selectedPath=[string]$selection.Path
        if(-not $seenPaths.Add($selectedPath)){continue}
        $previewEntry=@($Preview.Entries|Where-Object{$_.WorkshopID -ceq $id -and $_.CanRemove -and [string]::Equals([string]$_.Path,$selectedPath,[StringComparison]::OrdinalIgnoreCase)})|Select-Object -First 1
        $freshEntry=@($FreshSnapshot.Entries|Where-Object{$_.WorkshopID -ceq $id -and $_.CanRemove -and [string]::Equals([string]$_.Path,$selectedPath,[StringComparison]::OrdinalIgnoreCase)})|Select-Object -First 1
        if(-not $previewEntry -or -not $freshEntry){throw ('Workshop item '+$id+' is no longer a safe cleanup candidate. Nothing further was removed.')}
        if(@($FreshSnapshot.Subscriptions|Where-Object{[string]$_ -ceq $id}).Count){throw ('Workshop item '+$id+' is currently subscribed and cannot be cleaned up.')}
        $path=[IO.Path]::GetFullPath([string]$freshEntry.Path)
        $libraryRoot=[string]$freshEntry.LibraryRoot
        $contentRoot=[IO.Path]::GetFullPath((Join-Path $libraryRoot 'steamapps\workshop\content\730')).TrimEnd('\')
        $expectedPath=[IO.Path]::GetFullPath((Join-Path $contentRoot $id))
        if(-not [string]::Equals($path,$expectedPath,[StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $path) -cne $id){throw ('Refusing to change a path outside the expected CS2 Workshop item directory: '+$id)}
        $isStaleManifest=($freshEntry.IsStaleManifest -eq $true)
        if($isStaleManifest){
            if(Test-Path -LiteralPath $path){throw ('The local folder for stale Workshop manifest entry '+$id+' reappeared. Scan again.')}
        }else{
            $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
            if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw ('Workshop item is no longer a safe normal directory: '+$id)}
            $check=Get-CafeWorkshopDirectorySize -Path $path
            if(-not $check.Safe){throw ('Workshop item became unsafe after the preview: '+$id+' ('+$check.Reason+')')}
        }
        $libraryState=@($FreshSnapshot.Libraries|Where-Object{[string]::Equals([string]$_.LibraryRoot,$libraryRoot,[StringComparison]::OrdinalIgnoreCase)}|Select-Object -First 1)
        if(-not $libraryState -or -not $libraryState[0].Trusted){throw ('Steam Workshop manifest is no longer verified for '+$id+'.')}
        $manifestPath=[string]$libraryState[0].ManifestPath
        $manifestKey=$libraryRoot.ToLowerInvariant()
        $expectedHash=if($manifestHashes.ContainsKey($manifestKey)){[string]$manifestHashes[$manifestKey]}else{[string]$libraryState[0].ManifestHash}
        $manifestBackup=$null
        try{
            $manifestUpdate=Update-CafeWorkshopManifest -ManifestPath $manifestPath -ExpectedHash $expectedHash -WorkshopIDs @($id)
            $manifestHashes[$manifestKey]=[string]$manifestUpdate.Hash
            $manifestBackup=$manifestUpdate.BackupPath
            if(-not $isStaleManifest){Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop}
            $results.Add([pscustomobject]@{WorkshopID=$id;Status='Removed';Bytes=[long]$freshEntry.Bytes;Path=$path;ManifestBackup=$manifestBackup})
            Write-Log ('Workshop cleanup removed local item and stale manifest entry '+$id+' from '+$libraryRoot)
        }catch{
            $message=$_.Exception.Message
            $results.Add([pscustomobject]@{WorkshopID=$id;Status='Failed';Bytes=0L;Path=$path;Error=$message;ManifestBackup=$manifestBackup})
            Write-Log ('Workshop cleanup failed for item '+$id+': '+$_.Exception.Message) 'ERROR'
        }
    }
    return $results.ToArray()
}

function Show-CafeWorkshopCleanupDialog {
    $dialog=New-Object System.Windows.Forms.Form
    $dialog.Text='CS2 Workshop Cleanup - CafeLauncher'
    $dialog.ClientSize=[System.Drawing.Size]::new(1040,650)
    $dialog.MinimumSize=[System.Drawing.Size]::new(900,540)
    $dialog.StartPosition='CenterParent'
    $dialog.BackColor=$BG
    $dialog.ForeColor=$WHITE
    $dialog.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $intro=New-CafeLabel -Text 'Subscriptions come from the signed-in Steam account. Select safe unsubscribed items or stale manifest entries; manifest edits get a timestamped backup.' -FontSize 9
    $intro.Location=[System.Drawing.Point]::new(14,12);$intro.Size=[System.Drawing.Size]::new(1000,38);$intro.Anchor='Top,Left,Right'
    $dialog.Controls.Add($intro)
    $status=New-CafeLabel -Text 'Scan requires Steam to be running and signed in.' -FontSize 9
    $status.Location=[System.Drawing.Point]::new(14,51);$status.Size=[System.Drawing.Size]::new(1000,28);$status.Anchor='Top,Left,Right'
    $dialog.Controls.Add($status)
    $list=New-Object System.Windows.Forms.ListView
    $list.Location=[System.Drawing.Point]::new(14,84);$list.Size=[System.Drawing.Size]::new(1000,475);$list.Anchor='Top,Bottom,Left,Right'
    $list.View='Details';$list.CheckBoxes=$true;$list.FullRowSelect=$true;$list.GridLines=$true;$list.ShowItemToolTips=$true
    $list.BackColor=$PANEL;$list.ForeColor=$WHITE
    [void]$list.Columns.Add('Workshop name',220)
    [void]$list.Columns.Add('Workshop ID',115)
    [void]$list.Columns.Add('Estimated size',110)
    [void]$list.Columns.Add('Status',250)
    [void]$list.Columns.Add('Description',300)
    $dialog.Controls.Add($list)
    $scanButton=New-Object System.Windows.Forms.Button;$scanButton.Text='Scan again';$scanButton.Location=[System.Drawing.Point]::new(14,585);$scanButton.Size=[System.Drawing.Size]::new(120,38);Style-CafeButton -Button $scanButton;$scanButton.Anchor='Bottom,Left';$dialog.Controls.Add($scanButton)
    $selectAllButton=New-Object System.Windows.Forms.Button;$selectAllButton.Text='Select all';$selectAllButton.Location=[System.Drawing.Point]::new(145,585);$selectAllButton.Size=[System.Drawing.Size]::new(130,38);Style-CafeButton -Button $selectAllButton;$selectAllButton.Anchor='Bottom,Left';$dialog.Controls.Add($selectAllButton)
    $selectUnsubscribedButton=New-Object System.Windows.Forms.Button;$selectUnsubscribedButton.Text='Select unsubscribed';$selectUnsubscribedButton.Location=[System.Drawing.Point]::new(286,585);$selectUnsubscribedButton.Size=[System.Drawing.Size]::new(190,38);Style-CafeButton -Button $selectUnsubscribedButton;$selectUnsubscribedButton.Anchor='Bottom,Left';$dialog.Controls.Add($selectUnsubscribedButton)
    $removeButton=New-Object System.Windows.Forms.Button;$removeButton.Text='Remove selected';$removeButton.Location=[System.Drawing.Point]::new(685,585);$removeButton.Size=[System.Drawing.Size]::new(160,38);Style-CafeButton -Button $removeButton;$removeButton.BackColor=[System.Drawing.Color]::FromArgb(150,62,62);$removeButton.Anchor='Bottom,Right';$dialog.Controls.Add($removeButton)
    $closeButton=New-Object System.Windows.Forms.Button;$closeButton.Text='Close';$closeButton.Location=[System.Drawing.Point]::new(865,585);$closeButton.Size=[System.Drawing.Size]::new(149,38);Style-CafeButton -Button $closeButton;$closeButton.Anchor='Bottom,Right';$closeButton.Add_Click({$dialog.Close()}.GetNewClosure());$dialog.Controls.Add($closeButton)
    $state=[pscustomobject]@{Snapshot=$null}
    $list.Add_ItemCheck({param($sender,$eventArgs)
        if($eventArgs.Index -ge 0 -and $eventArgs.Index -lt $sender.Items.Count -and -not $sender.Items[$eventArgs.Index].Tag.CanRemove){$eventArgs.NewValue=$eventArgs.CurrentValue}
    }.GetNewClosure())
    $selectAllButton.Add_Click({
        foreach($item in $list.Items){$item.Checked=($item.Tag.CanRemove -eq $true)}
    }.GetNewClosure())
    $selectUnsubscribedButton.Add_Click({
        foreach($item in $list.Items){$item.Checked=($item.Tag.CanRemove -eq $true -and -not $item.Tag.IsSubscribed)}
    }.GetNewClosure())
    $scanAction={
        $scanButton.Enabled=$false;$removeButton.Enabled=$false;$status.Text='Scanning Steam Workshop manifests and local CS2 content...'
        try{
            $context=Get-CafeActiveWorkshopContext
            $scan=Get-CafeWorkshopCleanupSnapshot -LibraryRoots $context.LibraryRoots -ActiveAccountID $context.AccountID -SubscribedWorkshopIDs $context.SubscriptionIDs
            $metadata=Get-CafeWorkshopPublishedDetails -WorkshopIDs @($scan.Entries|Where-Object{$_.WorkshopID}|ForEach-Object{$_.WorkshopID}|Sort-Object -Unique)
            $state.Snapshot=$scan
            $list.BeginUpdate();$list.Items.Clear()
            foreach($entry in $scan.Entries){
                $sizeText=if($null -eq $entry.Bytes){'Unknown'}else{('{0:N1} MB' -f ([double]$entry.Bytes/1MB))}
                $details=$metadata[[string]$entry.WorkshopID]
                $title=if($details){[string]$details.Title}else{'Workshop item '+[string]$entry.WorkshopID}
                $description=if($details){[string]$details.Description}else{'Description unavailable'}
                $item=New-Object System.Windows.Forms.ListViewItem($title)
                [void]$item.SubItems.Add([string]$entry.WorkshopID);[void]$item.SubItems.Add($sizeText);[void]$item.SubItems.Add([string]$entry.Status);[void]$item.SubItems.Add($description);$item.Tag=$entry
                $item.ToolTipText=$title+' ('+[string]$entry.WorkshopID+')'+[Environment]::NewLine+$description
                if($entry.CanRemove){$item.ForeColor=$WHITE}else{$item.ForeColor=$MUTED}
                [void]$list.Items.Add($item)
            }
            $list.EndUpdate()
            $candidateCount=@($scan.Entries|Where-Object{$_.CanRemove}).Count
            $keepCount=@($scan.Entries|Where-Object{$_.Status -like 'Keep*'}).Count
            $unknownCount=@($scan.Entries|Where-Object{$_.Status -like 'Unknown*'}).Count
            $status.Text=('Account verified for this scan. '+$keepCount+' subscribed item(s) protected; '+$candidateCount+' removable; '+$unknownCount+' unknown/protected.')
            $removeButton.Enabled=($candidateCount -gt 0)
            Write-Log ('Workshop cleanup scan completed: keep='+$keepCount+'; candidates='+$candidateCount+'; protected/unknown='+$unknownCount)
        }catch{
            $state.Snapshot=$null;$list.Items.Clear();$status.Text='Scan unavailable: '+$_.Exception.Message
            Write-Log ('Workshop cleanup scan refused: '+$_.Exception.Message) 'WARN'
        }finally{$scanButton.Enabled=$true}
    }.GetNewClosure()
    $scanButton.Add_Click({& $scanAction}.GetNewClosure())
    $removeButton.Add_Click({
        if(-not $state.Snapshot){[void][System.Windows.Forms.MessageBox]::Show('Scan first; no verified preview is available.','Workshop Cleanup','OK','Warning');return}
        $selected=@($list.CheckedItems|ForEach-Object{$_.Tag}|Where-Object{$_.CanRemove})
        if(-not $selected.Count){[void][System.Windows.Forms.MessageBox]::Show('Select one or more removable Workshop items first.','Workshop Cleanup','OK','Information');return}
        $ids=@($selected|ForEach-Object{$_.WorkshopID}|Sort-Object -Unique)
        [long]$total=0;foreach($entry in $selected){if($null -ne $entry.Bytes){$total+=[long]$entry.Bytes}}
        $idSummary=($ids|Select-Object -First 12) -join ', '
        if($ids.Count -gt 12){$idSummary+=' ...'}
        $message='Remove '+$selected.Count+' selected CS2 Workshop item(s) from local content and Steam''s installed-item manifest?'+[Environment]::NewLine+[Environment]::NewLine+'IDs: '+$idSummary+[Environment]::NewLine+'Estimated space: '+('{0:N1} MB' -f ([double]$total/1MB))+[Environment]::NewLine+[Environment]::NewLine+'A timestamped backup will be created for any manifest edits. Steam subscriptions and other items will not be changed.'
        $answer=[System.Windows.Forms.MessageBox]::Show($message,'Confirm Workshop Cleanup','YesNo','Warning')
        if($answer -ne [System.Windows.Forms.DialogResult]::Yes){return}
        $removeButton.Enabled=$false
        try{
            $context=Get-CafeActiveWorkshopContext
            $fresh=Get-CafeWorkshopCleanupSnapshot -LibraryRoots $context.LibraryRoots -ActiveAccountID $context.AccountID -SubscribedWorkshopIDs $context.SubscriptionIDs
            $result=@(Remove-CafeWorkshopItems -Preview $state.Snapshot -FreshSnapshot $fresh -SelectedEntries $selected -Confirmed)
            $removed=@($result|Where-Object{$_.Status -eq 'Removed'}).Count
            $failed=@($result|Where-Object{$_.Status -eq 'Failed'}).Count
            $backupPaths=@($result|Where-Object{$_.ManifestBackup}|ForEach-Object{$_.ManifestBackup}|Sort-Object -Unique)
            $backupText=if($backupPaths.Count){[Environment]::NewLine+[Environment]::NewLine+'Manifest backup: '+($backupPaths -join [Environment]::NewLine+'Manifest backup: ')}else{''}
            [void][System.Windows.Forms.MessageBox]::Show(('Removed '+$removed+' item(s); '+$failed+' failed. Estimated space freed: '+('{0:N1} MB' -f ([double](($result|Where-Object{$_.Status -eq 'Removed'}|Measure-Object -Property Bytes -Sum).Sum)/1MB))+'.'+$backupText),'Workshop Cleanup','OK',$(if($failed){'Warning'}else{'Information'}))
            & $scanAction
        }catch{
            Write-Log ('Workshop cleanup stopped safely: '+$_.Exception.Message) 'WARN'
            [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Workshop Cleanup','OK','Warning')
            & $scanAction
        }
    }.GetNewClosure())
    & $scanAction
    [void]$dialog.ShowDialog($form)
    $dialog.Dispose()
}

function ConvertFrom-CafeCS2VideoText {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)][string]$Text,
        [Parameter(Mandatory=$true)]$BasePreset,[string]$Path,[string]$AccountID)
    if($Text -notmatch '(?m)^[ \t]*"video\.cfg"[ \t]*\r?$' -or
       $Text -notmatch '(?m)^[ \t]*\{[ \t]*\r?$' -or $Text -notmatch '(?m)^[ \t]*\}[ \t]*\r?$'){
        throw 'The active account cs2_video.txt format is not recognized; nothing was imported.'
    }
    $validatedBase=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $BasePreset
    $settings=[ordered]@{}
    foreach($field in $validatedBase.Settings.Keys){$settings[$field]=[int]$validatedBase.Settings[$field]}
    $keyMap=[ordered]@{
        Width='setting.defaultres';Height='setting.defaultresheight';AspectRatioMode='setting.aspectratiomode';Fullscreen='setting.fullscreen'
        MSAASamples='setting.msaa_samples';ShadowQuality='setting.videocfg_shadow_quality';DynamicShadows='setting.videocfg_dynamic_shadows'
        TextureDetail='setting.videocfg_texture_detail';ShaderQuality='setting.shaderquality';ParticleDetail='setting.videocfg_particle_detail'
        AmbientOcclusion='setting.videocfg_ao_detail';HDRDetail='setting.videocfg_hdr_detail';NvidiaReflex='setting.r_low_latency'
        TextureFiltering='setting.r_texturefilteringquality';FSRDetail='setting.videocfg_fsr_detail';VSync='setting.mat_vsync';CMAA='setting.r_csgo_cmaa_enable'
    }
    $captured=New-Object 'System.Collections.Generic.List[string]'
    $missing=New-Object 'System.Collections.Generic.List[string]'
    foreach($field in $keyMap.Keys){
        $pattern='(?m)^[ \t]*"'+[regex]::Escape($keyMap[$field])+'"[ \t]+"(?<value>[^"\r\n]*)"[ \t]*(?://[^\r\n]*)?\r?$'
        $matches=[regex]::Matches($Text,$pattern)
        if($matches.Count -gt 1){throw ('Duplicate CS2 video setting: '+$keyMap[$field])}
        if($matches.Count -eq 0){$missing.Add($field);continue}
        $value=0
        if(-not [int]::TryParse($matches[0].Groups['value'].Value,[Globalization.NumberStyles]::Integer,[Globalization.CultureInfo]::InvariantCulture,[ref]$value)){
            throw ('Invalid CS2 video value for '+$keyMap[$field]+'. Nothing was imported.')
        }
        if($field -eq 'FSRDetail'){
            $value=switch($value){0{0}1{4}2{3}3{2}4{1}default{throw 'Unsupported CS2 FSR value; nothing was imported.'}}
        }
        $settings[$field]=$value
        $captured.Add($field)
    }
    $numerator=0.0;$denominator=0.0
    $numeratorMatches=[regex]::Matches($Text,'(?m)^[ \t]*"setting\.refreshrate_numerator"[ \t]+"(?<value>[^"\r\n]*)"[ \t]*(?://[^\r\n]*)?\r?$')
    $denominatorMatches=[regex]::Matches($Text,'(?m)^[ \t]*"setting\.refreshrate_denominator"[ \t]+"(?<value>[^"\r\n]*)"[ \t]*(?://[^\r\n]*)?\r?$')
    if($numeratorMatches.Count -gt 1 -or $denominatorMatches.Count -gt 1){throw 'Duplicate CS2 refresh-rate value; nothing was imported.'}
    if($numeratorMatches.Count -eq 1 -and $denominatorMatches.Count -eq 1){
        $numerator=0.0;$denominator=0.0
        if(-not [double]::TryParse($numeratorMatches[0].Groups['value'].Value,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$numerator) -or
           -not [double]::TryParse($denominatorMatches[0].Groups['value'].Value,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$denominator) -or
           [double]::IsNaN($numerator) -or [double]::IsInfinity($numerator) -or $numerator -le 0 -or
           [double]::IsNaN($denominator) -or [double]::IsInfinity($denominator) -or $denominator -le 0){
            throw 'CS2 refresh-rate numerator or denominator is invalid; nothing was imported.'
        }
        $exactHz=$numerator/$denominator
        if($exactHz -lt 24 -or $exactHz -gt 600){throw 'CS2 refresh rate is outside the supported 24–600 Hz range; nothing was imported.'}
        $roundedHz=[int][Math]::Round($exactHz,0,[MidpointRounding]::AwayFromZero)
        $settings['RefreshHz']=$roundedHz
        $captured.Add('RefreshHz')
        [void]$missing.Remove('RefreshHz')
    }else{$missing.Add('RefreshHz')}

    $preset=[pscustomobject]@{
        SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset'
        RefreshPolicy=$(if($captured.Contains('RefreshHz')){'Exact'}else{$validatedBase.RefreshPolicy})
        ScalingMode=[int]$validatedBase.ScalingMode;Settings=$settings
    }
    $preset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $preset
    return [pscustomobject]@{
        Preset=$preset;AccountID=$AccountID;Path=$Path;CapturedFields=$captured.ToArray();MissingFields=$missing.ToArray()
        RefreshWasRounded=($captured.Contains('RefreshHz') -and [Math]::Abs(($numerator/$denominator)-[int]$settings.RefreshHz) -gt 0.000001)
    }
}

function Get-CafeCS2GraphicsCapture {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$BasePreset)
    if(@(Get-Process -Name 'cs2' -ErrorAction SilentlyContinue).Count){throw 'Close CS2 after saving its settings, then capture again.'}
    $source=Get-CafeActiveSteamVideoFile
    if(-not (Test-Path -LiteralPath $source.Path -PathType Leaf)){throw ('No cs2_video.txt was found for active Steam account '+$source.AccountID+'. Launch CS2 once, save video settings, and close it before capture.')}
    $file=Get-Item -LiteralPath $source.Path -ErrorAction Stop
    if($file.Length -lt 32 -or $file.Length -gt 1048576){throw 'The active account cs2_video.txt has an implausible size; nothing was imported.'}
    $reader=New-Object System.IO.StreamReader($source.Path,$true)
    try{$text=$reader.ReadToEnd()}finally{$reader.Dispose()}
    $current=Get-CafeActiveSteamVideoFile
    if($current.AccountID -cne $source.AccountID -or $current.Path -ine $source.Path){throw 'The active Steam account changed during capture. Nothing was imported; retry.'}
    return ConvertFrom-CafeCS2VideoText -ProfileName $ProfileName -Text $text -BasePreset $BasePreset -Path $source.Path -AccountID $source.AccountID
}

$script:CapturedCS2Convars=@{}
$script:CapturedCS2Binds=@{}
$script:CafeCS2ResetToDefaultMarker='__CAFE_RESET_TO_DEFAULT__'
function ConvertFrom-CafeCS2CrosshairShareCode {
    param([Parameter(Mandatory=$true)][string]$ShareCode)
    $alphabet='ABCDEFGHJKLMNOPQRSTUVWXYZabcdefhijkmnopqrstuvwxyz23456789'
    $code=$ShareCode.Trim()
    if($code -match '^CSGO(?:-[A-Za-z0-9]{5}){5}$'){
        $format='legacy'
        $digits=($code.Substring(5) -replace '-','')
        $byteCount=18
    }elseif($code -match '^CS[A-Zabcdefghijkmnopqrstuvwxyz23456789]{44}$'){
        $format='cs2'
        $digits=$code.Substring(2)
        $byteCount=32
    }else{
        throw 'Enter a CS:GO/older CS2 code (CSGO-xxxxx-xxxxx-xxxxx-xxxxx-xxxxx) or current CS2 code (CS plus 44 characters).'
    }
    $number=[Numerics.BigInteger]::Zero
    $place=[Numerics.BigInteger]::One
    for($i=0;$i -lt $digits.Length;$i++){
        $digit=$alphabet.IndexOf([char]$digits[$i])
        if($digit -lt 0){throw 'The share code contains a character that is not allowed.'}
        $number=$number+($place*[Numerics.BigInteger]$digit)
        $place=$place*[Numerics.BigInteger]57
    }
    $littleEndian=$number.ToByteArray()
    while($littleEndian.Length -gt 1 -and $littleEndian[$littleEndian.Length-1] -eq 0){$littleEndian=$littleEndian[0..($littleEndian.Length-2)]}
    if($littleEndian.Length -gt $byteCount){throw 'The share code value is too large for its format.'}
    $bytes=New-Object byte[] $byteCount
    for($i=0;$i -lt $littleEndian.Length;$i++){$bytes[$byteCount-1-$i]=$littleEndian[$i]}
    $checksum=0
    for($i=1;$i -lt $bytes.Length;$i++){$checksum+=[int]$bytes[$i]}
    if(($checksum -band 0xff) -ne [int]$bytes[0]){throw 'The share code checksum is invalid. Check that it was copied completely.'}
    $values=@{}
    $warnings=New-Object 'System.Collections.Generic.List[string]'
    if($format -eq 'legacy'){
        switch([int]$bytes[1]){
            1 {
                $b8=[int]$bytes[8];$b10=[int]$bytes[10];$b11=[int]$bytes[11];$b13=[int]$bytes[13]
                $signedGap=[int]$bytes[2];if($signedGap -ge 128){$signedGap-=256}
                $values['cl_crosshair_gap']=([double]$signedGap/10).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshair_drawoutline']=if(($b10 -band 8) -ne 0){'1'}else{'0'}
                $values['cl_crosshair_dynamic_maxdist_splitratio']=([double](($b11 -shr 4) -band 15)/10).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshair_dynamic_splitalpha_innermod']=([double](($b10 -shr 4) -band 15)/10).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshair_dynamic_splitalpha_outermod']=([double]($b11 -band 15)/10).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshair_dynamic_splitdist']=[string]($b8 -band 7)
                $values['cl_crosshair_recoil']=if(($b8 -band 128) -ne 0){'1'}else{'0'}
                $values['cl_crosshair_t']=if(($b13 -band 128) -ne 0){'1'}else{'0'}
                $values['cl_crosshair_thickness']=([double]$bytes[12]/10).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshaircolor_a']=if(($b13 -band 64) -ne 0){[string]$bytes[7]}else{'255'}
                $values['cl_crosshaircolor_r']=[string]$bytes[4];$values['cl_crosshaircolor_g']=[string]$bytes[5];$values['cl_crosshaircolor_b']=[string]$bytes[6]
                $values['cl_crosshairdot']=if(($b13 -band 16) -ne 0){'1'}else{'0'}
                $values['cl_crosshair_length']=([double]$bytes[14]/10).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshairstyle']=[string](($b13 -band 15) -shr 1)
                if(($b13 -band 32) -ne 0){$warnings.Add('This old code enabled weapon-dependent gap. CS2 has no matching setting; only the stored gap value can be imported.')}
                if([int]$bytes[9] -ne 0){$warnings.Add('This old code also stores a separate fixed-crosshair gap that has no direct current CS2 equivalent.')}
                if([int]$bytes[3] -gt 0){$warnings.Add('This old code has an outline-thickness value with no current CS2 equivalent.')}
                if(($b10 -band 7) -ne 5){$warnings.Add('This old code uses a palette color mode. Its stored RGB channels will be imported because current CS2 uses RGB color controls.')}
                $warnings.Add('This oldest code has no source-resolution field. Its old size and gap units may not match current pixel sizing exactly.')
                $warnings.Add('This code predates current CS2 style numbering; its style value is carried over as-is.')
            }
            {$_ -in 3,4} {
                $bits=[long]$bytes[10] -bor ([long]$bytes[11] -shl 8) -bor ([long]$bytes[12] -shl 16) -bor ([long]$bytes[13] -shl 24)
                $style=[int]$bytes[2] -band 15
                $outline=if($_ -eq 4){[int](($bits -shr 28) -band 3)}elseif(($bytes[2] -band 32) -ne 0){1}else{0}
                $values['cl_crosshair_drawoutline']=[string][Math]::Min($outline,2)
                $values['cl_crosshair_dynamic_maxdist_splitratio']=([double](($bits -shr 16) -band 127)/100).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshair_dynamic_splitalpha_innermod']=([double](($bits -shr 7) -band 31)/20).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshair_dynamic_splitalpha_outermod']=([double]((($bits -shr 12) -band 15)+6)/20).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
                $values['cl_crosshair_dynamic_splitdist']=[string]($bits -band 127)
                $values['cl_crosshair_dynamic_spread_limit']=[string]$bytes[9]
                $values['cl_crosshair_gap']=[string]$bytes[7]
                $values['cl_crosshair_length']=[string]$bytes[8]
                $values['cl_crosshair_recoil']=if(($bytes[2] -band 16) -ne 0){'1'}else{'0'}
                $values['cl_crosshair_screen_height']=[string]([int]$bytes[14] -bor ([int]$bytes[15] -shl 8))
                $values['cl_crosshair_t']=if(($bytes[2] -band 128) -ne 0){'1'}else{'0'}
                $values['cl_crosshair_thickness']=[string](($bits -shr 23) -band 31)
                $values['cl_crosshaircolor_a']=[string]$bytes[6];$values['cl_crosshaircolor_r']=[string]$bytes[3];$values['cl_crosshaircolor_g']=[string]$bytes[4];$values['cl_crosshaircolor_b']=[string]$bytes[5]
                $values['cl_crosshairdot']=if(($bytes[2] -band 64) -ne 0){'1'}else{'0'}
                $values['cl_crosshairstyle']=[string]$style
                if([int]$bytes[14] -eq 0 -and [int]$bytes[15] -eq 0){$warnings.Add('The share code contains no source-resolution value; current CS2 may reject its sizing information.')}
            }
            default {throw ('Unsupported legacy share-code version '+[string]$bytes[1]+'.')}
        }
    }else{
        if([int]$bytes[1] -ne 1){throw ('Unsupported current CS2 share-code version '+[string]$bytes[1]+'.')}
        $screenHeight=[int]$bytes[2] -bor ([int]$bytes[3] -shl 8)
        if($screenHeight -eq 0){throw 'The current CS2 share code has an invalid zero screen height.'}
        $bits=[long]$bytes[18] -bor ([long]$bytes[19] -shl 8) -bor ([long]$bytes[20] -shl 16) -bor ([long]$bytes[21] -shl 24)
        $gap=[int]$bytes[14] -bor ([int]$bytes[15] -shl 8);if($gap -ge 32768){$gap-=65536};$gap=[Math]::Max(-3840,[Math]::Min(3840,$gap))
        $values['cl_crosshair_drawoutline']=[string][Math]::Min(($bytes[13] -shr 6),2)
        $values['cl_crosshair_dynamic_maxdist_splitratio']=([double][Math]::Min((($bits -shr 21) -band 127),100)/100).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
        $values['cl_crosshair_dynamic_splitalpha_innermod']=([double][Math]::Min((($bits -shr 7) -band 127),100)/100).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
        $values['cl_crosshair_dynamic_splitalpha_outermod']=([double]([Math]::Min((($bits -shr 14) -band 127),70)+30)/100).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
        $values['cl_crosshair_dynamic_splitdist']=[string][Math]::Min(($bits -band 127),127)
        $values['cl_crosshair_dynamic_spread_limit']=[string]$bytes[17]
        $values['cl_crosshair_gap']=[string]$gap;$values['cl_crosshair_length']=[string]$bytes[16]
        $values['cl_crosshair_recoil']=if(($bytes[4] -band 32) -ne 0){'1'}else{'0'}
        $values['cl_crosshair_screen_height']=[string][Math]::Max($screenHeight,240)
        $values['cl_crosshair_t']=if(($bytes[4] -band 128) -ne 0){'1'}else{'0'}
        $values['cl_crosshair_thickness']=[string][Math]::Min(($bytes[13] -band 63),32)
        $values['cl_crosshaircolor_a']=[string]$bytes[8];$values['cl_crosshaircolor_r']=[string]$bytes[5];$values['cl_crosshaircolor_g']=[string]$bytes[6];$values['cl_crosshaircolor_b']=[string]$bytes[7]
        $values['cl_crosshairoutline_a']=[string]$bytes[12];$values['cl_crosshairoutline_r']=[string]$bytes[9];$values['cl_crosshairoutline_g']=[string]$bytes[10];$values['cl_crosshairoutline_b']=[string]$bytes[11]
        $values['cl_crosshairdot']=if(($bytes[4] -band 64) -ne 0){'1'}else{'0'}
        $values['cl_crosshairstyle']=[string][Math]::Min(($bytes[4] -band 31),9)
        $values['cl_ironsight_dot_scale']=([double][Math]::Min(([int]$bytes[22]+10),200)/100).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
        $values['cl_ironsight_usecrosshaircolor']=if((($bits -shr 28) -band 1) -ne 0){'1'}else{'0'}
    }
    return [pscustomobject]@{Format=($(if($format -eq 'cs2'){'cs2-v1'}else{'legacy-v'+[string]$bytes[1]}));Values=$values;Warnings=@($warnings.ToArray())}
}
function Set-CafeProfileCrosshairImportStage {
    param([Parameter(Mandatory=$true)][string]$ProfileName,$Values,$State)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw ('Unknown profile for crosshair import: '+$ProfileName)}
    if($null -eq $State -or $State -isnot [System.Collections.IDictionary]){throw 'Crosshair import staging state is unavailable.'}
    if($null -eq $Values -or $Values -isnot [System.Collections.IDictionary] -or $Values.Count -eq 0){throw 'The decoded share code contains no settings.'}
    $staged=@{}
    if($State.Contains($ProfileName)){
        $existing=$State[$ProfileName]
        if($existing -is [System.Collections.IDictionary]){foreach($name in $existing.Keys){$staged[[string]$name]=[string]$existing[$name]}}
    }
    foreach($name in $Values.Keys){
        if([string]$name -notmatch '^cl_(?:crosshair[a-z0-9_]*|ironsight_(?:dot_scale|usecrosshaircolor))$'){throw ('Unexpected crosshair share-code setting: '+[string]$name)}
        $value=[string]$Values[$name]
        if($value -notmatch '^(true|false|-?[0-9]+(\.[0-9]+)?)$'){throw ('Invalid share-code value for '+[string]$name)}
        $staged[[string]$name]=$value
    }
    $State[$ProfileName]=$staged
    return [pscustomobject]@{ProfileName=$ProfileName;Values=$staged;Count=$Values.Count}
}
function ConvertTo-CafeCS2CrosshairPreviewModel {
    param([Parameter(Mandatory=$true)]$Values)
    if($Values -isnot [System.Collections.IDictionary]){throw 'Decoded crosshair values are unavailable for the visual preview.'}
    $warnings=New-Object 'System.Collections.Generic.List[string]'
    $readNumber={
        param([string]$Name,[double]$Minimum,[double]$Maximum,[bool]$Required,[double]$Fallback)
        if(-not $Values.Contains($Name)){
            if($Required){throw ('The decoded crosshair is missing '+$Name+'.')}
            return $Fallback
        }
        $text=[string]$Values[$Name]
        $number=0.0
        $parsed=[double]::TryParse($text,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number)
        if(-not $parsed -or [double]::IsNaN($number) -or [double]::IsInfinity($number) -or $number -lt $Minimum -or $number -gt $Maximum){
            throw ('The decoded crosshair has an invalid '+$Name+' value.')
        }
        return $number
    }.GetNewClosure()
    $readFlag={
        param([string]$Name,[bool]$Fallback)
        if(-not $Values.Contains($Name)){return $Fallback}
        $text=[string]$Values[$Name]
        if($text -in @('1','true')){return $true}
        if($text -in @('0','false')){return $false}
        throw ('The decoded crosshair has an invalid '+$Name+' value.')
    }.GetNewClosure()
    $length=& $readNumber 'cl_crosshair_length' 0 255 $true 0
    $gap=& $readNumber 'cl_crosshair_gap' -3840 3840 $true 0
    $thickness=& $readNumber 'cl_crosshair_thickness' 0 32 $true 0
    $style=& $readNumber 'cl_crosshairstyle' 0 9 $true 0
    $outline=& $readNumber 'cl_crosshair_drawoutline' 0 2 $true 0
    $red=& $readNumber 'cl_crosshaircolor_r' 0 255 $true 0
    $green=& $readNumber 'cl_crosshaircolor_g' 0 255 $true 0
    $blue=& $readNumber 'cl_crosshaircolor_b' 0 255 $true 0
    $alpha=& $readNumber 'cl_crosshaircolor_a' 0 255 $true 0
    $outlineRed=& $readNumber 'cl_crosshairoutline_r' 0 255 $false 0
    $outlineGreen=& $readNumber 'cl_crosshairoutline_g' 0 255 $false 0
    $outlineBlue=& $readNumber 'cl_crosshairoutline_b' 0 255 $false 0
    $outlineAlpha=& $readNumber 'cl_crosshairoutline_a' 0 255 $false 255
    $sourceHeight=& $readNumber 'cl_crosshair_screen_height' 240 7680 $false 1080
    $quadrantSize=& $readNumber 'cl_crosshair_dynamic_maxdist_splitratio' 0 1 ($style -in @(7,9)) 1
    foreach($integerValue in @(@('cl_crosshairstyle',$style),@('cl_crosshair_drawoutline',$outline),@('cl_crosshaircolor_r',$red),@('cl_crosshaircolor_g',$green),@('cl_crosshaircolor_b',$blue),@('cl_crosshaircolor_a',$alpha),@('cl_crosshairoutline_r',$outlineRed),@('cl_crosshairoutline_g',$outlineGreen),@('cl_crosshairoutline_b',$outlineBlue),@('cl_crosshairoutline_a',$outlineAlpha),@('cl_crosshair_screen_height',$sourceHeight))){
        if([double]$integerValue[1] -ne [Math]::Truncate([double]$integerValue[1]) -and $Values.Contains([string]$integerValue[0])){throw ('The decoded crosshair has an invalid '+[string]$integerValue[0]+' value.')}
    }
    if(-not $Values.Contains('cl_crosshair_screen_height')){$warnings.Add('The share code has no source resolution; the preview uses a 1080p reference scale.')}
    if($outline -eq 2){$warnings.Add('Half outlines are shown as full outlines in this preview.')}
    if($gap -lt 0){$warnings.Add('Negative gaps overlap crosshair parts; the preview approximates this overlap.')}
    return [pscustomobject]@{
        Length=$length;Gap=$gap;Thickness=$thickness;Style=[int]$style;Outline=($outline -gt 0)
        Color=[System.Drawing.Color]::FromArgb([int]$alpha,[int]$red,[int]$green,[int]$blue)
        OutlineColor=[System.Drawing.Color]::FromArgb([int]$outlineAlpha,[int]$outlineRed,[int]$outlineGreen,[int]$outlineBlue)
        Dot=(& $readFlag 'cl_crosshairdot' $true);TShape=(& $readFlag 'cl_crosshair_t' $true)
        SourceHeight=$sourceHeight;QuadrantSize=$quadrantSize;Warnings=@($warnings.ToArray())
    }
}
function New-CafeCS2StaticQuadrantRaster {
    param([Parameter(Mandatory=$true)]$Model,[Parameter(Mandatory=$true)][System.Drawing.Color]$BackgroundColor,[bool]$TransparentBackground=$false)
    $thickness=[double]$Model.Thickness
    $outer=[Math]::Max(1.0,[double]$Model.Gap)+$thickness
    $radius=[int][Math]::Ceiling($outer+3.0)
    if($radius -gt 512){throw 'This quadrant gap is too large for the visual preview.'}
    $size=2*$radius
    $image=[System.Drawing.Bitmap]::new($size,$size,[System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $smooth={
        param([double]$edge0,[double]$edge1,[double]$value)
        if($edge0 -eq $edge1){return 0.0}
        $t=[Math]::Max(0.0,[Math]::Min(1.0,($value-$edge0)/($edge1-$edge0)))
        return $t*$t*(3.0-2.0*$t)
    }
    $linear={param([int]$value)$v=$value/255.0;if($v -le 0.04045){return $v/12.92};return [Math]::Pow(($v+0.055)/1.055,2.4)}
    $srgb={param([double]$value)$v=[Math]::Max(0.0,[Math]::Min(1.0,$value));$n=if($v -le 0.0031308){12.92*$v}else{1.055*[Math]::Pow($v,1.0/2.4)-0.055};return [int][Math]::Round($n*255.0,[MidpointRounding]::AwayFromZero)}
    $fillChannels=@((& $linear $Model.Color.R),(& $linear $Model.Color.G),(& $linear $Model.Color.B))
    $outlineChannels=@((& $linear $Model.OutlineColor.R),(& $linear $Model.OutlineColor.G),(& $linear $Model.OutlineColor.B))
    $backgroundChannels=@((& $linear $BackgroundColor.R),(& $linear $BackgroundColor.G),(& $linear $BackgroundColor.B))
    $fillOpacity=[double]$Model.Color.A/255.0
    $outlineOpacity=if($Model.Outline){[double]$Model.OutlineColor.A/255.0}else{0.0}
    $wholeThickness=[Math]::Max(1,[int][Math]::Round($thickness,[MidpointRounding]::AwayFromZero))
    $before=[int][Math]::Floor(($wholeThickness+1)/2.0)
    $after=$wholeThickness-$before
    $arcCenter=$radius-$(if(($wholeThickness%2) -eq 0){0.5}else{1.0})
    $inner=$outer-$thickness
    $halfAngle=[Math]::Max(0.0,[Math]::Min(1.0,[double]$Model.QuadrantSize))*[Math]::PI/4.0
    $outerLimit=($outer+2.0)*($outer+2.0)
    $innerLimit=[Math]::Pow([Math]::Max(0.0,$inner-2.0),2)
    try{
        if(-not $TransparentBackground){$backgroundGraphics=[System.Drawing.Graphics]::FromImage($image);try{$backgroundGraphics.Clear($BackgroundColor)}finally{$backgroundGraphics.Dispose()}}
        $channels=New-Object int[] 3
        for($y=0;$y -lt $size;$y++){
            for($x=0;$x -lt $size;$x++){
                $dx=$x-$arcCenter;$dy=$y-$arcCenter
                $distanceSquared=$dx*$dx+$dy*$dy
                $nearArc=($distanceSquared -ge $innerLimit -and $distanceSquared -le $outerLimit)
                $nearDot=($Model.Dot -and $x -ge ($radius-$before-1) -and $x -lt ($radius+$after+1) -and $y -ge ($radius-$before-1) -and $y -lt ($radius+$after+1))
                if(-not $nearArc -and -not $nearDot){continue}
                $arcFill=0.0;$arcOutline=0.0
                if($nearArc){
                    $distance=[Math]::Sqrt($distanceSquared)
                    $angle=[Math]::Atan2($dx,-$dy)
                    $quadrantAngle=[Math]::Abs($angle-[Math]::Floor($angle/([Math]::PI/2.0))*([Math]::PI/2.0)-[Math]::PI/4.0)
                    $inverseRadius=1.0/[Math]::Max(1.0,$distance)
                    $fillRadial=(& $smooth ($outer+0.5) ($outer-0.5) $distance)*(& $smooth ($inner-0.5) ($inner+0.5) $distance)
                    $fillAngular=& $smooth ($halfAngle+0.5*$inverseRadius) ($halfAngle-0.5*$inverseRadius) $quadrantAngle
                    $arcFill=$fillRadial*$fillAngular
                    if($Model.Outline){
                        $outlineRadial=(& $smooth ($outer+1.5) ($outer+0.5) $distance)*(& $smooth ($inner-1.5) ($inner-0.5) $distance)
                        $outlineAngular=& $smooth ($halfAngle+1.5*$inverseRadius) ($halfAngle+0.5*$inverseRadius) $quadrantAngle
                        $arcOutline=$outlineRadial*$outlineAngular
                    }
                }
                $dotFill=($Model.Dot -and $thickness -gt 0 -and $x -ge ($radius-$before) -and $x -lt ($radius+$after) -and $y -ge ($radius-$before) -and $y -lt ($radius+$after))
                $dotOutline=($Model.Outline -and $dotFill)
                if($Model.Outline -and $Model.Dot -and $thickness -gt 0){$dotOutline=($x -ge ($radius-$before-1) -and $x -lt ($radius+$after+1) -and $y -ge ($radius-$before-1) -and $y -lt ($radius+$after+1))}
                $fillAlpha=[Math]::Max($arcFill*$fillOpacity,$(if($dotFill){$fillOpacity}else{0.0}))
                $outlineAlpha=[Math]::Max($arcOutline*$outlineOpacity,$(if($dotOutline){$outlineOpacity}else{0.0}))
                $outlineBelowFill=(1.0-$fillAlpha)*(1.0-$fillAlpha)*$outlineAlpha
                $alpha=$fillAlpha+$outlineBelowFill
                if($alpha -le 0 -and $TransparentBackground){continue}
                for($channel=0;$channel -lt 3;$channel++){
                    $light=$fillChannels[$channel]*$fillAlpha+$outlineChannels[$channel]*$outlineBelowFill
                    if($TransparentBackground){$light/=[Math]::Max($alpha,0.000001)}else{$light+=$backgroundChannels[$channel]*(1.0-$alpha)}
                    $channels[$channel]=& $srgb $light
                }
                $byteAlpha=if($TransparentBackground){[int][Math]::Round($alpha*255.0,[MidpointRounding]::AwayFromZero)}else{255}
                $image.SetPixel($x,$y,[System.Drawing.Color]::FromArgb($byteAlpha,$channels[0],$channels[1],$channels[2]))
            }
        }
        return $image
    }catch{$image.Dispose();throw}
}
function Draw-CafeCS2CrosshairPreview {
    param(
        [Parameter(Mandatory=$true)][System.Drawing.Graphics]$Graphics,
        [Parameter(Mandatory=$true)][System.Drawing.Rectangle]$Bounds,
        [Parameter(Mandatory=$true)]$Model,
        [ValidateSet('Stone','Dark','Light','Foliage')][string]$Background='Stone',
        [double]$OffsetX=0,
        [double]$OffsetY=0,
        [System.Collections.IDictionary]$RasterCache=$null
    )
    if($Bounds.Width -lt 1 -or $Bounds.Height -lt 1){return}
    $rasterBackground=[System.Drawing.Color]::FromArgb(42,46,54)
    switch($Background){
        'Stone' {$rasterBackground=[System.Drawing.Color]::FromArgb(183,170,164);$Graphics.Clear($rasterBackground)}
        'Light' {$rasterBackground=[System.Drawing.Color]::FromArgb(222,218,205);$Graphics.Clear($rasterBackground)}
        'Foliage' {
            $rasterBackground=[System.Drawing.Color]::FromArgb(47,75,49);$Graphics.Clear($rasterBackground)
            $leaf1=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255,75,102,61))
            $leaf2=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255,31,59,43))
            try{
                for($i=0;$i -lt 7;$i++){
                    $x=$Bounds.X+(($i*83+19)%[Math]::Max(1,$Bounds.Width))
                    $y=$Bounds.Y+(($i*47+11)%[Math]::Max(1,$Bounds.Height))
                    $brush=if(($i%2)-eq 0){$leaf1}else{$leaf2}
                    $Graphics.FillEllipse($brush,[single]$x,[single]$y,[single](46+($i%3)*17),[single](30+($i%2)*19))
                }
            }finally{$leaf1.Dispose();$leaf2.Dispose()}
        }
        default {$Graphics.Clear($rasterBackground)}
    }
    $cx=[double]$Bounds.X+($Bounds.Width/2.0)+$OffsetX
    $cy=[double]$Bounds.Y+($Bounds.Height/2.0)+$OffsetY
    $armExtent=if($Model.Style -eq 9){[Math]::Max(1.0,[Math]::Max(1.0,[double]$Model.Gap)+[double]$Model.Thickness+2)}else{[Math]::Max(1.0,[Math]::Abs([double]$Model.Gap)+[double]$Model.Length+[double]$Model.Thickness+2)}
    $fitScale=([Math]::Min($Bounds.Width,$Bounds.Height)*0.34)/$armExtent
    $resolutionScale=1080.0/[double]$Model.SourceHeight
    $scale=[Math]::Min(6.0,$fitScale/$resolutionScale)*$resolutionScale
    $scale=[Math]::Max(0.05,$scale)
    $half=[Math]::Max(0.5,([double]$Model.Thickness*$scale)/2.0)
    $innerGap=[Math]::Max(0.0,[double]$Model.Gap*$scale)
    $armLength=[Math]::Max(0.0,[double]$Model.Length*$scale)
    $outlineWidth=if($Model.Outline){[Math]::Max(1.0,$scale*0.75)}else{0.0}
    if($Model.Style -eq 9){
        if($scale -ge 1.0){$scale=[Math]::Max(1.0,[Math]::Min(8.0,[Math]::Round($scale,[MidpointRounding]::AwayFromZero)))}
        $raster=$null
        $disposeRaster=($null -eq $RasterCache)
        if($disposeRaster -or -not $RasterCache.Contains($Background)){
            $raster=New-CafeCS2StaticQuadrantRaster -Model $Model -BackgroundColor $rasterBackground -TransparentBackground ($Background -eq 'Foliage')
            if(-not $disposeRaster){$RasterCache[$Background]=$raster}
        }else{$raster=$RasterCache[$Background]}
        try{
            $oldInterpolation=$Graphics.InterpolationMode;$oldPixelOffset=$Graphics.PixelOffsetMode
            try{
                $Graphics.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
                $Graphics.PixelOffsetMode=[System.Drawing.Drawing2D.PixelOffsetMode]::Half
                $destination=[System.Drawing.RectangleF]::new([single]([Math]::Floor($cx-$raster.Width*$scale/2.0)),[single]([Math]::Floor($cy-$raster.Height*$scale/2.0)),[single]($raster.Width*$scale),[single]($raster.Height*$scale))
                $source=[System.Drawing.RectangleF]::new(0,0,$raster.Width,$raster.Height)
                $Graphics.DrawImage($raster,$destination,$source,[System.Drawing.GraphicsUnit]::Pixel)
            }finally{$Graphics.InterpolationMode=$oldInterpolation;$Graphics.PixelOffsetMode=$oldPixelOffset}
        }finally{if($disposeRaster){$raster.Dispose()}}
        return
    }elseif($Model.Style -in @(1,3,8)){
        $radius=[Math]::Max($half+1.0,([double]$Model.Gap+[double]$Model.Length+[double]$Model.Thickness/2.0)*$scale)
        $stroke=[single]($half*2.0)
        $shapePens=New-Object 'System.Collections.Generic.List[System.Drawing.Pen]'
        try{
            if($outlineWidth -gt 0){$shapePens.Add([System.Drawing.Pen]::new($Model.OutlineColor,[single]($stroke+2*$outlineWidth)))}
            $shapePens.Add([System.Drawing.Pen]::new($Model.Color,$stroke))
            foreach($pen in $shapePens){
                if($Model.Style -in @(1,3)){
                    $Graphics.DrawEllipse($pen,[single]($cx-$radius),[single]($cy-$radius),[single](2*$radius),[single](2*$radius))
                }elseif($Model.Style -eq 8){
                    $Graphics.DrawRectangle($pen,[single]($cx-$radius),[single]($cy-$radius),[single](2*$radius),[single](2*$radius))
                }
            }
        }finally{foreach($pen in $shapePens){$pen.Dispose()}}
    }elseif($Model.Style -ne 6){
        $segments=New-Object 'System.Collections.Generic.List[System.Drawing.RectangleF]'
        if($armLength -gt 0){
            $segments.Add([System.Drawing.RectangleF]::new([single]($cx+$innerGap),[single]($cy-$half),[single]$armLength,[single]($half*2)))
            $segments.Add([System.Drawing.RectangleF]::new([single]($cx-$innerGap-$armLength),[single]($cy-$half),[single]$armLength,[single]($half*2)))
            $segments.Add([System.Drawing.RectangleF]::new([single]($cx-$half),[single]($cy+$innerGap),[single]($half*2),[single]$armLength))
            if(-not $Model.TShape){$segments.Add([System.Drawing.RectangleF]::new([single]($cx-$half),[single]($cy-$innerGap-$armLength),[single]($half*2),[single]$armLength))}
        }
        if($outlineWidth -gt 0){
            $outlineBrush=New-Object System.Drawing.SolidBrush($Model.OutlineColor)
            try{foreach($segment in $segments){$outer=[System.Drawing.RectangleF]::new($segment.X-$outlineWidth,$segment.Y-$outlineWidth,$segment.Width+($outlineWidth*2),$segment.Height+($outlineWidth*2));$Graphics.FillRectangle($outlineBrush,$outer)}}finally{$outlineBrush.Dispose()}
        }
        $armBrush=New-Object System.Drawing.SolidBrush($Model.Color)
        try{foreach($segment in $segments){$Graphics.FillRectangle($armBrush,$segment)}}finally{$armBrush.Dispose()}
    }
    $crosshairBrush=New-Object System.Drawing.SolidBrush($Model.Color)
    try{
        if($Model.Dot -or $Model.Style -eq 6){
            $dotSize=[Math]::Max(1.0,$half*2.0)
            if($outlineWidth -gt 0){$dotOutline=New-Object System.Drawing.SolidBrush($Model.OutlineColor);try{$Graphics.FillRectangle($dotOutline,[single]($cx-$dotSize/2-$outlineWidth),[single]($cy-$dotSize/2-$outlineWidth),[single]($dotSize+2*$outlineWidth),[single]($dotSize+2*$outlineWidth))}finally{$dotOutline.Dispose()}}
            $Graphics.FillRectangle($crosshairBrush,[single]($cx-$dotSize/2),[single]($cy-$dotSize/2),[single]$dotSize,[single]$dotSize)
        }
    }finally{$crosshairBrush.Dispose()}
}
function Show-CafeCS2CrosshairPreviewDialog {
    param([Parameter(Mandatory=$true)]$Decoded,[Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$OwnerWindow)
    $model=ConvertTo-CafeCS2CrosshairPreviewModel -Values $Decoded.Values
    $dialog=New-Object System.Windows.Forms.Form
    $dialog.Text='Preview Crosshair Import - CafeLauncher'
    $dialog.ClientSize=[System.Drawing.Size]::new(900,610)
    $dialog.MinimumSize=[System.Drawing.Size]::new(820,560)
    $dialog.StartPosition='CenterParent';$dialog.FormBorderStyle='FixedDialog';$dialog.MaximizeBox=$false;$dialog.MinimizeBox=$false
    $dialog.BackColor=$BG;$dialog.ForeColor=$WHITE;$dialog.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $heading=New-CafeLabel -Text ('Review '+$Decoded.Format+' crosshair for '+$ProfileName+'. Import only stages it for this profile.') -FontSize 9
    $heading.Dock='None'
    $heading.Location=[System.Drawing.Point]::new(16,12);$heading.Size=[System.Drawing.Size]::new(860,25);$heading.Anchor='Top,Left,Right';$dialog.Controls.Add($heading)
    $preview=New-Object System.Windows.Forms.Panel
    $preview.Location=[System.Drawing.Point]::new(16,48);$preview.Size=[System.Drawing.Size]::new(560,410);$preview.Anchor='Top,Bottom,Left';$preview.BackColor=[System.Drawing.Color]::FromArgb(183,170,164);$preview.BorderStyle='FixedSingle';$dialog.Controls.Add($preview)
    $backgroundLabel=New-CafeLabel -Text 'Background' -FontSize 9
    $backgroundLabel.Dock='None'
    $backgroundLabel.Location=[System.Drawing.Point]::new(16,468);$backgroundLabel.Size=[System.Drawing.Size]::new(90,24);$dialog.Controls.Add($backgroundLabel)
    $backgroundChoice=New-Object System.Windows.Forms.ComboBox
    $backgroundChoice.DropDownStyle='DropDownList';[void]$backgroundChoice.Items.AddRange([object[]]@('Stone','Dark','Light','Foliage'));$backgroundChoice.SelectedIndex=0
    $backgroundChoice.Location=[System.Drawing.Point]::new(106,466);$backgroundChoice.Size=[System.Drawing.Size]::new(150,26);$backgroundChoice.BackColor=$PANEL;$backgroundChoice.ForeColor=$WHITE;$dialog.Controls.Add($backgroundChoice)
    $recenter=New-Object System.Windows.Forms.Button;$recenter.Text='Recenter';$recenter.Location=[System.Drawing.Point]::new(270,464);$recenter.Size=[System.Drawing.Size]::new(100,30);Style-CafeButton -Button $recenter;$dialog.Controls.Add($recenter)
    $previewNote=if($model.Style -eq 9){'Static Quadrant uses reconstructed CS2 pixel shading. Game scaling may differ. Drag to inspect contrast; dragging does not change imported values.'}else{'Approximate static preview. Dynamic movement/recoil is shown at rest. Drag the crosshair to inspect contrast; dragging does not change imported values.'}
    $note=New-CafeLabel -Text $previewNote -FontSize 8
    $note.Dock='None'
    $note.Location=[System.Drawing.Point]::new(16,504);$note.Size=[System.Drawing.Size]::new(560,54);$note.Anchor='Bottom,Left';$note.ForeColor=$MUTED;$dialog.Controls.Add($note)
    $summary=New-Object System.Windows.Forms.TextBox
    $summary.Location=[System.Drawing.Point]::new(592,48);$summary.Size=[System.Drawing.Size]::new(292,510);$summary.Anchor='Top,Bottom,Left,Right'
    $summary.Multiline=$true;$summary.ReadOnly=$true;$summary.ScrollBars='Vertical';$summary.BackColor=$PANEL;$summary.ForeColor=$WHITE;$summary.BorderStyle='FixedSingle';$summary.Font=New-Object System.Drawing.Font('Consolas',8)
    $summaryLines=New-Object 'System.Collections.Generic.List[string]'
    $summaryLines.Add('Decoded settings:')
    foreach($name in @($Decoded.Values.Keys|Sort-Object)){$summaryLines.Add(([string]$name+' = '+[string]$Decoded.Values[$name]))}
    if($Decoded.Warnings.Count -or $model.Warnings.Count){$summaryLines.Add('');$summaryLines.Add('Notes:');foreach($warning in @($Decoded.Warnings)+@($model.Warnings)){$summaryLines.Add([string]$warning)}}
    $summaryLines.Add('');$summaryLines.Add('Import stages these values for this profile only. Nothing is saved, synced, or applied to CS2 here.')
    $summary.Text=[string]::Join([Environment]::NewLine,$summaryLines.ToArray());$dialog.Controls.Add($summary)
    $importButton=New-Object System.Windows.Forms.Button;$importButton.Text='Import';$importButton.Location=[System.Drawing.Point]::new(680,566);$importButton.Size=[System.Drawing.Size]::new(95,32);Style-CafeButton -Button $importButton -Primary;$importButton.Enabled=$false;$importButton.Anchor='Bottom,Right';$dialog.Controls.Add($importButton)
    $cancelButton=New-Object System.Windows.Forms.Button;$cancelButton.Text='Cancel';$cancelButton.Location=[System.Drawing.Point]::new(785,566);$cancelButton.Size=[System.Drawing.Size]::new(95,32);Style-CafeButton -Button $cancelButton;$cancelButton.Anchor='Bottom,Right';$dialog.Controls.Add($cancelButton)
    $dialog.AcceptButton=$importButton;$dialog.CancelButton=$cancelButton
    $previewState=[pscustomobject]@{OffsetX=0.0;OffsetY=0.0;Dragging=$false;StartX=0.0;StartY=0.0;Rendered=$false}
    $previewRasters=@{}
    $paintPreview={
        param($sender,$eventArgs)
        try{
            Draw-CafeCS2CrosshairPreview -Graphics $eventArgs.Graphics -Bounds $sender.ClientRectangle -Model $model -Background ([string]$backgroundChoice.SelectedItem) -OffsetX $previewState.OffsetX -OffsetY $previewState.OffsetY -RasterCache $previewRasters
            $previewState.Rendered=$true;$importButton.Enabled=$true
            $note.Text=$previewNote;$note.ForeColor=$MUTED
        }catch{
            $previewState.Rendered=$false;$importButton.Enabled=$false
            $note.Text=('Preview could not be drawn: '+$_.Exception.Message);$note.ForeColor=[System.Drawing.Color]::FromArgb(255,150,130)
        }
    }.GetNewClosure()
    $preview.Add_Paint($paintPreview)
    $backgroundChoice.Add_SelectedIndexChanged({$previewState.Rendered=$false;$importButton.Enabled=$false;$preview.Invalidate()}.GetNewClosure())
    $recenter.Add_Click({$previewState.OffsetX=0.0;$previewState.OffsetY=0.0;$previewState.Rendered=$false;$importButton.Enabled=$false;$preview.Invalidate()}.GetNewClosure())
    $importButton.Add_Click({if($previewState.Rendered){$dialog.DialogResult=[System.Windows.Forms.DialogResult]::OK;$dialog.Close()}}.GetNewClosure())
    $cancelButton.Add_Click({$dialog.DialogResult=[System.Windows.Forms.DialogResult]::Cancel;$dialog.Close()}.GetNewClosure())
    $preview.Add_MouseDown({param($sender,$eventArgs)if($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left){$previewState.Dragging=$true;$previewState.StartX=$eventArgs.X-$previewState.OffsetX;$previewState.StartY=$eventArgs.Y-$previewState.OffsetY;$sender.Capture=$true}}.GetNewClosure())
    $preview.Add_MouseMove({param($sender,$eventArgs)if($previewState.Dragging){$previewState.OffsetX=[Math]::Max(-($sender.Width/2.0),[Math]::Min($sender.Width/2.0,$eventArgs.X-$previewState.StartX));$previewState.OffsetY=[Math]::Max(-($sender.Height/2.0),[Math]::Min($sender.Height/2.0,$eventArgs.Y-$previewState.StartY));$sender.Invalidate()}}.GetNewClosure())
    $preview.Add_MouseUp({param($sender,$eventArgs)if($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left){$previewState.Dragging=$false;$sender.Capture=$false}}.GetNewClosure())
    try{return ($dialog.ShowDialog($OwnerWindow) -eq [System.Windows.Forms.DialogResult]::OK)}finally{foreach($raster in $previewRasters.Values){$raster.Dispose()};$dialog.Dispose()}
}
function Get-CafeCS2ConvarGroup {
    param([string]$Name)
    if($Name -match '^(?:sensitivity|sensitivity_y_scale|zoom_sensitivity_ratio)$'){return 'Sensitivity'}
    if($Name -match '^(?:crosshair|cl_(?:crosshair[a-z0-9_]*|grenadecrosshair[a-z0-9_]*|ironsight_(?:dot_scale|usecrosshaircolor)))$'){return 'Crosshair'}
    if($Name -match '^(?:viewmodel_(?:fov|offset_[xyz]|presetpos|recoil)|cl_prefer_lefthanded)$'){return 'Viewmodel'}
    if($Name -match '^(?:hud_scaling|hud_showtargetid|cl_hud_color|cl_hud_radar_scale|cl_hud_radar_background_alpha|cl_radar_(?:always_centered|scale|icon_scale_min|rotate|square_with_scoreboard)|safezonex|safezoney|cl_showloadout)$'){return 'HUD and Radar'}
    if($Name -match '^(?:volume|voice_scale|voice_modenable|snd_(?:headphone_eq|mapobjective_volume|menumap_volume|menumusic_volume|musicvolume|othermusic_volume|mvp_volume|roundend_volume|roundstart_volume|roundaction_volume|tensecondwarning_volume|deathcamera_volume|mute_losefocus|mixahead|spatialize_lerp|steamaudio_enable_perspective_correction))$'){return 'Audio'}
    return ''
}
function ConvertFrom-CafeCS2ViewmodelCommands {
    param([Parameter(Mandatory=$true)][string]$Text)
    if($Text.Length -gt 4096){throw 'Viewmodel command text is too long.'}
    $values=[ordered]@{}
    foreach($command in @($Text -split '[;\r\n]+'|Where-Object{$_.Trim()})){
        if($command -match '^\s*(?<name>viewmodel_(?:fov|offset_[xyz]))\s+(?<value>-?[0-9]+(?:\.[0-9]+)?)\s*$'){
            $name=[string]$Matches.name.ToLowerInvariant();$value=[string]$Matches.value
            $number=0.0
            if(-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number) -or
               [double]::IsNaN($number) -or [double]::IsInfinity($number)){
                throw ('Invalid value for '+$name+'.')
            }
            $range=switch($name){
                'viewmodel_fov' {@{Min=60.0;Max=68.0}}
                'viewmodel_offset_x' {@{Min=-2.0;Max=2.5}}
                default {@{Min=-2.0;Max=2.0}}
            }
            if($number -lt $range.Min -or $number -gt $range.Max){throw ('Out-of-range value for '+$name+' ('+$range.Min+' to '+$range.Max+').')}
        }elseif($command -match '^\s*viewmodel_presetpos\s+(?<value>[012])\s*$'){
            $name='viewmodel_presetpos';$value=[string]$Matches.value
        }elseif($command -match '^\s*cl_prefer_lefthanded\s+(?<value>true|false|0|1)\s*$'){
            $name='cl_prefer_lefthanded'
            $value=if($Matches.value -in @('1','true')){'true'}else{'false'}
        }else{
            throw ('Unsupported or malformed viewmodel command: '+$command.Trim())
        }
        $values[$name]=$value
    }
    if(-not $values.Count){throw 'Paste at least one supported viewmodel command.'}
    return $values
}
function ConvertFrom-CafeCS2ViewmodelPaste {
    param([Parameter(Mandatory=$true)][string]$Text)
    if($Text.Length -gt 4096){throw 'Viewmodel command text is too long.'}
    $convars=[ordered]@{}
    $binds=[ordered]@{}
    $convarCommands=New-Object 'System.Collections.Generic.List[string]'
    foreach($command in @($Text -split '[;\r\n]+'|Where-Object{$_.Trim()})){
        if($command -match '(?i)^\s*bind\s+(?:"(?<quotedKey>[a-z0-9_]{1,24})"|(?<bareKey>[a-z0-9_]{1,24}))\s+(?:"(?<quotedAction>switchhands)"|(?<bareAction>switchhands))\s*$'){
            $key=[string]$Matches.quotedKey;if(-not $key){$key=[string]$Matches.bareKey};$key=$key.ToUpperInvariant()
            $action=[string]$Matches.quotedAction;if(-not $action){$action=[string]$Matches.bareAction};$action=$action.ToLowerInvariant()
            if($binds.Contains($key)){throw ('Paste contains more than one hand-switch bind for '+$key+'.')}
            $binds[$key]=$action
            continue
        }
        $convarCommands.Add([string]$command)
    }
    if($convarCommands.Count){$convars=ConvertFrom-CafeCS2ViewmodelCommands -Text ($convarCommands -join ';')}
    if(-not $convars.Count -and -not $binds.Count){throw 'Paste at least one supported viewmodel setting or hand-switch bind.'}
    $hasCustomValues=$false
    foreach($name in @('viewmodel_fov','viewmodel_offset_x','viewmodel_offset_y','viewmodel_offset_z')){if($convars.Contains($name)){$hasCustomValues=$true;break}}
    $preset=if($convars.Contains('viewmodel_presetpos')){[string]$convars['viewmodel_presetpos']}else{''}
    if($preset -in @('1','2') -and $hasCustomValues){throw 'A built-in preset cannot be combined with custom FOV or offsets. Paste presetpos 1 or 2 alone, or use presetpos 0 for custom values.'}
    if($preset -in @('1','2')){
        foreach($name in @('viewmodel_fov','viewmodel_offset_x','viewmodel_offset_y','viewmodel_offset_z')){$convars[$name]=$script:CafeCS2ResetToDefaultMarker}
    }elseif($hasCustomValues -and -not $convars.Contains('viewmodel_presetpos')){
        $convars['viewmodel_presetpos']='0'
    }
    return [pscustomobject]@{Convars=$convars;Binds=$binds}
}
function Merge-CafeCS2ViewmodelCommands {
    param([Parameter(Mandatory=$true)][string]$Text,$Existing)
    $convarCommands=New-Object 'System.Collections.Generic.List[string]'
    foreach($command in @($Text -split '[;\r\n]+'|Where-Object{$_.Trim()})){
        if($command -match '(?i)^\s*bind\s+(?:"[a-z0-9_]{1,24}"|[a-z0-9_]{1,24})\s+(?:"switchhands"|switchhands)\s*$'){continue}
        $convarCommands.Add([string]$command)
    }
    $values=[ordered]@{}
    if($convarCommands.Count){$values=ConvertFrom-CafeCS2ViewmodelCommands -Text ($convarCommands -join ';')}
    $hasCustomValues=$false
    foreach($name in @('viewmodel_fov','viewmodel_offset_x','viewmodel_offset_y','viewmodel_offset_z')){if($values.Contains($name)){$hasCustomValues=$true;break}}
    $preset=if($values.Contains('viewmodel_presetpos')){[string]$values['viewmodel_presetpos']}else{''}
    if($preset -in @('1','2') -and $hasCustomValues){throw 'A built-in preset cannot be combined with custom FOV or offsets. Paste presetpos 1 or 2 alone, or use presetpos 0 for custom values.'}
    if($preset -in @('1','2')){
        foreach($name in @('viewmodel_fov','viewmodel_offset_x','viewmodel_offset_y','viewmodel_offset_z')){$values[$name]=$script:CafeCS2ResetToDefaultMarker}
    }elseif($hasCustomValues -and -not $values.Contains('viewmodel_presetpos')){
        $values['viewmodel_presetpos']='0'
    }
    $merged=@{}
    if($Existing -is [System.Collections.IDictionary]){foreach($name in $Existing.Keys){$merged[[string]$name]=[string]$Existing[$name]}}
    foreach($name in $values.Keys){$merged[[string]$name]=[string]$values[$name]}
    Write-Output -NoEnumerate $merged
}
function Show-CafeCS2ViewmodelPasteDialog {
    param([string]$ProfileName,$OwnerWindow)
    $form=New-Object System.Windows.Forms.Form
    $form.Text='Paste Viewmodel - '+$ProfileName;$form.ClientSize=New-Object System.Drawing.Size(560,330);$form.MinimumSize=New-Object System.Drawing.Size(480,300)
    $form.StartPosition='CenterParent';$form.BackColor=$PANEL;$form.ForeColor=$WHITE;$form.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $intro=New-Object System.Windows.Forms.Label;$intro.Text='Paste one command or several. Separate commands with semicolons or new lines.';$intro.Location=[System.Drawing.Point]::new(16,14);$intro.Size=[System.Drawing.Size]::new(520,24);$intro.Anchor='Top,Left,Right';$form.Controls.Add($intro)
    $examples=New-Object System.Windows.Forms.Label;$examples.Text='Settings: viewmodel_fov, offsets, presetpos (0-2), cl_prefer_lefthanded. Binds: bind KEY switchhands';$examples.Location=[System.Drawing.Point]::new(16,42);$examples.Size=[System.Drawing.Size]::new(520,38);$examples.Anchor='Top,Left,Right';$examples.ForeColor=$MUTED;$form.Controls.Add($examples)
    $commandInput=New-Object System.Windows.Forms.TextBox;$commandInput.Multiline=$true;$commandInput.AcceptsReturn=$true;$commandInput.AcceptsTab=$false;$commandInput.ScrollBars='Vertical';$commandInput.Location=[System.Drawing.Point]::new(16,84);$commandInput.Size=[System.Drawing.Size]::new(520,150);$commandInput.Anchor='Top,Bottom,Left,Right';$commandInput.BackColor=$CARD;$commandInput.ForeColor=$BLACK;$form.Controls.Add($commandInput)
    $hint=New-Object System.Windows.Forms.Label;$hint.Text='Only pasted commands are updated; other saved or staged profile settings are preserved. Nothing is saved or synced until you use the profile editor buttons.';$hint.Location=[System.Drawing.Point]::new(16,242);$hint.Size=[System.Drawing.Size]::new(520,42);$hint.Anchor='Bottom,Left,Right';$hint.ForeColor=$MUTED;$form.Controls.Add($hint)
    $stage=New-Object System.Windows.Forms.Button;$stage.Text='Stage commands';$stage.Location=[System.Drawing.Point]::new(322,286);$stage.Size=[System.Drawing.Size]::new(118,30);$stage.Anchor='Bottom,Right';$stage.BackColor=$BLUE;$stage.ForeColor=$WHITE
    $cancel=New-Object System.Windows.Forms.Button;$cancel.Text='Cancel';$cancel.Location=[System.Drawing.Point]::new(450,286);$cancel.Size=[System.Drawing.Size]::new(86,30);$cancel.Anchor='Bottom,Right';$cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
    $form.Controls.Add($stage);$form.Controls.Add($cancel);$form.AcceptButton=$stage;$form.CancelButton=$cancel;$state=[pscustomobject]@{Commands=$null}
    $stage.Add_Click({try{$commandText=[string]$commandInput.Text;[void](ConvertFrom-CafeCS2ViewmodelPaste -Text $commandText);$state.Commands=$commandText;$form.DialogResult=[System.Windows.Forms.DialogResult]::OK;$form.Close()}catch{[void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Viewmodel commands','OK','Warning')}}.GetNewClosure())
    try{if($form.ShowDialog($OwnerWindow) -eq [System.Windows.Forms.DialogResult]::OK){return $state.Commands};return $null}finally{$form.Dispose()}
}
function ConvertFrom-CafeCS2UserConvarsText {
    param([Parameter(Mandatory=$true)][string]$Text,[string[]]$Groups=@('Sensitivity','Crosshair'))
    if($Text.Length -gt 1048576 -or $Text -notmatch '(?m)^\s*\{\s*$' -or $Text -notmatch '(?m)^\s*\}\s*$'){
        throw 'Unrecognized or oversized user convars KeyValues file.'
    }
    $values=@{}
    $rx='(?im)^\s*"(?<name>[a-z][a-z0-9_]*)"\s+"(?<v>[^"\r\n]{1,40})"\s*$'
    foreach($match in [regex]::Matches($Text,$rx)){
        $name=[string]$match.Groups['name'].Value
        $group=Get-CafeCS2ConvarGroup -Name $name
        if(-not $group -or $group -notin $Groups){continue}
        $value=[string]$match.Groups['v'].Value
        if($values.ContainsKey($name)){throw ('Duplicate CS2 saved '+$name+' values.')}
        if($value -notmatch '^(true|false|-?[0-9]+(\.[0-9]+)?)$'){
            throw ('Unexpected '+$name+' in convars.')
        }
        $number=0.0
        if($value -match '^-?[0-9]+(?:\.[0-9]+)?$' -and
           (-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number) -or
            [double]::IsNaN($number) -or [double]::IsInfinity($number) -or [Math]::Abs($number) -gt 100000)){
            throw ('Out-of-range '+$name+' in convars.')
        }
        if($name -ceq 'sensitivity' -and ($number -le 0 -or $number -gt 20)){throw 'Out-of-range sensitivity in saved CS2 convars.'}
        $values[$name]=$value
    }
    return $values
}
function Get-CafeCS2UserConvarsCapture {
    param($Source,[string[]]$Groups=@('Sensitivity','Crosshair'))
    if(@(Get-Process -Name 'cs2' -ErrorAction SilentlyContinue).Count){throw 'Close CS2 before capture.'}
    $path=Join-Path (Split-Path -Parent $Source.Path) 'cs2_user_convars_0_slot0.vcfg'
    if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw ('No saved CS2 user convars for Steam account '+$Source.AccountID)}
    $file=Get-Item -LiteralPath $path -ErrorAction Stop
    if($file.Length -lt 10 -or $file.Length -gt 1048576){throw 'Invalid user convars file size.'}
    $reader=New-Object IO.StreamReader($path,$true)
    try{$content=$reader.ReadToEnd()}finally{$reader.Dispose()}
    $values=ConvertFrom-CafeCS2UserConvarsText -Text $content -Groups $Groups
    $machinePath=Join-Path (Split-Path -Parent $Source.Path) 'cs2_machine_convars.vcfg'
    if('Audio' -in $Groups -and (Test-Path -LiteralPath $machinePath -PathType Leaf)){
        $machineFile=Get-Item -LiteralPath $machinePath -ErrorAction Stop
        if($machineFile.Length -lt 10 -or $machineFile.Length -gt 1048576){throw 'Invalid machine convars file size.'}
        $machineReader=New-Object IO.StreamReader($machinePath,$true)
        try{$machineContent=$machineReader.ReadToEnd()}finally{$machineReader.Dispose()}
        $machineValues=ConvertFrom-CafeCS2UserConvarsText -Text $machineContent -Groups @('Audio')
        foreach($name in $machineValues.Keys){$values[$name]=$machineValues[$name]}
    }
    $active=Get-CafeActiveSteamVideoFile
    if($active.AccountID -cne $Source.AccountID -or $active.Path -ine $Source.Path){throw 'Steam account changed during capture.'}
    return [pscustomobject]@{Values=$values;Path=$path}
}
function Get-CafeCS2BindGroup {
    param([string]$Key,[string]$Command)
    if($Key -in @('MWHEELUP','MWHEELDOWN')){return 'Scroll wheel'}
    $groups=@{
        '+forward'='Movement';'+back'='Movement';'+moveleft'='Movement';'+moveright'='Movement'
        '+jump'='Jump';'+duck'='Crouch';'+sprint'='Walk';'+use'='Use';'+reload'='Reload'
        '+voicerecord'='Voice';'+lookatweapon'='Inspect';'+showscores'='Scoreboard'
        '+attack'='Attack';'+attack2'='Secondary attack';'drop'='Drop'
        'switchhands'='Viewmodel'
    }
    if($groups.ContainsKey($Command)){return [string]$groups[$Command]}
    if($Command -match '^slot([1-5])$'){return 'Weapon slots'}
    if($Command -match '^slot(?:6|7|8|9|10)$'){return 'Grenade keys'}
    return ''
}
function Set-CafeCS2PendingVoiceBind {
    param([string]$ProfileName,[string]$Key,$BindsByProfile)
    if($null -eq $BindsByProfile -or $BindsByProfile -isnot [System.Collections.IDictionary]){throw 'Pending CS2 binds must be a profile dictionary.'}
    $normalized=[string]$Key.ToUpperInvariant()
    if($normalized -and $normalized -notmatch '^(?:[A-Z]|[0-9]|F(?:[1-9]|1[0-2])|MOUSE[1-5]|CAPSLOCK|ALT|SHIFT|CTRL|SPACE|TAB)$'){throw ('Unsupported push-to-talk key: '+$normalized)}
    $next=[ordered]@{}
    if($BindsByProfile.Contains($ProfileName)){foreach($bindKey in $BindsByProfile[$ProfileName].Keys){$next[[string]$bindKey.ToUpperInvariant()]=$BindsByProfile[$ProfileName][$bindKey]}}
    foreach($bindKey in @($next.Keys)){if([string]$next[$bindKey] -ceq '+voicerecord'){[void]$next.Remove($bindKey)}}
    if($normalized){$next[$normalized]='+voicerecord'}
    if($next.Count){$BindsByProfile[$ProfileName]=$next}else{[void]$BindsByProfile.Remove($ProfileName)}
    return ,$next
}
function Remove-CafeCS2PendingVoiceBindActions {
    param([string]$ProfileName,$BindsByProfile)
    if($null -eq $BindsByProfile -or $BindsByProfile -isnot [System.Collections.IDictionary]){throw 'Pending CS2 binds must be a profile dictionary.'}
    if(-not $BindsByProfile.Contains($ProfileName)){return ([ordered]@{})}
    $next=[ordered]@{}
    foreach($bindKey in $BindsByProfile[$ProfileName].Keys){
        $command=[string]$BindsByProfile[$ProfileName][$bindKey]
        if($command -ceq '+voicerecord'){continue}
        $next[[string]$bindKey.ToUpperInvariant()]=$command
    }
    if($next.Count){$BindsByProfile[$ProfileName]=$next}else{[void]$BindsByProfile.Remove($ProfileName)}
    return ,$next
}
function ConvertFrom-CafeCS2UserKeysText {
    param([Parameter(Mandatory=$true)][string]$Text,[string[]]$Groups=@('Movement','Jump','Crouch','Walk','Use','Voice','Reload','Inspect','Scoreboard','Attack','Secondary attack','Drop','Weapon slots','Grenade keys','Scroll wheel','Viewmodel'),[switch]$IncludeUnbound)
    if($Text.Length -gt 1048576){throw 'Saved CS2 binds file exceeds the 1 MB safety limit.'}
    $section=[regex]::Match($Text,'(?ims)"bindings"\s*\{(?<body>.*?)^\s*\}')
    if(-not $section.Success){throw 'Saved CS2 binds file has no recognized bindings section.'}
    $values=[ordered]@{}
    $rx='(?im)^[ \t]*"(?<key>[A-Z0-9_]{1,24})"[ \t]+"(?<command>(?:\\.|[^"\\]){0,180})"[ \t]*\r?$'
    foreach($match in [regex]::Matches($section.Groups['body'].Value,$rx)){
        $key=[string]$match.Groups['key'].Value.ToUpperInvariant()
        $command=[string]$match.Groups['command'].Value
        $command=$command.Replace([string][char]92+[string][char]34,[string][char]34).Replace([string][char]92+[string][char]92,[string][char]92)
        if($command.Contains('"') -or $command.Contains(';') -or $command.IndexOfAny([char[]]@([char]10,[char]13)) -ge 0 -or $command.Length -gt 180){throw ('Unsafe or unsupported saved bind for '+$key+'.')}
        $group=Get-CafeCS2BindGroup -Key $key -Command $command
        if($values.Contains($key)){throw ('Duplicate saved CS2 binding for '+$key+'.')}
        if(-not $command -and $IncludeUnbound -and $key -notin @('MWHEELUP','MWHEELDOWN')){$values[$key]=$command;continue}
        if(-not $group -or $group -notin $Groups){continue}
        $values[$key]=$command
        if(@($values.Values|Where-Object{$_ -ceq '+voicerecord'}).Count -gt 1){throw 'Multiple saved CS2 push-to-talk bindings were found; review them manually.'}
    }
    return $values
}
function Get-CafeCS2UserKeysCapture {
    param($Source,[string[]]$Groups=@('Movement','Jump','Crouch','Walk','Use','Voice','Reload','Inspect','Scoreboard','Attack','Secondary attack','Drop','Weapon slots','Grenade keys','Scroll wheel','Viewmodel'))
    if(@(Get-Process -Name 'cs2' -ErrorAction SilentlyContinue).Count){throw 'Close CS2 before capture.'}
    $path=Join-Path (Split-Path -Parent $Source.Path) 'cs2_user_keys_0_slot0.vcfg'
    if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw ('No saved CS2 key bindings for Steam account '+$Source.AccountID)}
    $file=Get-Item -LiteralPath $path -ErrorAction Stop
    if($file.Length -lt 10 -or $file.Length -gt 1048576){throw 'Invalid saved CS2 binds file size.'}
    $reader=New-Object IO.StreamReader($path,$true)
    try{$content=$reader.ReadToEnd()}finally{$reader.Dispose()}
    $values=ConvertFrom-CafeCS2UserKeysText -Text $content -Groups $Groups -IncludeUnbound
    $active=Get-CafeActiveSteamVideoFile
    if($active.AccountID -cne $Source.AccountID -or $active.Path -ine $Source.Path){throw 'Steam account changed during capture.'}
    return [pscustomobject]@{Values=$values;Path=$path}
}
function Get-CafeCS2CfgBindMap {
    param([string]$Content,[string[]]$Keys=@())
    $values=@{}
    $rx='(?im)^[ \t]*(?:bind[ \t]+"?(?<key>[A-Z0-9_]{1,24})"?[ \t]+"(?<command>(?:\\.|[^"\\])*)"|unbind[ \t]+"?(?<unboundKey>[A-Z0-9_]{1,24})"?)[ \t]*(?://[^\r\n]*)?(?=\r?$)'
    foreach($match in [regex]::Matches($Content,$rx)){
        $key=if($match.Groups['key'].Success){[string]$match.Groups['key'].Value.ToUpperInvariant()}else{[string]$match.Groups['unboundKey'].Value.ToUpperInvariant()}
        if($Keys.Count -and $key -notin $Keys){continue}
        if($values.ContainsKey($key)){throw ('Multiple profile CFG binds for '+$key+'; resolve them manually before importing.')}
        $values[$key]=if($match.Groups['command'].Success){[string]$match.Groups['command'].Value}else{''}
    }
    return $values
}
function Set-CafeCapturedBindsInCfg {
    param([string]$Content,$Binds)
    $text=$Content
    if($null -eq $Binds){return $text}
    $newline=if($text.Contains(([string][char]13+[string][char]10))){[string][char]13+[string][char]10}else{[string][char]10}
    $capturedVoice=$false
    foreach($capturedCommand in $Binds.Values){if([string]$capturedCommand -ceq '+voicerecord'){$capturedVoice=$true;break}}
    if($capturedVoice){
        $voicePattern='(?im)^[ \t]*bind[ \t]+"?[A-Z0-9_]{1,24}"?[ \t]+"?\+voicerecord"?[ \t]*(?://[^\r\n]*)?(?:\r\n|\n|$)'
        $text=[regex]::Replace($text,$voicePattern,'')
    }
    foreach($key in @($Binds.Keys|Sort-Object)){
        $normalized=[string]$key.ToUpperInvariant()
        if($normalized -notmatch '^[A-Z0-9_]{1,24}$'){throw ('Unsupported captured bind key: '+$key)}
        $command=[string]$Binds[$key]
        if($command -ceq $script:CafeCS2ResetToDefaultMarker){
            $existingResetBind=Get-CafeCS2CfgBindMap -Content $text -Keys @($normalized)
            if($existingResetBind.ContainsKey($normalized) -and -not (Get-CafeCS2BindGroup -Key $normalized -Command ([string]$existingResetBind[$normalized]))){throw ('Refusing to reset unsupported profile CFG bind '+$normalized+'.')}
            $resetRx='(?im)^[ \t]*(?:bind[ \t]+"?'+[regex]::Escape($normalized)+'"?[ \t]+"(?:\\.|[^"\\])*"|unbind[ \t]+"?'+[regex]::Escape($normalized)+'"?)[ \t]*(?://[^\r\n]*)?(?:\r\n|\n|$)'
            $resetMatches=[regex]::Matches($text,$resetRx)
            if($resetMatches.Count -gt 1){throw ('Duplicate profile CFG bind for '+$normalized+'.')}
            if($resetMatches.Count -eq 1){$resetMatch=$resetMatches[0];$text=$text.Remove($resetMatch.Index,$resetMatch.Length)}
            continue
        }
        if($command.Contains('"') -or $command.Contains(';') -or $command.IndexOfAny([char[]]@([char]10,[char]13)) -ge 0 -or $command.Length -gt 180){throw ('Unsafe captured bind command for '+$normalized)}
        if($command -and -not (Get-CafeCS2BindGroup -Key $normalized -Command $command)){throw ('Unsupported captured action for '+$normalized)}
        [void](Get-CafeCS2CfgBindMap -Content $text -Keys @($normalized))
        $escapedKey=[regex]::Escape($normalized)
        $rx='(?im)^[ \t]*(?:bind[ \t]+"?'+$escapedKey+'"?[ \t]+"(?:\\.|[^"\\])*"|unbind[ \t]+"?'+$escapedKey+'"?)[ \t]*(?://[^\r\n]*)?(?:\r\n|\n|$)'
        $matches=[regex]::Matches($text,$rx)
        if($matches.Count -gt 1){throw ('Duplicate profile CFG bind for '+$normalized+'.')}
        $line=if($command){'bind "'+$normalized+'" "'+$command+'"'}else{'unbind "'+$normalized+'"'}
        if($matches.Count){$m=$matches[0];$text=$text.Remove($m.Index,$m.Length).Insert($m.Index,$line+$newline)}
        else{if($text.Length -and -not $text.EndsWith([string][char]10)){$text+=$newline};$text+=$line+$newline}
    }
    return $text
}
function Get-CafeCS2CfgConvarValue {
    param([string]$Content,[string]$Name)
    $rx='(?im)^[ \t]*'+[regex]::Escape($Name)+'[ \t]+"(?<value>[^"\r\n]*)"[ \t]*(?://[^\r\n]*)?(?=\r?$)'
    $matches=[regex]::Matches($Content,$rx)
    if($matches.Count -gt 1){throw ('Multiple profile CFG values for '+$Name+'.')}
    if(-not $matches.Count){return $null}
    return [string]$matches[0].Groups['value'].Value
}
function Get-CafeCS2CfgConvarMap {
    param([string]$Content)
    $values=[ordered]@{}
    $rx='(?im)^[ \t]*(?<name>[a-z][a-z0-9_]*)[ \t]+"?(?<value>true|false|-?[0-9]+(?:\.[0-9]+)?)"?[ \t]*(?://[^\r\n]*)?(?=\r?$)'
    foreach($match in [regex]::Matches($Content,$rx)){
        $name=[string]$match.Groups['name'].Value
        if(-not (Get-CafeCS2ConvarGroup -Name $name)){continue}
        if($values.Contains($name)){throw ('Multiple profile CFG values for '+$name+'.')}
        $values[$name]=[string]$match.Groups['value'].Value
    }
    return $values
}
function Get-CafeCS2CaptureDisplayName {
    param([string]$Name)
    $labels=@{
        Width='Resolution width';Height='Resolution height';RefreshHz='Refresh Rate';AspectRatioMode='Aspect Ratio';Fullscreen='Display Mode'
        MSAASamples='Multisampling Anti-Aliasing';ShadowQuality='Global Shadow Quality';DynamicShadows='Dynamic Shadows';TextureDetail='Model / Texture Detail'
        ShaderQuality='Shader Detail';ParticleDetail='Particle Detail';AmbientOcclusion='Ambient Occlusion';HDRDetail='High Dynamic Range';NvidiaReflex='NVIDIA Reflex Low Latency'
        TextureFiltering='Texture Filtering';FSRDetail='FidelityFX Super Resolution';VSync='Vertical Sync';CMAA='CMAA2'
        sensitivity='Sensitivity';crosshair='Enable Crosshair';cl_crosshair_drawoutline='Draw Crosshair Outline';cl_crosshair_recoil='Follow Recoil';cl_crosshair_sniper_width='Sniper Scope Width';cl_crosshair_t='T Style';cl_crosshairalpha='Crosshair Alpha';cl_crosshaircolor='Crosshair Color';cl_crosshaircolor_a='Crosshair Alpha';cl_crosshaircolor_r='Crosshair Red';cl_crosshaircolor_g='Crosshair Green';cl_crosshaircolor_b='Crosshair Blue';cl_crosshairdot='Center Dot';cl_crosshairgap='Crosshair Gap';cl_crosshair_gap='Crosshair Gap';cl_crosshair_length='Crosshair Size';cl_crosshair_thickness='Crosshair Thickness';cl_crosshairgap_useweaponvalue='Follow Weapon Accuracy';cl_crosshairsize='Crosshair Size';cl_crosshairstyle='Crosshair Style';cl_crosshairthickness='Crosshair Thickness';cl_crosshairusealpha='Use Custom Alpha';cl_crosshair_dynamic_maxdist_splitratio='Dynamic Split Ratio';cl_crosshair_dynamic_splitalpha_innermod='Inner Split Alpha';cl_crosshair_dynamic_splitalpha_outermod='Outer Split Alpha';cl_crosshair_dynamic_splitdist='Dynamic Split Distance';cl_fixedcrosshairgap='Fixed Crosshair Gap';cl_grenadecrosshair_decoy='Decoy Grenade Crosshair';cl_grenadecrosshair_explosive='HE Grenade Crosshair';cl_grenadecrosshair_fire='Fire Grenade Crosshair';cl_grenadecrosshair_flash='Flashbang Crosshair';cl_grenadecrosshair_keepusercrosshair='Keep User Crosshair';cl_grenadecrosshair_smoke='Smoke Grenade Crosshair';cl_grenadecrosshairdelay_decoy='Decoy Crosshair Delay';cl_grenadecrosshairdelay_explosive='HE Crosshair Delay';cl_grenadecrosshairdelay_fire='Fire Crosshair Delay';cl_grenadecrosshairdelay_flash='Flashbang Crosshair Delay';cl_grenadecrosshairdelay_smoke='Smoke Crosshair Delay';cl_ironsight_dot_scale='Iron Sight Dot Scale';cl_ironsight_usecrosshaircolor='Use Crosshair Color for Iron Sights';viewmodel_fov='Viewmodel FOV';viewmodel_offset_x='Viewmodel Offset X';viewmodel_offset_y='Viewmodel Offset Y';viewmodel_offset_z='Viewmodel Offset Z'
        viewmodel_presetpos='Viewmodel preset position';viewmodel_recoil='Viewmodel recoil';cl_prefer_lefthanded='Preferred hand'
        hud_scaling='HUD scale';hud_showtargetid='Show Target ID';cl_hud_color='HUD Color';cl_hud_radar_scale='Radar HUD Scale';cl_hud_radar_background_alpha='Radar Background Opacity';cl_radar_scale='Radar Scale';cl_radar_always_centered='Radar Always Centered';cl_radar_square_with_scoreboard='Square Radar with Scoreboard'
        cl_radar_icon_scale_min='Radar Icon Scale';cl_radar_rotate='Radar Rotates';cl_showloadout='Always Show Inventory';safezonex='HUD safe zone X';safezoney='HUD safe zone Y'
        volume='Master Volume';voice_scale='VOIP Volume';voice_modenable='Enable Voice';snd_headphone_eq='EQ Profile';snd_mapobjective_volume='Map Objective Volume';snd_menumap_volume='Menu Map Volume';snd_menumusic_volume='Menu Music Volume';snd_musicvolume='Music Volume';snd_othermusic_volume='Other Music Volume';snd_mvp_volume='MVP Music Volume'
        snd_roundend_volume='Round end volume';snd_roundstart_volume='Round start volume';snd_roundaction_volume='Round action volume';snd_tensecondwarning_volume='10 second warning volume';snd_deathcamera_volume='Death camera volume';snd_mute_losefocus='Play audio when game is in background';snd_mixahead='Audio mix ahead';snd_spatialize_lerp='L/R Isolation';snd_steamaudio_enable_perspective_correction='Perspective correction'
    }
    if($labels.ContainsKey($Name)){return [string]$labels[$Name]}
    return $Name
}
function Format-CafeCS2CaptureValue {
    param([string]$Name,[string]$Value)
    if($Name -in @('AspectRatioMode','Fullscreen','FSRDetail')){
        $maps=@{AspectRatioMode=@('4:3','16:9','16:10');Fullscreen=@('Windowed','Fullscreen');FSRDetail=@('Disabled','Performance','Balanced','Quality','Ultra Quality')}
        $index=[int]$Value;$map=[string[]]$maps[$Name]
        if($index -ge 0 -and $index -lt $map.Count){return $map[$index]}
    }
    if($Name -eq 'MSAASamples'){if([int]$Value -eq 0){return 'None'};return ($Value+'x MSAA')}
    if($Value -ceq 'true'){return 'On'}
    if($Value -ceq 'false'){return 'Off'}
    return $Value
}
function Show-CafeCS2ExtrasDialog {
    param([string]$ProfileName,[string]$ProfileCfg,$PendingConvars,$PendingBinds,$OwnerWindow)
    $resetMarker=[string]$script:CafeCS2ResetToDefaultMarker
    $baseConvars=Get-CafeCS2CfgConvarMap -Content $ProfileCfg
    $launcherBaseline=Get-CS2ProfileBaselineCfgText
    $baselineConvars=Get-CafeCS2CfgConvarMap -Content $launcherBaseline
    $effectiveConvars=[ordered]@{};foreach($key in $baseConvars.Keys){$effectiveConvars[$key]=$baseConvars[$key]}
    if($PendingConvars){foreach($key in $PendingConvars.Keys){if([string]$PendingConvars[$key] -ceq $resetMarker){[void]$effectiveConvars.Remove([string]$key)}else{$effectiveConvars[[string]$key]=[string]$PendingConvars[$key]}}}
    $baseBinds=Get-CafeCS2CfgBindMap -Content $ProfileCfg
    $baselineBinds=Get-CafeCS2CfgBindMap -Content $launcherBaseline
    $effectiveBinds=[ordered]@{};foreach($key in $baseBinds.Keys){$effectiveBinds[$key]=$baseBinds[$key]}
    if($PendingBinds){foreach($key in $PendingBinds.Keys){if([string]$PendingBinds[$key] -ceq $resetMarker){[void]$effectiveBinds.Remove([string]$key)}else{$effectiveBinds[[string]$key.ToUpperInvariant()]=[string]$PendingBinds[$key]}}}
    $initialEffectiveBinds=[ordered]@{};foreach($key in $effectiveBinds.Keys){$initialEffectiveBinds[$key]=$effectiveBinds[$key]}

    $catalog=@(
        'crosshair','cl_crosshair_drawoutline','cl_crosshair_recoil','cl_crosshair_sniper_width','cl_crosshair_t','cl_crosshairalpha','cl_crosshaircolor','cl_crosshaircolor_b','cl_crosshaircolor_g','cl_crosshaircolor_r','cl_crosshairdot','cl_crosshairgap','cl_crosshair_gap','cl_crosshair_length','cl_crosshair_thickness','cl_crosshaircolor_a','cl_crosshairgap_useweaponvalue','cl_crosshairsize','cl_crosshairstyle','cl_crosshairthickness','cl_crosshairusealpha','cl_crosshair_dynamic_maxdist_splitratio','cl_crosshair_dynamic_splitalpha_innermod','cl_crosshair_dynamic_splitalpha_outermod','cl_crosshair_dynamic_splitdist','cl_fixedcrosshairgap','cl_grenadecrosshair_decoy','cl_grenadecrosshair_explosive','cl_grenadecrosshair_fire','cl_grenadecrosshair_flash','cl_grenadecrosshair_keepusercrosshair','cl_grenadecrosshair_smoke','cl_grenadecrosshairdelay_decoy','cl_grenadecrosshairdelay_explosive','cl_grenadecrosshairdelay_fire','cl_grenadecrosshairdelay_flash','cl_grenadecrosshairdelay_smoke','cl_ironsight_dot_scale','cl_ironsight_usecrosshaircolor',
        'viewmodel_fov','viewmodel_offset_x','viewmodel_offset_y','viewmodel_offset_z','viewmodel_presetpos','viewmodel_recoil','cl_prefer_lefthanded',
        'hud_scaling','hud_showtargetid','cl_hud_color','cl_hud_radar_scale','cl_hud_radar_background_alpha','cl_radar_always_centered','cl_radar_scale','cl_radar_icon_scale_min','cl_radar_rotate','cl_radar_square_with_scoreboard','safezonex','safezoney','cl_showloadout',
        'volume','voice_scale','voice_modenable','snd_headphone_eq','snd_mapobjective_volume','snd_menumap_volume','snd_menumusic_volume','snd_musicvolume','snd_othermusic_volume','snd_mvp_volume','snd_roundend_volume','snd_roundstart_volume','snd_roundaction_volume','snd_tensecondwarning_volume','snd_deathcamera_volume','snd_mute_losefocus','snd_mixahead','snd_spatialize_lerp','snd_steamaudio_enable_perspective_correction'
    )
    $catalogExtraNames=@($baseConvars.Keys);if($PendingConvars){$catalogExtraNames+=@($PendingConvars.Keys)}
    foreach($name in $catalogExtraNames){if($name -ne 'sensitivity' -and (Get-CafeCS2ConvarGroup -Name $name) -and $name -notin $catalog){$catalog+=([string]$name)}}
    $groups=@('Crosshair','Viewmodel','HUD and Radar','Audio')
    $form=New-Object System.Windows.Forms.Form
    $form.Text='Extras - '+$ProfileName+' CS2 profile';$form.ClientSize=New-Object System.Drawing.Size(980,660);$form.MinimumSize=New-Object System.Drawing.Size(830,540)
    $form.StartPosition='CenterParent';$form.BackColor=$PANEL;$form.ForeColor=$WHITE;$form.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $tabs=New-Object System.Windows.Forms.TabControl;$tabs.Dock='Fill';$form.Controls.Add($tabs)
    $grids=@{}
    foreach($group in $groups){
        $page=New-Object System.Windows.Forms.TabPage;$page.Text=$group;$page.BackColor=$PANEL;$page.AutoScroll=$true;[void]$tabs.TabPages.Add($page)
        $grid=New-Object System.Windows.Forms.DataGridView;$grid.Location=[System.Drawing.Point]::new(10,10);$grid.Size=[System.Drawing.Size]::new(940,520);$grid.Anchor='Top,Bottom,Left,Right'
        $grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false;$grid.AllowUserToResizeRows=$false;$grid.RowHeadersVisible=$false;$grid.MultiSelect=$false;$grid.SelectionMode='FullRowSelect';$grid.AutoSizeRowsMode='AllCells';$grid.BackgroundColor=$CARD;$grid.ForeColor=$BLACK
        foreach($spec in @(@('Setting',190),@('CS2 command',290),@('Current profile',210),@('Edit value (blank = default)',220))){$column=New-Object System.Windows.Forms.DataGridViewTextBoxColumn;$column.Name=$spec[0];$column.HeaderText=$spec[0];$column.Width=[int]$spec[1];$column.ReadOnly=($spec[0] -ne 'Edit value (blank = default)');[void]$grid.Columns.Add($column)}
        $page.Controls.Add($grid);$grids[$group]=$grid
        $names=@($catalog|Where-Object{(Get-CafeCS2ConvarGroup -Name $_) -eq $group}|Sort-Object -Unique)
        foreach($name in $names){
            $hasBase=$baseConvars.Contains($name);$baseValue=if($hasBase){[string]$baseConvars[$name]}else{''}
            $editValue=if($effectiveConvars.Contains($name)){[string]$effectiveConvars[$name]}else{''}
            $defaultValue=if($baselineConvars.Contains($name)){[string]$baselineConvars[$name]}else{$null}
            $current=if($hasBase){Format-CafeCS2CaptureValue $name $baseValue}elseif($null -ne $defaultValue){(Format-CafeCS2CaptureValue $name $defaultValue)+' (launcher baseline)'}else{'CS2 default'}
            $row=$grid.Rows.Add((Get-CafeCS2CaptureDisplayName $name),$name,$current,$editValue);$grid.Rows[$row].Tag=[pscustomobject]@{Name=$name;BaseValue=$baseValue;HasBase=$hasBase}
        }
        $resetSelected=New-Object System.Windows.Forms.Button;$resetSelected.Text='Reset selected to default';$resetSelected.Location=[System.Drawing.Point]::new(12,540);$resetSelected.Size=[System.Drawing.Size]::new(165,30);$resetSelected.Anchor='Bottom,Left'
        $resetGroup=New-Object System.Windows.Forms.Button;$resetGroup.Text='Reset section to defaults';$resetGroup.Location=[System.Drawing.Point]::new(185,540);$resetGroup.Size=[System.Drawing.Size]::new(175,30);$resetGroup.Anchor='Bottom,Left'
        $page.Controls.Add($resetSelected);$page.Controls.Add($resetGroup)
        $resetSelected.Add_Click({if($grid.SelectedRows.Count){$grid.SelectedRows[0].Cells['Edit value (blank = default)'].Value=''}}.GetNewClosure())
        $resetGroup.Add_Click({foreach($row in $grid.Rows){$row.Cells['Edit value (blank = default)'].Value=''}}.GetNewClosure())
    }

    $bindPage=New-Object System.Windows.Forms.TabPage;$bindPage.Text='Binds';$bindPage.BackColor=$PANEL;$bindPage.AutoScroll=$true;[void]$tabs.TabPages.Add($bindPage)
    $bindGrid=New-Object System.Windows.Forms.DataGridView;$bindGrid.Location=[System.Drawing.Point]::new(10,10);$bindGrid.Size=[System.Drawing.Size]::new(940,450);$bindGrid.Anchor='Top,Bottom,Left,Right'
    $bindGrid.AllowUserToAddRows=$false;$bindGrid.AllowUserToDeleteRows=$false;$bindGrid.AllowUserToResizeRows=$false;$bindGrid.RowHeadersVisible=$false;$bindGrid.MultiSelect=$false;$bindGrid.SelectionMode='FullRowSelect';$bindGrid.AutoSizeRowsMode='AllCells';$bindGrid.BackgroundColor=$CARD;$bindGrid.ForeColor=$BLACK
    foreach($spec in @(@('Group',150),@('Key',150),@('Current profile action',260),@('Edit action (blank = default)',330))){$column=New-Object System.Windows.Forms.DataGridViewTextBoxColumn;$column.Name=$spec[0];$column.HeaderText=$spec[0];$column.Width=[int]$spec[1];$column.ReadOnly=($spec[0] -ne 'Edit action (blank = default)');[void]$bindGrid.Columns.Add($column)}
    $bindPage.Controls.Add($bindGrid)
    $bindKeys=@($baseBinds.Keys)+@($baselineBinds.Keys);if($PendingBinds){$bindKeys+=@($PendingBinds.Keys)};$bindKeys=@($bindKeys|Sort-Object -Unique)
    foreach($key in $bindKeys){
        $key=[string]$key.ToUpperInvariant();$baseAction=if($baseBinds.ContainsKey($key)){[string]$baseBinds[$key]}else{''}
        $action=if($effectiveBinds.Contains($key)){[string]$effectiveBinds[$key]}else{''}
        $groupAction=if($action){$action}elseif($baseAction){$baseAction}elseif($baselineBinds.ContainsKey($key)){[string]$baselineBinds[$key]}else{''}
        $group=Get-CafeCS2BindGroup -Key $key -Command $groupAction
        if(-not $group -or $group -eq 'Scroll wheel' -and $key -notin @('MWHEELUP','MWHEELDOWN')){continue}
        $defaultAction=if($baselineBinds.ContainsKey($key)){[string]$baselineBinds[$key]}else{$null}
        $current=if($baseAction){$baseAction}elseif($null -ne $defaultAction){$defaultAction+' (launcher baseline)'}else{'CS2 default'}
        $row=$bindGrid.Rows.Add($group,$key,$current,$action);$bindGrid.Rows[$row].Tag=[pscustomobject]@{Key=$key;HasBase=$baseBinds.ContainsKey($key);BaseAction=$baseAction}
    }
    $keyLabel=New-Object System.Windows.Forms.Label;$keyLabel.Text='New key';$keyLabel.Location=[System.Drawing.Point]::new(12,464);$keyLabel.Size=[System.Drawing.Size]::new(130,22);$keyLabel.Anchor='Bottom,Left';$bindPage.Controls.Add($keyLabel)
    $actionLabel=New-Object System.Windows.Forms.Label;$actionLabel.Text='CS2 action';$actionLabel.Location=[System.Drawing.Point]::new(150,464);$actionLabel.Size=[System.Drawing.Size]::new(360,22);$actionLabel.Anchor='Bottom,Left';$bindPage.Controls.Add($actionLabel)
    $keyInput=New-Object System.Windows.Forms.TextBox;$keyInput.Location=[System.Drawing.Point]::new(12,490);$keyInput.Size=[System.Drawing.Size]::new(130,28);$keyInput.Anchor='Bottom,Left'
    $actionChoice=New-Object System.Windows.Forms.ComboBox;$actionChoice.DropDownStyle='DropDownList';$actionChoice.Location=[System.Drawing.Point]::new(150,490);$actionChoice.Size=[System.Drawing.Size]::new(360,28);$actionChoice.Anchor='Bottom,Left';$actionChoice.BackColor=$CARD;$actionChoice.ForeColor=$BLACK
    $actionOptions=@('+forward','+back','+moveleft','+moveright','+jump','+duck','+sprint','+use','+reload','+voicerecord','+lookatweapon','+showscores','+attack','+attack2','drop','slot1','slot2','slot3','slot4','slot5','slot6','slot7','slot8','slot9','slot10','switchhands','invprev','invnext')
    $wheelActions=@('invprev','invnext')
    foreach($wheelKey in @('MWHEELUP','MWHEELDOWN')){foreach($bindMap in @($effectiveBinds,$baselineBinds)){if($bindMap.Contains($wheelKey)){$wheelAction=[string]$bindMap[$wheelKey];if($wheelAction -and $wheelAction -notin $actionOptions -and $wheelAction -notmatch '[";\r\n]' -and $wheelAction.Length -le 180){$actionOptions+= $wheelAction;$wheelActions+=$wheelAction}}}}
    foreach($action in $actionOptions){$actionGroup=Get-CafeCS2BindGroup -Key 'KEY' -Command $action;if(-not $actionGroup -and $action -in $wheelActions){$actionGroup='Scroll wheel'};[void]$actionChoice.Items.Add(($actionGroup+' — '+$action))};if($actionChoice.Items.Count){$actionChoice.SelectedIndex=0}
    $addBind=New-Object System.Windows.Forms.Button;$addBind.Text='Add bind';$addBind.Location=[System.Drawing.Point]::new(520,488);$addBind.Size=[System.Drawing.Size]::new(100,32);$addBind.Anchor='Bottom,Left'
    $resetBind=New-Object System.Windows.Forms.Button;$resetBind.Text='Reset selected to default';$resetBind.Location=[System.Drawing.Point]::new(630,488);$resetBind.Size=[System.Drawing.Size]::new(170,32);$resetBind.Anchor='Bottom,Left'
    $resetBindGroup=New-Object System.Windows.Forms.Button;$resetBindGroup.Text='Reset selected group';$resetBindGroup.Location=[System.Drawing.Point]::new(810,488);$resetBindGroup.Size=[System.Drawing.Size]::new(140,32);$resetBindGroup.Anchor='Bottom,Left'
    $bindHint=New-Object System.Windows.Forms.Label;$bindHint.Text='Reset removes the profile override so the CS2 or launcher default can take effect. For scroll wheel keys, a single supported action may be edited.';$bindHint.Location=[System.Drawing.Point]::new(12,530);$bindHint.Size=[System.Drawing.Size]::new(910,42);$bindHint.Anchor='Bottom,Left,Right';$bindHint.ForeColor=$MUTED
    $bindPage.Controls.Add($keyInput);$bindPage.Controls.Add($actionChoice);$bindPage.Controls.Add($addBind);$bindPage.Controls.Add($resetBind);$bindPage.Controls.Add($resetBindGroup);$bindPage.Controls.Add($bindHint)
    $addBind.Add_Click({
        $key=$keyInput.Text.Trim().ToUpperInvariant();if($key -notmatch '^[A-Z0-9_]{1,24}$'){[void][System.Windows.Forms.MessageBox]::Show('Enter a valid CS2 key name.','Extras bind','OK','Warning');return}
        if(@($bindGrid.Rows|Where-Object{[string]$_.Cells['Key'].Value -ceq $key}).Count){[void][System.Windows.Forms.MessageBox]::Show('That key is already listed. Edit its row instead.','Extras bind','OK','Warning');return}
        if($actionChoice.SelectedIndex -lt 0){return};$action=[string]$actionChoice.SelectedItem;$action=$action.Substring($action.LastIndexOf('—')+1).Trim()
        $group=Get-CafeCS2BindGroup -Key $key -Command $action;if(-not $group -or $key -in @('MWHEELUP','MWHEELDOWN') -and $action -notin $actionOptions){[void][System.Windows.Forms.MessageBox]::Show('That key/action combination is not supported.','Extras bind','OK','Warning');return}
        $baseAction=if($baseBinds.ContainsKey($key)){[string]$baseBinds[$key]}else{''};$defaultAction=if($baselineBinds.ContainsKey($key)){[string]$baselineBinds[$key]}else{$null};$current=if($baseAction){$baseAction}elseif($null -ne $defaultAction){$defaultAction+' (launcher baseline)'}else{'CS2 default'}
        $row=$bindGrid.Rows.Add($group,$key,$current,$action);$bindGrid.Rows[$row].Tag=[pscustomobject]@{Key=$key;HasBase=$baseBinds.ContainsKey($key);BaseAction=$baseAction};$keyInput.Clear()
    }.GetNewClosure())
    $resetBind.Add_Click({if($bindGrid.SelectedRows.Count){$bindGrid.SelectedRows[0].Cells['Edit action (blank = default)'].Value=''}}.GetNewClosure())
    $resetBindGroup.Add_Click({if(-not $bindGrid.SelectedRows.Count){return};$group=[string]$bindGrid.SelectedRows[0].Cells['Group'].Value;foreach($row in $bindGrid.Rows){if([string]$row.Cells['Group'].Value -ceq $group){$row.Cells['Edit action (blank = default)'].Value=''}}}.GetNewClosure())

    $hint=New-Object System.Windows.Forms.Label;$hint.Text='Review the values here, then Stage Extras. Nothing is saved, synced, or written to CS2 until you use the profile editor buttons.';$hint.Location=[System.Drawing.Point]::new(12,620);$hint.Size=[System.Drawing.Size]::new(700,24);$hint.Anchor='Bottom,Left';$hint.ForeColor=$MUTED;$form.Controls.Add($hint)
    $stage=New-Object System.Windows.Forms.Button;$stage.Text='Stage Extras';$stage.Location=[System.Drawing.Point]::new(740,610);$stage.Size=[System.Drawing.Size]::new(105,34);$stage.Anchor='Bottom,Right';$stage.BackColor=$BLUE;$stage.ForeColor=$WHITE
    $cancel=New-Object System.Windows.Forms.Button;$cancel.Text='Cancel';$cancel.Location=[System.Drawing.Point]::new(855,610);$cancel.Size=[System.Drawing.Size]::new(95,34);$cancel.Anchor='Bottom,Right';$cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
    $form.Controls.Add($stage);$form.Controls.Add($cancel);$state=[pscustomobject]@{Result=$null}
    $stage.Add_Click({
        try{
            foreach($grid in $grids.Values){$grid.EndEdit()};$bindGrid.EndEdit()
            $nextConvars=@{};if($PendingConvars){foreach($name in $PendingConvars.Keys){$nextConvars[[string]$name]=[string]$PendingConvars[$name]}}
            foreach($grid in $grids.Values){foreach($row in $grid.Rows){$name=[string]$row.Tag.Name;$value=([string]$row.Cells['Edit value (blank = default)'].Value).Trim()
                if(-not $value){if($baseConvars.Contains($name)){$nextConvars[$name]=$resetMarker}else{[void]$nextConvars.Remove($name)};continue}
                $compareValue=if($baseConvars.Contains($name)){[string]$baseConvars[$name]}elseif($baselineConvars.Contains($name)){[string]$baselineConvars[$name]}else{$null}
                if($null -ne $compareValue -and $compareValue -ceq $value){[void]$nextConvars.Remove($name)}else{$nextConvars[$name]=$value}
            }}
            [void](Set-CafeCapturedConvarsInCfg -Content '' -Values $nextConvars)
            $nextBinds=[ordered]@{};if($PendingBinds){foreach($key in $PendingBinds.Keys){$nextBinds[[string]$key.ToUpperInvariant()]=[string]$PendingBinds[$key]}}
            $seen=@{}
            foreach($row in $bindGrid.Rows){$key=[string]$row.Tag.Key;$action=([string]$row.Cells['Edit action (blank = default)'].Value).Trim();if($seen.ContainsKey($key)){throw ('Duplicate key '+$key+'.')};$seen[$key]=$true
                if(-not $action){if($baseBinds.ContainsKey($key)){$nextBinds[$key]=$resetMarker}else{[void]$nextBinds.Remove($key)};continue}
                if(-not (Get-CafeCS2BindGroup -Key $key -Command $action)){throw ('Unsupported CS2 bind action for '+$key+': '+$action)}
                if($key -in @('MWHEELUP','MWHEELDOWN') -and $action -notin $actionOptions){throw ('Unsupported scroll-wheel action for '+$key+': '+$action)}
                $compareAction=if($baseBinds.ContainsKey($key)){[string]$baseBinds[$key]}elseif($baselineBinds.ContainsKey($key)){[string]$baselineBinds[$key]}else{$null}
                if($null -ne $compareAction -and $compareAction -ceq $action){[void]$nextBinds.Remove($key)}else{$nextBinds[$key]=$action}
            }
            [void](Set-CafeCapturedBindsInCfg -Content '' -Binds $nextBinds)
            $stagedVoiceKeys=@($nextBinds.Keys|Where-Object{[string]$nextBinds[$_] -ceq '+voicerecord'}|Sort-Object)
            if($stagedVoiceKeys.Count -gt 1){throw 'Only one push-to-talk key can be staged for a profile.'}
            $effectiveVoice=[ordered]@{}
            if($stagedVoiceKeys.Count -eq 1){
                $chosenVoice=[string]$stagedVoiceKeys[0]
                foreach($key in @($baseBinds.Keys)+@($nextBinds.Keys)){
                    if([string]$key -cne $chosenVoice -and ($baseBinds.ContainsKey($key) -and [string]$baseBinds[$key] -ceq '+voicerecord' -or $nextBinds.Contains($key) -and [string]$nextBinds[$key] -ceq '+voicerecord')){
                        if($baseBinds.ContainsKey($key)){$nextBinds[[string]$key]=$resetMarker}else{[void]$nextBinds.Remove([string]$key)}
                    }
                }
                $effectiveVoice[$chosenVoice]=$true
            }else{
                foreach($key in $baseBinds.Keys){if([string]$baseBinds[$key] -ceq '+voicerecord'){$effectiveVoice[$key]=$true}}
                foreach($key in $nextBinds.Keys){if([string]$nextBinds[$key] -ceq $resetMarker){[void]$effectiveVoice.Remove([string]$key)}elseif([string]$nextBinds[$key] -ceq '+voicerecord'){$effectiveVoice[[string]$key]=$true}else{[void]$effectiveVoice.Remove([string]$key)}}
                if($effectiveVoice.Count -gt 1){throw 'Only one push-to-talk key can be active in a profile.'}
            }
            $baseVoice=@($baseBinds.Keys|Where-Object{[string]$baseBinds[$_] -ceq '+voicerecord'}|Sort-Object)
            $newVoice=@($effectiveVoice.Keys|Sort-Object)
            $allowedVoiceKeys=@('V','MOUSE4','MOUSE5','CAPSLOCK','ALT','K','SPACE','SHIFT','CTRL','TAB','A','B','C','D','E','F','G','H','I','J','L','M','N','O','P','Q','R','S','T','U','W','X','Y','Z','0','1','2','3','4','5','6','7','8','9','F1','F2','F3','F4','F5','F6','F7','F8','F9','F10','F11','F12','MOUSE1','MOUSE2','MOUSE3')
            if($newVoice.Count -and $newVoice[0] -notin $allowedVoiceKeys){throw ('Push-to-talk key '+$newVoice[0]+' is not supported by the profile editor.')}
            $voiceChanged=(($baseVoice -join ',') -cne ($newVoice -join ','))
            $changeNotes=New-Object 'System.Collections.Generic.List[string]'
            foreach($row in $bindGrid.Rows){$key=[string]$row.Tag.Key;$action=([string]$row.Cells['Edit action (blank = default)'].Value).Trim();$before=if($initialEffectiveBinds.Contains($key)){[string]$initialEffectiveBinds[$key]}elseif($baselineBinds.ContainsKey($key)){[string]$baselineBinds[$key]}else{'CS2 default'}
                if($action -and $action -cne $before){$changeNotes.Add($key+': '+$before+' → '+$action)}
            }
            if($newVoice.Count){$otherVoiceKeys=@($initialEffectiveBinds.Keys|Where-Object{$_ -cne $newVoice[0] -and [string]$initialEffectiveBinds[$_] -ceq '+voicerecord'}|Sort-Object);if($otherVoiceKeys.Count){$changeNotes.Add('Push-to-talk will move to '+$newVoice[0]+'; existing '+($otherVoiceKeys -join ', ')+' binding(s) will be removed.')}}
            if($changeNotes.Count){$answer=[System.Windows.Forms.MessageBox]::Show(("Review bind changes:`r`n`r`n"+($changeNotes -join "`r`n")+"`r`n`r`nStage these changes for the profile?"),'Review Extras binds','YesNo','Warning');if($answer -ne [System.Windows.Forms.DialogResult]::Yes){return}}
            $state.Result=[pscustomobject]@{Convars=$nextConvars;Binds=$nextBinds;VoiceKey=$(if($newVoice.Count){[string]$newVoice[0]}else{''});VoiceKeyChanged=$voiceChanged}
            $form.DialogResult=[System.Windows.Forms.DialogResult]::OK;$form.Close()
        }catch{[void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Extras validation','OK','Warning')}
    }.GetNewClosure())
    $form.AcceptButton=$stage;$form.CancelButton=$cancel
    try{if($form.ShowDialog($OwnerWindow) -ne [System.Windows.Forms.DialogResult]::OK){return $null};return $state.Result}finally{$form.Dispose()}
}
function Get-CafeCS2CaptureReviewRows {
    param([string[]]$Groups,$GraphicsCapture,$ConvarCapture,$BindCapture,[string]$ProfileCfg,$BasePreset,[string]$BaseCfg='')
    $rows=New-Object 'System.Collections.Generic.List[object]'
    if($Groups -contains 'Graphics' -and $GraphicsCapture){
        foreach($field in @($GraphicsCapture.CapturedFields)){
            $before=[string]$BasePreset.Settings[$field];$after=[string]$GraphicsCapture.Preset.Settings[$field]
            $rows.Add([pscustomobject]@{Group='Graphics';Name=(Get-CafeCS2CaptureDisplayName $field);Command=$field;Before=(Format-CafeCS2CaptureValue $field $before);After=(Format-CafeCS2CaptureValue $field $after);Status=$(if($before -ceq $after){'No change'}else{'Change'});Kind='Graphics';Key='';Value=$after;Import=($before -cne $after)})
        }
        foreach($field in @($GraphicsCapture.MissingFields)){
            $rows.Add([pscustomobject]@{Group='Graphics';Name=(Get-CafeCS2CaptureDisplayName $field);Command=$field;Before=(Format-CafeCS2CaptureValue $field ([string]$BasePreset.Settings[$field]));After='Not saved; keep current';Status='Missing';Kind='Missing';Key='';Value='';Import=$false})
        }
    }
    if($ConvarCapture){
        foreach($name in @($ConvarCapture.Values.Keys|Sort-Object)){
            $current=Get-CafeCS2CfgConvarValue -Content $ProfileCfg -Name $name
            $before=if($null -eq $current){'Not set in profile CFG'}else{Format-CafeCS2CaptureValue $name $current}
            $after=Format-CafeCS2CaptureValue $name ([string]$ConvarCapture.Values[$name])
            $rows.Add([pscustomobject]@{Group=(Get-CafeCS2ConvarGroup $name);Name=(Get-CafeCS2CaptureDisplayName $name);Command=$name;Before=$before;After=$after;Status=$(if($null -ne $current -and $current -ceq [string]$ConvarCapture.Values[$name]){'No change'}else{'Change'});Kind='Convar';Key='';Value=[string]$ConvarCapture.Values[$name];Import=($null -eq $current -or $current -cne [string]$ConvarCapture.Values[$name])})
        }
    }
    if($BindCapture){
        $profileBindMap=Get-CafeCS2CfgBindMap -Content $ProfileCfg
        $baselineBindMap=Get-CafeCS2CfgBindMap -Content $BaseCfg
        $capturedActionKeys=@{}
        foreach($key in @($BindCapture.Values.Keys|Sort-Object)){
            $current=if($profileBindMap.ContainsKey($key)){[string]$profileBindMap[$key]}else{$null}
            $captured=[string]$BindCapture.Values[$key]
            $baseline=if($baselineBindMap.ContainsKey($key)){[string]$baselineBindMap[$key]}else{$null}
            $previous=if($null -ne $current){$current}else{$baseline}
            $group=if($captured){Get-CafeCS2BindGroup -Key $key -Command $captured}elseif($null -ne $previous){Get-CafeCS2BindGroup -Key $key -Command $previous}else{''}
            if(-not $group -or $group -notin $Groups){continue}
            $before=if($null -ne $current -and $current){$current}elseif($null -ne $current){'Unbound'}elseif($null -ne $baseline -and $baseline){$baseline+' (launcher baseline)'}elseif($null -ne $baseline){'Unbound (launcher baseline)'}else{'No profile bind'}
            $after=if($captured){$captured}else{'Unbound'}
            $status=if($null -eq $previous){'New key'}elseif($previous -ceq $captured){'No change'}else{'Will replace'}
            $willRemoveVoiceConflict=$false
            if($captured -ceq '+voicerecord'){
                $otherVoiceKeys=@($profileBindMap.Keys|Where-Object{$_ -cne $key -and [string]$profileBindMap[$_] -ceq '+voicerecord'}|Sort-Object)
                if($otherVoiceKeys.Count){
                    $before+='; also bound on '+($otherVoiceKeys -join ', ')+' (will be removed)'
                    $status='Will replace '+($otherVoiceKeys -join ', ')
                    $willRemoveVoiceConflict=$true
                }
            }
            $rows.Add([pscustomobject]@{Group=$group;Name=$key;Command='bind '+$key;Before=$before;After=$after;Status=$status;Kind='Bind';Key=$key;Value=$captured;Import=($null -eq $previous -or $previous -cne $captured -or $willRemoveVoiceConflict)})
            if($captured){if(-not $capturedActionKeys.ContainsKey($captured)){$capturedActionKeys[$captured]=[System.Collections.Generic.List[string]]::new()};$capturedActionKeys[$captured].Add([string]$key)}
        }
        $candidateKeys=@($baselineBindMap.Keys)+@($profileBindMap.Keys);$candidateKeys=@($candidateKeys|Sort-Object -Unique)
        foreach($key in $candidateKeys){
            if($BindCapture.Values.Contains($key)){continue}
            $action=if($profileBindMap.ContainsKey($key)){[string]$profileBindMap[$key]}elseif($baselineBindMap.ContainsKey($key)){[string]$baselineBindMap[$key]}else{''}
            if(-not $action -or $action -ceq '+voicerecord' -or -not $capturedActionKeys.ContainsKey($action)){continue}
            $group=Get-CafeCS2BindGroup -Key $key -Command $action
            if(-not $group -or $group -notin $Groups){continue}
            $before=if($profileBindMap.ContainsKey($key)){$action}else{$action+' (launcher baseline)'}
            $rows.Add([pscustomobject]@{Group=$group;Name=$key;Command='unbind '+$key;Before=$before;After='Unbound if selected (not listed in CS2 file)';Status='Possible leftover';Kind='Bind';Key=$key;Value='';Import=$false})
        }
    }
    return ,$rows.ToArray()
}
function Show-CafeCS2CaptureOptionsDialog {
    param($OwnerWindow)
    $form=New-Object System.Windows.Forms.Form
    $form.Text='Choose CS2 settings to capture';$form.ClientSize=New-Object System.Drawing.Size(440,425)
    $form.StartPosition='CenterParent';$form.FormBorderStyle='FixedDialog';$form.MaximizeBox=$false;$form.MinimizeBox=$false
    $form.BackColor=$PANEL;$form.ForeColor=$WHITE;$form.Font=New-Object System.Drawing.Font('Segoe UI',10)
    $label=New-Object System.Windows.Forms.Label;$label.Text='Choose the groups to read from CS2 saved files. You will review each change before it is staged.'
    $label.Location=New-Object System.Drawing.Point(18,16);$label.Size=New-Object System.Drawing.Size(405,45);$form.Controls.Add($label)
    $groups=@('Graphics','Sensitivity','Crosshair','Viewmodel','HUD and Radar','Audio','Movement','Jump','Crouch','Walk','Use','Voice','Reload','Inspect','Scoreboard','Attack','Secondary attack','Drop','Weapon slots','Grenade keys','Scroll wheel')
    $list=New-Object System.Windows.Forms.CheckedListBox;$list.Location=New-Object System.Drawing.Point(20,68);$list.Size=New-Object System.Drawing.Size(395,270)
    $list.BackColor=$CARD;$list.ForeColor=$WHITE;$list.BorderStyle='FixedSingle';$list.CheckOnClick=$true
    foreach($group in $groups){[void]$list.Items.Add($group,$true)}
    $form.Controls.Add($list)
    $ok=New-Object System.Windows.Forms.Button;$ok.Text='Continue';$ok.Location=New-Object System.Drawing.Point(190,355);$ok.Size=New-Object System.Drawing.Size(105,38);$ok.DialogResult=[System.Windows.Forms.DialogResult]::OK;$form.Controls.Add($ok)
    $cancel=New-Object System.Windows.Forms.Button;$cancel.Text='Cancel';$cancel.Location=New-Object System.Drawing.Point(305,355);$cancel.Size=New-Object System.Drawing.Size(105,38);$cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel;$form.Controls.Add($cancel)
    $form.AcceptButton=$ok;$form.CancelButton=$cancel
    try{if($form.ShowDialog($OwnerWindow) -ne [System.Windows.Forms.DialogResult]::OK){return $null};return ,@($list.CheckedItems|ForEach-Object{[string]$_})}finally{$form.Dispose()}
}
function Show-CafeCS2CaptureReviewDialog {
    param([object[]]$Rows,$OwnerWindow)
    if(-not $Rows.Count){throw 'No supported saved settings were found in the selected groups.'}
    $form=New-Object System.Windows.Forms.Form
    $form.Text='Review captured CS2 settings';$form.ClientSize=New-Object System.Drawing.Size(980,560);$form.MinimumSize=New-Object System.Drawing.Size(800,430)
    $form.StartPosition='CenterParent';$form.BackColor=$PANEL;$form.ForeColor=$WHITE;$form.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $grid=New-Object System.Windows.Forms.DataGridView;$grid.Location=New-Object System.Drawing.Point(12,12);$grid.Size=New-Object System.Drawing.Size(956,470)
    $grid.Anchor='Top,Bottom,Left,Right';$grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false;$grid.AllowUserToResizeRows=$false
    $grid.RowHeadersVisible=$false;$grid.MultiSelect=$false;$grid.SelectionMode='FullRowSelect';$grid.AutoSizeRowsMode='AllCells';$grid.BackgroundColor=$CARD;$grid.ForeColor=$BLACK
    $grid.Columns.Add((New-Object System.Windows.Forms.DataGridViewCheckBoxColumn -Property @{Name='Import';HeaderText='Import';Width=55}))|Out-Null
    foreach($spec in @(@('Group',105),@('Setting / key',190),@('Current profile',220),@('Saved in CS2',220),@('Review',115))){$col=New-Object System.Windows.Forms.DataGridViewTextBoxColumn;$col.Name=$spec[0];$col.HeaderText=$spec[0];$col.Width=[int]$spec[1];$col.ReadOnly=$true;[void]$grid.Columns.Add($col)}
    foreach($item in $Rows){$rowIndex=$grid.Rows.Add([bool]$item.Import,[string]$item.Group,([string]$item.Name+' ('+[string]$item.Command+')'),[string]$item.Before,[string]$item.After,[string]$item.Status);$grid.Rows[$rowIndex].Tag=$item}
    $form.Controls.Add($grid)
    $hint=New-Object System.Windows.Forms.Label;$hint.Text='Uncheck changes you do not want. Possible leftover rows are optional old-key cleanup; missing saved binds are never cleared automatically.';$hint.Location=New-Object System.Drawing.Point(16,490);$hint.Size=New-Object System.Drawing.Size(700,24);$hint.Anchor='Bottom,Left';$form.Controls.Add($hint)
    $import=New-Object System.Windows.Forms.Button;$import.Text='Import selected';$import.Location=New-Object System.Drawing.Point(730,510);$import.Size=New-Object System.Drawing.Size(112,34);$import.Anchor='Bottom,Right';$import.BackColor=$BLUE;$import.ForeColor=$WHITE;$form.Controls.Add($import)
    $cancel=New-Object System.Windows.Forms.Button;$cancel.Text='Cancel';$cancel.Location=New-Object System.Drawing.Point(852,510);$cancel.Size=New-Object System.Drawing.Size(112,34);$cancel.Anchor='Bottom,Right';$cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel;$form.Controls.Add($cancel)
    $state=[pscustomobject]@{Rows=$null}
    $import.Add_Click({$grid.EndEdit();$selected=New-Object 'System.Collections.Generic.List[object]';foreach($row in $grid.Rows){if([bool]$row.Cells['Import'].Value){$selected.Add($row.Tag)}};if($selected.Count -eq 0){[void][System.Windows.Forms.MessageBox]::Show('Select at least one change to import.','Capture CS2','OK','Information');return};$state.Rows=$selected.ToArray();$form.DialogResult=[System.Windows.Forms.DialogResult]::OK;$form.Close()}.GetNewClosure())
    $form.CancelButton=$cancel
    try{if($form.ShowDialog($OwnerWindow) -ne [System.Windows.Forms.DialogResult]::OK){return $null};return ,$state.Rows}finally{$form.Dispose()}
}
function Invoke-CafeCS2CaptureReview {
    param([string]$ProfileName,$BasePreset,[string[]]$Groups,$OwnerWindow)
    $videoCapture=$null;$convarCapture=$null;$bindCapture=$null;$profileCfg=''
    if($Groups -contains 'Graphics'){$videoCapture=Get-CafeCS2GraphicsCapture -ProfileName $ProfileName -BasePreset $BasePreset}
    else{if(@(Get-Process -Name 'cs2' -ErrorAction SilentlyContinue).Count){throw 'Close CS2 after saving its settings, then capture again.'};$source=Get-CafeActiveSteamVideoFile}
    if($videoCapture){$source=[pscustomobject]@{Path=$videoCapture.Path;AccountID=$videoCapture.AccountID}}
    $convarGroups=@($Groups|Where-Object{$_ -in @('Sensitivity','Crosshair','Viewmodel','HUD and Radar','Audio')})
    if($convarGroups.Count){$convarCapture=Get-CafeCS2UserConvarsCapture -Source $source -Groups $convarGroups}
    $bindGroups=@($Groups|Where-Object{$_ -in @('Movement','Jump','Crouch','Walk','Use','Voice','Reload','Inspect','Scoreboard','Attack','Secondary attack','Drop','Weapon slots','Grenade keys','Scroll wheel','Viewmodel')})
    if($bindGroups.Count){$bindCapture=Get-CafeCS2UserKeysCapture -Source $source -Groups $bindGroups}
    $baselineCfg=if($bindCapture){Get-CS2ProfileBaselineCfgText}else{''}
    $needsCfg=($convarCapture -and $convarCapture.Values.Count) -or ($bindCapture -and $bindCapture.Values.Count)
    if($needsCfg){
        $cfgName=[string]$script:GamingProfiles[$ProfileName].ConfigFile
        $snapshot=Get-CafeCloudSnapshot -ProfileName $ProfileName
        $profileCfg=[string]$snapshot.Cfg
    }
    $rows=Get-CafeCS2CaptureReviewRows -Groups $Groups -GraphicsCapture $videoCapture -ConvarCapture $convarCapture -BindCapture $bindCapture -ProfileCfg $profileCfg -BasePreset $BasePreset -BaseCfg $baselineCfg
    $selected=Show-CafeCS2CaptureReviewDialog -Rows $rows -OwnerWindow $OwnerWindow
    if($null -eq $selected){return $null}
    $graphicsRows=@($selected|Where-Object{$_.Kind -eq 'Graphics'})
    $convarRows=@($selected|Where-Object{$_.Kind -eq 'Convar'})
    $bindRows=@($selected|Where-Object{$_.Kind -eq 'Bind'})
    $preset=$BasePreset
    if($graphicsRows.Count){
        $settings=[ordered]@{};foreach($field in $BasePreset.Settings.Keys){$settings[$field]=[int]$BasePreset.Settings[$field]}
        foreach($row in $graphicsRows){if([string]$row.Command -ceq 'RefreshHz' -or $row.Command -in $settings.Keys){$settings[[string]$row.Command]=[int]$row.Value}}
        $refreshPolicy=if($graphicsRows.Command -contains 'RefreshHz'){'Exact'}else{[string]$BasePreset.RefreshPolicy}
        $preset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset ([pscustomobject]@{SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset';RefreshPolicy=$refreshPolicy;ScalingMode=[int]$BasePreset.ScalingMode;Settings=$settings})
    }
    if($convarRows.Count){
        $staged=@{};if($script:CapturedCS2Convars.ContainsKey($ProfileName)){foreach($key in $script:CapturedCS2Convars[$ProfileName].Keys){$staged[$key]=$script:CapturedCS2Convars[$ProfileName][$key]}}
        foreach($row in $convarRows){$staged[[string]$row.Command]=[string]$row.Value}
        $script:CapturedCS2Convars[$ProfileName]=$staged
        $sensitivity=$staged['sensitivity'];if($sensitivity){$script:PendingCfgSensitivity[$ProfileName]=ConvertTo-CafeCS2Sensitivity -Value ([string]$sensitivity)}
    }
    $voiceRow=$bindRows|Where-Object{$_.Value -ceq '+voicerecord'}|Select-Object -First 1
    $voiceKey=$null;$voiceKeyChanged=$false
    if($voiceRow){$voiceKey=[string]$voiceRow.Key;$voiceKeyChanged=$true;if($voiceKey -notmatch '^(?:[A-Z]|[0-9]|F(?:[1-9]|1[0-2])|MOUSE[1-5]|CAPSLOCK|ALT|SHIFT|CTRL|SPACE|TAB)$'){$voiceKey=''}}
    else{
        $currentVoiceKey=[string]$script:GamingProfiles[$ProfileName].VoicePushToTalkKey
        if($currentVoiceKey -and @($bindRows|Where-Object{$_.Key -ceq $currentVoiceKey}).Count){$voiceKey='';$voiceKeyChanged=$true}
    }
    if($bindRows.Count){
        $stagedBinds=[ordered]@{};if($script:CapturedCS2Binds.ContainsKey($ProfileName)){foreach($key in $script:CapturedCS2Binds[$ProfileName].Keys){$stagedBinds[$key]=$script:CapturedCS2Binds[$ProfileName][$key]}}
        if($voiceRow){foreach($key in @($stagedBinds.Keys)){if([string]$key -cne [string]$voiceRow.Key -and [string]$stagedBinds[$key] -ceq '+voicerecord'){[void]$stagedBinds.Remove($key)}}}
        foreach($row in $bindRows){$stagedBinds[[string]$row.Key]=[string]$row.Value}
        $script:CapturedCS2Binds[$ProfileName]=$stagedBinds
    }
    return [pscustomobject]@{Preset=$preset;Imported=$selected;AccountID=[string]$source.AccountID;Convars=$convarRows.Count;Binds=$bindRows.Count;Graphics=$graphicsRows.Count;VoiceKey=$voiceKey;VoiceKeyChanged=$voiceKeyChanged;Sensitivity=($convarRows|Where-Object{$_.Command -eq 'sensitivity'}|Select-Object -First 1)}
}
function Set-CafeCapturedConvarsInCfg {
    param([string]$Content,$Values)
    $text=$Content
    $newline=if($text.Contains(([string][char]13+[string][char]10))){[string][char]13+[string][char]10}else{[string][char]10}
    $legacyToModern=@{
        cl_crosshairgap='cl_crosshair_gap'
        cl_crosshairsize='cl_crosshair_length'
        cl_crosshairthickness='cl_crosshair_thickness'
    }
    $retiredWhenCaptured=@{
        cl_crosshaircolor=@('cl_crosshaircolor_r','cl_crosshaircolor_g','cl_crosshaircolor_b')
        cl_crosshairalpha=@('cl_crosshaircolor_a')
        cl_crosshairusealpha=@('cl_crosshaircolor_a')
        cl_crosshairgap_useweaponvalue=@('cl_crosshair_gap')
        cl_crosshair_outlinethickness=@('cl_crosshair_drawoutline')
    }
    $modernToLegacy=@{}
    foreach($legacyName in $legacyToModern.Keys){$modernToLegacy[$legacyToModern[$legacyName]]=$legacyName}
    foreach($name in @($Values.Keys|Sort-Object)){
        if(-not (Get-CafeCS2ConvarGroup -Name $name)){continue}
        $value=[string]$Values[$name]
        if($legacyToModern.ContainsKey($name) -and $Values.Contains($legacyToModern[$name])){
            $modernValue=[string]$Values[$legacyToModern[$name]]
            if($modernValue -cne $script:CafeCS2ResetToDefaultMarker -or $value -cne $script:CafeCS2ResetToDefaultMarker){continue}
        }
        if($value -ceq $script:CafeCS2ResetToDefaultMarker){
            $resetRx='(?im)^[ \t]*'+[regex]::Escape($name)+'[ \t]+(?:"[^"\r\n]*"|[^\s\r\n/;]+)[ \t]*(?://[^\r\n]*)?(?:\r\n|\n|$)'
            $resetMatches=[regex]::Matches($text,$resetRx)
            if($resetMatches.Count -gt 1){throw ('Duplicate active '+$name+' in destination CFG.')}
            if($resetMatches.Count -eq 1){$resetMatch=$resetMatches[0];$text=$text.Remove($resetMatch.Index,$resetMatch.Length)}
            continue
        }
        if($value -notmatch '^(true|false|-?[0-9]+(\.[0-9]+)?)$'){throw ('Invalid CFG value for '+$name)}
        if($value -match '^-?[0-9]+(?:\.[0-9]+)?$'){$number=0.0;if(-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number) -or [double]::IsNaN($number) -or [double]::IsInfinity($number) -or [Math]::Abs($number) -gt 100000){throw ('Out-of-range CFG value for '+$name)}}
        $rx='(?im)^[ \t]*'+[regex]::Escape($name)+'[ \t]+(?:"[^"\r\n]*"|[^\s\r\n/;]+)[ \t]*(?://[^\r\n]*)?[ \t]*(?=\r?$)'
        $matches=[regex]::Matches($text,$rx)
        if($matches.Count -gt 1){throw ('Duplicate active '+$name+' in destination CFG.')}
        $line=$name+' "'+$value+'"'
        if($matches.Count){
            $m=$matches[0]
            $text=$text.Substring(0,$m.Index)+$line+$text.Substring($m.Index+$m.Length)
        }else{
            if($text.Length -and -not $text.EndsWith([string][char]10)){$text+=$newline}
            $text+=$line+$newline
        }
        if($modernToLegacy.ContainsKey($name)){
            $legacyName=[string]$modernToLegacy[$name]
            $legacyRx='(?im)^[ \t]*'+[regex]::Escape($legacyName)+'[ \t]+(?:"[^"\r\n]*"|[^\s\r\n/;]+)[ \t]*(?://[^\r\n]*)?[ \t]*(?:\r\n|\n|$)'
            $legacyMatches=[regex]::Matches($text,$legacyRx)
            if($legacyMatches.Count -gt 1){throw ('Duplicate legacy '+$legacyName+' commands in destination CFG.')}
            if($legacyMatches.Count -eq 1){
                $legacyMatch=$legacyMatches[0]
                $text=$text.Remove($legacyMatch.Index,$legacyMatch.Length)
            }
        }
    }
    foreach($retiredName in $retiredWhenCaptured.Keys){
        $replacementNames=[string[]]$retiredWhenCaptured[$retiredName]
        $replacementCaptured=$true
        foreach($replacementName in $replacementNames){if(-not $Values.Contains($replacementName)){$replacementCaptured=$false;break}}
        if(-not $replacementCaptured){continue}
        $retiredRx='(?im)^[ \t]*'+[regex]::Escape($retiredName)+'[ \t]+(?:"[^"\r\n]*"|[^\s\r\n/;]+)[ \t]*(?://[^\r\n]*)?[ \t]*(?:\r\n|\n|$)'
        $text=[regex]::Replace($text,$retiredRx,'')
    }
    return $text
}
function Get-ProfileGraphicsPreset {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$Canonical,[switch]$RequireVerifiedCloud,[switch]$LocalOnly,$CloudSnapshot)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw ('Unknown graphics profile: '+$ProfileName)}
    if($RequireVerifiedCloud -and $script:PendingSync[$ProfileName]){
        throw ('This profile has unsynced local edits. Resolve them before refreshing its cloud graphics preset.')
    }
    if(-not $Canonical -and $script:PendingSync[$ProfileName] -and $script:GraphicsPresets.Contains($ProfileName)){
        return $script:GraphicsPresets[$ProfileName]
    }
    $cache=Join-Path $env:LOCALAPPDATA ("CafeLauncher\graphics-cache\"+$ProfileName+'.json')
    $local=Join-Path (Split-Path -Parent $env:CAFE_SCRIPT) ("graphics\"+$ProfileName+'.json')
    if($CloudSnapshot){
        $preset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $CloudSnapshot.Graphics
        if(-not $Canonical){
            $script:GraphicsPresets[$ProfileName]=$preset
            $script:GamingProfiles[$ProfileName].ScalingMode=[int]$preset.ScalingMode
        }
        try{$dir=Split-Path -Parent $cache;if(-not(Test-Path -LiteralPath $dir)){[void](New-Item -ItemType Directory -Path $dir -Force)};[IO.File]::WriteAllText($cache,($preset|ConvertTo-Json -Depth 6),(New-Object Text.UTF8Encoding($false)))}catch{Write-Log ('Graphics preset cache warning: '+$_.Exception.Message) 'WARN'}
        return $preset
    }
    if(-not $LocalOnly){
        try{
            $snapshot=Get-CafeCloudSnapshot -ProfileName $ProfileName
            $preset=$snapshot.Graphics
            if(-not $Canonical){
                $script:GraphicsPresets[$ProfileName]=$preset
                $script:GamingProfiles[$ProfileName].ScalingMode=[int]$preset.ScalingMode
            }
            try{$dir=Split-Path -Parent $cache;if(-not(Test-Path -LiteralPath $dir)){[void](New-Item -ItemType Directory -Path $dir -Force)};[IO.File]::WriteAllText($cache,($preset|ConvertTo-Json -Depth 6),(New-Object Text.UTF8Encoding($false)))}catch{Write-Log ('Graphics preset cache warning: '+$_.Exception.Message) 'WARN'}
            return $preset
        }catch{
            Write-Log ('Graphics preset download unavailable: '+$_.Exception.Message) 'WARN'
            if($RequireVerifiedCloud){throw ('Could not verify the latest backend or mirrored graphics preset for '+$ProfileName+': '+$_.Exception.Message)}
        }
    }
    foreach($file in @($cache,$local)){
        if(-not(Test-Path -LiteralPath $file -PathType Leaf)){continue}
        try{
            $raw=Get-Content -LiteralPath $file -Raw -ErrorAction Stop|ConvertFrom-Json -ErrorAction Stop
            $preset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $raw
            if(-not $Canonical){
                $script:GraphicsPresets[$ProfileName]=$preset
                $script:GamingProfiles[$ProfileName].ScalingMode=[int]$preset.ScalingMode
            }
            return $preset
        }catch{Write-Log ('Invalid graphics preset '+$file+': '+$_.Exception.Message) 'WARN'}
    }
    if(-not $Canonical -and $script:GraphicsPresets.Contains($ProfileName)){return $script:GraphicsPresets[$ProfileName]}
    throw ('No graphics preset for '+$ProfileName+'. Connect once to download it, then local editing works offline.')
}

function ConvertTo-CafeGraphicsHistoryEntry {
    param($Commit)
    if($null -eq $Commit -or [string]$Commit.sha -notmatch '^[0-9a-fA-F]{40}$'){return $null}
    $dateText=[string]$Commit.commit.author.date
    if(-not $dateText){$dateText=[string]$Commit.commit.committer.date}
    $date=[DateTimeOffset]::MinValue
    if(-not [DateTimeOffset]::TryParse($dateText,[ref]$date)){return $null}
    $message=([string]$Commit.commit.message -split "`r?`n",2)[0].Trim()
    if(-not $message){$message='GitHub graphics update'}
    if($message.Length -gt 120){$message=$message.Substring(0,117)+'...'}
    return [pscustomobject]@{Sha=([string]$Commit.sha).ToLowerInvariant();DateUtc=$date.ToUniversalTime().ToString('o');Message=$message}
}
function Get-CafeMirrorGraphicsHistoryJson {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown graphics profile.'}
    $base=[string]$script:MirrorRawBase
    $manifest=ConvertFrom-CafeCloudJson -Bytes (Get-CafeHttpBytes -Uri ($base+'/mirror-manifest.json?fresh='+[Guid]::NewGuid().ToString('N'))).Bytes
    if([int]$manifest.schemaVersion -ne 1 -or [string]$manifest.repository -cne 'fabjoncela/cafelauncher-backend-mirror' -or
       [string]$manifest.branch -cne 'main' -or [int]$manifest.generation -lt 1){throw 'Mirror history manifest is invalid.'}
    $entryProperty=$manifest.profiles.PSObject.Properties[$ProfileName]
    if(-not $entryProperty){throw 'Graphics history is absent from the mirror manifest.'}
    $entry=$entryProperty.Value
    $path='history/graphics/'+$ProfileName+'.json'
    $expectedHash=[string]$entry.sha256.graphicsHistory
    if([string]$entry.files.graphicsHistory -cne $path -or $expectedHash -notmatch '^[a-fA-F0-9]{64}$'){
        throw 'Mirror graphics history path or hash is invalid.'
    }
    $bytes=(Get-CafeHttpBytes -Uri ($base+'/'+$path+'?fresh='+[Guid]::NewGuid().ToString('N')) -MaxBytes 2097152).Bytes
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($actual -cne $expectedHash.ToLowerInvariant()){throw 'Mirror graphics history hash mismatch.'}
    $json=(New-Object Text.UTF8Encoding($false,$true)).GetString($bytes)
    $parsed=ConvertFrom-Json -InputObject $json -ErrorAction Stop
    $graphicsRevision=0
    if(-not [int]::TryParse([string]$entry.graphicsRevision,[ref]$graphicsRevision) -or
       $graphicsRevision -lt 1 -or $graphicsRevision -gt [int]$entry.revision -or
       @($parsed.revisions).Count -lt 1 -or [int]$parsed.revisions[0].revision -ne $graphicsRevision){
        throw 'Mirror graphics history revision is inconsistent with the manifest.'
    }
    return $json
}
function ConvertFrom-CafeBackendGraphicsHistory {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)][string]$ResponseJson)
    if([string]::IsNullOrWhiteSpace($ResponseJson)){throw 'Graphics history response is empty.'}
    $response=ConvertFrom-Json -InputObject $ResponseJson -ErrorAction Stop
    if([string]$response.profile -cne $ProfileName){throw 'Graphics history profile mismatch.'}
    $revisions=@($response.revisions)
    if($revisions.Count -lt 1 -or $revisions.Count -gt 50){throw 'Graphics history revision list is invalid.'}
    $versions=New-Object 'System.Collections.Generic.List[object]'
    $previous=[int]::MaxValue
    for($index=0;$index -lt $revisions.Count;$index++){
        $item=$revisions[$index]
        $revision=0
        if(-not [int]::TryParse([string]$item.revision,[ref]$revision) -or $revision -lt 1 -or $revision -ge $previous){
            throw 'Graphics history revisions are invalid or out of order.'
        }
        $previous=$revision
        $date=[DateTimeOffset]::MinValue
        if(-not [DateTimeOffset]::TryParse([string]$item.createdUtc,[ref]$date)){throw 'Graphics history date is invalid.'}
        $preset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $item.graphics
        if($index -gt 0 -and $versions.Count -lt 3){
            $versions.Add([pscustomobject]@{Revision=$revision;DateUtc=$date.ToUniversalTime().ToString('o');Message=('Backend revision '+$revision);Graphics=$preset})
        }
    }
    return @($versions.ToArray())
}
function ConvertFrom-CafeBackendProfileHistory {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)][string]$ResponseJson)
    if(-not $script:GamingProfiles.Contains($ProfileName) -or [string]::IsNullOrWhiteSpace($ResponseJson)){
        throw 'Profile history response or profile name is invalid.'
    }
    $response=ConvertFrom-Json -InputObject $ResponseJson -ErrorAction Stop
    if([string]$response.profile -cne $ProfileName){throw 'Profile history profile mismatch.'}
    $revisions=@($response.revisions)
    if($revisions.Count -gt 50){throw 'Profile history contains too many revisions.'}
    $versions=New-Object 'System.Collections.Generic.List[object]'
    $previous=[int]::MaxValue
    for($index=0;$index -lt $revisions.Count;$index++){
        $item=$revisions[$index]
        $revision=0
        if(-not [int]::TryParse([string]$item.revision,[ref]$revision) -or $revision -lt 1 -or $revision -ge $previous){
            throw 'Profile history revisions are invalid or out of order.'
        }
        $previous=$revision
        $date=[DateTimeOffset]::MinValue
        if(-not [DateTimeOffset]::TryParse([string]$item.createdUtc,[ref]$date)){throw 'Profile history date is invalid.'}
        if($index -gt 0){
            $versions.Add([pscustomobject]@{Revision=$revision;DateUtc=$date.ToUniversalTime().ToString('o');Message=('Backend revision '+$revision)})
        }
    }
    return @($versions.ToArray())
}
function Get-CafeBackendProfileHistoryRevision {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)][int]$Revision)
    if(-not $script:GamingProfiles.Contains($ProfileName) -or $Revision -lt 1){throw 'Profile history revision is invalid.'}
    $uri=$script:BackendBaseUrl+'/v1/profiles/'+[Uri]::EscapeDataString($ProfileName)+'/history/'+$Revision
    $response=Get-CafeHttpBytes -Uri $uri -MaxBytes 4194304
    $payload=ConvertFrom-CafeCloudJson -Bytes $response.Bytes
    if([int]$payload.revision -ne $Revision){throw 'Backend returned a different profile history revision.'}
    $date=[DateTimeOffset]::MinValue
    if(-not [DateTimeOffset]::TryParse([string]$payload.createdUtc,[ref]$date)){throw 'Profile history date is invalid.'}
    $snapshot=Assert-CafeCloudSnapshot -ProfileName $ProfileName -Profile $payload.profile -Graphics $payload.graphics `
        -Cfg ([string]$payload.cfg) -Revision $Revision -Source 'Backend'
    $snapshot|Add-Member -NotePropertyName CreatedUtc -NotePropertyValue $date.ToUniversalTime().ToString('o')
    return $snapshot
}
function Get-CafeGraphicsHistoryPreset {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$Version)
    $revision=0
    if(-not [int]::TryParse([string]$Version.Revision,[ref]$revision) -or $revision -lt 1){throw 'Selected graphics history revision is invalid.'}
    return (ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $Version.Graphics)
}
function New-CafeGraphicsHistoryRequestUri {
    param(
        [Parameter(Mandatory=$true)][string]$Repo,
        [Parameter(Mandatory=$true)][string]$Branch,
        [Parameter(Mandatory=$true)][string]$ProfileName
    )
    if($Repo -notmatch '^[^/\s]+/[^/\s]+$'){throw 'GitHub graphics history requires a repository in owner/name form.'}
    if([string]::IsNullOrWhiteSpace($Branch)){throw 'GitHub graphics history requires a branch name.'}
    if($ProfileName -notmatch '^[A-Za-z0-9_-]+$'){throw 'GitHub graphics history received an invalid profile name.'}
    $encodedPath=[Uri]::EscapeDataString('graphics/'+$ProfileName+'.json')
    $encodedBranch=[Uri]::EscapeDataString($Branch)
    return ('https://api.github.com/repos/'+$Repo+'/commits?path='+$encodedPath+'&per_page=4&sha='+$encodedBranch)
}
function Clear-ProfileGraphicsHistoryCache {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw ('Unknown graphics profile: '+$ProfileName)}
    $cache=Join-Path $env:LOCALAPPDATA ('CafeLauncher\graphics-history\'+$ProfileName+'.json')
    try{
        if(Test-Path -LiteralPath $cache -PathType Leaf){Remove-Item -LiteralPath $cache -Force -ErrorAction Stop}
    }catch{Write-Log ('Could not invalidate graphics history cache for '+$ProfileName+': '+$_.Exception.Message) 'WARN'}
}
function Get-CachedProfileGraphicsHistory {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw ('Unknown graphics profile: '+$ProfileName)}
    $cache=Join-Path $env:LOCALAPPDATA ('CafeLauncher\graphics-history\'+$ProfileName+'.json')
    if(Test-Path -LiteralPath $cache -PathType Leaf){
        try{
            $cached=Get-Content -LiteralPath $cache -Raw -ErrorAction Stop|ConvertFrom-Json -ErrorAction Stop
            $cachedAt=[DateTimeOffset]::MinValue
            if([int]$cached.SchemaVersion -eq 1 -and $cached.Repo -ceq $script:GithubRepo -and
               $cached.Branch -ceq $script:GithubBranch -and $cached.ProfileName -ceq $ProfileName -and
               [DateTimeOffset]::TryParse([string]$cached.CachedAtUtc,[ref]$cachedAt)){
                $age=([DateTimeOffset]::UtcNow-$cachedAt.ToUniversalTime()).TotalHours
                if($age -ge 0 -and $age -lt 24){
                    $valid=New-Object 'System.Collections.Generic.List[object]'
                    foreach($entry in @($cached.Versions|Select-Object -First 3)){
                        $clean=ConvertTo-CafeGraphicsHistoryEntry -Commit ([pscustomobject]@{
                            sha=$entry.Sha;commit=[pscustomobject]@{message=$entry.Message;author=[pscustomobject]@{date=$entry.DateUtc}}
                        })
                        if($clean){$valid.Add($clean)}
                    }
                    return [pscustomobject]@{Found=$true;Versions=[object[]]$valid.ToArray()}
                }
            }
        }catch{Write-Log ('Ignoring invalid graphics history cache for '+$ProfileName+': '+$_.Exception.Message) 'WARN'}
    }
    return [pscustomobject]@{Found=$false;Versions=[object[]]@()}
}
function Get-ProfileGraphicsHistory {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$ForceRefresh,[string]$ResponseJson)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw ('Unknown graphics profile: '+$ProfileName)}
    if(-not $ForceRefresh){
        $cached=Get-CachedProfileGraphicsHistory -ProfileName $ProfileName
        if($cached.Found){return @($cached.Versions)}
    }
    if($PSBoundParameters.ContainsKey('ResponseJson')){
        if([string]::IsNullOrWhiteSpace($ResponseJson)){throw 'GitHub returned an empty graphics history response.'}
        $response=ConvertFrom-Json -InputObject $ResponseJson -ErrorAction Stop
    }else{
        $uri=New-CafeGraphicsHistoryRequestUri -Repo ([string]$script:GithubRepo) -Branch ([string]$script:GithubBranch) -ProfileName $ProfileName
        $headers=@{'User-Agent'='CafeLauncher-Graphics-History';'Accept'='application/vnd.github+json'}
        $response=Invoke-CafeGitHubRestMethod -Uri $uri -Method Get -Headers $headers -TimeoutSec 12
    }
    $cache=Join-Path $env:LOCALAPPDATA ('CafeLauncher\graphics-history\'+$ProfileName+'.json')
    $versions=New-Object 'System.Collections.Generic.List[object]'
    foreach($commit in @($response|Select-Object -Skip 1 -First 3)){
        $entry=ConvertTo-CafeGraphicsHistoryEntry -Commit $commit
        if($entry){$versions.Add($entry)}
    }
    $data=[pscustomobject]@{
        SchemaVersion=1;Repo=$script:GithubRepo;Branch=$script:GithubBranch;ProfileName=$ProfileName
        CachedAtUtc=[DateTimeOffset]::UtcNow.ToString('o');Versions=@($versions.ToArray())
    }
    try{
        $directory=Split-Path -Parent $cache
        if(-not(Test-Path -LiteralPath $directory)){[void](New-Item -ItemType Directory -Path $directory -Force)}
        [IO.File]::WriteAllText($cache,($data|ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding($false)))
    }catch{Write-Log ('Graphics history cache warning for '+$ProfileName+': '+$_.Exception.Message) 'WARN'}
    return @($versions.ToArray())
}
function Set-CafeGraphicsHistoryUi {
    param([Parameter(Mandatory=$true)][System.Collections.IDictionary]$Context,[object[]]$Versions=@(),[string]$ErrorMessage='',[switch]$NoHistory)
    $historyChoice=$Context['HistoryChoice'];$loadButton=$Context['LoadButton'];$restoreButton=$Context['RestoreButton'];$statusLabel=$Context['StatusLabel']
    if($historyChoice -isnot [System.Windows.Forms.ComboBox] -or
       $loadButton -isnot [System.Windows.Forms.Button] -or
       $restoreButton -isnot [System.Windows.Forms.Button] -or
       $statusLabel -isnot [System.Windows.Forms.Label]){
        throw 'Graphics history UI context does not contain the expected WinForms controls.'
    }
    if($ErrorMessage){
        $statusLabel.Text=('History load failed: '+$ErrorMessage)
        $statusLabel.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
        $available=@($historyChoice.Tag)
        $historyChoice.Enabled=($available.Count -gt 0)
        $restoreButton.Enabled=($available.Count -gt 0)
    }else{
        $historyChoice.Items.Clear()
        $historyChoice.Tag=[object[]]$Versions
        if($NoHistory -or $Versions.Count -eq 0){
            [void]$historyChoice.Items.Add('No earlier graphics versions found')
            $historyChoice.Enabled=$false
            $restoreButton.Enabled=$false
            $historyChoice.SelectedIndex=0
            if($NoHistory){$statusLabel.Text='No earlier graphics versions were found for this profile.'}
            else{$statusLabel.Text='No earlier synced graphics versions were found for this profile.'}
        }else{
            foreach($version in $Versions){
                $dateLabel=[string]$version.DateUtc
                try{$dateLabel=([DateTimeOffset]::Parse([string]$version.DateUtc)).ToLocalTime().ToString('yyyy-MM-dd HH:mm')}catch{}
                [void]$historyChoice.Items.Add(($dateLabel+' — '+[string]$version.Message))
            }
            $historyChoice.Enabled=$true
            $historyChoice.SelectedIndex=0
            $restoreButton.Enabled=$true
            $statusLabel.Text=('Loaded '+$Versions.Count+' earlier version(s). Select one and restore it into the editor.')
        }
        if($Context.Contains('HistoryState')){$Context['HistoryState'].Loaded=$true}
        $statusLabel.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
    }
    $loadButton.Text='Refresh history'
    $loadButton.Enabled=$true
}
function Set-CafeProfileHistoryUi {
    param([Parameter(Mandatory=$true)][System.Collections.IDictionary]$Context,[object[]]$Versions=@(),[string]$ErrorMessage='')
    $choice=$Context['HistoryChoice'];$load=$Context['LoadButton'];$restore=$Context['RestoreButton'];$status=$Context['StatusLabel']
    if($choice -isnot [System.Windows.Forms.ComboBox] -or $load -isnot [System.Windows.Forms.Button] -or
       $restore -isnot [System.Windows.Forms.Button] -or $status -isnot [System.Windows.Forms.Label]){
        throw 'Profile history UI context is invalid.'
    }
    if($ErrorMessage){
        $status.Text=('Profile/CFG history load failed: '+$ErrorMessage)
        $available=@($choice.Tag);$choice.Enabled=($available.Count -gt 0);$restore.Enabled=($available.Count -gt 0)
    }else{
        $choice.Items.Clear();$choice.Tag=[object[]]$Versions
        if($Versions.Count -eq 0){
            [void]$choice.Items.Add('No earlier profile/CFG saves found')
            $choice.Enabled=$false;$restore.Enabled=$false;$choice.SelectedIndex=0
            $status.Text='No earlier profile and CFG saves were found for this profile.'
        }else{
            foreach($version in $Versions){
                $dateLabel=[string]$version.DateUtc
                try{$dateLabel=([DateTimeOffset]::Parse([string]$version.DateUtc)).ToLocalTime().ToString('yyyy-MM-dd HH:mm')}catch{}
                [void]$choice.Items.Add(($dateLabel+' — '+[string]$version.Message))
            }
            $choice.Enabled=$true;$choice.SelectedIndex=0;$restore.Enabled=$true
            $status.Text=('Loaded '+$Versions.Count+' earlier profile/CFG save(s). Select one to stage it in the editor.')
        }
    }
    $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
    $load.Text='Refresh history';$load.Enabled=$true
}
function New-CafeGraphicsHistoryWorker {
    if(-not ('CafeGraphicsHistoryBackgroundWorker' -as [type])){
        Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Net;
using System.Text;

public sealed class CafeGraphicsHistoryBackgroundWorker : BackgroundWorker {
    public string WorkerName { get { return "GraphicsHistory"; } }
    public string ResultText { get; private set; }
    public string ErrorText { get; private set; }
    public string RequestUri { get; private set; }
    public int HttpStatusCode { get; private set; }
    public object RequestContext { get; set; }
    public string RateLimitRemaining { get; private set; }
    public string RateLimitLimit { get; private set; }
    public int WorkerThreadId { get; private set; }
    private readonly Func<string, string, string, long> timingStart;
    private readonly Action<long, string, int> timingComplete;
    private void CaptureRateLimit(HttpWebResponse response) {
        RateLimitRemaining = response.Headers["X-RateLimit-Remaining"];
        RateLimitLimit = response.Headers["X-RateLimit-Limit"];
    }
    public CafeGraphicsHistoryBackgroundWorker(Func<string, string, string, long> timingStart, Action<long, string, int> timingComplete) {
        this.timingStart = timingStart;
        this.timingComplete = timingComplete;
        DoWork += delegate(object sender, DoWorkEventArgs e) {
            WorkerThreadId = System.Threading.Thread.CurrentThread.ManagedThreadId;
            RequestUri = e.Argument as string;
            if (String.IsNullOrWhiteSpace(RequestUri)) throw new ArgumentException("Graphics history request URL is missing.");
            long timingId = timingStart("HTTP", "GitHub graphics history", RequestUri);
            int httpStatus = 0;
            try {
                var request = (HttpWebRequest)WebRequest.Create(RequestUri);
                request.Method = "GET";
                request.UserAgent = "CafeLauncher-Graphics-History";
                request.Accept = "application/vnd.github+json";
                request.Timeout = 12000;
                request.ReadWriteTimeout = 12000;
                request.Headers[HttpRequestHeader.CacheControl] = "no-cache";
                using (var response = (HttpWebResponse)request.GetResponse())
                using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8)) {
                    httpStatus = (int)response.StatusCode;
                    HttpStatusCode = httpStatus;
                    CaptureRateLimit(response);
                    ResultText = reader.ReadToEnd();
                }
                timingComplete(timingId, "Success", httpStatus);
            } catch (Exception error) {
                var webError = error as WebException;
                var response = webError == null ? null : webError.Response as HttpWebResponse;
                if (response != null) {
                    using (response) { httpStatus = (int)response.StatusCode; HttpStatusCode = httpStatus; CaptureRateLimit(response); }
                }
                timingComplete(timingId, "Failed", httpStatus);
                ErrorText = error.Message;
            }
        };
    }
}
'@
    }
    $timing=Get-CafeTimingDelegates
    return (New-Object CafeGraphicsHistoryBackgroundWorker($timing.Start,$timing.Complete))
}
function New-CafeProfileHistoryWorker {
    if(-not ('CafeProfileHistoryBackgroundWorker' -as [type])){
        Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Net;
using System.Text;
public sealed class CafeProfileHistoryBackgroundWorker : BackgroundWorker {
    public string ResultText { get; private set; }
    public string ErrorText { get; private set; }
    public string RequestUri { get; private set; }
    public int HttpStatusCode { get; private set; }
    public object RequestContext { get; set; }
    private readonly Func<string, string, string, long> timingStart;
    private readonly Action<long, string, int> timingComplete;
    public CafeProfileHistoryBackgroundWorker(Func<string, string, string, long> start, Action<long, string, int> complete) {
        timingStart=start; timingComplete=complete;
        DoWork += delegate(object sender, DoWorkEventArgs e) {
            RequestUri=e.Argument as string;
            if(String.IsNullOrWhiteSpace(RequestUri)) throw new ArgumentException("Profile history URL is missing.");
            long id=timingStart("HTTP","Backend profile history",RequestUri); int status=0;
            try {
                var request=(HttpWebRequest)WebRequest.Create(RequestUri); request.Method="GET";
                request.UserAgent="CafeLauncher-ProfileHistory"; request.Accept="application/json";
                request.Timeout=15000; request.ReadWriteTimeout=15000;
                request.Headers[HttpRequestHeader.CacheControl]="no-cache";
                using(var response=(HttpWebResponse)request.GetResponse())
                using(var stream=response.GetResponseStream())
                using(var memory=new MemoryStream()) {
                    status=(int)response.StatusCode; HttpStatusCode=status; byte[] buffer=new byte[8192]; int read;
                    while((read=stream.Read(buffer,0,buffer.Length))>0) {
                        if(memory.Length+read>1048576) throw new InvalidDataException("Profile history exceeds the response size limit.");
                        memory.Write(buffer,0,read);
                    }
                    ResultText=new UTF8Encoding(false,true).GetString(memory.ToArray());
                }
                timingComplete(id,"Success",status);
            } catch(Exception error) {
                var web=error as WebException; var response=web==null?null:web.Response as HttpWebResponse;
                if(response!=null) using(response) { status=(int)response.StatusCode; HttpStatusCode=status; }
                timingComplete(id,"Failed",status); ErrorText=error.Message;
            }
        };
    }
}
'@
    }
    $timing=Get-CafeTimingDelegates
    return (New-Object CafeProfileHistoryBackgroundWorker($timing.Start,$timing.Complete))
}
function Get-ProfileGraphicsVersion {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$Version)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw ('Unknown graphics profile: '+$ProfileName)}
    $sha=[string]$Version.Sha
    if($sha -notmatch '^[0-9a-fA-F]{40}$'){throw 'Selected graphics history entry has an invalid commit id.'}
    $path='graphics/'+$ProfileName+'.json'
    $encodedSha=[Uri]::EscapeDataString($sha)
    $uri='https://api.github.com/repos/'+$script:GithubRepo+'/contents/'+$path+'?ref='+$encodedSha
    $headers=@{'User-Agent'='CafeLauncher-Graphics-History';'Accept'='application/vnd.github+json'}
    try{
        $response=Invoke-CafeGitHubRestMethod -Uri $uri -Method Get -Headers $headers -TimeoutSec 12
    }catch{
        $status=$null
        $responseProp=$_.Exception.PSObject.Properties['Response']
        if($responseProp -and $responseProp.Value){try{$status=[int]$responseProp.Value.StatusCode}catch{}}
        $shortSha=$sha.Substring(0,7)
        if($status -eq 404){throw ('Historical version '+$shortSha+' is no longer available on GitHub. Refresh history and choose another version.')}
        throw ('Could not download historical version '+$shortSha+': '+$_.Exception.Message)
    }
    if([string]$response.path -cne ('graphics/'+$ProfileName+'.json')){throw 'GitHub returned a different graphics profile file.'}
    $encodedContent=([string]$response.content -replace '\s','')
    if(-not $encodedContent){throw 'Selected GitHub graphics version has no file content.'}
    try{$json=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encodedContent))|ConvertFrom-Json -ErrorAction Stop}
    catch{throw ('Could not decode selected graphics history version: '+$_.Exception.Message)}
    return (ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $json)
}
function Import-ProfileValues {
    param([string]$ProfileName, $SavedProfile, [string]$SourceLabel = 'local')
    if (-not $script:GamingProfiles.Contains($ProfileName) -or -not $SavedProfile) { return }
    foreach ($setting in @('PointerSpeed','LogitechDPI','DisableAcceleration','ApplyNvidia','Width','Height','RefreshHz','Vibrance','Hue','ScalingMode','VoicePushToTalkKey','CfgDownloadUrl','LaunchApps','LaunchWebsiteEnabled','LaunchWebsiteUrl')) {
        $saved = $SavedProfile.PSObject.Properties[$setting]
        if (-not $saved) { continue }
        $value = $saved.Value
        try {
            switch ($setting) {
                'PointerSpeed' { $value=[int]$value; if ($value -lt 1 -or $value -gt 20) { throw 'range' } }
                'LogitechDPI' { $value=[int]$value; if ($value -lt 100 -or $value -gt 25600) { throw 'range' } }
                'Width'        { $value=[int]$value; if ($value -lt 640 -or $value -gt 7680) { throw 'range' } }
                'Height'       { $value=[int]$value; if ($value -lt 480 -or $value -gt 4320) { throw 'range' } }
                'RefreshHz'    { $value=[int]$value; if ($value -lt 30 -or $value -gt 600) { throw 'range' } }
                'ScalingMode'  { $value=[int]$value; if ($value -notin @(2,3,5)) { throw 'unsupported NVIDIA scaling mode' } }
                'Vibrance'     { $value=[int]$value; if ($value -lt 0 -or $value -gt 100) { throw 'range' } }
                'Hue'           {
                    $value=[int]$value
                    if($value -eq -1){
                        $value=359
                        Write-Log "Migrated legacy $SourceLabel $ProfileName Hue=-1 (driver default) to the new 359 degree Apply default."
                    }
                    if ($value -lt 0 -or $value -gt 359) { throw 'range' }
                }
                'VoicePushToTalkKey' {
                    $value=[string]$value
                    if($value -and $value -notmatch '^(?:[A-Z]|[0-9]|F(?:[1-9]|1[0-2])|MOUSE[1-5]|CAPSLOCK|ALT|SHIFT|CTRL|SPACE|TAB)$'){throw 'invalid voice key'}
                }
                'CfgDownloadUrl' {
                    $value = [string]$value
                    if ($ProfileName -eq 'FabMode' -and [string]::IsNullOrWhiteSpace($value)) {
                        $value = $script:FabCfgCloudUrl
                        Write-Log 'Migrated old FabMode empty CFG URL to GitHub fab.cfg.'
                    }
                    if ($value) { Assert-ConfigUrl $value }
                }
                'LaunchWebsiteUrl' { $value=Assert-LaunchWebsiteUrl ([string]$value) }
                default {
                    if ($setting -in @('DisableAcceleration','ApplyNvidia','LaunchApps','LaunchWebsiteEnabled')) {
                        if ($value -isnot [bool]) { throw 'boolean expected' }
                    }
                }
            }
            $script:GamingProfiles[$ProfileName][$setting] = $value
        } catch { Write-Log "Ignored invalid $SourceLabel $ProfileName/$setting value." 'WARN' }
    }
    $graphicsProperty=$SavedProfile.PSObject.Properties['GraphicsSettings']
    if($graphicsProperty -and $graphicsProperty.Value){
        try{$script:GraphicsPresets[$ProfileName]=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $graphicsProperty.Value}
        catch{Write-Log "Ignored invalid $SourceLabel $ProfileName graphics settings: $($_.Exception.Message)" 'WARN'}
    }
}

function Load-ProfileSettings {
    if (-not (Test-Path -LiteralPath $script:ProfileSettingsPath -PathType Leaf)) { return }
    try {
        $settings = Get-Content -LiteralPath $script:ProfileSettingsPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        foreach ($name in @($script:GamingProfiles.Keys)) {
            $savedProfile = $settings.PSObject.Properties[$name]
            if (-not $savedProfile -or -not $savedProfile.Value) { continue }
            Import-ProfileValues -ProfileName $name -SavedProfile $savedProfile.Value -SourceLabel 'local'
            $dirty = $savedProfile.Value.PSObject.Properties['SyncPending']
            if ($dirty -and $dirty.Value -is [bool]) {
                $script:PendingSync[$name] = [bool]$dirty.Value
            } else {
                $script:PendingSync[$name] = $true
            }
            $pendingSensitivity=$savedProfile.Value.PSObject.Properties['PendingCfgSensitivity']
            if($script:PendingSync[$name] -and $pendingSensitivity){
                $draft=[string]$pendingSensitivity.Value
                $draftNumber=0.0
                if($draft -match '^(?:[0-9]+(?:\.[0-9]+)?)$' -and
                   [double]::TryParse($draft,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$draftNumber) -and
                   -not [double]::IsNaN($draftNumber) -and -not [double]::IsInfinity($draftNumber) -and
                   $draftNumber -gt 0 -and $draftNumber -le 20){
                    $script:PendingCfgSensitivity[$name]=$draftNumber.ToString('0.####',[Globalization.CultureInfo]::InvariantCulture)
                }else{Write-Log "Ignored invalid local $name pending CFG sensitivity." 'WARN'}
            }
            $pendingCfgRestore=$savedProfile.Value.PSObject.Properties['PendingProfileCfgRestore']
            if($pendingCfgRestore -and $script:PendingSync[$name]){
                $cfgText=[string]$pendingCfgRestore.Value
                try{
                    if($cfgText -match "`0" -or [Text.Encoding]::UTF8.GetByteCount($cfgText) -gt 2097152){throw 'CFG is invalid or too large'}
                    [void](Get-CafeCS2CfgSensitivity -Content $cfgText)
                    $script:PendingProfileCfgRestore[$name]=$cfgText
                }catch{Write-Log "Ignored invalid local $name pending profile-history CFG restore." 'WARN'}
            }
            if($script:PendingSync[$name]){
                $savedConvars=$savedProfile.Value.PSObject.Properties['PendingCapturedCS2Convars']
                if($savedConvars -and $savedConvars.Value){
                    $captured=@{};foreach($property in $savedConvars.Value.PSObject.Properties){$captured[[string]$property.Name]=[string]$property.Value}
                    try{[void](Set-CafeCapturedConvarsInCfg -Content '' -Values $captured);$script:CapturedCS2Convars[$name]=$captured}catch{Write-Log "Ignored invalid local $name captured convars." 'WARN'}
                }
                $savedBinds=$savedProfile.Value.PSObject.Properties['PendingCapturedCS2Binds']
                if($savedBinds -and $savedBinds.Value){
                    $capturedBinds=[ordered]@{};foreach($property in $savedBinds.Value.PSObject.Properties){$capturedBinds[[string]$property.Name]=[string]$property.Value}
                    try{[void](Set-CafeCapturedBindsInCfg -Content '' -Binds $capturedBinds);$script:CapturedCS2Binds[$name]=$capturedBinds}catch{Write-Log "Ignored invalid local $name captured binds." 'WARN'}
                }
            }
            $savedRevision=$savedProfile.Value.PSObject.Properties['BackendRevision']
            if($savedRevision){
                $revision=0
                if([int]::TryParse([string]$savedRevision.Value,[ref]$revision) -and $revision -gt 0){$script:BackendRevisions[$name]=$revision}
            }
            if($script:PendingSync[$name]){
                $savedTarget=$savedProfile.Value.PSObject.Properties['PendingTarget']
                $script:PendingTarget[$name]=if($savedTarget -and [string]$savedTarget.Value -ceq 'Backend'){'Backend'}else{'GitHubLegacy'}
            }
            $verifiedBlob=$savedProfile.Value.PSObject.Properties['GitHubVerifiedProfileSha']
            $verifiedCommit=$savedProfile.Value.PSObject.Properties['GitHubVerifiedCommitSha']
            if($verifiedBlob -and [string]$verifiedBlob.Value -match '^[a-fA-F0-9]{40}$' -and
               $verifiedCommit -and [string]$verifiedCommit.Value -match '^[a-fA-F0-9]{40}$'){
                $script:VerifiedProfileState[$name]=@{BlobSha=[string]$verifiedBlob.Value;CommitSha=[string]$verifiedCommit.Value}
            }
        }
        Write-Log "Loaded local profile settings from $script:ProfileSettingsPath."
    } catch {
        Write-Log "Profile settings JSON could not be read; using defaults: $($_.Exception.Message)" 'WARN'
    }
}

$script:FaceitCredentialRepositoryUrl = 'https://github.com/fabjoncela/faceitstuff.git'
$script:FaceitCredentialRoot = Join-Path $env:LOCALAPPDATA 'CafeLauncher\FaceitCredentialStore'
$script:FaceitCredentialCachePath = Join-Path $script:FaceitCredentialRoot 'cache'
$script:FaceitCredentialRepoPath = Join-Path $script:FaceitCredentialRoot 'repository'
$script:FaceitCredentialSyncStatePath = Join-Path $script:FaceitCredentialRoot 'sync-status.json'
$script:FaceitCredentialSyncState = @{}
$script:FaceitDeviceSettingsPath = Join-Path $env:LOCALAPPDATA 'CafeLauncher\DeviceSettings.json'
$script:FaceitDeviceSettings = [ordered]@{
    Environment='InternetCafe'
    HomeFeatures=[ordered]@{
        FaceitAutomation=[ordered]@{Enabled=$false;WebsiteAutoLogin=$false;AntiCheatAutoLogin=$false}
    }
}
$script:FaceitRuntimeVersion = '2.0.31'
$script:FaceitRuntimeBaseUrl = 'https://www.autohotkey.com/download/2.0'

function Get-FaceitAutomationSettings {
    $features=$script:FaceitDeviceSettings.HomeFeatures
    if($null -eq $features -or $null -eq $features.FaceitAutomation){
        return [pscustomobject]@{Enabled=$false;WebsiteAutoLogin=$false;AntiCheatAutoLogin=$false}
    }
    return $features.FaceitAutomation
}

function Load-FaceitDeviceSettings {
    if(-not(Test-Path -LiteralPath $script:FaceitDeviceSettingsPath -PathType Leaf)){return}
    try{
        $raw=[IO.File]::ReadAllText($script:FaceitDeviceSettingsPath)
        if($raw.Length -gt 65536){throw 'Device settings are too large.'}
        $parsed=$raw | ConvertFrom-Json -ErrorAction Stop
        if([string]$parsed.Environment -notin @('InternetCafe','HomePC')){throw 'Invalid device environment.'}
        $automation=$parsed.HomeFeatures.FaceitAutomation
        foreach($name in @('Enabled','WebsiteAutoLogin','AntiCheatAutoLogin')){
            $property=$automation.PSObject.Properties[$name]
            if(-not $property -or $property.Value -isnot [bool]){throw ('Invalid FACEIT setting: '+$name)}
        }
        $script:FaceitDeviceSettings=[ordered]@{
            Environment=[string]$parsed.Environment
            HomeFeatures=[ordered]@{FaceitAutomation=[ordered]@{
                Enabled=[bool]$automation.Enabled
                WebsiteAutoLogin=[bool]$automation.WebsiteAutoLogin
                AntiCheatAutoLogin=[bool]$automation.AntiCheatAutoLogin
            }}
        }
        $names=@{}
        $storedNames=$parsed.PSObject.Properties['FaceitAccountNames']
        if($storedNames -and $storedNames.Value -is [pscustomobject]){
            foreach($entry in $storedNames.Value.PSObject.Properties){
                if($entry.Name -cmatch '^[A-Za-z0-9_-]{1,64}$' -and
                    $entry.Value -is [string] -and $entry.Value -cmatch '^[A-Za-z0-9_-]{0,32}$'){
                    $names[$entry.Name]=$entry.Value
                }
            }
        }
        $script:FaceitDeviceSettings['FaceitAccountNames']=$names
        Write-Log 'Loaded device-local Home PC settings.'
    }catch{
        $script:FaceitDeviceSettings=[ordered]@{
            Environment='InternetCafe'
            HomeFeatures=[ordered]@{FaceitAutomation=[ordered]@{Enabled=$false;WebsiteAutoLogin=$false;AntiCheatAutoLogin=$false}}
        }
        Write-Log ('Device settings could not be validated; Home PC features remain disabled: '+$_.Exception.Message) 'WARN'
    }
}

function Get-FaceitExpectedAccount {
    param([string]$ProfileName)
    $names=$script:FaceitDeviceSettings['FaceitAccountNames']
    if($names -and $names.ContainsKey($ProfileName)){return [string]$names[$ProfileName]}
    if($ProfileName -eq 'FabMode'){return 'Unn4m3d'}
    return ''
}

function Save-FaceitDeviceSettings {
    $dir=Split-Path -Parent $script:FaceitDeviceSettingsPath
    if(-not(Test-Path -LiteralPath $dir -PathType Container)){New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null}
    $tmp=$script:FaceitDeviceSettingsPath+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try{
        [IO.File]::WriteAllText($tmp,($script:FaceitDeviceSettings | ConvertTo-Json -Depth 6),(New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $script:FaceitDeviceSettingsPath -Force -ErrorAction Stop
    }finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}}
}

function Test-FaceitAutomationEnabled {
    $settings=Get-FaceitAutomationSettings
    return ($script:FaceitDeviceSettings.Environment -ceq 'HomePC' -and [bool]$settings.Enabled)
}

function Get-FaceitCredentialCacheFile {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown CafeLauncher profile.'}
    return (Join-Path $script:FaceitCredentialCachePath ($ProfileName+'.json'))
}

function Get-FaceitCredentialDeleteMarker {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown CafeLauncher profile.'}
    return (Join-Path $script:FaceitCredentialCachePath ($ProfileName+'.delete'))
}

function Get-FaceitCredentialFileFingerprint {
    param([Parameter(Mandatory=$true)][string]$Path)
    if(-not(Test-Path -LiteralPath $Path -PathType Leaf)){return ''}
    $bytes=$null
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
        $bytes=[IO.File]::ReadAllBytes($Path)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()
    }finally{
        $sha.Dispose()
        if($bytes){[Array]::Clear($bytes,0,$bytes.Length)}
    }
}

function Load-FaceitCredentialSyncState {
    $script:FaceitCredentialSyncState=@{}
    if(-not(Test-Path -LiteralPath $script:FaceitCredentialSyncStatePath -PathType Leaf)){return}
    try{
        $raw=[IO.File]::ReadAllText($script:FaceitCredentialSyncStatePath)
        if($raw.Length -gt 65536){throw 'Credential sync status is too large.'}
        $state=$raw | ConvertFrom-Json -ErrorAction Stop
        if([int]$state.SchemaVersion -ne 1 -or $null -eq $state.Profiles){throw 'Credential sync status has an unsupported format.'}
        foreach($property in $state.Profiles.PSObject.Properties){
            $profileName=[string]$property.Name
            if(-not $script:GamingProfiles.Contains($profileName)){continue}
            $entry=$property.Value
            $status=[string]$entry.Status
            $fingerprint=[string]$entry.Fingerprint
            $syncedAt=[string]$entry.SyncedAtUtc
            if($status -eq 'Synced' -and $fingerprint -match '^[a-f0-9]{64}$' -and $syncedAt){
                $script:FaceitCredentialSyncState[$profileName]=[ordered]@{Status='Synced';Fingerprint=$fingerprint;SyncedAtUtc=$syncedAt}
            }elseif($status -eq 'Deleted' -and $syncedAt){
                $script:FaceitCredentialSyncState[$profileName]=[ordered]@{Status='Deleted';Fingerprint='';SyncedAtUtc=$syncedAt}
            }
        }
    }catch{
        $script:FaceitCredentialSyncState=@{}
        Write-Log ('Credential sync status could not be read; saved credentials remain available: '+$_.Exception.Message) 'WARN'
    }
}

function Save-FaceitCredentialSyncState {
    $dir=Split-Path -Parent $script:FaceitCredentialSyncStatePath
    if(-not(Test-Path -LiteralPath $dir -PathType Container)){New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null}
    $state=[ordered]@{SchemaVersion=1;Profiles=[ordered]@{}}
    foreach($profileName in @($script:GamingProfiles.Keys)){
        $profileName=[string]$profileName
        if($script:FaceitCredentialSyncState.ContainsKey($profileName)){$state.Profiles[$profileName]=$script:FaceitCredentialSyncState[$profileName]}
    }
    $tmp=$script:FaceitCredentialSyncStatePath+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try{
        [IO.File]::WriteAllText($tmp,($state|ConvertTo-Json -Depth 5),(New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $script:FaceitCredentialSyncStatePath -Force -ErrorAction Stop
    }finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}}
}

Load-FaceitCredentialSyncState

function Protect-FaceitCredentialRecord {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)][string]$Login,[Parameter(Mandatory=$true)][string]$Password)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown CafeLauncher profile.'}
    if([string]::IsNullOrWhiteSpace($Login) -or $Login.Length -gt 320 -or $Login -match '[\r\n\x00]'){throw 'Enter a valid FACEIT login identifier.'}
    if([string]::IsNullOrEmpty($Password) -or $Password.Length -gt 2048 -or $Password -match '[\r\n\x00]'){throw 'Enter a valid FACEIT password.'}
    Add-Type -AssemblyName System.Security -ErrorAction Stop
    $plainText=ConvertTo-Json -InputObject ([ordered]@{SchemaVersion=1;ProfileName=$ProfileName;Login=$Login;Password=$Password}) -Compress -Depth 3
    [byte[]]$plainBytes=[Text.Encoding]::UTF8.GetBytes($plainText)
    [byte[]]$entropy=[Text.Encoding]::UTF8.GetBytes(('CafeLauncher.FaceitCredentialStore.v1|'+$ProfileName))
    try{
        [byte[]]$protected=[Security.Cryptography.ProtectedData]::Protect($plainBytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [ordered]@{SchemaVersion=1;ProfileName=$ProfileName;ProtectedData=[Convert]::ToBase64String($protected)}
    }finally{
        if($plainBytes){[Array]::Clear($plainBytes,0,$plainBytes.Length)}
        if($entropy){[Array]::Clear($entropy,0,$entropy.Length)}
        $plainText=''
        $Login=''
        $Password=''
    }
}

function Unprotect-FaceitCredentialRecord {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$Record)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown CafeLauncher profile.'}
    if($null -eq $Record -or [int]$Record.SchemaVersion -ne 1 -or [string]$Record.ProfileName -cne $ProfileName){throw 'Credential record does not match the selected profile.'}
    $encoded=[string]$Record.ProtectedData
    if($encoded.Length -gt 32768){throw 'Encrypted credential record is invalid or too large.'}
    Add-Type -AssemblyName System.Security -ErrorAction Stop
    [byte[]]$protectedBytes=[Convert]::FromBase64String($encoded)
    [byte[]]$entropy=[Text.Encoding]::UTF8.GetBytes(('CafeLauncher.FaceitCredentialStore.v1|'+$ProfileName))
    [byte[]]$plainBytes=$null
    $plainText=''
    try{
        $plainBytes=[Security.Cryptography.ProtectedData]::Unprotect($protectedBytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $plainText=[Text.Encoding]::UTF8.GetString($plainBytes)
        $credential=$plainText | ConvertFrom-Json -ErrorAction Stop
        if([int]$credential.SchemaVersion -ne 1 -or [string]$credential.ProfileName -cne $ProfileName -or
           [string]::IsNullOrWhiteSpace([string]$credential.Login) -or [string]::IsNullOrEmpty([string]$credential.Password)){
            throw 'Decrypted credential record is invalid.'
        }
        $decrypted=[pscustomobject]@{ProfileName=$ProfileName;Login=[string]$credential.Login;Password=[string]$credential.Password}
        $credential.Login=''
        $credential.Password=''
        return $decrypted
    }finally{
        if($protectedBytes){[Array]::Clear($protectedBytes,0,$protectedBytes.Length)}
        if($plainBytes){[Array]::Clear($plainBytes,0,$plainBytes.Length)}
        if($entropy){[Array]::Clear($entropy,0,$entropy.Length)}
        $plainText=''
    }
}

function Save-FaceitCredentialRecord {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)][string]$Login,[Parameter(Mandatory=$true)][string]$Password)
    $record=Protect-FaceitCredentialRecord -ProfileName $ProfileName -Login $Login -Password $Password
    $dir=$script:FaceitCredentialCachePath
    if(-not(Test-Path -LiteralPath $dir -PathType Container)){New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null}
    $path=Get-FaceitCredentialCacheFile -ProfileName $ProfileName
    $tmp=$path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try{
        [IO.File]::WriteAllText($tmp,($record | ConvertTo-Json -Compress -Depth 3),(New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $path -Force -ErrorAction Stop
        $marker=Get-FaceitCredentialDeleteMarker -ProfileName $ProfileName
        if(Test-Path -LiteralPath $marker){Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue}
    }finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}}
}

function Get-FaceitCredentialRecord {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    $path=Get-FaceitCredentialCacheFile -ProfileName $ProfileName
    $marker=Get-FaceitCredentialDeleteMarker -ProfileName $ProfileName
    if(Test-Path -LiteralPath $marker){return $null}
    if(-not(Test-Path -LiteralPath $path -PathType Leaf)){
        $repoFile=Join-Path (Join-Path $script:FaceitCredentialRepoPath 'credentials') ($ProfileName+'.json')
        if(-not(Test-Path -LiteralPath $repoFile -PathType Leaf)){return $null}
        $dir=$script:FaceitCredentialCachePath
        if(-not(Test-Path -LiteralPath $dir -PathType Container)){New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null}
        Copy-Item -LiteralPath $repoFile -Destination $path -ErrorAction Stop
    }
    $raw=[IO.File]::ReadAllText($path)
    if($raw.Length -gt 65536){throw 'Encrypted credential file is too large.'}
    $record=$raw | ConvertFrom-Json -ErrorAction Stop
    return (Unprotect-FaceitCredentialRecord -ProfileName $ProfileName -Record $record)
}

function Remove-FaceitCredentialRecord {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    $path=Get-FaceitCredentialCacheFile -ProfileName $ProfileName
    $marker=Get-FaceitCredentialDeleteMarker -ProfileName $ProfileName
    $dir=$script:FaceitCredentialCachePath
    if(-not(Test-Path -LiteralPath $dir -PathType Container)){New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null}
    if(Test-Path -LiteralPath $path){Remove-Item -LiteralPath $path -Force -ErrorAction Stop}
    [IO.File]::WriteAllText($marker,'delete',(New-Object Text.UTF8Encoding($false)))
}

function ConvertTo-FaceitGitArgument {
    param([Parameter(Mandatory=$true)][string]$Value)
    $builder=New-Object Text.StringBuilder
    [void]$builder.Append('"')
    $slashes=0
    foreach($character in $Value.ToCharArray()){
        if($character -eq '\'){$slashes++;continue}
        if($character -eq '"'){
            if($slashes -gt 0){[void]$builder.Append(('\' * (2*$slashes)))}
            [void]$builder.Append('\"')
            $slashes=0
            continue
        }
        if($slashes -gt 0){[void]$builder.Append(('\' * $slashes));$slashes=0}
        [void]$builder.Append($character)
    }
    if($slashes -gt 0){[void]$builder.Append(('\' * (2*$slashes)))}
    [void]$builder.Append('"')
    return $builder.ToString()
}

function Invoke-FaceitGit {
    param([Parameter(Mandatory=$true)][string]$WorkingDirectory,[Parameter(Mandatory=$true)][string[]]$Arguments)
    $git=Get-Command git.exe -ErrorAction Stop
    if(-not(Test-Path -LiteralPath $WorkingDirectory -PathType Container)){throw 'The local credential repository directory is unavailable.'}
    $start=New-Object Diagnostics.ProcessStartInfo
    $start.FileName=$git.Source
    $start.WorkingDirectory=$WorkingDirectory
    $start.Arguments=[string]::Join(' ',[string[]]@($Arguments | ForEach-Object {ConvertTo-FaceitGitArgument -Value ([string]$_)}))
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $start.EnvironmentVariables['GIT_TERMINAL_PROMPT']='0'
    $start.EnvironmentVariables['GCM_INTERACTIVE']='never'
    $process=New-Object Diagnostics.Process
    $process.StartInfo=$start
    try{
        if(-not $process.Start()){throw 'Git could not be started.'}
        $stdoutTask=$process.StandardOutput.ReadToEndAsync()
        $stderrTask=$process.StandardError.ReadToEndAsync()
        if(-not $process.WaitForExit(45000)){
            try{$process.Kill()}catch{}
            throw 'Git repository operation timed out.'
        }
        return [pscustomobject]@{ExitCode=[int]$process.ExitCode;Output=[string]$stdoutTask.Result;Error=[string]$stderrTask.Result}
    }finally{$process.Dispose()}
}

function Sync-FaceitCredentialRepository {
    param([switch]$ImportRemote)
    $root=$script:FaceitCredentialRoot
    $repo=$script:FaceitCredentialRepoPath
    if(-not(Test-Path -LiteralPath $root -PathType Container)){New-Item -ItemType Directory -Path $root -Force -ErrorAction Stop | Out-Null}
    if(-not(Test-Path -LiteralPath (Join-Path $repo '.git') -PathType Container)){
        if(Test-Path -LiteralPath $repo){throw 'The local FACEIT credential repository path exists but is not a Git clone.'}
        $clone=Invoke-FaceitGit -WorkingDirectory $root -Arguments @('clone',$script:FaceitCredentialRepositoryUrl,$repo)
        if($clone.ExitCode -ne 0){throw 'Could not access the private FACEIT credential repository. Configure GitHub authentication and retry.'}
    }
    $configuredRemote=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('remote','get-url','origin')
    if($configuredRemote.ExitCode -ne 0 -or [string]$configuredRemote.Output.Trim() -cne [string]$script:FaceitCredentialRepositoryUrl){throw 'The local credential clone points to an unexpected repository. No credentials were synced.'}
    $remote=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('ls-remote','--heads','origin')
    if($remote.ExitCode -ne 0){throw 'Could not read the FACEIT credential repository. Check GitHub access and retry.'}
    $remoteBranches=@($remote.Output -split "`r?`n" | ForEach-Object {if($_ -match '^[0-9a-f]{40}\s+refs/heads/([A-Za-z0-9._/-]+)$'){$matches[1]}})
    $branch='main'
    if($remoteBranches.Count -gt 0){
        $head=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('symbolic-ref','--quiet','--short','refs/remotes/origin/HEAD')
        if($head.ExitCode -eq 0 -and $head.Output -match '^origin/(.+)$'){$branch=$matches[1]}
        elseif($remoteBranches -contains 'main'){$branch='main'}
        else{$branch=[string]$remoteBranches[0]}
        $fetch=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('fetch','origin','--prune')
        if($fetch.ExitCode -ne 0){throw 'Could not fetch encrypted FACEIT credentials from GitHub.'}
        $hasLocalCommit=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('rev-parse','--verify','HEAD')
        if($hasLocalCommit.ExitCode -ne 0){
            $checkout=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('checkout','--track','-b',$branch,('origin/'+$branch))
        }else{
            $checkout=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('checkout',$branch)
            if($checkout.ExitCode -ne 0){throw 'Could not select the remote credential branch.'}
            $pull=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('pull','--ff-only','origin',$branch)
            if($pull.ExitCode -ne 0){throw 'The credential repository has diverged. No credentials were overwritten; resolve the repository state and retry.'}
        }
        if($checkout.ExitCode -ne 0){throw 'Could not check out the remote credential branch.'}
    }else{
        $hasLocalCommit=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('rev-parse','--verify','HEAD')
        if($hasLocalCommit.ExitCode -ne 0){
            $branchName=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('branch','--show-current')
            if($branchName.Output -cne 'main'){
                $checkout=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('checkout','-B','main')
                if($checkout.ExitCode -ne 0){throw 'Could not initialize the empty credential repository.'}
            }
        }else{
            $branchName=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('branch','--show-current')
            if($branchName.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($branchName.Output)){throw 'Could not determine the local credential branch.'}
            $branch=[string]$branchName.Output.Trim()
        }
    }
    $credentialsDir=Join-Path $repo 'credentials'
    if(-not(Test-Path -LiteralPath $credentialsDir -PathType Container)){New-Item -ItemType Directory -Path $credentialsDir -Force -ErrorAction Stop | Out-Null}
    if($ImportRemote){
        foreach($profileName in @($script:GamingProfiles.Keys)){
            $cache=Get-FaceitCredentialCacheFile -ProfileName ([string]$profileName)
            $marker=Get-FaceitCredentialDeleteMarker -ProfileName ([string]$profileName)
            $remoteFile=Join-Path $credentialsDir ($profileName+'.json')
            if(-not(Test-Path -LiteralPath $cache) -and -not(Test-Path -LiteralPath $marker) -and (Test-Path -LiteralPath $remoteFile -PathType Leaf)){
                $raw=[IO.File]::ReadAllText($remoteFile)
                if($raw.Length -gt 65536){throw 'An encrypted credential file in the repository is too large.'}
                $record=$raw | ConvertFrom-Json -ErrorAction Stop
                if([int]$record.SchemaVersion -ne 1 -or [string]$record.ProfileName -cne [string]$profileName){throw 'An encrypted credential file has an invalid profile identifier.'}
                $null=Unprotect-FaceitCredentialRecord -ProfileName ([string]$profileName) -Record $record
                Copy-Item -LiteralPath $remoteFile -Destination $cache -ErrorAction Stop
            }
        }
    }
    foreach($profileName in @($script:GamingProfiles.Keys)){
        $profileName=[string]$profileName
        $cache=Get-FaceitCredentialCacheFile -ProfileName $profileName
        $marker=Get-FaceitCredentialDeleteMarker -ProfileName $profileName
        $remoteFile=Join-Path $credentialsDir ($profileName+'.json')
        if(Test-Path -LiteralPath $marker){
            $relativeCredentialPath=('credentials/'+$profileName+'.json')
            $rmArguments=@('rm','--ignore-unmatch','--',$relativeCredentialPath)
            $rm=Invoke-FaceitGit -WorkingDirectory $repo -Arguments $rmArguments
            if($rm.ExitCode -ne 0){throw 'Could not stage an encrypted credential deletion.'}
        }elseif(Test-Path -LiteralPath $cache -PathType Leaf){
            $cacheRaw=[IO.File]::ReadAllText($cache)
            if($cacheRaw.Length -gt 65536){throw 'Local encrypted credential file is too large.'}
            $cacheRecord=$cacheRaw | ConvertFrom-Json -ErrorAction Stop
            if([int]$cacheRecord.SchemaVersion -ne 1 -or [string]$cacheRecord.ProfileName -cne $profileName){throw 'Local encrypted credential file has an invalid profile identifier.'}
            $null=Unprotect-FaceitCredentialRecord -ProfileName $profileName -Record $cacheRecord
            Copy-Item -LiteralPath $cache -Destination $remoteFile -Force -ErrorAction Stop
            $relativeCredentialPath=('credentials/'+$profileName+'.json')
            $addFile=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('add','--',$relativeCredentialPath)
            if($addFile.ExitCode -ne 0){throw 'Could not stage encrypted credential records.'}
        }
    }
    $status=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('status','--porcelain','--','credentials')
    if($status.ExitCode -ne 0){throw 'Could not inspect the encrypted credential changes.'}
    if(-not [string]::IsNullOrWhiteSpace($status.Output)){
        $staged=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('diff','--cached','--quiet')
        if($staged.ExitCode -eq 1){
            $name=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('config','user.name')
            if($name.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($name.Output)){$null=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('config','user.name','CafeLauncher Credential Sync')}
            $email=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('config','user.email')
            if($email.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($email.Output)){$null=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('config','user.email','cafelauncher@localhost')}
            $commit=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('commit','-m','Update encrypted FACEIT credentials')
            if($commit.ExitCode -ne 0){throw 'Could not create a commit for encrypted credentials.'}
        }elseif($staged.ExitCode -ne 0){throw 'Could not inspect staged encrypted credentials.'}
    }
    $head=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('rev-parse','--verify','HEAD')
    if($head.ExitCode -eq 0){
        $push=Invoke-FaceitGit -WorkingDirectory $repo -Arguments @('push','--set-upstream','origin',$branch)
        if($push.ExitCode -ne 0){throw 'Could not sync encrypted credentials. The local encrypted copy is retained for retry.'}
        foreach($profileName in @($script:GamingProfiles.Keys)){
            $profileName=[string]$profileName
            $marker=Get-FaceitCredentialDeleteMarker -ProfileName $profileName
            $cache=Get-FaceitCredentialCacheFile -ProfileName $profileName
            $repoFile=Join-Path $credentialsDir ($profileName+'.json')
            if((Test-Path -LiteralPath $marker) -and -not(Test-Path -LiteralPath $repoFile)){
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
                $script:FaceitCredentialSyncState[$profileName]=[ordered]@{Status='Deleted';Fingerprint='';SyncedAtUtc=[DateTime]::UtcNow.ToString('o')}
            }elseif((Test-Path -LiteralPath $cache -PathType Leaf) -and (Test-Path -LiteralPath $repoFile -PathType Leaf)){
                $cacheFingerprint=Get-FaceitCredentialFileFingerprint -Path $cache
                $repoFingerprint=Get-FaceitCredentialFileFingerprint -Path $repoFile
                if($cacheFingerprint -and $cacheFingerprint -ceq $repoFingerprint){
                    $script:FaceitCredentialSyncState[$profileName]=[ordered]@{Status='Synced';Fingerprint=$cacheFingerprint;SyncedAtUtc=[DateTime]::UtcNow.ToString('o')}
                }
            }
        }
        try{Save-FaceitCredentialSyncState}catch{Write-Log ('Encrypted credential sync succeeded, but its local status could not be saved: '+$_.Exception.Message) 'WARN'}
    }
    return [pscustomobject]@{Success=$true;Branch=$branch;Message='Encrypted credential repository is synchronized.'}
}

function Get-FaceitPortableRuntimePath {
    return (Join-Path (Join-Path $env:LOCALAPPDATA 'CafeLauncher\Tools\AutoHotkeyV2') ('v'+$script:FaceitRuntimeVersion+'\AutoHotkey64.exe'))
}

function Install-FaceitPortableRuntime {
    $runtimePath=Get-FaceitPortableRuntimePath
    if(Test-Path -LiteralPath $runtimePath -PathType Leaf){
        $existing=[Diagnostics.FileVersionInfo]::GetVersionInfo($runtimePath)
        if($existing.ProductVersion -match ('^'+[regex]::Escape($script:FaceitRuntimeVersion)+'(?:\.|$)')){return $runtimePath}
        throw 'The cached AutoHotkey runtime failed its version check. Remove that version folder and retry.'
    }
    $base=Join-Path $env:LOCALAPPDATA 'CafeLauncher\Tools\AutoHotkeyV2'
    $temp=Join-Path $base ('download-'+[guid]::NewGuid().ToString('N'))
    $extract=Join-Path $temp 'extract'
    if(-not(Test-Path -LiteralPath $temp -PathType Container)){New-Item -ItemType Directory -Path $temp -Force -ErrorAction Stop | Out-Null}
    try{
        [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $zipName='AutoHotkey_'+$script:FaceitRuntimeVersion+'.zip'
        $zipPath=Join-Path $temp $zipName
        $hashPath=Join-Path $temp ($zipName+'.sha256')
        $client=New-Object Net.WebClient
        try{
            $client.DownloadFile(($script:FaceitRuntimeBaseUrl+'/'+$zipName),$zipPath)
            $client.DownloadFile(($script:FaceitRuntimeBaseUrl+'/'+$zipName+'.sha256'),$hashPath)
        }finally{$client.Dispose()}
        $expected=[IO.File]::ReadAllText($hashPath).Trim().Split(@(' ',"`t"),[StringSplitOptions]::RemoveEmptyEntries)[0].ToLowerInvariant()
        if($expected -notmatch '^[a-f0-9]{64}$'){throw 'AutoHotkey checksum metadata from the official source was invalid.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=([BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($zipPath))).Replace('-','')).ToLowerInvariant()}finally{$sha.Dispose()}
        if($actual -cne $expected){throw 'AutoHotkey portable archive checksum did not match the official checksum.'}
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extract -Force -ErrorAction Stop
        $exe=Get-ChildItem -LiteralPath $extract -Filter 'AutoHotkey64.exe' -File -Recurse -ErrorAction Stop | Select-Object -First 1
        if(-not $exe){throw 'The verified AutoHotkey archive did not contain AutoHotkey64.exe.'}
        $fileVersion=[Diagnostics.FileVersionInfo]::GetVersionInfo($exe.FullName)
        if($fileVersion.ProductVersion -notmatch ('^'+[regex]::Escape($script:FaceitRuntimeVersion)+'(?:\.|$)')){throw 'The portable AutoHotkey executable version did not match the requested version.'}
        $targetDir=Split-Path -Parent $runtimePath
        if(-not(Test-Path -LiteralPath $targetDir -PathType Container)){New-Item -ItemType Directory -Path $targetDir -Force -ErrorAction Stop | Out-Null}
        Copy-Item -LiteralPath $exe.FullName -Destination $runtimePath -Force -ErrorAction Stop
        $installed=[Diagnostics.FileVersionInfo]::GetVersionInfo($runtimePath)
        if($installed.ProductVersion -notmatch ('^'+[regex]::Escape($script:FaceitRuntimeVersion)+'(?:\.|$)')){throw 'The installed portable AutoHotkey runtime failed its version check.'}
        return $runtimePath
    }finally{if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue}}
}

function Get-FaceitLoginHelperPath {
    param([switch]$ReadOnlyProbe)
    $dir=Join-Path $env:LOCALAPPDATA 'CafeLauncher\FaceitAutomation'
    if(-not(Test-Path -LiteralPath $dir -PathType Container)){New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null}
    $path=Join-Path $dir $(if($ReadOnlyProbe){'FaceitSessionProbe.ahk'}else{'FaceitLogin.ahk'})
    $source=@'
#Requires AutoHotkey v2.0
#SingleInstance Force
#Warn
FindVisibleControl(root, automation, label, controlType, requireEnabled := true, substring := false, accept := 0) {
    ; UI Automation NameProperty (30005), with a VT_BSTR condition.
    variant := Buffer(24, 0)
    name := 0
    propertyId := 30005
    if label = "" {
        propertyId := 30003 ; ControlTypeProperty, VT_I4
        NumPut("ushort", 3, variant)
        NumPut("int", controlType, variant, 8)
    } else {
        name := DllCall("OleAut32\SysAllocString", "wstr", label, "ptr")
        NumPut("ushort", 8, variant)
        NumPut("ptr", name, variant, 8)
    }
    try {
        if substring
            ComCall(24, automation, "int", 30005, "ptr", variant, "int", 2, "ptr*", &condition := 0)
        else
            ComCall(23, automation, "int", propertyId, "ptr", variant, "ptr*", &condition := 0)
    }
    finally DllCall("OleAut32\SysFreeString", "ptr", name)
    filter := ComValue(13, condition, 1)
    ComCall(6, root, "int", 4, "ptr", filter, "ptr*", &results := 0) ; FindAll descendants
    elements := ComValue(13, results, 1)
    ComCall(3, elements, "int*", &count := 0)
    match := 0
    Loop count {
        ComCall(4, elements, "int", A_Index - 1, "ptr*", &item := 0)
        element := ComValue(13, item, 1)
        ComCall(21, element, "int*", &kind := 0)
        ComCall(28, element, "int*", &enabled := 0)
        ComCall(38, element, "int*", &offscreen := 0)
        if kind = controlType && (enabled || !requireEnabled) && !offscreen {
            if accept && !accept.Call(element)
                continue
            if match
                return 0
            match := element
        }
    }
    return match
}

ReadSidebarAccount(root, automation) {
    documentRect := Buffer(16, 0)
    ComCall(43, root, "ptr", documentRect)
    left := NumGet(documentRect, 0, "int")
    bottom := NumGet(documentRect, 12, "int")
    for presenceText in ["Online", "Offline", "Away", "Do not disturb", "Invisible"] {
        control := FindVisibleControl(root, automation, "", 50000, true, false,
            IsSidebarAccountControl.Bind(left, bottom, presenceText))
        if !control
            continue
        ComCall(23, control, "ptr*", &namePtr := 0)
        if !namePtr
            continue
        try label := StrGet(namePtr, "UTF-16")
        finally DllCall("OleAut32\SysFreeString", "ptr", namePtr)
        if RegExMatch(label, "^([A-Za-z0-9_-]{1,32}) " presenceText "$", &account)
            return account[1]
    }
    return ""
}

IsSidebarAccountControl(left, bottom, presence, element) {
    rect := Buffer(16, 0)
    ComCall(43, element, "ptr", rect)
    x := NumGet(rect, 0, "int")
    y := NumGet(rect, 12, "int")
    if x < left || x > left + 240 || y < bottom - 120 || y > bottom
        return false
    ComCall(23, element, "ptr*", &namePtr := 0)
    if !namePtr
        return false
    try return RegExMatch(StrGet(namePtr, "UTF-16"), "^[A-Za-z0-9_-]{1,32} " presence "$") > 0
    finally DllCall("OleAut32\SysFreeString", "ptr", namePtr)
}

WaitForWebsiteAccount(chromePath, excluded, username, waitMs, existing := false) {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    deadline := A_TickCount + waitMs
    while A_TickCount < deadline {
        matched := false
        for windowId in WinGetList("ahk_exe chrome.exe") {
            if InStr("," excluded ",", "," windowId ",") || StrLower(WinGetProcessPath(windowId)) != StrLower(chromePath)
                continue
            try {
                ComCall(6, automation, "ptr", windowId, "ptr*", &rootPtr := 0)
                root := ComValue(13, rootPtr, 1)
                address := ReadAddress(root, automation)
                if !RegExMatch(address, "i)^(?:https://)?(?:www\.)?faceit\.com(?:/|$)")
                    continue
                account := ReadSidebarAccount(root, automation)
                if account != "" && ReadAddress(root, automation) == address {
                    if !existing || account != username
                        return account == username ? 0 : 21
                    matched := true
                }
            } catch {
                ; The browser may be replacing its accessibility tree.
            }
        }
        if matched
            return 0
        Sleep(250)
    }
    return 20
}

ReadAddress(root, automation) {
    address := FindVisibleControl(root, automation, "Address and search bar", 50004)
    if !address
        return ""
    ComCall(16, address, "int", 10002, "ptr*", &valuePattern := 0)
    if !valuePattern
        return ""
    pattern := ComValue(13, valuePattern, 1)
    ComCall(4, pattern, "ptr*", &value := 0)
    if !value
        return ""
    try return StrGet(value, "UTF-16")
    finally DllCall("OleAut32\SysFreeString", "ptr", value)
}

SetFormValue(field, value) {
    ComCall(16, field, "int", 10002, "ptr*", &pattern := 0)
    if !pattern
        throw Error("The form field cannot be set.")
    ComCall(3, ComValue(13, pattern, 1), "wstr", value)
}

SubmitWebsiteForm(targetPath, existingWindows, login, password) {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    deadline := A_TickCount + 8500
    origin := "i)^(?:https://)?accounts\.faceit\.com/login(?:[?#]|$)"
    while A_TickCount < deadline {
        matches := []
        for hwnd in WinGetList("FACEIT Connect ahk_exe chrome.exe") {
            if InStr("," existingWindows ",", "," hwnd ",") || StrLower(WinGetProcessPath(hwnd)) != StrLower(targetPath)
                continue
            ComCall(6, automation, "ptr", hwnd, "ptr*", &rootPtr := 0)
            root := ComValue(13, rootPtr, 1)
            if RegExMatch(ReadAddress(root, automation), origin)
                matches.Push({hwnd: hwnd, root: root})
        }
        if matches.Length = 1 {
            window := matches[1]
            form := FindVisibleControl(window.root, automation, "FACEIT Connect", 50030)
            if form {
                email := FindVisibleControl(form, automation, "Email address", 50004)
                secret := FindVisibleControl(form, automation, "Password", 50004)
                button := FindVisibleControl(form, automation, "LOG IN", 50000, false)
                if email && secret && button {
                    ComCall(35, secret, "int*", &isPassword := 0)
                    if !isPassword
                        return 18
                    WinActivate(window.hwnd)
                    if !RegExMatch(ReadAddress(window.root, automation), origin)
                        return 18
                    SetFormValue(email, login)
                    SetFormValue(secret, password)
                    Loop 10 {
                        if !RegExMatch(ReadAddress(window.root, automation), origin)
                            return 19
                        button := FindVisibleControl(form, automation, "LOG IN", 50000)
                        if button {
                            ComCall(16, button, "int", 10000, "ptr*", &invoke := 0)
                            if !invoke
                                return 19
                            ComCall(3, ComValue(13, invoke, 1))
                            return 0
                        }
                        Sleep(100)
                    }
                    return 19
                }
            }
        }
        Sleep(250)
    }
    return 18
}

OpenOfficialSignIn(purpose, targetPath, probe := false, existingWindows := "") {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    deadline := A_TickCount + 7000
    selector := purpose = "website" ? "ahk_exe chrome.exe" : "FACEIT Anti-cheat ahk_exe faceitclient.exe"
    label := purpose = "website" ? "Log in" : "Login with Faceit"
    while A_TickCount < deadline {
        for hwnd in WinGetList(selector) {
            try {
                if InStr("," existingWindows ",", "," hwnd ",")
                    continue
                if StrLower(WinGetProcessPath(hwnd)) != StrLower(targetPath)
                    continue
                ComCall(6, automation, "ptr", hwnd, "ptr*", &rootPtr := 0)
                root := ComValue(13, rootPtr, 1)
                if purpose = "website" && !RegExMatch(ReadAddress(root, automation), "i)^(?:https://)?(?:www\.)?faceit\.com/en/?$")
                    continue
                button := FindVisibleControl(root, automation, label, 50000)
                if !button && purpose = "website"
                    button := FindVisibleControl(root, automation, "LOG IN", 50000)
                if !button
                    continue
                ComCall(16, button, "int", 10000, "ptr*", &invoke := 0)
                if invoke {
                    if !probe
                        ComCall(3, ComValue(13, invoke, 1))
                    else
                        ObjRelease(invoke)
                    return true
                }
                ComCall(16, button, "int", 10018, "ptr*", &legacy := 0)
                if legacy {
                    if !probe
                        ComCall(4, ComValue(13, legacy, 1))
                    else
                        ObjRelease(legacy)
                    return true
                }
            } catch {
                ; The window can close or rerender while the control is loading.
            }
        }
        Sleep(250)
    }
    return false
}

ReadAntiCheatSession(clientPath, username) {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    for clientWindow in WinGetList("FACEIT Anti-cheat ahk_exe faceitclient.exe") {
        try {
            if StrLower(WinGetProcessPath(clientWindow)) != StrLower(clientPath)
                continue
            ComCall(6, automation, "ptr", clientWindow, "ptr*", &rootPtr := 0)
            root := ComValue(13, rootPtr, 1)
            if FindVisibleControl(root, automation, "Logout", 50000, false) {
                if !FindVisibleControl(root, automation, username, 50020, false)
                    return 23
                return FindVisibleControl(root, automation, "Connected", 50020, false) ? 22 : 24
            }
        } catch {
            ; The app may be opening or rebuilding its controls.
        }
    }
    return 16
}

WaitForAntiCheatConnection(clientPath, username, initialState := 24) {
    deadline := A_TickCount + 15000
    blocker := initialState
    while A_TickCount < deadline {
        state := ReadAntiCheatSession(clientPath, username)
        if state = 22
            return 22
        ; Logout can be visible before the exact account name has rendered.
        ; Wait for the verified window to expose all three controls together.
        if state = 23 || state = 24
            blocker := state
        Sleep(350)
    }
    return blocker
}

ContinueAntiCheat(clientPath, chromePath, username) {
    session := ReadAntiCheatSession(clientPath, username)
    if session = 23 || session = 24
        return WaitForAntiCheatConnection(clientPath, username, session)
    if session != 16
        return session
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    oldPages := Map()
    for windowId in WinGetList("ahk_exe chrome.exe") {
        if StrLower(WinGetProcessPath(windowId)) != StrLower(chromePath)
            continue
        ComCall(6, automation, "ptr", windowId, "ptr*", &rootPtr := 0)
        oldPages[windowId] := ReadAddress(ComValue(13, rootPtr, 1), automation)
    }
    if !OpenOfficialSignIn("anticheat", clientPath) {
        session := ReadAntiCheatSession(clientPath, username)
        return (session = 23 || session = 24) ? WaitForAntiCheatConnection(clientPath, username, session) : session
    }
    deadline := A_TickCount + 8500
    while A_TickCount < deadline {
        matches := []
        for windowId in WinGetList("FACEIT Connect ahk_exe chrome.exe") {
            if StrLower(WinGetProcessPath(windowId)) != StrLower(chromePath)
                continue
            ComCall(6, automation, "ptr", windowId, "ptr*", &rootPtr := 0)
            root := ComValue(13, rootPtr, 1)
            address := ReadAddress(root, automation)
            if !RegExMatch(address, "iD)^(?:https://)?accounts\.faceit\.com/(?:accounts|login)\?[^#]+$")
                continue
            ; Accept only the official Anti-Cheat OAuth client and a fresh page.
            if !RegExMatch(address, "i)[?&]client_id=9f08f5e5-1b73-45d5-87ef-b1749ce0ee4f(?:&|$)")
                continue
            if oldPages.Has(windowId) && oldPages[windowId] == address
                continue
            matches.Push({root: root, address: address})
        }
        if matches.Length = 1 {
            match := matches[1]
            if !(ReadAddress(match.root, automation) == match.address)
                return 20
            form := FindVisibleControl(match.root, automation, "FACEIT Connect", 50030)
            if form {
                button := FindVisibleControl(form, automation, "Continue as " username, 50000)
                if button {
                    ComCall(16, button, "int", 10000, "ptr*", &invoke := 0)
                    if !invoke
                        return 20
                    ComCall(3, ComValue(13, invoke, 1))
                    return WaitForAntiCheatConnection(clientPath, username)
                }
                ; UIA's substring condition narrows the search. Check the prefix
                ; explicitly before reporting a different account.
                choice := FindVisibleControl(form, automation, "Continue as ", 50000, true, true)
                if choice {
                    ComCall(23, choice, "ptr*", &namePtr := 0)
                    if namePtr {
                        try label := StrGet(namePtr, "UTF-16")
                        finally DllCall("OleAut32\SysFreeString", "ptr", namePtr)
                        if RegExMatch(label, "^Continue as .+$") && !(label == "Continue as " username)
                            return 21
                    }
                }
            }
        }
        Sleep(250)
    }
    return 20
}

WatchWebLogfcHost() {
    parentPid := EnvGet("CAFE_LOGFC_HOST_PID")
    if !RegExMatch(parentPid, "^[1-9][0-9]*$")
        return
    handle := DllCall("OpenProcess", "uint", 0x100000, "int", false, "uint", Integer(parentPid), "ptr")
    if !handle
        ExitApp(25)
    SetTimer(() => CheckWebLogfcHost(handle), 200)
    OnExit((*) => CloseWebLogfcHostHandle(handle))
}

CheckWebLogfcHost(handle) {
    if DllCall("WaitForSingleObject", "ptr", handle, "uint", 0, "uint") != 258
        ExitApp(25)
}

CloseWebLogfcHostHandle(handle) {
    DllCall("CloseHandle", "ptr", handle)
}

InvokeRepeekControl(control) {
    if !control
        return false
    ComCall(16, control, "int", 10000, "ptr*", &pattern := 0)
    if !pattern
        return false
    ComCall(3, ComValue(13, pattern, 1))
    return true
}

RepeekDocumentUrl(element) {
    ComCall(16, element, "int", 10002, "ptr*", &pattern := 0)
    if !pattern
        return ""
    ComCall(4, ComValue(13, pattern, 1), "ptr*", &url := 0)
    if !url
        return ""
    try return StrGet(url, "UTF-16")
    finally DllCall("OleAut32\SysFreeString", "ptr", url)
}

IsRepeekDocument(element) {
    return RegExMatch(RepeekDocumentUrl(element), "^chrome-extension://mokknliiomknodkdmpcellamkopbdmao/popup/index\.html(?:[?#].*)?$") > 0
}

IsRepeekFaceitLauncher(pageRect, element) {
    bounds := Buffer(16, 0)
    ComCall(43, element, "ptr", bounds)
    rightGap := NumGet(pageRect, 8, "int") - NumGet(bounds, 8, "int")
    bottomGap := NumGet(pageRect, 12, "int") - NumGet(bounds, 12, "int")
    width := NumGet(bounds, 8, "int") - NumGet(bounds, 0, "int")
    height := NumGet(bounds, 12, "int") - NumGet(bounds, 4, "int")
    ComCall(23, element, "ptr*", &label := 0)
    try name := label ? StrGet(label, "UTF-16") : ""
    finally DllCall("OleAut32\SysFreeString", "ptr", label)
    return name = "" && width >= 35 && width <= 70 && Abs(width - height) <= 2
        && rightGap >= 0 && rightGap <= 24 && bottomGap >= 0 && bottomGap <= 24
}

ReadRepeekToggle(control) {
    if !control
        return -1
    ComCall(16, control, "int", 10015, "ptr*", &pattern := 0)
    if !pattern
        return -1
    ComCall(4, ComValue(13, pattern, 1), "int*", &toggleState := 0)
    return toggleState
}

TurnOnRepeekToggle(control) {
    if ReadRepeekToggle(control) != 0
        return false
    ComCall(16, control, "int", 10015, "ptr*", &pattern := 0)
    if !pattern
        return false
    ComCall(3, ComValue(13, pattern, 1))
    return true
}

GetRepeekPopup(target, automation) {
    return FindVisibleControl(target.root, automation, "Repeek (formerly FACEIT Enhancer)", 50030, false, false, IsRepeekDocument)
}

WaitForRepeekPopup(target, automation, budget, requireGeneral := false) {
    deadline := A_TickCount + budget
    loop {
        if !WinActive(target.id)
            return 0
        try {
            popup := GetRepeekPopup(target, automation)
            if popup && (!requireGeneral || FindVisibleControl(popup, automation, "General", 50000))
                return popup
        }
        if A_TickCount >= deadline
            return 0
        Sleep(90)
    }
}

SameRepeekElement(automation, first, second) {
    if !first || !second
        return false
    try {
        ComCall(3, automation, "ptr", first, "ptr", second, "int*", &same := 0)
        return !!same
    } catch {
        return false
    }
}

IsSelectedRepeekBrowserTab(rootTop, element) {
    bounds := Buffer(16, 0)
    ComCall(43, element, "ptr", bounds)
    if NumGet(bounds, 4, "int") < rootTop || NumGet(bounds, 4, "int") - rootTop > 85
        return false
    ComCall(16, element, "int", 10010, "ptr*", &selection := 0)
    if !selection
        return false
    ComCall(6, ComValue(13, selection, 1), "int*", &selected := 0)
    return !!selected
}

SelectedRepeekBrowserTab(target, automation) {
    if !WinActive(target.id)
        return 0
    try {
        bounds := Buffer(16, 0)
        ComCall(43, target.root, "ptr", bounds)
        return FindVisibleControl(target.root, automation, "", 50019, false, false,
            IsSelectedRepeekBrowserTab.Bind(NumGet(bounds, 4, "int")))
    } catch {
        return 0
    }
}

OwnsSelectedRepeekTab(target, automation, tab) {
    return SameRepeekElement(automation, tab, SelectedRepeekBrowserTab(target, automation))
}

OpenRepeekWorkTab(target, automation) {
    oldTab := SelectedRepeekBrowserTab(target, automation)
    if !oldTab
        return 0
    Send("^t")
    deadline := A_TickCount + 850
    while A_TickCount < deadline {
        if !WinActive(target.id)
            return 0
        tab := SelectedRepeekBrowserTab(target, automation)
        if tab && !SameRepeekElement(automation, oldTab, tab) {
            address := ReadAddress(target.root, automation)
            if address = "" || address == "chrome://newtab" || address == "chrome://newtab/"
                return tab
            return 0
        }
        Sleep(70)
    }
    return 0
}

NavigateRepeekWorkTab(target, automation, tab, url) {
    if !OwnsSelectedRepeekTab(target, automation, tab)
        return false
    Send("^l")
    if !OwnsSelectedRepeekTab(target, automation, tab)
        return false
    SendText(url)
    Send("{Enter}")
    return true
}

EnsureRepeekSection(target, automation, section, description, readOnly) {
    popup := GetRepeekPopup(target, automation)
    if !popup || !WinActive(target.id)
        return 0
    if !FindVisibleControl(popup, automation, description, 50020, false) {
        if !InvokeRepeekControl(FindVisibleControl(popup, automation, section, 50000))
            return 0
    }
    changed := false
    deadline := A_TickCount + 2200
    loop {
        if !WinActive(target.id)
            return 0
        try {
            popup := GetRepeekPopup(target, automation)
            if popup && FindVisibleControl(popup, automation, description, 50020, false) {
                control := FindVisibleControl(popup, automation, "Enabled", 50000)
                state := ReadRepeekToggle(control)
                if state = 1
                    return changed ? 2 : 1
                if state = 0 && readOnly
                    return 3
                if state = 0 && !changed {
                    if !TurnOnRepeekToggle(control)
                        return 0
                    changed := true
                }
            }
        }
        if A_TickCount >= deadline
            return 0
        Sleep(90)
    }
}

IsRepeekEnableSwitch(element) {
    ComCall(29, element, "ptr*", &propertyText := 0) ; CurrentAutomationId
    if !propertyText
        return false
    try return StrGet(propertyText, "UTF-16") == "enableToggle"
    finally DllCall("OleAut32\SysFreeString", "ptr", propertyText)
}

EnableRepeekInChrome(target, automation, tab) {
    detailUrl := "chrome://extensions/?id=mokknliiomknodkdmpcellamkopbdmao"
    if !NavigateRepeekWorkTab(target, automation, tab, detailUrl)
        return 36
    changed := false
    deadline := A_TickCount + 3600
    loop {
        if !OwnsSelectedRepeekTab(target, automation, tab)
            return 36
        try {
            address := ReadAddress(target.root, automation)
            if address == "chrome://extensions" || address == "chrome://extensions/" {
                ; The exact details URL redirects here when the extension is absent.
                if !changed && FindVisibleControl(target.root, automation, "Extensions", 50020, false)
                    return 31
            }
            if address == detailUrl && FindVisibleControl(target.root, automation, "Repeek (formerly FACEIT Enhancer)", 50020, false) {
                control := FindVisibleControl(target.root, automation, "", 50000, true, false, IsRepeekEnableSwitch)
                state := ReadRepeekToggle(control)
                if state = 1
                    return 0
                if state = 0 && !changed {
                    if !TurnOnRepeekToggle(control)
                        return 36
                    changed := true
                }
            }
        }
        if A_TickCount >= deadline
            return changed ? 36 : 31
        Sleep(110)
    }
}

WaitForRepeekInstallation(target, automation, tab, stageFile) {
    storePath := "chromewebstore.google.com/detail/repeek-formerly-faceit-en/mokknliiomknodkdmpcellamkopbdmao"
    if !NavigateRepeekWorkTab(target, automation, tab, "https://" storePath)
        return 38
    if stageFile != ""
        try FileAppend("waiting_for_chrome_approval", stageFile, "UTF-8-RAW")
    ; Installation approval is manual. No simulated clicks or keystrokes at the
    ; browser permission prompt, and no settings changes merely because it vanished.
    deadline := A_TickCount + 55000
    clicked := false
    listingSeen := false
    while A_TickCount < deadline {
        try {
            if OwnsSelectedRepeekTab(target, automation, tab) {
                address := ReadAddress(target.root, automation)
                if address == storePath || address == "https://" storePath {
                    listingSeen := true
                    if FindVisibleControl(target.root, automation, "Remove from Chrome", 50000, false)
                        return 0
                    if !clicked {
                        add := FindVisibleControl(target.root, automation, "Add to Chrome", 50000)
                        if add && ReadAddress(target.root, automation) == address && OwnsSelectedRepeekTab(target, automation, tab)
                            clicked := InvokeRepeekControl(add)
                    }
                }
            }
        } catch {
            ; Chrome can briefly replace its accessibility tree during installation.
        }
        Sleep(220)
    }
    return listingSeen ? 37 : 38
}

OpenRepeekSettingsTab(target, automation, tab, budget := 2400) {
    settingsUrl := "chrome-extension://mokknliiomknodkdmpcellamkopbdmao/popup/index.html"
    if !NavigateRepeekWorkTab(target, automation, tab, settingsUrl)
        return 0
    popup := WaitForRepeekPopup(target, automation, budget, true)
    return popup && OwnsSelectedRepeekTab(target, automation, tab)
        && ReadAddress(target.root, automation) == settingsUrl ? popup : 0
}

RepeekTabStillPresent(target, automation, tab) {
    ; After Ctrl+W, verify that the original tab item is gone, not just unselected.
    ; Use all tab items, including those scrolled off the tab strip.
    conditionValue := Buffer(24, 0)
    NumPut("ushort", 3, conditionValue)
    NumPut("int", 50019, conditionValue, 8)
    ComCall(23, automation, "int", 30003, "ptr", conditionValue, "ptr*", &condition := 0)
    ComCall(6, target.root, "int", 4, "ptr", ComValue(13, condition, 1), "ptr*", &matches := 0)
    elements := ComValue(13, matches, 1)
    ComCall(3, elements, "int*", &count := 0)
    if count = 0
        return true
    Loop count {
        ComCall(4, elements, "int", A_Index - 1, "ptr*", &candidate := 0)
        if SameRepeekElement(automation, tab, ComValue(13, candidate, 1))
            return true
    }
    return false
}

CloseVerifiedRepeekSettingsTab(target, automation, tab, document) {
    url := "chrome-extension://mokknliiomknodkdmpcellamkopbdmao/popup/index.html"
    try {
        if !OwnsSelectedRepeekTab(target, automation, tab) || ReadAddress(target.root, automation) != url
            return false
        if !SameRepeekElement(automation, document, GetRepeekPopup(target, automation))
            return false
        if !OwnsSelectedRepeekTab(target, automation, tab) || ReadAddress(target.root, automation) != url
            return false
        Send("^w")
        deadline := A_TickCount + 950
        while A_TickCount < deadline {
            if !WinActive(target.id)
                return false
            selected := SelectedRepeekBrowserTab(target, automation)
            if selected && !SameRepeekElement(automation, tab, selected) && ReadAddress(target.root, automation) != url
                && !RepeekTabStillPresent(target, automation, tab)
                return true
            Sleep(90)
        }
    }
    return false
}

ConfigureRepeek(chromePath, probe := false, stageFile := "") {
    automation := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
    deadline := A_TickCount + 9500
    openedFaceit := false
    while A_TickCount < deadline {
        candidates := []
        chromeWindows := []
        for windowId in WinGetList("ahk_exe chrome.exe") {
            if StrLower(WinGetProcessPath(windowId)) != StrLower(chromePath)
                continue
            ComCall(6, automation, "ptr", windowId, "ptr*", &rootPtr := 0)
            root := ComValue(13, rootPtr, 1)
            chromeWindows.Push({id: windowId, root: root})
            if RegExMatch(ReadAddress(root, automation), "i)^(?:https://)?(?:www\.)?faceit\.com(?:/|$)")
                candidates.Push({id: windowId, root: root})
        }
        if candidates.Length > 1
            return 35
        if candidates.Length = 1
            break
        if chromeWindows.Length = 1 && !probe {
            candidates := chromeWindows
            break
        }
        if chromeWindows.Length > 1
            return 35
        if !openedFaceit && !probe {
            Run('"' chromePath '" "https://www.faceit.com/en/matchmaking"')
            openedFaceit := true
        }
        Sleep(250)
    }
    if candidates.Length != 1
        return 35
    target := candidates[1]
    WinActivate(target.id)
    if !WinWaitActive(target.id,, 2)
        return 35
    root := target.root
    popupName := "Repeek (formerly FACEIT Enhancer)"
    openedSettings := 0
    workTab := 0
    verifiedPopup := GetRepeekPopup(target, automation)
    if !verifiedPopup {
        launcher := FindVisibleControl(root, automation, popupName, 50000, true, true)
        if !launcher && InvokeRepeekControl(FindVisibleControl(root, automation, "Extensions", 50000)) {
            menuDeadline := A_TickCount + 420
            while !launcher && WinActive(target.id) && A_TickCount < menuDeadline {
                launcher := FindVisibleControl(root, automation, popupName, 50000, true, true)
                if !launcher
                    Sleep(75)
            }
        }
        if launcher && InvokeRepeekControl(launcher)
            verifiedPopup := WaitForRepeekPopup(target, automation, 1050)
    }
    if !verifiedPopup && RegExMatch(ReadAddress(root, automation), "i)^(?:https://)?(?:www\.)?faceit\.com(?:/|$)") {
        pageRect := Buffer(16, 0)
        ComCall(43, root, "ptr", pageRect)
        if InvokeRepeekControl(FindVisibleControl(root, automation, "", 50000, true, false, IsRepeekFaceitLauncher.Bind(pageRect)))
            verifiedPopup := WaitForRepeekPopup(target, automation, 1050)
    }
    if !verifiedPopup {
        if probe
            return 31
        workTab := OpenRepeekWorkTab(target, automation)
        if !workTab
            return 36
        openedSettings := OpenRepeekSettingsTab(target, automation, workTab)
        if !openedSettings {
            enabled := EnableRepeekInChrome(target, automation, workTab)
            if enabled = 31 {
                installed := WaitForRepeekInstallation(target, automation, workTab, stageFile)
                if installed != 0
                    return installed
            } else if enabled != 0 {
                return enabled
            }
            openedSettings := OpenRepeekSettingsTab(target, automation, workTab, 5000)
            if !openedSettings
                return 39
        }
    }
    general := EnsureRepeekSection(target, automation, "General", "Enable or disable the extension.", probe)
    if !general
        return 32
    matchReady := EnsureRepeekSection(target, automation, "Match Ready", "Automatically accept match ready dialogs.", probe)
    if !matchReady
        return 33
    if !probe && (general = 2 || matchReady = 2) {
        ; If a write occurred, read both back without toggling anything again.
        if EnsureRepeekSection(target, automation, "General", "Enable or disable the extension.", true) != 1
            return 32
        if EnsureRepeekSection(target, automation, "Match Ready", "Automatically accept match ready dialogs.", true) != 1
            return 33
    }
    if openedSettings
        return CloseVerifiedRepeekSettingsTab(target, automation, workTab, openedSettings) ? 41 : 40
    return 0
}

WatchWebLogfcHost()

if A_Args.Length >= 2 && A_Args[1] = "rdyrepeek" {
    try ExitApp(ConfigureRepeek(A_Args[2], A_Args.Length = 3 && A_Args[3] = "probe", A_Args.Length = 3 && A_Args[3] != "probe" ? A_Args[3] : ""))
    catch
        ExitApp(34)
}

if A_Args.Length = 3 && A_Args[1] = "verify_anticheat" {
    try ExitApp(ReadAntiCheatSession(A_Args[2], A_Args[3]))
    catch
        ExitApp(17)
}

if A_Args.Length = 5 && (A_Args[1] = "verify_website" || A_Args[1] = "verify_existing_website") {
    try ExitApp(WaitForWebsiteAccount(A_Args[2], A_Args[3], A_Args[4], Integer(A_Args[5]), A_Args[1] = "verify_existing_website"))
    catch
        ExitApp(17)
}

if A_Args.Length = 4 && A_Args[1] = "continue_anticheat" {
    try ExitApp(ContinueAntiCheat(A_Args[2], A_Args[3], A_Args[4]))
    catch
        ExitApp(17)
}

if A_Args.Length >= 3 && (A_Args[1] = "open" || A_Args[1] = "probe") {
    try ExitApp(OpenOfficialSignIn(A_Args[2], A_Args[3], A_Args[1] = "probe") ? 0 : 16)
    catch
        ExitApp(17)
}

stage := "read_input"
try {
    input := FileOpen("*", "r", "UTF-8")
    if !IsObject(input)
        ExitApp(10)
    login := RTrim(input.ReadLine(), "`r`n")
    password := RTrim(input.ReadLine(), "`r`n")
    input.Close()
    if (login = "" || password = "")
        ExitApp(11)
    if A_Args.Length = 3 && A_Args[1] = "submit_website" {
        stage := "submit_website"
        excluded := A_Args[3]
        for existingLoginWindow in WinGetList("FACEIT Connect ahk_exe chrome.exe")
            excluded .= "," existingLoginWindow
        if !OpenOfficialSignIn("website", A_Args[2], false, excluded)
            ExitApp(16)
        ExitApp(SubmitWebsiteForm(A_Args[2], excluded, login, password))
    }
    stage := "wait_for_faceit_window"
    if !WinWaitActive("FACEIT",, 20)
        ExitApp(12)
    title := WinGetTitle("A")
    if !InStr(title, "FACEIT", false)
        ExitApp(13)
    Sleep(300)
    stage := "type_login"
    Send("^a")
    SendText(login)
    Send("{Tab}")
    Sleep(120)
    Send("^a")
    SendText(password)
    Sleep(120)
    stage := "submit_login"
    Send("{Enter}")
    login := ""
    password := ""
    ExitApp(0)
} catch {
    try {
        status := FileOpen("*", "w", "UTF-8")
        if IsObject(status) {
            status.Write(stage)
            status.Close()
        }
    }
    ExitApp(14)
}
'@
    if($ReadOnlyProbe){
        $source=$source.Replace('#SingleInstance Force','#SingleInstance Off')
    }
    [IO.File]::WriteAllText($path,$source,(New-Object Text.UTF8Encoding($false)))
    return $path
}

function Get-FaceitLoginStartUri {
    param([ValidateSet('website','anticheat')][string]$Purpose='website')
    if($Purpose -eq 'website'){return 'https://www.faceit.com/en'}
    return $null
}

function Invoke-FaceitCredentialTyping {
    param($Credential,[string]$Purpose='website',[Parameter(Mandatory=$true)][ref]$Stage,[string]$AntiCheatPath,[string]$ExpectedAccount,[string]$LogfcChrome,[string]$LogfcExcluded,[string]$ExpectedWebsiteAccount,[switch]$WebAction,[ref]$LogfcDetail)
    $Stage.Value='runtime_check'
    $runtime=Get-FaceitPortableRuntimePath
    if(-not(Test-Path -LiteralPath $runtime -PathType Leaf)){
        if($ExpectedAccount -or $WebAction){
            Write-Log 'FACEIT anticheat: portable AutoHotkey is unavailable. Use Download + Verify Portable Runtime in Settings.' 'WARN'
            return $false
        }
        $choice=[System.Windows.Forms.MessageBox]::Show('The verified portable AutoHotkey v2 runtime is not prepared. Download and verify it from the official source now?','CafeLauncher FACEIT','YesNo','Question')
        if($choice -ne [System.Windows.Forms.DialogResult]::Yes){return $false}
        $Stage.Value='runtime_install'
        $runtime=Install-FaceitPortableRuntime
    }
    $Stage.Value='prepare_helper'
    $helper=Get-FaceitLoginHelperPath
    $loginUri=Get-FaceitLoginStartUri -Purpose $Purpose
    $targetPath=$AntiCheatPath
    $existingChromeWindows='existing'
    if($LogfcChrome){
        $targetPath=$LogfcChrome
        $existingChromeWindows=$LogfcExcluded
    }elseif($loginUri){
        $Stage.Value='start_official_page'
        $chrome=Get-ChromePath
        $targetPath=$chrome
        if($chrome){
            $existingChromeWindows=(@('existing')+@(Get-Process chrome -ErrorAction SilentlyContinue | ForEach-Object {$_.MainWindowHandle.ToInt64()} | Where-Object {$_})) -join ','
            Start-Process -FilePath $chrome -ArgumentList ('--new-window '+$loginUri)
        }
        else{Start-Process $loginUri}
        $manualInstruction='In the FACEIT homepage, click its Log in button.'
    }else{
        $manualInstruction='If Anti-Cheat is signed out, click Login with FACEIT in the app.'
    }
    $opened=$false
    $automaticWebsite=$Purpose -eq 'website' -and [bool]$targetPath
    if($automaticWebsite -and $ExpectedWebsiteAccount){
        $Stage.Value='check_website_session'
        $sessionResult=Get-FaceitWebsiteSessionResult -Runtime $runtime -Helper $helper -Chrome $targetPath -Excluded $existingChromeWindows -Expected $ExpectedWebsiteAccount -WaitMs 3500
        if($sessionResult -eq 0){
            Write-Log 'FACEIT website: already signed in as the expected profile account.'
            return $true
        }
        if($sessionResult -eq 21){
            $Stage.Value='website_account_mismatch'
            throw 'FACEIT is signed in as a different account.'
        }
    }
    $accountChrome=if($ExpectedAccount){Get-ChromePath}
    $continueAccount=$ExpectedAccount -and $accountChrome -and $targetPath
    if($targetPath -and -not $automaticWebsite){
        $Stage.Value='open_official_sign_in'
        $arguments='/ErrorStdOut "'+$helper+'" open '+$Purpose+' "'+$targetPath+'"'
        if($continueAccount){
            $arguments='/ErrorStdOut "'+$helper+'" continue_anticheat "'+$targetPath+'" "'+$accountChrome+'" "'+$ExpectedAccount+'"'
        }
        $opening=Start-Process -FilePath $runtime -ArgumentList $arguments -WindowStyle Hidden -PassThru -ErrorAction Stop
        try{
            if($opening.WaitForExit($(if($continueAccount){35000}else{10000}))){
                $opened=if($continueAccount){$opening.ExitCode -eq 22}else{$opening.ExitCode -eq 0}
                $result=switch($opening.ExitCode){
                    0 {if($continueAccount){'clicked Continue as '+$ExpectedAccount}else{'invoked the official button'}}
                    16 {'could not find one visible, usable button'}
                    17 {'could not initialize Windows UI Automation'}
                    20 {'could not verify a fresh account chooser with the expected account'}
                    21 {'stopped because FACEIT offered a different account'}
                    22 {'verified the expected profile account, Logout, and Connected'}
                    23 {'already signed in, but could not verify the expected profile account'}
                    24 {'could not confirm Connected for the expected profile account'}
                    default {'stopped unexpectedly'}
                }
                Write-Log ("FACEIT {0}: {1} (button helper exit {2})." -f $Purpose,$result,$opening.ExitCode)
                if($LogfcDetail -and $continueAccount){
                    $LogfcDetail.Value="FACEIT Anti-Cheat: $result."
                }
                if(-not $WebAction -and $continueAccount -and $opening.ExitCode -eq 21){
                    [void][System.Windows.Forms.MessageBox]::Show("FACEIT is offering a different account. The selected profile expects $ExpectedAccount. Anti-Cheat sign-in stopped.",'FACEIT account mismatch','OK','Warning')
                }
                if(-not $WebAction -and $continueAccount -and $opening.ExitCode -eq 23){
                    [void][System.Windows.Forms.MessageBox]::Show("FACEIT Anti-Cheat is already signed in, but CafeLauncher could not verify $ExpectedAccount. Check the account in Anti-Cheat.",'FACEIT account unverified','OK','Warning')
                }
            }else{
                $opening.Kill()
                Write-Log ("FACEIT {0} login button helper timed out." -f $Purpose) 'WARN'
            }
        }finally{$opening.Dispose()}
    }elseif(-not $automaticWebsite){
        Write-Log ("FACEIT {0} login button helper has no supported target." -f $Purpose)
    }
    if($ExpectedAccount){
        if(-not $continueAccount){Write-Log 'FACEIT anticheat: automatic account selection requires Chrome.' 'WARN'}
        return [bool]($continueAccount -and $opened)
    }
    if($Purpose -eq 'website' -and -not $automaticWebsite){
        if($WebAction){return $false}
        [void][System.Windows.Forms.MessageBox]::Show("$manualInstruction Continue sign-in in Chrome.",'CafeLauncher FACEIT','OK','Information')
        return $false
    }
    if(-not $automaticWebsite){
        $instruction=if($opened){'CafeLauncher clicked the official Log in button.'}else{$manualInstruction}
        $message="$instruction Wait for the official accounts.faceit.com sign-in page. If already signed in, the wrong account is shown, or a challenge is open, cancel and continue in FACEIT. Otherwise, verify the address bar shows exactly accounts.faceit.com, focus the email or username field, then choose OK. CafeLauncher will type the selected profile's saved login and submit. CAPTCHA and 2FA remain manual."
        $Stage.Value='await_user_ready'
        $choice=[System.Windows.Forms.MessageBox]::Show($message,'CafeLauncher FACEIT','OKCancel','Information')
        if($choice -ne [System.Windows.Forms.DialogResult]::OK){return $false}
    }
    $Stage.Value='prepare_helper'
    $start=New-Object Diagnostics.ProcessStartInfo
    $start.FileName=$runtime
    $start.Arguments='/ErrorStdOut "'+$helper+'"'
    if($automaticWebsite){$start.Arguments+=' submit_website "'+$targetPath+'" "'+$existingChromeWindows+'"'}
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardInput=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process
    $process.StartInfo=$start
    try{
        $Stage.Value='start_helper'
        if(-not $process.Start()){throw 'AutoHotkey helper did not start.'}
        $stdoutTask=$process.StandardOutput.ReadToEndAsync()
        $stderrTask=$process.StandardError.ReadToEndAsync()
        $inputStream=$process.StandardInput.BaseStream
        foreach($secret in @($Credential.Login,$Credential.Password)){
            $bytes=[Text.Encoding]::UTF8.GetBytes([string]$secret + "`n")
            try{$inputStream.Write($bytes,0,$bytes.Length)}
            finally{[Array]::Clear($bytes,0,$bytes.Length)}
        }
        $inputStream.Close()
        $Stage.Value='wait_helper'
        if(-not $process.WaitForExit(25000)){$process.Kill();$Stage.Value='helper_timeout';throw 'FACEIT login helper timed out.'}
        if($process.ExitCode -ne 0){
            if($process.ExitCode -eq 16 -and $automaticWebsite -and $ExpectedWebsiteAccount){
                $sessionResult=Get-FaceitWebsiteSessionResult -Runtime $runtime -Helper $helper -Chrome $targetPath -Excluded $existingChromeWindows -Expected $ExpectedWebsiteAccount -WaitMs 2500
                if($sessionResult -eq 0){
                    Write-Log 'FACEIT website: already signed in as the expected profile account.'
                    return $true
                }
                if($sessionResult -eq 21){
                    $Stage.Value='website_account_mismatch'
                    throw 'FACEIT is signed in as a different account.'
                }
            }
            $helperErrorStage=[string]$stdoutTask.Result
            $stageCode=switch([int]$process.ExitCode){
                10 {'helper_stdin_unavailable'}
                11 {'helper_credentials_empty'}
                12 {'faceit_tab_not_active'}
                13 {'faceit_window_title_unexpected'}
                14 {'helper_internal_error'}
                16 {'website_login_button_unavailable'}
                18 {'website_form_unverified'}
                19 {'website_submit_unavailable'}
                default {'helper_failed'}
            }
            if([int]$process.ExitCode -eq 14 -and $helperErrorStage -match '^(read_input|wait_for_faceit_window|type_login|submit_login|submit_website)$'){$stageCode='helper_internal_error_'+$helperErrorStage}
            $Stage.Value=$stageCode
            throw 'The FACEIT page did not pass the helper safety checks.'
        }
        Write-Log ("FACEIT {0}: submitted the sign-in form. Check FACEIT for the result or a verification prompt." -f $Purpose)
        if($automaticWebsite){return $true}
        $Stage.Value='submitted'
        [void][System.Windows.Forms.MessageBox]::Show('FACEIT sign-in was submitted. Check the browser and confirm the visible account name yourself. Complete any CAPTCHA or 2FA manually. CafeLauncher cannot confirm that FACEIT or Anti-Cheat accepted the sign-in.','CafeLauncher FACEIT','OK','Information')
        return $true
    }finally{
        if($process){$process.Dispose()}
        $Credential.Login=''
        $Credential.Password=''
    }
}

function Invoke-FaceitProfileLogin {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[ValidateSet('website','anticheat')][string]$Purpose='website',[string]$AntiCheatPath,[switch]$WebAction,[ref]$LogfcDetail)
    if(-not(Test-FaceitAutomationEnabled)){return $false}
    $settings=Get-FaceitAutomationSettings
    if(($Purpose -eq 'website' -and -not [bool]$settings.WebsiteAutoLogin) -or ($Purpose -eq 'anticheat' -and -not [bool]$settings.AntiCheatAutoLogin)){return $false}
    $credential=$null
    $stage='load_credential'
    try{
        if($Purpose -eq 'anticheat'){
            $expected=Get-FaceitExpectedAccount -ProfileName $ProfileName
            if(-not $expected){
                Write-Log ("FACEIT anticheat: set the expected FACEIT name for {0} in Settings to enable automatic sign-in." -f $ProfileName)
                return $false
            }
            $typingParams=@{Purpose=$Purpose;Stage=([ref]$stage);AntiCheatPath=$AntiCheatPath;ExpectedAccount=$expected;WebAction=$WebAction}
            if($PSBoundParameters.ContainsKey("LogfcDetail")){$typingParams.LogfcDetail=$LogfcDetail}
            return (Invoke-FaceitCredentialTyping @typingParams)
        }
        $credential=Get-FaceitCredentialRecord -ProfileName $ProfileName
        if($null -eq $credential){
            $stage='credential_missing'
            [void][System.Windows.Forms.MessageBox]::Show(('No FACEIT credentials are saved for '+$ProfileName+'. Add them in Settings.'),'CafeLauncher FACEIT','OK','Warning')
            return $false
        }
        $expectedWebsite=Get-FaceitExpectedAccount -ProfileName $ProfileName
        return (Invoke-FaceitCredentialTyping -Credential $credential -Purpose $Purpose -Stage ([ref]$stage) -AntiCheatPath $AntiCheatPath -ExpectedWebsiteAccount $expectedWebsite)
    }catch{
        $errorType=$_.Exception.GetType().Name
        Write-Log ('FACEIT '+$Purpose+' assistance failed for '+$ProfileName+' at stage '+$stage+' ('+$errorType+'); secret values were omitted.') 'WARN'
        if($Purpose -eq 'anticheat'){return $false}
        $nextStep=switch -Wildcard ($stage){
            'load_credential' {'Check that this profile credential decrypts under the current Windows user.'}
            'runtime_check' {'Open Device Settings and use Download + Verify Portable Runtime, then retry.'}
            'runtime_install' {'Check the network and official AutoHotkey checksum source, then retry runtime setup.'}
            'start_official_page' {'Check that Chrome or the default browser can open the FACEIT homepage.'}
            'open_official_sign_in' {'Click the official Log in button in FACEIT to continue manually.'}
            'await_user_ready' {'Return to the FACEIT sign-in page and choose OK only after its login form is ready.'}
            'prepare_helper' {'Retry after closing and reopening CafeLauncher.'}
            'start_helper' {'Retry the login assistance; if it repeats, include this stage and error type when reporting it.'}
            'wait_helper' {'Keep the FACEIT login tab open, active, and focused while the helper waits.'}
            'helper_timeout' {'Activate the intended FACEIT sign-in tab and retry.'}
            'faceit_tab_not_active' {'Bring the FACEIT sign-in tab to the front and retry.'}
            'faceit_window_title_unexpected' {'Open the official FACEIT sign-in page in a browser tab whose title includes FACEIT, then retry.'}
            'helper_stdin_unavailable' {'Restart CafeLauncher and retry; the helper could not read its private input channel.'}
            'helper_credentials_empty' {'Resave this profile credential in Settings and retry.'}
            'helper_internal_error' {'The helper stopped unexpectedly. Retry once; if it repeats, report the stage and error type.'}
            'website_form_unverified' {'Open the official FACEIT sign-in form and continue in Chrome.'}
            'website_login_button_unavailable' {'Click Log in on the FACEIT homepage and continue in Chrome.'}
            'website_account_mismatch' {"The FACEIT sidebar shows a different account. $ProfileName expects $expectedWebsite. Check your account in Chrome."}
            'website_submit_unavailable' {'Check the form in Chrome. Click Log in if it is available, or complete the verification FACEIT shows.'}
            'helper_internal_error_type_login' {'Check that the official login form is still open and its email or username field was focused before choosing OK.'}
            'helper_internal_error_submit_login' {'Check the browser for a FACEIT response or challenge. Sign-in success still needs your confirmation.'}
            'helper_internal_error_submit_website' {'Continue in the official Chrome form. Some fields may already be filled. Check for a response or verification prompt before retrying.'}
            'helper_internal_error_*' {'The AutoHotkey helper stopped at this step. Retry once and report the stage and error type if it repeats.'}
            default {'Retry once and report this stage and error type if it repeats.'}
        }
        [void][System.Windows.Forms.MessageBox]::Show(('FACEIT '+$Purpose+' assistance stopped at stage: '+$stage+'. '+$nextStep+' Secret values were not written to the log.'),'CafeLauncher FACEIT','OK','Warning')
        return $false
    }finally{
        if($credential){$credential.Login='';$credential.Password=''}
    }
}

$script:FaceitLogfcRunning=$false

function Get-FaceitWebsiteSessionResult {
    param([string]$Runtime,[string]$Helper,[string]$Chrome,[string]$Excluded,[string]$Expected,[int]$WaitMs,[switch]$ExistingOnly)
    $mode=if($ExistingOnly){'verify_existing_website'}else{'verify_website'}
    $arguments='/ErrorStdOut "'+$Helper+'" '+$mode+' "'+$Chrome+'" "'+$Excluded+'" "'+$Expected+'" '+$WaitMs
    $worker=Start-Process -FilePath $Runtime -ArgumentList $arguments -WindowStyle Hidden -PassThru -ErrorAction Stop
    try{
        if(-not $worker.WaitForExit($WaitMs+5000)){
            $worker.Kill()
            return 20
        }
        return $worker.ExitCode
    }finally{$worker.Dispose()}
}

function Start-FaceitLogfc {
    param([string]$ProfileName,[System.Windows.Forms.Button]$Button,[switch]$WebAction,[ref]$DoAllReason)
    if($DoAllReason){$DoAllReason.Value='faceit_setup'}
    $status='FAILED'
    $result='Another logFc run is active.'
    if($script:FaceitLogfcRunning){
        if($WebAction){return (New-CafeWebProfileActionEnvelope -State 'SKIPPED' -Summary $result -Steps @())}
        return
    }
    $lock=[Threading.Mutex]::new($false,'Local\CafeLauncher.FaceitLogfc')
    try{$locked=$lock.WaitOne(0)}catch [Threading.AbandonedMutexException]{$locked=$true}
    if(-not $locked){
        $lock.Dispose()
        if($WebAction){return (New-CafeWebProfileActionEnvelope -State 'SKIPPED' -Summary $result -Steps @())}
        return
    }
    $script:FaceitLogfcRunning=$true
    $credential=$null
    $result='Stopped'
    $stage='setup'
    $steps=New-Object 'System.Collections.Generic.List[object]'
    try{
        $settings=Get-FaceitAutomationSettings
        if(-not(Test-FaceitAutomationEnabled) -or -not $settings.WebsiteAutoLogin -or -not $settings.AntiCheatAutoLogin){
            throw 'Enable both FACEIT login options in CafeLauncher Home PC Settings.'
        }
        $expected=Get-FaceitExpectedAccount -ProfileName $ProfileName
        if(-not $expected){throw 'Save the expected FACEIT name for this profile in CafeLauncher Settings.'}
        $chrome=Get-ChromePath
        $runtime=Get-FaceitPortableRuntimePath
        if(-not $chrome){throw 'Chrome is required for logFc.'}
        if(-not(Test-Path -LiteralPath $runtime -PathType Leaf)){throw 'Download and verify Portable AutoHotkey in CafeLauncher Settings.'}
        $helper=Get-FaceitLoginHelperPath
        $excluded=(@('existing')+@(Get-Process chrome -ErrorAction SilentlyContinue | ForEach-Object {$_.MainWindowHandle.ToInt64()} | Where-Object {$_})) -join ','
        if($Button){$Button.Text='Opening FACEIT';$Button.Refresh()}
        if($WebAction){Start-CafeWebProgressStage -Name 'FACEIT website' -Detail 'Opening Chrome and checking the selected profile account.'}
        $stage='open_website'
        if($DoAllReason){$DoAllReason.Value='faceit_website_unverified'}
        if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate}
        Start-Process -FilePath $chrome -ArgumentList ('--new-window '+(Get-FaceitLoginStartUri -Purpose website)) -ErrorAction Stop
        $stage='check_website'
        $check=Get-FaceitWebsiteSessionResult -Runtime $runtime -Helper $helper -Chrome $chrome -Excluded $excluded -Expected $expected -WaitMs 4500
        if($check -eq 20){
            if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate -ChangesMayExist}
            $credential=Get-FaceitCredentialRecord -ProfileName $ProfileName
            if($credential){
                if($Button){$Button.Text='Signing in';$Button.Refresh()}
                try{
                    [void](Invoke-FaceitCredentialTyping -Credential $credential -Purpose website -Stage ([ref]$stage) -LogfcChrome $chrome -LogfcExcluded $excluded -WebAction:$WebAction)
                }catch{
                    Write-Log ("logfc {0}: browser login helper stopped at {1}. Waiting for account verification." -f $ProfileName,$stage)
                }
            }
            if($Button){$Button.Text='Check Chrome';$Button.Refresh()}
            if($WebAction){Write-CafeWebProgress -Name 'FACEIT website' -Status 'RUNNING' -Detail 'Waiting for the expected account. Complete any FACEIT challenge or sign-in prompt in Chrome.'}
            Write-Log ("logfc {0}: waiting for the sidebar account. Complete any verification in Chrome." -f $ProfileName)
            $stage='verify_website'
            if($DoAllReason){Write-CafeHomeDoAllDetail 'waiting_faceit'}
            $check=Get-FaceitWebsiteSessionResult -Runtime $runtime -Helper $helper -Chrome $chrome -Excluded $excluded -Expected $expected -WaitMs 90000
        }
        if($check -eq 21){
            if($DoAllReason){$DoAllReason.Value='faceit_wrong_account'}
            $result='FACEIT is signed in as a different account. Anti-Cheat was not opened.'
            if(-not $WebAction){[void][System.Windows.Forms.MessageBox]::Show("FACEIT is signed in as a different account. $ProfileName expects $expected. Anti-Cheat was not opened.",'FACEIT account mismatch','OK','Warning')}
        }elseif($check -ne 0){
            $result='Could not verify the expected account in Chrome. Anti-Cheat was not opened.'
        }else{
            $detail='Verified the expected account in the bottom-left FACEIT sidebar.'
            [void]$steps.Add(@{name='FACEIT website';status='SUCCESS';detail=$detail})
            if($WebAction){Complete-CafeWebProgressStage -Name 'FACEIT website' -Status 'SUCCESS' -Detail $detail}
            Write-Log ("logfc {0}: verified the expected account in the FACEIT sidebar." -f $ProfileName)
            if($Button){$Button.Text='Opening Anti-Cheat';$Button.Refresh()}
            $stage='anticheat'
            if($DoAllReason){$DoAllReason.Value='faceit_ac_unverified'}
            if($WebAction){Start-CafeWebProgressStage -Name 'FACEIT Anti-Cheat' -Detail 'Checking the selected profile account and connection.'}
            $result='Could not verify the account and connection in FACEIT Anti-Cheat.'
            if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate -ChangesMayExist}
            if($DoAllReason){Write-CafeHomeDoAllDetail 'waiting_faceit_ac'}
            $continued=Start-FaceitAntiCheatForSelectedProfile -ProfileName $ProfileName -FromLogfc -WebAction:$WebAction -LogfcDetail ([ref]$result)
            if($continued){
                $status='COMPLETED'
                $result='Anti-Cheat connected as the expected profile account.'
            }
        }
    }catch{
        $result=if($stage -eq 'setup'){$_.Exception.Message}else{'logFc stopped. Check Chrome or FACEIT Anti-Cheat on this PC.'}
        Write-Log ("logfc {0}: stopped at {1} ({2})." -f $ProfileName,$stage,$_.Exception.GetType().Name) 'WARN'
    }finally{
        if($credential){$credential.Login='';$credential.Password=''}
        if($Button){
            $Button.Text='logfc'
            $Button.AccessibleDescription=$result
            $script:SelectedProfileHint.Text="$ProfileName logfc: $result"
        }
        Write-Log ("logfc {0}: {1}." -f $ProfileName,$result)
        $script:FaceitLogfcRunning=$false
        $lock.ReleaseMutex()
        $lock.Dispose()
    }
    if($WebAction){
        $stepName=switch($stage){'setup' {'Check local FACEIT settings'} 'anticheat' {'FACEIT Anti-Cheat'} default {'FACEIT website'}}
        $stepStatus=if($status -eq 'COMPLETED'){'SUCCESS'}else{'FAILED'}
        [void]$steps.Add(@{name=$stepName;status=$stepStatus;detail=$result})
        Complete-CafeWebProgressStage -Name $stepName -Status $stepStatus -Detail $result
        return (New-CafeWebProfileActionEnvelope -State $status -Summary $result -Steps $steps.ToArray())
    }
}

function Load-FaceitDeviceSettingsAtStartup {
    Load-FaceitDeviceSettings
}

Load-FaceitDeviceSettingsAtStartup

function Export-ProfileValues {
    param([string]$ProfileName)
    $p = $script:GamingProfiles[$ProfileName]
    if (-not $p) { throw "Unknown profile: $ProfileName" }
    $profileValues = [ordered]@{
        PointerSpeed=[int]$p.PointerSpeed; LogitechDPI=[int]$p.LogitechDPI; DisableAcceleration=[bool]$p.DisableAcceleration
        ApplyNvidia=[bool]$p.ApplyNvidia; Width=[int]$p.Width; Height=[int]$p.Height
        RefreshHz=[int]$p.RefreshHz; Vibrance=[int]$p.Vibrance; Hue=[int]$p.Hue; ScalingMode=[int]$p.ScalingMode
        VoicePushToTalkKey=$(if($p.Contains('VoicePushToTalkKey')){[string]$p['VoicePushToTalkKey']}else{''}); CfgDownloadUrl=[string]$p.CfgDownloadUrl
        LaunchApps=[bool]$p.LaunchApps; LaunchWebsiteEnabled=$(if($p.Contains('LaunchWebsiteEnabled')){[bool]$p['LaunchWebsiteEnabled']}else{$true}); LaunchWebsiteUrl=$(if($p.Contains('LaunchWebsiteUrl')){[string]$p['LaunchWebsiteUrl']}else{'https://metastack.gg/'})
    }
    Write-Output -NoEnumerate $profileValues
}

function Save-ProfileSettings {
    $settings = [ordered]@{}
    foreach ($name in @($script:GamingProfiles.Keys)) {
        $values = Export-ProfileValues -ProfileName $name
        if ($null -eq $values -or $values -isnot [System.Collections.IDictionary]) {
            throw "Cannot save ${name}: the profile exporter did not return a settings dictionary."
        }
        $snapshot = [ordered]@{}
        foreach ($key in @($values.Keys)) { $snapshot[$key] = $values[$key] }
        if($script:PendingSync[$name] -and $script:PendingCfgSensitivity.ContainsKey($name)){
            $snapshot['PendingCfgSensitivity']=[string]$script:PendingCfgSensitivity[$name]
        }
        if($script:PendingSync[$name] -and $script:PendingProfileCfgRestore.ContainsKey($name)){
            $snapshot['PendingProfileCfgRestore']=[string]$script:PendingProfileCfgRestore[$name]
        }
        if($script:PendingSync[$name] -and $script:CapturedCS2Convars.ContainsKey($name)){
            $snapshot['PendingCapturedCS2Convars']=$script:CapturedCS2Convars[$name]
        }
        if($script:PendingSync[$name] -and $script:CapturedCS2Binds.ContainsKey($name)){
            $snapshot['PendingCapturedCS2Binds']=$script:CapturedCS2Binds[$name]
        }
        if($script:GraphicsPresets.Contains($name)){
            $snapshot['GraphicsSettings']=$script:GraphicsPresets[$name]
        }
        $snapshot['SyncPending'] = [bool]$script:PendingSync[$name]
        if($script:BackendRevisions.ContainsKey($name)){$snapshot['BackendRevision']=[int]$script:BackendRevisions[$name]}
        if($script:PendingSync[$name]){$snapshot['PendingTarget']=$(if($script:PendingTarget.ContainsKey($name)){[string]$script:PendingTarget[$name]}else{'GitHubLegacy'})}
        if($script:VerifiedProfileState.ContainsKey($name)){
            $snapshot['GitHubVerifiedProfileSha']=[string]$script:VerifiedProfileState[$name].BlobSha
            $snapshot['GitHubVerifiedCommitSha']=[string]$script:VerifiedProfileState[$name].CommitSha
        }
        $settings[$name] = $snapshot
    }
    $dir = Split-Path -Parent $script:ProfileSettingsPath
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null }
    $tmp = Join-Path $dir ("profiles-{0}.tmp" -f [Guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::WriteAllText($tmp, ($settings | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $script:ProfileSettingsPath -Force -ErrorAction Stop
    } finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
    Write-Log "Profile settings saved locally: $script:ProfileSettingsPath"
}

$script:ProfileSettingsLoadTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Local profile settings load' -Group Startup
try {
    Load-ProfileSettings
    Complete-CafeTimingOperation -Id $script:ProfileSettingsLoadTimingId -Outcome 'Success'
} catch {
    Complete-CafeTimingOperation -Id $script:ProfileSettingsLoadTimingId -Outcome 'Failed'
    throw
}

function Add-CafeCacheBust {
    param([Parameter(Mandatory=$true)][string]$Uri)
    $separator=if($Uri.Contains('?')){'&'}else{'?'}
    return ($Uri+$separator+'fresh='+[guid]::NewGuid().ToString('N'))
}

function Get-GitHubJsonFromContentsApi {
    param(
        [Parameter(Mandatory=$true)][string]$Repo,
        [Parameter(Mandatory=$true)][string]$Branch,
        [Parameter(Mandatory=$true)][string]$Path,
        [int64]$MaxBytes=65536,
        [ValidateSet('Startup','Later')][string]$TimingGroup='Later',
        [switch]$IncludeMetadata
    )
    if($Path -notmatch '^(profiles|graphics)/[A-Za-z0-9_-]+\.json$' -or $MaxBytes -lt 1 -or $MaxBytes -gt 1048576){
        throw 'GitHub JSON path or size limit is invalid.'
    }
    $encodedBranch=[Uri]::EscapeDataString($Branch)
    $encodedPath=(($Path -split '/')|ForEach-Object{[Uri]::EscapeDataString($_)}) -join '/'
    $url="https://api.github.com/repos/$Repo/contents/${encodedPath}?ref=$encodedBranch"
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $headers=@{
        Accept='application/vnd.github+json'
        'User-Agent'='CafeLauncher-ProfileRefresh'
        'X-GitHub-Api-Version'='2022-11-28'
        'Cache-Control'='no-cache'
        Pragma='no-cache'
    }
    $profileName=[IO.Path]::GetFileNameWithoutExtension($Path)
    $file = Invoke-CafeGitHubRestMethod -Uri (Add-CafeCacheBust -Uri $url) -Method Get -Headers $headers -TimeoutSec 12 -MaximumRedirection 0 `
        -TimingName ('Profile content '+$profileName) -TimingGroup $TimingGroup
    if($file.type -ne 'file' -or $file.path -cne $Path -or
       $file.encoding -ne 'base64' -or [string]$file.sha -notmatch '^[a-fA-F0-9]{40}$' -or
       [string]::IsNullOrWhiteSpace([string]$file.content) -or [int64]$file.size -gt $MaxBytes){
        throw "GitHub returned invalid file metadata for $Path."
    }
    $profileJson=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(([string]$file.content -replace '\s','')))
    $remote=ConvertFrom-Json -InputObject $profileJson -ErrorAction Stop
    $expectedName=[IO.Path]::GetFileNameWithoutExtension($Path)
    if ($remote.ProfileName -cne $expectedName -or [int]$remote.SchemaVersion -ne 1) {
        throw "Unexpected JSON profile/schema for $Path."
    }
    if($IncludeMetadata){return [pscustomobject]@{Profile=$remote;BlobSha=[string]$file.sha}}
    return $remote
}

function Get-GitHubCfgFromContentsApi {
    param([Parameter(Mandatory=$true)][string]$Repo,[Parameter(Mandatory=$true)][string]$Branch,
        [Parameter(Mandatory=$true)][string]$Path,[hashtable]$Headers)
    if($Path -notmatch '^[a-z0-9_-]+\.cfg$'){throw 'GitHub CFG path is invalid.'}
    $encodedBranch=[Uri]::EscapeDataString($Branch)
    $encodedPath=[Uri]::EscapeDataString($Path)
    $url=Add-CafeCacheBust -Uri "https://api.github.com/repos/$Repo/contents/${encodedPath}?ref=$encodedBranch"
    $requestHeaders=@{
        Accept='application/vnd.github+json'
        'User-Agent'='CafeLauncher-ProfileCFG'
        'X-GitHub-Api-Version'='2022-11-28'
        'Cache-Control'='no-cache'
        Pragma='no-cache'
    }
    if($Headers){foreach($key in $Headers.Keys){$requestHeaders[$key]=$Headers[$key]}}
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $file=Invoke-CafeGitHubRestMethod -Uri $url -Method Get -Headers $requestHeaders -TimeoutSec 20 -MaximumRedirection 0
    if($file.type -ne 'file' -or $file.path -cne $Path -or
       $file.encoding -ne 'base64' -or [string]$file.sha -notmatch '^[a-fA-F0-9]{40}$' -or
       [string]::IsNullOrWhiteSpace([string]$file.content) -or [int64]$file.size -lt 1 -or [int64]$file.size -gt 2097152){
        throw "GitHub returned invalid file metadata for $Path."
    }
    try{$bytes=[Convert]::FromBase64String(([string]$file.content -replace '\s',''))}
    catch{throw "GitHub returned invalid base64 content for $Path."}
    if($bytes.Length -ne [int64]$file.size -or [Array]::IndexOf($bytes,[byte]0) -ge 0){throw "GitHub CFG content is invalid for $Path."}
    $content=[Text.Encoding]::UTF8.GetString($bytes)
    $sensitivity=Get-CafeCS2CfgSensitivity -Content $content
    return [pscustomobject]@{Path=$Path;BlobSha=[string]$file.sha;Content=$content;Sensitivity=$sensitivity}
}

function Get-CafeHttpBytes {
    param([Parameter(Mandatory=$true)][string]$Uri,[int]$MaxBytes=1048576)
    if($MaxBytes -lt 1 -or $MaxBytes -gt 4194304){throw 'Cloud response size limit is invalid.'}
    $parsed=$null
    if(-not [Uri]::TryCreate($Uri,[UriKind]::Absolute,[ref]$parsed) -or $parsed.Scheme -ne 'https' -or
       $parsed.Host -notin @('fabjon-hp.tail681ec9.ts.net','raw.githubusercontent.com')){
        throw 'Unexpected cloud URL.'
    }
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $request=[Net.HttpWebRequest][Net.WebRequest]::Create($parsed)
    $request.Method='GET'
    $request.UserAgent='CafeLauncher-BackendRead'
    $request.Accept='application/json, text/plain'
    $request.Timeout=12000
    $request.ReadWriteTimeout=12000
    $request.AllowAutoRedirect=$false
    $request.Headers['Cache-Control']='no-cache'
    $response=$null;$stream=$null;$memory=$null
    try{
        $response=[Net.HttpWebResponse]$request.GetResponse()
        if($response.StatusCode -ne [Net.HttpStatusCode]::OK){throw ('Cloud read returned HTTP '+[int]$response.StatusCode+'.')}
        if($response.ContentLength -gt $MaxBytes){throw 'Cloud response exceeds its size limit.'}
        $stream=$response.GetResponseStream()
        $memory=New-Object IO.MemoryStream
        $buffer=New-Object byte[] 8192
        while(($read=$stream.Read($buffer,0,$buffer.Length)) -gt 0){
            $memory.Write($buffer,0,$read)
            if($memory.Length -gt $MaxBytes){throw 'Cloud response exceeds its size limit.'}
        }
        return [pscustomobject]@{Bytes=$memory.ToArray();Headers=$response.Headers}
    }finally{
        if($memory){$memory.Dispose()}
        if($stream){$stream.Dispose()}
        if($response){$response.Dispose()}
    }
}
function ConvertFrom-CafeCloudJson {
    param([Parameter(Mandatory=$true)][byte[]]$Bytes)
    $text=(New-Object Text.UTF8Encoding($false,$true)).GetString($Bytes)
    return (ConvertFrom-Json -InputObject $text -ErrorAction Stop)
}
function Assert-CafeCloudSnapshot {
    param([Parameter(Mandatory=$true)][string]$ProfileName,$Profile,$Graphics,[string]$Cfg,[int]$Revision,[string]$Source)
    $cfgName=[string]$script:GamingProfiles[$ProfileName].ConfigFile
    if($Revision -lt 1 -or $Profile.ProfileName -cne $ProfileName -or [int]$Profile.SchemaVersion -ne 1 -or
       [string]$Profile.CfgDownloadUrl -cne ('/v1/cfg/'+$cfgName)){
        throw 'Cloud profile identity, revision, or CFG route is invalid.'
    }
    $preset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $Graphics
    if([string]$Cfg -match "`0" -or [Text.Encoding]::UTF8.GetByteCount($Cfg) -gt 2097152){throw 'Cloud CFG content is invalid.'}
    $sensitivity=Get-CafeCS2CfgSensitivity -Content $Cfg
    return [pscustomobject]@{Profile=$Profile;Graphics=$preset;Cfg=$Cfg;CfgSensitivity=$sensitivity;Revision=$Revision;Source=$Source}
}
function Confirm-CafeBackendRevisionRollback {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$Snapshot)
    if(-not $script:BackendRevisions.ContainsKey($ProfileName)){return $true}
    $lastVerifiedRevision=[int]$script:BackendRevisions[$ProfileName]
    $revision=[int]$Snapshot.Revision
    if($revision -ge $lastVerifiedRevision){return $true}
    $approvedRevision=0
    if($script:BackendRevisionRollbackApprovals.ContainsKey($ProfileName)){
        $approvedRevision=[int]$script:BackendRevisionRollbackApprovals[$ProfileName]
    }
    if($approvedRevision -gt 0 -and $revision -ge $approvedRevision){return $true}
    if($script:CafeHomePlayV2 -or ($env:CAFE_WEB_ACTION -in @('play-exec','do-all') -and $env:CAFE_WEB_REQUEST_ID -match '^[A-Za-z0-9_-]{43}$')){
        Write-Log ($ProfileName+' web action blocked because backend revision rollback requires review in the Windows dashboard.') 'WARN'
        return $false
    }
    $message=($ProfileName+' backend data is at revision '+$revision+', but this PC previously verified revision '+$lastVerifiedRevision+'.'+"`r`n`r`n"+
        'This can happen after restoring an older backend backup. Continuing may use older profile, graphics, or CFG settings.'+"`r`n`r`n"+
        'Choose Yes only if you expect this restore. No keeps the existing local values and cancels this cloud read.')
    $answer=[System.Windows.Forms.MessageBox]::Show($message,'Backend revision rollback warning','YesNo','Warning','Button2')
    if($answer -ne [System.Windows.Forms.DialogResult]::Yes){
        Set-CafeCloudReadSourceDisplay -Source 'LocalFallback'
        Write-Log ($ProfileName+' backend revision rollback declined; local revision floor '+$lastVerifiedRevision+' was retained.') 'WARN'
        return $false
    }
    $script:BackendRevisionRollbackApprovals[$ProfileName]=$revision
    Write-Log ($ProfileName+' backend revision rollback explicitly accepted ('+$lastVerifiedRevision+' -> '+$revision+').') 'WARN'
    return $true
}

function Get-CafeBackendSnapshotData {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown backend profile.'}
    $cfgName=[string]$script:GamingProfiles[$ProfileName].ConfigFile
    $paths=@(('/v1/profiles/'+$ProfileName),('/v1/graphics/'+$ProfileName),('/v1/cfg/'+$cfgName))
    $responses=@($paths|ForEach-Object{Get-CafeHttpBytes -Uri ($script:BackendBaseUrl+$_) -MaxBytes 2097152})
    $revision=0
    foreach($response in $responses){
        $value=0
        if(-not [int]::TryParse([string]$response.Headers['X-Profile-Revision'],[ref]$value) -or $value -lt 1){throw 'Backend response has no valid revision.'}
        if($revision -and $value -ne $revision){throw 'Backend profile, graphics, and CFG revisions differ.'}
        $revision=$value
    }
    $profile=ConvertFrom-CafeCloudJson -Bytes $responses[0].Bytes
    $graphics=ConvertFrom-CafeCloudJson -Bytes $responses[1].Bytes
    $cfg=(New-Object Text.UTF8Encoding($false,$true)).GetString($responses[2].Bytes)
    return Assert-CafeCloudSnapshot -ProfileName $ProfileName -Profile $profile -Graphics $graphics -Cfg $cfg -Revision $revision -Source 'Backend'
}
function Get-CafeBackendSnapshot {
    param([string]$ProfileName)
    $snapshot=Get-CafeBackendSnapshotData -ProfileName $ProfileName
    $revision=$snapshot.Revision
    if(-not (Confirm-CafeBackendRevisionRollback -ProfileName $ProfileName -Snapshot $snapshot)){
        throw ([System.OperationCanceledException]::new('Backend revision rollback was declined for '+$ProfileName+' ('+$revision+').'))
    }
    Set-CafeCloudReadSourceDisplay -Source 'Backend'
    return $snapshot
}
function Get-CafeMirrorSnapshotData {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown mirror profile.'}
    $manifestResponse=Get-CafeHttpBytes -Uri ($script:MirrorRawBase+'/mirror-manifest.json?fresh='+[Guid]::NewGuid().ToString('N'))
    $manifest=ConvertFrom-CafeCloudJson -Bytes $manifestResponse.Bytes
    if([int]$manifest.schemaVersion -ne 1 -or [string]$manifest.repository -cne 'fabjoncela/cafelauncher-backend-mirror' -or
       [string]$manifest.branch -cne 'main' -or [int]$manifest.generation -lt 1){throw 'Mirror manifest identity or generation is invalid.'}
    $profileProperty=$manifest.profiles.PSObject.Properties[$ProfileName]
    if(-not $profileProperty){throw 'Profile is absent from the mirror manifest.'}
    $entry=$profileProperty.Value
    $cfgName=[string]$script:GamingProfiles[$ProfileName].ConfigFile
    $expectedPaths=@{profile=('profiles/'+$ProfileName+'.json');graphics=('graphics/'+$ProfileName+'.json');cfg=('cfg/'+$cfgName)}
    $payload=@{}
    foreach($kind in @('profile','graphics','cfg')){
        $path=[string]$entry.files.$kind
        $expectedHash=[string]$entry.sha256.$kind
        if($path -cne $expectedPaths[$kind] -or $expectedHash -notmatch '^[a-fA-F0-9]{64}$'){throw 'Mirror file path or hash is invalid.'}
        $response=Get-CafeHttpBytes -Uri ($script:MirrorRawBase+'/'+$path+'?fresh='+[Guid]::NewGuid().ToString('N')) -MaxBytes 2097152
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($response.Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($actual -cne $expectedHash.ToLowerInvariant()){throw ('Mirror hash mismatch for '+$path+'.')}
        $payload[$kind]=$response.Bytes
    }
    $profile=ConvertFrom-CafeCloudJson -Bytes $payload.profile
    $graphics=ConvertFrom-CafeCloudJson -Bytes $payload.graphics
    $cfg=(New-Object Text.UTF8Encoding($false,$true)).GetString($payload.cfg)
    return Assert-CafeCloudSnapshot -ProfileName $ProfileName -Profile $profile -Graphics $graphics -Cfg $cfg -Revision ([int]$entry.revision) -Source 'GitHubMirror'
}
function Get-CafeMirrorSnapshot {
    param([string]$ProfileName)
    $snapshot=Get-CafeMirrorSnapshotData -ProfileName $ProfileName
    Set-CafeCloudReadSourceDisplay -Source 'GitHubMirror'
    return $snapshot
}
function Assert-CafeMirrorRevision {
    param([string]$ProfileName,$snapshot )
    if($script:BackendRevisions.ContainsKey($ProfileName)){
        $lastVerifiedRevision=[int]$script:BackendRevisions[$ProfileName]
        if($script:BackendRevisionRollbackApprovals.ContainsKey($ProfileName)){
            $approvedRevision=[int]$script:BackendRevisionRollbackApprovals[$ProfileName]
            if($approvedRevision -lt $lastVerifiedRevision){$lastVerifiedRevision=$approvedRevision}
        }
        if([int]$snapshot.Revision -lt $lastVerifiedRevision){
            throw ('GitHub mirror revision '+$snapshot.Revision+' is older than the last accepted revision '+$lastVerifiedRevision+'.')
        }
    }
}
function Get-CafeCloudSnapshot {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$ForceRefresh)
    if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){$script:StartupProfileInvalid=$true}
    try{$snapshot=Get-CafeBackendSnapshot -ProfileName $ProfileName}
    catch{
        if($_.Exception -is [System.OperationCanceledException]){Set-CafeCloudReadSourceDisplay -Source 'LocalFallback';throw}
        Write-Log ('Backend read failed for '+$ProfileName+'; trying the GitHub mirror: '+$_.Exception.Message) 'WARN'
        try{
            $snapshot=Get-CafeMirrorSnapshot -ProfileName $ProfileName
            Assert-CafeMirrorRevision $ProfileName $snapshot
        }
        catch{Set-CafeCloudReadSourceDisplay -Source 'LocalFallback';throw}
    }
    $script:BackendSnapshots[$ProfileName]=$snapshot
    return $snapshot
}
function Get-ProfileCfgSensitivity {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$LocalProfileConfirmed,[switch]$LocalOnly,$CloudSnapshot)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw "Unknown CS2 profile: $ProfileName"}
    $profile=$script:GamingProfiles[$ProfileName]
    $cfgName=[string]$profile.ConfigFile
    $expectedCfg=(($ProfileName -replace 'Mode$','').ToLowerInvariant()+'.cfg')
    if($cfgName -cne $expectedCfg -or $cfgName -notmatch '^[a-z0-9_-]+\.cfg$'){
        throw ('Refusing to read unexpected CFG filename for '+$ProfileName+': '+$cfgName)
    }
    if($script:PendingSync[$ProfileName] -and $script:PendingCfgSensitivity.ContainsKey($ProfileName)){
        $draft=ConvertTo-CafeCS2Sensitivity -Value ([string]$script:PendingCfgSensitivity[$ProfileName])
        return [pscustomobject]@{Sensitivity=$draft;Source='LocalPending'}
    }
    $remote=$null
    if($CloudSnapshot){
        $remote=[pscustomobject]@{Content=$CloudSnapshot.Cfg;Sensitivity=$CloudSnapshot.CfgSensitivity;Source=$CloudSnapshot.Source}
    }elseif(-not $LocalOnly){
        try{
            $snapshot=Get-CafeCloudSnapshot -ProfileName $ProfileName
            $remote=[pscustomobject]@{Content=$snapshot.Cfg;Sensitivity=$snapshot.CfgSensitivity;Source=$snapshot.Source}
        }catch{$remoteError=$_.Exception.Message}
    }
    if($remote){
        try{
            $cacheDir=Join-Path $env:LOCALAPPDATA 'CafeLauncher\cfg-cache'
            if(-not (Test-Path -LiteralPath $cacheDir)){[void](New-Item -ItemType Directory -Path $cacheDir -Force -ErrorAction Stop)}
            [IO.File]::WriteAllText((Join-Path $cacheDir $cfgName),$remote.Content,(New-Object System.Text.UTF8Encoding($false)))
        }catch{Write-Log ('Could not cache verified '+$cfgName+' for offline sensitivity display: '+$_.Exception.Message) 'WARN'}
        Write-Log ($ProfileName+' sensitivity loaded from '+$remote.Source+' '+$cfgName+'.')
        return [pscustomobject]@{Sensitivity=$remote.Sensitivity;Source=$remote.Source}
    }
    if(-not $remoteError){$remoteError='The backend and GitHub mirror bundle were not available.'}
    $cfgDirectory=$null
    try{$cfgDirectory=Find-CS2ConfigFolder -NoPrompt}catch{}
    $fallbackPath=$null
    try{$fallbackPath=Get-FriendConfigFallback -CfgName $cfgName -CfgDirectory $cfgDirectory}catch{}
    if(-not $fallbackPath){throw ('Could not verify '+$cfgName+' from the backend or its GitHub mirror, and no local CFG fallback is available. '+$remoteError)}
    if(-not $LocalProfileConfirmed){
        $answer=[System.Windows.Forms.MessageBox]::Show(
            ("Could not verify the latest backend or GitHub mirror copy of $cfgName for $ProfileName.`r`n`r`nUse the available cached/local CFG sensitivity instead? It may be older than the cloud copy.`r`n`r`nYes = use the local CFG; No = cancel editing."),
            'Confirm local CS2 sensitivity','YesNo','Warning','Button2')
        if($answer -ne [System.Windows.Forms.DialogResult]::Yes){throw 'Profile editing canceled because the latest CFG sensitivity could not be verified.'}
    }
    $localContent=[IO.File]::ReadAllText($fallbackPath)
    $localSensitivity=Get-CafeCS2CfgSensitivity -Content $localContent
    Write-Log ($ProfileName+' sensitivity loaded from explicitly confirmed local CFG '+$fallbackPath+'. Backend/mirror error: '+$remoteError) 'WARN'
    return [pscustomobject]@{Sensitivity=$localSensitivity;Source='LocalFallback'}
}

function Get-LatestGitHubFileCommit {
    param([Parameter(Mandatory=$true)][string]$Repo,[Parameter(Mandatory=$true)][string]$Branch,
        [Parameter(Mandatory=$true)][string]$Path,[ValidateSet('Startup','Later')][string]$TimingGroup='Later')
    if($Path -notmatch '^(profiles|graphics)/[A-Za-z0-9_-]+\.json$'){throw 'GitHub commit path is invalid.'}
    $encodedBranch=[Uri]::EscapeDataString($Branch)
    $encodedPath=[Uri]::EscapeDataString($Path)
    $uri="https://api.github.com/repos/$Repo/commits?path=$encodedPath&per_page=1&sha=$encodedBranch"
    $headers=@{Accept='application/vnd.github+json';'User-Agent'='CafeLauncher-ProfileRefresh';'X-GitHub-Api-Version'='2022-11-28';'Cache-Control'='no-cache';Pragma='no-cache'}
    $profileName=[IO.Path]::GetFileNameWithoutExtension($Path)
    $commits=@(Invoke-CafeGitHubRestMethod -Uri $uri -Method Get -Headers $headers -TimeoutSec 12 -MaximumRedirection 0 `
        -TimingName ('Profile commit '+$profileName) -TimingGroup $TimingGroup)
    if($commits.Count -lt 1 -or [string]$commits[0].sha -notmatch '^[a-fA-F0-9]{40}$'){
        throw "GitHub did not return a valid latest commit for $Path."
    }
    return [string]$commits[0].sha
}

function Compare-GitHubCommitOrder {
    param([Parameter(Mandatory=$true)][string]$Repo,[Parameter(Mandatory=$true)][string]$BaseSha,
        [Parameter(Mandatory=$true)][string]$HeadSha)
    if($BaseSha -notmatch '^[a-fA-F0-9]{40}$' -or $HeadSha -notmatch '^[a-fA-F0-9]{40}$'){
        throw 'GitHub commit comparison requires two full commit SHAs.'
    }
    $uri="https://api.github.com/repos/$Repo/compare/$BaseSha...$HeadSha"
    $headers=@{Accept='application/vnd.github+json';'User-Agent'='CafeLauncher-ProfileRefresh';'X-GitHub-Api-Version'='2022-11-28';'Cache-Control'='no-cache';Pragma='no-cache'}
    $comparison=Invoke-CafeGitHubRestMethod -Uri $uri -Method Get -Headers $headers -TimeoutSec 12 -MaximumRedirection 0
    $status=[string]$comparison.status
    if($status -notin @('ahead','behind','identical','diverged')){throw 'GitHub returned an invalid commit comparison status.'}
    return $status
}

function Refresh-ProfileFromGitHub {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$NoSave,[switch]$ForceLoad,
        [ValidateSet('Startup','Later')][string]$TimingGroup='Later')
    if (-not $script:GamingProfiles.Contains($ProfileName)) { throw "Unknown profile: $ProfileName" }
    if ($script:PendingSync[$ProfileName]) {
        Write-Log "$ProfileName profile refresh: decision=local-pending; remote was not checked; keeping localPointer=$($script:GamingProfiles[$ProfileName].PointerSpeed)." 'INFO'
        $script:ProfileRefreshStatus[$ProfileName]='LocalPending'
        return 'LocalPending'
    }
    $path="profiles/$ProfileName.json"
    $latestCommit=$null
    $priorPointer=[string]$script:GamingProfiles[$ProfileName].PointerSpeed
    $verifiedState=$script:VerifiedProfileState[$ProfileName]
    try {
        $latestCommit=Get-LatestGitHubFileCommit -Repo $script:GithubRepo -Branch $script:GithubBranch -Path $path -TimingGroup $TimingGroup
        if($verifiedState -and $latestCommit -ceq $verifiedState.CommitSha -and -not $ForceLoad){
            Write-Log "$ProfileName profile refresh: decision=verified-cache; repo=$script:GithubRepo; branch=$script:GithubBranch; path=$path; latestCommit=$latestCommit; verifiedCommit=$($verifiedState.CommitSha); pointer=$priorPointer. Using values verified from this commit."
            $script:ProfileRefreshStatus[$ProfileName]='VerifiedGitHub'
            return 'VerifiedGitHub'
        }
        if($verifiedState -and $latestCommit -cne $verifiedState.CommitSha){
            $commitOrder=Compare-GitHubCommitOrder -Repo $script:GithubRepo -BaseSha $verifiedState.CommitSha -HeadSha $latestCommit
            if($commitOrder -eq 'behind'){
                Write-Log "$ProfileName profile refresh: settings are already verified. GitHub returned an older file-history commit, so they were kept unchanged (pointer=$priorPointer). No action needed. decision=ignore-stale-ancestor; repo=$script:GithubRepo; branch=$script:GithubBranch; path=$path; latestCommit=$latestCommit; verifiedCommit=$($verifiedState.CommitSha); comparison=$commitOrder." 'INFO'
                $script:ProfileRefreshStatus[$ProfileName]='VerifiedGitHub'
                return 'VerifiedGitHub'
            }
            if($commitOrder -eq 'diverged'){
                Write-Log "$ProfileName profile refresh: decision=refuse-diverged-history; repo=$script:GithubRepo; branch=$script:GithubBranch; path=$path; latestCommit=$latestCommit; verifiedCommit=$($verifiedState.CommitSha); comparison=$commitOrder; pointer=$priorPointer. Keeping local settings." 'WARN'
                $script:ProfileRefreshStatus[$ProfileName]='LocalFallback'
                return 'LocalFallback'
            }
            if($commitOrder -ne 'ahead'){throw 'GitHub commit order could not be verified.'}
        }
        $remoteRead=Get-GitHubJsonFromContentsApi -Repo $script:GithubRepo -Branch $latestCommit -Path $path -IncludeMetadata -TimingGroup $TimingGroup
        $remote=$remoteRead.Profile
        $script:VerifiedProfileState[$ProfileName]=@{BlobSha=[string]$remoteRead.BlobSha;CommitSha=$latestCommit}
        $remotePointer=[string]$remote.PointerSpeed
        $priorCommit=if($verifiedState){[string]$verifiedState.CommitSha}else{'none'}
        Write-Log "$ProfileName profile refresh: decision=loaded-remote; repo=$script:GithubRepo; branch=$script:GithubBranch; path=$path; latestCommit=$latestCommit; priorVerifiedCommit=$priorCommit; blobSha=$($remoteRead.BlobSha); pointerBefore=$priorPointer; pointerLoaded=$remotePointer."
        Import-ProfileValues -ProfileName $ProfileName -SavedProfile $remote -SourceLabel 'GitHub'
        if(-not $NoSave){try { Save-ProfileSettings } catch { Write-Log "Unable to cache cloud settings: $($_.Exception.Message)" 'WARN' }}
        Write-Log "$ProfileName settings loaded from GitHub commit $latestCommit (no login needed)."
        $script:ProfileRefreshStatus[$ProfileName]='GitHub'
        return 'GitHub'
    } catch {
        $verifiedCommitForLog=if($verifiedState){[string]$verifiedState.CommitSha}else{'none'}
        $candidateForLog=if($latestCommit){[string]$latestCommit}else{'unavailable'}
        Write-Log "$ProfileName profile refresh: decision=local-fallback; repo=$script:GithubRepo; branch=$script:GithubBranch; path=$path; latestCommit=$candidateForLog; verifiedCommit=$verifiedCommitForLog; pointerKept=$priorPointer; error=$($_.Exception.Message)" 'WARN'
        $script:ProfileRefreshStatus[$ProfileName]='LocalFallback'
        return 'LocalFallback'
    }
}

function Get-CafeStartupProfileToken {
    ConvertTo-Json -Depth 12 -Compress -InputObject @($script:GamingProfiles,$script:GraphicsPresets,$script:BackendRevisions,$script:PendingSync,[IO.File]::GetLastWriteTimeUtc($script:ProfileSettingsPath).Ticks)
}
function Refresh-ProfileFromBackend {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$NoSave,[switch]$ForceLoad,
        [ValidateSet('Startup','Later')][string]$TimingGroup='Later',[switch]$PassThruSnapshot,$StartupSnapshot)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown backend profile.'}
    if($script:PendingSync[$ProfileName]){
        $script:ProfileRefreshStatus[$ProfileName]='LocalPending'
        Set-CafeCloudReadSourceDisplay -Source 'LocalPending'
        return 'LocalPending'
    }
    try{
        if($StartupSnapshot){
            $snapshot=Assert-CafeCloudSnapshot $ProfileName $StartupSnapshot.Profile $StartupSnapshot.Graphics $StartupSnapshot.Cfg $StartupSnapshot.Revision $StartupSnapshot.Source
            switch($snapshot.Source){
                'Backend' {if(-not (Confirm-CafeBackendRevisionRollback $ProfileName $snapshot)){throw 'Backend revision rollback declined.'}}
                'GitHubMirror' {Assert-CafeMirrorRevision $ProfileName $snapshot}
                default {throw 'Invalid startup profile source.'}
            }
            if($script:StartupProfileInvalid -or $script:PendingSync[$ProfileName] -or (Get-CafeStartupProfileToken) -cne $script:StartupProfileToken){return 'Superseded'}
            Set-CafeCloudReadSourceDisplay $snapshot.Source
            $script:BackendSnapshots[$ProfileName]=$snapshot
        }else{$snapshot=Get-CafeCloudSnapshot -ProfileName $ProfileName -ForceRefresh}
        $remote=ConvertFrom-Json -InputObject ($snapshot.Profile|ConvertTo-Json -Depth 6 -Compress) -ErrorAction Stop
        $cfgName=[string]$script:GamingProfiles[$ProfileName].ConfigFile
        $remote.CfgDownloadUrl=($script:BackendBaseUrl+'/v1/cfg/'+$cfgName)
        Import-ProfileValues -ProfileName $ProfileName -SavedProfile $remote -SourceLabel $snapshot.Source
        $script:GraphicsPresets[$ProfileName]=$snapshot.Graphics
        $script:GamingProfiles[$ProfileName].ScalingMode=[int]$snapshot.Graphics.ScalingMode
        $script:BackendRevisions[$ProfileName]=[int]$snapshot.Revision
        if($script:BackendRevisionRollbackApprovals.ContainsKey($ProfileName) -and
           [int]$snapshot.Revision -ge [int]$script:BackendRevisionRollbackApprovals[$ProfileName]){
            [void]$script:BackendRevisionRollbackApprovals.Remove($ProfileName)
        }
        $script:ProfileRefreshStatus[$ProfileName]=[string]$snapshot.Source
        if(-not $NoSave){try{Save-ProfileSettings}catch{Write-Log ('Could not cache backend profile: '+$_.Exception.Message) 'WARN'}}
        Write-Log ($ProfileName+' loaded from '+$snapshot.Source+' revision '+$snapshot.Revision+'.')
        if($PassThruSnapshot){return $snapshot}
        return [string]$snapshot.Source
    }catch{
        if($StartupSnapshot){Set-CafeCloudReadSourceDisplay -Source 'LocalFallback'}
        Write-Log ($ProfileName+' backend and mirror reads failed; local values retained: '+$_.Exception.Message) 'WARN'
        $script:ProfileRefreshStatus[$ProfileName]='LocalFallback'
        return 'LocalFallback'
    }
}
function Confirm-LocalProfileApply {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)][string]$Source,
        [ValidateSet('apply','edit')][string]$Action='apply')
    if($Source -notin @('LocalPending','LocalFallback','GitHubMirror')){return $true}
    $revision=0
    if($script:BackendSnapshots.ContainsKey($ProfileName)){$revision=[int]$script:BackendSnapshots[$ProfileName].Revision}
    $reason=switch($Source){
        'LocalPending' {'This profile has local changes waiting to sync to the backend.';break}
        'GitHubMirror' {"The backend API is unavailable. This profile came from the public GitHub mirror at revision $revision, which can lag behind the backend.";break}
        default {'CafeLauncher could not verify the latest profile on the backend or its mirror.'}
    }
    $verb=if($Action -eq 'edit'){'Opening the editor'}else{'Applying now'}
    $fallbackNote=if($Source -eq 'LocalPending'){'The local values may differ from the latest backend copy.'}else{'This copy may be older than the backend.'}
    $message="$reason`r`n`r`n$verb will use the values from this source. $fallbackNote Choose Yes to continue, or No to cancel and retry when the backend is available."
    $title=if($Source -eq 'GitHubMirror'){'Confirm GitHub mirror settings'}else{'Confirm local profile settings'}
    $answer=[System.Windows.Forms.MessageBox]::Show($message,$title,'YesNo','Warning','Button2')
    if($answer -eq [System.Windows.Forms.DialogResult]::Yes){
        Write-Log "$ProfileName fallback settings apply explicitly confirmed ($Source, revision $revision)." 'WARN'
        return $true
    }
    Write-Log "$ProfileName apply canceled; fallback settings were not applied without confirmation ($Source)." 'INFO'
    return $false
}

function Resolve-PendingProfileChanges {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    $queuePath=Get-CafeBackendQueuePath -ProfileName $ProfileName
    $hasQueuedWrite=Test-Path -LiteralPath $queuePath -PathType Leaf
    if($hasQueuedWrite -and -not $script:PendingSync[$ProfileName]){
        $script:PendingSync[$ProfileName]=$true
        $script:PendingTarget[$ProfileName]='Backend'
        try{Save-ProfileSettings}catch{Write-Log ('Could not persist pending state for existing backend queue: '+$_.Exception.Message) 'WARN'}
    }
    if(-not $script:PendingSync[$ProfileName]){return $true}
    if($script:PendingTarget[$ProfileName] -eq 'GitHubLegacy'){
        $message=($ProfileName+' has local edits saved by the older GitHub-based launcher. They will not be redirected or discarded automatically.'+
            "`r`n`r`nUse the older launcher to resolve or export them before using this backend version.")
        [void][System.Windows.Forms.MessageBox]::Show($message,'Old pending edits preserved','OK','Warning')
        Write-Log ($ProfileName+' action blocked: old GitHub pending edits require explicit migration.') 'WARN'
        return $false
    }
    if($hasQueuedWrite){
        $message=($ProfileName+' has a saved backend request whose result may be uncertain.'+"`r`n`r`n"+
            'Yes = retry the exact saved request or recognize it if the backend already accepted it.'+"`r`n"+
            'No = discard the pending edit after fetching the current backend version.'+"`r`n"+
            'Cancel = keep the queue and local edits unchanged.')
        $title='Resolve uncertain backend sync'
    }else{
        $message=($ProfileName+' has local changes waiting to sync to the backend.'+"`r`n`r`n"+
            'Yes = try backend sync now.'+"`r`n"+
            'No = discard local changes after fetching the current backend version.'+"`r`n"+
            'Cancel = keep local edits and stop this action.')
        $title='Resolve pending backend edits'
    }
    $choice=[System.Windows.Forms.MessageBox]::Show($message,$title,'YesNoCancel','Warning','Button3')
    if($choice -eq [System.Windows.Forms.DialogResult]::Cancel){return $false}
    if($choice -eq [System.Windows.Forms.DialogResult]::Yes){
        $token=Get-CafeBackendSyncToken -OwnerWindow $form
        if([string]::IsNullOrWhiteSpace([string]$token)){return $false}
        try{
            $confirmCfgChanges={
                param($cfgPreview)
                $icon=if($cfgPreview.HasWarnings){'Warning'}else{'Question'}
                $answer=[System.Windows.Forms.MessageBox]::Show(([string]$cfgPreview.Text+[Environment]::NewLine+[Environment]::NewLine+'Sync these CFG changes to the backend?'),
                    'Review CFG changes','YesNo',$icon)
                return ($answer -eq [System.Windows.Forms.DialogResult]::Yes)
            }
            $result=Sync-ProfileToBackend -ProfileName $ProfileName -Token $token -ConfirmCfgChanges $confirmCfgChanges
            return (-not [bool]$result.Canceled)
        }catch{
            Write-Log ($ProfileName+' pending backend sync failed; local edit kept: '+$_.Exception.Message) 'WARN'
            [void][System.Windows.Forms.MessageBox]::Show(($ProfileName+' remains saved locally and waiting to sync.'+[Environment]::NewLine+$_.Exception.Message),
                'Backend sync pending','OK','Warning')
            return $false
        }finally{$token=$null}
    }
    $confirm=[System.Windows.Forms.MessageBox]::Show(('Discard all local pending changes for '+$ProfileName+' after loading its current backend version? This cannot be undone.'),
        'Confirm discard','YesNo','Warning','Button2')
    if($confirm -ne [System.Windows.Forms.DialogResult]::Yes){return $false}
    $before=Export-ProfileValues -ProfileName $ProfileName
    $graphicsBefore=$script:GraphicsPresets[$ProfileName]
    $revisionBefore=$script:BackendRevisions[$ProfileName]
    try{
        $snapshot=Get-CafeBackendSnapshot -ProfileName $ProfileName
        $remote=ConvertFrom-Json -InputObject ($snapshot.Profile|ConvertTo-Json -Depth 6 -Compress) -ErrorAction Stop
        $remote.CfgDownloadUrl=($script:BackendBaseUrl+'/v1/cfg/'+[string]$script:GamingProfiles[$ProfileName].ConfigFile)
        Import-ProfileValues -ProfileName $ProfileName -SavedProfile $remote -SourceLabel 'Backend'
        $script:GraphicsPresets[$ProfileName]=$snapshot.Graphics
        $script:GamingProfiles[$ProfileName].ScalingMode=[int]$snapshot.Graphics.ScalingMode
        $script:BackendRevisions[$ProfileName]=[int]$snapshot.Revision
        if($script:BackendRevisionRollbackApprovals.ContainsKey($ProfileName) -and
           [int]$snapshot.Revision -ge [int]$script:BackendRevisionRollbackApprovals[$ProfileName]){
            [void]$script:BackendRevisionRollbackApprovals.Remove($ProfileName)
        }
        $script:PendingSync[$ProfileName]=$false
        Save-ProfileSettings
        [void]$script:PendingCfgSensitivity.Remove($ProfileName)
        [void]$script:PendingProfileCfgRestore.Remove($ProfileName)
        [void]$script:CapturedCS2Convars.Remove($ProfileName)
        [void]$script:CapturedCS2Binds.Remove($ProfileName)
        [void]$script:PendingTarget.Remove($ProfileName)
        Clear-CafeBackendQueue -ProfileName $ProfileName
        $script:BackendSnapshots[$ProfileName]=$snapshot
        Write-Log ($ProfileName+' local pending edits discarded after verified backend revision '+$snapshot.Revision+' was saved.') 'WARN'
        return $true
    }catch{
        Import-ProfileValues -ProfileName $ProfileName -SavedProfile $before -SourceLabel 'local'
        if($graphicsBefore){$script:GraphicsPresets[$ProfileName]=$graphicsBefore}
        if($revisionBefore){$script:BackendRevisions[$ProfileName]=$revisionBefore}
        $script:PendingSync[$ProfileName]=$true
        Write-Log ($ProfileName+' could not discard pending edits; local data was kept: '+$_.Exception.Message) 'ERROR'
        [void][System.Windows.Forms.MessageBox]::Show(('Local changes were kept.'+[Environment]::NewLine+$_.Exception.Message),
            'Backend refresh failed','OK','Warning')
        return $false
    }
}
function Get-GitHubSyncPersonalToken {
    param($OwnerWindow)
    $authForm = New-Object System.Windows.Forms.Form
    $authForm.Text = 'Authorize GitHub Sync'
    $authForm.ClientSize = New-Object System.Drawing.Size(590,286)
    $authForm.StartPosition='CenterParent'
    $authForm.FormBorderStyle='FixedDialog'
    $authForm.MaximizeBox=$false
    $authForm.MinimizeBox=$false
    $authForm.BackColor=$PANEL
    $authForm.ForeColor=$WHITE
    $authForm.Font=New-Object System.Drawing.Font('Segoe UI',10)

    $instructions = New-Object System.Windows.Forms.Label
    $instructions.Text = "Paste a fine-grained GitHub access token for $($script:GithubRepo).`r`nPermissions: Contents = Read and write (only this repo).`r`nCreate a short-lived token and revoke it when finished."
    $instructions.Location=New-Object System.Drawing.Point(20,18)
    $instructions.Size=New-Object System.Drawing.Size(550,75)
    $authForm.Controls.Add($instructions)

    $secretBox = New-Object System.Windows.Forms.TextBox
    $secretBox.Location=New-Object System.Drawing.Point(20,106)
    $secretBox.Size=New-Object System.Drawing.Size(545,30)
    $secretBox.UseSystemPasswordChar=$true
    $authForm.Controls.Add($secretBox)

    $warning = New-Object System.Windows.Forms.Label
    $warning.Text='Never paste a GitHub token on an untrusted/shared cafe PC. Tokens are not saved by CafeLauncher.'
    $warning.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
    $warning.Location=New-Object System.Drawing.Point(20,147)
    $warning.Size=New-Object System.Drawing.Size(550,46)
    $authForm.Controls.Add($warning)

    $create = New-Object System.Windows.Forms.Button
    $create.Text='Create a GitHub token...'
    $create.Location=New-Object System.Drawing.Point(20,213)
    $create.Size=New-Object System.Drawing.Size(200,36)
    $create.Add_Click({ Start-Process 'https://github.com/settings/personal-access-tokens/new' })
    $authForm.Controls.Add($create)

    $ok=New-Object System.Windows.Forms.Button
    $ok.Text='Authorize & Upload'
    $ok.Location=New-Object System.Drawing.Point(267,213)
    $ok.Size=New-Object System.Drawing.Size(162,36)
    $ok.BackColor=$BLUE
    $ok.ForeColor=$WHITE
    $authForm.Controls.Add($ok)
    $cancel=New-Object System.Windows.Forms.Button
    $cancel.Text='Cancel'
    $cancel.Location=New-Object System.Drawing.Point(439,213)
    $cancel.Size=New-Object System.Drawing.Size(125,36)
    $cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
    $authForm.Controls.Add($cancel)
    $authForm.CancelButton=$cancel

    $ok.Add_Click({
        if ($secretBox.Text.Trim().Length -lt 20) {
            [System.Windows.Forms.MessageBox]::Show('Paste a valid GitHub token before uploading.', 'GitHub authorization', 'OK', 'Warning') | Out-Null
            return
        }
        $authForm.DialogResult=[System.Windows.Forms.DialogResult]::OK
        $authForm.Close()
    }.GetNewClosure())
    try {
        $result=$authForm.ShowDialog($OwnerWindow)
        if ($result -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
        return $secretBox.Text.Trim()
    } finally {
        $secretBox.Clear()
        $authForm.Dispose()
    }
}

function New-CafeGitHubDeviceFlowWorker {
    param([Parameter(Mandatory=$true)][string]$ClientId,[Parameter(Mandatory=$true)][string]$Repository)
    if(-not ('CafeGitHubDeviceFlowWorker' -as [type])){
        $serializationPath=Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'System.Runtime.Serialization.dll'
        [void][Reflection.Assembly]::LoadFrom($serializationPath)
        [void](Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;

[DataContract]
public sealed class CafeGitHubRepositoryPermissions {
    [DataMember(Name="push")] public bool Push { get; set; }
}

[DataContract]
public sealed class CafeGitHubResponse {
    [DataMember(Name="device_code")] public string DeviceCode { get; set; }
    [DataMember(Name="user_code")] public string UserCode { get; set; }
    [DataMember(Name="verification_uri")] public string VerificationUri { get; set; }
    [DataMember(Name="expires_in")] public int ExpiresIn { get; set; }
    [DataMember(Name="interval")] public int Interval { get; set; }
    [DataMember(Name="error")] public string Error { get; set; }
    [DataMember(Name="access_token")] public string AccessToken { get; set; }
    [DataMember(Name="login")] public string Login { get; set; }
    [DataMember(Name="full_name")] public string FullName { get; set; }
    [DataMember(Name="permissions")] public CafeGitHubRepositoryPermissions Permissions { get; set; }
}

public sealed class CafeGitHubDeviceFlowWorker : BackgroundWorker {
    private readonly string clientId;
    private readonly string repository;
    private readonly Func<string, string, string, long> timingStart;
    private readonly Action<long, string, int> timingComplete;
    public string UserCode { get; private set; }
    public string VerificationUri { get; private set; }
    public string AuthenticatedLogin { get; private set; }
    public string AccessToken { get; private set; }
    public string ErrorText { get; private set; }
    public string RateLimitRemaining { get; private set; }
    public string RateLimitLimit { get; private set; }

    public CafeGitHubDeviceFlowWorker(string clientId, string repository, Func<string, string, string, long> timingStart, Action<long, string, int> timingComplete) {
        this.clientId = clientId;
        this.repository = repository;
        this.timingStart = timingStart;
        this.timingComplete = timingComplete;
        WorkerReportsProgress = true;
        WorkerSupportsCancellation = true;
        DoWork += RunDeviceFlow;
    }

    public string TakeAccessToken() {
        string token = AccessToken;
        AccessToken = null;
        return token;
    }

    public void ClearAccessToken() { AccessToken = null; }

    private void CaptureRateLimit(HttpWebResponse response) {
        RateLimitRemaining = response.Headers["X-RateLimit-Remaining"];
        RateLimitLimit = response.Headers["X-RateLimit-Limit"];
    }

    private static CafeGitHubResponse ReadJson(HttpWebResponse response) {
        using (var stream = response.GetResponseStream())
            return (CafeGitHubResponse)new DataContractJsonSerializer(typeof(CafeGitHubResponse)).ReadObject(stream);
    }

    private static CafeGitHubResponse Request(string url, string method, string[,] form, string token, CafeGitHubDeviceFlowWorker owner) {
        long timingId = owner.timingStart("HTTP", "GitHub device sign-in request", url);
        int httpStatus = 0;
        try {
        var request = (HttpWebRequest)WebRequest.Create(url);
        request.Method = method;
        request.UserAgent = "CafeLauncher-GitHub-Device-Login";
        bool isApi = url.StartsWith("https://api.github.com/", StringComparison.OrdinalIgnoreCase);
        request.Accept = isApi ? "application/vnd.github+json" : "application/json";
        if (isApi) request.Headers["X-GitHub-Api-Version"] = "2022-11-28";
        request.Timeout = 12000;
        request.ReadWriteTimeout = 12000;
        if (!String.IsNullOrEmpty(token)) request.Headers[HttpRequestHeader.Authorization] = "Bearer " + token;
        if (form != null) {
            request.ContentType = "application/x-www-form-urlencoded";
            var pairs = new string[form.GetLength(0)];
            for (int i=0;i<form.GetLength(0);i++)
                pairs[i] = Uri.EscapeDataString(form[i,0]) + "=" + Uri.EscapeDataString(form[i,1]);
            byte[] bytes = Encoding.UTF8.GetBytes(String.Join("&", pairs));
            request.ContentLength = bytes.Length;
            using (var stream = request.GetRequestStream()) stream.Write(bytes, 0, bytes.Length);
        }
        try {
            using (var response = (HttpWebResponse)request.GetResponse()) {
                httpStatus = (int)response.StatusCode;
                if (isApi && owner != null) owner.CaptureRateLimit(response);
                var result = ReadJson(response);
                owner.timingComplete(timingId, "Success", httpStatus);
                return result;
            }
        } catch (WebException error) {
            var response = error.Response as HttpWebResponse;
            if (isApi && owner != null && response != null) {
                using (response) { httpStatus = (int)response.StatusCode; owner.CaptureRateLimit(response); }
            } else if (response != null) {
                using (response) { httpStatus = (int)response.StatusCode; }
            }
            throw;
        }
        } catch (Exception) {
            owner.timingComplete(timingId, "Failed", httpStatus);
            throw;
        }
    }

    private void RunDeviceFlow(object sender, DoWorkEventArgs e) {
        try {
            var form = new string[,] { { "client_id", clientId }, { "scope", "offline_access" } };
            var code = Request("https://github.com/login/device/code", "POST", form, null, this);
            string deviceCode = code.DeviceCode;
            UserCode = code.UserCode;
            VerificationUri = code.VerificationUri;
            int expires = code.ExpiresIn;
            int interval = Math.Max(1, code.Interval);
            if (String.IsNullOrEmpty(deviceCode) || String.IsNullOrEmpty(UserCode) ||
                VerificationUri != "https://github.com/login/device" || expires < 1 || expires > 1800)
                throw new InvalidOperationException("GitHub returned an invalid device-login response.");
            ReportProgress(1, new string[] { VerificationUri, UserCode });

            var deadline = DateTime.UtcNow.AddSeconds(expires);
            while (DateTime.UtcNow < deadline) {
                int waitMs = interval * 1000;
                while (waitMs > 0) {
                    if (CancellationPending) { e.Cancel = true; return; }
                    int slice = Math.Min(waitMs, 250);
                    Thread.Sleep(slice);
                    waitMs -= slice;
                }
                var tokenForm = new string[,] {
                    { "client_id", clientId },
                    { "device_code", deviceCode },
                    { "grant_type", "urn:ietf:params:oauth:grant-type:device_code" }
                };
                var result = Request("https://github.com/login/oauth/access_token", "POST", tokenForm, null, this);
                string error = result.Error;
                if (error == "authorization_pending") continue;
                if (error == "slow_down") { interval += 5; continue; }
                if (!String.IsNullOrEmpty(error)) throw new InvalidOperationException("GitHub sign-in failed: " + error.Replace('_', ' ') + ".");
                string token = result.AccessToken;
                if (String.IsNullOrEmpty(token)) throw new InvalidOperationException("GitHub did not return an access token.");
                if (result.ExpiresIn < 1)
                    throw new InvalidOperationException("GitHub did not issue an expiring token. Enable token expiration for the GitHub App and try again.");

                var user = Request("https://api.github.com/user", "GET", null, token, this);
                AuthenticatedLogin = user.Login;
                if (String.IsNullOrEmpty(AuthenticatedLogin)) throw new InvalidOperationException("Could not verify the GitHub account returned by sign-in.");
                // Confirm this account can at least access the exact repository before returning the token.
                var repo = Request("https://api.github.com/repos/" + repository, "GET", null, token, this);
                if (!String.Equals(repo.FullName, repository, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("The signed-in account cannot access the CafeLauncher repository.");
                if (repo.Permissions == null || !repo.Permissions.Push)
                    throw new InvalidOperationException("The signed-in account does not have verified write access to the CafeLauncher repository. Grant it repository write access and try again.");
                if (CancellationPending) { e.Cancel = true; return; }
                AccessToken = token;
                return;
            }
            throw new TimeoutException("The GitHub device code expired. Start sign-in again.");
        } catch (Exception error) {
            ErrorText = error.Message;
        }
    }
}
'@ -ReferencedAssemblies @('System.dll','System.Runtime.Serialization.dll','System.Xml.dll'))
    }
    $timing=Get-CafeTimingDelegates
    return [CafeGitHubDeviceFlowWorker]::new($ClientId,$Repository,$timing.Start,$timing.Complete)
}

function Get-GitHubDeviceAuthorization {
    param($OwnerWindow)
    if([string]::IsNullOrWhiteSpace([string]$script:GithubDeviceFlowClientId)){
        [void][System.Windows.Forms.MessageBox]::Show(
            'GitHub sign-in is not configured yet. Register a GitHub App with device flow enabled, Contents read/write permission, repository access, and expiring user tokens; then add its public Client ID to CafeLauncher.',
            'GitHub sign-in setup','OK','Information')
        return $null
    }
    $worker=New-CafeGitHubDeviceFlowWorker -ClientId $script:GithubDeviceFlowClientId -Repository $script:GithubRepo
    $authForm=New-Object System.Windows.Forms.Form
    $authForm.Text='Sign in to GitHub'
    $authForm.ClientSize=New-Object System.Drawing.Size(560,260)
    $authForm.StartPosition='CenterParent'
    $authForm.FormBorderStyle='FixedDialog'
    $authForm.MaximizeBox=$false
    $authForm.MinimizeBox=$false
    $authForm.BackColor=$PANEL
    $authForm.ForeColor=$WHITE
    $authForm.Font=New-Object System.Drawing.Font('Segoe UI',10)
    $instructions=New-Object System.Windows.Forms.Label
    $instructions.Text='On your phone or another trusted device, open github.com/login/device and enter this one-time code:'
    $instructions.Location=New-Object System.Drawing.Point(20,18)
    $instructions.Size=New-Object System.Drawing.Size(520,52)
    $authForm.Controls.Add($instructions)
    $codeBox=New-Object System.Windows.Forms.TextBox
    $codeBox.ReadOnly=$true
    $codeBox.Text='Requesting code from GitHub...'
    $codeBox.Font=New-Object System.Drawing.Font('Consolas',18,[System.Drawing.FontStyle]::Bold)
    $codeBox.TextAlign='Center'
    $codeBox.Location=New-Object System.Drawing.Point(20,76)
    $codeBox.Size=New-Object System.Drawing.Size(300,42)
    $authForm.Controls.Add($codeBox)
    $copyCode=New-Object System.Windows.Forms.Button
    $copyCode.Text='Copy code'
    $copyCode.Location=New-Object System.Drawing.Point(335,76)
    $copyCode.Size=New-Object System.Drawing.Size(100,42)
    $copyCode.Enabled=$false
    $copyCode.Add_Click({if($codeBox.Text -match '^[A-Z0-9-]{6,16}$'){[System.Windows.Forms.Clipboard]::SetText($codeBox.Text)}})
    $authForm.Controls.Add($copyCode)
    $openLink=New-Object System.Windows.Forms.Button
    $openLink.Text='Open GitHub here'
    $openLink.Location=New-Object System.Drawing.Point(20,128)
    $openLink.Size=New-Object System.Drawing.Size(160,34)
    $openLink.Enabled=$false
    $openLink.Add_Click({Start-Process 'https://github.com/login/device'})
    $authForm.Controls.Add($openLink)
    $status=New-Object System.Windows.Forms.Label
    $status.Text='Waiting for GitHub authorization...'
    $status.Location=New-Object System.Drawing.Point(195,130)
    $status.Size=New-Object System.Drawing.Size(345,35)
    $authForm.Controls.Add($status)
    $cancel=New-Object System.Windows.Forms.Button
    $cancel.Text='Cancel'
    $cancel.Location=New-Object System.Drawing.Point(420,200)
    $cancel.Size=New-Object System.Drawing.Size(120,36)
    $cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
    $cancel.Add_Click({if($worker.IsBusy){$worker.CancelAsync()}}.GetNewClosure())
    $authForm.Controls.Add($cancel)
    $authForm.CancelButton=$cancel
    $authorizationState=[pscustomobject]@{Result=$null}
    $worker.Add_ProgressChanged({
        if($authForm.IsDisposed){return}
        if($worker.UserCode){$codeBox.Text=$worker.UserCode;$copyCode.Enabled=$true;$openLink.Enabled=$true}
        $status.Text='Waiting for you to approve access on GitHub...'
    }.GetNewClosure())
    $worker.Add_RunWorkerCompleted({
        if($authForm.IsDisposed){$worker.ClearAccessToken();return}
        if($worker.RateLimitRemaining){
            Set-CafeGitHubRateLimitDisplay -Remaining ([string]$worker.RateLimitRemaining) `
                -Limit ([string]$worker.RateLimitLimit)
        }
        if($worker.Cancelled){$status.Text='GitHub sign-in canceled.';return}
        if($worker.ErrorText){
            Write-Log ('GitHub device sign-in failed: '+$worker.ErrorText) 'WARN'
            [void][System.Windows.Forms.MessageBox]::Show($worker.ErrorText,'GitHub sign-in','OK','Warning')
            $authForm.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
            $authForm.Close();return
        }
        $token=$worker.TakeAccessToken()
        if([string]::IsNullOrWhiteSpace($token)){
            $status.Text='GitHub did not return an access token.'
            $authForm.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
            $authForm.Close();return
        }
        $authorizationState.Result=[pscustomobject]@{Token=$token;Method='GitHub device sign-in';Login=[string]$worker.AuthenticatedLogin}
        $status.Text=('Signed in as '+$worker.AuthenticatedLogin+'.')
        $authForm.DialogResult=[System.Windows.Forms.DialogResult]::OK
        $authForm.Close()
    }.GetNewClosure())
    try{
        $worker.RunWorkerAsync()
        [void]$authForm.ShowDialog($OwnerWindow)
        return $authorizationState.Result
    }finally{
        if($worker.IsBusy){$worker.CancelAsync()}
        $worker.ClearAccessToken()
        $authForm.Dispose()
    }
}

function Get-GitHubSyncAuthorization {
    param($OwnerWindow)
    $chooser=New-Object System.Windows.Forms.Form
    $chooser.Text='Choose GitHub sync method'
    $chooser.ClientSize=New-Object System.Drawing.Size(500,190)
    $chooser.StartPosition='CenterParent'
    $chooser.FormBorderStyle='FixedDialog'
    $chooser.MaximizeBox=$false
    $chooser.MinimizeBox=$false
    $chooser.BackColor=$PANEL
    $chooser.ForeColor=$WHITE
    $chooser.Font=New-Object System.Drawing.Font('Segoe UI',10)
    $label=New-Object System.Windows.Forms.Label
    $label.Text='Choose how to authorize this sync. CafeLauncher will not save either credential.'
    $label.Location=New-Object System.Drawing.Point(20,18)
    $label.Size=New-Object System.Drawing.Size(460,45)
    $chooser.Controls.Add($label)
    $tokenButton=New-Object System.Windows.Forms.Button
    $tokenButton.Text='Use a token'
    $tokenButton.Location=New-Object System.Drawing.Point(20,78)
    $tokenButton.Size=New-Object System.Drawing.Size(205,42)
    $tokenButton.BackColor=$BLUE
    $tokenButton.ForeColor=$WHITE
    $chooser.Controls.Add($tokenButton)
    $deviceButton=New-Object System.Windows.Forms.Button
    $deviceButton.Text='Sign in with GitHub'
    $deviceButton.Location=New-Object System.Drawing.Point(245,78)
    $deviceButton.Size=New-Object System.Drawing.Size(235,42)
    $deviceButton.BackColor=[System.Drawing.Color]::FromArgb(38,132,102)
    $deviceButton.ForeColor=$WHITE
    $chooser.Controls.Add($deviceButton)
    $cancel=New-Object System.Windows.Forms.Button
    $cancel.Text='Cancel'
    $cancel.Location=New-Object System.Drawing.Point(360,138)
    $cancel.Size=New-Object System.Drawing.Size(120,34)
    $cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
    $chooser.Controls.Add($cancel)
    $chooser.CancelButton=$cancel
    $authorizationState=[pscustomobject]@{Value=$null}
    $tokenButton.Add_Click({
        $token=Get-GitHubSyncPersonalToken -OwnerWindow $chooser
        if(-not [string]::IsNullOrWhiteSpace($token)){
            $authorizationState.Value=[pscustomobject]@{Token=$token;Method='Personal access token';Login='not verified'}
            $chooser.DialogResult=[System.Windows.Forms.DialogResult]::OK
            $chooser.Close()
        }
    }.GetNewClosure())
    $deviceButton.Add_Click({
        $authorization=Get-GitHubDeviceAuthorization -OwnerWindow $chooser
        if($authorization){$authorizationState.Value=$authorization;$chooser.DialogResult=[System.Windows.Forms.DialogResult]::OK;$chooser.Close()}
    }.GetNewClosure())
    try{
        if($chooser.ShowDialog($OwnerWindow) -ne [System.Windows.Forms.DialogResult]::OK){return $null}
        return $authorizationState.Value
    }finally{$chooser.Dispose()}
}

function Get-CafeVoiceBindingFromCfg {
    param([string]$Content)
    $matches=[regex]::Matches($Content,'(?im)^[ \t]*bind[ \t]+"?(?<key>[A-Z0-9_]+)"?[ \t]+"?\+voicerecord"?[ \t]*(?://[^\r\n]*)?(?=\r?$)')
    if($matches.Count -gt 1){throw 'Multiple voice binds in CFG. Resolve manually.'}
    if($matches.Count -eq 0){return ''}
    return [string]$matches[0].Groups['key'].Value.ToUpperInvariant()
}
function Set-CafeVoiceBindingInCfg {
    param([string]$Content,[string]$Key)
    $key=$Key.Trim().ToUpperInvariant()
    if($key -notmatch '^(?:[A-Z]|[0-9]|F(?:[1-9]|1[0-2])|MOUSE[1-5]|CAPSLOCK|ALT|SHIFT|CTRL|SPACE|TAB)$'){throw 'Unsupported voice key.'}
    $old=Get-CafeVoiceBindingFromCfg -Content $Content
    if($old -ceq $key){return $Content}
    $collision=[regex]::Matches($Content,'(?im)^[ \t]*bind[ \t]+"?'+[regex]::Escape($key)+'"?[ \t]+(?:"[^"\r\n]*"|[^\r\n]+)(?=\r?$)')
    if($collision.Count){throw ('New voice key '+$key+' is already bound in CFG. Choose another key.')}
    $rx='(?im)^[ \t]*bind[ \t]+"?[A-Z0-9_]+"?[ \t]+"?\+voicerecord"?[ \t]*(?://[^\r\n]*)?(?=\r?$)'
    $line='bind "'+$key+'" "+voicerecord"'
    if($old){$m=[regex]::Match($Content,$rx);return $Content.Substring(0,$m.Index)+$line+$Content.Substring($m.Index+$m.Length)}
    $nl=if($Content.Contains(([string][char]13+[string][char]10))){[string][char]13+[string][char]10}else{[string][char]10}
    return $Content+$(if($Content.EndsWith([string][char]10)){''}else{$nl})+$line+$nl
}
function Get-CafeGitHubVoiceBinding {
    param([string]$CfgName)
    $url="https://api.github.com/repos/$($script:GithubRepo)/contents/$CfgName"+'?ref='+[Uri]::EscapeDataString([string]$script:GithubBranch)
    $remote=Invoke-CafeGitHubRestMethod -Uri $url -Method Get -Headers @{'Accept'='application/vnd.github+json';'User-Agent'='CafeLauncher-VoiceBinding'} -TimeoutSec 12 -MaximumRedirection 0
    if($remote.type -ne 'file' -or $remote.path -cne $CfgName -or $remote.encoding -ne 'base64' -or [int64]$remote.size -gt 2097152){throw 'Invalid CFG metadata.'}
    $text=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(([string]$remote.content -replace '\s','')))
    return Get-CafeVoiceBindingFromCfg -Content $text
}
function ConvertTo-CafeCS2Sensitivity {
    param([Parameter(Mandatory=$true)][string]$Value)
    $text=$Value.Trim()
    $number=0.0
    if($text -notmatch '^(?:[0-9]+(?:\.[0-9]+)?)$' -or
       -not [double]::TryParse($text,[Globalization.NumberStyles]::Float,
           [Globalization.CultureInfo]::InvariantCulture,[ref]$number) -or
       [double]::IsNaN($number) -or [double]::IsInfinity($number) -or
       $number -le 0 -or $number -gt 20){
        throw 'CS2 sensitivity must be a number greater than 0 and at most 20.'
    }
    return $number.ToString('0.####',[Globalization.CultureInfo]::InvariantCulture)
}

function Get-CafeCS2CfgSensitivity {
    param([Parameter(Mandatory=$true)][string]$Content)
    $commands=[regex]::Matches($Content,'(?im)^[ \t]*sensitivity\b[^\r\n]*')
    if($commands.Count -ne 1){throw ('CFG must contain exactly one active sensitivity command; found '+$commands.Count+'.')}
    $valueMatch=[regex]::Match([string]$commands[0].Value,'(?i)^[ \t]*sensitivity[ \t]+(?:"(?<quoted>[^"\r\n]+)"|(?<plain>[^ \t\r\n]+))[ \t]*(?://[^\r\n]*)?$')
    if(-not $valueMatch.Success){throw 'CFG sensitivity command has an invalid format.'}
    $value=if($valueMatch.Groups['quoted'].Success){$valueMatch.Groups['quoted'].Value}else{$valueMatch.Groups['plain'].Value}
    return ConvertTo-CafeCS2Sensitivity -Value $value
}

function Set-CS2CfgSensitivityText {
    param([Parameter(Mandatory=$true)][string]$Content,
          [Parameter(Mandatory=$true)][string]$Sensitivity)
    $number=0.0
    if($Sensitivity -notmatch '^(?:[0-9]+(?:\.[0-9]+)?)$' -or
        -not [double]::TryParse($Sensitivity,[Globalization.NumberStyles]::Float,
            [Globalization.CultureInfo]::InvariantCulture,[ref]$number) -or
        $number -le 0 -or $number -gt 20){
        throw 'CFG sensitivity must be greater than 0 and at most 20.'
    }
    $pattern='(?im)^(?<indent>[ \t]*)sensitivity[ \t]+(?:"[^"\r\n]*"|[0-9]+(?:\.[0-9]+)?)(?<tail>[ \t]*(?://[^\r\n]*)?)[ \t]*(?=\r?$)'
    $matches=[regex]::Matches($Content,$pattern)
    if($matches.Count -gt 1){throw 'Multiple active CFG sensitivity commands; please resolve them manually.'}
    if($matches.Count -eq 1){
        $m=$matches[0]
        $line=$m.Groups['indent'].Value+'sensitivity "'+$Sensitivity+'"'+$m.Groups['tail'].Value
        $result=$Content.Substring(0,$m.Index)+$line+$Content.Substring($m.Index+$m.Length)
        [void](Get-CafeCS2CfgSensitivity -Content $result)
        return $result
    }
    $newline=if($Content.Contains(([string][char]13+[string][char]10))){
        [string][char]13+[string][char]10
    }else{[string][char]10}
    $separator=if($Content.Length -eq 0 -or $Content.EndsWith([string][char]10)){''}else{$newline}
    $result=$Content+$separator+'sensitivity "'+$Sensitivity+'"'+$newline
    [void](Get-CafeCS2CfgSensitivity -Content $result)
    return $result
}

function Get-CafeCfgChangePreview {
    param([Parameter(Mandatory=$true)][string]$CfgName,[Parameter(Mandatory=$true)][string]$Before,[Parameter(Mandatory=$true)][string]$After)
    $beforeLines=@($Before -split '\r?\n'|Where-Object {-not [string]::IsNullOrWhiteSpace($_)})
    $afterLines=@($After -split '\r?\n'|Where-Object {-not [string]::IsNullOrWhiteSpace($_)})
    $differences=@(Compare-Object -ReferenceObject $beforeLines -DifferenceObject $afterLines)
    $changes=New-Object 'System.Collections.Generic.List[string]'
    foreach($item in @($differences|Where-Object {$_.SideIndicator -eq '<='})){$changes.Add('- '+[string]$item.InputObject)}
    foreach($item in @($differences|Where-Object {$_.SideIndicator -eq '=>'})){$changes.Add('+ '+[string]$item.InputObject)}
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('CFG preview: '+$CfgName)
    if($changes.Count -eq 0){$lines.Add('No CFG lines will change.')}
    else{
        $lines.Add('Changes:')
        $shown=[Math]::Min($changes.Count,24)
        for($i=0;$i -lt $shown;$i++){$lines.Add($changes[$i])}
        if($changes.Count -gt $shown){$lines.Add(('... and '+($changes.Count-$shown)+' more line changes.'))}
    }
    $oldWeaponGap=$Before -match '(?im)^[ \t]*cl_crosshairgap_useweaponvalue[ \t]+' -and $After -notmatch '(?im)^[ \t]*cl_crosshairgap_useweaponvalue[ \t]+'
    if($oldWeaponGap){
        $lines.Add('')
        $lines.Add('Warning: CS2 removed weapon-based gap and has no replacement. Only the captured cl_crosshair_gap value will remain.')
    }
    $oldOutlineThickness=$Before -match '(?im)^[ \t]*cl_crosshair_outlinethickness[ \t]+' -and $After -notmatch '(?im)^[ \t]*cl_crosshair_outlinethickness[ \t]+'
    if($oldOutlineThickness){
        $lines.Add('')
        $lines.Add('Warning: The old outline-thickness value has no direct replacement. The captured cl_crosshair_drawoutline setting will remain.')
    }
    return [pscustomobject]@{Text=[string]::Join([Environment]::NewLine,$lines.ToArray());ChangeCount=$changes.Count;HasWarnings=($oldWeaponGap -or $oldOutlineThickness)}
}

$script:BackendRetryBlocked=@{}
$script:BackendRetryWorker=$null
$script:BackendSyncToken=$null
function New-CafeBackendHealthWorker {
    if(-not ('CafeBackendHealthWorker' -as [type])){
        Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Net;

public sealed class CafeBackendHealthWorker : BackgroundWorker {
    public object RequestContext { get; set; }
    public bool Healthy { get; private set; }
    public CafeBackendHealthWorker() {
        DoWork += delegate(object sender, DoWorkEventArgs e) {
            try {
                var request = (HttpWebRequest)WebRequest.Create((string)e.Argument);
                request.Method = "GET";
                request.Timeout = 3000;
                request.ReadWriteTimeout = 3000;
                request.AllowAutoRedirect = false;
                using (var response = (HttpWebResponse)request.GetResponse()) {
                    Healthy = response.StatusCode == HttpStatusCode.OK;
                }
            } catch { Healthy = false; }
        };
    }
}
'@
    }
    return (New-Object CafeBackendHealthWorker)
}
function Start-CafeBackendRetryHealthCheck {
    if([string]::IsNullOrWhiteSpace([string]$script:BackendSyncToken)){return}
    if($script:BackendRetryWorker -and $script:BackendRetryWorker.IsBusy){return}
    $pending=$null
    foreach($name in @($script:GamingProfiles.Keys)){
        if(-not $script:PendingSync[$name] -or $script:PendingTarget[$name] -ne 'Backend' -or $script:BackendRetryBlocked[$name]){continue}
        if(Test-Path -LiteralPath (Get-CafeBackendQueuePath -ProfileName $name) -PathType Leaf){$pending=[string]$name;break}
    }
    if(-not $pending){return}
    $worker=New-CafeBackendHealthWorker
    $worker.RequestContext=@{ProfileName=$pending;Token=[string]$script:BackendSyncToken}
    $worker.Add_RunWorkerCompleted({
        param($sender,$eventArgs)
        $context=$sender.RequestContext
        try{
            if($sender.Healthy -and $context -is [System.Collections.IDictionary] -and
               $script:PendingSync[[string]$context['ProfileName']]){
                $profile=[string]$context['ProfileName']
                try{
                    $result=Sync-ProfileToBackend -ProfileName $profile -Token ([string]$context['Token'])
                    if(-not $result.Canceled){
                        [void]$script:BackendRetryBlocked.Remove($profile)
                        Write-Log ($profile+' pending edit automatically synced to backend revision '+$result.Revision+'.')
                        if($script:SelectedProfile -eq $profile){Update-SelectedProfileCard -Name $profile}
                    }
                }catch{
                    $message=$_.Exception.Message
                    if($message -match 'conflict|invalid|mismatch'){$script:BackendRetryBlocked[$profile]=$true}
                    Write-Log ($profile+' backend retry is still pending: '+$message) 'WARN'
                }
            }
        }finally{
            if($context -is [System.Collections.IDictionary]){$context['Token']=$null}
            $sender.RequestContext=$null
            $sender.Dispose()
            $script:BackendRetryWorker=$null
        }
    })
    $script:BackendRetryWorker=$worker
    $worker.RunWorkerAsync($script:BackendBaseUrl+'/v1/health')
}
function Get-CafeBackendQueuePath {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown pending backend profile.'}
    return (Join-Path $env:LOCALAPPDATA ('CafeLauncher\backend-pending\'+$ProfileName+'.json'))
}
function Read-CafeBackendQueue {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    $path=Get-CafeBackendQueuePath -ProfileName $ProfileName
    if(-not(Test-Path -LiteralPath $path -PathType Leaf)){return $null}
    if((Get-Item -LiteralPath $path -ErrorAction Stop).Length -gt 4194304){throw 'Pending backend bundle exceeds the size limit.'}
    $queue=Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if([int]$queue.SchemaVersion -ne 1 -or [string]$queue.ProfileName -cne $ProfileName -or
       [string]$queue.Payload.profile.ProfileName -cne $ProfileName -or
       [string]$queue.Payload.graphics.ProfileName -cne $ProfileName -or
       [int]$queue.Payload.expectedRevision -lt 1 -or
       [string]::IsNullOrWhiteSpace([string]$queue.Payload.cfg)){
        throw 'Pending backend bundle is invalid; local edits were kept.'
    }
    return $queue
}
function Save-CafeBackendQueue {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$Payload)
    $path=Get-CafeBackendQueuePath -ProfileName $ProfileName
    $directory=Split-Path -Parent $path
    if(-not(Test-Path -LiteralPath $directory)){[void](New-Item -ItemType Directory -Path $directory -Force -ErrorAction Stop)}
    $temporary=Join-Path $directory ($ProfileName+'.'+[Guid]::NewGuid().ToString('N')+'.tmp')
    try{
        $queue=[ordered]@{SchemaVersion=1;ProfileName=$ProfileName;Payload=$Payload}
        $json=$queue|ConvertTo-Json -Depth 9
        if([Text.Encoding]::UTF8.GetByteCount($json) -gt 4194304){throw 'Pending backend bundle exceeds the size limit.'}
        [IO.File]::WriteAllText($temporary,$json,(New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $temporary -Destination $path -Force -ErrorAction Stop
    }finally{if(Test-Path -LiteralPath $temporary){Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue}}
}
function Clear-CafeBackendQueue {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    $path=Get-CafeBackendQueuePath -ProfileName $ProfileName
    if(Test-Path -LiteralPath $path -PathType Leaf){Remove-Item -LiteralPath $path -Force -ErrorAction Stop}
}
function Get-CafeBackendCfgBase {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$Snapshot)
    $cfg=[string]$Snapshot.Cfg
    if($script:PendingProfileCfgRestore.ContainsKey($ProfileName)){$cfg=[string]$script:PendingProfileCfgRestore[$ProfileName]}
    if($cfg -match "`0" -or [Text.Encoding]::UTF8.GetByteCount($cfg) -gt 2097152){throw 'Profile CFG restore is invalid or exceeds the size limit.'}
    [void](Get-CafeCS2CfgSensitivity -Content $cfg)
    return $cfg
}
function New-CafeBackendPayload {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[scriptblock]$ConfirmCfgChanges)
    if(-not $script:BackendRevisions.ContainsKey($ProfileName)){
        throw 'No verified backend revision is saved for this profile. Keep the local edit, review the backend version, then retry.'
    }
    $expected=[int]$script:BackendRevisions[$ProfileName]
    $snapshot=Get-CafeCloudSnapshot -ProfileName $ProfileName -ForceRefresh
    if($snapshot.Revision -ne $expected){throw ('Backend profile changed from revision '+$expected+' to '+$snapshot.Revision+'. Review before retrying; local edits were kept.')}
    $values=Export-ProfileValues -ProfileName $ProfileName
    if($null -eq $values -or $values -isnot [System.Collections.IDictionary]){throw 'Local profile values are invalid.'}
    $cfgName=[string]$script:GamingProfiles[$ProfileName].ConfigFile
    $profile=[ordered]@{SchemaVersion=1;ProfileName=$ProfileName}
    foreach($key in @($values.Keys)){$profile[$key]=$values[$key]}
    $profile['CfgDownloadUrl']='/v1/cfg/'+$cfgName
    if(-not $script:GraphicsPresets.Contains($ProfileName)){throw 'No local graphics preset is available.'}
    $preset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $script:GraphicsPresets[$ProfileName]
    $graphics=[ordered]@{SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset';RefreshPolicy=[string]$preset.RefreshPolicy;ScalingMode=[int]$preset.ScalingMode;Settings=$preset.Settings}
    $cfg=Get-CafeBackendCfgBase -ProfileName $ProfileName -Snapshot $snapshot
    $convars=$script:CapturedCS2Convars[$ProfileName]
    $binds=$script:CapturedCS2Binds[$ProfileName]
    if($convars -and $convars.Count){$cfg=Set-CafeCapturedConvarsInCfg -Content $cfg -Values $convars}
    if($binds -and $binds.Count){$cfg=Set-CafeCapturedBindsInCfg -Content $cfg -Binds $binds}
    if($script:PendingCfgSensitivity.ContainsKey($ProfileName)){
        $sensitivity=ConvertTo-CafeCS2Sensitivity -Value ([string]$script:PendingCfgSensitivity[$ProfileName])
        $cfg=Set-CS2CfgSensitivityText -Content $cfg -Sensitivity $sensitivity
    }
    $voice=[string]$values['VoicePushToTalkKey']
    if($voice){$cfg=Set-CafeVoiceBindingInCfg -Content $cfg -Key $voice}
    [void](Get-CafeCS2CfgSensitivity -Content $cfg)
    if($cfg -cne [string]$snapshot.Cfg -and $ConfirmCfgChanges){
        $preview=Get-CafeCfgChangePreview -CfgName $cfgName -Before ([string]$snapshot.Cfg) -After $cfg
        if(-not (& $ConfirmCfgChanges $preview)){return [pscustomobject]@{Canceled=$true}}
    }
    return [pscustomobject]@{Canceled=$false;Payload=([ordered]@{expectedRevision=$expected;profile=$profile;graphics=$graphics;cfg=$cfg})}
}
function Test-CafeBackendBundleMatch {
    param([Parameter(Mandatory=$true)]$Payload,[Parameter(Mandatory=$true)]$Snapshot)
    if([string]$Payload.cfg -cne [string]$Snapshot.Cfg){return $false}
    foreach($property in $Payload.profile.PSObject.Properties){
        $remote=$Snapshot.Profile.PSObject.Properties[$property.Name]
        if(-not $remote){return $false}
        if((ConvertTo-Json -InputObject $property.Value -Compress -Depth 8) -cne
           (ConvertTo-Json -InputObject $remote.Value -Compress -Depth 8)){return $false}
    }
    $expectedGraphics=ConvertTo-CafeGraphicsPreset -ProfileName ([string]$Payload.profile.ProfileName) -Preset $Payload.graphics
    $actualGraphics=$Snapshot.Graphics
    if([string]$expectedGraphics.RefreshPolicy -cne [string]$actualGraphics.RefreshPolicy -or
       [int]$expectedGraphics.ScalingMode -ne [int]$actualGraphics.ScalingMode){return $false}
    foreach($key in $expectedGraphics.Settings.Keys){
        if(-not $actualGraphics.Settings.Contains($key) -or [int]$expectedGraphics.Settings[$key] -ne [int]$actualGraphics.Settings[$key]){return $false}
    }
    return ($expectedGraphics.Settings.Count -eq $actualGraphics.Settings.Count)
}
function Complete-CafeBackendSync {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$Snapshot)
    $remote=ConvertFrom-Json -InputObject ($Snapshot.Profile|ConvertTo-Json -Depth 6 -Compress) -ErrorAction Stop
    $remote.CfgDownloadUrl=($script:BackendBaseUrl+'/v1/cfg/'+[string]$script:GamingProfiles[$ProfileName].ConfigFile)
    Import-ProfileValues -ProfileName $ProfileName -SavedProfile $remote -SourceLabel 'Backend'
    $script:GraphicsPresets[$ProfileName]=$Snapshot.Graphics
    $script:GamingProfiles[$ProfileName].ScalingMode=[int]$Snapshot.Graphics.ScalingMode
    $script:BackendRevisions[$ProfileName]=[int]$Snapshot.Revision
    $script:BackendSnapshots[$ProfileName]=$Snapshot
    $script:PendingSync[$ProfileName]=$false
    try{Save-ProfileSettings}catch{$script:PendingSync[$ProfileName]=$true;throw}
    if($script:BackendRevisionRollbackApprovals.ContainsKey($ProfileName) -and
       [int]$Snapshot.Revision -ge [int]$script:BackendRevisionRollbackApprovals[$ProfileName]){
        [void]$script:BackendRevisionRollbackApprovals.Remove($ProfileName)
    }
    [void]$script:PendingCfgSensitivity.Remove($ProfileName)
    [void]$script:PendingProfileCfgRestore.Remove($ProfileName)
    [void]$script:CapturedCS2Convars.Remove($ProfileName)
    [void]$script:CapturedCS2Binds.Remove($ProfileName)
    [void]$script:PendingTarget.Remove($ProfileName)
    Clear-CafeBackendQueue -ProfileName $ProfileName
    Write-Log ($ProfileName+' backend revision '+$Snapshot.Revision+' read-back verified; local pending edit cleared.')
}
function Sync-ProfileToBackend {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)][string]$Token,[scriptblock]$ConfirmCfgChanges)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown backend profile.'}
    if($script:PendingTarget[$ProfileName] -eq 'GitHubLegacy'){
        throw 'This edit was saved by the older GitHub-based launcher. Resolve or export it before backend sync; it will not be redirected automatically.'
    }
    if($Token.Length -lt 32){throw 'A backend sync token is required.'}
    $queue=Read-CafeBackendQueue -ProfileName $ProfileName
    if(-not $queue){
        $created=New-CafeBackendPayload -ProfileName $ProfileName -ConfirmCfgChanges $ConfirmCfgChanges
        if($created.Canceled){return [pscustomobject]@{Canceled=$true}}
        Save-CafeBackendQueue -ProfileName $ProfileName -Payload $created.Payload
        $queue=Read-CafeBackendQueue -ProfileName $ProfileName
    }
    $payload=$queue.Payload
    $current=Get-CafeBackendSnapshot -ProfileName $ProfileName
    if($current.Revision -ne [int]$payload.expectedRevision){
        if(Test-CafeBackendBundleMatch -Payload $payload -Snapshot $current){
            Complete-CafeBackendSync -ProfileName $ProfileName -Snapshot $current
            return [pscustomobject]@{Canceled=$false;Revision=$current.Revision;AlreadyAccepted=$true}
        }
        throw ('Backend revision conflict: expected '+$payload.expectedRevision+', current '+$current.Revision+'. Local edits remain pending for review.')
    }
    $uri=$script:BackendBaseUrl+'/v1/profiles/'+$ProfileName+'/sync'
    $headers=@{Authorization=('Bearer '+$Token);Accept='application/json'}
    try{
        [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $result=Invoke-RestMethod -Uri $uri -Method Put -Headers $headers -ContentType 'application/json' -Body ($payload|ConvertTo-Json -Depth 9 -Compress) -TimeoutSec 20 -MaximumRedirection 0 -ErrorAction Stop
        if([string]$result.profile -cne $ProfileName -or [int]$result.revision -lt 1){throw 'Backend did not confirm a valid profile revision.'}
        $readback=Get-CafeBackendSnapshot -ProfileName $ProfileName
        if($readback.Revision -ne [int]$result.revision -or -not(Test-CafeBackendBundleMatch -Payload $payload -Snapshot $readback)){
            throw 'Backend accepted the request, but read-back did not match. Local edits remain pending for retry.'
        }
        Complete-CafeBackendSync -ProfileName $ProfileName -Snapshot $readback
        return [pscustomobject]@{Canceled=$false;Revision=$readback.Revision;AlreadyAccepted=$false}
    }catch{
        $responseProperty=$_.Exception.PSObject.Properties['Response']
        if($responseProperty -and $responseProperty.Value){
            $status=[int]$responseProperty.Value.StatusCode
            if($status -eq 401 -or $status -eq 403){$script:BackendSyncToken=$null}
            if($status -eq 409){throw 'Backend revision conflict. Local edits remain pending; review the current backend profile before retrying.'}
        }
        throw
    }finally{$headers.Authorization=$null}
}
function Get-CafeBackendSyncToken {
    param($OwnerWindow)
    if(-not [string]::IsNullOrWhiteSpace([string]$script:BackendSyncToken)){return [string]$script:BackendSyncToken}
    $dialog=New-Object System.Windows.Forms.Form
    $dialog.Text='Backend sync authorization';$dialog.ClientSize=New-Object System.Drawing.Size(440,150)
    $dialog.StartPosition='CenterParent';$dialog.FormBorderStyle='FixedDialog';$dialog.MaximizeBox=$false;$dialog.MinimizeBox=$false
    $label=New-Object System.Windows.Forms.Label
    $label.Text='Enter the backend sync token for this session. It will not be saved.'
    $label.Location=New-Object System.Drawing.Point(16,16);$label.Size=New-Object System.Drawing.Size(410,38)
    $dialog.Controls.Add($label)
    $field=New-Object System.Windows.Forms.TextBox
    $field.Location=New-Object System.Drawing.Point(16,61);$field.Size=New-Object System.Drawing.Size(408,25)
    $field.UseSystemPasswordChar=$true
    $dialog.Controls.Add($field)
    $ok=New-Object System.Windows.Forms.Button
    $ok.Text='Continue';$ok.Location=New-Object System.Drawing.Point(208,105);$ok.Size=New-Object System.Drawing.Size(100,30)
    $ok.DialogResult=[System.Windows.Forms.DialogResult]::OK;$dialog.Controls.Add($ok)
    $cancel=New-Object System.Windows.Forms.Button
    $cancel.Text='Cancel';$cancel.Location=New-Object System.Drawing.Point(324,105);$cancel.Size=New-Object System.Drawing.Size(100,30)
    $cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel;$dialog.Controls.Add($cancel)
    $dialog.AcceptButton=$ok;$dialog.CancelButton=$cancel
    try{
        if($dialog.ShowDialog($OwnerWindow) -ne [System.Windows.Forms.DialogResult]::OK){return $null}
        $token=[string]$field.Text
        if($token.Length -lt 32){throw 'Backend sync token must be at least 32 characters.'}
        $script:BackendSyncToken=$token
        return $token
    }finally{$field.Clear();$dialog.Dispose()}
}
function Sync-ProfileToGitHub {
    param([Parameter(Mandatory=$true)][string]$ProfileName, [Parameter(Mandatory=$true)][string]$Token,[scriptblock]$ConfirmCfgChanges)
    if (-not $script:GamingProfiles.Contains($ProfileName)) { throw "Unknown profile: $ProfileName" }
    $cfgName=[string]$script:GamingProfiles[$ProfileName].ConfigFile
    $expectedCfg=(($ProfileName -replace 'Mode$','').ToLowerInvariant()+'.cfg')
    if($cfgName -ne $expectedCfg -or $cfgName -notmatch '^[a-z0-9_-]+\.cfg$'){
        throw ('Refusing to modify unexpected CFG filename: '+$cfgName)
    }
    $path = "profiles/$ProfileName.json"
    $uri = "https://api.github.com/repos/$($script:GithubRepo)/contents/$path"
    $graphicsPath="graphics/$ProfileName.json"
    $graphicsUri="https://api.github.com/repos/$($script:GithubRepo)/contents/$graphicsPath"
    $headers = @{
        'Authorization'="Bearer $Token"
        'Accept'='application/vnd.github+json'
        'User-Agent'='CafeLauncher-ProfileSync'
        'X-GitHub-Api-Version'='2022-11-28'
        'Cache-Control'='no-cache'
        Pragma='no-cache'
    }
    $existingSha = $null
    $existingGraphicsSha=$null
    $currentGraphics=$null
    $graphicsUploaded=$false
    $profileUploaded=$false
    $cfgBody=$null
    $cfgUploaded=$false
    $readbackFailed=$false
    $cfgStatus='validated and left unchanged'
    $capturedConvars=$null
    if($script:CapturedCS2Convars.ContainsKey($ProfileName)){$capturedConvars=$script:CapturedCS2Convars[$ProfileName]}
    $capturedBinds=$null
    if($script:CapturedCS2Binds.ContainsKey($ProfileName)){$capturedBinds=$script:CapturedCS2Binds[$ProfileName]}
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    try {
        $current = Invoke-CafeGitHubRestMethod -Uri ($uri + '?ref=' + $script:GithubBranch) -Method Get -Headers $headers -TimeoutSec 20 -MaximumRedirection 0
        $existingSha = [string]$current.sha
    } catch {
        $status = $null
        $responseProp=$_.Exception.PSObject.Properties['Response']
        if($responseProp -and $responseProp.Value){$status=[int]$responseProp.Value.StatusCode}
        if ($status -ne 404) { throw "GitHub authorization or file read failed (HTTP $status)." }
    }

    try {
        $currentGraphics=Invoke-CafeGitHubRestMethod -Uri ($graphicsUri+'?ref='+$script:GithubBranch) -Method Get -Headers $headers -TimeoutSec 20 -MaximumRedirection 0
        if($currentGraphics.type -ne 'file' -or $currentGraphics.path -ne $graphicsPath -or
           [string]$currentGraphics.sha -notmatch '^[a-fA-F0-9]{40}$' -or
           $currentGraphics.encoding -ne 'base64' -or [string]::IsNullOrWhiteSpace([string]$currentGraphics.content) -or
           [int64]$currentGraphics.size -gt 1048576){throw ('Invalid GitHub graphics metadata for '+$graphicsPath)}
        $existingGraphicsSha=[string]$currentGraphics.sha
    }catch{
        $status=$null
        $responseProp=$_.Exception.PSObject.Properties['Response']
        if($responseProp -and $responseProp.Value){$status=[int]$responseProp.Value.StatusCode}
        if($status -ne 404){throw ('GitHub graphics preset read failed (HTTP '+$status+'): '+$_.Exception.Message)}
    }

    $payload = [ordered]@{ SchemaVersion=1; ProfileName=$ProfileName }
    $values = Export-ProfileValues -ProfileName $ProfileName
    if ($null -eq $values -or $values -isnot [System.Collections.IDictionary]) {
        throw "Cannot sync ${ProfileName}: the profile exporter returned no valid settings."
    }
    foreach ($key in @($values.Keys)) { $payload[$key] = $values[$key] }
    $json = $payload | ConvertTo-Json -Depth 5
    $body = @{
        message="Update $ProfileName settings from CafeLauncher"
        content=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json + "`n"))
        branch=$script:GithubBranch
    }
    if ($existingSha) { $body.sha = $existingSha }
    $graphicsPreset=Get-ProfileGraphicsPreset -ProfileName $ProfileName
    $graphicsPreset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $graphicsPreset
    $graphicsPayload=[ordered]@{
        SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset'
        RefreshPolicy=[string]$graphicsPreset.RefreshPolicy;ScalingMode=[int]$graphicsPreset.ScalingMode
        Settings=$graphicsPreset.Settings
    }
    $graphicsJson=$graphicsPayload|ConvertTo-Json -Depth 6
    $graphicsChanged=$true
    if($currentGraphics){
        try{
            $currentGraphicsJson=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(([string]$currentGraphics.content -replace '\s','')))|ConvertFrom-Json -ErrorAction Stop
            $currentGraphicsPreset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $currentGraphicsJson
            $currentGraphicsPayload=[ordered]@{
                SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset'
                RefreshPolicy=[string]$currentGraphicsPreset.RefreshPolicy;ScalingMode=[int]$currentGraphicsPreset.ScalingMode
                Settings=$currentGraphicsPreset.Settings
            }
            $graphicsChanged=(($currentGraphicsPayload|ConvertTo-Json -Depth 6 -Compress) -cne ($graphicsPayload|ConvertTo-Json -Depth 6 -Compress))
        }catch{
            $graphicsChanged=$true
        }
    }
    $graphicsBody=@{
        message="Update $ProfileName CS2 graphics preset from CafeLauncher"
        content=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($graphicsJson+"`n"))
        branch=$script:GithubBranch
    }
    if($existingGraphicsSha){$graphicsBody.sha=$existingGraphicsSha}
    $cfgRemote=Get-GitHubCfgFromContentsApi -Repo $script:GithubRepo -Branch $script:GithubBranch -Path $cfgName -Headers $headers
    $cfgText=[string]$cfgRemote.Content
    $cfgSensitivity=[string]$cfgRemote.Sensitivity
    $sensValue=$null
    if($script:PendingCfgSensitivity.ContainsKey($ProfileName)){
        $sensValue=ConvertTo-CafeCS2Sensitivity -Value ([string]$script:PendingCfgSensitivity[$ProfileName])
    }elseif($capturedConvars -and $capturedConvars.Contains('sensitivity')){
        $sensValue=ConvertTo-CafeCS2Sensitivity -Value ([string]$capturedConvars['sensitivity'])
    }
    $voiceKey=[string]$values['VoicePushToTalkKey']
    $newCfgText=$cfgText
    if($capturedConvars -and $capturedConvars.Count -gt 0){$newCfgText=Set-CafeCapturedConvarsInCfg -Content $newCfgText -Values $capturedConvars}
    if($capturedBinds -and $capturedBinds.Count -gt 0){$newCfgText=Set-CafeCapturedBindsInCfg -Content $newCfgText -Binds $capturedBinds}
    if($null -ne $sensValue){$newCfgText=Set-CS2CfgSensitivityText -Content $newCfgText -Sensitivity $sensValue}
    if($voiceKey){$newCfgText=Set-CafeVoiceBindingInCfg -Content $newCfgText -Key $voiceKey}
    $finalSensitivity=Get-CafeCS2CfgSensitivity -Content $newCfgText
    if($newCfgText -cne $cfgText){
        $cfgUri="https://api.github.com/repos/$($script:GithubRepo)/contents/$cfgName"
        $cfgBody=@{
            message="Sync $cfgName captured CS2 settings from CafeLauncher"
            content=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($newCfgText))
            branch=$script:GithubBranch
            sha=[string]$cfgRemote.BlobSha
        }
    }elseif($null -ne $sensValue){
        $cfgStatus='already has the requested sensitivity'
    }
    try {
        if($cfgBody -and $ConfirmCfgChanges){
            $cfgPreview=Get-CafeCfgChangePreview -CfgName $cfgName -Before $cfgText -After $newCfgText
            if(-not (& $ConfirmCfgChanges $cfgPreview)){
                return [pscustomobject]@{Canceled=$true;Preview=$cfgPreview}
            }
        }
        if($cfgBody){
            $cfgResponse=Invoke-CafeGitHubRestMethod -Uri $cfgUri -Method Put -Headers $headers -ContentType 'application/json' -Body ($cfgBody | ConvertTo-Json -Depth 5 -Compress) -TimeoutSec 25 -MaximumRedirection 0
            if(-not $cfgResponse.commit.sha){throw ('CFG write was not confirmed for '+$cfgName)}
            $cfgUploaded=$true
            $cfgStatus='updated selected CS2 sensitivity, convars, and binds'
            Write-Log ("GitHub CFG settings saved to "+$cfgName+"; commit="+$cfgResponse.commit.sha)
            $cfgReadback=Get-GitHubCfgFromContentsApi -Repo $script:GithubRepo -Branch $script:GithubBranch -Path $cfgName -Headers $headers
            if($cfgReadback.Sensitivity -cne $finalSensitivity){throw 'GitHub did not confirm the requested CS2 sensitivity.'}
            if($voiceKey -and (Get-CafeVoiceBindingFromCfg -Content $cfgReadback.Content) -cne $voiceKey){throw 'GitHub did not confirm the requested push-to-talk binding.'}
            if($capturedBinds -and $capturedBinds.Count){$readbackBinds=Get-CafeCS2CfgBindMap -Content $cfgReadback.Content -Keys @($capturedBinds.Keys);foreach($key in $capturedBinds.Keys){if(-not $readbackBinds.ContainsKey($key) -or [string]$readbackBinds[$key] -cne [string]$capturedBinds[$key]){throw ('GitHub did not confirm captured bind '+$key+'.')}}}
        }
        $result = Invoke-CafeGitHubRestMethod -Uri $uri -Method Put -Headers $headers -ContentType 'application/json' -Body ($body | ConvertTo-Json -Depth 5 -Compress) -TimeoutSec 25 -MaximumRedirection 0
        if (-not $result.commit.sha) { throw 'GitHub did not return a successful commit.' }
        $profileUploaded=$true
        if($graphicsChanged){
            $graphicsResult=Invoke-CafeGitHubRestMethod -Uri $graphicsUri -Method Put -Headers $headers -ContentType 'application/json' -Body ($graphicsBody|ConvertTo-Json -Depth 6 -Compress) -TimeoutSec 25 -MaximumRedirection 0
            if(-not $graphicsResult.commit.sha){throw ('GitHub did not confirm '+$graphicsPath+' update.')}
            $graphicsUploaded=$true
            Clear-ProfileGraphicsHistoryCache -ProfileName $ProfileName
        }

        $readbackFailed=$true
        $fresh=[guid]::NewGuid().ToString('N')
        $profileReadUrl=$uri+'?ref='+[Uri]::EscapeDataString([string]$script:GithubBranch)+'&fresh='+$fresh
        $remoteProfile=Invoke-CafeGitHubRestMethod -Uri $profileReadUrl -Method Get -Headers $headers -TimeoutSec 20 -MaximumRedirection 0
        if($remoteProfile.type -ne 'file' -or $remoteProfile.path -cne $path -or
           $remoteProfile.encoding -ne 'base64' -or [string]$remoteProfile.sha -notmatch '^[a-fA-F0-9]{40}$' -or
           [string]::IsNullOrWhiteSpace([string]$remoteProfile.content) -or [int64]$remoteProfile.size -gt 65536){
            throw ('GitHub returned invalid profile read-back metadata for '+$path)
        }
        $remoteProfileJson=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(([string]$remoteProfile.content -replace '\s','')))
        $verifiedProfile=ConvertFrom-Json -InputObject $remoteProfileJson -ErrorAction Stop
        if($verifiedProfile.ProfileName -cne $ProfileName -or [int]$verifiedProfile.SchemaVersion -ne 1){
            throw ('GitHub profile read-back identity/schema did not match '+$ProfileName)
        }
        if($verifiedProfile.PSObject.Properties['CS2Sensitivity']){throw 'GitHub profile still contains the retired CS2Sensitivity field.'}
        foreach($key in @($values.Keys)){
            $remoteProperty=$verifiedProfile.PSObject.Properties[$key]
            if(-not $remoteProperty){throw ('GitHub profile read-back is missing '+$key)}
            $expectedValue=ConvertTo-Json -InputObject $values[$key] -Compress -Depth 5
            $actualValue=ConvertTo-Json -InputObject $remoteProperty.Value -Compress -Depth 5
            if($actualValue -cne $expectedValue){throw ('GitHub profile read-back mismatch for '+$key)}
        }

        $graphicsReadUrl=$graphicsUri+'?ref='+[Uri]::EscapeDataString([string]$script:GithubBranch)+'&fresh='+$fresh
        $remoteGraphics=Invoke-CafeGitHubRestMethod -Uri $graphicsReadUrl -Method Get -Headers $headers -TimeoutSec 20 -MaximumRedirection 0
        if($remoteGraphics.type -ne 'file' -or $remoteGraphics.path -cne $graphicsPath -or
           $remoteGraphics.encoding -ne 'base64' -or [string]$remoteGraphics.sha -notmatch '^[a-fA-F0-9]{40}$' -or
           [string]::IsNullOrWhiteSpace([string]$remoteGraphics.content) -or [int64]$remoteGraphics.size -gt 1048576){
            throw ('GitHub returned invalid graphics read-back metadata for '+$graphicsPath)
        }
        $remoteGraphicsJson=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(([string]$remoteGraphics.content -replace '\s','')))
        $verifiedGraphics=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset (ConvertFrom-Json -InputObject $remoteGraphicsJson -ErrorAction Stop)
        $verifiedGraphicsPayload=[ordered]@{
            SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset'
            RefreshPolicy=[string]$verifiedGraphics.RefreshPolicy;ScalingMode=[int]$verifiedGraphics.ScalingMode
            Settings=$verifiedGraphics.Settings
        }
        if(($verifiedGraphicsPayload|ConvertTo-Json -Depth 6 -Compress) -cne ($graphicsPayload|ConvertTo-Json -Depth 6 -Compress)){
            throw ('GitHub graphics read-back does not match the selected preset in '+$graphicsPath)
        }

        foreach($key in @($values.Keys)){
            $verifiedProperty=$verifiedProfile.PSObject.Properties[$key]
            $script:GamingProfiles[$ProfileName][$key]=$verifiedProperty.Value
        }
        $script:GraphicsPresets[$ProfileName]=$verifiedGraphics
        $script:GamingProfiles[$ProfileName].ScalingMode=[int]$verifiedGraphics.ScalingMode
        [void]$script:PendingCfgSensitivity.Remove($ProfileName)
        if($script:CapturedCS2Convars.ContainsKey($ProfileName)){[void]$script:CapturedCS2Convars.Remove($ProfileName)}
        if($script:CapturedCS2Binds.ContainsKey($ProfileName)){[void]$script:CapturedCS2Binds.Remove($ProfileName)}
        $script:VerifiedProfileState[$ProfileName]=@{BlobSha=[string]$remoteProfile.sha;CommitSha=[string]$result.commit.sha}
        $readbackFailed=$false
        if($graphicsChanged){
            Write-Log ("GitHub sync and read-back verified: "+$path+" and "+$graphicsPath+"; "+$cfgName+" "+$cfgStatus+"; profile commit="+$result.commit.sha+"; graphics commit="+$graphicsResult.commit.sha)
        }else{
            Write-Log ("GitHub sync and read-back verified: "+$path+" updated; "+$graphicsPath+" already matched the selected preset; no redundant graphics revision created.")
        }
    } catch {
        $status = $null
        $responseProp=$_.Exception.PSObject.Properties['Response']
        if($responseProp -and $responseProp.Value){$status=[int]$responseProp.Value.StatusCode}
        $detail=if ($status -eq 401 -or $status -eq 403) {
            'GitHub refused the token. Check Contents: Read and write permission.'
        } elseif($status -eq 409 -or $status -eq 422) {
            'GitHub file versions changed; reload and retry.'
        } else { $_.Exception.Message }
        if($readbackFailed){
            throw ("GitHub accepted the upload, but read-back verification failed. Local settings remain pending; retry Save & Sync. "+$detail)
        }
        if($cfgUploaded -or $profileUploaded){
            $savedFiles=New-Object 'System.Collections.Generic.List[string]'
            $remainingFiles=New-Object 'System.Collections.Generic.List[string]'
            if($cfgUploaded){$savedFiles.Add($cfgName)}elseif($cfgBody){$remainingFiles.Add($cfgName)}
            if($profileUploaded){$savedFiles.Add($path)}else{$remainingFiles.Add($path)}
            if($graphicsUploaded){$savedFiles.Add($graphicsPath)}elseif($graphicsChanged){$remainingFiles.Add($graphicsPath)}
            throw ("PARTIAL SYNC: saved ["+($savedFiles -join ', ')+"]. Not confirmed ["+($remainingFiles -join ', ') +"]. Retry Save & Sync. "+$detail)
        }
        throw ("GitHub sync failed; neither file was confirmed updated. "+$detail)
    } finally {
        $headers.Authorization = $null
        $body.content = $null
        if($cfgBody){$cfgBody.content=$null}
        if($graphicsBody){$graphicsBody.content=$null}
    }
}

function New-EditorLabel {
    param($Window, [string]$Caption, [int]$X, [int]$Y, [int]$Width=200)
    $label = New-Object System.Windows.Forms.Label
    $label.Text=$Caption
    $label.ForeColor=$script:EditorTextColor
    $label.Location=New-Object System.Drawing.Point($X,$Y)
    $label.Size=New-Object System.Drawing.Size($Width,23)
    $Window.Controls.Add($label)
    return $label
}

function New-EditorNumber {
    param($Window, [int]$X, [int]$Y, [int]$Min, [int]$Max, [int]$Value, [int]$Width=180)
    $n = New-Object System.Windows.Forms.NumericUpDown
    $n.Location=New-Object System.Drawing.Point($X,$Y)
    $n.Size=New-Object System.Drawing.Size($Width,28)
    $n.Minimum=[decimal]$Min
    $n.Maximum=[decimal]$Max
    $n.Value=[decimal]$Value
    $Window.Controls.Add($n)
    return $n
}

if (-not ('CafeEditorScrollComboBox' -as [type])) {
    Add-Type -ReferencedAssemblies @('System.Windows.Forms','System.Drawing') -TypeDefinition @'
using System;
using System.Drawing;
using System.Windows.Forms;

public sealed class CafeEditorScrollComboBox : ComboBox {
    protected override void OnMouseWheel(MouseEventArgs e) {
        if (this.DroppedDown) {
            base.OnMouseWheel(e);
            return;
        }
        CafeEditorWheelScroll.ScrollParent(this, e);
    }
}

public sealed class CafeEditorScrollNumericUpDown : NumericUpDown {
    protected override void OnMouseWheel(MouseEventArgs e) {
        CafeEditorWheelScroll.ScrollParent(this, e);
    }
}

public sealed class CafeEditorScrollTextBox : TextBox {
    protected override void OnMouseWheel(MouseEventArgs e) {
        CafeEditorWheelScroll.ScrollParent(this, e);
    }
}

public static class CafeEditorWheelScroll {
    public static void ScrollParent(Control source, MouseEventArgs e) {
        for (Control control = source.Parent; control != null; control = control.Parent) {
            ScrollableControl container = control as ScrollableControl;
            if (container == null || !container.AutoScroll || !container.VerticalScroll.Visible) continue;
            ScrollContainer(container, e.Delta);
            return;
        }
        // Ignore wheel input when no scrollable editor tab contains the control.
    }

    public static void ScrollContainer(ScrollableControl container, int delta) {
        if (container == null || !container.AutoScroll || !container.VerticalScroll.Visible) return;
        int lines = SystemInformation.MouseWheelScrollLines;
        int amount = lines < 0 ? container.VerticalScroll.LargeChange :
            Math.Max(1, lines) * Math.Max(16, container.VerticalScroll.SmallChange);
        int current = -container.AutoScrollPosition.Y;
        int upper = Math.Max(0, container.VerticalScroll.Maximum - container.VerticalScroll.LargeChange + 1);
        int next = Math.Max(0, Math.Min(upper, current - (delta * amount / 120)));
        container.AutoScrollPosition = new Point(-container.AutoScrollPosition.X, next);
    }
}

public sealed class CafeProfileEditorWheelMessageFilter : IMessageFilter {
    private readonly TabControl tabs;

    public CafeProfileEditorWheelMessageFilter(TabControl editorTabs) {
        tabs = editorTabs;
    }

    public bool PreFilterMessage(ref Message message) {
        if (message.Msg != 0x020A) return false;
        long coordinates = message.LParam.ToInt64();
        Point cursor = new Point((short)(coordinates & 0xffff), (short)((coordinates >> 16) & 0xffff));
        int delta = (short)((message.WParam.ToInt64() >> 16) & 0xffff);
        return HandleWheel(cursor, delta);
    }

    public bool HandleWheel(Point cursor, int delta) {
        if (tabs == null || tabs.IsDisposed || tabs.SelectedTab == null) return false;
        TabPage page = tabs.SelectedTab;
        if (!page.RectangleToScreen(page.ClientRectangle).Contains(cursor)) return false;
        CafeEditorWheelScroll.ScrollContainer(page, delta);
        // Consume the original message even at the scroll limits so a control cannot change value.
        return true;
    }
}
'@
}

function New-EditorTabGrid {
    param($Page,[int]$Rows)
    $grid=New-Object System.Windows.Forms.TableLayoutPanel
    $grid.Dock='Top'
    $grid.AutoSize=$true
    $grid.AutoSizeMode='GrowAndShrink'
    $grid.ColumnCount=2
    $grid.RowCount=$Rows
    $grid.Padding=New-Object System.Windows.Forms.Padding(10,12,10,10)
    [void]$grid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',50)))
    [void]$grid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',50)))
    for($i=0;$i -lt $Rows;$i++){
        [void]$grid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',75)))
    }
    $Page.Controls.Add($grid)
    return $grid
}
function Add-EditorTabField {
    param($Grid,[string]$Title,$Control,[int]$Column,[int]$Row)
    $cell=New-Object System.Windows.Forms.TableLayoutPanel
    $cell.Dock='Fill'
    $cell.ColumnCount=1
    $cell.RowCount=2
    $cell.Margin=New-Object System.Windows.Forms.Padding(7,4,7,4)
    [void]$cell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',28)))
    [void]$cell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
    $caption=New-Object System.Windows.Forms.Label
    $caption.Text=$Title
    $caption.ForeColor=$WHITE
    $caption.Dock='Fill'
    $caption.AutoEllipsis=$true
    $caption.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $cell.Controls.Add($caption,0,0)
    $Control.Dock='Fill'
    $Control.Margin=New-Object System.Windows.Forms.Padding(0,0,0,3)
    $cell.Controls.Add($Control,0,1)
    $Grid.Controls.Add($cell,$Column,$Row)
    return $cell
}
function Add-EditorTabFullRowField {
    param($Grid,[string]$Title,$Control,[int]$Row)
    $cell=New-Object System.Windows.Forms.TableLayoutPanel
    $cell.Dock='Fill'
    $cell.ColumnCount=2
    $cell.RowCount=1
    $cell.Margin=New-Object System.Windows.Forms.Padding(7,4,7,4)
    [void]$cell.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',60)))
    [void]$cell.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',40)))
    $caption=New-Object System.Windows.Forms.Label
    $caption.Text=$Title
    $caption.ForeColor=$WHITE
    $caption.Dock='Fill'
    $caption.AutoEllipsis=$true
    $caption.TextAlign=[System.Drawing.ContentAlignment]::MiddleLeft
    $caption.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $cell.Controls.Add($caption,0,0)
    $Control.Dock='Fill'
    $Control.Margin=New-Object System.Windows.Forms.Padding(7,0,7,3)
    $cell.Controls.Add($Control,1,0)
    $Grid.Controls.Add($cell,0,$Row)
    $Grid.SetColumnSpan($cell,2)
    return $cell
}
function New-EditorTabNumber {
    param($Grid,[string]$Title,[int]$Column,[int]$Row,[int]$Min,[int]$Max,[int]$Value)
    $numeric=New-Object CafeEditorScrollNumericUpDown
    $numeric.Minimum=[decimal]$Min
    $numeric.Maximum=[decimal]$Max
    $numeric.Value=[decimal]$Value
    [void](Add-EditorTabField -Grid $Grid -Title $Title -Control $numeric -Column $Column -Row $Row)
    return $numeric
}
function New-EditorTabChoice {
    param($Grid,[string]$Title,[int]$Column,[int]$Row,[string[]]$Labels,[object[]]$Values,[object]$SelectedValue)
    if($Labels.Count -ne $Values.Count -or $Labels.Count -lt 1){throw 'Choice control options are invalid.'}
    $choice=New-Object CafeEditorScrollComboBox
    $choice.DropDownStyle='DropDownList'
    [void]$choice.Items.AddRange([object[]]$Labels)
    $choice.Tag=$Values
    $choice.SelectedIndex=0
    for($i=0;$i -lt $Values.Count;$i++){
        if([string]$Values[$i] -ceq [string]$SelectedValue){$choice.SelectedIndex=$i;break}
    }
    [void](Add-EditorTabField -Grid $Grid -Title $Title -Control $choice -Column $Column -Row $Row)
    return $choice
}
function New-EditorTabFullRowChoice {
    param($Grid,[string]$Title,[int]$Row,[string[]]$Labels,[object[]]$Values,[object]$SelectedValue)
    if($Labels.Count -ne $Values.Count -or $Labels.Count -lt 1){throw 'Choice control options are invalid.'}
    $choice=New-Object CafeEditorScrollComboBox
    $choice.DropDownStyle='DropDownList'
    [void]$choice.Items.AddRange([object[]]$Labels)
    $choice.Tag=$Values
    $choice.SelectedIndex=0
    for($i=0;$i -lt $Values.Count;$i++){
        if([string]$Values[$i] -ceq [string]$SelectedValue){$choice.SelectedIndex=$i;break}
    }
    if($choice.SelectedIndex -lt 0 -or [string]$Values[$choice.SelectedIndex] -cne [string]$SelectedValue){
        [void]$choice.Items.Add(('Saved value (preserved): '+[string]$SelectedValue))
        $choice.Tag=[object[]](@($Values)+@([string]$SelectedValue))
        $choice.SelectedIndex=$choice.Items.Count-1
    }
    [void](Add-EditorTabFullRowField -Grid $Grid -Title $Title -Control $choice -Row $Row)
    return $choice
}
function Set-EditorTabChoiceValue {
    param([System.Windows.Forms.ComboBox]$Choice,[object]$Value)
    for($i=0;$i -lt $Choice.Tag.Count;$i++){
        if([string]$Choice.Tag[$i] -ceq [string]$Value){$Choice.SelectedIndex=$i;return}
    }
    [void]$Choice.Items.Add(('Saved value (preserved): '+[string]$Value))
    $Choice.Tag=[object[]](@($Choice.Tag)+@([string]$Value))
    $Choice.SelectedIndex=$Choice.Items.Count-1
}
function Get-CafeCS2AntiAliasingOptions {
    return @(
        [pscustomobject]@{Label='None';Value='0|0'}
        [pscustomobject]@{Label='CMAA2';Value='0|1'}
        [pscustomobject]@{Label='2X MSAA';Value='2|0'}
        [pscustomobject]@{Label='4X MSAA';Value='4|0'}
        [pscustomobject]@{Label='8X MSAA';Value='8|0'}
    )
}
function ConvertTo-CafeCS2AntiAliasingChoiceValue {
    param([int]$MSAASamples,[int]$CMAA)
    return ([string]$MSAASamples+'|'+[string]$CMAA)
}
function ConvertFrom-CafeCS2AntiAliasingChoiceValue {
    param([Parameter(Mandatory=$true)][string]$Value)
    if($Value -notmatch '^(?<samples>\d+)\|(?<cmaa>[01])$'){
        throw 'Anti-aliasing selection is invalid; choose a listed CS2 option.'
    }
    $samples=0;$cmaa=0
    if(-not [int]::TryParse($Matches.samples,[Globalization.NumberStyles]::Integer,[Globalization.CultureInfo]::InvariantCulture,[ref]$samples) -or
       -not [int]::TryParse($Matches.cmaa,[Globalization.NumberStyles]::Integer,[Globalization.CultureInfo]::InvariantCulture,[ref]$cmaa)){
        throw 'Anti-aliasing selection is invalid; choose a listed CS2 option.'
    }
    return [pscustomobject]@{MSAASamples=$samples;CMAA=$cmaa}
}
function Add-EditorTabWide {
    param($Grid,$Control,[int]$Row)
    $Control.Dock='Fill'
    $Control.Margin=New-Object System.Windows.Forms.Padding(13,9,13,5)
    $Control.AutoSize=$false
    $Grid.Controls.Add($Control,0,$Row)
    $Grid.SetColumnSpan($Control,2)
}
function Add-EditorTabSectionHeading {
    param($Grid,[string]$Title,[int]$Row)
    $Grid.RowStyles[$Row].Height=40
    $heading=New-Object System.Windows.Forms.Label
    $heading.Text=$Title
    $heading.Dock='Fill'
    $heading.Margin=New-Object System.Windows.Forms.Padding(13,6,13,0)
    $heading.ForeColor=$WHITE
    $heading.TextAlign=[System.Drawing.ContentAlignment]::MiddleLeft
    $heading.Font=New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Bold)
    $Grid.Controls.Add($heading,0,$Row)
    $Grid.SetColumnSpan($heading,2)
    return $heading
}

function Show-ProfileEditor {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$CaptureOnOpen)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw "Unknown profile: $ProfileName"}
    if(-not (Resolve-PendingProfileChanges -ProfileName $ProfileName)){return}
    $refreshResult=Refresh-ProfileFromBackend -ProfileName $ProfileName -PassThruSnapshot
    $editorSnapshot=$null
    if($refreshResult -and $refreshResult.PSObject.Properties['Profile'] -and $refreshResult.PSObject.Properties['Graphics'] -and $refreshResult.PSObject.Properties['Cfg']){
        $editorSnapshot=$refreshResult
        $profileSource=[string]$editorSnapshot.Source
    }else{$profileSource=[string]$refreshResult}
    if(-not (Confirm-LocalProfileApply -ProfileName $ProfileName -Source $profileSource -Action edit)){return}
    if($editorSnapshot){
        $graphicsPreset=Get-ProfileGraphicsPreset -ProfileName $ProfileName -CloudSnapshot $editorSnapshot
    }else{
        try{
            $graphicsPreset=Get-ProfileGraphicsPreset -ProfileName $ProfileName -LocalOnly
        }catch{
            [void][System.Windows.Forms.MessageBox]::Show(
                ("No valid local graphics preset is available:`n"+$_.Exception.Message),
                'CS2 Graphics Unavailable','OK','Warning')
            return
        }
        $message="CafeLauncher could not verify the latest backend or GitHub mirror CS2 graphics preset for $ProfileName.`r`n`r`nUse the available local graphics copy anyway? It may be older than the cloud copy.`r`n`r`nYes = open using local graphics; No = cancel."
        $answer=[System.Windows.Forms.MessageBox]::Show($message,'Confirm local CS2 graphics','YesNo','Warning','Button2')
        if($answer -ne [System.Windows.Forms.DialogResult]::Yes){return}
        Write-Log "$ProfileName editor using explicitly confirmed local CS2 graphics after backend and mirror refresh failed." 'WARN'
    }
    try{
        if($editorSnapshot){$cfgSensitivity=Get-ProfileCfgSensitivity -ProfileName $ProfileName -CloudSnapshot $editorSnapshot}
        else{$cfgSensitivity=Get-ProfileCfgSensitivity -ProfileName $ProfileName -LocalProfileConfirmed:($profileSource -in @('LocalFallback','LocalPending')) -LocalOnly}
    }catch{
        [void][System.Windows.Forms.MessageBox]::Show(
            ("The selected profile's CS2 CFG sensitivity could not be verified:`n"+$_.Exception.Message),
            'CS2 Sensitivity Unavailable','OK','Warning')
        return
    }
    $p = $script:GamingProfiles[$ProfileName]
    if (-not $p) { throw "Unknown profile: $ProfileName" }
    $pendingSyncState = $script:PendingSync
    $pendingTargetState = $script:PendingTarget
    $graphicsPresetState = $script:GraphicsPresets
    $capturedCS2ConvarsState = $script:CapturedCS2Convars
    $capturedCS2BindsState=$script:CapturedCS2Binds
    $pendingCfgSensitivityState=$script:PendingCfgSensitivity
    $pendingProfileCfgRestoreState=$script:PendingProfileCfgRestore
    $backendRetryBlockedState=$script:BackendRetryBlocked
    if ($null -eq $pendingSyncState -or $pendingSyncState -isnot [System.Collections.IDictionary] -or
        $null -eq $capturedCS2ConvarsState -or $capturedCS2ConvarsState -isnot [System.Collections.IDictionary] -or
        $null -eq $capturedCS2BindsState -or $capturedCS2BindsState -isnot [System.Collections.IDictionary] -or
        $null -eq $pendingCfgSensitivityState -or $pendingCfgSensitivityState -isnot [System.Collections.IDictionary] -or
        $null -eq $pendingProfileCfgRestoreState -or $pendingProfileCfgRestoreState -isnot [System.Collections.IDictionary] -or
        $null -eq $backendRetryBlockedState -or $backendRetryBlockedState -isnot [System.Collections.IDictionary]) {
        throw 'Profile editor shared state is missing; cannot safely edit this profile.'
    }

    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = "EDITING: $ProfileName - CafeLauncher"
    $dialog.ClientSize = New-Object System.Drawing.Size(740,600)
    $dialog.MinimumSize = New-Object System.Drawing.Size(740,620)
    $dialog.StartPosition = 'CenterParent'
    $dialog.FormBorderStyle = 'Sizable'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.ShowInTaskbar = $false
    $dialog.BackColor = $BG
    $dialog.ForeColor = $WHITE
    $dialog.Font = New-Object System.Drawing.Font('Segoe UI',10)
    $script:EditorTextColor = $WHITE

    $editorRoot = New-Object System.Windows.Forms.TableLayoutPanel
    $editorRoot.Dock = 'Fill'
    $editorRoot.ColumnCount = 1
    $editorRoot.RowCount = 3
    [void]$editorRoot.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',76)))
    [void]$editorRoot.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
    [void]$editorRoot.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',136)))
    $dialog.Controls.Add($editorRoot)

    $intro = New-Object System.Windows.Forms.Panel
    $intro.Dock='Fill'
    $intro.Padding=New-Object System.Windows.Forms.Padding(20,12,20,0)
    $editorRoot.Controls.Add($intro,0,0)
    $introTitle=New-Object System.Windows.Forms.Label
    $introTitle.Text="EDITING: $($ProfileName.ToUpperInvariant())"
    $introTitle.Dock='Top'
    $introTitle.Height=32
    $introTitle.Font=New-Object System.Drawing.Font('Segoe UI',17,[System.Drawing.FontStyle]::Bold)
    $introTitle.ForeColor=$script:ProfileAccentColors[$ProfileName]
    $intro.Controls.Add($introTitle)
    $introSubtitle=New-Object System.Windows.Forms.Label
    $introSubtitle.Text='Mouse, NVIDIA/display, CS2 and app preferences'
    $introSubtitle.Dock='Bottom'
    $introSubtitle.Height=23
    $introSubtitle.ForeColor=$MUTED
    $introSubtitle.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $intro.Controls.Add($introSubtitle)

    $editorTabs=New-Object System.Windows.Forms.TabControl
    $editorTabs.Dock='Fill'
    $editorTabs.Margin=New-Object System.Windows.Forms.Padding(17,0,17,3)
    $editorRoot.Controls.Add($editorTabs,0,1)
    $mousePage=New-Object System.Windows.Forms.TabPage
    $mousePage.Text='Mouse'
    $displayPage=New-Object System.Windows.Forms.TabPage
    $displayPage.Text='NVIDIA / Display'
    $cs2Page=New-Object System.Windows.Forms.TabPage
    $cs2Page.Text='CS2 / Apps'
    foreach($page in @($mousePage,$displayPage,$cs2Page)){
        $page.BackColor=$PANEL
        $page.ForeColor=$WHITE
        $page.AutoScroll=$true
        [void]$editorTabs.TabPages.Add($page)
    }

    $mouseGrid=New-EditorTabGrid -Page $mousePage -Rows 5
    $pointerSpeedValues=@(1,2,4,6,8,10,12,14,16,18,20)
    $pointerSpeedLabels=@(
        '1/11';'2/11';'3/11';'4/11';'5/11';
        '6/11';'7/11';'8/11';'9/11';'10/11';'11/11'
    )
    $pointerSpeedOriginalValue=[int]$p.PointerSpeed
    $pointerSpeedSelectedIndex=[Array]::IndexOf([int[]]$pointerSpeedValues,$pointerSpeedOriginalValue)
    if($pointerSpeedSelectedIndex -lt 0){
        $pointerSpeedSelectedIndex=0
        $pointerSpeedDistance=[int]::MaxValue
        for($i=0;$i -lt $pointerSpeedValues.Count;$i++){
            $distance=[Math]::Abs([int]$pointerSpeedValues[$i]-$pointerSpeedOriginalValue)
            if($distance -lt $pointerSpeedDistance){$pointerSpeedDistance=$distance;$pointerSpeedSelectedIndex=$i}
        }
    }
    $pointer=New-EditorTabChoice -Grid $mouseGrid -Title 'Windows pointer speed (11 levels)' -Column 0 -Row 0 -Labels $pointerSpeedLabels -Values $pointerSpeedValues -SelectedValue $pointerSpeedValues[$pointerSpeedSelectedIndex]
    $pointerSpeedSelectionState=@{UserChanged=$false;OriginalValue=$pointerSpeedOriginalValue;OriginalIndex=$pointerSpeedSelectedIndex}
    $pointer.add_SelectionChangeCommitted({$pointerSpeedSelectionState.UserChanged=$true}.GetNewClosure())
    $logitechDpi=New-EditorTabNumber -Grid $mouseGrid -Title 'Logitech DPI (live, per profile)' -Column 1 -Row 0 -Min 100 -Max 25600 -Value ([int]$p.LogitechDPI)
    $logitechDpi.Increment=50
    $sens=New-Object CafeEditorScrollTextBox
    $sens.Text=[string]$cfgSensitivity.Sensitivity
    Add-EditorTabField -Grid $mouseGrid -Title 'CS2 sensitivity (profile CFG source)' -Control $sens -Column 0 -Row 1
    $accel=New-Object System.Windows.Forms.CheckBox
    $accel.Text='Enable Windows mouse acceleration (EPP)'
    $accel.Checked= -not [bool]$p.DisableAcceleration
    Add-EditorTabWide -Grid $mouseGrid -Control $accel -Row 2
    $crosshairShareCode=New-Object CafeEditorScrollTextBox
    $crosshairShareCode.Dock='Fill'
    $crosshairShareCode.MaxLength=60
    [void](Add-EditorTabField -Grid $mouseGrid -Title 'Paste a CS2 crosshair share code' -Control $crosshairShareCode -Column 0 -Row 3)
    $importCrosshair=New-Object System.Windows.Forms.Button
    $importCrosshair.Text='Preview & Import'
    $importCrosshair.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $importCrosshair.ForeColor=$WHITE
    $importCrosshair.FlatStyle='Flat'
    [void](Add-EditorTabField -Grid $mouseGrid -Title 'Stage for selected profile' -Control $importCrosshair -Column 1 -Row 3)
    $mouseHint=New-Object System.Windows.Forms.Label
    if($pointerSpeedOriginalValue -in $pointerSpeedValues){
        $mouseHint.Text='CS2 share codes are previewed locally; import stages values for this profile only. Choices match Windows Mouse Properties (11 levels).'
    }else{
        $mouseHint.Text="This profile's custom pointer value ($pointerSpeedOriginalValue) is preserved unless changed. Crosshair import stages locally until Save & Sync."
    }
    $mouseHint.ForeColor=$MUTED
    Add-EditorTabWide -Grid $mouseGrid -Control $mouseHint -Row 4

    $displayGrid=New-EditorTabGrid -Page $displayPage -Rows 5
    $width=New-EditorTabNumber -Grid $displayGrid -Title 'Resolution width' -Column 0 -Row 0 -Min 640 -Max 7680 -Value ([int]$p.Width)
    $height=New-EditorTabNumber -Grid $displayGrid -Title 'Resolution height' -Column 1 -Row 0 -Min 480 -Max 4320 -Value ([int]$p.Height)
    $hz=New-EditorTabNumber -Grid $displayGrid -Title 'Refresh rate (Hz)' -Column 0 -Row 1 -Min 30 -Max 600 -Value ([int]$p.RefreshHz)
    $vibrance=New-EditorTabNumber -Grid $displayGrid -Title 'NVIDIA Digital Vibrance (%)' -Column 1 -Row 1 -Min 0 -Max 100 -Value ([int]$p.Vibrance)
    $hue=New-EditorTabNumber -Grid $displayGrid -Title 'NVIDIA Hue (degrees)' -Column 0 -Row 2 -Min 0 -Max 359 -Value ([int]$p.Hue)
    $brightnessHint=New-Object System.Windows.Forms.Label
    $brightnessHint.Text='Apply XProfile tries NVIDIA Control Panel brightness 50%, contrast 50%, gamma 1.00 with read-back; if unsupported, it applies the neutral Windows gamma ramp, which may not update NVIDIA slider values.'
    $brightnessHint.ForeColor=$MUTED
    Add-EditorTabWide -Grid $displayGrid -Control $brightnessHint -Row 3
    $nv=New-Object System.Windows.Forms.CheckBox
    $nv.Text='Apply NVIDIA settings (resolution, vibrance, and hue)'
    $nv.Checked=[bool]$p.ApplyNvidia
    Add-EditorTabWide -Grid $displayGrid -Control $nv -Row 4

    $cs2Grid=New-EditorTabGrid -Page $cs2Page -Rows 35
    $cfgFile=New-Object CafeEditorScrollTextBox
    $cfgFile.Text=[string]$p.ConfigFile
    $cfgFile.ReadOnly=$true
    Add-EditorTabField -Grid $cs2Grid -Title 'CS2 config filename (fixed)' -Control $cfgFile -Column 0 -Row 0
    $voiceSelected=[string]$p.VoicePushToTalkKey
    if(-not $pendingSyncState[$ProfileName]){
        try{
            $voiceCfg=$null
            if($editorSnapshot){$voiceCfg=[string]$editorSnapshot.Cfg}
            else{
                $cfgCachePath=Join-Path (Join-Path $env:LOCALAPPDATA 'CafeLauncher\cfg-cache') ([string]$p.ConfigFile)
                if(Test-Path -LiteralPath $cfgCachePath -PathType Leaf){$voiceCfg=[IO.File]::ReadAllText($cfgCachePath)}
                else{
                    $cfgDirectory=$null;try{$cfgDirectory=Find-CS2ConfigFolder -NoPrompt}catch{}
                    $cfgFallback=$null;try{$cfgFallback=Get-FriendConfigFallback -CfgName ([string]$p.ConfigFile) -CfgDirectory $cfgDirectory}catch{}
                    if($cfgFallback){$voiceCfg=[IO.File]::ReadAllText($cfgFallback)}
                }
            }
            if($voiceCfg){$voiceSelected=Get-CafeVoiceBindingFromCfg -Content $voiceCfg}
        }catch{Write-Log ('Voice key lookup unavailable: '+$_.Exception.Message) 'WARN'}
    }
    $voiceOptions=@('','V','MOUSE4','MOUSE5','CAPSLOCK','ALT','K','SPACE','SHIFT','CTRL','TAB')+
        @('A','B','C','D','E','F','G','H','I','J','L','M','N','O','P','Q','R','S','T','U','W','X','Y','Z')+
        @('0','1','2','3','4','5','6','7','8','9')+
        @('F1','F2','F3','F4','F5','F6','F7','F8','F9','F10','F11','F12')+
        @('MOUSE1','MOUSE2','MOUSE3')
    $voiceLabels=@('(Keep existing CFG binding)')+@($voiceOptions|Select-Object -Skip 1)
    $voiceBox=New-EditorTabChoice -Grid $cs2Grid -Title 'Push-to-talk key (CFG)' -Column 1 -Row 1 -Labels $voiceLabels -Values $voiceOptions -SelectedValue $voiceSelected
    $voiceCapture=New-Object System.Windows.Forms.Button
    $voiceCapture.Text='Press a key to bind voice'
    $voiceCapture.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $voiceCapture.ForeColor=$WHITE
    $voiceCapture.FlatStyle='Flat'
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Optional: keyboard / side mouse buttons' -Control $voiceCapture -Column 1 -Row 2)
    $voiceCapture.Add_Click({
        $voiceCapture.Text='Press a key (Esc cancels)'
        [void]$voiceCapture.Focus()
    }.GetNewClosure())
    $voiceCapture.Add_KeyDown({
        param($sender,$eventArgs)
        $raw=$eventArgs.KeyCode.ToString().ToUpperInvariant()
        if($raw -eq 'ESCAPE'){$voiceCapture.Text='Press a key to bind voice';return}
        $candidate=switch -Regex ($raw){
            '^D([0-9])$' {$Matches[1];break}
            '^NUMPAD([0-9])$' {$Matches[1];break}
            '^CAPITAL$' {'CAPSLOCK';break}
            '^CONTROLKEY$' {'CTRL';break}
            '^SHIFTKEY$' {'SHIFT';break}
            '^MENU$' {'ALT';break}
            default {$raw}
        }
        if($voiceOptions -contains $candidate){
            Set-EditorTabChoiceValue -Choice $voiceBox -Value $candidate
            $voiceCapture.Text=('Selected '+$candidate)
            $eventArgs.SuppressKeyPress=$true
        }else{
            $voiceCapture.Text='Unsupported key; choose from dropdown'
        }
    }.GetNewClosure())
    $voiceCapture.Add_MouseDown({
        param($sender,$eventArgs)
        $candidate=if($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::XButton1){'MOUSE4'}elseif($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::XButton2){'MOUSE5'}else{''}
        if($candidate){
            Set-EditorTabChoiceValue -Choice $voiceBox -Value $candidate
            $voiceCapture.Text=('Selected '+$candidate)
        }
    }.GetNewClosure())

    $apps=New-Object System.Windows.Forms.CheckBox
    $apps.Text='Launch Steam, FACEIT, optional website, Mouse Options (no G HUB)'
    $apps.Checked=[bool]$p.LaunchApps
    Add-EditorTabWide -Grid $cs2Grid -Control $apps -Row 3
    $websiteEnabled=New-Object System.Windows.Forms.CheckBox
    $websiteEnabled.Text='Open custom website after FACEIT'
    $websiteEnabled.Checked=[bool]$p.LaunchWebsiteEnabled
    Add-EditorTabWide -Grid $cs2Grid -Control $websiteEnabled -Row 33
    $websiteUrl=New-Object System.Windows.Forms.TextBox
    $websiteUrl.Text=[string]$p.LaunchWebsiteUrl
    $websiteUrl.MaxLength=2048
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Second website URL (FACEIT always stays)' -Control $websiteUrl -Column 0 -Row 34)
    $websiteReset=New-Object System.Windows.Forms.Button
    $websiteReset.Text='Reset to Metastack'
    $websiteReset.Add_Click({$websiteUrl.Text='https://metastack.gg/'}.GetNewClosure())
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Restore default website' -Control $websiteReset -Column 1 -Row 34)
    $cs2Hint=New-Object System.Windows.Forms.Label
    $cs2Hint.Text='Apply Graphics and Play + Exec remain separate actions on the dashboard.'
    $cs2Hint.ForeColor=$MUTED
    Add-EditorTabWide -Grid $cs2Grid -Control $cs2Hint -Row 4

    $graphicsHint=New-Object System.Windows.Forms.Label
    $graphicsHint.Text='CS2 video settings: highest supported refresh is recommended; stretch mode uses NVIDIA scaling.'
    $graphicsHint.ForeColor=$MUTED
    Add-EditorTabWide -Grid $cs2Grid -Control $graphicsHint -Row 5
    $gs=$graphicsPreset.Settings
    $copyOptions=@($script:GamingProfiles.Keys|Where-Object{$_ -cne $ProfileName})
    $copyLabels=@('Choose a profile to copy from...')+$copyOptions
    $copyValues=@('')+$copyOptions
    $copyFromChoice=New-EditorTabChoice -Grid $cs2Grid -Title 'Copy CS2 graphics from profile' -Column 0 -Row 6 -Labels $copyLabels -Values $copyValues -SelectedValue ''
    $copyGraphics=New-Object System.Windows.Forms.Button
    $copyGraphics.Text='Copy graphics'
    $copyGraphics.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $copyGraphics.ForeColor=$WHITE
    $copyGraphics.FlatStyle='Flat'
    $copyGraphics.Enabled=$false
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Copy selected profile settings' -Control $copyGraphics -Column 1 -Row 6)
    $copyFromChoice.Add_SelectedIndexChanged({
        $copyGraphics.Enabled=([string]$copyFromChoice.Tag[$copyFromChoice.SelectedIndex] -ne '')
    }.GetNewClosure())
    [void](Add-EditorTabSectionHeading -Grid $cs2Grid -Title 'Frame Pacing' -Row 7)
    $vsyncChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'V-Sync' -Row 8 -Labels @('Disabled','Enabled') -Values @('0','1') -SelectedValue ([string]$gs.VSync)
    $reflexChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'NVIDIA Reflex Low Latency' -Row 9 -Labels @('Disabled','Enabled','Enabled + Boost') -Values @('0','1','2') -SelectedValue ([string]$gs.NvidiaReflex)
    [void](Add-EditorTabSectionHeading -Grid $cs2Grid -Title 'Presets' -Row 10)
    $msaaOptions=@(Get-CafeCS2AntiAliasingOptions)
    $msaaLabels=@($msaaOptions|ForEach-Object{[string]$_.Label})
    $msaaValues=@($msaaOptions|ForEach-Object{[string]$_.Value})
    $msaaChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'Multisampling Anti-Aliasing Mode' -Row 11 -Labels $msaaLabels -Values $msaaValues -SelectedValue (ConvertTo-CafeCS2AntiAliasingChoiceValue -MSAASamples ([int]$gs.MSAASamples) -CMAA ([int]$gs.CMAA))
    $shadowChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'Global Shadow Quality' -Row 12 -Labels @('Low','Medium','High','Very High') -Values @('0','1','2','3') -SelectedValue ([string]$gs.ShadowQuality)
    $dynamicShadowChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'Dynamic Shadows' -Row 13 -Labels @('Sun Only','All') -Values @('0','1') -SelectedValue ([string]$gs.DynamicShadows)
    $textureChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'Model / Texture Detail' -Row 14 -Labels @('Low','Medium','High') -Values @('0','1','2') -SelectedValue ([string]$gs.TextureDetail)
    $filterChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'Texture Filtering Mode' -Row 15 -Labels @('Bilinear','Trilinear','Anisotropic 2X','Anisotropic 4X','Anisotropic 8X','Anisotropic 16X') -Values @('0','1','2','3','4','5') -SelectedValue ([string]$gs.TextureFiltering)
    $shaderChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'Shader Detail' -Row 16 -Labels @('Low','High') -Values @('0','1') -SelectedValue ([string]$gs.ShaderQuality)
    $particleChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'Particle Detail' -Row 17 -Labels @('Low','Medium','High','Very High') -Values @('0','1','2','3') -SelectedValue ([string]$gs.ParticleDetail)
    $aoChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'Ambient Occlusion' -Row 18 -Labels @('Disabled','Medium','High') -Values @('0','2','3') -SelectedValue ([string]$gs.AmbientOcclusion)
    $hdrChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'High Dynamic Range' -Row 19 -Labels @('Performance','Quality') -Values @('3','-1') -SelectedValue ([string]$gs.HDRDetail)
    $fsrChoice=New-EditorTabFullRowChoice -Grid $cs2Grid -Title 'FidelityFX Super Resolution' -Row 20 -Labels @('Performance','Balanced','Quality','Ultra Quality','Disabled (Highest Quality)') -Values @('1','2','3','4','0') -SelectedValue ([string]$gs.FSRDetail)
    $gameWidth=New-EditorTabNumber -Grid $cs2Grid -Title 'CS2 resolution width' -Column 0 -Row 21 -Min 640 -Max 7680 -Value ([int]$gs.Width)
    $gameHeight=New-EditorTabNumber -Grid $cs2Grid -Title 'CS2 resolution height' -Column 1 -Row 21 -Min 480 -Max 4320 -Value ([int]$gs.Height)
    $aspectChoice=New-EditorTabChoice -Grid $cs2Grid -Title 'CS2 aspect ratio' -Column 0 -Row 22 -Labels @('4:3','16:9','16:10') -Values @('0','1','2') -SelectedValue ([string]$gs.AspectRatioMode)
    $fullscreenChoice=New-EditorTabChoice -Grid $cs2Grid -Title 'Display mode' -Column 1 -Row 22 -Labels @('Fullscreen','Windowed') -Values @('1','0') -SelectedValue ([string]$gs.Fullscreen)
    $refreshPolicyChoice=New-EditorTabChoice -Grid $cs2Grid -Title 'CS2 refresh selection' -Column 0 -Row 23 -Labels @('Highest supported (recommended)','Use specific Hz') -Values @('Highest','Exact') -SelectedValue ([string]$graphicsPreset.RefreshPolicy)
    $gameRefresh=New-EditorTabNumber -Grid $cs2Grid -Title 'Specific CS2 refresh (Hz)' -Column 1 -Row 23 -Min 24 -Max 600 -Value ([int]$(if($gs.RefreshHz){$gs.RefreshHz}else{360}))
    $gameRefresh.Enabled=([string]$graphicsPreset.RefreshPolicy -eq 'Exact')
    $refreshPolicyChoice.Add_SelectedIndexChanged({
        $gameRefresh.Enabled=([string]$refreshPolicyChoice.Tag[$refreshPolicyChoice.SelectedIndex] -eq 'Exact')
    }.GetNewClosure())
    $scalingChoice=New-EditorTabChoice -Grid $cs2Grid -Title 'Stretch / scaling' -Column 0 -Row 24 -Labels @('Stretch to fill','Keep aspect ratio','Center without scaling') -Values @('2','5','3') -SelectedValue ([string]$graphicsPreset.ScalingMode)
    $historyChoice=New-Object CafeEditorScrollComboBox
    $historyChoice.DropDownStyle='DropDownList'
    [void]$historyChoice.Items.Add('Load history first')
    $historyChoice.SelectedIndex=0
    $historyChoice.Enabled=$false
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Earlier backend graphics revisions (revision number shown)' -Control $historyChoice -Column 0 -Row 25)
    $loadHistory=New-Object System.Windows.Forms.Button
    $loadHistory.Text='Load history'
    $loadHistory.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $loadHistory.ForeColor=$WHITE
    $loadHistory.FlatStyle='Flat'
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Cached 24 hours; requires internet' -Control $loadHistory -Column 1 -Row 25)
    $resetGraphics=New-Object System.Windows.Forms.Button
    $resetGraphics.Text='Reset to defaults'
    $resetGraphics.BackColor=[System.Drawing.Color]::FromArgb(70,75,88)
    $resetGraphics.ForeColor=$WHITE
    $resetGraphics.FlatStyle='Flat'
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Load canonical profile preset' -Control $resetGraphics -Column 0 -Row 26)
    $restoreHistory=New-Object System.Windows.Forms.Button
    $restoreHistory.Text='Restore selected version'
    $restoreHistory.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $restoreHistory.ForeColor=$WHITE
    $restoreHistory.FlatStyle='Flat'
    $restoreHistory.Enabled=$false
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Loads into editor; save to keep' -Control $restoreHistory -Column 1 -Row 27)
    $captureGraphics=New-Object System.Windows.Forms.Button
    $captureGraphics.Text='Capture from CS2'
    $captureGraphics.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $captureGraphics.ForeColor=$WHITE
    $captureGraphics.FlatStyle='Flat'
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Choose groups, review changes, then save or sync' -Control $captureGraphics -Column 0 -Row 27)
    $editExtras=New-Object System.Windows.Forms.Button
    $editExtras.Text='Edit Extras'
    $editExtras.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $editExtras.ForeColor=$WHITE
    $editExtras.FlatStyle='Flat'
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Crosshair, viewmodel, HUD / radar, audio and binds' -Control $editExtras -Column 0 -Row 28)
    $pasteViewmodel=New-Object System.Windows.Forms.Button
    $pasteViewmodel.Text='Paste Viewmodel'
    $pasteViewmodel.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $pasteViewmodel.ForeColor=$WHITE
    $pasteViewmodel.FlatStyle='Flat'
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Paste one or more viewmodel commands into this profile' -Control $pasteViewmodel -Column 1 -Row 28)
    $editorFooter=New-Object System.Windows.Forms.TableLayoutPanel
    $editorFooter.Dock='Fill'
    $editorFooter.Padding=New-Object System.Windows.Forms.Padding(20,4,20,10)
    $editorFooter.ColumnCount=3
    $editorFooter.RowCount=3
    [void]$editorFooter.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',28)))
    [void]$editorFooter.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',44)))
    [void]$editorFooter.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',28)))
    [void]$editorFooter.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',32)))
    [void]$editorFooter.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',30)))
    [void]$editorFooter.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
    $editorRoot.Controls.Add($editorFooter,0,2)
    $tip=New-Object System.Windows.Forms.Label
    $tip.Text='Save locally or sync to the backend. The public GitHub mirror is read-only in CafeLauncher.'
    $tip.ForeColor=$MUTED
    $tip.Dock='Fill'
    $tip.AutoEllipsis=$true
    $tip.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $editorFooter.Controls.Add($tip,0,0)
    $editorFooter.SetColumnSpan($tip,3)

    $status=New-Object System.Windows.Forms.Label
    $status.Dock='Fill'
    $status.AutoEllipsis=$true
    $status.Font=New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold)
    if ($script:PendingSync[$ProfileName]) {
        $status.Text='Unsynced local edits - cloud refresh will not overwrite them.'
        $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
    } else {
        $status.Text='Backend API settings; GitHub mirror is read-only fallback.'
        $status.ForeColor=$MUTED
    }
    $editorFooter.Controls.Add($status,0,1)
    $editorFooter.SetColumnSpan($status,3)

    $applyGraphicsPresetToEditor={
        param($Preset)
        $validated=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $Preset
        $values=$validated.Settings
        $gameWidth.Value=[decimal]$values.Width
        $gameHeight.Value=[decimal]$values.Height
        Set-EditorTabChoiceValue $aspectChoice ([string]$values.AspectRatioMode)
        Set-EditorTabChoiceValue $fullscreenChoice ([string]$values.Fullscreen)
        Set-EditorTabChoiceValue $refreshPolicyChoice ([string]$validated.RefreshPolicy)
        $gameRefresh.Value=[decimal]$(if($values.RefreshHz){$values.RefreshHz}else{360})
        $gameRefresh.Enabled=($validated.RefreshPolicy -eq 'Exact')
        Set-EditorTabChoiceValue $scalingChoice ([string]$validated.ScalingMode)
        Set-EditorTabChoiceValue $msaaChoice (ConvertTo-CafeCS2AntiAliasingChoiceValue -MSAASamples ([int]$values.MSAASamples) -CMAA ([int]$values.CMAA))
        Set-EditorTabChoiceValue $shadowChoice ([string]$values.ShadowQuality)
        Set-EditorTabChoiceValue $dynamicShadowChoice ([string]$values.DynamicShadows)
        Set-EditorTabChoiceValue $textureChoice ([string]$values.TextureDetail)
        Set-EditorTabChoiceValue $shaderChoice ([string]$values.ShaderQuality)
        Set-EditorTabChoiceValue $particleChoice ([string]$values.ParticleDetail)
        Set-EditorTabChoiceValue $aoChoice ([string]$values.AmbientOcclusion)
        Set-EditorTabChoiceValue $hdrChoice ([string]$values.HDRDetail)
        Set-EditorTabChoiceValue $reflexChoice ([string]$values.NvidiaReflex)
        Set-EditorTabChoiceValue $filterChoice ([string]$values.TextureFiltering)
        Set-EditorTabChoiceValue $fsrChoice ([string]$values.FSRDetail)
        Set-EditorTabChoiceValue $vsyncChoice ([string]$values.VSync)
        return $validated
    }.GetNewClosure()

    $copyGraphics.Add_Click({
        $sourceName=[string]$copyFromChoice.Tag[$copyFromChoice.SelectedIndex]
        if([string]::IsNullOrWhiteSpace($sourceName)){
            $status.Text='Choose a source profile before copying CS2 graphics.'
            $status.ForeColor=$MUTED
            return
        }
        try{
            $dialog.Cursor=[System.Windows.Forms.Cursors]::WaitCursor
            $sourcePreset=Get-ProfileGraphicsPreset -ProfileName $sourceName
            $copyPreset=[pscustomobject]@{
                SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset'
                RefreshPolicy=[string]$sourcePreset.RefreshPolicy;ScalingMode=[int]$sourcePreset.ScalingMode
                Settings=$sourcePreset.Settings
            }
            $copyResult=& $applyGraphicsPresetToEditor $copyPreset
            $status.Text=('Copied '+$sourceName+' CS2 graphics into this editor. Save to keep the changes.')
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            Write-Log ("Copied CS2 graphics from "+$sourceName+" to "+$ProfileName+" in the editor; changes are not saved yet.")
        }catch{
            Write-Log ("Copy graphics to "+$ProfileName+" failed: "+$_.Exception.Message) 'WARN'
            $null=[System.Windows.Forms.MessageBox]::Show(
                ("Could not copy "+$sourceName+" graphics:`n"+$_.Exception.Message),
                'Copy CS2 Graphics','OK','Warning')
        }finally{$dialog.Cursor=[System.Windows.Forms.Cursors]::Default}
    }.GetNewClosure())

    $resetGraphics.Add_Click({
        try{
            $dialog.Cursor=[System.Windows.Forms.Cursors]::WaitCursor
            $defaults=Get-ProfileGraphicsPreset -ProfileName $ProfileName -Canonical
            $resetResult=& $applyGraphicsPresetToEditor $defaults
            $status.Text=('Reset '+$ProfileName+' CS2 graphics to its canonical profile defaults. Save to keep the changes.')
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            Write-Log ("Reset "+$ProfileName+" CS2 graphics in the editor to canonical profile defaults; changes are not saved yet.")
        }catch{
            Write-Log ("Reset graphics for "+$ProfileName+" failed: "+$_.Exception.Message) 'WARN'
            $null=[System.Windows.Forms.MessageBox]::Show(
                ("Could not load "+$ProfileName+" profile defaults:`n"+$_.Exception.Message),
                'Reset CS2 Graphics','OK','Warning')
        }finally{$dialog.Cursor=[System.Windows.Forms.Cursors]::Default}
    }.GetNewClosure())

    $historyState=[pscustomobject]@{Loaded=$false;Worker=$null}
    $historyRepo=[string]$script:GithubRepo
    $historyBranch=[string]$script:GithubBranch
    $historyUiContext=@{
        ProfileName=$ProfileName;Dialog=$dialog;LoadButton=$loadHistory
        HistoryChoice=$historyChoice;RestoreButton=$restoreHistory;StatusLabel=$status
        HistoryState=$historyState
    }
    $loadHistory.Add_Click({
        if($historyState.Worker -and $historyState.Worker.IsBusy){return}
        $historyUri=$script:BackendBaseUrl+'/v1/graphics/'+$ProfileName+'/history?limit=4'
        $loadHistory.Enabled=$false
        $historyChoice.Enabled=$false
        $restoreHistory.Enabled=$false
        $status.Text='Loading backend graphics history in the background. You can continue using the editor.'
        $status.ForeColor=$MUTED
        try{
            $worker=New-CafeGraphicsHistoryWorker
            $historyState.Worker=$worker
            $worker.RequestContext=$historyUiContext
            $worker.Add_RunWorkerCompleted({
                param($sender,$eventArgs)
                $request=$sender.RequestContext
                if($request -isnot [System.Collections.IDictionary]){
                    Write-Log 'Graphics history completion is missing its UI request context.' 'ERROR'
                    return
                }
                $historyDialog=$request['Dialog']
                $profileForHistory=[string]$request['ProfileName']
                try{
                    if($null -eq $historyDialog -or $historyDialog.IsDisposed -or $historyDialog.Disposing){return}
                    if($eventArgs.Error){throw $eventArgs.Error}
                    if($sender.RateLimitRemaining){
                        Set-CafeGitHubRateLimitDisplay -Remaining ([string]$sender.RateLimitRemaining) `
                            -Limit ([string]$sender.RateLimitLimit)
                    }
                    try{
                        if($sender.ErrorText){throw ([System.Exception]::new([string]$sender.ErrorText))}
                        $versions=@(ConvertFrom-CafeBackendGraphicsHistory -ProfileName $profileForHistory -ResponseJson ([string]$sender.ResultText))
                    }catch{
                        Write-Log ('Backend graphics history unavailable for '+$profileForHistory+'; trying verified mirror: '+$_.Exception.Message) 'WARN'
                        $mirrorJson=Get-CafeMirrorGraphicsHistoryJson -ProfileName $profileForHistory
                        $versions=@(ConvertFrom-CafeBackendGraphicsHistory -ProfileName $profileForHistory -ResponseJson $mirrorJson)
                    }
                    Set-CafeGraphicsHistoryUi -Context $request -Versions $versions
                }catch{
                    $message=$_.Exception.Message
                    Write-Log ('Could not load graphics history for '+$profileForHistory+': '+$message+'; httpStatus='+[string]$sender.HttpStatusCode+'; uri='+[string]$sender.RequestUri) 'WARN'
                    try{
                        Set-CafeGraphicsHistoryUi -Context $request -ErrorMessage $message
                    }catch{Write-Log ('Could not update graphics history error state for '+$profileForHistory+': '+$_.Exception.Message) 'WARN'}
                }finally{
                    if($historyDialog -and -not $historyDialog.IsDisposed -and -not $historyDialog.Disposing){
                        try{
                            $request['LoadButton'].Enabled=$true
                            $historyDialog.Cursor=[System.Windows.Forms.Cursors]::Default
                        }catch{Write-Log ('Could not restore graphics history UI for '+$profileForHistory+': '+$_.Exception.Message) 'WARN'}
                    }
                    $request['HistoryState'].Worker=$null
                    $sender.Dispose()
                }
            })
            $worker.RunWorkerAsync($historyUri)
        }catch{
            $historyState.Worker=$null
            $loadHistory.Enabled=$true
            $available=@($historyChoice.Tag)
            $historyChoice.Enabled=($available.Count -gt 0)
            $restoreHistory.Enabled=($available.Count -gt 0)
            $status.Text=('Could not start history load: '+$_.Exception.Message)
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
        }
    }.GetNewClosure())
    $restoreHistory.Add_Click({
        try{
            $versions=@($historyChoice.Tag)
            $selectedIndex=[int]$historyChoice.SelectedIndex
            if($selectedIndex -lt 0 -or $selectedIndex -ge $versions.Count){throw 'Select an earlier graphics version first.'}
            $dialog.Cursor=[System.Windows.Forms.Cursors]::WaitCursor
            $version=$versions[$selectedIndex]
            $preset=Get-CafeGraphicsHistoryPreset -ProfileName $ProfileName -Version $version
            [void](& $applyGraphicsPresetToEditor $preset)
            $status.Text=('Loaded '+$version.Message+' into the editor only. Not saved or applied. Use Save Locally or Save & Sync, then Apply Graphics to change CS2.')
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            Write-Log ('Loaded earlier backend graphics revision '+$version.Revision+' for '+$ProfileName+' into the editor; no save or game settings were changed.')
        }catch{
            Write-Log ('Could not restore graphics version for '+$ProfileName+': '+$_.Exception.Message) 'WARN'
            $null=[System.Windows.Forms.MessageBox]::Show(
                ('Could not load the selected graphics version:`n'+$_.Exception.Message),
                'Restore Graphics Version','OK','Warning')
        }finally{$dialog.Cursor=[System.Windows.Forms.Cursors]::Default}
    }.GetNewClosure())
    $invokeCS2Capture={
        try{
            $captureGraphics.Enabled=$false
            $groups=Show-CafeCS2CaptureOptionsDialog -OwnerWindow $dialog
            if($null -eq $groups -or $groups.Count -eq 0){return}
            $dialog.Cursor=[System.Windows.Forms.Cursors]::WaitCursor
            $result=Invoke-CafeCS2CaptureReview -ProfileName $ProfileName -BasePreset $graphicsPreset -Groups $groups -OwnerWindow $dialog
            if($null -eq $result){$status.Text='Capture canceled; staged profile values were left unchanged.';$status.ForeColor=$MUTED;return}
            if($result.Graphics -gt 0){[void](& $applyGraphicsPresetToEditor $result.Preset)}
            if($result.Sensitivity){$sens.Text=[string]$result.Sensitivity.Value;$pendingCfgSensitivityState[$ProfileName]=ConvertTo-CafeCS2Sensitivity -Value ([string]$result.Sensitivity.Value)}
            if($result.VoiceKeyChanged){$p.VoicePushToTalkKey=[string]$result.VoiceKey;$voiceIndex=[Array]::IndexOf([object[]]$voiceBox.Tag,[object]$result.VoiceKey);if($voiceIndex -lt 0){[void]$voiceBox.Items.Add([string]$result.VoiceKey);$voiceBox.Tag=[object[]](@($voiceBox.Tag)+@([string]$result.VoiceKey));$voiceIndex=$voiceBox.Items.Count-1};$voiceBox.SelectedIndex=$voiceIndex}
            $pendingSyncState[$ProfileName]=$true
            $status.Text=('Staged reviewed CS2 values for '+$ProfileName+' from Steam account '+$result.AccountID+'. Graphics: '+$result.Graphics+'; console variables: '+$result.Convars+'; binds: '+$result.Binds+'. Choose Save Locally or Save & Sync to keep them.')
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            Write-Log ('Staged reviewed CS2 values for '+$ProfileName+' from Steam account '+$result.AccountID+'; groups='+($groups -join ', ')+'; graphics='+$result.Graphics+'; convars='+$result.Convars+'; binds='+$result.Binds+'. No game files were changed or synced.')
        }catch{
            Write-Log ('CS2 capture for '+$ProfileName+' failed: '+$_.Exception.Message) 'WARN'
            $null=[System.Windows.Forms.MessageBox]::Show(('Could not capture/review CS2 settings:`n'+$_.Exception.Message),'Capture CS2','OK','Warning')
        }finally{
            $captureGraphics.Enabled=$true
            if(-not $dialog.IsDisposed){$dialog.Cursor=[System.Windows.Forms.Cursors]::Default}
        }
    }.GetNewClosure()
    $captureGraphics.Add_Click($invokeCS2Capture)
    $importCrosshair.Add_Click({
        try{
            $decoded=ConvertFrom-CafeCS2CrosshairShareCode -ShareCode ([string]$crosshairShareCode.Text)
            $confirmed=Show-CafeCS2CrosshairPreviewDialog -Decoded $decoded -ProfileName $ProfileName -OwnerWindow $dialog
            if(-not $confirmed){return}
            $staged=Set-CafeProfileCrosshairImportStage -ProfileName $ProfileName -Values $decoded.Values -State $capturedCS2ConvarsState
            $status.Text=('Imported '+$decoded.Format+' crosshair values for '+$ProfileName+'. Review them, then Save & Sync; other profiles and CS2 are unchanged.')
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            Write-Log ('Staged '+$staged.Count+' crosshair share-code values for '+$ProfileName+'; format='+$decoded.Format+'; keys='+(@($decoded.Values.Keys|Sort-Object) -join ', '))
        }catch{
            Write-Log ('Crosshair share-code import for '+$ProfileName+' failed: '+$_.Exception.Message) 'WARN'
            $null=[System.Windows.Forms.MessageBox]::Show(('Could not import crosshair code:`n'+$_.Exception.Message),'Crosshair Import','OK','Warning')
        }
    }.GetNewClosure())
    $editExtras.Add_Click({
        try{
            $dialog.Cursor=[System.Windows.Forms.Cursors]::WaitCursor
            $cfgName=[string]$p.ConfigFile
            try{$profileCfg=(Get-CafeCloudSnapshot -ProfileName $ProfileName).Cfg}
            catch{
                $cachePath=Join-Path (Join-Path $env:LOCALAPPDATA 'CafeLauncher\cfg-cache') $cfgName
                if(-not (Test-Path -LiteralPath $cachePath -PathType Leaf)){throw ('Could not load the profile CFG for Extras. '+$_.Exception.Message)}
                $profileCfg=[IO.File]::ReadAllText($cachePath)
                Write-Log ('Extras editor using cached '+$cfgName+' after GitHub read failed.') 'WARN'
            }
            $pendingConvars=$null;if($capturedCS2ConvarsState.ContainsKey($ProfileName)){$pendingConvars=$capturedCS2ConvarsState[$ProfileName]}
            $extrasPendingBinds=@{}
            if($capturedCS2BindsState.ContainsKey($ProfileName)){$extrasPendingBinds[$ProfileName]=$capturedCS2BindsState[$ProfileName]}
            $selectedVoiceKey=[string]$voiceBox.Tag[$voiceBox.SelectedIndex]
            [void](Set-CafeCS2PendingVoiceBind -ProfileName $ProfileName -Key $selectedVoiceKey -BindsByProfile $extrasPendingBinds)
            $pendingBinds=$null;if($extrasPendingBinds.ContainsKey($ProfileName)){$pendingBinds=$extrasPendingBinds[$ProfileName]}
            $extras=Show-CafeCS2ExtrasDialog -ProfileName $ProfileName -ProfileCfg ([string]$profileCfg) -PendingConvars $pendingConvars -PendingBinds $pendingBinds -OwnerWindow $dialog
            if($null -eq $extras){return}
            if($extras.Convars.Count){$capturedCS2ConvarsState[$ProfileName]=$extras.Convars}else{[void]$capturedCS2ConvarsState.Remove($ProfileName)}
            if($extras.Binds.Count){$capturedCS2BindsState[$ProfileName]=$extras.Binds}else{[void]$capturedCS2BindsState.Remove($ProfileName)}
            if($extras.VoiceKeyChanged){
                $p.VoicePushToTalkKey=[string]$extras.VoiceKey
                $voiceIndex=[Array]::IndexOf([object[]]$voiceBox.Tag,[object][string]$p.VoicePushToTalkKey)
                if($voiceIndex -lt 0){[void]$voiceBox.Items.Add([string]$p.VoicePushToTalkKey);$voiceBox.Tag=[object[]](@($voiceBox.Tag)+@([string]$p.VoicePushToTalkKey));$voiceIndex=$voiceBox.Items.Count-1}
                $voiceBox.SelectedIndex=$voiceIndex
            }
            $pendingSyncState[$ProfileName]=$true
            $status.Text='Extras changes staged for this profile. Choose Save Locally or Save & Sync to keep them.';$status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            Write-Log ('Staged Extras settings for '+$ProfileName+'; convars='+$extras.Convars.Count+'; binds='+$extras.Binds.Count+'. No game files were changed or synced.')
        }catch{
            Write-Log ('Could not edit Extras for '+$ProfileName+': '+$_.Exception.Message) 'WARN'
            [void][System.Windows.Forms.MessageBox]::Show(('Could not open or stage Extras:`n'+$_.Exception.Message),'CS2 Extras','OK','Warning')
        }finally{if(-not $dialog.IsDisposed){$dialog.Cursor=[System.Windows.Forms.Cursors]::Default}}
    }.GetNewClosure())
    $pasteViewmodel.Add_Click({
        try{
            $pastedCommands=Show-CafeCS2ViewmodelPasteDialog -ProfileName $ProfileName -OwnerWindow $dialog
            if($null -eq $pastedCommands){return}
            $parsedPaste=ConvertFrom-CafeCS2ViewmodelPaste -Text ([string]$pastedCommands)
            $existingConvars=@{}
            if($capturedCS2ConvarsState.ContainsKey($ProfileName)){
                foreach($name in $capturedCS2ConvarsState[$ProfileName].Keys){$existingConvars[[string]$name]=[string]$capturedCS2ConvarsState[$ProfileName][$name]}
            }
            $existingBinds=[ordered]@{}
            if($parsedPaste.Binds.Count){
                $selectedVoiceKey=[string]$voiceBox.Tag[$voiceBox.SelectedIndex]
                if($capturedCS2BindsState.ContainsKey($ProfileName)){foreach($key in $capturedCS2BindsState[$ProfileName].Keys){$existingBinds[[string]$key.ToUpperInvariant()]=[string]$capturedCS2BindsState[$ProfileName][$key]}}
                foreach($key in $parsedPaste.Binds.Keys){
                    if($selectedVoiceKey -and [string]$key -ceq $selectedVoiceKey.ToUpperInvariant()){throw ('The '+$key+' key is currently selected for push-to-talk. Choose another key or change push-to-talk first.')}
                    $existingBinds[[string]$key]=[string]$parsedPaste.Binds[$key]
                }
            }
            if($parsedPaste.Convars.Count){$capturedCS2ConvarsState[$ProfileName]=Merge-CafeCS2ViewmodelCommands -Text ([string]$pastedCommands) -Existing $existingConvars}
            if($parsedPaste.Binds.Count){$capturedCS2BindsState[$ProfileName]=$existingBinds}
            $pendingSyncState[$ProfileName]=$true
            $status.Text='Viewmodel settings and binds staged for this profile. Choose Save Locally or Save & Sync to keep them.';$status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            Write-Log ('Staged pasted viewmodel commands for '+$ProfileName+'; convars='+$parsedPaste.Convars.Count+'; binds='+$parsedPaste.Binds.Count+'. No game files were changed or synced.')
        }catch{
            Write-Log ('Could not stage pasted viewmodel commands for '+$ProfileName+': '+$_.Exception.Message) 'WARN'
            [void][System.Windows.Forms.MessageBox]::Show(('Could not stage viewmodel commands:`n'+$_.Exception.Message),'Viewmodel commands','OK','Warning')
        }
    }.GetNewClosure())
    [void](Add-EditorTabSectionHeading -Grid $cs2Grid -Title 'Profile + CFG history' -Row 29)
    $profileHistoryHint=New-Object System.Windows.Forms.Label
    $profileHistoryHint.Text='Restore stages profile settings and the CFG from one backend revision. CS2 graphics stay separate.'
    $profileHistoryHint.ForeColor=$MUTED
    Add-EditorTabWide -Grid $cs2Grid -Control $profileHistoryHint -Row 30
    $profileHistoryChoice=New-Object CafeEditorScrollComboBox
    $profileHistoryChoice.DropDownStyle='DropDownList'
    $profileHistoryChoice.Tag=[object[]]@()
    [void]$profileHistoryChoice.Items.Add('Load history first')
    $profileHistoryChoice.SelectedIndex=0
    $profileHistoryChoice.Enabled=$false
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Earlier profile + CFG saves' -Control $profileHistoryChoice -Column 0 -Row 31)
    $loadProfileHistory=New-Object System.Windows.Forms.Button
    $loadProfileHistory.Text='Load history'
    $loadProfileHistory.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $loadProfileHistory.ForeColor=$WHITE
    $loadProfileHistory.FlatStyle='Flat'
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Reads backend history' -Control $loadProfileHistory -Column 1 -Row 31)
    $restoreProfileHistory=New-Object System.Windows.Forms.Button
    $restoreProfileHistory.Text='Restore selected version'
    $restoreProfileHistory.BackColor=[System.Drawing.Color]::FromArgb(58,67,83)
    $restoreProfileHistory.ForeColor=$WHITE
    $restoreProfileHistory.FlatStyle='Flat'
    $restoreProfileHistory.Enabled=$false
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'Stages in editor; save to keep' -Control $restoreProfileHistory -Column 0 -Row 32)
    $profileHistoryStatus=New-Object System.Windows.Forms.Label
    $profileHistoryStatus.Text='History is loaded only when requested.'
    $profileHistoryStatus.ForeColor=$MUTED
    $profileHistoryStatus.Dock='Fill'
    $profileHistoryStatus.AutoEllipsis=$true
    [void](Add-EditorTabField -Grid $cs2Grid -Title 'History status' -Control $profileHistoryStatus -Column 1 -Row 32)
    $profileHistoryState=@{Worker=$null}
    $profileHistoryRestoreState=@{Applied=$false;Snapshot=$null}
    $profileHistoryBackendBaseUrl=[string]$script:BackendBaseUrl
    $profileHistoryUiContext=@{
        ProfileName=$ProfileName;Dialog=$dialog;LoadButton=$loadProfileHistory
        HistoryChoice=$profileHistoryChoice;RestoreButton=$restoreProfileHistory;StatusLabel=$profileHistoryStatus
        HistoryState=$profileHistoryState
    }
    $loadProfileHistory.Add_Click({
        if($profileHistoryState.Worker -and $profileHistoryState.Worker.IsBusy){return}
        $historyUri=$profileHistoryBackendBaseUrl+'/v1/profiles/'+[Uri]::EscapeDataString($ProfileName)+'/history?limit=50'
        $loadProfileHistory.Enabled=$false;$profileHistoryChoice.Enabled=$false;$restoreProfileHistory.Enabled=$false
        $profileHistoryStatus.Text='Loading backend profile and CFG history in the background.'
        $profileHistoryStatus.ForeColor=$MUTED
        try{
            $worker=New-CafeProfileHistoryWorker
            $profileHistoryState.Worker=$worker
            $worker.RequestContext=$profileHistoryUiContext
            $worker.Add_RunWorkerCompleted({
                param($sender,$eventArgs)
                $request=$sender.RequestContext
                if($request -isnot [System.Collections.IDictionary]){
                    Write-Log 'Profile history completion is missing its UI request context.' 'ERROR'
                    return
                }
                $historyDialog=$request['Dialog'];$profileForHistory=[string]$request['ProfileName']
                try{
                    if($null -eq $historyDialog -or $historyDialog.IsDisposed -or $historyDialog.Disposing){return}
                    if($eventArgs.Error){throw $eventArgs.Error}
                    if($sender.ErrorText){throw ([System.Exception]::new([string]$sender.ErrorText))}
                    $versions=@(ConvertFrom-CafeBackendProfileHistory -ProfileName $profileForHistory -ResponseJson ([string]$sender.ResultText))
                    Set-CafeProfileHistoryUi -Context $request -Versions $versions
                }catch{
                    $message=$_.Exception.Message
                    Write-Log ('Could not load profile/CFG history for '+$profileForHistory+': '+$message+'; httpStatus='+[string]$sender.HttpStatusCode) 'WARN'
                    try{Set-CafeProfileHistoryUi -Context $request -ErrorMessage $message}
                    catch{Write-Log ('Could not update profile history error state for '+$profileForHistory+': '+$_.Exception.Message) 'WARN'}
                }finally{
                    if($historyDialog -and -not $historyDialog.IsDisposed -and -not $historyDialog.Disposing){
                        try{$request['LoadButton'].Enabled=$true;$historyDialog.Cursor=[System.Windows.Forms.Cursors]::Default}
                        catch{Write-Log ('Could not restore profile history UI for '+$profileForHistory+': '+$_.Exception.Message) 'WARN'}
                    }
                    $request['HistoryState'].Worker=$null;$sender.Dispose()
                }
            })
            $worker.RunWorkerAsync($historyUri)
        }catch{
            $profileHistoryState.Worker=$null;$loadProfileHistory.Enabled=$true
            $available=@($profileHistoryChoice.Tag);$profileHistoryChoice.Enabled=($available.Count -gt 0);$restoreProfileHistory.Enabled=($available.Count -gt 0)
            $profileHistoryStatus.Text=('Could not start profile history load: '+$_.Exception.Message)
            $profileHistoryStatus.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
        }
    }.GetNewClosure())
    $restoreProfileHistory.Add_Click({
        try{
            $versions=@($profileHistoryChoice.Tag);$selectedIndex=[int]$profileHistoryChoice.SelectedIndex
            if($selectedIndex -lt 0 -or $selectedIndex -ge $versions.Count){throw 'Select an earlier profile/CFG save first.'}
            $version=$versions[$selectedIndex];$revision=[int]$version.Revision
            $confirm=[System.Windows.Forms.MessageBox]::Show(
                ("Stage backend revision $revision for $ProfileName? This replaces the profile settings and CFG in the editor. CS2 graphics stay unchanged. Nothing is saved until you choose Save Locally or Save & Sync."),
                'Restore Profile + CFG','YesNo','Warning','Button2')
            if($confirm -ne [System.Windows.Forms.DialogResult]::Yes){return}
            $dialog.Cursor=[System.Windows.Forms.Cursors]::WaitCursor
            $snapshot=Get-CafeBackendProfileHistoryRevision -ProfileName $ProfileName -Revision $revision
            $historicalProfile=$snapshot.Profile
            foreach($required in @('PointerSpeed','LogitechDPI','DisableAcceleration','ApplyNvidia','Width','Height','RefreshHz','Vibrance','Hue','LaunchApps','LaunchWebsiteEnabled','LaunchWebsiteUrl','VoicePushToTalkKey')){
                if(-not $historicalProfile.PSObject.Properties[$required]){throw ('Historical profile is missing '+$required+'.')}
            }
            $pointerValue=[int]$historicalProfile.PointerSpeed
            $pointerIndex=[Array]::IndexOf([int[]]$pointerSpeedValues,$pointerValue)
            if($pointerIndex -lt 0){
                $pointerIndex=0;$pointerDistance=[Math]::Abs([int]$pointerSpeedValues[0]-$pointerValue)
                for($index=1;$index -lt $pointerSpeedValues.Count;$index++){
                    $distance=[Math]::Abs([int]$pointerSpeedValues[$index]-$pointerValue)
                    if($distance -lt $pointerDistance){$pointerIndex=$index;$pointerDistance=$distance}
                }
            }
            $pointerSpeedSelectionState.OriginalValue=$pointerValue;$pointerSpeedSelectionState.OriginalIndex=$pointerIndex;$pointerSpeedSelectionState.UserChanged=$false
            Set-EditorTabChoiceValue $pointer ([string]$pointerSpeedValues[$pointerIndex])
            $logitechDpi.Value=[decimal][int]$historicalProfile.LogitechDPI
            $accel.Checked= -not [bool]$historicalProfile.DisableAcceleration
            $width.Value=[decimal][int]$historicalProfile.Width;$height.Value=[decimal][int]$historicalProfile.Height
            $hz.Value=[decimal][int]$historicalProfile.RefreshHz;$vibrance.Value=[decimal][int]$historicalProfile.Vibrance
            $historicalHue=[int]$historicalProfile.Hue
            if($historicalHue -eq -1){$historicalHue=359}
            $hue.Value=[decimal]$historicalHue;$nv.Checked=[bool]$historicalProfile.ApplyNvidia
            $apps.Checked=[bool]$historicalProfile.LaunchApps;$websiteEnabled.Checked=[bool]$historicalProfile.LaunchWebsiteEnabled
            $websiteUrl.Text=[string]$historicalProfile.LaunchWebsiteUrl
            $voiceFromCfg=Get-CafeVoiceBindingFromCfg -Content ([string]$snapshot.Cfg)
            Set-EditorTabChoiceValue -Choice $voiceBox -Value ([string]$voiceFromCfg)
            $sens.Text=[string]$snapshot.CfgSensitivity
            $profileHistoryRestoreState.Snapshot=$snapshot;$profileHistoryRestoreState.Applied=$true
            [void]$capturedCS2ConvarsState.Remove($ProfileName);[void]$capturedCS2BindsState.Remove($ProfileName)
            $status.Text=('Staged profile settings and CFG from backend revision '+$revision+'. Graphics were not changed; choose Save Locally or Save & Sync to keep it.')
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            $profileHistoryStatus.Text=('Revision '+$revision+' is staged in the editor; nothing has been saved or synced.')
            Write-Log ('Staged profile settings and CFG from backend revision '+$revision+' for '+$ProfileName+' in the editor; graphics were not changed.')
        }catch{
            Write-Log ('Could not stage profile/CFG history for '+$ProfileName+': '+$_.Exception.Message) 'WARN'
            $null=[System.Windows.Forms.MessageBox]::Show(('Could not stage the selected profile/CFG save:`n'+$_.Exception.Message),'Restore Profile + CFG','OK','Warning')
        }finally{$dialog.Cursor=[System.Windows.Forms.Cursors]::Default}
    }.GetNewClosure())

    if($CaptureOnOpen){
        $editorTabs.SelectedTab=$cs2Page
        $dialog.Add_Shown({ & $invokeCS2Capture }.GetNewClosure())
    }
    $saveLocal=New-Object System.Windows.Forms.Button
    $saveLocal.Text='Save Locally'
    $saveLocal.BackColor=$BLUE
    $saveLocal.ForeColor=$WHITE
    $saveLocal.FlatStyle='Flat'
    $saveLocal.Dock='Fill'
    $editorFooter.Controls.Add($saveLocal,0,2)

    $saveSync=New-Object System.Windows.Forms.Button
    $saveSync.Text='Save & Sync to Backend'
    $saveSync.BackColor=[System.Drawing.Color]::FromArgb(38,132,102)
    $saveSync.ForeColor=$WHITE
    $saveSync.FlatStyle='Flat'
    $saveSync.Dock='Fill'
    $editorFooter.Controls.Add($saveSync,1,2)
    $saveSync.Tag='Sync profile, graphics, voice push-to-talk, sensitivity and selected CS2 Extras to the backend.'

    $cancel=New-Object System.Windows.Forms.Button
    $cancel.Text='Cancel'
    $cancel.Dock='Fill'
    $cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
    $editorFooter.Controls.Add($cancel,2,2)
    $dialog.CancelButton=$cancel

    $resolveQueuedBackendWriteBeforeSave={
        $queuePath=Get-CafeBackendQueuePath -ProfileName $ProfileName
        if(-not (Test-Path -LiteralPath $queuePath -PathType Leaf)){return $false}
        $pendingSyncState[$ProfileName]=$true
        $pendingTargetState[$ProfileName]='Backend'
        $resolved=Resolve-PendingProfileChanges -ProfileName $ProfileName
        if($resolved){
            $status.Text='The previous backend request was resolved. This click did not save the current editor values. Review them, then click Save again if you want to keep them.'
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
        }
        return $true
    }.GetNewClosure()
    $saveEditorValues = {
        $sensValue=ConvertTo-CafeCS2Sensitivity -Value $sens.Text.Trim()
        $readChoiceValue={param($control)[string]$control.Tag[$control.SelectedIndex]}.GetNewClosure()
        $graphicsSettings=[ordered]@{
            Width=[int]$gameWidth.Value;Height=[int]$gameHeight.Value
            AspectRatioMode=[int](& $readChoiceValue $aspectChoice)
            Fullscreen=[int](& $readChoiceValue $fullscreenChoice)
            RefreshHz=[int]$gameRefresh.Value
            ShadowQuality=[int](& $readChoiceValue $shadowChoice)
            DynamicShadows=[int](& $readChoiceValue $dynamicShadowChoice)
            TextureDetail=[int](& $readChoiceValue $textureChoice)
            ShaderQuality=[int](& $readChoiceValue $shaderChoice)
            ParticleDetail=[int](& $readChoiceValue $particleChoice)
            AmbientOcclusion=[int](& $readChoiceValue $aoChoice)
            HDRDetail=[int](& $readChoiceValue $hdrChoice)
            NvidiaReflex=[int](& $readChoiceValue $reflexChoice)
            TextureFiltering=[int](& $readChoiceValue $filterChoice)
            FSRDetail=[int](& $readChoiceValue $fsrChoice)
            VSync=[int](& $readChoiceValue $vsyncChoice)
        }
        $antiAliasing=ConvertFrom-CafeCS2AntiAliasingChoiceValue -Value ([string](& $readChoiceValue $msaaChoice))
        $graphicsSettings['MSAASamples']=[int]$antiAliasing.MSAASamples
        $graphicsSettings['CMAA']=[int]$antiAliasing.CMAA
        $refreshPolicy=[string](& $readChoiceValue $refreshPolicyChoice)
        if($refreshPolicy -eq 'Highest'){$graphicsSettings.Remove('RefreshHz')}
        $scalingMode=[int](& $readChoiceValue $scalingChoice)
        $graphicsPreset=[pscustomobject]@{
            SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset'
            RefreshPolicy=$refreshPolicy;ScalingMode=$scalingMode;Settings=$graphicsSettings
        }
        $graphicsPreset=ConvertTo-CafeGraphicsPreset -ProfileName $ProfileName -Preset $graphicsPreset
        $graphicsPresetState[$ProfileName]=$graphicsPreset
        $p.ScalingMode=$scalingMode
        $selectedPointerSpeed=[int](& $readChoiceValue $pointer)
        $initialPointerChoice=[int]$pointerSpeedValues[[int]$pointerSpeedSelectionState.OriginalIndex]
        if($pointerSpeedSelectionState.UserChanged -or $selectedPointerSpeed -ne $initialPointerChoice){
            $p.PointerSpeed=$selectedPointerSpeed
        }else{
            $p.PointerSpeed=[int]$pointerSpeedSelectionState.OriginalValue
        }
        $p.LogitechDPI=[int]$logitechDpi.Value
        Assert-LogitechDPI $p.LogitechDPI
        $p.DisableAcceleration= -not $accel.Checked
        $p.Width=[int]$width.Value
        $p.Height=[int]$height.Value
        $p.RefreshHz=[int]$hz.Value
        $p.Vibrance=[int]$vibrance.Value
        $p.Hue=[int]$hue.Value
        $p.ApplyNvidia=[bool]$nv.Checked
        $validatedWebsite=Assert-LaunchWebsiteUrl ([string]$websiteUrl.Text)
        $p.LaunchApps=[bool]$apps.Checked
        $p.LaunchWebsiteEnabled=[bool]$websiteEnabled.Checked
        $p.LaunchWebsiteUrl=$validatedWebsite
        $pendingCfgSensitivityState[$ProfileName]=$sensValue
        if($profileHistoryRestoreState.Applied -and $profileHistoryRestoreState.Snapshot){
            $pendingProfileCfgRestoreState[$ProfileName]=[string]$profileHistoryRestoreState.Snapshot.Cfg
        }
        $p.VoicePushToTalkKey=[string]$voiceBox.Tag[$voiceBox.SelectedIndex]
        $stagedVoiceKeys=@()
        if($capturedCS2BindsState.ContainsKey($ProfileName)){$stagedVoiceKeys=@($capturedCS2BindsState[$ProfileName].Keys|Where-Object{[string]$capturedCS2BindsState[$ProfileName][$_] -ceq '+voicerecord'}|ForEach-Object{[string]$_})}
        if($stagedVoiceKeys.Count -and ($stagedVoiceKeys.Count -ne 1 -or $stagedVoiceKeys[0] -cne $p.VoicePushToTalkKey)){
            [void](Remove-CafeCS2PendingVoiceBindActions -ProfileName $ProfileName -BindsByProfile $capturedCS2BindsState)
        }
        $pendingSyncState[$ProfileName] = $true
        $pendingTargetState[$ProfileName]='Backend'
        [void]$backendRetryBlockedState.Remove($ProfileName)
        Save-ProfileSettings
        Write-Log "$ProfileName edited locally: pointer=$($p.PointerSpeed), acceleration enabled=$(-not $p.DisableAcceleration), display=$($p.Width)x$($p.Height)@$($p.RefreshHz), CS2=$($graphicsPreset.Settings.Width)x$($graphicsPreset.Settings.Height) refresh=$refreshPolicy scaling=$scalingMode, vibrance=$($p.Vibrance)%, hue=$($p.Hue) degrees, LogitechDPI=$($p.LogitechDPI), sensitivity=$sensValue."
    }.GetNewClosure()

    $saveLocal.Add_Click({
        try {
            if(& $resolveQueuedBackendWriteBeforeSave){return}
            & $saveEditorValues
            [System.Windows.Forms.MessageBox]::Show("$ProfileName saved locally and waiting to sync.`nChanges on a Deep Freeze PC may disappear after restart.", 'Saved locally', 'OK', 'Information') | Out-Null
            $dialog.DialogResult=[System.Windows.Forms.DialogResult]::OK
            $dialog.Close()
        } catch {
            Write-Log -Message "Save Locally failed for ${ProfileName}: $($_.Exception.Message)" -Level 'ERROR' -FileDetail ([string]$_.ScriptStackTrace)
            [System.Windows.Forms.MessageBox]::Show("Could not save ${ProfileName}:`n$($_.Exception.Message)`n`nSee LIVE LOGS for the failing line.", 'Profile Editor', 'OK', 'Error') | Out-Null
        }
    }.GetNewClosure())

    $saveSync.Add_Click({
        try{
            if(& $resolveQueuedBackendWriteBeforeSave){return}
            & $saveEditorValues
            $newline=[Environment]::NewLine
            $message=('Sync '+$ProfileName+' profile, graphics, and selected CFG changes to the backend?'+$newline+
                'The edit is already saved locally. If the backend is unavailable, it stays pending and will never be written directly to GitHub.')
            $confirm=[System.Windows.Forms.MessageBox]::Show($message,'Confirm backend sync','YesNo','Question')
            if($confirm -ne [System.Windows.Forms.DialogResult]::Yes){
                $status.Text='Waiting to sync; local edit kept.'
                $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
                return
            }
            $token=Get-CafeBackendSyncToken -OwnerWindow $dialog
            if([string]::IsNullOrWhiteSpace([string]$token)){
                $status.Text='Waiting to sync; authorization canceled.'
                $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
                return
            }
            try{
                $saveSync.Enabled=$false
                $dialog.Cursor=[System.Windows.Forms.Cursors]::WaitCursor
                $confirmCfgChanges={
                    param($cfgPreview)
                    $icon=if($cfgPreview.HasWarnings){'Warning'}else{'Question'}
                    $reviewText=[string]$cfgPreview.Text+[Environment]::NewLine+[Environment]::NewLine+'Sync this CFG with the profile and graphics settings to the backend?'
                    $review=[System.Windows.Forms.MessageBox]::Show($reviewText,'Review CFG changes','YesNo',$icon)
                    return ($review -eq [System.Windows.Forms.DialogResult]::Yes)
                }.GetNewClosure()
                $syncResult=Sync-ProfileToBackend -ProfileName $ProfileName -Token $token -ConfirmCfgChanges $confirmCfgChanges
                if($syncResult -and $syncResult.Canceled){
                    $status.Text='Waiting to sync; CFG review canceled.'
                    $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
                    return
                }
                [void][System.Windows.Forms.MessageBox]::Show(($ProfileName+' synced to backend revision '+$syncResult.Revision+'. The backend will update the public GitHub mirror.'),
                    'Backend sync complete','OK','Information')
                $dialog.DialogResult=[System.Windows.Forms.DialogResult]::OK
                $dialog.Close()
            }finally{
                $token=$null
                if(-not $dialog.IsDisposed){$saveSync.Enabled=$true;$dialog.Cursor=[System.Windows.Forms.Cursors]::Default}
            }
        }catch{
            Write-Log -Message ($ProfileName+' backend sync failed; local edit remains pending: '+$_.Exception.Message) -Level 'WARN' -FileDetail ([string]$_.ScriptStackTrace)
            $status.Text='Waiting to sync; local edit kept. Retry Save & Sync.'
            $status.ForeColor=[System.Drawing.Color]::FromArgb(255,190,105)
            [void][System.Windows.Forms.MessageBox]::Show(($ProfileName+' is saved locally and waiting to sync.'+[Environment]::NewLine+$_.Exception.Message),
                'Backend sync pending','OK','Warning')
        }
    }.GetNewClosure())

    $wheelFilter=New-Object CafeProfileEditorWheelMessageFilter -ArgumentList $editorTabs
    [System.Windows.Forms.Application]::AddMessageFilter($wheelFilter)
    try {
        [void]$dialog.ShowDialog($form)
    } finally {
        [System.Windows.Forms.Application]::RemoveMessageFilter($wheelFilter)
    }
    $dialog.Dispose()
    Update-SelectedProfileCard -Name $ProfileName
}


function Assert-LogitechDPI {
    param([int]$DPI)
    if($DPI -lt 100 -or $DPI -gt 25600){throw 'Logitech DPI must be 100 to 25600.'}
}
$script:LogihubDownloadProcess=$null
$script:LogihubDownloadTimer=$null
$script:LogihubTimingId=0L
$script:LogihubRequestedDPI=$null
$script:LogihubDownloadStatus=$null
$script:LogihubRequestGeneration=0
$script:LiveDpiVerificationTimer=$null
$script:LiveDpiVerificationContext=$null
$script:LogihubExpectedSHA='dc30e45d4ba1df7d043c7c9a0aacda4257e09f5f23bb980466b985b77aa7dda4'
$script:LogihubDirectory=Join-Path $env:LOCALAPPDATA 'CafeLauncher\logihub'
$script:LogihubExe=Join-Path $script:LogihubDirectory 'logihub.exe'
function Get-LogihubExecutable {
    if(-not (Test-Path -LiteralPath $script:LogihubExe -PathType Leaf)){throw 'logihub.exe not downloaded yet.'}
    if((Get-FileHash -LiteralPath $script:LogihubExe -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant() -ne $script:LogihubExpectedSHA){
        throw 'Cached logihub.exe checksum mismatch; refusing to execute.'
    }
    return $script:LogihubExe
}
function Start-LogihubDownloadWorker {
    [void](New-Item -ItemType Directory -Path $script:LogihubDirectory -Force -ErrorAction Stop)
    $id=[guid]::NewGuid().ToString('N')
    $status=Join-Path $script:LogihubDirectory ('download-'+$id+'.status')
    $temp=Join-Path $script:LogihubDirectory ('logihub-'+$id+'.tmp')
    $exe=$script:LogihubExe
    $expected=$script:LogihubExpectedSHA
    $worker=@'
param([string]$Temp,[string]$Destination,[string]$Status,[string]$Expected)
try {
    $ErrorActionPreference='Stop'
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri 'https://github.com/fabjoncela/better-logihub/releases/download/v0.1.0-c54d.1/logihub.exe' -OutFile $Temp -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
    if((Get-FileHash -LiteralPath $Temp -Algorithm SHA256).Hash.ToLowerInvariant() -ne $Expected){throw 'Downloaded Logitech helper SHA-256 verification failed.'}
    Move-Item -LiteralPath $Temp -Destination $Destination -Force -ErrorAction Stop
    [IO.File]::WriteAllText($Status,'OK')
} catch {
    [IO.File]::WriteAllText($Status,('ERROR: '+$_.Exception.Message))
} finally {
    Remove-Item -LiteralPath $Temp -Force -ErrorAction SilentlyContinue
}
'@

    $worker=$worker.Replace('param([string]$Temp,[string]$Destination,[string]$Status,[string]$Expected)',(
        '$Temp='+("'"+$temp.Replace("'","''")+"'")+'; '+
        '$Destination='+("'"+$exe.Replace("'","''")+"'")+'; '+
        '$Status='+("'"+$status.Replace("'","''")+"'")+'; '+
        '$Expected='+("'"+$expected+"'")))
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($worker))
    try{$process=Start-Process -FilePath 'powershell.exe' -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand '+$encoded) -WindowStyle Hidden -PassThru -ErrorAction Stop}
    catch{Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue;throw}
    return [pscustomobject]@{Process=$process;StatusPath=$status}
}
function Start-LogihubAsyncDownload {
    if($script:LogihubDownloadProcess -and -not $script:LogihubDownloadProcess.HasExited){return}
    $worker=Start-LogihubDownloadWorker
    $script:LogihubDownloadStatus=$worker.StatusPath
    $script:LogihubDownloadProcess=$worker.Process
    $script:LogihubTimingId=Start-CafeTimingOperation -Type 'External process' -Name 'Logitech helper download (app-observed)' -Uri 'https://github.com/fabjoncela/better-logihub/releases/download/v0.1.0-c54d.1/logihub.exe'
    Write-Log 'Logitech helper download started in background (pinned C54D release). Other profile actions continue.'
    if(-not $script:LogihubDownloadTimer){
        $script:LogihubDownloadTimer=New-Object System.Windows.Forms.Timer
        $script:LogihubDownloadTimer.Interval=400
        $script:LogihubDownloadTimer.Add_Tick({
            if(-not $script:LogihubDownloadProcess){return}
            if(-not $script:LogihubDownloadProcess.HasExited){return}
            $script:LogihubDownloadTimer.Stop()
            $statusPath=$script:LogihubDownloadStatus
            $statusText=''
            $downloadOutcome='Failed'
            try {
                if(Test-Path -LiteralPath $statusPath -PathType Leaf){$statusText=[IO.File]::ReadAllText($statusPath)}
                if($statusText -ne 'OK'){throw ('Logitech download failed: '+$(if($statusText){$statusText}else{'worker exited without completion status'}))}
                [void](Get-LogihubExecutable)
                $downloadOutcome='Success'
                Write-Log 'Verified Logitech helper downloaded successfully.'
                if($null -ne $script:LogihubRequestedDPI){
                    $dpi=[int]$script:LogihubRequestedDPI
                    $script:LogihubRequestedDPI=$null
                    $run=$script:LogihubRequestedRun
                    if(-not $run){$run='Manual DPI'}
                    Start-StepScope -Run $run -Step 'Logitech live DPI'
                    try{Set-LogitechLiveDPI -DPI $dpi}catch{Write-Log ('Delayed Logitech DPI failed: '+$_.Exception.Message) 'ERROR';Set-RunOutcome -Run $run -Setting 'Logitech live DPI' -Requested ([string]$dpi) -Target 'Selected Superlight' -Status FAILED -Detail $_.Exception.Message}
                    finally{Complete-StepScope -Detail 'Async DPI command finished; review read-back verification.';Write-RunSummary -Run $run}
                }
            } catch {
                Write-Log $_.Exception.Message 'ERROR'
                if($null -ne $script:LogihubRequestedDPI){
                    $run=$script:LogihubRequestedRun
                    if(-not $run){$run='Manual DPI'}
                    Set-StepResult -Run $run -Step 'Logitech live DPI' -Status FAILED -Detail $_.Exception.Message
                    Set-RunOutcome -Run $run -Setting 'Logitech live DPI' -Requested ([string]$script:LogihubRequestedDPI) -Target 'Selected Superlight (helper download)' -Status FAILED -Detail $_.Exception.Message
                    Write-RunSummary -Run $run
                }
                $script:LogihubRequestedDPI=$null
            } finally {
                if($script:LogihubTimingId -gt 0){Complete-CafeTimingOperation -Id $script:LogihubTimingId -Outcome $downloadOutcome;$script:LogihubTimingId=0L}
                Remove-Item -LiteralPath $statusPath -Force -ErrorAction SilentlyContinue
                $script:LogihubDownloadProcess.Dispose()
                $script:LogihubDownloadProcess=$null
            }
        })
    }
    $script:LogihubDownloadTimer.Start()
}
function Start-CafeWebLogitechPreparation {
    if(Test-Path -LiteralPath $script:LogihubExe -PathType Leaf){
        try{[void](Get-LogihubExecutable);return [pscustomobject]@{Ready=$true;Worker=$null;Error=$null}}
        catch{
            if($_.Exception.Message -notlike 'Cached logihub.exe checksum mismatch*'){throw}
            Write-Log ('Web action found an outdated Logitech helper; starting pinned replacement download in background: '+$_.Exception.Message) 'WARN'
        }
    }
    $worker=Start-LogihubDownloadWorker
    Write-Log 'Web action started pinned Logitech helper preparation in the background; profile settings will continue while it downloads.' 'INFO'
    return [pscustomobject]@{Ready=$false;Worker=$worker;Error=$null}
}
function Complete-CafeWebLogitechPreparation {
    param($Preparation)
    if(-not $Preparation){throw 'Logitech helper preparation was not started.'}
    if($Preparation.Error){throw [string]$Preparation.Error}
    if($Preparation.Ready){return}
    $worker=$Preparation.Worker
    if(-not $worker -or -not $worker.Process){throw 'Logitech helper download worker is unavailable.'}
    try{
        $worker.Process.WaitForExit()
        $statusText=''
        if(Test-Path -LiteralPath $worker.StatusPath -PathType Leaf){$statusText=[IO.File]::ReadAllText($worker.StatusPath)}
        if($statusText -ne 'OK'){throw ('Logitech download failed: '+$(if($statusText){$statusText}else{'worker exited without completion status'}))}
        [void](Get-LogihubExecutable)
        Write-Log 'Web action Logitech helper download completed and passed SHA-256 verification.' 'INFO'
    }finally{
        $worker.Process.Dispose()
        Remove-Item -LiteralPath $worker.StatusPath -Force -ErrorAction SilentlyContinue
    }
}
function Ensure-LogihubWebExecutable {
    if(Test-Path -LiteralPath $script:LogihubExe -PathType Leaf){
        try{[void](Get-LogihubExecutable);return $script:LogihubExe}
        catch{Write-Log ('Cached Logitech helper is not current; replacing it from the pinned release: '+$_.Exception.Message) 'WARN'}
    }
    [void](New-Item -ItemType Directory -Path $script:LogihubDirectory -Force -ErrorAction Stop)
    $temp=Join-Path $script:LogihubDirectory ('logihub-web-'+[guid]::NewGuid().ToString('N')+'.tmp')
    try{
        [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri 'https://github.com/fabjoncela/better-logihub/releases/download/v0.1.0-c54d.1/logihub.exe' -OutFile $temp -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
        if((Get-FileHash -LiteralPath $temp -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant() -ne $script:LogihubExpectedSHA){throw 'Downloaded Logitech helper SHA-256 verification failed.'}
        if(Test-Path -LiteralPath $script:LogihubExe -PathType Leaf){[IO.File]::Replace($temp,$script:LogihubExe,$null)}
        else{[IO.File]::Move($temp,$script:LogihubExe)}
    }finally{Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}
    return (Get-LogihubExecutable)
}

function Request-LogitechLiveDPI {
    param([int]$DPI=800,[switch]$WebAction)
    Assert-LogitechDPI $DPI
    if($WebAction){
        Ensure-LogihubWebExecutable | Out-Null
        Set-LogitechLiveDPI -DPI $DPI -WebAction
        return
    }
    $script:LogihubRequestGeneration++
    $script:LogihubRequestedDPI=$DPI
    $script:LogihubRequestedRun=if($script:StepScope){$script:StepScope.Run}else{'Manual DPI'}
    $cacheReady=$false
    if(Test-Path -LiteralPath $script:LogihubExe -PathType Leaf){
        try {
            [void](Get-LogihubExecutable)
            $cacheReady=$true
        } catch {
            if($_.Exception.Message -notlike 'Cached logihub.exe checksum mismatch*'){
                $script:LogihubRequestedDPI=$null
                throw ('Logitech helper cache verification failed: '+$_.Exception.Message)
            }
            Write-Log 'Cached Logitech helper is outdated or fails SHA-256; downloading the pinned C54D release. Old helper will not be executed.' 'WARN'
        }
    }
    if($cacheReady){
        $dpi=[int]$script:LogihubRequestedDPI
        $script:LogihubRequestedDPI=$null
        Write-Log 'Logitech helper cache verified successfully.'
        Set-LogitechLiveDPI -DPI $dpi
        return
    }
    if($script:LogihubDownloadProcess){
        Write-Log ('Logitech download pending; latest requested live DPI = '+$DPI)
        Set-RunOutcome -Run $script:LogihubRequestedRun -Setting 'Logitech live DPI' -Requested ([string]$DPI) -Target 'Selected Superlight (pending device detection)' -Status PENDING -Detail 'Pinned helper download is still running.'
        return
    }
    Set-RunOutcome -Run $script:LogihubRequestedRun -Setting 'Logitech live DPI' -Requested ([string]$DPI) -Target 'Selected Superlight (pending device detection)' -Status PENDING -Detail 'Pinned helper download started; DPI apply waits for download verification.'
    Start-LogihubAsyncDownload
}

function Invoke-Logihub {
    param([string[]]$Arguments,[switch]$QuietOutput)
    $exe=Get-LogihubExecutable
    $output=(& $exe @Arguments 2>&1 | Out-String).Trim()
    $code=$LASTEXITCODE
    if($output -and -not $QuietOutput){Write-Log ('logihub '+($Arguments -join ' ')+': '+$output)}
    if($code -ne 0){throw ('logihub exited '+$code+': '+$output)}
    return $output
}

function Select-SuperlightDevice {
    param([Parameter(Mandatory=$true)][string]$Json)
    try {$rows=@(ConvertFrom-Json -InputObject $Json -ErrorAction Stop | ForEach-Object {$_})}
    catch{throw ('Could not parse Logitech device list as JSON: '+$_.Exception.Message)}
    $matches=New-Object 'System.Collections.Generic.List[object]'
    foreach($row in $rows){
        if($null -eq $row){continue}
        $model=[string]$row.model_id
        $name=[string]$row.display_name
        if($model -notin @('pro_x_wireless_mouse','pro_x_2_wireless_mouse')){continue}
        if(([string]$row.type) -match '^(receiver)$'){continue}
        if(([string]$row.status) -ne 'connected'){continue} # paired but powered-off mice report 'unreachable: ...'
        $idx=0
        if(-not [int]::TryParse(([string]$row.index),[ref]$idx) -or $idx -lt 0){continue}
        $matches.Add([pscustomobject]@{Index=$idx;Model=$model;Name=$name})
    }
    if($matches.Count -eq 0){throw 'No supported PRO X SUPERLIGHT 1 or 2 detected. Check mouse/receiver and connection.'}
    if($matches.Count -gt 1){
        $names=($matches | ForEach-Object { $_.Name+' (device '+$_.Index+')' }) -join ', '
        throw ('Multiple Superlight mice detected: '+$names+'. DPI was NOT changed; disconnect other mouse before retrying.')
    }
    return $matches[0]
}
function Get-SelectedSuperlight {
    $json=Invoke-Logihub -Arguments @('--json','list')
    $selected=Select-SuperlightDevice -Json $json
    Write-Log ('Logitech target: '+$selected.Name+' (device '+$selected.Index+')')
    return $selected
}

function Test-SameSuperlight {
    param($Expected,$Actual)
    return ($Expected -and $Actual -and [int]$Expected.Index -eq [int]$Actual.Index -and
        [string]$Expected.Model -ceq [string]$Actual.Model)
}
function Get-LogitechDPIReadback {
    param([int]$DeviceIndex)
    $read=Invoke-Logihub -Arguments @('dpi','get','--device',([string]$DeviceIndex)) -QuietOutput
    foreach($line in @($read -split '\r?\n' | Where-Object {$_ -match '\S'})){
        if($line -match ('^\s*'+$DeviceIndex+'\s+.+?\s+(\d+)\s*$')){
            $dpi=[int]$Matches[1]
            Write-Log ('Logitech DPI read-back: '+$dpi+' DPI (device '+$DeviceIndex+').')
            return $dpi
        }
    }
    throw ('Logitech DPI read-back cannot be parsed for device '+$DeviceIndex+': '+$read)
}
function Get-LogitechOnboardMode {
    param($Target)
    $current=Get-SelectedSuperlight
    if(-not (Test-SameSuperlight -Expected $Target -Actual $current)){
        throw 'The connected Superlight changed before its mode was read.'
    }
    $json=Invoke-Logihub -Arguments @('onboard','mode','get','--json','--device',([string]$Target.Index))
    try{$result=ConvertFrom-Json -InputObject $json -ErrorAction Stop}
    catch{throw ('Could not parse Logitech mode response: '+$_.Exception.Message)}
    if($null -eq $result.device -or [int]$result.device -ne [int]$Target.Index){throw 'Logitech mode response was missing the expected device index.'}
    $mode=([string]$result.mode).Trim().ToLowerInvariant()
    if($mode -notin @('onboard','host')){throw ('Logitech reported an unsupported mode: '+$mode)}
    return $mode
}
function Invoke-LogitechDPISetAndReadback {
    param($Target,[int]$DPI)
    $current=Get-SelectedSuperlight
    if(-not (Test-SameSuperlight -Expected $Target -Actual $current)){
        throw 'The connected Superlight changed before DPI apply; no write was attempted.'
    }
    $before=Get-LogitechDPIReadback -DeviceIndex ([int]$current.Index)
    if($before -eq $DPI){
        $after=Get-SelectedSuperlight
        if(-not (Test-SameSuperlight -Expected $current -Actual $after)){
            throw 'The connected Superlight changed during DPI read-back; the matching value was not attributed to a different mouse.'
        }
        Write-Log ('Logitech DPI already matched '+$DPI+' DPI (device '+$current.Index+'); no setter was called.')
        return [pscustomobject]@{Value=$before;AlreadyMatched=$true}
    }
    [void](Invoke-Logihub -Arguments @('dpi','set',([string]$DPI),'--device',([string]$current.Index)))
    $after=Get-SelectedSuperlight
    if(-not (Test-SameSuperlight -Expected $current -Actual $after)){
        throw 'The connected Superlight changed during DPI apply; read-back was not attributed to a different device.'
    }
    $actual=Get-LogitechDPIReadback -DeviceIndex ([int]$current.Index)
    if($actual -ne $DPI){throw ('DPI read-back was '+$actual+', expected '+$DPI)}
    return [pscustomobject]@{Value=$actual;AlreadyMatched=$false}
}
function Schedule-LogitechDpiVerification {
    param($Target,[int]$DPI,[int]$Generation,[string]$Run)
    if($script:LiveDpiVerificationTimer){$script:LiveDpiVerificationTimer.Stop();$script:LiveDpiVerificationTimer.Dispose()}
    $script:LiveDpiVerificationContext=[pscustomobject]@{Target=$Target;DPI=$DPI;Generation=$Generation;Run=$Run}
    $script:LiveDpiVerificationTimer=New-Object System.Windows.Forms.Timer
    $script:LiveDpiVerificationTimer.Interval=1500
    $script:LiveDpiVerificationTimer.Add_Tick({
        $timer=$script:LiveDpiVerificationTimer
        $timer.Stop()
        $context=$script:LiveDpiVerificationContext
        try {
            if(-not $context -or $context.Generation -ne $script:LogihubRequestGeneration){return}
            Start-StepScope -Run $context.Run -Step 'Delayed Logitech DPI verification'
            $current=Get-SelectedSuperlight
            if(-not (Test-SameSuperlight -Expected $context.Target -Actual $current)){
                Write-Log 'The connected Superlight changed after DPI apply; delayed verification did not target a different mouse.' 'WARN'
                Set-RunOutcome -Run $context.Run -Setting 'Delayed Logitech DPI verification' -Requested ([string]$context.DPI) -Target ($context.Target.Name+' device '+$context.Target.Index) -Status SKIPPED -Detail 'The connected mouse identity changed; no other device was queried for verification.'
            }else{
                $actual=Get-LogitechDPIReadback -DeviceIndex ([int]$context.Target.Index)
                if($actual -ne $context.DPI){Write-Log ('DPI changed after apply: requested '+$context.DPI+', delayed read-back '+$actual+'. G HUB or onboard profile may have restored it.') 'WARN';$verifyStatus='FALLBACK'}
                else{Write-Log ('Delayed Logitech DPI verification passed: '+$actual+' DPI.');$verifyStatus='APPLIED'}
                Set-RunOutcome -Run $context.Run -Setting 'Delayed Logitech DPI verification' -Requested ([string]$context.DPI) -Target ($context.Target.Name+' device '+$context.Target.Index) -Status $verifyStatus -Actual ([string]$actual) -Detail 'Delayed read-back checks whether another Logitech profile changed DPI.'
            }
            Complete-StepScope -Detail 'Delayed read-back checks whether another Logitech profile changed DPI after application.'
            Write-RunSummary -Run $context.Run
        }catch{
            if($script:StepScope){Write-Log ('Delayed Logitech DPI verification failed: '+$_.Exception.Message) 'WARN';Set-RunOutcome -Run $context.Run -Setting 'Delayed Logitech DPI verification' -Requested ([string]$context.DPI) -Target 'Selected Superlight' -Status FAILED -Detail $_.Exception.Message;Complete-StepScope -Detail 'Delayed DPI could not be verified.';Write-RunSummary -Run $context.Run}
            else{Write-Log ('Delayed Logitech DPI verification skipped: '+$_.Exception.Message) 'WARN'}
        }finally{$timer.Dispose();$script:LiveDpiVerificationTimer=$null;$script:LiveDpiVerificationContext=$null}
    })
    $script:LiveDpiVerificationTimer.Start()
}

function Set-LogitechLiveDPI {
    param([int]$DPI=800,[switch]$WebAction)
    Assert-LogitechDPI $DPI
    if(@(Get-Process -Name lghub,lghub_agent -ErrorAction SilentlyContinue).Count -gt 0){
        Write-Log 'G HUB detected; applying the requested live DPI once. G HUB may override it while it is running.' 'WARN'
    }
    $target=Get-SelectedSuperlight
    $deviceIndex=[int]$target.Index
    $usedHostFallback=$false
    $standardFailure=$null
    try{$dpiApply=Invoke-LogitechDPISetAndReadback -Target $target -DPI $DPI;$readValue=[int]$dpiApply.Value}
    catch{$standardFailure=$_.Exception.Message}
    if($standardFailure){
        if([string]$target.Model -cne 'pro_x_wireless_mouse'){
            throw ('Logitech DPI verification failed: requested '+$DPI+'; '+$standardFailure)
        }
        Write-Log ('Superlight 1 standard DPI path did not verify ('+$standardFailure+'); trying host-mode fallback.') 'WARN'
        $switchedToHost=$false
        try{
            $current=Get-SelectedSuperlight
            if(-not (Test-SameSuperlight -Expected $target -Actual $current)){
                throw 'The connected Superlight changed before host-mode fallback; no mode change was attempted.'
            }
            $mode=Get-LogitechOnboardMode -Target $current
            Write-Log ('Superlight 1 host-mode fallback: current mode is '+$mode+'.')
            if($mode -eq 'onboard'){
                $switchedToHost=$true
                Write-Log 'Switching Superlight 1 to host mode for the live DPI retry.'
                [void](Invoke-Logihub -Arguments @('onboard','mode','set','off','--device',([string]$deviceIndex)))
            }
            $verifiedMode=Get-LogitechOnboardMode -Target $current
            if($verifiedMode -ne 'host'){throw ('Host-mode switch was not verified; mode='+$verifiedMode)}
            $dpiApply=Invoke-LogitechDPISetAndReadback -Target $current -DPI $DPI;$readValue=[int]$dpiApply.Value
            $usedHostFallback=$true
            Write-Log ('Superlight 1 host-mode DPI fallback verified: requested '+$DPI+'; read-back '+$readValue+' (device '+$deviceIndex+'); mouse remains in host mode.')
        }catch{
            $fallbackFailure=$_.Exception.Message
            if($switchedToHost){
                try{
                    $now=Get-SelectedSuperlight
                    if(Test-SameSuperlight -Expected $target -Actual $now){
                        [void](Invoke-Logihub -Arguments @('onboard','mode','set','on','--device',([string]$deviceIndex)))
                        $restoredMode=Get-LogitechOnboardMode -Target $target
                        if($restoredMode -ne 'onboard'){throw ('Onboard-mode restoration was not verified; mode='+$restoredMode)}
                        Write-Log 'Superlight 1 host-mode fallback failed; onboard mode restoration verified.' 'WARN'
                    }else{$fallbackFailure+='; mouse identity changed so onboard-mode restoration was skipped'}
                }catch{$fallbackFailure+='; failed to restore onboard mode: '+$_.Exception.Message}
            }
            throw ('Standard DPI path failed ('+$standardFailure+'); Superlight 1 host-mode fallback failed ('+$fallbackFailure+').')
        }
    }else{
        Write-Log ('Logitech live DPI verified: requested '+$DPI+'; read-back '+$readValue+' (device '+$deviceIndex+').')
    }
    $run=if($script:StepScope){$script:StepScope.Run}elseif($script:LogihubRequestedRun){$script:LogihubRequestedRun}else{'Manual DPI'}
    $detail=if($dpiApply.AlreadyMatched){'Live DPI read-back already matched; device identity was revalidated and no DPI write was sent.'}else{'Device identity was revalidated before applying and reading back DPI.'}
    if($usedHostFallback){$detail='Standard path failed read-back; Superlight 1 host-mode fallback applied and verified DPI. Host mode remains active.'}
    Set-RunOutcome -Run $run -Setting 'Logitech live DPI' -Requested ([string]$DPI) -Target ($target.Name+' device '+$deviceIndex) -Status APPLIED -Actual ([string]$readValue) -Detail $detail
    if(-not $WebAction){Schedule-LogitechDpiVerification -Target $target -DPI $DPI -Generation $script:LogihubRequestGeneration -Run $run}
}
function Set-LogitechOnboardDPI {
    param([int]$DPI=800)
    Assert-LogitechDPI $DPI
    $answer=[System.Windows.Forms.MessageBox]::Show(
        ('This WRITES mouse onboard memory (survives Deep Freeze/reboot).'+[Environment]::NewLine+
        'Back up existing memory, set DPI '+$DPI+' and enable onboard mode?'),
        'Confirm Onboard DPI Write','YesNo','Warning')
    if($answer -ne [System.Windows.Forms.DialogResult]::Yes){Write-Log 'Onboard DPI cancelled.';return}
    $target=Get-SelectedSuperlight
    $folder=Join-Path $env:LOCALAPPDATA 'CafeLauncher\logihub\onboard-backups'
    [void](New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop)
    $backup=Join-Path $folder ('onboard-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'.bin')
    [void](Invoke-Logihub -Arguments @('onboard','dump','--out',$backup,'--device',([string]$target.Index)))
    if(-not (Test-Path -LiteralPath $backup -PathType Leaf) -or (Get-Item -LiteralPath $backup).Length -le 0){
        throw 'Onboard backup is missing/empty; no memory changes attempted.'
    }
    Write-Log ('Onboard backup: '+$backup)
    [void](Invoke-Logihub -Arguments @('onboard','set-dpi',([string]$DPI),'--default','1','--shift',([string]$DPI),'--device',([string]$target.Index)))
    [void](Invoke-Logihub -Arguments @('onboard','mode','set','on','--device',([string]$target.Index)))
    Write-Log ('Onboard DPI '+$DPI+' command completed. Backup: '+$backup)
}
function ConvertTo-ManualLogitechDPI {
    param([AllowEmptyString()][string]$Text)
    $raw=$Text.Trim()
    if($raw -notmatch '^[0-9]{1,5}$'){
        throw 'Type a whole-number DPI between 100 and 25600.'
    }
    $dpi=[int]::Parse($raw,[Globalization.CultureInfo]::InvariantCulture)
    Assert-LogitechDPI -DPI $dpi
    return $dpi
}
function Invoke-LogitechDpiButton {
    param([int]$DPI=800,[switch]$Onboard)
    try {
        Assert-LogitechDPI -DPI $DPI
        if($Onboard){Set-LogitechOnboardDPI -DPI $DPI}
        else{Request-LogitechLiveDPI -DPI $DPI}
    } catch {
        Write-Log ('Logitech DPI failed: '+$_.Exception.Message) 'ERROR'
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Logitech DPI','OK','Warning')
    }
}

function Invoke-GamingProfile {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$WebAction,$WebSnapshot,[long]$WebSteamUserId=0,[string]$WebCfgDirectory='', [string]$WebSteamPath='')
    if (-not $script:GamingProfiles.Contains($ProfileName)) {
        Write-Log "Unknown gaming profile: $ProfileName" 'ERROR'
        return
    }
    $profileSnapshot=$null
    if($WebAction){
        $profileSnapshot=$WebSnapshot
        if(-not $profileSnapshot -or [string]$profileSnapshot.Source -cne 'Backend'){throw 'A verified primary-backend profile snapshot is required.'}
        $profileSource='Backend'
    }else{
        if(-not (Resolve-PendingProfileChanges -ProfileName $ProfileName)){return}
        $refreshResult=Refresh-ProfileFromBackend -ProfileName $ProfileName -PassThruSnapshot
        if($refreshResult -and $refreshResult.PSObject.Properties['Profile'] -and $refreshResult.PSObject.Properties['Graphics'] -and $refreshResult.PSObject.Properties['Cfg']){
        $profileSnapshot=$refreshResult
        $profileSource=[string]$profileSnapshot.Source
        }else{$profileSource=[string]$refreshResult}
        if(-not (Confirm-LocalProfileApply -ProfileName $ProfileName -Source $profileSource)){return}
    }
    if([bool]$script:GamingProfiles[$ProfileName].ApplyNvidia){
        try{
            if($profileSnapshot){$graphicsPreset=Get-ProfileGraphicsPreset -ProfileName $ProfileName -CloudSnapshot $profileSnapshot}
            else{$graphicsPreset=Get-ProfileGraphicsPreset -ProfileName $ProfileName -RequireVerifiedCloud}
            $script:GamingProfiles[$ProfileName].ScalingMode=[int]$graphicsPreset.ScalingMode
            Write-Log ("$ProfileName profile apply verified graphics/$ProfileName.json from the backend or mirror; authoritative ScalingMode="+$graphicsPreset.ScalingMode+'.')
            try{Save-ProfileSettings}catch{Write-Log ("Unable to cache the verified $ProfileName scaling mode locally: "+$_.Exception.Message) 'WARN'}
        }catch{
            $message="Could not verify the latest cloud CS2 graphics settings for $ProfileName. No profile actions were applied, to avoid using a different scaling mode than Apply Graphics.`r`n`r`n$($_.Exception.Message)"
            Write-Log ("$ProfileName profile apply canceled: "+$message) 'ERROR'
            if(-not $WebAction){[void][System.Windows.Forms.MessageBox]::Show($message,'Cloud Graphics Refresh Failed','OK','Warning')}
            if($WebAction){throw $message}
            return
        }
    }
    $script:ActiveRunName=$ProfileName
    $script:StepResults.Clear()
    Clear-RunOutcomes -Run $ProfileName
    $profile = $script:GamingProfiles[$ProfileName]
    Write-Log "$ProfileName full routine started: mouse, NVIDIA, CS2 config, applications."
    $steps = @(
        @{ Name = 'Windows mouse speed/acceleration'; Action = {
            Apply-ProfileMouse -ProfileName $ProfileName -PointerSpeed ([int]$profile.PointerSpeed) -DisableAcceleration ([bool]$profile.DisableAcceleration) -SkipPointerOptions -WebAction:$WebAction
        } }
    )
    $steps += @{ Name = 'Desktop color settings'; Action = { Apply-NvidiaDesktopColorSettings } }
    if ($profile.ApplyNvidia) {
        $steps += @{ Name = 'NVIDIA settings'; Action = { Apply-NvidiaGamingSettings -Width ([int]$profile.Width) -Height ([int]$profile.Height) -RefreshHz ([int]$profile.RefreshHz) -Vibrance ([int]$profile.Vibrance) -Hue ([int]$profile.Hue) -ScalingMode ([int]$profile.ScalingMode) } }
    }
    $profileCfgName = [string]$profile.ConfigFile
    $profileCfgSnapshot=$profileSnapshot
    if (-not [string]::IsNullOrWhiteSpace($profileCfgName)) {
        $profileCfgUrl = [string]$profile.CfgDownloadUrl
        if ($ProfileName -eq 'FabMode' -and [string]::IsNullOrWhiteSpace($profileCfgUrl)) {
            $profileCfgUrl = $script:FabCfgCloudUrl
        }
        $steps += @{ Name = "Install CS2 $profileCfgName"; Action = {
            if($WebAction){
                if(-not (Test-CafeWebPinnedActionTarget -SteamUserId $WebSteamUserId -SteamPath $WebSteamPath -CfgDirectory $WebCfgDirectory)){
                    throw 'Steam session or pinned CS2 CFG target changed before profile CFG installation.'
                }
                $cfgInstalled=Install-ProfileCfg -Silent -CfgName $profileCfgName -DownloadUrl $profileCfgUrl -CloudPreferred:([bool]$profileCfgUrl) -CloudSnapshot $profileCfgSnapshot -UseSnapshotOnly -CfgDirectory $WebCfgDirectory
            }else{
                $cfgInstalled=Install-ProfileCfg -Silent -CfgName $profileCfgName -DownloadUrl $profileCfgUrl -CloudPreferred:([bool]$profileCfgUrl) -CloudSnapshot $profileCfgSnapshot -UseSnapshotOnly
            }
            Set-RunOutcome -Run $ProfileName -Setting 'CS2 profile CFG' -Requested $profileCfgName -Target 'Active Steam CS2 cfg folder' -Status $(if($cfgInstalled){'APPLIED'}else{'FAILED'}) -Actual $(if($cfgInstalled){'SHA-256 verified'}else{'not installed'}) -Detail $(if($cfgInstalled){'Selected source copied and verified.'}else{'Install-ProfileCfg did not confirm installation.'})
            if(-not $cfgInstalled){throw ('CS2 CFG install was not verified: '+$profileCfgName)}
        } }
    }
    if ($profile.LaunchApps) {
        $steps += @{ Name = 'Launch apps (without G HUB; including Mouse Pointer Options)'; Action = { Launch-ProfileApps -SkipGHub -ProfileName $ProfileName } }
    }
    $webLogitechPreparation=$null
    if($WebAction){
        Start-CafeWebProgressStage -Name 'Logitech helper preparation (background)' -Detail 'Checking the pinned helper cache; downloading and verifying it in parallel with profile settings if needed.'
        try{
            $webLogitechPreparation=Start-CafeWebLogitechPreparation
            if($webLogitechPreparation.Ready){
                Complete-CafeWebProgressStage -Name 'Logitech helper preparation (background)' -Status 'SUCCESS' -Detail 'The cached Logitech helper is already present and SHA-256 verified.'
            }else{
                Write-Log 'Pinned Logitech helper preparation is running alongside Windows, NVIDIA, and CS2 profile steps.' 'INFO'
            }
        }catch{
            $webLogitechPreparation=[pscustomobject]@{Ready=$false;Worker=$null;Error=$_.Exception.Message}
            Complete-CafeWebProgressStage -Name 'Logitech helper preparation (background)' -Status 'FAILED' -Detail ('Helper preparation could not start: '+$_.Exception.Message)
            Write-Log ('Web Logitech helper preparation failed to start: '+$_.Exception.Message) 'ERROR'
        }
    }
    $steps += @{ Name = 'Logitech live DPI'; Action = {
        if($WebAction){
            try{
                Complete-CafeWebLogitechPreparation -Preparation $webLogitechPreparation
                if($webLogitechPreparation -and -not $webLogitechPreparation.Ready -and -not $webLogitechPreparation.Error){
                    Complete-CafeWebProgressStage -Name 'Logitech helper preparation (background)' -Status 'SUCCESS' -Detail 'Background download completed; the pinned helper passed SHA-256 verification.'
                }
            }catch{
                if($webLogitechPreparation -and -not $webLogitechPreparation.Ready -and -not $webLogitechPreparation.Error){
                    Complete-CafeWebProgressStage -Name 'Logitech helper preparation (background)' -Status 'FAILED' -Detail ('Background helper download or verification failed: '+$_.Exception.Message)
                }
                throw
            }
        }
        Request-LogitechLiveDPI -DPI ([int]$profile.LogitechDPI) -WebAction:$WebAction
    } }
    foreach ($step in $steps) {
        Write-Log ("$ProfileName step started: " + $step.Name)
        if($WebAction){Start-CafeWebProgressStage -Name $step.Name -Detail 'Applying this profile step on this PC.'}
        Start-StepScope -Run $ProfileName -Step $step.Name
        try {
            & ($step.Action)
            Write-Log ("$ProfileName step returned: " + $step.Name + ". Check logs for individual success or errors.")
        } catch {
            Write-Log ("$ProfileName step failed: " + $step.Name + ": " + $_.Exception.Message) 'ERROR'
            if($step.Name -eq 'Logitech live DPI'){
                Set-RunOutcome -Run $ProfileName -Setting 'Logitech live DPI' -Requested ([string]$profile.LogitechDPI) -Target 'Selected Superlight' -Status FAILED -Detail $_.Exception.Message
            }
        } finally {
            if($step.Name -eq 'Logitech live DPI' -and $script:LogihubDownloadProcess){
                $script:StepScope=$null
                Set-StepResult -Run $ProfileName -Step $step.Name -Status PENDING -Detail 'Helper downloading; live DPI not yet applied.'
            }else{Complete-StepScope}
            if($WebAction){
                $stepResult=@($script:StepResults|Where-Object{$_.Run -eq $ProfileName -and $_.Step -eq $step.Name}|Select-Object -Last 1)
                if($stepResult.Count){
                    Complete-CafeWebProgressStage -Name $step.Name -Status ([string]$stepResult[0].Status) -Detail ([string]$stepResult[0].Detail)
                }
            }
        }
    }
    Write-RunSummary -Run $ProfileName
    Write-Log "$ProfileName full routine finished. Review logs for individual results."
}

function Get-CS2ProfileBaselineCfgText {
    $lines=@(
        '// CafeLauncher profile baseline captured after CS2 Reset to Default.'
        '// r_low_latency was not saved by the reset; every profile CFG sets it explicitly.'
        'con_enable "1"'
        'bind "`" "toggleconsole"'
        'bind "SPACE" "+jump"'
        'bind "MWHEELUP" "invprev"'
        'bind "MWHEELDOWN" "invnext"'
        'bind "r" "+reload"'
        'bind "f" "+lookatweapon"'
        'bind "x" "slot12"'
        'bind "t" "+spray_menu"'
        'bind "c" "+radialradio"'
        'bind "v" "+radialradio2"'
        'unbind "CAPSLOCK"'
        'unbind "ALT"'
        'unbind "n"'
        'unbind "MOUSE5"'
        'sensitivity "1.25"'
        'zoom_sensitivity_ratio "1"'
        'cl_hud_radar_scale "1"'
        'cl_radar_scale "0.7"'
        'cl_mute_enemy_team "false"'
        'fps_max "400"'
        'r_player_visibility_mode "1"'
    )
    return (($lines -join "`r`n")+"`r`n")
}

function Install-CS2ProfileBaselineCfg {
    param([string]$CfgDirectory='')
    $cfgName='cafelauncher_profile_baseline.cfg'
    $staged=$null
    try {
        if($CfgDirectory){
            $cfgDirectory=[IO.Path]::GetFullPath($CfgDirectory)
            if(-not (Test-Path -LiteralPath $cfgDirectory -PathType Container) -or
               $cfgDirectory -notmatch '(?i)\\game\\csgo\\cfg$'){
                throw 'The pinned CS2 config directory is invalid.'
            }
            $currentCfgDirectory=Find-CS2ConfigFolder -NoPrompt
            if(-not $currentCfgDirectory -or -not [string]::Equals([IO.Path]::GetFullPath($currentCfgDirectory),$cfgDirectory,[StringComparison]::OrdinalIgnoreCase)){
                throw 'The active CS2 config target changed before the reset baseline could be installed.'
            }
        }else{
            $cfgDirectory=Find-CS2ConfigFolder -NoPrompt
        }
        if(-not $cfgDirectory){Write-Log 'CS2 profile baseline install skipped; no unique validated config folder was found.' 'ERROR';return $false}
        $destination=Join-Path $cfgDirectory $cfgName
        $staged=Join-Path $cfgDirectory ($cfgName+'.cafe-'+[Guid]::NewGuid().ToString('N')+'.tmp')
        $encoding=New-Object System.Text.UTF8Encoding($false)
        [IO.File]::WriteAllBytes($staged,$encoding.GetBytes((Get-CS2ProfileBaselineCfgText)))
        $expected=(Get-CafeCfgFileSha256 -Path $staged)
        $previousHash=if(Test-Path -LiteralPath $destination -PathType Leaf){(Get-CafeCfgFileSha256 -Path $destination)}else{$null}
        if($previousHash -eq $expected){Write-Log "$cfgName already matches the captured reset baseline.";return $true}
        if($previousHash){
            $stamp=Get-Date -Format 'yyyyMMdd-HHmmss-fff'
            $backup=Join-Path $cfgDirectory ($cfgName+'.backup-'+$stamp)
            Copy-Item -LiteralPath $destination -Destination $backup -ErrorAction Stop
            if((Get-CafeCfgFileSha256 -Path $backup) -ne $previousHash){throw 'Baseline CFG backup verification failed.'}
            Write-Log "Backed up previous $cfgName to $backup"
        }
        Copy-Item -LiteralPath $staged -Destination $destination -Force -ErrorAction Stop
        if((Get-CafeCfgFileSha256 -Path $destination) -ne $expected){throw 'Baseline CFG SHA-256 verification failed.'}
        Write-Log "CS2 profile baseline installed and verified: $destination"
        return $true
    }catch{Write-Log ('CS2 profile baseline install failed: '+$_.Exception.Message) 'ERROR';return $false}
    finally{if($staged -and (Test-Path -LiteralPath $staged -PathType Leaf)){Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue}}
}

function Get-CS2SteamLaunchArguments {
    param([Parameter(Mandatory=$true)][string]$CfgName)
    if ($CfgName -notmatch '^[A-Za-z0-9_-]+\.cfg$') { throw 'Invalid CFG filename for CS2.' }
    return @('-applaunch', '730', '+exec', 'cafelauncher_profile_baseline.cfg', '+exec', $CfgName)
}

function Install-CafePlayExecCfg {
    param([Parameter(Mandatory=$true)][ValidateSet('Baseline','Profile')][string]$Kind,[string]$CfgName='',[string]$DownloadUrl='',$CloudSnapshot,[string]$CfgDirectory='', [switch]$WebAction)
    if($Kind -eq 'Baseline'){return (Install-CS2ProfileBaselineCfg -CfgDirectory $CfgDirectory)}
    if($WebAction){
        return (Install-ProfileCfg -Silent -CfgName $CfgName -DownloadUrl $DownloadUrl -CloudPreferred:([bool]$DownloadUrl) -CloudSnapshot $CloudSnapshot -UseSnapshotOnly -CfgDirectory $CfgDirectory)
    }
    return (Install-ProfileCfg -Silent -CfgName $CfgName -DownloadUrl $DownloadUrl -CloudPreferred:([bool]$DownloadUrl) -CloudSnapshot $CloudSnapshot -UseSnapshotOnly)
}

function Start-CafePlayExecInSteam {
    param([Parameter(Mandatory=$true)][string]$SteamPath,[Parameter(Mandatory=$true)][string]$CfgName)
    $launchArgs=@(Get-CS2SteamLaunchArguments -CfgName $CfgName)
    [void](Start-Process -FilePath $SteamPath -ArgumentList $launchArgs -ErrorAction Stop)
    return $launchArgs
}

function Wait-CafeWebCS2Start {
    param([ValidateRange(1,110)][int]$TimeoutSeconds=60,[ValidateRange(50,5000)][int]$PollMilliseconds=500)
    $deadline=[DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    do{
        $process=Get-Process -Name 'cs2' -ErrorAction SilentlyContinue | Select-Object -First 1
        if($process){return $process}
        if([DateTime]::UtcNow -ge $deadline){break}
        Start-Sleep -Milliseconds $PollMilliseconds
    }while([DateTime]::UtcNow -lt $deadline)
    return $null
}

function Start-CS2WithProfileCfg {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    if (-not $script:GamingProfiles.Contains($ProfileName)) { throw "Unknown CS2 profile: $ProfileName" }
    $cs2Running=[bool](Get-Process -Name 'cs2' -ErrorAction SilentlyContinue)
    if(-not (Resolve-PendingProfileChanges -ProfileName $ProfileName)){return}
    $refreshResult=Refresh-ProfileFromBackend -ProfileName $ProfileName -PassThruSnapshot
    $profileSnapshot=$null
    if($refreshResult -and $refreshResult.PSObject.Properties['Profile'] -and $refreshResult.PSObject.Properties['Graphics'] -and $refreshResult.PSObject.Properties['Cfg']){
        $profileSnapshot=$refreshResult
        $profileSource=[string]$profileSnapshot.Source
    }else{$profileSource=[string]$refreshResult}
    if(-not (Confirm-LocalProfileApply -ProfileName $ProfileName -Source $profileSource)){return}
    $profile = $script:GamingProfiles[$ProfileName]
    $cfgName = [string]$profile.ConfigFile
    if ($cfgName -notmatch '^[A-Za-z0-9_-]+\.cfg$') { throw "Invalid CFG filename for $ProfileName." }
    Write-Log "$ProfileName Play + Exec: installing the CS2 reset baseline before the selected profile CFG."
    $baselineInstalled=Install-CafePlayExecCfg -Kind Baseline
    if($baselineInstalled -ne $true){
        Write-Log "$ProfileName Play + Exec cancelled: the CS2 reset baseline could not be installed." 'ERROR'
        [System.Windows.Forms.MessageBox]::Show('Unable to install the CS2 profile reset baseline. CS2 was not started. Check LIVE LOGS.','CS2 Baseline Installation Failed','OK','Warning') | Out-Null
        return
    }
    $url = [string]$profile.CfgDownloadUrl
    if ($ProfileName -eq 'FabMode' -and [string]::IsNullOrWhiteSpace($url)) {
        $url = $script:FabCfgCloudUrl
    }
    Write-Log "$ProfileName Play + Exec: installing $cfgName before starting CS2."
    $installed = Install-CafePlayExecCfg -Kind Profile -CfgName $cfgName -DownloadUrl $url -CloudSnapshot $profileSnapshot
    if ($installed -ne $true) {
        Write-Log "$ProfileName Play + Exec cancelled: $cfgName installation did not succeed." 'ERROR'
        [System.Windows.Forms.MessageBox]::Show(
            "Unable to install $cfgName. CS2 was not started. Check LIVE LOGS.",
            'CS2 CFG Installation Failed', 'OK', 'Warning'
        ) | Out-Null
        return
    }
    if($cs2Running){
        Write-Log "$ProfileName Play + Exec installed the reset baseline and current $cfgName; CS2 is already running, so it was not relaunched." 'WARN'
        [System.Windows.Forms.MessageBox]::Show(
            "The reset baseline and current profile CFG are installed. CS2 is already running, so Steam could not execute them at startup." +
            [Environment]::NewLine + [Environment]::NewLine +
            "If the developer console is off, enable it in Settings > Game first. Then run these commands in the console in order:" + [Environment]::NewLine +
            'exec cafelauncher_profile_baseline.cfg' + [Environment]::NewLine +
            "exec $cfgName" +
            [Environment]::NewLine + "Or close CS2 and click Play + Exec again.",
            'CS2 Already Running', 'OK', 'Information'
        ) | Out-Null
        return
    }
    $steamExe = Get-SteamExecutable
    if (-not $steamExe) {
        Write-Log 'Steam was not detected. CFG installed, but CS2 not launched.' 'ERROR'
        [System.Windows.Forms.MessageBox]::Show('Steam not found. CFG installed but CS2 was not launched.', 'Steam Not Found', 'OK', 'Warning') | Out-Null
        return
    }
    $args = @(Start-CafePlayExecInSteam -SteamPath $steamExe -CfgName $cfgName)
    Write-Log "$ProfileName requested CS2 launch via Steam: -applaunch 730 +exec cafelauncher_profile_baseline.cfg +exec $cfgName. Persistent Steam launch options unchanged."
}

function New-CafeWebPlayExecEnvelope {
    param([string]$State,[string]$Summary,[object[]]$Steps,[string]$CfgName,[bool]$Cs2AlreadyRunning,[bool]$SteamLaunchRequested,[string[]]$ConsoleCommands=@(),[bool]$ExecutionOutcomeKnown=$true)
    return [pscustomobject]@{
        schemaVersion=1
        state=$State
        result=[ordered]@{
            summary=$Summary
            steps=@($Steps)
            data=[ordered]@{
                steamLaunchRequested=$SteamLaunchRequested
                cs2AlreadyRunning=$Cs2AlreadyRunning
                executionOutcomeKnown=$ExecutionOutcomeKnown
                cfgName=$CfgName
                consoleCommands=@($ConsoleCommands)
            }
        }
    }
}

function New-CafeWebProfileActionEnvelope {
    param([string]$State,[string]$Summary,[object[]]$Steps,[bool]$ExecutionOutcomeKnown=$true)
    return [pscustomobject]@{schemaVersion=1;state=$State;result=[ordered]@{
        summary=$Summary;steps=@($Steps);data=[ordered]@{executionOutcomeKnown=$ExecutionOutcomeKnown}
    }}
}

function Get-CafeWebPendingReason {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    $queuePath=Get-CafeBackendQueuePath -ProfileName $ProfileName
    if($script:PendingSync[$ProfileName] -or $script:PendingTarget[$ProfileName] -eq 'GitHubLegacy' -or
       (Test-Path -LiteralPath $queuePath -PathType Leaf) -or
       $script:PendingCfgSensitivity.ContainsKey($ProfileName) -or
       $script:PendingProfileCfgRestore.ContainsKey($ProfileName) -or
       ($script:CapturedCS2Convars.ContainsKey($ProfileName) -and $script:CapturedCS2Convars[$ProfileName]) -or
       ($script:CapturedCS2Binds.ContainsKey($ProfileName) -and $script:CapturedCS2Binds[$ProfileName])){
        return 'This profile has local changes awaiting review or sync. Open the Windows dashboard to resolve them before using this web action.'
    }
    return ''
}

function Get-CafeWebActionSnapshot {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[int]$Revision=0,[switch]$NoCache)
    if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown CafeLauncher profile.'}
    $revisionToRead=$Revision
    if($revisionToRead -lt 1){
        $latest=Get-CafeHttpBytes -Uri ($script:BackendBaseUrl+'/v1/profiles/'+[Uri]::EscapeDataString($ProfileName)) -MaxBytes 2097152
        if(-not [int]::TryParse([string]$latest.Headers['X-Profile-Revision'],[ref]$revisionToRead) -or $revisionToRead -lt 1){throw 'The primary backend did not provide a valid current profile revision.'}
    }
    $snapshot=Get-CafeBackendProfileHistoryRevision -ProfileName $ProfileName -Revision $revisionToRead
    if([string]$snapshot.Source -cne 'Backend'){throw 'The web action requires a verified primary-backend snapshot.'}
    if($script:BackendRevisions.ContainsKey($ProfileName) -and [int]$snapshot.Revision -lt [int]$script:BackendRevisions[$ProfileName]){
        throw 'The backend profile revision is older than this PC has verified. Review the restore in the Windows dashboard before applying it.'
    }
    if(-not $NoCache){Set-CafeWebActionSnapshot -ProfileName $ProfileName -Snapshot $snapshot}
    return $snapshot
}

function Set-CafeWebActionSnapshot {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[Parameter(Mandatory=$true)]$Snapshot,[switch]$NoSave)
    $cfgName=[string]$script:GamingProfiles[$ProfileName].ConfigFile
    $remote=ConvertFrom-Json -InputObject ($Snapshot.Profile|ConvertTo-Json -Depth 8 -Compress) -ErrorAction Stop
    $remote.CfgDownloadUrl=$script:BackendBaseUrl+'/v1/cfg/'+$cfgName
    [void](Import-ProfileValues -ProfileName $ProfileName -SavedProfile $remote -SourceLabel 'Backend')
    $script:GraphicsPresets[$ProfileName]=$Snapshot.Graphics
    $script:GamingProfiles[$ProfileName].ScalingMode=[int]$Snapshot.Graphics.ScalingMode
    $script:BackendRevisions[$ProfileName]=[int]$Snapshot.Revision
    $script:BackendSnapshots[$ProfileName]=$Snapshot
    $script:ProfileRefreshStatus[$ProfileName]='Backend'
    Set-CafeCloudReadSourceDisplay -Source 'Backend'
    if(-not $NoSave){try{Save-ProfileSettings}catch{Write-Log ('Could not cache verified web-action profile: '+$_.Exception.Message) 'WARN'}}
}

function Reset-CafeWebPendingEditsAfterRunnerUpdate {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[int]$PinnedRevision=0)
    if($script:CafeHomePlayV2 -or $env:CAFE_WEB_RUNNER_UPDATED -cne '1'){return $null}
    $pendingProfiles=New-Object 'System.Collections.Generic.List[string]'
    foreach($name in @($script:GamingProfiles.Keys)){
        if(Get-CafeWebPendingReason -ProfileName ([string]$name)){$pendingProfiles.Add([string]$name)}
    }
    if(-not $pendingProfiles.Count){Complete-CafeWebRunnerProfileReset;return $null}
    $snapshots=@{}
    foreach($name in $pendingProfiles){
        $revision=if($name -ceq $ProfileName){$PinnedRevision}else{0}
        $snapshots[$name]=Get-CafeWebActionSnapshot -ProfileName $name -Revision $revision -NoCache
    }
    foreach($name in $pendingProfiles){Set-CafeWebActionSnapshot -ProfileName $name -Snapshot $snapshots[$name] -NoSave}
    foreach($name in $pendingProfiles){
        $script:PendingSync[$name]=$false
        [void]$script:PendingCfgSensitivity.Remove($name)
        [void]$script:PendingProfileCfgRestore.Remove($name)
        [void]$script:CapturedCS2Convars.Remove($name)
        [void]$script:CapturedCS2Binds.Remove($name)
        [void]$script:PendingTarget.Remove($name)
        Clear-CafeBackendQueue -ProfileName $name
    }
    try{Save-ProfileSettings}catch{throw ('Profiles were refreshed from the backend, but the discarded-edit state could not be saved: '+$_.Exception.Message)}
    foreach($name in $pendingProfiles){Write-Log ('Local pending '+$name+' edits were discarded after the web runner updated; backend revision '+$snapshots[$name].Revision+' is now authoritative.') 'WARN'}
    Complete-CafeWebRunnerProfileReset
    if($snapshots.ContainsKey($ProfileName)){return $snapshots[$ProfileName]}
    return $null
}

function Complete-CafeWebRunnerProfileReset {
    $marker=Join-Path $env:LOCALAPPDATA 'CafeLauncher\Runner\pending-profile-reset.txt'
    if(Test-Path -LiteralPath $marker -PathType Leaf){
        try{Remove-Item -LiteralPath $marker -Force -ErrorAction Stop}
        catch{Write-Log ('Could not clear the one-time runner-update profile reset marker: '+$_.Exception.Message) 'WARN'}
    }
}

function Invoke-CafeWebApplyProfile {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    $run=$ProfileName
    try{
        Start-CafeWebProgressStage -Name 'Check profile state and refresh verified snapshot' -Detail 'Checking pending edits and reading the selected profile from the backend.'
        $pinnedRevision=0
        $revisionText=if($script:CafeHomePlayV2){$env:CAFE_HOME_PLAY_V2_REVISION}else{$env:CAFE_WEB_PROFILE_REVISION}
        if(-not [int]::TryParse([string]$revisionText,[ref]$pinnedRevision) -or $pinnedRevision -lt 1){throw 'The runner did not provide a valid backend-pinned profile revision.'}
        $snapshot=Reset-CafeWebPendingEditsAfterRunnerUpdate -ProfileName $ProfileName -PinnedRevision $pinnedRevision
        $pending=Get-CafeWebPendingReason -ProfileName $ProfileName
        if($pending){Complete-CafeWebProgressStage -Name 'Check profile state and refresh verified snapshot' -Status 'SKIPPED' -Detail $pending;return (New-CafeWebProfileActionEnvelope -State 'SKIPPED' -Summary $pending -Steps @([ordered]@{name='Profile state';status='SKIPPED';detail=$pending}))}
        if(-not $snapshot){$snapshot=Get-CafeWebActionSnapshot -ProfileName $ProfileName -Revision $pinnedRevision}
        Complete-CafeWebProgressStage -Name 'Check profile state and refresh verified snapshot' -Status 'SUCCESS' -Detail 'The profile, graphics, and CFG snapshot is ready.'
        Start-CafeWebProgressStage -Name 'Verify Steam and CS2 target' -Detail 'Checking the Steam installation and unique CS2 config folder. Steam sign-in is optional.'
        $inventory=Get-PCDiagnostics -AsObject
        $steamUser=Get-CafeWebActiveSteamUserId
        $steamPath=[string]$inventory.Steam.Executable
        $cfgPath=[string]$inventory.CS2.ConfigPath
        if(-not $steamPath -or $inventory.CS2.Status -cne 'DETECTED' -or -not $cfgPath){
            $detail='Steam or a unique CS2 installation/config folder could not be detected. Ensure Steam and CS2 are installed, then retry. Steam sign-in is not required. No profile settings were changed.'
            Complete-CafeWebProgressStage -Name 'Verify Steam and CS2 target' -Status 'SKIPPED' -Detail $detail
            return (New-CafeWebProfileActionEnvelope -State 'SKIPPED' -Summary $detail -Steps @([ordered]@{name='Steam/CS2 preflight';status='SKIPPED';detail=$detail}))
        }
        Complete-CafeWebProgressStage -Name 'Verify Steam and CS2 target' -Status 'SUCCESS' -Detail 'The Steam installation and unique CS2 config target were verified; Steam sign-in is not required.'
        if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate}
        Invoke-GamingProfile -ProfileName $ProfileName -WebAction -WebSnapshot $snapshot -WebSteamUserId $steamUser -WebCfgDirectory $cfgPath -WebSteamPath $steamPath
        $items=@($script:StepResults|Where-Object{$_.Run -eq $run})
        $steps=@($items|Select-Object -First 24|ForEach-Object{[ordered]@{name=[string]$_.Step;status=[string]$_.Status;detail=[string]$_.Detail}})
        foreach($outcome in @($script:RunOutcomes|Where-Object{$_.Run -eq $run}|Select-Object -First 8)){
            $status=switch([string]$outcome.Status){'APPLIED'{'SUCCESS'}'FALLBACK'{'PARTIAL'}'UNVERIFIED'{'PARTIAL'}'SKIPPED'{'SKIPPED'}'FAILED'{'FAILED'}'PENDING'{'PENDING'}default{'PARTIAL'}}
            $detail=[string]$outcome.Detail
            if(-not $detail){$detail=[string]$outcome.Actual}
            $steps+=,[ordered]@{name=[string]$outcome.Setting;status=$status;detail=$detail}
        }
        if(-not $steps.Count){$steps=@([ordered]@{name='Apply profile';status='FAILED';detail='CafeLauncher did not report profile steps.'})}
        $partial=@($steps|Where-Object{$_.status -in @('PARTIAL','SKIPPED','FAILED','PENDING')}).Count -gt 0
        $state=if(@($steps|Where-Object{$_.status -eq 'SUCCESS'}).Count -eq 0 -and @($steps|Where-Object{$_.status -eq 'FAILED'}).Count){'FAILED'}elseif($partial){'PARTIAL'}else{'COMPLETED'}
        $summary=$ProfileName+' profile apply finished. Review each reported setting, including any unsupported or still-pending device action.'
        return (New-CafeWebProfileActionEnvelope -State $state -Summary $summary -Steps $steps)
    }catch{
        $activeProgressStage=Get-Variable -Name CafeWebCurrentProgressStage -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if($activeProgressStage){Complete-CafeWebProgressStage -Name ([string]$activeProgressStage) -Status 'FAILED' -Detail 'This stage stopped with an error; see the final action result.'}
        $steps=@($script:StepResults|Where-Object{$_.Run -eq $run}|Select-Object -First 24|ForEach-Object{[ordered]@{name=[string]$_.Step;status=[string]$_.Status;detail=[string]$_.Detail}})
        $unknown=$steps.Count -gt 0
        $steps+=,[ordered]@{name='Apply profile';status=$(if($unknown){'PARTIAL'}else{'FAILED'});detail='The action stopped before CafeLauncher could confirm every setting.'}
        return (New-CafeWebProfileActionEnvelope -State $(if($unknown){'INTERRUPTED'}else{'FAILED'}) -Summary ('CafeLauncher could not confirm the complete '+$ProfileName+' profile apply. '+$_.Exception.Message) -Steps $steps -ExecutionOutcomeKnown:(-not $unknown))
    }
}

function Get-CafeVerifiedGraphicsModulePath {
    param()
    $expected='4119dd3ef19f5964925a7085c4f819ffc105251d'
    $cache=Join-Path $env:LOCALAPPDATA 'CafeLauncher\graphics-module.ps1'
    $parent=Split-Path -Parent $cache
    if(-not (Test-Path -LiteralPath $parent)){[void](New-Item -Path $parent -ItemType Directory -Force)}
    $localModule=Join-Path (Split-Path -Parent $env:CAFE_SCRIPT) 'graphics\ApplyGraphics.ps1'
    $loaded=$false
    if((Test-Path -LiteralPath $localModule -PathType Leaf) -and (Get-GitBlobSha -Bytes ([IO.File]::ReadAllBytes($localModule))) -eq $expected){
        $tokens=$null;$errors=$null
        [void][System.Management.Automation.Language.Parser]::ParseFile($localModule,[ref]$tokens,[ref]$errors)
        if(@($errors).Count){throw 'Local graphics module has invalid PowerShell syntax.'}
        Copy-Item -LiteralPath $localModule -Destination $cache -Force -ErrorAction Stop
        $loaded=$true
    }
    if(-not $loaded -and (Test-Path -LiteralPath $cache -PathType Leaf) -and (Get-GitBlobSha -Bytes ([IO.File]::ReadAllBytes($cache))) -eq $expected){$loaded=$true}
    if(-not $loaded){
        $source=Add-CafeCacheBust -Uri 'https://raw.githubusercontent.com/fabjoncela/Cs-script/main/graphics/ApplyGraphics.ps1'
        $temp=Join-Path $env:TEMP ('CafeLauncher-graphics-module-'+[guid]::NewGuid().ToString('N')+'.ps1')
        try{
            [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $source -OutFile $temp -UseBasicParsing -TimeoutSec 12 -ErrorAction Stop
            $bytes=[IO.File]::ReadAllBytes($temp)
            if((Get-GitBlobSha -Bytes $bytes) -ne $expected){throw 'Downloaded graphics helper failed its pinned Git blob SHA.'}
            $tokens=$null;$errors=$null
            [void][System.Management.Automation.Language.Parser]::ParseFile($temp,[ref]$tokens,[ref]$errors)
            if(@($errors).Count){throw 'Downloaded graphics module has invalid PowerShell syntax.'}
            Copy-Item -LiteralPath $temp -Destination $cache -Force -ErrorAction Stop
        }finally{Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}
    }
    if((Get-GitBlobSha -Bytes ([IO.File]::ReadAllBytes($cache))) -ne $expected){throw 'Cached graphics helper failed its pinned Git blob SHA.'}
    $tokens=$null;$errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile($cache,[ref]$tokens,[ref]$errors)
    if(@($errors).Count){throw 'Cached graphics module has invalid PowerShell syntax.'}
    return $cache
}

function Invoke-CafeGraphicsPresetCore {
    param([Parameter(Mandatory=$true)][string]$ModeName,[Parameter(Mandatory=$true)]$Preset,[switch]$WebAction,[string]$ModulePath='')
    if(-not $ModulePath){$ModulePath=Get-CafeVerifiedGraphicsModulePath}
    . $ModulePath
    if($WebAction){return (Apply-CS2ModeGraphics -ModeName $ModeName -Preset $Preset -WebAction)}
    return (Apply-CS2ModeGraphics -ModeName $ModeName -Preset $Preset)
}

function Invoke-CafeWebApplyGraphics {
    param([Parameter(Mandatory=$true)][string]$ProfileName)
    $mayHaveChanged=$false
    try{
        Start-CafeWebProgressStage -Name 'Check graphics profile state and refresh snapshot' -Detail 'Checking pending edits and reading the selected graphics preset from the backend.'
        $pinnedRevision=0
        $revisionText=if($script:CafeHomePlayV2){$env:CAFE_HOME_PLAY_V2_REVISION}else{$env:CAFE_WEB_PROFILE_REVISION}
        if(-not [int]::TryParse([string]$revisionText,[ref]$pinnedRevision) -or $pinnedRevision -lt 1){throw 'The runner did not provide a valid backend-pinned profile revision.'}
        $snapshot=Reset-CafeWebPendingEditsAfterRunnerUpdate -ProfileName $ProfileName -PinnedRevision $pinnedRevision
        $pending=Get-CafeWebPendingReason -ProfileName $ProfileName
        if($pending){Complete-CafeWebProgressStage -Name 'Check graphics profile state and refresh snapshot' -Status 'SKIPPED' -Detail $pending;return (New-CafeWebProfileActionEnvelope -State 'SKIPPED' -Summary $pending -Steps @([ordered]@{name='Profile state';status='SKIPPED';detail=$pending}))}
        if(-not $snapshot){$snapshot=Get-CafeWebActionSnapshot -ProfileName $ProfileName -Revision $pinnedRevision}
        Complete-CafeWebProgressStage -Name 'Check graphics profile state and refresh snapshot' -Status 'SUCCESS' -Detail 'The selected graphics preset was read from a verified snapshot.'
        Start-CafeWebProgressStage -Name 'Load and verify graphics helper' -Detail 'Checking the cached helper or downloading the pinned helper if needed.'
        $cache=Get-CafeVerifiedGraphicsModulePath
        Complete-CafeWebProgressStage -Name 'Load and verify graphics helper' -Status 'SUCCESS' -Detail 'The graphics helper passed its pinned hash check and loaded.'
        Start-CafeWebProgressStage -Name 'Apply CS2 video and NVIDIA graphics settings' -Detail 'Applying and verifying the selected graphics preset on this PC.'
        if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate}
        $mayHaveChanged=$true
        $graphics=Invoke-CafeGraphicsPresetCore -ModeName $ProfileName -Preset $snapshot.Graphics -WebAction -ModulePath $cache
        if(-not $graphics -or -not $graphics.state){throw 'Graphics helper did not return a structured result.'}
        $graphicsState=[string]$graphics.state
        $progressState=if($graphicsState -eq 'COMPLETED'){'SUCCESS'}elseif($graphicsState -eq 'PARTIAL'){'PARTIAL'}elseif($graphicsState -eq 'SKIPPED'){'SKIPPED'}else{'FAILED'}
        Complete-CafeWebProgressStage -Name 'Apply CS2 video and NVIDIA graphics settings' -Status $progressState -Detail ([string]$graphics.summary)
        return (New-CafeWebProfileActionEnvelope -State ([string]$graphics.state) -Summary ([string]$graphics.summary) -Steps @($graphics.steps) -ExecutionOutcomeKnown ([bool]$graphics.data.executionOutcomeKnown))
    }catch{
        $activeProgressStage=Get-Variable -Name CafeWebCurrentProgressStage -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if($activeProgressStage){Complete-CafeWebProgressStage -Name ([string]$activeProgressStage) -Status $(if($mayHaveChanged){'PARTIAL'}else{'FAILED'}) -Detail 'This stage stopped before a complete result was confirmed.'}
        $step=[ordered]@{name='Apply game graphics';status=$(if($mayHaveChanged){'PARTIAL'}else{'FAILED'});detail='The graphics action stopped before a complete result was confirmed.'}
        return (New-CafeWebProfileActionEnvelope -State $(if($mayHaveChanged){'INTERRUPTED'}else{'FAILED'}) -Summary ('CafeLauncher could not confirm the graphics result. '+$_.Exception.Message) -Steps @($step) -ExecutionOutcomeKnown:(-not $mayHaveChanged))
    }
}

function Test-CafeWebPinnedActionTarget {
    param([long]$SteamUserId,[string]$SteamPath,[string]$CfgDirectory)
    $activeUser=Get-CafeWebActiveSteamUserId
    if($activeUser -ne $SteamUserId){return $false}
    if([string]::IsNullOrWhiteSpace($SteamPath) -or -not (Test-Path -LiteralPath $SteamPath -PathType Leaf)){return $false}
    if([string]::IsNullOrWhiteSpace($CfgDirectory) -or $CfgDirectory -notmatch '(?i)\\game\\csgo\\cfg$' -or
       -not (Test-Path -LiteralPath $CfgDirectory -PathType Container)){return $false}
    return $true
}

function Get-CafeWebActiveSteamUserId {
    $activeUser=0L
    try{
        $activeProcess=Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam\ActiveProcess' -ErrorAction Stop
        if($null -ne $activeProcess.ActiveUser -and [long]::TryParse([string]$activeProcess.ActiveUser,[ref]$activeUser)){
            if($activeUser -lt 0){$activeUser=$activeUser -band 4294967295L}
        }
    }catch{}
    return $activeUser
}

function Get-CafeFaceitAcLoginStatus {
    try{
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        Add-Type -AssemblyName System.Runtime.WindowsRuntime -ErrorAction Stop
        Add-Type -AssemblyName UIAutomationClient -ErrorAction Stop
        if(-not ('CafeLauncherFaceitWindowCapture' -as [type])){
            $drawingAssembly=[System.Drawing.Bitmap].Assembly.Location
            Add-Type -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
public static class CafeLauncherFaceitWindowCapture {
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
    public static int ForegroundProcessId() {
        uint processId; GetWindowThreadProcessId(GetForegroundWindow(),out processId); return (int)processId;
    }
    public static byte[] CaptureScreenPng(int x,int y,int width,int height) {
        if(width<160 || height<100 || width>2000 || height>1200) throw new InvalidOperationException("FACEIT Anti-Cheat window is minimized or outside the screen.");
        using(Bitmap bitmap=new Bitmap(width,height)) using(Graphics graphics=Graphics.FromImage(bitmap)) {
            graphics.CopyFromScreen(x,y,0,0,new Size(width,height),CopyPixelOperation.SourceCopy);
            using(MemoryStream stream=new MemoryStream()) { bitmap.Save(stream,ImageFormat.Png); return stream.ToArray(); }
        }
    }
}
'@ -ReferencedAssemblies $drawingAssembly -ErrorAction Stop
        }
        function Wait-CafeWinRtOperation($Operation,[Type]$ResultType){
            $method=[System.WindowsRuntimeSystemExtensions].GetMethods()|Where-Object{$_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1}|Select-Object -First 1
            if(-not $method){throw 'Windows OCR async support is unavailable.'}
            $task=$method.MakeGenericMethod($ResultType).Invoke($null,@($Operation))
            return $task.GetAwaiter().GetResult()
        }
        $faceitProcess=Get-Process -Name 'faceitclient' -ErrorAction SilentlyContinue|Select-Object -First 1
        if(-not $faceitProcess){return [pscustomobject]@{State='UNKNOWN';Reason='NO_WINDOW';Detail='Open the FACEIT Anti-Cheat window so CafeLauncher can read its login state.'}}
        $condition=New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty,'FACEIT Anti-cheat')
        $windowElements=[System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children,$condition)
        $faceitElement=@($windowElements|Where-Object{$_.Current.ProcessId -eq $faceitProcess.Id}|Select-Object -First 1)
        if(-not $faceitElement.Count){return [pscustomobject]@{State='UNKNOWN';Reason='NO_WINDOW';Detail='Open the FACEIT Anti-Cheat window so CafeLauncher can read its login state.'}}
        $childElements=$faceitElement[0].FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
        $uiNames=@($childElements|ForEach-Object{[string]$_.Current.Name}|Where-Object{$_})
        $normalizedUi=[regex]::Replace((($faceitElement[0].Current.Name+' '+($uiNames -join ' ')).ToUpperInvariant()),'[^A-Z0-9]+',' ').Trim()
        if($normalizedUi -match '\bLOGIN WITH FACEIT\b'){
            return [pscustomobject]@{State='LOGGED_OUT';Reason='LOGIN_BUTTON';Detail='FACEIT Anti-Cheat is signed out. Sign in there; CafeLauncher is waiting for the account and Connected status.'}
        }
        if($normalizedUi -match '\bLOGOUT\b' -and $normalizedUi -match '\bCONNECTED\b' -and $normalizedUi -match '\bWAITING FOR GAME TO LAUNCH\b'){
            return [pscustomobject]@{State='LOGGED_IN';Reason='ACCOUNT_AND_CONNECTED';Detail='FACEIT Anti-Cheat shows a signed-in account and Connected status.'}
        }
        if([CafeLauncherFaceitWindowCapture]::ForegroundProcessId() -ne $faceitProcess.Id){
            return [pscustomobject]@{State='UNKNOWN';Reason='NEED_FOREGROUND';Detail='Bring the FACEIT Anti-Cheat window to the front so CafeLauncher can verify Connected.'}
        }
        $faceitBounds=$faceitElement[0].Current.BoundingRectangle
        $screenX=[int][Math]::Floor($faceitBounds.Left);$screenY=[int][Math]::Floor($faceitBounds.Top)
        $screenWidth=[int][Math]::Ceiling($faceitBounds.Width);$screenHeight=[int][Math]::Ceiling($faceitBounds.Height)
        $pngBytes=[CafeLauncherFaceitWindowCapture]::CaptureScreenPng($screenX,$screenY,$screenWidth,$screenHeight)
        $streamType=[Windows.Storage.Streams.InMemoryRandomAccessStream,Windows.Storage,ContentType=WindowsRuntime]
        $writerType=[Windows.Storage.Streams.DataWriter,Windows.Storage,ContentType=WindowsRuntime]
        $stream=$null;$writer=$null;$bitmap=$null
        try{
            $stream=$streamType::new()
            $writer=$writerType::new($stream)
            $writer.WriteBytes($pngBytes)
            $null=Wait-CafeWinRtOperation ($writer.StoreAsync()) ([uint32])
            $null=Wait-CafeWinRtOperation ($writer.FlushAsync()) ([bool])
            $writer.DetachStream()|Out-Null
            $stream.Seek(0)
            $decoderType=[Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
            $decoder=Wait-CafeWinRtOperation ($decoderType::CreateAsync($stream)) $decoderType
            $bitmapType=[Windows.Graphics.Imaging.SoftwareBitmap,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
            $bitmap=Wait-CafeWinRtOperation ($decoder.GetSoftwareBitmapAsync()) $bitmapType
            $engineType=[Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]
            $engine=$engineType::TryCreateFromUserProfileLanguages()
            if(-not $engine){return [pscustomobject]@{State='UNKNOWN';Reason='OCR_UNAVAILABLE';Detail='Windows OCR is unavailable for the installed language settings.'}}
            $resultType=[Windows.Media.Ocr.OcrResult,Windows.Foundation,ContentType=WindowsRuntime]
            $ocr=Wait-CafeWinRtOperation ($engine.RecognizeAsync($bitmap)) $resultType
            $normalized=[regex]::Replace(([string]$ocr.Text).ToUpperInvariant(),'[^A-Z0-9]+',' ').Trim()
            if($normalized -match '\bLOGIN WITH FACEIT\b'){
                return [pscustomobject]@{State='LOGGED_OUT';Reason='LOGIN_BUTTON';Detail='FACEIT Anti-Cheat is signed out. Sign in there; CafeLauncher is waiting for the account and Connected status.'}
            }
            if($normalized -match '\bLOGOUT\b' -and $normalized -match '\bCONNECTED\b' -and $normalized -match '\bWAITING FOR GAME TO LAUNCH\b'){
                return [pscustomobject]@{State='LOGGED_IN';Reason='ACCOUNT_AND_CONNECTED';Detail='FACEIT Anti-Cheat shows a signed-in account and Connected status.'}
            }
            $reason='STATUS_UNRECOGNIZED; login='+[bool]($normalized -match '\bLOGIN WITH FACEIT\b')+' logout='+[bool]($normalized -match '\bLOGOUT\b')+' connected='+[bool]($normalized -match '\bCONNECTED\b')+' waiting='+[bool]($normalized -match '\bWAITING FOR GAME TO LAUNCH\b')
            return [pscustomobject]@{State='UNKNOWN';Reason=$reason;Detail='CafeLauncher could not verify the FACEIT account and Connected status. Keep the FACEIT Anti-Cheat window open in English.'}
        }finally{
            if($bitmap){try{$bitmap.Dispose()}catch{}}
            if($writer){try{$writer.Dispose()}catch{}}
            if($stream){try{$stream.Dispose()}catch{}}
        }
    }catch{
        $reason=[regex]::Replace([string]$_.Exception.Message,'[\r\n\t]+',' ')
        if($reason.Length -gt 240){$reason=$reason.Substring(0,240)}
        return [pscustomobject]@{State='UNKNOWN';Reason=('READ_ERROR_'+$reason);Detail='CafeLauncher could not read the FACEIT Anti-Cheat window. Keep it open and visible, then retry.'}
    }
}

function Open-CafeFaceitAcClient {
    $faceitPath=Find-App -Paths @(
        "$env:ProgramFiles\FACEIT AC\faceitclient.exe",
        "${env:ProgramFiles(x86)}\FACEIT AC\faceitclient.exe"
    )
    if(-not $faceitPath){return $false}
    Launch-App -Name 'FACEIT Anti-Cheat' -Paths @($faceitPath)
    return $true
}

function Wait-CafeFaceitAcLogin {
    param([int]$TimeoutSeconds=600)
    Start-CafeWebProgressStage -Name 'Wait for FACEIT Anti-Cheat login' -Detail 'Waiting for the FACEIT AC window to show a signed-in account and Connected status. Sign in manually if needed.'
    $deadline=[DateTime]::UtcNow.AddSeconds([Math]::Max(1,$TimeoutSeconds))
    $lastState=''
    $lastDetail=''
    $faceitActivationAttempted=$false
    while([DateTime]::UtcNow -lt $deadline){
        $status=Get-CafeFaceitAcLoginStatus
        if($status.State -ceq 'LOGGED_IN'){
            Complete-CafeWebProgressStage -Name 'Wait for FACEIT Anti-Cheat login' -Status 'SUCCESS' -Detail 'The FACEIT Anti-Cheat window shows a signed-in account and Connected status.'
            return $true
        }
        if(-not $faceitActivationAttempted -and
           ($status.State -ceq 'LOGGED_OUT' -or ($status.State -ceq 'UNKNOWN' -and $status.Reason -in @('NO_WINDOW','NEED_FOREGROUND')))){
            $faceitActivationAttempted=$true
            $null=Open-CafeFaceitAcClient
        }
        if($status.State -cne $lastState -or $status.Detail -cne $lastDetail){
            Write-CafeWebProgress -Name 'Wait for FACEIT Anti-Cheat login' -Status 'RUNNING' -Detail ([string]$status.Detail)
            $lastState=[string]$status.State
            $lastDetail=[string]$status.Detail
        }
        Start-Sleep -Seconds 2
    }
    Complete-CafeWebProgressStage -Name 'Wait for FACEIT Anti-Cheat login' -Status 'SKIPPED' -Detail 'No profile settings or game files were changed because FACEIT did not show a confirmed signed-in and Connected state within 10 minutes.'
    return $false
}

$script:CafeWebProgressSequence=0
$script:CafeWebProgressTimers=@{}
function Write-CafeWebProgress {
    param([Parameter(Mandatory=$true)][string]$Name,[ValidateSet('RUNNING','SUCCESS','PARTIAL','SKIPPED','FAILED','PENDING')][string]$Status,[string]$Detail='')
    if([string]::IsNullOrWhiteSpace($env:CAFE_WEB_PROGRESS_DIR)){return}
    try{
        $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
        $progressDir=[IO.Path]::GetFullPath([string]$env:CAFE_WEB_PROGRESS_DIR)
        if(-not $progressDir.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase)){return}
        if(-not (Test-Path -LiteralPath $progressDir -PathType Container)){[void](New-Item -Path $progressDir -ItemType Directory -Force)}
        if($Detail.Length -gt 900){$Detail=$Detail.Substring(0,900)}
        $script:CafeWebProgressSequence++
        $record=[ordered]@{name=$Name;status=$Status;detail=$Detail}
        $json=ConvertTo-Json -InputObject $record -Depth 3 -Compress
        $path=Join-Path $progressDir ('progress-'+$script:CafeWebProgressSequence.ToString('D4')+'.json')
        $temp=$path+'.tmp'
        [IO.File]::WriteAllText($temp,$json,(New-Object System.Text.UTF8Encoding($false)))
        [IO.File]::Move($temp,$path)
    }catch{
        Write-Log 'A web-action progress update could not be recorded; the action will continue.' 'WARN'
    }
}
function Start-CafeWebProgressStage {
    param([Parameter(Mandatory=$true)][string]$Name,[string]$Detail='Started on this PC.')
    $script:CafeWebProgressTimers[$Name]=[System.Diagnostics.Stopwatch]::StartNew()
    $script:CafeWebCurrentProgressStage=$Name
    Write-CafeWebProgress -Name $Name -Status 'RUNNING' -Detail $Detail
}
function Complete-CafeWebProgressStage {
    param([Parameter(Mandatory=$true)][string]$Name,[ValidateSet('SUCCESS','PARTIAL','SKIPPED','FAILED','PENDING')][string]$Status,[string]$Detail='')
    $elapsed=0.0
    if($script:CafeWebProgressTimers.ContainsKey($Name)){
        $timer=$script:CafeWebProgressTimers[$Name]
        $timer.Stop()
        $elapsed=$timer.Elapsed.TotalSeconds
        $script:CafeWebProgressTimers.Remove($Name)
    }
    if($script:CafeWebCurrentProgressStage -ceq $Name){$script:CafeWebCurrentProgressStage=$null}
    $elapsedText=$elapsed.ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)
    $prefix=if($Detail){$Detail.TrimEnd()+' '}else{''}
    $timedDetail=$prefix+'Elapsed: '+$elapsedText+' seconds.'
    Write-CafeWebProgress -Name $Name -Status $Status -Detail $timedDetail
}

function Invoke-CafeWebPlayExec {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[ValidateRange(1,110)][int]$Cs2StartTimeoutSeconds=60)
    $steps=New-Object 'System.Collections.Generic.List[object]'
    $cfgName=''
    $cs2Running=$false
    $steamLaunchRequested=$false
    $gameCfgWriteStarted=$false
    $steamLaunchAttempted=$false
    try{
        if(-not $script:GamingProfiles.Contains($ProfileName)){throw 'Unknown CafeLauncher profile.'}
        $profile=$script:GamingProfiles[$ProfileName]
        $cfgName=[string]$profile.ConfigFile
        if($cfgName -notmatch '^[A-Za-z0-9_-]+\.cfg$'){throw 'The selected profile CFG name is invalid.'}

        Start-CafeWebProgressStage -Name 'Check pending profile changes and Steam/CS2 session' -Detail 'Checking local profile edits, Steam login, and a unique CS2 config target.'
        $pinnedRevision=0
        $revisionText=if($script:CafeHomePlayV2){$env:CAFE_HOME_PLAY_V2_REVISION}else{$env:CAFE_WEB_PROFILE_REVISION}
        if(-not [int]::TryParse([string]$revisionText,[ref]$pinnedRevision) -or $pinnedRevision -lt 1){throw 'The runner did not provide a valid backend-pinned profile revision.'}
        $updatedSnapshot=Reset-CafeWebPendingEditsAfterRunnerUpdate -ProfileName $ProfileName -PinnedRevision $pinnedRevision
        $queuePath=Get-CafeBackendQueuePath -ProfileName $ProfileName
        if($script:PendingSync[$ProfileName] -or $script:PendingTarget[$ProfileName] -eq 'GitHubLegacy' -or
           (Test-Path -LiteralPath $queuePath -PathType Leaf) -or
           $script:PendingCfgSensitivity.ContainsKey($ProfileName) -or
           $script:PendingProfileCfgRestore.ContainsKey($ProfileName) -or
           ($script:CapturedCS2Convars.ContainsKey($ProfileName) -and $script:CapturedCS2Convars[$ProfileName]) -or
           ($script:CapturedCS2Binds.ContainsKey($ProfileName) -and $script:CapturedCS2Binds[$ProfileName])){
            Complete-CafeWebProgressStage -Name 'Check pending profile changes and Steam/CS2 session' -Status 'SKIPPED' -Detail 'Pending profile changes need review before Play + Exec.'
            [void]$steps.Add([ordered]@{name='Profile state';status='SKIPPED';detail='This profile has local changes awaiting review or sync. Open the Windows dashboard to resolve them before Play + Exec.'})
            return (New-CafeWebPlayExecEnvelope -State 'SKIPPED' -Summary 'No files were changed and Steam was not started because this profile has pending local changes.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $false -SteamLaunchRequested $false)
        }

        $inventory=Get-PCDiagnostics -AsObject
        $steamPath=[string]$inventory.Steam.Executable
        $initialCs2ConfigPath=[string]$inventory.CS2.ConfigPath
        $activeSteamUser=Get-CafeWebActiveSteamUserId
        if(-not $inventory.Steam.ActiveSessionPresent -or -not $steamPath -or $activeSteamUser -le 0){
            Complete-CafeWebProgressStage -Name 'Check pending profile changes and Steam/CS2 session' -Status 'SKIPPED' -Detail 'No active Steam session was found.'
            [void]$steps.Add([ordered]@{name='Active Steam session';status='SKIPPED';detail='Sign in to Steam in this Windows session, then retry. No files were changed.'})
            return (New-CafeWebPlayExecEnvelope -State 'SKIPPED' -Summary 'An active Steam session was not detected. No files were changed and Steam was not started.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $false -SteamLaunchRequested $false)
        }
        [void]$steps.Add([ordered]@{name='Active Steam session';status='SUCCESS';detail='Steam is active for this Windows user.'})
        if($inventory.CS2.Status -cne 'DETECTED' -or -not $initialCs2ConfigPath){
            Complete-CafeWebProgressStage -Name 'Check pending profile changes and Steam/CS2 session' -Status 'SKIPPED' -Detail 'A unique validated CS2 config target was not found.'
            [void]$steps.Add([ordered]@{name='CS2 config path';status='SKIPPED';detail='No unique validated CS2 config path was found. No files were changed.'})
            return (New-CafeWebPlayExecEnvelope -State 'SKIPPED' -Summary 'No unique CS2 install was found. No files were changed and Steam was not started.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $false -SteamLaunchRequested $false)
        }
        [void]$steps.Add([ordered]@{name='CS2 config path';status='SUCCESS';detail='A unique validated CS2 config path was detected.'})
        $cs2Running=[bool](Get-Process -Name 'cs2' -ErrorAction SilentlyContinue)
        Complete-CafeWebProgressStage -Name 'Check pending profile changes and Steam/CS2 session' -Status 'SUCCESS' -Detail 'Steam and the CS2 config target are ready.'

        Start-CafeWebProgressStage -Name 'Fetch and verify profile, graphics, and CFG bundle' -Detail 'Reading the latest backend revision and its matching profile, graphics preset, and CFG.'
        if($updatedSnapshot){
            $snapshot=$updatedSnapshot
            $revision=[int]$snapshot.Revision
        }else{
            $revision=$pinnedRevision
            $snapshot=Get-CafeBackendProfileHistoryRevision -ProfileName $ProfileName -Revision $revision
        }
        if($script:BackendRevisions.ContainsKey($ProfileName) -and [int]$snapshot.Revision -lt [int]$script:BackendRevisions[$ProfileName]){
            Complete-CafeWebProgressStage -Name 'Fetch and verify profile, graphics, and CFG bundle' -Status 'SKIPPED' -Detail 'The backend revision needs review in the Windows dashboard.'
            [void]$steps.Add([ordered]@{name='Profile snapshot';status='SKIPPED';detail='The backend revision is older than this PC has verified. Open the Windows dashboard to review the restore before retrying.'})
            return (New-CafeWebPlayExecEnvelope -State 'SKIPPED' -Summary 'The backend profile revision requires review in the Windows dashboard. No files were changed and Steam was not started.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $cs2Running -SteamLaunchRequested $false)
        }
        if([string]$snapshot.Source -cne 'Backend'){
            Complete-CafeWebProgressStage -Name 'Fetch and verify profile, graphics, and CFG bundle' -Status 'SKIPPED' -Detail 'A current primary-backend snapshot was not verified.'
            [void]$steps.Add([ordered]@{name='Profile snapshot';status='SKIPPED';detail='A current primary-backend snapshot could not be verified. The public mirror and local fallback are not used for this web action.'})
            return (New-CafeWebPlayExecEnvelope -State 'SKIPPED' -Summary 'The current profile, graphics, and CFG bundle could not be verified from the primary backend. No files were changed and Steam was not started.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $cs2Running -SteamLaunchRequested $false)
        }
        $remote=ConvertFrom-Json -InputObject ($snapshot.Profile|ConvertTo-Json -Depth 8 -Compress) -ErrorAction Stop
        $remote.CfgDownloadUrl=$script:BackendBaseUrl+'/v1/cfg/'+$cfgName
        [void](Import-ProfileValues -ProfileName $ProfileName -SavedProfile $remote -SourceLabel 'Backend')
        $script:GraphicsPresets[$ProfileName]=$snapshot.Graphics
        $script:GamingProfiles[$ProfileName].ScalingMode=[int]$snapshot.Graphics.ScalingMode
        $script:BackendRevisions[$ProfileName]=[int]$snapshot.Revision
        $script:BackendSnapshots[$ProfileName]=$snapshot
        $script:ProfileRefreshStatus[$ProfileName]='Backend'
        Set-CafeCloudReadSourceDisplay -Source 'Backend'
        try{Save-ProfileSettings}catch{Write-Log ('Could not cache the verified web-action profile snapshot: '+$_.Exception.Message) 'WARN'}
        [void]$steps.Add([ordered]@{name='Profile snapshot';status='SUCCESS';detail=('Profile, graphics, and CFG verified together at backend revision '+$snapshot.Revision+'.')})
        Complete-CafeWebProgressStage -Name 'Fetch and verify profile, graphics, and CFG bundle' -Status 'SUCCESS' -Detail 'The full bundle was verified at one backend revision.'

        Start-CafeWebProgressStage -Name 'Recheck Steam session and CS2 config target' -Detail 'Confirming that the selected Steam account and config folder have not changed.'
        $cfgDirectory=$initialCs2ConfigPath
        if(-not (Test-CafeWebPinnedActionTarget -SteamUserId $activeSteamUser -SteamPath $steamPath -CfgDirectory $cfgDirectory)){
            Complete-CafeWebProgressStage -Name 'Recheck Steam session and CS2 config target' -Status 'SKIPPED' -Detail 'The Steam session or CS2 config target changed; no game CFG files were changed.'
            [void]$steps.Add([ordered]@{name='PC session recheck';status='SKIPPED';detail='Steam or the CS2 config target changed during setup. No game CFG files were changed.'})
            return (New-CafeWebPlayExecEnvelope -State 'SKIPPED' -Summary 'The Steam session or CS2 install changed while CafeLauncher prepared the action. No game CFG files were changed and Steam was not started.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $cs2Running -SteamLaunchRequested $false)
        }
        [void]$steps.Add([ordered]@{name='PC session recheck';status='SUCCESS';detail='The active Steam session and CS2 config target still match the initial detection.'})
        Complete-CafeWebProgressStage -Name 'Recheck Steam session and CS2 config target' -Status 'SUCCESS' -Detail 'The Steam session and config target still match.'
        Start-CafeWebProgressStage -Name 'Install reset baseline CFG' -Detail 'Writing and verifying the known baseline CFG before the profile CFG.'
        if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate}
        $gameCfgWriteStarted=$true
        if(-not (Install-CafePlayExecCfg -Kind Baseline -CfgDirectory $cfgDirectory -WebAction)){
            Complete-CafeWebProgressStage -Name 'Install reset baseline CFG' -Status 'FAILED' -Detail 'The baseline install was not verified; Steam will not be started.'
            [void]$steps.Add([ordered]@{name='Reset baseline CFG';status='FAILED';detail='The reset baseline could not be installed and verified. Steam was not started.'})
            return (New-CafeWebPlayExecEnvelope -State 'INTERRUPTED' -Summary 'The reset baseline install did not return a verified result. Check this PC before retrying; Steam was not launched by a confirmed result.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $cs2Running -SteamLaunchRequested $false -ExecutionOutcomeKnown $false)
        }
        [void]$steps.Add([ordered]@{name='Reset baseline CFG';status='SUCCESS';detail='The baseline CFG was installed and verified.'})
        Complete-CafeWebProgressStage -Name 'Install reset baseline CFG' -Status 'SUCCESS' -Detail 'The baseline CFG was installed and verified.'

        $downloadUrl=[string]$profile.CfgDownloadUrl
        if($ProfileName -eq 'FabMode' -and [string]::IsNullOrWhiteSpace($downloadUrl)){$downloadUrl=$script:FabCfgCloudUrl}
        Start-CafeWebProgressStage -Name 'Install selected profile CFG' -Detail 'Writing the selected profile CFG from the verified backend bundle and checking the result.'
        if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate -ChangesMayExist}
        $installed=Install-CafePlayExecCfg -Kind Profile -CfgName $cfgName -DownloadUrl $downloadUrl -CloudSnapshot $snapshot -CfgDirectory $cfgDirectory -WebAction
        if($installed -ne $true){
            Complete-CafeWebProgressStage -Name 'Install selected profile CFG' -Status 'FAILED' -Detail 'The selected CFG install was not verified; Steam will not be started.'
            [void]$steps.Add([ordered]@{name='Profile CFG';status='FAILED';detail=($cfgName+' could not be installed and verified. Steam was not started.')})
            return (New-CafeWebPlayExecEnvelope -State 'INTERRUPTED' -Summary ('The profile CFG '+$cfgName+' install did not return a verified result. Check this PC before retrying; Steam was not launched by a confirmed result.') -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $cs2Running -SteamLaunchRequested $false -ExecutionOutcomeKnown $false)
        }
        [void]$steps.Add([ordered]@{name='Profile CFG';status='SUCCESS';detail=($cfgName+' was installed from the same verified backend snapshot.')})
        Complete-CafeWebProgressStage -Name 'Install selected profile CFG' -Status 'SUCCESS' -Detail 'The selected profile CFG was installed and verified.'

        $cs2Running=$cs2Running -or [bool](Get-Process -Name 'cs2' -ErrorAction SilentlyContinue)
        if($cs2Running){
            Write-CafeWebProgress -Name 'Steam launch' -Status 'SKIPPED' -Detail 'CS2 is already running; the two exec commands are available in the result.'
            [void]$steps.Add([ordered]@{name='Steam launch';status='SKIPPED';detail='CS2 is already running. Run the two commands shown below in the CS2 developer console, or close CS2 and retry.'})
            $commands=@('exec cafelauncher_profile_baseline.cfg',('exec '+$cfgName))
            return (New-CafeWebPlayExecEnvelope -State 'PARTIAL' -Summary 'Both CFG files were installed, but CS2 was already running and could not execute them at startup.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $true -SteamLaunchRequested $false -ConsoleCommands $commands)
        }

        Start-CafeWebProgressStage -Name 'Start CS2 through Steam' -Detail 'Rechecking the active Steam session, then asking Steam to start CS2.'
        $activeUserAfter=Get-CafeWebActiveSteamUserId
        $steamPathAfter=Get-SteamExecutable
        if($activeUserAfter -ne $activeSteamUser -or -not $steamPathAfter -or
           -not [string]::Equals($steamPathAfter,$steamPath,[StringComparison]::OrdinalIgnoreCase)){
            Complete-CafeWebProgressStage -Name 'Start CS2 through Steam' -Status 'SKIPPED' -Detail 'The active Steam session changed; Steam was not started.'
            [void]$steps.Add([ordered]@{name='Steam launch';status='SKIPPED';detail='The active Steam session changed during setup. CFG files were installed but Steam was not started; check this PC before retrying.'})
            return (New-CafeWebPlayExecEnvelope -State 'PARTIAL' -Summary 'CFG files were installed, but the active Steam session changed before launch. Steam was not started.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $false -SteamLaunchRequested $false)
        }

        if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate -ChangesMayExist}
        $steamLaunchAttempted=$true
        $launchArgs=@(Start-CafePlayExecInSteam -SteamPath $steamPath -CfgName $cfgName)
        $steamLaunchRequested=$true
        Write-CafeWebProgress -Name 'Steam launch' -Status 'RUNNING' -Detail 'Steam accepted the request; waiting for the CS2 process to start.'
        $cs2Process=Wait-CafeWebCS2Start -TimeoutSeconds $Cs2StartTimeoutSeconds
        if(-not $cs2Process){
            Complete-CafeWebProgressStage -Name 'Start CS2 through Steam' -Status 'PARTIAL' -Detail ('Steam accepted the request, but CS2 did not appear within '+$Cs2StartTimeoutSeconds+' seconds.')
            [void]$steps.Add([ordered]@{name='Steam launch';status='PARTIAL';detail=('Steam accepted the launch request, but CafeLauncher did not detect CS2 within '+$Cs2StartTimeoutSeconds+' seconds. The CFG files were installed; check Steam and CS2 before retrying.')})
            return (New-CafeWebPlayExecEnvelope -State 'INTERRUPTED' -Summary 'The CFG files were installed, but CS2 startup could not be confirmed. Check this PC before retrying.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $false -SteamLaunchRequested $steamLaunchRequested -ExecutionOutcomeKnown $false)
        }
        Complete-CafeWebProgressStage -Name 'Start CS2 through Steam' -Status 'SUCCESS' -Detail 'CS2 started after Steam accepted the request. The profile CFG was supplied at startup; individual in-game values are not read back.'
        [void]$steps.Add([ordered]@{name='Steam launch';status='SUCCESS';detail='CS2 started after Steam accepted the request. CafeLauncher supplied the reset baseline and selected profile CFG at startup; this confirms launch, not each in-game setting. Persistent Steam launch options were unchanged.'})
        return (New-CafeWebPlayExecEnvelope -State 'COMPLETED' -Summary 'The verified profile CFGs were installed and CS2 started through Steam. Check the in-game values if a setting still looks wrong.' -Steps $steps.ToArray() -CfgName $cfgName -Cs2AlreadyRunning $false -SteamLaunchRequested $steamLaunchRequested)
    }catch{
        $activeProgressStage=Get-Variable -Name CafeWebCurrentProgressStage -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if($activeProgressStage){Complete-CafeWebProgressStage -Name ([string]$activeProgressStage) -Status $(if($gameCfgWriteStarted -or $steamLaunchAttempted){'PARTIAL'}else{'FAILED'}) -Detail 'This stage stopped before a complete result was confirmed.'}
        [void]$steps.Add([ordered]@{name='Play + Exec';status='FAILED';detail='The action stopped on this PC before a verified launch result was obtained.'})
        Write-Log ('Web Play + Exec stopped for '+$ProfileName+': '+$_.Exception.Message) 'ERROR'
        $unknown=($gameCfgWriteStarted -or $steamLaunchAttempted)
        $state=if($unknown){'INTERRUPTED'}else{'FAILED'}
        $summary=if($unknown){'Play + Exec stopped without a complete local result. Check the CFG files and Steam on this PC before retrying.'}else{'Play + Exec could not start. Review the local CafeLauncher log before retrying.'}
        return (New-CafeWebPlayExecEnvelope -State $state -Summary $summary -Steps $steps.ToArray() -CfgName $(if($cfgName){$cfgName}else{'fab.cfg'}) -Cs2AlreadyRunning $cs2Running -SteamLaunchRequested $steamLaunchRequested -ExecutionOutcomeKnown (-not $unknown))
    }
}

function Get-CafeDoAllSteamClientState {
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$session=$self.SessionId}finally{$self.Dispose()}
    $clients=@(Get-Process -Name 'steam' -ErrorAction SilentlyContinue)
    if(-not $clients.Count){return 'closed'}
    foreach($client in $clients){
        try{if(-not $client.HasExited -and $client.SessionId -eq $session){return 'running'}}catch{}
    }
    return 'other-session'
}

function Write-CafeHomeDoAllDetail([string]$Detail) {
    if(-not $script:CafeHomeDoAllDetailV1 -or -not $script:CafeHomeDoAllStage -or
       $Detail -ceq $script:CafeHomeDoAllLastDetail -or
       $Detail -cnotin @('opening_steam','steam_started','steam_ready','steam_already_running','steam_ready_after_launch',
                        'waiting_faceit','waiting_faceit_ac')){return}
    try{
        [IO.File]::WriteAllText($script:CafeHomeDoAllStage+'.detail',$Detail,[Text.Encoding]::ASCII)
        $script:CafeHomeDoAllLastDetail=$Detail
    }catch{}
}

function Wait-CafeDoAllSteamSession {
    param([ValidateRange(1,60)][int]$TimeoutSeconds=45)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $launchRequested=$false
    $lock=$null
    $held=$false
    try{
        if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate}
        if(Test-CafeHomeCS2Session){return @{Status='cs2';UserId=0L}}
        $state=Get-CafeDoAllSteamClientState
        if($state -ceq 'running'){
            $user=Get-CafeWebActiveSteamUserId
            if($user -gt 0){
                Write-CafeHomeDoAllDetail 'steam_already_running'
                return @{Status='ready';UserId=$user}
            }
        }
        if($state -ceq 'other-session'){return @{Status='other-session';UserId=0L}}
        if($state -ceq 'closed'){
            if($script:CafeHomePlayV2 -and -not (Test-CafeHomePlayConfiguration 'open-steam')){
                return @{Status='open-not-allowed';UserId=0L}
            }
            if(-not (Test-CafeHomeUnlockedDesktop)){return @{Status='desktop-not-ready';UserId=0L}}
            $lock=[Threading.Mutex]::new($false,'Local\CafeLauncher.DoAllSteamStart')
            try{$held=$lock.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
            if($held -and (Get-CafeDoAllSteamClientState) -ceq 'closed'){
                $steam=Get-SteamExecutable
                if(-not $steam -or [IO.Path]::GetFileName($steam) -ine 'steam.exe' -or -not (Test-Path -LiteralPath $steam -PathType Leaf)){
                    return @{Status='not-installed';UserId=0L}
                }
                if($script:CafeHomePlayV2){
                    Confirm-CafeHomePlayLocalGate
                    if(-not (Test-CafeHomePlayConfiguration 'open-steam')){return @{Status='open-not-allowed';UserId=0L}}
                }
                if(Test-CafeHomeCS2Session){return @{Status='cs2';UserId=0L}}
                if((Get-CafeDoAllSteamClientState) -ceq 'closed'){
                    Write-CafeWebProgress -Name 'Check Steam session' -Status 'RUNNING' -Detail 'Opening Steam once and waiting for its signed-in session.'
                    try{
                        Write-CafeHomeDoAllDetail 'opening_steam'
                        Start-Process -FilePath $steam -ErrorAction Stop
                        $launchRequested=$true
                        Write-CafeHomeDoAllDetail 'steam_started'
                        if($script:CafeHomePlayV2){$script:CafeHomeDoAllChangesMayExist=$true}
                    }catch{return @{Status='launch-unconfirmed';UserId=0L}}
                }
            }
        }
        Write-CafeWebProgress -Name 'Check Steam session' -Status 'RUNNING' -Detail 'Waiting for Steam to finish opening. Sign in on this PC only if Steam asks.'
        do{
            if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate}
            if(Test-CafeHomeCS2Session){return @{Status='cs2';UserId=0L}}
            $state=Get-CafeDoAllSteamClientState
            if($state -ceq 'other-session'){return @{Status='other-session';UserId=0L}}
            if($state -ceq 'running'){
                $user=Get-CafeWebActiveSteamUserId
                if($user -gt 0){
                    if($launchRequested){Write-CafeHomeDoAllDetail 'steam_ready_after_launch'}
                    else{Write-CafeHomeDoAllDetail 'steam_ready'}
                    return @{Status='ready';UserId=$user}
                }
            }
            if($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds){break}
            Start-Sleep -Milliseconds 750
        }while($true)
        if($state -ceq 'running'){return @{Status='waiting-for-sign-in';UserId=0L}}
        if($launchRequested -or -not $held){return @{Status='not-ready-in-time';UserId=0L}}
        return @{Status='closed';UserId=0L}
    }finally{
        if($held){$lock.ReleaseMutex()}
        if($lock){$lock.Dispose()}
    }
}

function Get-CafeDoAllFaceitBlockerText([string]$Reason) {
    switch -CaseSensitive ($Reason){
        'faceit_setup' {'Check the selected profile FACEIT name, Chrome, Anti-Cheat and the verified helper in Cafe Settings.'}
        'faceit_website_unverified' {'Cafe could not verify the selected account on the FACEIT website. Open FACEIT in Chrome and check the account.'}
        'faceit_wrong_account' {'FACEIT showed a different account. Switch to the account for this Cafe profile before retrying.'}
        'faceit_ac_unverified' {'Cafe could not verify the selected account in FACEIT Anti-Cheat. Open its window and check the account.'}
        'faceit_ac_not_connected' {'The selected account in FACEIT Anti-Cheat was not Connected. Check the client before retrying.'}
        'faceit_manual_timeout' {'The manual verification window ended. Finish signing in to FACEIT and Anti-Cheat on the PC, then retry.'}
        default {'Cafe stopped before confirming FACEIT readiness. Check the PC before retrying.'}
    }
}

function Get-CafeDoAllAntiCheatState($Context) {
    $worker=$null
    try{
        $arguments='/ErrorStdOut "'+$Context.Helper+'" verify_anticheat "'+$Context.Client+'" "'+$Context.Expected+'"'
        $worker=Start-Process -FilePath $Context.Runtime -ArgumentList $arguments -WindowStyle Hidden -PassThru -ErrorAction Stop
        if(-not $worker.WaitForExit(3500)){
            try{$worker.Kill()}catch{}
            return 'faceit_ac_unverified'
        }
        switch($worker.ExitCode){
            22 {return 'ready'}
            24 {return 'faceit_ac_not_connected'}
            default {return 'faceit_ac_unverified'}
        }
    }catch{return 'faceit_ac_unverified'}
    finally{if($worker){$worker.Dispose()}}
}

function Get-CafeDoAllFaceitSession($Context) {
    $ac=Get-CafeDoAllAntiCheatState $Context
    if($ac -cne 'ready'){return $ac}
    try{
        $website=Get-FaceitWebsiteSessionResult -Runtime $Context.Runtime -Helper $Context.Helper -Chrome $Context.Chrome -Excluded 'existing' -Expected $Context.Expected -WaitMs 1200 -ExistingOnly
        if($website -eq 0){return 'ready'}
        if($website -eq 21){return 'faceit_wrong_account'}
    }catch{}
    return 'faceit_website_unverified'
}

function Confirm-CafeDoAllFaceit([string]$ProfileName,[long]$SteamUserId) {
    $ctx=$null
    try{
        $expected=Get-FaceitExpectedAccount -ProfileName $ProfileName
        $chrome=Get-ChromePath
        $runtime=Get-FaceitPortableRuntimePath
        $client=Find-App -Paths @("$env:ProgramFiles\FACEIT ACaceitclient.exe","${env:ProgramFiles(x86)}\FACEIT ACaceitclient.exe")
        if($expected -cnotmatch '^[A-Za-z0-9_-]{1,32}$' -or -not $chrome -or -not $client -or -not (Test-Path -LiteralPath $runtime -PathType Leaf)){
            return @{Status='faceit_setup'}
        }
        $ctx=@{Expected=$expected;Chrome=$chrome;Client=$client;Runtime=$runtime;Helper=(Get-FaceitLoginHelperPath -ReadOnlyProbe)}
    }catch{return @{Status='faceit_setup'}}
    $reason=Get-CafeDoAllFaceitSession $ctx
    if($reason -ceq 'ready'){return @{Status='ready';Context=$ctx;Reused=$true}}
    if($reason -ceq 'faceit_wrong_account'){return @{Status=$reason}}
    if((Get-CafeWebActiveSteamUserId) -ne $SteamUserId -or (Test-CafeHomeCS2Session)){return @{Status='desktop-changed'}}
    $loginReason=''
    if($script:CafeHomePlayV2){
        Confirm-CafeHomePlayLocalGate
        $script:CafeHomeDoAllChangesMayExist=$true
    }
    $env:CAFE_LOGFC_HOST_PID=[string]$PID
    $login=Start-FaceitLogfc -ProfileName $ProfileName -WebAction -DoAllReason ([ref]$loginReason)
    if(-not $login -or -not $login.result -or -not $login.result.data -or $login.result.data.executionOutcomeKnown -ne $true){
        return @{Status='unknown'}
    }
    if($login.state -ceq 'COMPLETED'){return @{Status='ready';Context=$ctx;Reused=$false}}
    if($loginReason -ceq 'faceit_wrong_account'){return @{Status=$loginReason}}
    if($loginReason -ceq 'faceit_setup'){return @{Status=$loginReason}}
    Write-CafeHomeDoAllDetail 'waiting_faceit'
    Start-CafeWebProgressStage -Name 'Finish FACEIT sign-in' -Detail 'Complete any prompts in Chrome and open FACEIT Anti-Cheat on the PC. Cafe will recheck for 30 seconds.'
    $clock=[Diagnostics.Stopwatch]::StartNew()
    do{
        if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate}
        if((Get-CafeWebActiveSteamUserId) -ne $SteamUserId -or (Test-CafeHomeCS2Session)){return @{Status='desktop-changed'}}
        $reason=Get-CafeDoAllFaceitSession $ctx
        if($reason -ceq 'ready'){return @{Status='ready';Context=$ctx;Reused=$false}}
        if($reason -ceq 'faceit_wrong_account'){return @{Status=$reason}}
        if($reason -cin @('faceit_ac_unverified','faceit_ac_not_connected')){Write-CafeHomeDoAllDetail 'waiting_faceit_ac'}
        else{Write-CafeHomeDoAllDetail 'waiting_faceit'}
        if($clock.Elapsed.TotalSeconds -ge 30){break}
        Start-Sleep -Milliseconds 850
    }while($true)
    return @{Status=$reason}
}

function Write-CafeHomeDoAllOutcome([int]$Bits) {
    if(-not $script:CafeHomeDoAllOutcomesV1 -or -not $script:CafeHomeDoAllStage -or $Bits -lt 0 -or $Bits -gt 7){return}
    $destination=$script:CafeHomeDoAllStage+'.outcome'
    $pending=$destination+'.tmp'
    try{
        [IO.File]::WriteAllText($pending,[string]$Bits,[Text.Encoding]::ASCII)
        if([IO.File]::Exists($destination)){[IO.File]::Replace($pending,$destination,[NullString]::Value)}
        else{[IO.File]::Move($pending,$destination)}
    }catch{
    }
}

function Test-CafeWebDoAllOptionalFaceitEnabled {
    return $true
}

function Get-CafeWebDoAllCredentialPresence([string]$ProfileName) {
    try {
        $cache=Get-FaceitCredentialCacheFile -ProfileName $ProfileName
        $marker=Get-FaceitCredentialDeleteMarker -ProfileName $ProfileName
        $repoDirectory=Join-Path $script:FaceitCredentialRepoPath 'credentials'
        $repo=Join-Path $repoDirectory ($ProfileName+'.json')
        foreach($directory in @($script:FaceitCredentialCachePath,$script:FaceitCredentialRepoPath,$repoDirectory)){
            try{$parent=Get-Item -LiteralPath $directory -Force -ErrorAction Stop}
            catch [System.Management.Automation.ItemNotFoundException]{continue}
            if($parent -isnot [IO.DirectoryInfo] -or ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint)){return 'unverified'}
        }
        $saved=$false
        foreach($path in @($cache,$marker,$repo)){
            try{$item=Get-Item -LiteralPath $path -Force -ErrorAction Stop}
            catch [System.Management.Automation.ItemNotFoundException]{continue}
            if($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){return 'unverified'}
            if($path -ne $marker){$saved=$true}
        }
        if($saved){return 'present'}
        return 'missing'
    }catch{return 'unverified'}
}

function Invoke-CafeWebDoAll {
    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$PublicWebRunner)
    $steps=New-Object 'System.Collections.Generic.List[object]'
    $startedActions=0
    $confirmedSteps=0
    $hadPartial=$false
    $script:CafeDoAllBlocker=''
    Write-CafeHomeDoAllOutcome 0
    $faceitAttempted=$false
    try{
        Start-CafeWebProgressStage -Name 'Check Steam session' -Detail 'Checking for an active signed-in Steam account before changing profile settings.'
        $steamSession=Wait-CafeDoAllSteamSession
        $initialSteamUser=$steamSession.UserId
        if($steamSession.Status -cne 'ready' -or $initialSteamUser -le 0){
            $script:CafeDoAllBlocker='steam_'+[string]$steamSession.Status
            $reason=switch($steamSession.Status){
                'waiting-for-sign-in' {'Steam is open but did not expose a signed-in session. If Steam is showing a sign-in prompt, finish it on this PC.'}
                'not-installed' {'Steam was closed and Cafe could not find its executable. Open Steam manually.'}
                'open-not-allowed' {'Steam is closed. Open it yourself or enable Open Steam in the paired PC settings.'}
                'other-session' {'Steam is running in another Windows session. Open it in this session.'}
                'desktop-not-ready' {'Unlock Windows before asking Do All to open Steam.'}
                'launch-unconfirmed' {'Cafe could not confirm the Steam launch. Check Steam before retrying.'}
                'not-ready-in-time' {'Steam did not become ready in time. Check whether it is still starting, updating, or showing a prompt.'}
                'cs2' {'Close CS2 before running Do All.'}
                default {'Steam is closed. Open Steam and let it finish loading.'}
            }
            $detail=$reason+' No FACEIT or profile actions ran.'
            Complete-CafeWebProgressStage -Name 'Check Steam session' -Status 'SKIPPED' -Detail $detail
            [void]$steps.Add([ordered]@{name='Steam session';status='SKIPPED';detail=$detail})
            $certain=$steamSession.Status -cne 'launch-unconfirmed'
            $state=if($certain){'SKIPPED'}else{'INTERRUPTED'}
            return (New-CafeWebProfileActionEnvelope -State $state -Summary $detail -Steps $steps.ToArray() -ExecutionOutcomeKnown:$certain)
        }
        if(Test-CafeHomeCS2Session){
            $script:CafeDoAllBlocker='steam_cs2'
            $detail='Close CS2 before running Do All. No profile or FACEIT actions ran.'
            Complete-CafeWebProgressStage -Name 'Check Steam session' -Status 'SKIPPED' -Detail $detail
            return (New-CafeWebProfileActionEnvelope -State 'SKIPPED' -Summary $detail -Steps $steps.ToArray())
        }
        $target=Get-PCDiagnostics -AsObject
        if(-not $target.Steam.ActiveSessionPresent -or -not $target.Steam.Executable -or
            $target.CS2.Status -cne 'DETECTED' -or -not $target.CS2.ConfigPath){
            $script:CafeDoAllBlocker='steam_target-unverified'
            $detail='No signed-in Steam client and unique validated CS2 config target were found. No logFc or profile actions ran.'
            Complete-CafeWebProgressStage -Name 'Check Steam session' -Status 'SKIPPED' -Detail $detail
            [void]$steps.Add([ordered]@{name='Steam and CS2 target';status='SKIPPED';detail=$detail})
            return (New-CafeWebProfileActionEnvelope -State 'SKIPPED' -Summary $detail -Steps $steps.ToArray())
        }
        Complete-CafeWebProgressStage -Name 'Check Steam session' -Status 'SUCCESS' -Detail 'An active signed-in Steam account was found.'
        [void]$steps.Add([ordered]@{name='Steam session';status='SUCCESS';detail='An active signed-in Steam account was found.'})
        if($script:CafeHomePlayV2){
            Confirm-CafeHomePlayLocalGate
            [IO.File]::WriteAllText($script:CafeHomeDoAllStage,'1')
        }
        $credentialPresence=if($PublicWebRunner -and -not $script:CafeHomePlayV2 -and (Test-CafeWebDoAllOptionalFaceitEnabled)){Get-CafeWebDoAllCredentialPresence $ProfileName}else{'required'}
        $skipFaceit=$credentialPresence -ceq 'missing'
        if($skipFaceit){
            $faceitDetail='Skipped logFc: no FACEIT credentials are saved for this profile on this PC. FACEIT and Anti-Cheat readiness were not verified.'
            Start-CafeWebProgressStage -Name 'Verify FACEIT session' -Detail 'Checking whether the selected profile has saved FACEIT credentials.'
            Complete-CafeWebProgressStage -Name 'Verify FACEIT session' -Status 'SKIPPED' -Detail $faceitDetail
            [void]$steps.Add([ordered]@{name='FACEIT verification';status='SKIPPED';detail=$faceitDetail})
        }elseif($credentialPresence -ceq 'unverified'){
            $detail='Cafe could not check whether FACEIT credentials are saved for this profile. No profile or graphics settings were applied and CS2 was not started.'
            Start-CafeWebProgressStage -Name 'Verify FACEIT session' -Detail 'Checking whether the selected profile has saved FACEIT credentials.'
            Complete-CafeWebProgressStage -Name 'Verify FACEIT session' -Status 'FAILED' -Detail $detail
            [void]$steps.Add([ordered]@{name='FACEIT verification';status='FAILED';detail=$detail})
            return (New-CafeWebProfileActionEnvelope -State 'FAILED' -Summary $detail -Steps $steps.ToArray())
        }else{
            Start-CafeWebProgressStage -Name 'Verify FACEIT session' -Detail 'Checking for the selected account before using logFc.'
            $faceitAttempted=$true
            $faceit=Confirm-CafeDoAllFaceit -ProfileName $ProfileName -SteamUserId $initialSteamUser
            if($faceit.Status -cne 'ready'){
                $script:CafeDoAllBlocker=[string]$faceit.Status
                $known=$faceit.Status -cne 'unknown'
                $detail=if($faceit.Status -ceq 'desktop-changed'){'The Steam account changed or CS2 started during FACEIT verification.'}
                        else{Get-CafeDoAllFaceitBlockerText $faceit.Status}
                $detail+=' No profile or graphics settings were applied and CS2 was not started.'
                $progressStage=if($script:CafeWebCurrentProgressStage){$script:CafeWebCurrentProgressStage}else{'Verify FACEIT session'}
                Complete-CafeWebProgressStage -Name $progressStage -Status 'FAILED' -Detail $detail
                [void]$steps.Add([ordered]@{name='FACEIT verification';status='FAILED';detail=$detail})
                $state=if($known){'FAILED'}else{'INTERRUPTED'}
                return (New-CafeWebProfileActionEnvelope -State $state -Summary $detail -Steps $steps.ToArray() -ExecutionOutcomeKnown:$known)
            }
            $progressStage=if($script:CafeWebCurrentProgressStage){$script:CafeWebCurrentProgressStage}else{'Verify FACEIT session'}
            $faceitDetail=if($faceit.Reused){'Reused the verified FACEIT website and connected Anti-Cheat session.'}else{'Verified the selected account on the website and in connected Anti-Cheat.'}
            Complete-CafeWebProgressStage -Name $progressStage -Status 'SUCCESS' -Detail $faceitDetail
            [void]$steps.Add([ordered]@{name='FACEIT verification';status='SUCCESS';detail=$faceitDetail})
        }
        foreach($action in @(
            [pscustomobject]@{Name='Apply Profile';Call={Invoke-CafeWebApplyProfile -ProfileName $ProfileName}},
            [pscustomobject]@{Name='Game Graphics';Call={Invoke-CafeWebApplyGraphics -ProfileName $ProfileName}},
            [pscustomobject]@{Name='Play + Settings';Call={Invoke-CafeWebPlayExec -ProfileName $ProfileName}}
        )){
            if((Get-CafeWebActiveSteamUserId) -ne $initialSteamUser -or (Test-CafeHomeCS2Session)){
                $detail='The Steam account changed or CS2 started during Do All. No later steps were run.'
                [void]$steps.Add([ordered]@{name=$action.Name;status='SKIPPED';detail=$detail})
                $stopState=if($startedActions){'PARTIAL'}else{'SKIPPED'}
                return (New-CafeWebProfileActionEnvelope -State $stopState -Summary $detail -Steps $steps.ToArray())
            }
            if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate -ChangesMayExist:($startedActions -gt 0)}
            if($action.Name -ceq 'Play + Settings' -and -not $skipFaceit){
                $ac=Get-CafeDoAllAntiCheatState $faceit.Context
                if($ac -cne 'ready'){
                    $script:CafeDoAllBlocker=$ac
                    $detail=(Get-CafeDoAllFaceitBlockerText $ac)+' CS2 was not launched.'
                    [void]$steps.Add([ordered]@{name=$action.Name;status='SKIPPED';detail=$detail})
                    return (New-CafeWebProfileActionEnvelope -State 'PARTIAL' -Summary $detail -Steps $steps.ToArray())
                }
                if((Get-CafeWebActiveSteamUserId) -ne $initialSteamUser -or (Test-CafeHomeCS2Session)){
                    $detail='The Steam account changed or CS2 started during the final Anti-Cheat check. Cafe did not launch CS2.'
                    [void]$steps.Add([ordered]@{name=$action.Name;status='SKIPPED';detail=$detail})
                    return (New-CafeWebProfileActionEnvelope -State 'PARTIAL' -Summary $detail -Steps $steps.ToArray())
                }
            }
            if($script:CafeHomePlayV2){
                Confirm-CafeHomePlayLocalGate -ChangesMayExist:($startedActions -gt 0)
                [IO.File]::WriteAllText($script:CafeHomeDoAllStage,[string]($startedActions+2))
                $script:CafeHomeDoAllChangesMayExist=$true
            }
            $startedActions++
            $result=& $action.Call
            $resultState=[string]$result.state
            $known=$true
            if($result.result -and $result.result.data -and $null -ne $result.result.data.executionOutcomeKnown){$known=[bool]$result.result.data.executionOutcomeKnown}
            $stepStatus=switch($resultState){'COMPLETED'{'SUCCESS'}'PARTIAL'{'PARTIAL'}'SKIPPED'{'SKIPPED'}'FAILED'{'FAILED'}'INTERRUPTED'{'PARTIAL'}default{'FAILED'}}
            $actionDetail=[string]$result.result.summary
            if($stepStatus -eq 'PARTIAL'){
                $reviewNames=@($result.result.steps|
                    Where-Object{$_.status -in @('PARTIAL','SKIPPED','FAILED','PENDING')}|
                    ForEach-Object{[string]$_.name}|
                    Where-Object{$_}|
                    Select-Object -Unique -First 8)
                if($reviewNames.Count){$actionDetail+=' Review needed: '+($reviewNames -join ', ')+'.'}
                else{$actionDetail+=' One or more substeps need review.'}
            }
            [void]$steps.Add([ordered]@{name=$action.Name;status=$stepStatus;detail=$actionDetail})
            if($stepStatus -eq 'PARTIAL'){$hadPartial=$true}
            if($known -and $resultState -ceq 'COMPLETED' -and $script:CafeHomeDoAllOutcomesV1){
                $confirmedSteps=$confirmedSteps -bor (1 -shl ($startedActions-1))
                Write-CafeHomeDoAllOutcome $confirmedSteps
            }
            if($resultState -notin @('COMPLETED','PARTIAL') -or -not $known){
                $stopState=if($resultState -eq 'INTERRUPTED' -or -not $known){'INTERRUPTED'}elseif($startedActions -gt 0){'PARTIAL'}else{$resultState}
                if($stopState -eq 'FAILED' -and $startedActions -gt 0){$stopState='PARTIAL'}
                return (New-CafeWebProfileActionEnvelope -State $stopState -Summary ('Do All stopped at '+$action.Name+'. Later steps were not run.') -Steps $steps.ToArray() -ExecutionOutcomeKnown $known)
            }
        }
        $finalState=if($hadPartial){'PARTIAL'}else{'COMPLETED'}
        $summary=if($hadPartial){'All three Do All actions ran in order. One or more reported partial results; review the marked steps.'}else{'Do All completed in order: Apply Profile, Game Graphics, then Play + Settings.'}
        if($skipFaceit){$summary+=' FACEIT sign-in was skipped; Anti-Cheat readiness was not verified.'}
        return (New-CafeWebProfileActionEnvelope -State $finalState -Summary $summary -Steps $steps.ToArray())
    }catch{
        $activeProgressStage=Get-Variable -Name CafeWebCurrentProgressStage -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        if($activeProgressStage){Complete-CafeWebProgressStage -Name ([string]$activeProgressStage) -Status 'FAILED' -Detail 'Do All stopped before the full sequence completed.'}
        [void]$steps.Add([ordered]@{name='Do All';status=$(if($startedActions){'PARTIAL'}else{'FAILED'});detail='The sequence stopped before CafeLauncher could confirm the next step.'})
        $known=-not ($startedActions -or $faceitAttempted)
        return (New-CafeWebProfileActionEnvelope -State $(if($known){'FAILED'}else{'INTERRUPTED'}) -Summary 'Do All did not complete. Check this PC before retrying.' -Steps $steps.ToArray() -ExecutionOutcomeKnown:$known)
    }
}

if($env:CAFE_WEB_ACTION -ceq 'play-exec'){
    try{
        if($env:CAFE_WEB_REQUEST_ID -notmatch '^[A-Za-z0-9_-]{43}$' -or $env:CAFE_WEB_PROFILE -notmatch '^(FabMode|ArliMode|BrileMode|ArmlMode|OliMode|Provmode)$' -or $env:CAFE_WEB_PROFILE_REVISION -notmatch '^[1-9][0-9]{0,8}$'){
            throw 'Invalid CafeLauncher web action context.'
        }
        $resultPath=[IO.Path]::GetFullPath([string]$env:CAFE_WEB_RESULT_FILE)
        $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
        if(-not $resultPath.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetExtension($resultPath) -cne '.json'){
            throw 'CafeLauncher web result path is invalid.'
        }
        $webOutput=Invoke-CafeWebPlayExec -ProfileName ([string]$env:CAFE_WEB_PROFILE)
        $json=ConvertTo-Json -InputObject $webOutput -Depth 12 -Compress
        [IO.File]::WriteAllText($resultPath,$json,(New-Object System.Text.UTF8Encoding($false)))
        exit 0
    }catch{
        try{
            $errorPath=[IO.Path]::GetFullPath([string]$env:CAFE_WEB_RESULT_FILE)
            $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
            if($errorPath.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase)){
                [IO.File]::WriteAllText($errorPath+'.error','Play + Exec failed.',(New-Object System.Text.UTF8Encoding($false)))
            }
        }catch{}
        exit 1
    }
}

function Invoke-CafeWebRdyRepeek {
    $step='Set up Repeek'
    $state='SKIPPED'
    $detail='Enable Home PC FACEIT assistance in CafeLauncher Settings first.'
    $lock=[Threading.Mutex]::new($false,'Local\CafeLauncher.FaceitLogfc')
    $locked=$false
    try{
        try{$locked=$lock.WaitOne(0)}catch [Threading.AbandonedMutexException]{$locked=$true}
        if(-not $locked){
            $detail='Another FACEIT setup action is running on this Windows session.'
        }elseif(Test-FaceitAutomationEnabled){
            $chrome=Get-ChromePath
            $runtime=Get-FaceitPortableRuntimePath
            if(-not $chrome){$detail='Chrome is required for rdyrepeek.'}
            elseif(-not(Test-Path -LiteralPath $runtime -PathType Leaf)){
                $detail='Download and verify Portable AutoHotkey in CafeLauncher Settings first.'
            }else{
                Start-CafeWebProgressStage -Name $step -Detail 'Checking the Repeek toolbar popup and the FACEIT settings button.'
                $helper=Get-FaceitLoginHelperPath
                $stageFile=Join-Path ([IO.Path]::GetTempPath()) ('CafeRepeek-'+[guid]::NewGuid().ToString('N')+'.stage')
                $argsForHelper='/ErrorStdOut "'+$helper+'" rdyrepeek "'+$chrome+'" "'+$stageFile+'"'
                $worker=$null
                try{
                    if($script:CafeHomePlayV2){Confirm-CafeHomePlayLocalGate}
                    $worker=Start-Process -FilePath $runtime -ArgumentList $argsForHelper -WindowStyle Hidden -PassThru -ErrorAction Stop
                    $timer=[Diagnostics.Stopwatch]::StartNew()
                    $waitingReported=$false
                    while(-not $worker.WaitForExit(200) -and $timer.ElapsedMilliseconds -lt 105000){
                        if($script:CafeHomePlayV2 -and (-not (Test-CafeHomeUnlockedDesktop) -or (Test-CafeHomeCS2Session))){
                            if(-not $worker.HasExited){$worker.Kill()}
                            return (New-CafeWebProfileActionEnvelope -State 'INTERRUPTED' -Summary 'Desktop state changed during Repeek setup.' -Steps @() -ExecutionOutcomeKnown $false)
                        }
                        if(-not $waitingReported -and (Test-Path -LiteralPath $stageFile -PathType Leaf)){
                            $waitingReported=$true
                            Write-CafeWebProgress -Name $step -Status 'RUNNING' -Detail 'If installing Repeek, approve Add extension in Chrome and leave the store tab selected. This run continues once Chrome confirms installation.'
                        }
                    }
                    if(-not $worker.HasExited){
                        $worker.Kill()
                        $detail='Repeek setup timed out. Check the extension in Chrome before retrying.'
                        if($script:CafeHomePlayV2){$state='INTERRUPTED'}
                    }else{
                        if($script:CafeHomePlayV2 -and $worker.ExitCode -in @(32,33,36,37,39)){$state='INTERRUPTED'}
                        switch($worker.ExitCode){
                            0 {$state='COMPLETED';$detail='Repeek ready. General and Match Ready are both enabled. No separate settings tab was opened.'}
                            31 {$detail='Could not locate Repeek in this Chrome window. Check the extension and retry.'}
                            32 {$detail='Could not verify General → Enabled. Check that switch in Repeek.'}
                            33 {$detail='Could not verify Match Ready → Enabled. Check that switch in Repeek.'}
                            35 {$detail='Could not identify the Chrome profile to configure. Leave one Chrome window open and retry.'}
                            36 {$detail='Could not safely open or verify the Repeek settings tab. Keep the selected Chrome window active and retry.'}
                            37 {$detail='Chrome did not confirm installation before the wait expired. Finish approving Add extension, leave the store tab selected, and retry.'}
                            38 {$detail='The official Repeek listing could not be verified in the active tab. Check Chrome before retrying.'}
                            39 {$detail='Chrome detected Repeek, but its settings could not be opened. Open Repeek from the Chrome toolbar to finish setup.'}
                            40 {$state='COMPLETED';$detail='Repeek ready. Both switches are enabled. Settings tab closure could not be verified; check Chrome.'}
                            41 {$state='COMPLETED';$detail='Repeek ready. Both switches are enabled, and the settings tab opened by rdyrepeek was closed.'}
                            default {$detail='Could not read the Repeek controls. Check Repeek in Chrome and retry.'}
                        }
                    }
                }finally{
                    if($worker){$worker.Dispose()}
                    Remove-Item -LiteralPath $stageFile -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }catch{
        $state='FAILED'
        $detail='Could not finish Repeek setup. Check the settings in Chrome before retrying.'
    }finally{
        if($locked){$lock.ReleaseMutex()}
        $lock.Dispose()
    }
    $status=if($state -eq 'COMPLETED'){'SUCCESS'}elseif($state -eq 'FAILED'){'FAILED'}else{'SKIPPED'}
    Complete-CafeWebProgressStage -Name $step -Status $status -Detail $detail
    return (New-CafeWebProfileActionEnvelope -State $state -Summary $detail -Steps @(@{name=$step;status=$status;detail=$detail}) -ExecutionOutcomeKnown:($state -cne 'INTERRUPTED'))
}

function Get-CafeHomePlayExitCode($Output) {
    if($null -eq $Output -or $Output -is [array] -or $Output.schemaVersion -ne 1 -or
       $Output.result.data.executionOutcomeKnown -isnot [bool] -or -not $Output.result.data.executionOutcomeKnown){return 35}
    switch -CaseSensitive ($Output.state){
        'COMPLETED' {return 30}
        'PARTIAL' {return 31}
        'SKIPPED' {return 32}
        'FAILED' {return 36}
        default {return 35}
    }
}

if($script:CafeHomePlayV2){
    try{
        Confirm-CafeHomePlayLocalGate
        $homeProfileName=[string]$env:CAFE_HOME_PLAY_V2_PROFILE
        $outcome=switch -CaseSensitive ($env:CAFE_HOME_PLAY_V2_ACTION){
            'apply-profile'{Invoke-CafeWebApplyProfile -ProfileName $homeProfileName}
            'apply-graphics'{Invoke-CafeWebApplyGraphics -ProfileName $homeProfileName}
            'play-exec'{Invoke-CafeWebPlayExec -ProfileName $homeProfileName}
        'do-all'{Invoke-CafeWebDoAll -ProfileName $homeProfileName}
            'logfc'{
                $env:CAFE_LOGFC_HOST_PID=[string]$PID
                Start-FaceitLogfc -ProfileName $homeProfileName -WebAction
            }
            'rdyrepeek'{
                $env:CAFE_LOGFC_HOST_PID=[string]$PID
                Invoke-CafeWebRdyRepeek
            }
            default {exit 36}
        }
        if($env:CAFE_HOME_PLAY_V2_ACTION -ceq 'do-all' -and $script:CafeHomeDoAllOutcomesV1){
            $steamBlockerCode=switch -CaseSensitive ($script:CafeDoAllBlocker){
                'steam_waiting-for-sign-in' {60}
                'steam_not-installed' {61}
                'steam_open-not-allowed' {62}
                'steam_other-session' {63}
                'steam_desktop-not-ready' {64}
                'steam_launch-unconfirmed' {65}
                'steam_not-ready-in-time' {66}
                'steam_closed' {67}
                'steam_target-unverified' {68}
                'steam_cs2' {69}
            }
            if($steamBlockerCode){exit $steamBlockerCode}
        }
        if($env:CAFE_HOME_PLAY_V2_ACTION -ceq 'do-all' -and $outcome.result.data.executionOutcomeKnown -eq $true){
            $blockerCode=switch -CaseSensitive ($script:CafeDoAllBlocker){
                'faceit_setup' {40}
                'faceit_website_unverified' {41}
                'faceit_wrong_account' {42}
                'faceit_ac_unverified' {43}
                'faceit_ac_not_connected' {44}
                'faceit_manual_timeout' {45}
            }
            if($blockerCode){
                if($outcome.state -ceq 'PARTIAL'){exit ($blockerCode+10)}
                exit $blockerCode
            }
        }
        exit (Get-CafeHomePlayExitCode $outcome)
    }catch{exit 35}
}

$webLogfcRequested=$env:CAFE_WEB_ACTION -ceq 'logfc'
if($env:CAFE_WEB_ACTION -in @('apply-profile','apply-graphics','do-all') -or $webLogfcRequested -or $env:CAFE_WEB_ACTION -ceq 'rdyrepeek'){
    $webProfile=[string]$env:CAFE_WEB_PROFILE
    try{
        $validProfileContext=if($env:CAFE_WEB_ACTION -ceq 'rdyrepeek'){ -not $webProfile -and -not $env:CAFE_WEB_PROFILE_REVISION }else{
            $webProfile -match '^(FabMode|ArliMode|BrileMode|ArmlMode|OliMode|Provmode)$' -and $env:CAFE_WEB_PROFILE_REVISION -match '^[1-9][0-9]{0,8}$'
        }
        if($env:CAFE_WEB_REQUEST_ID -notmatch '^[A-Za-z0-9_-]{43}$' -or -not $validProfileContext){
            throw 'Invalid CafeLauncher web action context.'
        }
        $resultPath=[IO.Path]::GetFullPath([string]$env:CAFE_WEB_RESULT_FILE)
        $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
        if(-not $resultPath.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetExtension($resultPath) -cne '.json'){
            throw 'CafeLauncher web result path is invalid.'
        }
        Write-CafeWebProgress -Name 'Build final action result' -Status 'RUNNING' -Detail 'The local action finished its settings work; building the structured result.'
        $webOutput=switch($env:CAFE_WEB_ACTION){
            'apply-profile'{Invoke-CafeWebApplyProfile -ProfileName $webProfile}
            'apply-graphics'{Invoke-CafeWebApplyGraphics -ProfileName $webProfile}
            'do-all'{Invoke-CafeWebDoAll -ProfileName $webProfile -PublicWebRunner}
            'logfc'{
                $env:CAFE_LOGFC_HOST_PID=[string]$PID
                Start-FaceitLogfc -ProfileName $webProfile -WebAction
            }
            'rdyrepeek'{
                $env:CAFE_LOGFC_HOST_PID=[string]$PID
                Invoke-CafeWebRdyRepeek
            }
        }
        Write-CafeWebProgress -Name 'Build final action result' -Status 'SUCCESS' -Detail 'The action routine returned its structured result.'
        Write-CafeWebProgress -Name 'Serialize final action result' -Status 'RUNNING' -Detail 'Converting the structured result to JSON for the local runner.'
        $json=ConvertTo-Json -InputObject $webOutput -Depth 12 -Compress
        Write-CafeWebProgress -Name 'Serialize final action result' -Status 'SUCCESS' -Detail ('The structured result was serialized ('+$json.Length+' characters).')
        Write-CafeWebProgress -Name 'Write final action result' -Status 'RUNNING' -Detail 'Writing the final result file for the local runner.'
        [IO.File]::WriteAllText($resultPath,$json,(New-Object System.Text.UTF8Encoding($false)))
        Write-CafeWebProgress -Name 'Write final action result' -Status 'SUCCESS' -Detail 'The final result file was written.'
        exit 0
    }catch{
        try{
            $errorPath=[IO.Path]::GetFullPath([string]$env:CAFE_WEB_RESULT_FILE)
            $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
            if($errorPath.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase)){
                $failed=New-CafeWebProfileActionEnvelope -State 'FAILED' -Summary $_.Exception.Message -Steps @([ordered]@{name='CafeLauncher action';status='FAILED';detail='No profile changes were confirmed.'})
                [IO.File]::WriteAllText($errorPath,(ConvertTo-Json -InputObject $failed -Depth 12 -Compress),(New-Object System.Text.UTF8Encoding($false)))
                exit 0
            }
        }catch{}
        exit 1
    }
}

function Invoke-GraphicsOnly {
    param([Parameter(Mandatory=$true)][string]$ModeName)
    $graphicsRun='Graphics '+$ModeName
    Clear-RunOutcomes -Run $graphicsRun
    Start-StepScope -Run $graphicsRun -Step 'Apply Graphics'
    try {
    if(-not (Resolve-PendingProfileChanges -ProfileName $ModeName)){return}
    $modulePath=Get-CafeVerifiedGraphicsModulePath
    $cloudSnapshot=$null
    try{$cloudSnapshot=Get-CafeCloudSnapshot -ProfileName $ModeName -ForceRefresh}
    catch{
        Write-Log ('Current backend and mirror graphics are unavailable for '+$ModeName+': '+$_.Exception.Message) 'WARN'
    }
    if($cloudSnapshot){
        if(-not (Confirm-LocalProfileApply -ProfileName $ModeName -Source $cloudSnapshot.Source)){return}
        $preset=$cloudSnapshot.Graphics
    }else{
        $localPath=Join-Path $env:LOCALAPPDATA ('CafeLauncher\graphics-cache\'+$ModeName+'.json')
        if(-not (Confirm-CS2GraphicsPresetUse -ModeName $ModeName -Path $localPath)){throw 'Apply Graphics canceled; current cloud preset could not be verified.'}
        $preset=Get-ProfileGraphicsPreset -ProfileName $ModeName -Canonical
    }
    Invoke-CafeGraphicsPresetCore -ModeName $ModeName -Preset $preset -ModulePath $modulePath | Out-Null
    } catch {
        Write-Log ('Graphics module could not complete: '+$_.Exception.Message) 'ERROR'
    } finally {
        Complete-StepScope -Detail 'Graphics action finished; inspect applied/skipped video keys and backup logs.'
        Write-RunSummary -Run $graphicsRun
    }
}

function Invoke-FabModeFull { Invoke-GamingProfile -ProfileName 'FabMode' }

$script:ProfileAccentColors=@{
    FabMode=[System.Drawing.Color]::FromArgb(56,137,240)
    ArliMode=[System.Drawing.Color]::FromArgb(54,181,117)
    BrileMode=[System.Drawing.Color]::FromArgb(167,111,226)
    ArmlMode=[System.Drawing.Color]::FromArgb(232,151,65)
    OliMode=[System.Drawing.Color]::FromArgb(71,193,207)
    Provmode=[System.Drawing.Color]::FromArgb(210,105,145)
}
$script:DashboardPalette=@{
    Background=[System.Drawing.Color]::FromArgb(14,19,27)
    Header=[System.Drawing.Color]::FromArgb(20,29,40)
    Panel=[System.Drawing.Color]::FromArgb(22,31,42)
    Surface=[System.Drawing.Color]::FromArgb(29,42,56)
    Border=[System.Drawing.Color]::FromArgb(52,70,88)
    RowBorder=[System.Drawing.Color]::FromArgb(43,63,80)
    RowBorderHover=[System.Drawing.Color]::FromArgb(62,91,110)
    Primary=[System.Drawing.Color]::FromArgb(14,157,190)
    PrimaryHover=[System.Drawing.Color]::FromArgb(20,177,207)
    PrimaryPressed=[System.Drawing.Color]::FromArgb(11,132,161)
    Secondary=[System.Drawing.Color]::FromArgb(34,48,63)
    SecondaryHover=[System.Drawing.Color]::FromArgb(46,64,82)
    SecondaryPressed=[System.Drawing.Color]::FromArgb(27,39,52)
    Text=[System.Drawing.Color]::FromArgb(232,240,248)
    Muted=[System.Drawing.Color]::FromArgb(157,174,190)
    Accent=[System.Drawing.Color]::FromArgb(35,190,218)
    LogBackground=[System.Drawing.Color]::FromArgb(10,14,20)
    LogText=[System.Drawing.Color]::FromArgb(196,214,226)
}
# Modern CafeLauncher dashboard.
$script:DashboardConstructionTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Dashboard construction' -Group Startup
$script:DashboardLayoutTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Dashboard layout' -Group Startup
$form=New-Object System.Windows.Forms.Form
$form.Text=if($script:CafeLauncherTestMode){'TEST BUILD | CafeLauncher | CS2 Setup Center'}else{'CafeLauncher | CS2 Setup Center'}
$form.ClientSize=New-Object System.Drawing.Size(1080,825)
$form.MinimumSize=New-Object System.Drawing.Size(960,780)
$form.StartPosition='CenterScreen'
$form.BackColor=$script:DashboardPalette.Background
$form.ForeColor=$script:DashboardPalette.Text
$form.Font=New-Object System.Drawing.Font('Segoe UI',10)
$form.AutoScaleMode=[System.Windows.Forms.AutoScaleMode]::Font

$script:SelectedProfile='FabMode'
$script:SelectedProfileTitle=$null
$script:SelectedProfileDetails=$null
$script:SelectedProfileHint=$null
function New-CafeLabel {
    param([string]$Text,[int]$FontSize=10,[switch]$Strong)
    $label=New-Object System.Windows.Forms.Label
    $label.Text=$Text
    $label.Dock='Fill'
    $label.ForeColor=if($Strong){$WHITE}else{$MUTED}
    $label.Font=New-Object System.Drawing.Font('Segoe UI',$FontSize,$(if($Strong){[System.Drawing.FontStyle]::Bold}else{[System.Drawing.FontStyle]::Regular}))
    $label.TextAlign='MiddleLeft'
    $label.AutoEllipsis=$true
    return $label
}
function Style-CafeButton {
    param($Button,[switch]$Primary)
    $Button.FlatStyle='Flat'
    $Button.FlatAppearance.BorderSize=0
    $Button.BackColor=if($Primary){$BLUE}else{$PANEL}
    $Button.ForeColor=$WHITE
    $Button.Font=New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold)
    $Button.Cursor=[System.Windows.Forms.Cursors]::Hand
    $Button.Margin=New-Object System.Windows.Forms.Padding(4)
}
function New-CafeRoundedPath {
    param([System.Drawing.Rectangle]$Bounds,[int]$Radius=8)
    $path=New-Object System.Drawing.Drawing2D.GraphicsPath
    if($Bounds.Width -le 1 -or $Bounds.Height -le 1){return $path}
    $radius=[math]::Max(1,[math]::Min($Radius,[int][math]::Floor([math]::Min($Bounds.Width,$Bounds.Height)/2)))
    $diameter=$radius*2
    $path.AddArc($Bounds.X,$Bounds.Y,$diameter,$diameter,180,90)
    $path.AddArc(($Bounds.Right-$diameter),$Bounds.Y,$diameter,$diameter,270,90)
    $path.AddArc(($Bounds.Right-$diameter),($Bounds.Bottom-$diameter),$diameter,$diameter,0,90)
    $path.AddArc($Bounds.X,($Bounds.Bottom-$diameter),$diameter,$diameter,90,90)
    $path.CloseFigure()
    return $path
}
function Update-CafeDashboardRoundedRegion {
    param($Control,[int]$Radius=8)
    if(-not $Control -or $Control.IsDisposed -or $Control.Width -lt 2 -or $Control.Height -lt 2){return}
    $scale=1.0
    try{$scale=[double]$Control.DeviceDpi/96.0}catch{}
    $scaledRadius=[math]::Max(4,[int][math]::Round($Radius*$scale))
    $bounds=New-Object System.Drawing.Rectangle(0,0,$Control.Width,$Control.Height)
    $path=New-CafeRoundedPath -Bounds $bounds -Radius $scaledRadius
    try{
        $region=[System.Drawing.Region]::new($path)
        $oldRegion=$Control.Region
        $Control.Region=$region
        if($oldRegion){$oldRegion.Dispose()}
    }finally{$path.Dispose()}
}
function Style-CafeDashboardButton {
    param($Button,[switch]$Primary)
    Style-CafeButton -Button $Button
    $Button.UseVisualStyleBackColor=$false
    $Button.ForeColor=$script:DashboardPalette.Text
    $Button.FlatAppearance.BorderSize=1
    if($Primary){
        $Button.BackColor=$script:DashboardPalette.Primary
        $Button.FlatAppearance.BorderColor=$script:DashboardPalette.Accent
        $Button.FlatAppearance.MouseOverBackColor=$script:DashboardPalette.PrimaryHover
        $Button.FlatAppearance.MouseDownBackColor=$script:DashboardPalette.PrimaryPressed
    }else{
        $Button.BackColor=$script:DashboardPalette.Secondary
        $Button.FlatAppearance.BorderColor=$script:DashboardPalette.Border
        $Button.FlatAppearance.MouseOverBackColor=$script:DashboardPalette.SecondaryHover
        $Button.FlatAppearance.MouseDownBackColor=$script:DashboardPalette.SecondaryPressed
    }
    $roundedButton=$Button
    $Button.Add_SizeChanged({Update-CafeDashboardRoundedRegion -Control $roundedButton -Radius 8}.GetNewClosure())
    Update-CafeDashboardRoundedRegion -Control $Button -Radius 8
}
function Get-CafePointerSpeedLevelLabel {
    param([int]$Value)
    $values=@(1,2,4,6,8,10,12,14,16,18,20)
    $index=[Array]::IndexOf([int[]]$values,$Value)
    if($index -lt 0){
        $index=0
        $distance=[Math]::Abs([int]$values[0]-$Value)
        for($candidate=1;$candidate -lt $values.Count;$candidate++){
            $nextDistance=[Math]::Abs([int]$values[$candidate]-$Value)
            if($nextDistance -lt $distance){$distance=$nextDistance;$index=$candidate}
        }
    }
    return [string]($index+1)+'/11'
}
function Get-CafeCS2ResolutionLabel {
    param($Preset)
    $settings=$null
    if($null -ne $Preset){$settings=$Preset.Settings}
    $width=0;$height=0;$refreshHz=0
    if($null -eq $settings -or
       -not [int]::TryParse([string]$settings.Width,[ref]$width) -or
       -not [int]::TryParse([string]$settings.Height,[ref]$height) -or
       $width -lt 1 -or $height -lt 1){
        return 'Unavailable'
    }
    $refreshPolicyProperty=$Preset.PSObject.Properties['RefreshPolicy']
    $refreshPolicy=if($null -ne $refreshPolicyProperty){[string]$refreshPolicyProperty.Value}else{''}
    if($refreshPolicy -ceq 'Highest'){
        return ([string]$width+'x'+[string]$height+' @ highest refresh')
    }
    $refreshHzProperty=$settings.PSObject.Properties['RefreshHz']
    if($refreshPolicy -ceq 'Exact' -and $null -ne $refreshHzProperty -and
       [int]::TryParse([string]$refreshHzProperty.Value,[ref]$refreshHz) -and
       $refreshHz -gt 0){
        return ([string]$width+'x'+[string]$height+' @'+[string]$refreshHz+' Hz')
    }
    return 'Unavailable'
}
function Get-CafeBackendRevisionLabel {
    param([bool]$HasRevision,[int]$Revision,[bool]$PendingSync)
    if(-not $HasRevision){return 'Backend version: Not loaded'}
    $label='Backend version: '+[string]$Revision
    if($PendingSync){$label+=' (local edits pending sync)'}
    return $label
}
function Update-SelectedProfileCard {
    param([string]$Name)
    if(-not $script:GamingProfiles.Contains($Name)){return}
    if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){$script:StartupProfileInvalid=$true}
    $script:SelectedProfile=$Name
    $p=$script:GamingProfiles[$Name]
    $cs2Preset=$null
    if($script:GraphicsPresets.Contains($Name)){$cs2Preset=$script:GraphicsPresets[$Name]}
    if($script:SelectedProfileTitle){$script:SelectedProfileTitle.Text=$Name}
    if($script:SelectedProfileDetails){
        $hasBackendRevision=$script:BackendRevisions.ContainsKey($Name)
        $backendRevision=if($hasBackendRevision){[int]$script:BackendRevisions[$Name]}else{0}
        $backendRevisionLabel=Get-CafeBackendRevisionLabel -HasRevision $hasBackendRevision -Revision $backendRevision -PendingSync ([bool]$script:PendingSync[$Name])
        $script:SelectedProfileDetails.Text=('DPI: '+[string]$p.LogitechDPI+'     Pointer: '+(Get-CafePointerSpeedLevelLabel -Value ([int]$p.PointerSpeed))+
            [Environment]::NewLine+'CFG: '+[string]$p.ConfigFile+
            [Environment]::NewLine+'Display: '+[string]$p.Width+'x'+[string]$p.Height+' @'+[string]$p.RefreshHz+' Hz'+
            [Environment]::NewLine+'CS2: '+(Get-CafeCS2ResolutionLabel -Preset $cs2Preset)+
            [Environment]::NewLine+$backendRevisionLabel)
    }
    if($script:SelectedProfileHint){
        $refreshStatus=[string]$script:ProfileRefreshStatus[$Name]
        if($script:PendingSync[$Name]){
            $script:SelectedProfileHint.Text='Showing local values; changes are pending sync.'
        }else{
            switch($refreshStatus){
                'Backend' {$script:SelectedProfileHint.Text='Profile values verified from backend.';break}
                'GitHubMirror' {$script:SelectedProfileHint.Text='Profile values verified from GitHub mirror.';break}
                'LocalPending' {$script:SelectedProfileHint.Text='Showing local values; changes are pending sync.';break}
                'LocalFallback' {$script:SelectedProfileHint.Text='Backend and mirror unavailable; showing local values.';break}
                'Checking' {$script:SelectedProfileHint.Text='Checking profile; local values shown.';break}
                default {$script:SelectedProfileHint.Text='Profile values have not been refreshed from the backend yet.'}
            }
        }
    }
}
function Refresh-SelectedProfileCard {
    param([Parameter(Mandatory=$true)][string]$Name,[ValidateSet('Startup','Later')][string]$TimingGroup='Later')
    $source=Refresh-ProfileFromBackend -ProfileName $Name -TimingGroup $TimingGroup
    Update-SelectedProfileCard -Name $Name
    return $source
}
$root=New-Object System.Windows.Forms.TableLayoutPanel
$root.Dock='Fill'
$root.ColumnCount=1
$root.RowCount=4
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',82)))
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',44)))
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',30)))
$form.Controls.Add($root)
$header=New-Object System.Windows.Forms.Panel
$header.Dock='Fill'
$header.BackColor=$script:DashboardPalette.Header
$root.Controls.Add($header,0,0)
$title=New-CafeLabel -Text 'CAFE  LAUNCHER' -FontSize 22 -Strong
$title.ForeColor=$script:DashboardPalette.Text
$title.Dock='None'
$title.Location=New-Object System.Drawing.Point(24,8)
$title.Size=New-Object System.Drawing.Size(450,39)
$header.Controls.Add($title)
$subtitle=New-CafeLabel -Text 'CS2 Setup Center   |   Profiles / Graphics / DPI' -FontSize 9
$subtitle.ForeColor=$script:DashboardPalette.Muted
$subtitle.Dock='None'
$subtitle.Location=New-Object System.Drawing.Point(28,49)
$subtitle.Size=New-Object System.Drawing.Size(600,25)
$header.Controls.Add($subtitle)
$headerStatus=New-Object System.Windows.Forms.Panel
$headerStatus.Dock='Right'
$headerStatus.Width=270
$headerStatus.Height=82
$headerStatus.BackColor=$script:DashboardPalette.Header
$header.Controls.Add($headerStatus)
$versionTag=New-CafeLabel -Text ('v'+(Get-CafeLauncherRelease)) -Strong
$versionTag.Dock='None'
$versionTag.Location=New-Object System.Drawing.Point(8,3)
$versionTag.Size=New-Object System.Drawing.Size(250,24)
$versionTag.ForeColor=$script:DashboardPalette.Accent
$versionTag.TextAlign='MiddleRight'
$headerStatus.Controls.Add($versionTag)
$script:CloudReadSourceLabel=New-CafeLabel -Text 'Read source: Checking backend' -FontSize 8
$script:CloudReadSourceLabel.Dock='None'
$script:CloudReadSourceLabel.Location=New-Object System.Drawing.Point(8,27)
$script:CloudReadSourceLabel.Size=New-Object System.Drawing.Size(250,19)
$script:CloudReadSourceLabel.TextAlign='MiddleRight'
$headerStatus.Controls.Add($script:CloudReadSourceLabel)
$script:GitHubRateLimitLabel=New-CafeLabel -Text 'GitHub API: waiting for request' -FontSize 8
$script:GitHubRateLimitLabel.Dock='None'
$script:GitHubRateLimitLabel.Location=New-Object System.Drawing.Point(8,47)
$script:GitHubRateLimitLabel.Size=New-Object System.Drawing.Size(250,32)
$script:GitHubRateLimitLabel.ForeColor=$script:DashboardPalette.Muted
$script:GitHubRateLimitLabel.TextAlign='MiddleRight'
$script:GitHubRateLimitLabel.Visible=$false
$headerStatus.Controls.Add($script:GitHubRateLimitLabel)
Set-CafeCloudReadSourceDisplay -Source $script:CloudReadSource
if($script:GitHubRateLimitSnapshot){
    Set-CafeGitHubRateLimitDisplay -Remaining ([string]$script:GitHubRateLimitSnapshot.Remaining) `
        -Limit ([string]$script:GitHubRateLimitSnapshot.Limit)
}

# BEGIN SHARED CONTROL CENTER HOST
function Open-CafePinnedControlCenter($Actions){
 $p=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'CafeLauncher\ControlCenter\CafeControlCenter.ps1'
 for($a=$p;$a;$a=[IO.Path]::GetDirectoryName($a)){
  if([IO.File]::GetAttributes($a) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected Control Center.'}
 }
 $f=[IO.File]::OpenRead($p)
 try{
  if($f.Length -lt 1 -or $f.Length -gt 128KB){throw 'Invalid Control Center size.'}
  $rd=[IO.StreamReader]::new($f,[Text.UTF8Encoding]::new($false,$true),$false)
  try{$s=$rd.ReadToEnd().Replace(([string][char]13+[char]10),[string][char]10)}finally{$rd.Dispose()}
 }finally{$f.Dispose()}
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$h=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
 if($h -cne 'c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103'){throw 'Unverified Control Center.'}
 & ([scriptblock]::Create($s)) -LocalActions $Actions
}
# END SHARED CONTROL CENTER HOST

function Get-CafeHomeRemotePackageHash {
    return '1f3f136b6a6b8336ed683e9fa5d9bea9cd9611e460364399c8d8f2f666746118'
}

function Open-CafeHomeRemoteSettings {
    param([switch]$Disable)
    $digest=Get-CafeHomeRemotePackageHash
    if(-not $Disable -and $env:CAFE_MANAGED_LAUNCH -ceq '1' -and
       (Test-Path Function:Test-CafeGitHubHomeSettingsLaunch)){
        $verified=Test-CafeGitHubHomeSettingsLaunch
        if($verified -isnot [bool] -or -not $verified){throw 'Managed Home Settings could not be verified.'}
        $path=Join-Path (Split-Path -Parent $env:CAFE_SCRIPT) 'HomeRemote.ps1'
        $file=[IO.FileStream]::new($path,'Open','Read','Read')
        try{
            if($file.Length -lt 1 -or $file.Length -gt 16MB){throw 'Invalid managed Home Remote package size.'}
            $bytes=[byte[]]::new([int]$file.Length)
            for($at=0;$at -lt $bytes.Length;){
                $read=$file.Read($bytes,$at,$bytes.Length-$at)
                if($read -le 0){throw 'Incomplete managed Home Remote package.'}
                $at+=$read
            }
            $sha=[Security.Cryptography.SHA256]::Create()
            try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
            if($actual -cne $digest){throw 'Managed Home Remote package verification failed.'}
            & ([ScriptBlock]::Create([Text.UTF8Encoding]::new($false,$true).GetString($bytes))) -Mode Configure -PackageHash $digest -LauncherPath $env:CAFE_SCRIPT
        }finally{$file.Dispose()}
        return
    }
    $folder=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote'
    $staged=Join-Path $folder ('HomeRemote-'+$digest+'.ps1')
    $scriptFile=$staged
    $isValid=(Test-Path -LiteralPath $scriptFile -PathType Leaf) -and
        ((Get-FileHash -LiteralPath $scriptFile -Algorithm SHA256 -ErrorAction Stop).Hash -ieq $digest)
    if(-not $isValid){
        $flat=Join-Path $folder 'HomeRemote.ps1'
        if((Test-Path -LiteralPath $flat -PathType Leaf) -and
           ((Get-FileHash -LiteralPath $flat -Algorithm SHA256 -ErrorAction Stop).Hash -ieq $digest)){
            $scriptFile=$flat
            $isValid=$true
        }
    }
    if($Disable -and -not $isValid){
        $hadRemoteConfig=Test-Path -LiteralPath (Join-Path $folder 'Device.json') -PathType Leaf
        Remove-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'CafeLauncherHomeRemote' -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName 'CafeLauncherHomeRemote' -Confirm:$false -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $folder 'Device.json') -ErrorAction SilentlyContinue
        if($hadRemoteConfig){[void][Windows.Forms.MessageBox]::Show('Remote control stopped locally. Unpair the PC on the dashboard to revoke Power On.','Cafe Home Remote')}
        return
    }
    if(-not $Disable){
        if($script:FaceitDeviceSettings.Environment -cne 'HomePC'){return}
        if(-not $isValid){
            $choice=[Windows.Forms.MessageBox]::Show('Install the optional Home Remote add-on? After pairing, choose Start agent to enable Windows sign-in startup.','Cafe Home Remote','YesNo','Question')
            if($choice -ne [Windows.Forms.DialogResult]::Yes){return}
            New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null
            $temp=Join-Path $folder ([guid]::NewGuid().ToString('N')+'.download')
            try{
                $nearby=Join-Path (Split-Path -Parent $env:CAFE_SCRIPT) 'home-remote\HomeRemote.ps1'
                if($script:CafeLauncherTestMode -and (Test-Path -LiteralPath $nearby -PathType Leaf)){
                    Copy-Item -LiteralPath $nearby -Destination $temp -ErrorAction Stop
                }else{
                    $uri='https://raw.githubusercontent.com/fabjoncela/Cs-script/main/home-remote/HomeRemote.ps1'
                    Invoke-WebRequest -UseBasicParsing -Uri $uri -MaximumRedirection 0 -TimeoutSec 15 -OutFile $temp -ErrorAction Stop
                }
                if((Get-FileHash -LiteralPath $temp -Algorithm SHA256 -ErrorAction Stop).Hash -ine $digest){throw 'Home Remote package verification failed.'}
                if([IO.File]::Exists($staged)){[IO.File]::Replace($temp,$staged,[NullString]::Value)}
                else{[IO.File]::Move($temp,$staged)}
            }finally{Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue}
        }
    }
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $mode=if($Disable){'Disable'}else{'Configure'}
    $bootstrap=@'
$ErrorActionPreference='Stop'
$folder=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote'
$path=Join-Path $folder 'PACKAGE_FILE'
$bytes=[IO.File]::ReadAllBytes($path)
$sha=[Security.Cryptography.SHA256]::Create()
try{$actual=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
if($actual -cne 'PACKAGE_DIGEST'){throw 'Home Remote package verification failed.'}
& ([ScriptBlock]::Create([Text.Encoding]::UTF8.GetString($bytes))) -Mode 'PACKAGE_MODE' -PackageHash 'PACKAGE_DIGEST' -LauncherPath $env:CAFE_SCRIPT
'@
    $bootstrap=$bootstrap.Replace('PACKAGE_DIGEST',$digest).Replace('PACKAGE_MODE',$mode).Replace('PACKAGE_FILE',[IO.Path]::GetFileName($scriptFile))
    if(-not $Disable){
        & ([ScriptBlock]::Create($bootstrap))
        return
    }
    $argsHome='-NoProfile -STA -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($bootstrap))
    Start-Process -FilePath $exe -ArgumentList $argsHome -WindowStyle Hidden -ErrorAction Stop
}

function Save-FaceitSettingsFromUi {
    $automation=$script:FaceitDeviceSettings.HomeFeatures.FaceitAutomation
    $environment=if([string]$script:FaceitEnvironmentCombo.SelectedItem -eq 'Home PC'){'HomePC'}else{'InternetCafe'}
    $previousEnvironment=$script:FaceitDeviceSettings.Environment
    if(($env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1') -and $previousEnvironment -cne $environment){
        [void][System.Windows.Forms.MessageBox]::Show(
            'This managed Cafe installation needs the approved package for the other mode. No settings were changed.',
            'Cafe Mode')
        Update-FaceitSettingsPanel
        return
    }
    $script:FaceitDeviceSettings.Environment=$environment
    $automation.Enabled=[bool]$script:FaceitAutomationEnabledCheck.Checked
    $automation.WebsiteAutoLogin=[bool]$script:FaceitWebsiteAutoLoginCheck.Checked
    $automation.AntiCheatAutoLogin=[bool]$script:FaceitAntiCheatAutoLoginCheck.Checked
    Save-FaceitDeviceSettings
    if($previousEnvironment -ceq 'HomePC' -and $environment -ceq 'InternetCafe' -and $script:FaceitDeviceSettingsPath -ieq (Join-Path $env:LOCALAPPDATA 'CafeLauncher\DeviceSettings.json')){
        try{Open-CafeHomeRemoteSettings -Disable}catch{Write-Log 'Home Remote cleanup could not be confirmed. Unpair it at the dashboard.' 'WARN'}
    }
    Update-FaceitSettingsPanel
}

function Update-FaceitCredentialStatus {
    if(-not $script:FaceitCredentialProfileCombo -or -not $script:FaceitCredentialStatusLabel){return}
    $profileName=[string]$script:FaceitCredentialProfileCombo.SelectedItem
    $script:FaceitCredentialStatusLabel.ForeColor=$script:DashboardPalette.Muted
    if(-not $profileName){$script:FaceitCredentialStatusLabel.Text='Choose a CafeLauncher profile.';return}
    $cache=Get-FaceitCredentialCacheFile -ProfileName $profileName
    $marker=Get-FaceitCredentialDeleteMarker -ProfileName $profileName
    $repoFile=Join-Path (Join-Path $script:FaceitCredentialRepoPath 'credentials') ($profileName+'.json')
    if(Test-Path -LiteralPath $marker){
        $script:FaceitCredentialStatusLabel.Text=('DELETE PENDING — '+$profileName+': click Sync Repository to finish removing the encrypted record.')
        $script:FaceitCredentialStatusLabel.ForeColor=[System.Drawing.Color]::FromArgb(240,190,90)
        return
    }
    if(Test-Path -LiteralPath $cache -PathType Leaf){
        $fingerprint=Get-FaceitCredentialFileFingerprint -Path $cache
        $syncState=$null
        if($script:FaceitCredentialSyncState -and $script:FaceitCredentialSyncState.ContainsKey($profileName)){$syncState=$script:FaceitCredentialSyncState[$profileName]}
        $repoMatches=(Test-Path -LiteralPath $repoFile -PathType Leaf) -and $fingerprint -and ((Get-FaceitCredentialFileFingerprint -Path $repoFile) -ceq $fingerprint)
        if($syncState -and $syncState.Status -ceq 'Synced' -and $syncState.Fingerprint -ceq $fingerprint -and $repoMatches){
            $script:FaceitCredentialStatusLabel.Text=('SYNCED — '+$profileName+': encrypted credential is saved and synced to the private repo.')
            $script:FaceitCredentialStatusLabel.ForeColor=[System.Drawing.Color]::FromArgb(120,210,145)
        }else{
            $script:FaceitCredentialStatusLabel.Text=('LOCAL ONLY — '+$profileName+': encrypted here; click Sync Repository to sync it.')
            $script:FaceitCredentialStatusLabel.ForeColor=[System.Drawing.Color]::FromArgb(240,190,90)
        }
        return
    }
    if(Test-Path -LiteralPath $repoFile -PathType Leaf){
        $script:FaceitCredentialStatusLabel.Text=('IN REPOSITORY — '+$profileName+': click Sync Repository to import its encrypted record on this PC.')
        $script:FaceitCredentialStatusLabel.ForeColor=[System.Drawing.Color]::FromArgb(115,190,235)
        return
    }
    $syncState=$null
    if($script:FaceitCredentialSyncState -and $script:FaceitCredentialSyncState.ContainsKey($profileName)){$syncState=$script:FaceitCredentialSyncState[$profileName]}
    if($syncState -and $syncState.Status -ceq 'Deleted'){
        $script:FaceitCredentialStatusLabel.Text=('DELETED — '+$profileName+': no saved credential; repository deletion is synced.')
    }else{
        $script:FaceitCredentialStatusLabel.Text=('NOT SAVED — '+$profileName+': enter login + password, then click Save + Sync Encrypted.')
    }
}

function Update-FaceitRuntimeStatus {
    if(-not $script:FaceitRuntimeStatusLabel){return}
    $runtimePath=Get-FaceitPortableRuntimePath
    if(Test-Path -LiteralPath $runtimePath -PathType Leaf){
        $script:FaceitRuntimeStatusLabel.Text='READY — On the main screen, choose a profile, then click FACEIT Matchmaking or FACEIT Anti-Cheat.'
        $script:FaceitRuntimeStatusLabel.ForeColor=[System.Drawing.Color]::FromArgb(120,210,145)
    }else{
        $script:FaceitRuntimeStatusLabel.Text='NOT READY — Click Download + Verify. When verified, choose a profile on the main screen and start FACEIT.'
        $script:FaceitRuntimeStatusLabel.ForeColor=$script:DashboardPalette.Muted
    }
}

function Test-CafeManagedStarterSettingsAvailable {
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1' -or
       $script:CafeLauncherTestMode -or $script:FaceitDeviceSettings.Environment -cne 'HomePC'){return $false}
    $entry=Get-Command Show-CafeManagedHomeStarterSettings -CommandType Function -ErrorAction SilentlyContinue
    $route=Get-Command Test-CafeGitHubHomeSettingsLaunch -CommandType Function -ErrorAction SilentlyContinue
    if(-not $entry -or -not $route){return $false}
    return [bool](& $route)
}

function Update-FaceitSettingsPanel {
    if(-not $script:FaceitEnvironmentCombo){return}
    $isHomeEnvironment=[string]$script:FaceitEnvironmentCombo.SelectedItem -eq 'Home PC'
    if($script:CafeHomeRemoteButton){$script:CafeHomeRemoteButton.Enabled=$isHomeEnvironment}
    if($script:CafeCoreSetupButton){$script:CafeCoreSetupButton.Visible=-not $isHomeEnvironment -and -not $env:CAFE_MANAGED_LAUNCH -and -not $env:CAFE_SHARED_VERIFIED_PAYLOAD}
    if($script:CafeManagedHomeStarterButton){
        $script:CafeManagedHomeStarterButton.Visible=$isHomeEnvironment -and (Test-CafeManagedStarterSettingsAvailable)
    }
    $script:FaceitAutomationEnabledCheck.Enabled=$isHomeEnvironment
    $active=$isHomeEnvironment -and [bool]$script:FaceitAutomationEnabledCheck.Checked
    $script:FaceitWebsiteAutoLoginCheck.Enabled=$active
    $script:FaceitAntiCheatAutoLoginCheck.Enabled=$active
    $script:FaceitCredentialProfileCombo.Enabled=$isHomeEnvironment
    $script:FaceitLoginInput.Enabled=$isHomeEnvironment
    $script:FaceitPasswordInput.Enabled=$isHomeEnvironment
    $script:FaceitExpectedNameInput.Enabled=$isHomeEnvironment
    $script:FaceitSaveExpectedNameButton.Enabled=$isHomeEnvironment
    $script:FaceitSaveCredentialButton.Enabled=$isHomeEnvironment
    $script:FaceitDeleteCredentialButton.Enabled=$isHomeEnvironment
    $script:FaceitSyncCredentialButton.Enabled=$isHomeEnvironment
    $script:FaceitRuntimeButton.Enabled=$active
    Update-FaceitRuntimeStatus
    Update-FaceitCredentialStatus
}

function Invoke-FaceitSettingsCredentialSync {
    param([switch]$ImportRemote)
    $script:FaceitCredentialStatusLabel.Text='Syncing encrypted credential records…'
    $script:FaceitSettingsTab.Refresh()
    try{
        $result=Sync-FaceitCredentialRepository -ImportRemote:$ImportRemote
        $script:FaceitCredentialStatusLabel.Text=$result.Message
        return $true
    }catch{
        $script:FaceitCredentialStatusLabel.Text='Encrypted local copy retained; repository sync failed. Check private-repo access and retry.'
        [void][System.Windows.Forms.MessageBox]::Show('CafeLauncher kept the encrypted local record, but could not sync the private repository. Check GitHub access and try Sync again. No credential values were written to logs.','CafeLauncher FACEIT','OK','Warning')
        return $false
    }
}

$tabs=New-Object System.Windows.Forms.TabControl
$tabs.Dock='Fill'
$tabs.BackColor=$script:DashboardPalette.Background
$tabs.Margin=New-Object System.Windows.Forms.Padding(13,8,13,8)
$tabs.DrawMode=[System.Windows.Forms.TabDrawMode]::OwnerDrawFixed
$tabs.Add_DrawItem({
    param($sender,$e)
    if($e.Index -lt 0 -or $e.Index -ge $sender.TabPages.Count){return}
    $isSelected=($e.Index -eq $sender.SelectedIndex)
    $tabBounds=New-Object System.Drawing.Rectangle(($e.Bounds.X+2),($e.Bounds.Y+2),([math]::Max(1,$e.Bounds.Width-4)),([math]::Max(1,$e.Bounds.Height-2)))
    $path=New-CafeRoundedPath -Bounds $tabBounds -Radius 7
    $fillColor=if($isSelected){$script:DashboardPalette.Surface}else{$script:DashboardPalette.Header}
    $fillBrush=New-Object System.Drawing.SolidBrush($fillColor)
    $textBrush=New-Object System.Drawing.SolidBrush($(if($isSelected){$script:DashboardPalette.Text}else{$script:DashboardPalette.Muted}))
    $font=New-Object System.Drawing.Font('Segoe UI',9,$(if($isSelected){[System.Drawing.FontStyle]::Bold}else{[System.Drawing.FontStyle]::Regular}))
    $format=New-Object System.Drawing.StringFormat
    $textBounds=[System.Drawing.RectangleF]::new([single]$tabBounds.X,[single]$tabBounds.Y,[single]$tabBounds.Width,[single]$tabBounds.Height)
    $accentPen=$null
    try{
        $e.Graphics.SmoothingMode=[System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $e.Graphics.FillPath($fillBrush,$path)
        if($isSelected){
            $accentPen=New-Object System.Drawing.Pen($script:DashboardPalette.Accent,2)
            $e.Graphics.DrawLine($accentPen,$tabBounds.X+7,$tabBounds.Bottom-2,$tabBounds.Right-7,$tabBounds.Bottom-2)
        }
        $format.Alignment=[System.Drawing.StringAlignment]::Center
        $format.LineAlignment=[System.Drawing.StringAlignment]::Center
        $e.Graphics.DrawString([string]$sender.TabPages[$e.Index].Text,$font,$textBrush,$textBounds,$format)
    }finally{$path.Dispose();$fillBrush.Dispose();$textBrush.Dispose();$font.Dispose();$format.Dispose();if($accentPen){$accentPen.Dispose()}}
}.GetNewClosure())
$root.Controls.Add($tabs,0,1)
$dashboard=New-Object System.Windows.Forms.TabPage
$dashboard.Text='Dashboard'
$dashboard.BackColor=$script:DashboardPalette.Background
$utilities=New-Object System.Windows.Forms.TabPage
$utilities.Text='Tools & Apps'
$utilities.BackColor=$script:DashboardPalette.Background
$script:FaceitSettingsTab=New-Object System.Windows.Forms.TabPage
$script:FaceitSettingsTab.Text='Settings'
$script:FaceitSettingsTab.BackColor=$script:DashboardPalette.Background
[void]$tabs.TabPages.Add($dashboard)
[void]$tabs.TabPages.Add($utilities)
[void]$tabs.TabPages.Add($script:FaceitSettingsTab)
$settingsLayout=New-Object System.Windows.Forms.TableLayoutPanel
$settingsLayout.Dock='Fill'
$settingsLayout.ColumnCount=1
$settingsLayout.RowCount=2
$settingsLayout.Padding=New-Object System.Windows.Forms.Padding(18)
[void]$settingsLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',48)))
[void]$settingsLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
$script:FaceitSettingsTab.Controls.Add($settingsLayout)
$settingsHeading=New-CafeLabel -Text 'DEVICE SETTINGS   |   Home PC features are opt-in and stay local to this Windows account' -FontSize 12 -Strong
$settingsLayout.Controls.Add($settingsHeading,0,0)
$settingsScroll=New-Object System.Windows.Forms.FlowLayoutPanel
$settingsScroll.Dock='Fill'
$settingsScroll.FlowDirection='TopDown'
$settingsScroll.WrapContents=$false
$settingsScroll.AutoScroll=$true
$settingsScroll.BackColor=$script:DashboardPalette.Background
$settingsLayout.Controls.Add($settingsScroll,0,1)
$environmentRow=New-Object System.Windows.Forms.FlowLayoutPanel
$environmentRow.Width=790;$environmentRow.Height=48;$environmentRow.WrapContents=$false
$environmentLabel=New-CafeLabel -Text 'Device environment' -FontSize 10 -Strong
$environmentLabel.Width=170;$environmentLabel.Height=34
$script:FaceitEnvironmentCombo=New-Object System.Windows.Forms.ComboBox
$script:FaceitEnvironmentCombo.DropDownStyle='DropDownList'
$script:FaceitEnvironmentCombo.Width=220
[void]$script:FaceitEnvironmentCombo.Items.Add('Internet Cafe')
[void]$script:FaceitEnvironmentCombo.Items.Add('Home PC')
$script:FaceitEnvironmentCombo.SelectedItem=if($script:FaceitDeviceSettings.Environment -ceq 'HomePC'){'Home PC'}else{'Internet Cafe'}
$environmentRow.Controls.Add($environmentLabel);$environmentRow.Controls.Add($script:FaceitEnvironmentCombo)
$settingsScroll.Controls.Add($environmentRow)
$managedUpdateButton=[Windows.Forms.Button]::new()
$managedUpdateButton.Text='Update Managed Cafe'
$managedUpdateButton.Size=New-Object Drawing.Size(240,34)
$managedUpdateButton.Visible=(-not $script:CafeLauncherTestMode -and ($env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'))
Style-CafeDashboardButton -Button $managedUpdateButton
$managedUpdateButton.Add_Click({Request-CafeManagedUpdateNow $form})
$settingsScroll.Controls.Add($managedUpdateButton)
$script:CafeHomeRemoteButton=New-Object System.Windows.Forms.Button
$script:CafeHomeRemoteButton.Text='Home PC Remote Control'
$script:CafeHomeRemoteButton.Size=New-Object System.Drawing.Size(240,34)
$script:CafeHomeRemoteButton.Enabled=($script:FaceitDeviceSettings.Environment -ceq 'HomePC')
Style-CafeDashboardButton -Button $script:CafeHomeRemoteButton
$script:CafeHomeRemoteButton.Add_Click({
    try{Open-CafeHomeRemoteSettings}
    catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Cafe Home Remote')}
})
$settingsScroll.Controls.Add($script:CafeHomeRemoteButton)
$script:CafeCoreSetupButton=[Windows.Forms.Button]::new()
$script:CafeCoreSetupButton.Text='Switch to Managed Cafe'
$script:CafeCoreSetupButton.Size=[Drawing.Size]::new(240,34)
$script:CafeCoreSetupButton.Visible=$false
Style-CafeDashboardButton -Button $script:CafeCoreSetupButton
$script:CafeCoreSetupButton.Add_Click({
    if($script:CafeLauncherTestMode -or $script:FaceitDeviceSettings.Environment -eq 'HomePC' -or $env:CAFE_MANAGED_LAUNCH -or $env:CAFE_SHARED_VERIFIED_PAYLOAD){return}
    try{Start-Process 'https://github.com/fabjoncela/Cs-script/blob/main/launcher/managed/CORE-FIRST-ENROLLMENT.md#switch-from-portable-cafe'}
    catch{[void][Windows.Forms.MessageBox]::Show('Could not open the official setup guide. Your Cafe was not changed.','Managed Cafe')}
})
$settingsScroll.Controls.Add($script:CafeCoreSetupButton)
$script:CafeManagedHomeStarterButton=[Windows.Forms.Button]::new()
$script:CafeManagedHomeStarterButton.Text='Home Starter Settings'
$script:CafeManagedHomeStarterButton.Size=New-Object Drawing.Size(240,34)
$script:CafeManagedHomeStarterButton.Visible=$false
Style-CafeDashboardButton -Button $script:CafeManagedHomeStarterButton
$script:CafeManagedHomeStarterButton.Add_Click({
    if(Test-CafeManagedStarterSettingsAvailable){Show-CafeManagedHomeStarterSettings ($script:FaceitSettingsTab.FindForm())}
})
$settingsScroll.Controls.Add($script:CafeManagedHomeStarterButton)

$cc=[Windows.Forms.Button]::new()
$cc.Text='Control Center'
$cc.Enabled=-not $script:CafeLauncherTestMode
Style-CafeDashboardButton -Button $cc
$cc.Add_Click({
 try{
  $a=@{}
  if($script:CafeHomeRemoteButton.Enabled){$a.HomeSettings={$script:CafeHomeRemoteButton.PerformClick()}}
  if($script:CafeManagedHomeStarterButton.Visible){$a.StarterSettings={$script:CafeManagedHomeStarterButton.PerformClick()}}
  if($managedUpdateButton.Visible){$a.UpdateCafe={$managedUpdateButton.PerformClick()}.GetNewClosure()}
  Open-CafePinnedControlCenter $a
 }catch{[void][Windows.Forms.MessageBox]::Show('Install the verified Control Center first.','Cafe')}
})
$settingsScroll.Controls.Add($cc)

# CAFE_GITHUB_HOME_STARTER_SETTINGS_PAYLOAD

$faceitOptions=New-Object System.Windows.Forms.GroupBox
$faceitOptions.Text='Home PC → FACEIT automation'
$faceitOptions.Width=790;$faceitOptions.Height=126
$faceitOptions.ForeColor=$script:DashboardPalette.Text
$faceitOptions.BackColor=$script:DashboardPalette.Surface
$script:FaceitAutomationEnabledCheck=New-Object System.Windows.Forms.CheckBox
$script:FaceitAutomationEnabledCheck.Text='Enable FACEIT login assistance'
$script:FaceitAutomationEnabledCheck.Location=New-Object System.Drawing.Point(16,26)
$script:FaceitAutomationEnabledCheck.Size=New-Object System.Drawing.Size(320,24)
$script:FaceitWebsiteAutoLoginCheck=New-Object System.Windows.Forms.CheckBox
$script:FaceitWebsiteAutoLoginCheck.Text='Website login assistance'
$script:FaceitWebsiteAutoLoginCheck.Location=New-Object System.Drawing.Point(36,58)
$script:FaceitWebsiteAutoLoginCheck.Size=New-Object System.Drawing.Size(290,24)
$script:FaceitAntiCheatAutoLoginCheck=New-Object System.Windows.Forms.CheckBox
$script:FaceitAntiCheatAutoLoginCheck.Text='Anti-Cheat login assistance'
$script:FaceitAntiCheatAutoLoginCheck.Location=New-Object System.Drawing.Point(36,88)
$script:FaceitAntiCheatAutoLoginCheck.Size=New-Object System.Drawing.Size(290,24)
$settingsAutomation=Get-FaceitAutomationSettings
$script:FaceitAutomationEnabledCheck.Checked=[bool]$settingsAutomation.Enabled
$script:FaceitWebsiteAutoLoginCheck.Checked=[bool]$settingsAutomation.WebsiteAutoLogin
$script:FaceitAntiCheatAutoLoginCheck.Checked=[bool]$settingsAutomation.AntiCheatAutoLogin
$faceitOptions.Controls.Add($script:FaceitAutomationEnabledCheck)
$faceitOptions.Controls.Add($script:FaceitWebsiteAutoLoginCheck)
$faceitOptions.Controls.Add($script:FaceitAntiCheatAutoLoginCheck)
$settingsScroll.Controls.Add($faceitOptions)
$credentialGroup=New-Object System.Windows.Forms.GroupBox
$credentialGroup.Text='Per-profile FACEIT credentials'
$credentialGroup.Width=790;$credentialGroup.Height=224
$credentialGroup.ForeColor=$script:DashboardPalette.Text
$credentialGroup.BackColor=$script:DashboardPalette.Surface
$profileLabel=New-CafeLabel -Text 'CafeLauncher profile' -FontSize 9
$profileLabel.Dock='None'
$profileLabel.Location=New-Object System.Drawing.Point(16,28);$profileLabel.Size=New-Object System.Drawing.Size(150,22)
$script:FaceitCredentialProfileCombo=New-Object System.Windows.Forms.ComboBox
$script:FaceitCredentialProfileCombo.DropDownStyle='DropDownList'
$script:FaceitCredentialProfileCombo.Location=New-Object System.Drawing.Point(174,25);$script:FaceitCredentialProfileCombo.Size=New-Object System.Drawing.Size(260,25)
foreach($profileName in @($script:GamingProfiles.Keys)){[void]$script:FaceitCredentialProfileCombo.Items.Add([string]$profileName)}
$defaultCredentialProfile=if($script:SelectedProfile -and $script:GamingProfiles.Contains([string]$script:SelectedProfile)){[string]$script:SelectedProfile}else{[string]@($script:GamingProfiles.Keys)[0]}
$script:FaceitCredentialProfileCombo.SelectedItem=$defaultCredentialProfile
$loginLabel=New-CafeLabel -Text 'FACEIT login' -FontSize 9
$loginLabel.Dock='None'
$loginLabel.Location=New-Object System.Drawing.Point(16,66);$loginLabel.Size=New-Object System.Drawing.Size(150,22)
$script:FaceitLoginInput=New-Object System.Windows.Forms.TextBox
$script:FaceitLoginInput.Location=New-Object System.Drawing.Point(174,62);$script:FaceitLoginInput.Size=New-Object System.Drawing.Size(350,25)
$passwordLabel=New-CafeLabel -Text 'Password' -FontSize 9
$passwordLabel.Dock='None'
$passwordLabel.Location=New-Object System.Drawing.Point(16,103);$passwordLabel.Size=New-Object System.Drawing.Size(150,22)
$script:FaceitPasswordInput=New-Object System.Windows.Forms.TextBox
$script:FaceitPasswordInput.Location=New-Object System.Drawing.Point(174,99);$script:FaceitPasswordInput.Size=New-Object System.Drawing.Size(350,25)
$script:FaceitPasswordInput.UseSystemPasswordChar=$true
$expectedNameLabel=New-CafeLabel -Text 'Expected FACEIT name (Anti-Cheat)' -FontSize 8
$expectedNameLabel.Dock='None'
$expectedNameLabel.Location=New-Object System.Drawing.Point(545,29);$expectedNameLabel.Size=New-Object System.Drawing.Size(230,22)
$script:FaceitExpectedNameInput=New-Object System.Windows.Forms.TextBox
$script:FaceitExpectedNameInput.Location=New-Object System.Drawing.Point(545,56);$script:FaceitExpectedNameInput.Size=New-Object System.Drawing.Size(210,25)
$script:FaceitExpectedNameInput.MaxLength=32
$script:FaceitExpectedNameInput.Text=Get-FaceitExpectedAccount -ProfileName $defaultCredentialProfile
$script:FaceitSaveExpectedNameButton=New-Object System.Windows.Forms.Button
$script:FaceitSaveExpectedNameButton.Text='Save FACEIT name'
$script:FaceitSaveExpectedNameButton.Location=New-Object System.Drawing.Point(545,91);$script:FaceitSaveExpectedNameButton.Size=New-Object System.Drawing.Size(210,32)
Style-CafeDashboardButton -Button $script:FaceitSaveExpectedNameButton
$credentialGroup.Controls.Add($expectedNameLabel)
$credentialGroup.Controls.Add($script:FaceitExpectedNameInput)
$credentialGroup.Controls.Add($script:FaceitSaveExpectedNameButton)
$script:FaceitCredentialStatusLabel=New-CafeLabel -Text '' -FontSize 8
$script:FaceitCredentialStatusLabel.Dock='None'
$script:FaceitCredentialStatusLabel.Location=New-Object System.Drawing.Point(16,133);$script:FaceitCredentialStatusLabel.Size=New-Object System.Drawing.Size(740,22)
$script:FaceitSaveCredentialButton=New-Object System.Windows.Forms.Button
$script:FaceitSaveCredentialButton.Text='Save + Sync Encrypted'
$script:FaceitSaveCredentialButton.Location=New-Object System.Drawing.Point(16,166);$script:FaceitSaveCredentialButton.Size=New-Object System.Drawing.Size(185,34)
Style-CafeDashboardButton -Button $script:FaceitSaveCredentialButton -Primary
$script:FaceitDeleteCredentialButton=New-Object System.Windows.Forms.Button
$script:FaceitDeleteCredentialButton.Text='Delete Credential'
$script:FaceitDeleteCredentialButton.Location=New-Object System.Drawing.Point(210,166);$script:FaceitDeleteCredentialButton.Size=New-Object System.Drawing.Size(150,34)
Style-CafeDashboardButton -Button $script:FaceitDeleteCredentialButton
$script:FaceitSyncCredentialButton=New-Object System.Windows.Forms.Button
$script:FaceitSyncCredentialButton.Text='Sync Repository'
$script:FaceitSyncCredentialButton.Location=New-Object System.Drawing.Point(370,166);$script:FaceitSyncCredentialButton.Size=New-Object System.Drawing.Size(150,34)
Style-CafeDashboardButton -Button $script:FaceitSyncCredentialButton
$credentialGroup.Controls.Add($profileLabel);$credentialGroup.Controls.Add($script:FaceitCredentialProfileCombo)
$credentialGroup.Controls.Add($loginLabel);$credentialGroup.Controls.Add($script:FaceitLoginInput)
$credentialGroup.Controls.Add($passwordLabel);$credentialGroup.Controls.Add($script:FaceitPasswordInput)
$credentialGroup.Controls.Add($script:FaceitCredentialStatusLabel);$credentialGroup.Controls.Add($script:FaceitSaveCredentialButton)
$credentialGroup.Controls.Add($script:FaceitDeleteCredentialButton);$credentialGroup.Controls.Add($script:FaceitSyncCredentialButton)
$settingsScroll.Controls.Add($credentialGroup)
$runtimeGroup=New-Object System.Windows.Forms.GroupBox
$runtimeGroup.Text='Portable AutoHotkey v2'
$runtimeGroup.Width=790;$runtimeGroup.Height=126
$runtimeGroup.ForeColor=$script:DashboardPalette.Text
$runtimeGroup.BackColor=$script:DashboardPalette.Surface
$script:FaceitRuntimeStatusLabel=New-CafeLabel -Text '' -FontSize 9
$script:FaceitRuntimeStatusLabel.Dock='None'
$script:FaceitRuntimeStatusLabel.Location=New-Object System.Drawing.Point(16,66);$script:FaceitRuntimeStatusLabel.Size=New-Object System.Drawing.Size(740,42)
$script:FaceitRuntimeButton=New-Object System.Windows.Forms.Button
$script:FaceitRuntimeButton.Text='Download + Verify Portable Runtime'
$script:FaceitRuntimeButton.Location=New-Object System.Drawing.Point(470,22);$script:FaceitRuntimeButton.Size=New-Object System.Drawing.Size(270,34)
Style-CafeDashboardButton -Button $script:FaceitRuntimeButton
$runtimeGroup.Controls.Add($script:FaceitRuntimeStatusLabel);$runtimeGroup.Controls.Add($script:FaceitRuntimeButton)
$settingsScroll.Controls.Add($runtimeGroup)
$settingsNote=New-CafeLabel -Text 'Credentials are encrypted by CafeLauncher using Windows DPAPI for this Windows user. Only encrypted records are synced to the private repository. GitHub authentication must already be configured for Git.' -FontSize 8
$settingsNote.Width=770;$settingsNote.Height=46;$settingsNote.ForeColor=$script:DashboardPalette.Muted
$settingsScroll.Controls.Add($settingsNote)
$script:FaceitEnvironmentCombo.Add_SelectedIndexChanged({Save-FaceitSettingsFromUi})
$script:FaceitAutomationEnabledCheck.Add_CheckedChanged({Save-FaceitSettingsFromUi})
$script:FaceitWebsiteAutoLoginCheck.Add_CheckedChanged({Save-FaceitSettingsFromUi})
$script:FaceitAntiCheatAutoLoginCheck.Add_CheckedChanged({Save-FaceitSettingsFromUi})
$script:FaceitCredentialProfileCombo.Add_SelectedIndexChanged({
    $script:FaceitExpectedNameInput.Text=Get-FaceitExpectedAccount -ProfileName ([string]$script:FaceitCredentialProfileCombo.SelectedItem)
    Update-FaceitCredentialStatus
})
$script:FaceitSaveExpectedNameButton.Add_Click({
    $profile=[string]$script:FaceitCredentialProfileCombo.SelectedItem
    if(-not $script:GamingProfiles.Contains($profile)){return}
    $name=$script:FaceitExpectedNameInput.Text.Trim()
    if($name -cnotmatch '^[A-Za-z0-9_-]{0,32}$'){
        $script:FaceitCredentialStatusLabel.Text='Use letters, numbers, underscores, or hyphens in the FACEIT name.'
        return
    }
    if(-not $script:FaceitDeviceSettings['FaceitAccountNames']){$script:FaceitDeviceSettings['FaceitAccountNames']=@{}}
    $names=$script:FaceitDeviceSettings['FaceitAccountNames']
    $hadName=$names.ContainsKey($profile)
    $previousName=$names[$profile]
    try{
        $names[$profile]=$name
        Save-FaceitDeviceSettings
        $script:FaceitExpectedNameInput.Text=$name
        $script:FaceitCredentialStatusLabel.Text=if($name){"Saved FACEIT name for ${profile}: $name"}else{"Automatic Anti-Cheat account selection is off for $profile."}
    }catch{
        if($hadName){$names[$profile]=$previousName}else{$names.Remove($profile)}
        $script:FaceitCredentialStatusLabel.Text='Could not save the FACEIT name. Try again.'
    }
})
$script:FaceitSaveCredentialButton.Add_Click({
    $profileName=[string]$script:FaceitCredentialProfileCombo.SelectedItem
    $password=[string]$script:FaceitPasswordInput.Text
    try{
        Save-FaceitCredentialRecord -ProfileName $profileName -Login ([string]$script:FaceitLoginInput.Text) -Password $password
        $password='';$script:FaceitPasswordInput.Clear();$script:FaceitLoginInput.Clear()
        if(Invoke-FaceitSettingsCredentialSync){Update-FaceitCredentialStatus}
        else{
            $script:FaceitCredentialStatusLabel.Text=('SYNC FAILED — '+$profileName+': encrypted copy is saved on this PC; retry Sync Repository.')
            $script:FaceitCredentialStatusLabel.ForeColor=[System.Drawing.Color]::FromArgb(240,190,90)
        }
    }catch{
        $password='';$script:FaceitPasswordInput.Clear()
        [void][System.Windows.Forms.MessageBox]::Show('CafeLauncher could not encrypt and save the credential. Check the selected profile and try again. Secret values were not logged.','CafeLauncher FACEIT','OK','Warning')
    }
})
$script:FaceitDeleteCredentialButton.Add_Click({
    $profileName=[string]$script:FaceitCredentialProfileCombo.SelectedItem
    if([System.Windows.Forms.MessageBox]::Show(('Remove the current FACEIT credential for '+$profileName+' and queue deletion from the private repository? Older encrypted versions may remain in Git history.'),'CafeLauncher FACEIT','YesNo','Warning') -ne [System.Windows.Forms.DialogResult]::Yes){return}
    try{
        Remove-FaceitCredentialRecord -ProfileName $profileName
        if(Invoke-FaceitSettingsCredentialSync){Update-FaceitCredentialStatus}
        else{$script:FaceitCredentialStatusLabel.Text=('DELETE PENDING — '+$profileName+': click Sync Repository to finish removing it.')}
    }
    catch{[void][System.Windows.Forms.MessageBox]::Show('The local encrypted credential could not be removed.','CafeLauncher FACEIT','OK','Warning')}
})
$script:FaceitSyncCredentialButton.Add_Click({if(Invoke-FaceitSettingsCredentialSync -ImportRemote){Update-FaceitCredentialStatus}})
$script:FaceitRuntimeButton.Add_Click({
    $script:FaceitRuntimeStatusLabel.Text='Downloading official portable runtime and verifying SHA-256…'
    $script:FaceitSettingsTab.Refresh()
    try{
        $null=Install-FaceitPortableRuntime
        Update-FaceitRuntimeStatus
        [void][System.Windows.Forms.MessageBox]::Show("Portable AutoHotkey v$script:FaceitRuntimeVersion is verified and ready.`n`nNext: choose FabMode or another profile on the main screen, then click FACEIT Matchmaking or FACEIT Anti-Cheat. Follow FACEIT's official login prompts. CAPTCHA and 2FA must be completed manually.",'FACEIT Runtime Ready','OK','Information')
    }catch{
        $script:FaceitRuntimeStatusLabel.Text='NOT READY — Runtime verification failed. No unverified helper will be used.'
        $script:FaceitRuntimeStatusLabel.ForeColor=[System.Drawing.Color]::FromArgb(235,120,120)
        [void][System.Windows.Forms.MessageBox]::Show('Portable AutoHotkey setup failed. Check the network and official checksum source, then retry.','CafeLauncher FACEIT','OK','Warning')
    }
})
$tabs.Add_Selecting({param($s,$e)if($e.TabPage -eq $script:FaceitSettingsTab){$e.Cancel=$true;try{Update-FaceitSettingsPanel;$e.Cancel=$false}catch{Write-Log 'Settings check failed.' 'WARN'}}})
$dashGrid=New-Object System.Windows.Forms.TableLayoutPanel
$dashGrid.Dock='Fill'
$dashGrid.BackColor=$script:DashboardPalette.Background
$dashGrid.ColumnCount=2
$dashGrid.Padding=New-Object System.Windows.Forms.Padding(8)
[void]$dashGrid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',57)))
[void]$dashGrid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',43)))
$dashboard.Controls.Add($dashGrid)
$profilesGrid=New-Object System.Windows.Forms.TableLayoutPanel
$profilesGrid.Dock='Fill'
$profilesGrid.BackColor=$script:DashboardPalette.Background
$profilesGrid.RowCount=7
$profilesGrid.ColumnCount=1
[void]$profilesGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',45)))
for($i=1;$i -le 5;$i++){[void]$profilesGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',20)))}
[void]$profilesGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',42)))
$script:ProfileDashboardPageSize=5
$script:ProfileDashboardPage=0
$script:ProfileDashboardCards=[ordered]@{}
$script:ProfileDashboardTimers=@{}
$script:ProfileDashboardHeading=New-CafeLabel -Text 'NEW? Capture CS2 settings into a profile  |  Apply, Play, Graphics, Edit' -Strong
$script:ProfileDashboardHeading.ForeColor=$script:DashboardPalette.Text
$profilesGrid.Controls.Add($script:ProfileDashboardHeading,0,0)
$script:ProfileDashboardPager=New-Object System.Windows.Forms.TableLayoutPanel
$script:ProfileDashboardPager.Dock='Fill'
$script:ProfileDashboardPager.ColumnCount=3
$script:ProfileDashboardPager.RowCount=1
[void]$script:ProfileDashboardPager.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute',92)))
[void]$script:ProfileDashboardPager.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',100)))
[void]$script:ProfileDashboardPager.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute',92)))
$script:ProfileDashboardPrevious=New-Object System.Windows.Forms.Button
$script:ProfileDashboardPrevious.Text='Previous'
Style-CafeDashboardButton -Button $script:ProfileDashboardPrevious
$script:ProfileDashboardPrevious.Dock='Fill'
$script:ProfileDashboardPrevious.Add_Click({Set-ProfileDashboardPage -PageIndex ($script:ProfileDashboardPage-1)})
$script:ProfileDashboardPageLabel=New-CafeLabel -Text 'Page 1 of 1' -FontSize 9
$script:ProfileDashboardPageLabel.TextAlign='MiddleCenter'
$script:ProfileDashboardNext=New-Object System.Windows.Forms.Button
$script:ProfileDashboardNext.Text='Next'
Style-CafeDashboardButton -Button $script:ProfileDashboardNext
$script:ProfileDashboardNext.Dock='Fill'
$script:ProfileDashboardNext.Add_Click({Set-ProfileDashboardPage -PageIndex ($script:ProfileDashboardPage+1)})
$script:ProfileDashboardPager.Controls.Add($script:ProfileDashboardPrevious,0,0)
$script:ProfileDashboardPager.Controls.Add($script:ProfileDashboardPageLabel,1,0)
$script:ProfileDashboardPager.Controls.Add($script:ProfileDashboardNext,2,0)
$profilesGrid.Controls.Add($script:ProfileDashboardPager,0,6)
$dashGrid.Controls.Add($profilesGrid,0,0)

$rightGrid=New-Object System.Windows.Forms.TableLayoutPanel
$rightGrid.Dock='Fill'
$rightGrid.BackColor=$script:DashboardPalette.Background
$rightGrid.ColumnCount=1
$rightGrid.RowCount=5
$rightGrid.Padding=New-Object System.Windows.Forms.Padding(10)
foreach($size in @(38,48,130,55)){
    [void]$rightGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',$size)))
}
[void]$rightGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
$dashGrid.Controls.Add($rightGrid,1,0)
$rightGrid.Controls.Add((New-CafeLabel -Text 'SELECTED PROFILE' -Strong),0,0)
$script:SelectedProfileTitle=New-CafeLabel -Text 'FabMode' -FontSize 22 -Strong
$script:SelectedProfileTitle.ForeColor=$script:DashboardPalette.Text
$rightGrid.Controls.Add($script:SelectedProfileTitle,0,1)
$script:SelectedProfileDetails=New-CafeLabel -Text '' -FontSize 11
$script:SelectedProfileDetails.ForeColor=$script:DashboardPalette.Text
$script:SelectedProfileDetails.BackColor=$script:DashboardPalette.Surface
$script:SelectedProfileDetails.Padding=New-Object System.Windows.Forms.Padding(14)
$selectedDetailsControl=$script:SelectedProfileDetails
$script:SelectedProfileDetails.Add_SizeChanged({Update-CafeDashboardRoundedRegion -Control $selectedDetailsControl -Radius 9}.GetNewClosure())
$script:SelectedProfileDetails.BorderStyle='None'
$rightGrid.Controls.Add($script:SelectedProfileDetails,0,2)
$script:SelectedProfileHint=New-CafeLabel -Text 'Graphics is separate from profile Apply.' -FontSize 9
$script:SelectedProfileHint.ForeColor=$script:DashboardPalette.Muted
$rightGrid.Controls.Add($script:SelectedProfileHint,0,3)

$toolsGrid=New-Object System.Windows.Forms.TableLayoutPanel
$toolsGrid.Dock='Fill'
$toolsGrid.RowCount=2
$toolsGrid.ColumnCount=1
$toolsGrid.Padding=New-Object System.Windows.Forms.Padding(16)
[void]$toolsGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',54)))
[void]$toolsGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
$toolsGrid.Controls.Add((New-CafeLabel -Text 'TOOLS & APPLICATIONS   |   Separate from profiles' -FontSize 13 -Strong),0,0)
$utilities.Controls.Add($toolsGrid)
$toolsFlow=New-Object System.Windows.Forms.FlowLayoutPanel
$toolsFlow.Dock='Fill'
$toolsFlow.AutoScroll=$true
$toolsFlow.WrapContents=$true
$toolsGrid.Controls.Add($toolsFlow,0,1)
Complete-CafeTimingOperation -Id $script:DashboardLayoutTimingId -Outcome 'Success'

$script:DashboardHelpersTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Dashboard helper setup' -Group Startup
function New-Tile {
    param([string]$Text,[int]$Index,[scriptblock]$Action,[switch]$Primary,[string]$EditProfile='')
    $button=New-Object System.Windows.Forms.Button
    $button.Text=if($EditProfile){"1.Apply $Text"}else{$Text}
    Style-CafeButton -Button $button -Primary:$Primary
    $actionToRun=$Action
    if($EditProfile){
        $selectedProfile=$EditProfile
        $card=New-Object System.Windows.Forms.TableLayoutPanel
        $card.Dock='Fill'
        $card.ColumnCount=7
        $card.RowCount=1
        $profileColor=$script:DashboardPalette.RowBorder
        $card.BackColor=$profileColor
        $card.Padding=New-Object System.Windows.Forms.Padding(2)
        $card.Tag=$selectedProfile
        $card.Margin=New-Object System.Windows.Forms.Padding(3)
        $roundedCard=$card
        $card.Add_SizeChanged({Update-CafeDashboardRoundedRegion -Control $roundedCard -Radius 9}.GetNewClosure())
        foreach($pct in @(24,20,20)){[void]$card.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',$pct)))}
        [void]$card.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute',12)))
        foreach($pct in @(14,22)){[void]$card.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',$pct)))}
        [void]$card.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute',106)))
        $button.Dock='Fill'
        Style-CafeDashboardButton -Button $button -Primary
        $button.Add_Click({
            Update-SelectedProfileCard -Name $selectedProfile
            Write-Log ('Clicked: Apply '+$selectedProfile)
            try { & $actionToRun; Update-SelectedProfileCard -Name $selectedProfile }
            catch { Write-Log ('Profile '+$selectedProfile+' failed: '+$_.Exception.Message) 'ERROR' }
        }.GetNewClosure())
        $card.Controls.Add($button,0,0)
        $play=New-Object System.Windows.Forms.Button
        $play.Text='3.Play + Settings'
        Style-CafeDashboardButton -Button $play
        $play.Dock='Fill'
        $play.Add_Click({
            Update-SelectedProfileCard -Name $selectedProfile
            try { Start-CS2WithProfileCfg -ProfileName $selectedProfile; Update-SelectedProfileCard -Name $selectedProfile }
            catch{Write-Log ('Play + Exec failed for '+$selectedProfile+': '+$_.Exception.Message) 'ERROR'}
        }.GetNewClosure())
        $card.Controls.Add($play,2,0)
        $graphics=New-Object System.Windows.Forms.Button
        $graphics.Text='2.Game Graphics'
        Style-CafeDashboardButton -Button $graphics
        $graphics.Dock='Fill'
        $graphics.Add_Click({
            Update-SelectedProfileCard -Name $selectedProfile
            try { [void](Refresh-SelectedProfileCard -Name $selectedProfile); Invoke-GraphicsOnly -ModeName $selectedProfile }
            catch{Write-Log ('Graphics failed for '+$selectedProfile+': '+$_.Exception.Message) 'ERROR'}
        }.GetNewClosure())
        $card.Controls.Add($graphics,1,0)
        $edit=New-Object System.Windows.Forms.Button
        $edit.Text=[string]([char]0x2699)+' Edit '+$selectedProfile
        Style-CafeDashboardButton -Button $edit
        $edit.Dock='Fill'
        $edit.Add_Click({
            Update-SelectedProfileCard -Name $selectedProfile
            try{
                Show-ProfileEditor -ProfileName $selectedProfile
                Update-SelectedProfileCard -Name $selectedProfile
            }catch{Write-Log ('Editor failed: '+$_.Exception.Message) 'ERROR'}
        }.GetNewClosure())
        $card.Controls.Add($edit,4,0)
        $capture=New-Object System.Windows.Forms.Button
        $capture.Text='Capture CS2'
        Style-CafeDashboardButton -Button $capture
        $capture.Dock='Fill'
        $capture.Add_Click({
            try{
                Show-ProfileEditor -ProfileName $selectedProfile -CaptureOnOpen
                Update-SelectedProfileCard -Name $selectedProfile
            }catch{Write-Log ('Capture shortcut failed for '+$selectedProfile+': '+$_.Exception.Message) 'ERROR'}
        }.GetNewClosure())
        $card.Controls.Add($capture,5,0)
        $logfc=New-Object System.Windows.Forms.Button
        $logfc.Text='logfc'
        $logfc.Tag=$selectedProfile
        Style-CafeDashboardButton -Button $logfc
        $logfc.Dock='Fill'
        $logfc.Add_Click({param($sender,$eventArgs) Start-FaceitLogfc -ProfileName ([string]$sender.Tag) -Button $sender})
        $card.Controls.Add($logfc,6,0)
        $rowHover=New-Object System.Windows.Forms.Timer
        $rowHover.Interval=80
        $rowHover.Add_Tick({
            if($card.IsDisposed){$rowHover.Stop();$rowHover.Dispose();return}
            $pointer=$card.PointToClient([System.Windows.Forms.Cursor]::Position)
            $inside=$card.ClientRectangle.Contains($pointer)
            $dashboardInteractive=$script:DashboardWindowActive -and $form.Visible -and ($tabs.SelectedTab -eq $dashboard)
            $desired=if($dashboardInteractive -and $inside){$script:DashboardPalette.RowBorderHover}else{$profileColor}
            if($card.BackColor.ToArgb() -ne $desired.ToArgb()){$card.BackColor=$desired}
        }.GetNewClosure())
        $script:ProfileDashboardTimers[$selectedProfile]=$rowHover
        $script:ProfileDashboardCards[$selectedProfile]=$card
    }else{
        $button.Add_Click({
            Write-Log ('Clicked: '+$this.Text)
            try { & $actionToRun }
            catch {
                Write-Log ('Button error: '+$_.Exception.Message) 'ERROR'
                [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'CafeLauncher','OK','Warning')
            }
        }.GetNewClosure())
        $button.Size=New-Object System.Drawing.Size(198,58)
        $toolsFlow.Controls.Add($button)
    }
}

function Set-ProfileDashboardPage {
    param([int]$PageIndex)
    $profileNames=@($script:ProfileDashboardCards.Keys)
    $pageCount=[math]::Max(1,[int][math]::Ceiling($profileNames.Count/[double]$script:ProfileDashboardPageSize))
    $lastPage=$pageCount-1
    $PageIndex=[math]::Max(0,[math]::Min($PageIndex,$lastPage))
    $script:ProfileDashboardPage=$PageIndex
    $firstIndex=$PageIndex*$script:ProfileDashboardPageSize
    $profilesGrid.SuspendLayout()
    try{
        foreach($timer in $script:ProfileDashboardTimers.Values){$timer.Stop()}
        $profilesGrid.Controls.Clear()
        $profilesGrid.Controls.Add($script:ProfileDashboardHeading,0,0)
        $profilesGrid.Controls.Add($script:ProfileDashboardPager,0,6)
        $visibleCount=[math]::Min($script:ProfileDashboardPageSize,[math]::Max(0,$profileNames.Count-$firstIndex))
        for($offset=0;$offset -lt $visibleCount;$offset++){
            $name=[string]$profileNames[$firstIndex+$offset]
            $profilesGrid.Controls.Add($script:ProfileDashboardCards[$name],0,($offset+1))
            if($script:ProfileDashboardTimers.ContainsKey($name)){$script:ProfileDashboardTimers[$name].Start()}
        }
        $script:ProfileDashboardPageLabel.Text=('Page '+($PageIndex+1)+' of '+$pageCount)
        $script:ProfileDashboardPrevious.Enabled=($PageIndex -gt 0)
        $script:ProfileDashboardNext.Enabled=($PageIndex -lt $lastPage)
    }finally{$profilesGrid.ResumeLayout($true)}
}

function Show-CafeStartupApiTimings {
    $dialog=New-Object System.Windows.Forms.Form
    $dialog.Text='Startup & API Timings'
    $dialog.StartPosition='CenterParent'
    $dialog.Size=New-Object System.Drawing.Size(1040,590)
    $dialog.MinimumSize=New-Object System.Drawing.Size(860,420)
    $dialog.BackColor=$BG
    $dialog.ForeColor=$WHITE
    $layout=New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill'
    $layout.ColumnCount=1
    $layout.RowCount=3
    $layout.Padding=New-Object System.Windows.Forms.Padding(14)
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',64)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',42)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
    $dialog.Controls.Add($layout)
    $header=New-Object System.Windows.Forms.Label
    $header.Dock='Fill'
    $header.ForeColor=$MUTED
    $header.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $header.TextAlign='MiddleLeft'
    $layout.Controls.Add($header,0,0)
    $refresh=New-Object System.Windows.Forms.Button
    $refresh.Text='Refresh timings'
    Style-CafeButton -Button $refresh
    $refresh.Dock='Right'
    $refresh.Width=150
    $layout.Controls.Add($refresh,0,1)
    $list=New-Object System.Windows.Forms.ListView
    $list.Dock='Fill'
    $list.View='Details'
    $list.FullRowSelect=$true
    $list.GridLines=$true
    $list.HideSelection=$false
    $list.BackColor=[System.Drawing.Color]::FromArgb(12,15,20)
    $list.ForeColor=$WHITE
    $list.Font=New-Object System.Drawing.Font('Segoe UI',9)
    foreach($column in @(@('Group',72),@('Type',76),@('Operation',210),@('Host / path',260),@('Start (ms)',90),@('Elapsed (ms)',100),@('Outcome / HTTP',130))){
        [void]$list.Columns.Add([string]$column[0],[int]$column[1])
    }
    $layout.Controls.Add($list,0,2)
    $loadRows={
        $list.BeginUpdate()
        try{
            $list.Items.Clear()
            foreach($entry in [CafeTimingTrace]::Snapshot()){
                $httpText=if($entry.HttpStatus){'HTTP '+$entry.HttpStatus}else{''}
                $outcomeText=[string]$entry.Outcome
                if($httpText){$outcomeText+=' / '+$httpText}
                $item=New-Object System.Windows.Forms.ListViewItem([string]$entry.Group)
                [void]$item.SubItems.Add([string]$entry.Type)
                [void]$item.SubItems.Add([string]$entry.Name)
                [void]$item.SubItems.Add([string]$entry.HostPath)
                [void]$item.SubItems.Add($entry.StartOffsetMs.ToString('N1'))
                [void]$item.SubItems.Add($entry.ElapsedMs.ToString('N1'))
                [void]$item.SubItems.Add($outcomeText)
                [void]$list.Items.Add($item)
            }
            $ready=[CafeTimingTrace]::DashboardReadyMs
            $total=[CafeTimingTrace]::StartupElapsedMs
            $readyText=if($null -eq $ready){'pending'}else{([double]$ready).ToString('N1')+' ms'}
            $state=if([CafeTimingTrace]::StartupIsComplete){'complete'}else{'in progress'}
            $header.Text=('First dashboard paint: '+$readyText+'    |    Startup checks: '+([double]$total).ToString('N1')+' ms ('+$state+')    |    App-observed wait time; overlapping requests are shown individually. Latest 500 operations.')
        }finally{$list.EndUpdate()}
    }.GetNewClosure()
    $refresh.Add_Click($loadRows)
    & $loadRows
    [void]$dialog.ShowDialog($form)
    $dialog.Dispose()
}
Complete-CafeTimingOperation -Id $script:DashboardHelpersTimingId -Outcome 'Success'

$script:DashboardActionTilesTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Dashboard action tiles' -Group Startup
New-Tile "LAUNCH ALL" 0 { Launch-ProfileApps } -Primary
New-Tile "Steam" 1 { Start-DetectedSteam }
New-Tile "Workshop Cleanup" 18 { Show-CafeWorkshopCleanupDialog }
New-Tile "FACEIT Anti-Cheat" 2 {
    Start-CafeFaceitAntiCheatTile
}
New-Tile "FACEIT Matchmaking" 3 { Start-FaceitWebsiteForSelectedProfile }
New-Tile "Spotify" 4 { Open-Spotify }
New-Tile "Logitech G HUB" 5 { Open-GHub }
Complete-CafeTimingOperation -Id $script:DashboardActionTilesTimingId -Outcome 'Success'

$script:DashboardProfileCardsTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Profile card creation' -Group Startup
$profileTileIndex=6
foreach($profileName in @($script:GamingProfiles.Keys)){
    $profileForAction=[string]$profileName
    $profileAction={Invoke-GamingProfile -ProfileName $profileForAction}.GetNewClosure()
    New-Tile $profileForAction $profileTileIndex $profileAction -Primary -EditProfile $profileForAction
    $profileTileIndex++
}
Set-ProfileDashboardPage -PageIndex $script:ProfileDashboardPage
Complete-CafeTimingOperation -Id $script:DashboardProfileCardsTimingId -Outcome 'Success'

$script:DashboardWindowActive=$true
$form.Add_Deactivate({
    $script:DashboardWindowActive=$false
    foreach($profileName in $script:ProfileDashboardCards.Keys){
        $card=$script:ProfileDashboardCards[$profileName]
        if(-not $card.IsDisposed){
            $card.BackColor=$script:DashboardPalette.RowBorder
        }
    }
})
$form.Add_Activated({$script:DashboardWindowActive=$true})

$script:DashboardToolsTilesTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Tools & Apps tiles' -Group Startup
New-Tile "Mouse Pointer Options" 11 { Open-MousePointerOptions }
New-Tile "NVIDIA Control Panel" 12 { Open-NvidiaControlPanel }
New-Tile "Detect PC" 15 { Show-PCDiagnostics }
New-Tile "Check for Updates" 16 { Check-CafeLauncherUpdates -Manual -Window $form }
New-Tile "Exit" 17 { $form.Close() }
New-Tile "Startup & API Timings" 19 { Show-CafeStartupApiTimings }
Complete-CafeTimingOperation -Id $script:DashboardToolsTilesTimingId -Outcome 'Success'
$script:DashboardDpiControlsTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Manual DPI controls' -Group Startup
$manualDpiPanel=New-Object System.Windows.Forms.Panel
$manualDpiPanel.Size=New-Object System.Drawing.Size(198,58)
$manualDpiPanel.Margin=New-Object System.Windows.Forms.Padding(3)
$manualDpiPanel.BackColor=$PANEL

$manualDpiLabel=New-Object System.Windows.Forms.Label
$manualDpiLabel.Text='DPI (100 - 25600)'
$manualDpiLabel.Location=New-Object System.Drawing.Point(10,3)
$manualDpiLabel.Size=New-Object System.Drawing.Size(178,16)
$manualDpiLabel.Font=New-Object System.Drawing.Font('Segoe UI',8)
$manualDpiLabel.ForeColor=$WHITE
$manualDpiPanel.Controls.Add($manualDpiLabel)

$script:ManualDpiInput=New-Object System.Windows.Forms.TextBox
$script:ManualDpiInput.Text=''
$script:ManualDpiInput.Location=New-Object System.Drawing.Point(10,26)
$script:ManualDpiInput.Size=New-Object System.Drawing.Size(54,24)
$script:ManualDpiInput.MaxLength=5
$script:ManualDpiInput.Font=New-Object System.Drawing.Font('Segoe UI',9)
$script:ManualDpiInput.ForeColor=$WHITE
$script:ManualDpiInput.BackColor=$BG
$manualDpiPanel.Controls.Add($script:ManualDpiInput)

$script:ManualDpiChangeButton=New-Object System.Windows.Forms.Button
$script:ManualDpiChangeButton.Text='Change DPI'
$script:ManualDpiChangeButton.Location=New-Object System.Drawing.Point(72,22)
$script:ManualDpiChangeButton.Size=New-Object System.Drawing.Size(116,30)
$script:ManualDpiChangeButton.Font=New-Object System.Drawing.Font('Segoe UI',8,[System.Drawing.FontStyle]::Bold)
$script:ManualDpiChangeButton.FlatStyle='Flat'
$script:ManualDpiChangeButton.FlatAppearance.BorderSize=0
$script:ManualDpiChangeButton.BackColor=$BLUE
$script:ManualDpiChangeButton.ForeColor=$WHITE
$script:ManualDpiChangeButton.Cursor=[System.Windows.Forms.Cursors]::Hand
$script:ManualDpiChangeButton.Add_Click({
    try {
        $dpi=ConvertTo-ManualLogitechDPI -Text $script:ManualDpiInput.Text
        Write-Log ('Clicked: Change DPI ('+$dpi+')')
        Invoke-LogitechDpiButton -DPI $dpi
    } catch {
        Write-Log ('Invalid custom Logitech DPI: '+$_.Exception.Message) 'ERROR'
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Change DPI','OK','Warning')
        $script:ManualDpiInput.Focus()
        $script:ManualDpiInput.SelectAll()
    }
})
$manualDpiPanel.Controls.Add($script:ManualDpiChangeButton)
$script:ManualDpiInput.Add_KeyDown({
    param($sender,$eventArgs)
    if($eventArgs.KeyCode -eq [System.Windows.Forms.Keys]::Enter){
        $eventArgs.SuppressKeyPress=$true
        $script:ManualDpiChangeButton.PerformClick()
    }
})
$toolsFlow.Controls.Add($manualDpiPanel)
Complete-CafeTimingOperation -Id $script:DashboardDpiControlsTimingId -Outcome 'Success'
# New-Tile "Set DPI 800 (Onboard)" 19


$script:DashboardLogControlsTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'LIVE LOGS controls' -Group Startup
$logPane=New-Object System.Windows.Forms.TableLayoutPanel
$logPane.Dock='Fill'
$logPane.ColumnCount=4
$logPane.RowCount=2
$logPane.BackColor=$script:DashboardPalette.Panel
$logPane.Margin=New-Object System.Windows.Forms.Padding(15,0,15,0)
$roundedLogPane=$logPane
$logPane.Add_SizeChanged({Update-CafeDashboardRoundedRegion -Control $roundedLogPane -Radius 10}.GetNewClosure())
[void]$logPane.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent',100)))
[void]$logPane.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute',110)))
[void]$logPane.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute',110)))
[void]$logPane.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute',110)))
[void]$logPane.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',42)))
[void]$logPane.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
$root.Controls.Add($logPane,0,2)
$statusLine=New-CafeLabel -Text 'Ready - check logs for detailed operation results.' -FontSize 9
$statusLine.ForeColor=$script:DashboardPalette.Muted
$script:StatusLine=$statusLine
$logPane.Controls.Add($statusLine,0,0)
$logToggle=New-Object System.Windows.Forms.Button
$logToggle.Text='Show Logs'
Style-CafeDashboardButton -Button $logToggle
$logToggle.Dock='Fill'
$logPane.Controls.Add($logToggle,1,0)
$clearLogs=New-Object System.Windows.Forms.Button
$clearLogs.Text='Clear Logs'
Style-CafeDashboardButton -Button $clearLogs
$clearLogs.Dock='Fill'
$logPane.Controls.Add($clearLogs,2,0)
$sendLogs=New-Object System.Windows.Forms.Button
$sendLogs.Text='Send Logs'
Style-CafeDashboardButton -Button $sendLogs
$sendLogs.Dock='Fill'
$logPane.Controls.Add($sendLogs,3,0)
$script:ClearLogsButton=$clearLogs
$script:LogBox=New-Object System.Windows.Forms.RichTextBox
$script:LogBox.Dock='Fill'
$script:LogBox.Multiline=$true
$script:LogBox.ReadOnly=$true
$script:LogBox.BorderStyle=[System.Windows.Forms.BorderStyle]::FixedSingle
$script:LogBox.DetectUrls=$false
$script:LogBox.ScrollBars=[System.Windows.Forms.RichTextBoxScrollBars]::Both
$script:LogBox.WordWrap=$false
$script:LogBox.BackColor=$script:DashboardPalette.LogBackground
$script:LogBox.ForeColor=$script:DashboardPalette.LogText
$script:LogBox.Font=New-Object System.Drawing.Font('Consolas',9)
$script:LogBaseColor=$script:LogBox.ForeColor
$script:LogBaseFont=$script:LogBox.Font
$script:LogBoldFont=New-Object System.Drawing.Font($script:LogBox.Font,[System.Drawing.FontStyle]::Bold)
$script:LiveLogHydrationTimer=New-Object System.Windows.Forms.Timer
$script:LiveLogHydrationTimer.Interval=15
$script:LiveLogHydrationTimer.Add_Tick({
    if(-not $script:LogBox -or $script:LogBox.IsDisposed){$script:LiveLogHydrationTimer.Stop();return}
    try{
        $worker=$script:LiveLogHydrationWorker
        if($worker){
            if($worker.IsBusy){return}
            $script:LiveLogHydrationWorker=$null
            if($form -and $form.IsDisposed){
                $script:LiveLogHydrating=$false
                if($script:LiveLogHydrationTimingId){Complete-CafeTimingOperation -Id $script:LiveLogHydrationTimingId -Outcome 'Canceled';$script:LiveLogHydrationTimingId=0}
                $script:LiveLogHydrationTimer.Stop();return
            }
            if($worker.ErrorText){
                [System.Threading.Monitor]::Enter($script:LogFileSyncRoot)
                try{$script:LiveLogPendingEntries.Clear();$script:LiveLogHydrating=$false}
                finally{[System.Threading.Monitor]::Exit($script:LogFileSyncRoot)}
                $script:LogBox.Clear()
                if($script:ClearLogsButton -and -not $script:ClearLogsButton.IsDisposed){$script:ClearLogsButton.Enabled=$true}
                if($script:StatusLine -and -not $script:StatusLine.IsDisposed){$script:StatusLine.Text='Could not load log history; hide and reopen Show Logs to retry.'}
                if($script:LiveLogHydrationTimingId){Complete-CafeTimingOperation -Id $script:LiveLogHydrationTimingId -Outcome 'Failed';$script:LiveLogHydrationTimingId=0}
                Write-Log ('Retained log load failed: '+$worker.ErrorText) 'WARN'
                $script:LiveLogHydrationTimer.Stop();return
            }
            $script:LiveLogHydrationEntries=[string[]]$worker.Entries
            $script:LiveLogHydrationIndex=0
            if($script:LiveLogHydrationEntries.Count -eq 0){Complete-LiveLogHistoryHydration;return}
        }
        $processed=0
        while($script:LiveLogHydrationIndex -lt $script:LiveLogHydrationEntries.Count -and $processed -lt 15){
            Add-LiveLogLine -Line $script:LiveLogHydrationEntries[$script:LiveLogHydrationIndex] -NoScroll
            $script:LiveLogHydrationIndex++
            $processed++
        }
        if($processed -gt 0){$script:LogBox.SelectionStart=$script:LogBox.TextLength;$script:LogBox.SelectionLength=0;$script:LogBox.ScrollToCaret()}
        if($script:LiveLogHydrationIndex -ge $script:LiveLogHydrationEntries.Count){Complete-LiveLogHistoryHydration}
    }catch{
        $script:LiveLogHydrationTimer.Stop()
        [System.Threading.Monitor]::Enter($script:LogFileSyncRoot)
        try{$script:LiveLogPendingEntries.Clear();$script:LiveLogHydrating=$false}
        finally{[System.Threading.Monitor]::Exit($script:LogFileSyncRoot)}
        if($script:ClearLogsButton -and -not $script:ClearLogsButton.IsDisposed){$script:ClearLogsButton.Enabled=$true}
        if($script:StatusLine -and -not $script:StatusLine.IsDisposed){$script:StatusLine.Text='Could not display log history; hide and reopen Show Logs to retry.'}
        if($script:LiveLogHydrationTimingId){Complete-CafeTimingOperation -Id $script:LiveLogHydrationTimingId -Outcome 'Failed';$script:LiveLogHydrationTimingId=0}
        Write-Log ('Retained log display failed: '+$_.Exception.Message) 'WARN'
    }
})
$logContextMenu=New-Object System.Windows.Forms.ContextMenuStrip
$copyLogSelection=New-Object System.Windows.Forms.ToolStripMenuItem('Copy')
$copyLogSelection.Add_Click({
    if($script:LogBox -and -not $script:LogBox.IsDisposed -and $script:LogBox.SelectionLength -gt 0){
        $script:LogBox.Copy()
    }
})
$logContextMenu.Items.Add($copyLogSelection) | Out-Null
$logContextMenu.Add_Opening({
    $copyLogSelection.Enabled=($script:LogBox -and -not $script:LogBox.IsDisposed -and $script:LogBox.SelectionLength -gt 0)
})
$script:LogBox.ContextMenuStrip=$logContextMenu
$logPane.Controls.Add($script:LogBox,0,1)
$logPane.SetColumnSpan($script:LogBox,4)
$script:LogBox.Visible=$false
$script:LogsExpanded=$false
$script:LiveRemoteLogTimer=New-Object Windows.Forms.Timer
$script:LiveRemoteLogTimer.Interval=1000
$script:LiveRemoteLogTimer.Add_Tick({
    if(-not $script:LiveLogHydrated -or $script:FaceitDeviceSettings.Environment -cne 'HomePC' -or
       -not $script:LogBox -or $script:LogBox.IsDisposed -or -not $script:LogBox.Visible){return}
    $stream=$null
    try{
        $share=[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
        $stream=[IO.File]::Open($script:LogPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,$share)
        if($stream.Length -lt $script:LiveRemoteLogOffset){$script:LiveRemoteLogOffset=0}
        if($stream.Length -eq $script:LiveRemoteLogOffset){return}
        $stream.Position=$script:LiveRemoteLogOffset
        $bytes=New-Object byte[] ([int][Math]::Min(32768,($stream.Length-$stream.Position)))
        if($bytes.Length -eq 0){return}
        $read=$stream.Read($bytes,0,$bytes.Length)
        if($read -eq 0){return}
        $last=[Array]::LastIndexOf($bytes,[byte]10,($read-1),$read)
        if($last -lt 0){
            if($read -eq 32768){$script:LiveRemoteLogOffset+=$read}
            return
        }
        $script:LiveRemoteLogOffset+=$last+1
        foreach($line in ([Text.Encoding]::UTF8.GetString($bytes,0,($last+1)) -split '\r?\n')){
            if($line -cmatch '^\d{2}:\d{2}:\d{2} \[remote\] '){Add-LiveLogLine -Line $line}
        }
    }catch [IO.IOException]{}catch [UnauthorizedAccessException]{}
    finally{if($stream){$stream.Dispose()}}
})

$logToggle.Add_Click({
    $script:LogsExpanded= -not $script:LogsExpanded
    $root.RowStyles[2].Height=if($script:LogsExpanded){185}else{44}
    $script:LogBox.Visible=$script:LogsExpanded
    $logToggle.Text=if($script:LogsExpanded){'Hide Logs'}else{'Show Logs'}
    if($script:LogsExpanded){Initialize-LiveLogHistory;$script:LiveRemoteLogTimer.Start()}else{$script:LiveRemoteLogTimer.Stop()}
})
$clearLogs.Add_Click({
    if($script:LogBox){$script:LogBox.Clear()}
    [System.Threading.Monitor]::Enter($script:LogFileSyncRoot)
    try{try{Set-Content -LiteralPath $script:LogPath -Value '' -Encoding UTF8}catch{}}
    finally{[System.Threading.Monitor]::Exit($script:LogFileSyncRoot)}
    $script:LiveRemoteLogOffset=0
    Write-Log 'Logs cleared.'
})
$sendLogs.Add_Click({
    if($script:SentryLogWorker -and $script:SentryLogWorker.IsBusy){return}
    if([string]::IsNullOrWhiteSpace($script:SentryDsn)){
        Write-Log 'Send Logs is not configured: add the Sentry project DSN to cafe.bat.' 'ERROR'
        $null=[System.Windows.Forms.MessageBox]::Show('Send Logs needs the CafeLauncher Sentry project DSN.','Send Logs','OK','Warning')
        return
    }
    try{
        $sendLogs.Enabled=$false
        Write-Log 'Sending CafeLauncher.log to Sentry...' 'INFO'
        $script:SentryLogWorker=New-CafeSentryLogWorker
        $script:SentryLogWorker.Add_RunWorkerCompleted({
            $sendLogs.Enabled=$true
            $worker=$script:SentryLogWorker
            $script:SentryLogWorker=$null
            if($worker.ErrorText){
                Write-Log ('Send Logs failed: '+$worker.ErrorText) 'ERROR'
                if(-not $form.IsDisposed){$null=[System.Windows.Forms.MessageBox]::Show($worker.ErrorText,'Send Logs Failed','OK','Error')}
            }elseif($worker.ReportId){
                Write-Log ('Logs sent to Sentry. Report ID: '+$worker.ReportId) 'RESULT'
                if(-not $form.IsDisposed){$null=[System.Windows.Forms.MessageBox]::Show(('Logs sent. Report ID: '+$worker.ReportId),'Send Logs','OK','Information')}
            }else{
                Write-Log 'Send Logs failed without a report ID.' 'ERROR'
                if(-not $form.IsDisposed){$null=[System.Windows.Forms.MessageBox]::Show('The report was not accepted. Try again.','Send Logs Failed','OK','Error')}
            }
            $worker.Dispose()
        })
        $script:SentryLogWorker.RunWorkerAsync()
    }catch{
        $sendLogs.Enabled=$true
        $script:SentryLogWorker=$null
        Write-Log ('Send Logs could not start: '+$_.Exception.Message) 'ERROR'
        $null=[System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Send Logs Failed','OK','Error')
    }
})
Complete-CafeTimingOperation -Id $script:DashboardLogControlsTimingId -Outcome 'Success'
Write-Log ('CafeLauncher dashboard ready. Log file: '+$script:LogPath)
$script:ProfileRefreshStatus['FabMode']='Checking'
Update-SelectedProfileCard -Name 'FabMode'
function Start-CafeInitialProfileRefresh {
    $script:InitialProfileRefreshTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Initial selected profile refresh' -Group Startup
    if($script:PendingSync['FabMode']){Set-CafeCloudReadSourceDisplay LocalPending;Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId;Complete-CafeStartupPart $true;return}
    $script:StartupProfileToken=Get-CafeStartupProfileToken
    $script:StartupProfileInvalid=$false
    try{
        $definitions=$(foreach($name in @('Get-CafeHttpBytes','ConvertFrom-CafeCloudJson','Assert-CafeCloudSnapshot','ConvertTo-CafeGraphicsPreset','Get-CafeCS2CfgSensitivity','ConvertTo-CafeCS2Sensitivity','Get-CafeBackendSnapshotData','Get-CafeMirrorSnapshotData')){
            'function '+$name+' {'+(Get-Command $name -CommandType Function).Definition+'}'
        }) -join [Environment]::NewLine
        $script:StartupProfileJob=Start-Job -ScriptBlock {
            param($defs,$cfg,$scale,$backend,$mirror)
            $ErrorActionPreference='Stop'
            $script:GamingProfiles=@{FabMode=@{ConfigFile=$cfg;ScalingMode=$scale}}
            $script:BackendBaseUrl=$backend;$script:MirrorRawBase=$mirror
            . ([scriptblock]::Create($defs))
            try{Get-CafeBackendSnapshotData 'FabMode'}catch{Get-CafeMirrorSnapshotData 'FabMode'}
        } -ArgumentList $definitions,$script:GamingProfiles['FabMode'].ConfigFile,$script:GamingProfiles['FabMode'].ScalingMode,$script:BackendBaseUrl,$script:MirrorRawBase
        $script:StartupProfileTimer=New-Object System.Windows.Forms.Timer
        $script:StartupProfileTimer.Interval=100
        $script:StartupProfileTimer.Add_Tick({Complete-CafeInitialProfileRefresh})
        $script:StartupProfileTimer.Start()
    }catch{if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){Remove-Job $script:StartupProfileJob -Force;Remove-Variable StartupProfileJob -Scope Script};$script:ProfileRefreshStatus['FabMode']='LocalFallback';Set-CafeCloudReadSourceDisplay LocalFallback;Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId Failed;Complete-CafeStartupPart $true}
}
function Complete-CafeInitialProfileRefresh {
    if($script:StartupProfileJob.State -notin @('Completed','Failed','Stopped') -or -not $form.Enabled){return}
    $script:StartupProfileTimer.Stop();$script:StartupProfileTimer.Dispose()
    try{
        if($script:StartupProfileInvalid -or $script:SelectedProfile -cne 'FabMode' -or $script:PendingSync['FabMode'] -or (Get-CafeStartupProfileToken) -cne $script:StartupProfileToken){
            Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId Skipped;return
        }
        $snapshot=Receive-Job $script:StartupProfileJob -ErrorAction Stop
        if(-not $snapshot -or @($snapshot).Count -ne 1){throw 'Missing initial profile response.'}
        $source=Refresh-ProfileFromBackend -ProfileName 'FabMode' -StartupSnapshot $snapshot -TimingGroup Startup
        if($source -ne 'Superseded'){Update-SelectedProfileCard -Name 'FabMode'}
        Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId $(if($source -in @('Backend','GitHubMirror')){'Success'}else{'Failed'})
    }catch{
        if(-not $script:StartupProfileInvalid){$script:ProfileRefreshStatus['FabMode']='LocalFallback';Set-CafeCloudReadSourceDisplay LocalFallback;Update-SelectedProfileCard -Name 'FabMode'}
        Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId Failed
    }finally{Remove-Job $script:StartupProfileJob -Force;Remove-Variable StartupProfileJob -Scope Script;Complete-CafeStartupPart $true}
}
$script:DashboardFinalizationTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Dashboard finalization' -Group Startup
$footer=New-CafeLabel -Text '  CAFE | Checking profile and updates...' -FontSize 9
$footer.ForeColor=$script:DashboardPalette.Muted
$root.Controls.Add($footer,0,3)
function Complete-CafeStartupPart([bool]$Profile){
    if($Profile -and $script:ProfileRefreshStatus['FabMode'] -eq 'Checking'){$script:ProfileRefreshStatus['FabMode']='';if($script:SelectedProfile -eq 'FabMode'){Update-SelectedProfileCard 'FabMode'}}
    [CafeTimingTrace]::MarkStartupPart($Profile)
    if([CafeTimingTrace]::StartupIsComplete -and $footer -and -not $footer.IsDisposed){$footer.Text='  CAFE | Checks finished | %TEMP%\CafeLauncher.log'}
}

$form.Add_FormClosed({
    if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){$script:StartupProfileTimer.Stop();$script:StartupProfileTimer.Dispose();Remove-Job $script:StartupProfileJob -Force}
    if($startupTimer){try{$startupTimer.Stop();$startupTimer.Dispose()}catch{}}
    if($script:BackendRetryTimer){$script:BackendRetryTimer.Stop();$script:BackendRetryTimer.Dispose();$script:BackendRetryTimer=$null}
    $script:BackendSyncToken=$null
    if($script:LogihubDownloadTimer){$script:LogihubDownloadTimer.Stop();$script:LogihubDownloadTimer.Dispose();$script:LogihubDownloadTimer=$null}
    if($script:LiveDpiVerificationTimer){$script:LiveDpiVerificationTimer.Stop();$script:LiveDpiVerificationTimer.Dispose();$script:LiveDpiVerificationTimer=$null}
    $script:LogihubRequestedDPI=$null
    if ($script:ColorWatchTimer) {
        try {$script:ColorWatchTimer.Stop();$script:ColorWatchTimer.Dispose()}catch{}
        Write-Log 'Color Watch stopped because the launcher closed.'
    }
    if($script:LogBoldFont){$script:LogBoldFont.Dispose();$script:LogBoldFont=$null}
})
# PC detection remains available on demand
$script:StartupInventoryRunning=$false
$script:StartupOverlay=$null
$script:StartupOverlayLabel=$null
$script:CafeLauncherUpdateWorker=$null
$script:BackendRetryTimer=New-Object System.Windows.Forms.Timer
$script:BackendRetryTimer.Interval=60000
$script:BackendRetryTimer.Add_Tick({Start-CafeBackendRetryHealthCheck})
$startupTimer=New-Object System.Windows.Forms.Timer
$startupTimer.Interval=350
$startupTimer.Add_Tick({
    $startupTimer.Stop()
    $startupTimer.Dispose()
    Start-CafeInitialProfileRefresh
    Start-CafeLauncherUpdateCheckAsync
})
$form.Add_Paint({if($null -eq [CafeTimingTrace]::DashboardReadyMs){[CafeTimingTrace]::MarkDashboardReady();$startupTimer.Start()}})
$form.Add_Shown({
    Complete-CafeTimingOperation -Id $script:CafeLauncherInitializationTimingId -Outcome 'Success'
    Complete-CafeTimingOperation -Id $script:DashboardConstructionTimingId -Outcome 'Success'
    $script:BackendRetryTimer.Start()
})
Complete-CafeTimingOperation -Id $script:DashboardFinalizationTimingId -Outcome 'Success'
[void]$form.ShowDialog()
