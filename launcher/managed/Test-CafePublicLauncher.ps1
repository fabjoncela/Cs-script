#Requires -Version 5.1
# Full public update on a fresh disposable standard account. No substituted launcher functions.
param([Parameter(Mandatory)][string]$Seed,
      [Parameter(Mandatory)][string]$Target,
      [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedUserSid,
      [switch]$Protected15,[switch]$Public15Network,[string]$ApprovedSetup,[string]$ApprovedCore)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$self=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or $identity.IsSystem -or
       $identity.User.Value -cne $ExpectedUserSid -or $identity.Name -cnotmatch '\\CafeTest[a-f0-9]{10}\z' -or
       ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
       throw 'Not the disposable interactive standard account; no install or dialog.'
    }
}finally{$self.Dispose();$identity.Dispose()}
$profile=[Environment]::GetFolderPath('UserProfile')
$local=[Environment]::GetFolderPath('LocalApplicationData')
if(-not $profile -or -not $local -or $env:LOCALAPPDATA -ine $local -or
   -not $local.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase) -or
   (Test-Path -LiteralPath (Join-Path $local 'CafeLauncher'))){
    throw 'Not a fresh disposable Windows profile; no install or dialog.'
}
if(!$Public15Network -or !$Protected15){throw 'Public .15 test requires the independently pinned .15 pair.'}
if($Protected15){
    if($env:GH_TOKEN -or $env:GITHUB_TOKEN -or -not $ApprovedCore -or
       [IO.Path]::GetFileName($PSScriptRoot) -cnotmatch '\ACafeInstallerAcceptance-[a-f0-9]{32}\z' -or
       ($Public15Network -and $ApprovedSetup) -or
       (-not $Public15Network -and $ApprovedSetup -ine (Join-Path $PSScriptRoot 'approved-setup15')) -or
       $ApprovedCore -ine (Join-Path $PSScriptRoot 'immutable14-shared\CafeManagedCore.psm1')){
        throw 'Protected fixture requires approved read-only stage and no GitHub credentials.'
    }
        $seedHash='e43981deae810c6eb9cffed3bcf15e6ed9cc3c0f15385a542a98024d3bea0d63'
    $targetHash='9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5'
}
function Read-Exact([string]$Path,[string]$Digest){
    $data=[IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).Path)
    $h=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($h.ComputeHash($data)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
    if($actual -cne $Digest){throw 'Transition input does not match independently approved fixture bytes.'}
    return ,$data
}
$seedBytes=Read-Exact $Seed $seedHash
$null=Read-Exact $Target $targetHash
$dir=Join-Path $local ('CafeTransitionFixture-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
$bat=Join-Path $dir 'cafe.bat'
$root=Join-Path $local 'CafeLauncher'
$pending=Join-Path $root 'UpdateBridge\pending.json'
$assetRoot=Join-Path $root 'UpdateBridgeAssets\2026.12.19.15-318ac02615cb8476'
$log=Join-Path $env:TEMP 'CafeLauncher.log'
if((Test-Path -LiteralPath $log) -or (Test-Path -LiteralPath $root)){throw 'Expected a fresh profile.'}
[IO.File]::WriteAllBytes($bat,$seedBytes)
# Only enumerate threads of a direct PowerShell child of our live cmd.exe.
# WM_GETTEXT reads the dialog controls across this process boundary.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class CafeConsentDialogFixture {
    private delegate bool EnumProc(IntPtr hwnd, IntPtr unused);
    [DllImport("user32.dll", ExactSpelling=true)]
    private static extern bool EnumThreadWindows(uint thread, EnumProc callback, IntPtr param);
    [DllImport("user32.dll", ExactSpelling=true)]
    private static extern bool EnumChildWindows(IntPtr parent, EnumProc callback, IntPtr param);
    [DllImport("user32.dll", ExactSpelling=true)]
    private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", ExactSpelling=true)]
    private static extern int GetDlgCtrlID(IntPtr hwnd);
    [DllImport("user32.dll", ExactSpelling=true)]
    private static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll", ExactSpelling=true)]
    private static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll", EntryPoint="GetWindowTextW", CharSet=CharSet.Unicode, ExactSpelling=true)]
    private static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int size);
    [DllImport("user32.dll", EntryPoint="GetClassNameW", CharSet=CharSet.Unicode, ExactSpelling=true)]
    private static extern int GetClassName(IntPtr hwnd, StringBuilder text, int size);
    [DllImport("user32.dll", EntryPoint="PostMessageW", ExactSpelling=true)]
    private static extern bool PostMessage(IntPtr hwnd, uint msg, UIntPtr command, IntPtr source);
    private static string Read(IntPtr hwnd, bool type) {
        var text = new StringBuilder(2048);
        if (type) GetClassName(hwnd, text, text.Capacity);
        else GetWindowText(hwnd, text, text.Capacity);
        return text.ToString();
    }
    [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW", CharSet=CharSet.Unicode, ExactSpelling=true)]
    private static extern IntPtr ReadText(IntPtr hwnd, uint message, UIntPtr capacity,
        StringBuilder text, uint flags, uint timeout, out UIntPtr result);
    private static string ControlText(IntPtr hwnd) {
        var text = new StringBuilder(2048);
        UIntPtr result;
        return ReadText(hwnd, 13, new UIntPtr(2048u), text, 2, 1000, out result) == IntPtr.Zero
            ? "" : text.ToString();
    }
    public static string Choose(uint thread, uint pid, bool yes) {
        string result = null;
        EnumThreadWindows(thread, (window, _) => {
            uint owner;
            if (GetWindowThreadProcessId(window, out owner) != thread || owner != pid || !IsWindowVisible(window) ||
                Read(window, true) != "#32770" || Read(window, false) != "CafeLauncher Update Available") return true;
            bool intro = false, consent = false, legacy = false;
            int staticCount = 0;
            IntPtr yesControl = IntPtr.Zero, noControl = IntPtr.Zero;
            EnumChildWindows(window, (widget, ignored) => {
                uint widgetOwner;
                if (GetWindowThreadProcessId(widget, out widgetOwner) != thread || widgetOwner != pid) return true;
                string text = ControlText(widget);
                string kind = Read(widget, true);
                if (string.Equals(kind, "Static", StringComparison.OrdinalIgnoreCase)) {
                    staticCount++;
                    intro |= text.Contains("Update Cafe and set up the official copy and Desktop shortcut?");
                    consent |= text.Contains("Yes applies the update and starts verified setup.");
                    legacy |= text.Contains("GitHub has a different CafeLauncher build.");
                } else if (string.Equals(kind, "Button", StringComparison.OrdinalIgnoreCase) && IsWindowEnabled(widget)) {
                    int id = GetDlgCtrlID(widget);
                    if (id == 6 && text.TrimStart('&') == "Yes") yesControl = widget;
                    if (id == 7 && text.TrimStart('&') == "No") noControl = widget;
                }
                return true;
            }, IntPtr.Zero);
            bool exact = intro && !legacy && consent && yesControl != IntPtr.Zero && noControl != IntPtr.Zero;
            bool chooseYes = exact && yes;
            IntPtr button = chooseYes ? yesControl : noControl;
            if (button != IntPtr.Zero && PostMessage(window, 0x111, new UIntPtr(chooseYes ? 6u : 7u), button)) {
                Console.WriteLine("PHASE: native static {0} intro {1} consent {2} legacy {3} yes {4} no {5}.",
                    staticCount, intro, consent, legacy, yesControl != IntPtr.Zero, noControl != IntPtr.Zero);
                result = (exact ? "True:" : "False:") + (chooseYes ? "Yes" : "No");
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return result;
    }
}
'@
function Get-LauncherChild($Supervisor) {
    if($Supervisor.HasExited){throw 'Launcher supervisor exited early.'}
    $filter="ParentProcessId = $($Supervisor.Id) AND Name = 'powershell.exe'"
    $children=@(Get-CimInstance Win32_Process -Filter $filter)
    if($children.Count -gt 1){throw 'Ambiguous launcher process.'}
    if(!$children.Count){return}
    $child=Get-Process -Id $children[0].ProcessId -ErrorAction SilentlyContinue
    if(!$child){return}
    if($child.SessionId -ne $Supervisor.SessionId -or $child.StartTime -lt $Supervisor.StartTime -or
       $child.Path -ine (Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe') -or
       $Supervisor.HasExited){throw 'Unexpected child identity.'}
    return $child
}
$start=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'cmd.exe'),('/d /q /c ""'+$bat+'""'))
$start.UseShellExecute=$false
$start.CreateNoWindow=$true
$start.WorkingDirectory=$dir
$start.RedirectStandardOutput=$true
$start.RedirectStandardError=$true
$cmd=[Diagnostics.Process]::Start($start)
$stdout=$cmd.StandardOutput.ReadToEndAsync()
$stderr=$cmd.StandardError.ReadToEndAsync()
try{
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $choice=$null
    $first=$null
    while(!$choice -and $clock.Elapsed.TotalSeconds -lt 70){
        Start-Sleep -Milliseconds 350
        if(!$first){$first=Get-LauncherChild $cmd}
        if(!$first){continue}
        $first.Refresh()
        foreach($thread in $first.Threads){
            $choice=[CafeConsentDialogFixture]::Choose($thread.Id,$first.Id,$true)
            if($choice){break}
        }
    }
    if($choice -cne 'True:Yes'){
        if((Test-Path -LiteralPath $log) -and (Select-String -LiteralPath $log -SimpleMatch 'rate limiting' -Quiet)){
            throw 'Public GitHub API rate limited the automatic check.'
        }
        throw 'Expected the actual managed consent dialog in the original process.'
    }
    'PHASE: accepted the public managed update.'
    if(!$first.WaitForExit(130000)){throw 'Original launcher did not exit.'}
    $null=Read-Exact $bat $targetHash
    $backup=@(Get-ChildItem -LiteralPath (Join-Path $root 'backups') -File -Filter 'cafe-before-update-*.bat')
    if($backup.Count -ne 1){throw 'Expected exactly one backup.'}
    $null=Read-Exact $backup[0].FullName $seedHash
    $second=$null
    $wait=[Diagnostics.Stopwatch]::StartNew()
    while($wait.Elapsed.TotalSeconds -lt 65){
        Start-Sleep -Milliseconds 400
        if(!$second){$second=Get-LauncherChild $cmd}
        if(!$second){continue}
        $second.Refresh()
        if($second.Id -eq $first.Id -or $second.HasExited){throw 'Expected a distinct live replacement.'}
        if((Test-Path -LiteralPath (Join-Path $root 'Managed\shared-launch.json')) -and
           (Test-Path -LiteralPath (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'Cafe.lnk'))){break}
    }
    if(!$second -or $second.HasExited -or (Test-Path -LiteralPath $pending)){throw 'Public relaunch or receipt consumption missing.'}
    $history=[IO.File]::ReadAllText($log)
    foreach($line in @('Verified managed Cafe setup started.','Relaunching updated CafeLauncher from ')){
        if([regex]::Matches($history,[regex]::Escape($line)).Count -ne 1){throw ('Expected once in launcher log: '+$line)}
    }
    if(@(Get-ChildItem -LiteralPath $assetRoot -File).Count -ne 8){throw 'Expected all eight public inputs.'}
    'PASS: public .14 seed to .15 via live GitHub, GUI Yes, backup, CMD restart and one verified setup start.'
    $second.Refresh()
    if($second.MainWindowTitle -cne 'CafeLauncher | CS2 Setup Center' -or !$second.CloseMainWindow() -or
       !$cmd.WaitForExit(15000)){throw 'Replacement window did not close normally.'}
}finally{$cmd.Dispose()}
$managed=Join-Path $root 'Managed'
$marker=Join-Path $managed 'shared-launch.json'
$desktop=[Environment]::GetFolderPath('DesktopDirectory')
$link=Join-Path $desktop 'Cafe.lnk'
$clock=[Diagnostics.Stopwatch]::StartNew()
while($clock.Elapsed.TotalSeconds -lt 90 -and
      ((-not (Test-Path -LiteralPath $marker -PathType Leaf)) -or (-not (Test-Path -LiteralPath $link -PathType Leaf)))){
    Start-Sleep -Milliseconds 250
}
if((-not (Test-Path -LiteralPath $marker -PathType Leaf)) -or (-not (Test-Path -LiteralPath $link -PathType Leaf))){
    throw 'Receipt consumed but native setup completion/shortcut was not observed.'
}
if(Test-Path -LiteralPath (Join-Path $root 'HomeRemote')){throw 'Unexpected Home files after consent fixture.'}
'PASS: exact startup handoff consumed the receipt and produced managed activation marker and Desktop shortcut.'

if($Protected15){
    $verifier=(Resolve-Path -LiteralPath $ApprovedCore).Path
    $null=Read-Exact $verifier '1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
    $m=Import-Module $verifier -DisableNameChecking -PassThru
    $current=& $m {param($mroot) Get-CafeManagedCurrent -Root $mroot -CoreOnly} $managed
    if($current.Status -cne 'Active' -or -not $current.Confirmed -or $current.Version -cne '2026.12.19.14'){
        throw 'Protected setup did not activate the independently approved .14 core runtime.'
    }
    $shell=New-Object -ComObject WScript.Shell
    try{
        $shortcut=$shell.CreateShortcut($link)
        try{
            $entry=Join-Path $managed 'entry\cafe.bat'
            if($shortcut.TargetPath -ine $entry -or $shortcut.Arguments -or -not (Test-Path -LiteralPath $entry -PathType Leaf)){
                throw 'Protected setup created an unexpected Desktop shortcut.'
            }
        }finally{[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shortcut)}
    }finally{[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)}
    'PASS: protected .15 setup installed the independently pinned verified .14 core release and correct per-user shortcut.'
}
