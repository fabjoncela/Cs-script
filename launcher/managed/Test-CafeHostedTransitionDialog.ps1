#Requires -Version 5.1
# Consent fixture only. For a fresh standard account on the disposable Windows host.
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
if($Public15Network -and -not $Protected15){throw 'Public .15 test requires the independently pinned .15 pair.'}
if($Protected15){
    if($env:GH_TOKEN -or $env:GITHUB_TOKEN -or -not $ApprovedCore -or
       [IO.Path]::GetFileName($PSScriptRoot) -cnotmatch '\ACafeInstallerAcceptance-[a-f0-9]{32}\z' -or
       ($Public15Network -and $ApprovedSetup) -or
       (-not $Public15Network -and $ApprovedSetup -ine (Join-Path $PSScriptRoot 'approved-setup15')) -or
       $ApprovedCore -ine (Join-Path $PSScriptRoot 'immutable14-shared\CafeManagedCore.psm1')){
        throw 'Protected fixture requires approved read-only stage and no GitHub credentials.'
    }
    $seedVersion='2026.12.19.14';$targetVersion='2026.12.19.15'
    $seedHash='e43981deae810c6eb9cffed3bcf15e6ed9cc3c0f15385a542a98024d3bea0d63'
    $targetHash='9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5'
}else{
    $seedVersion='2026.12.19.13';$targetVersion='2026.12.19.14'
    $seedHash='f2652bdd115f570a29770b84150c5b78e99b620d57747022942d685cefc7dc70'
    $targetHash='eef102b63a504f7f7fa787aefde843d5d981d8fe4beb4af65a2107ef87cb265d'
}
function Read-Exact([string]$Path,[string]$Digest){
    $data=[IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Path).Path)
    $h=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($h.ComputeHash($data)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
    if($actual -cne $Digest){throw 'Transition input does not match independently approved fixture bytes.'}
    return ,$data
}
$seedBytes=Read-Exact $Seed $seedHash
$targetBytes=Read-Exact $Target $targetHash
$dir=Join-Path $local ('CafeTransitionFixture-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
$env:CAFE_SCRIPT=Join-Path $dir 'cafe.bat'
$env:CAFE_RESTART_SIGNAL=Join-Path $dir 'restart.flag'
[IO.File]::WriteAllBytes($env:CAFE_SCRIPT,$seedBytes)
$utf=[Text.UTF8Encoding]::new($false,$true)
$script:CafeLauncherTestMode=$false
$script:LauncherRunningRelease=$seedVersion
Add-Type -AssemblyName System.Windows.Forms
$script:ObservedSetupStarts=0
function Write-Log([string]$Message,[string]$Level){
    if($Message -ceq 'Verified managed Cafe setup started.'){$script:ObservedSetupStarts++}
    if($Level -eq 'ERROR'){Write-Warning 'Fixture updater error.'}
}
function Invoke-CafeTimedRequest([string]$Name,[string]$Uri,[string]$Group,[scriptblock]$Request){& $Request}
# Simulate the raw CDN response from the same exact reviewed bytes as the
# injected Contents metadata. The real immutable setup asset fetch and proof
# remain untouched; do not depend on or mutate live main.
function Invoke-WebRequest {
    [CmdletBinding()]
    param([uri]$Uri,[string]$OutFile,[hashtable]$Headers,[switch]$UseBasicParsing,[int]$TimeoutSec)
    if($Uri.AbsoluteUri -cnotmatch '\Ahttps://raw\.githubusercontent\.com/fabjoncela/Cs-script/main/cafe\.bat\?fresh=[a-f0-9]{32}\z' -or
       [IO.Path]::GetDirectoryName($OutFile) -ine $env:TEMP -or
       [IO.Path]::GetFileName($OutFile) -cnotmatch '\ACafeLauncher-update-[a-f0-9]{32}\.bat\z' -or
       (Test-Path -LiteralPath $OutFile)){
        throw 'Unexpected fixture updater download.'
    }
    [IO.File]::WriteAllBytes($OutFile,$targetBytes)
}

function Get-FixtureUpdaterDefinitions([byte[]]$Bat){
    $text=$utf.GetString($Bat)
    $marker='# POWERSHELL_GUI'+[char]13+[char]10
    $at=$text.IndexOf($marker,[StringComparison]::Ordinal)
    if($at -lt 0){throw 'Expected signed launcher marker.'}
    $ast=[Management.Automation.Language.Parser]::ParseInput($text.Substring($at+$marker.Length),[ref]$null,[ref]$null)
    foreach($name in @('Get-GitBlobSha','Test-LauncherIsCurrent','Get-CafeLauncherRelease','Get-CafeUpdateRateLimitMessage',
        'Restart-CafeLauncherAfterUpdate','Get-CafeManagedSetupPins','Get-CafeManagedSetupOffer','Assert-CafeSetupAssetPath',
        'Get-CafeSetupSha','Receive-CafeSetupAsset','Invoke-CafeManagedSetupHandoff','Start-CafeManagedSetupAfterUpdate',
        'Check-CafeLauncherUpdates','Add-CafeCacheBust')){
        $node=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        if(-not $node){throw ('Missing reviewed updater function: '+$name)}
        $node.Extent.Text
    }
}
foreach($definition in @(Get-FixtureUpdaterDefinitions $seedBytes)){. ([scriptblock]::Create($definition))}
'PHASE: exact seed updater functions loaded.'
$metadata=[pscustomobject]@{path='cafe.bat';sha=(Get-GitBlobSha $targetBytes);size=$targetBytes.Length;
                             encoding='base64';content=[Convert]::ToBase64String($targetBytes)}
$root=Join-Path $local 'CafeLauncher'
$pending=Join-Path $root 'UpdateBridge\pending.json'
$targetText=$utf.GetString($targetBytes)
$directPins=Get-CafeManagedSetupPins $targetVersion
$directOffer=Get-CafeManagedSetupOffer $targetVersion $targetText
$header=@(($targetText -split '\r?\n')|Select-Object -First 32) -ccontains '# CAFE_UPDATE_MANAGED_PROMPT_V1'
[Console]::WriteLine(('PHASE: offer {0} pins {1} header {2} cs2 {3} existingRoot {4}.' -f
    [bool]$directOffer,[bool]$directPins,$header,[bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue),(Test-Path -LiteralPath $root)))
Remove-Variable directPins,directOffer,targetText,header
# Observe only the actual MessageBox on this fixture's GUI thread, rather
# than enumerating the shared interactive desktop across accounts.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class CafeConsentDialogFixture {
    private delegate bool EnumProc(IntPtr hwnd, IntPtr unused);
    [DllImport("kernel32.dll", ExactSpelling=true)] public static extern uint GetCurrentThreadId();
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
    public static string CloseOwnFailure(uint thread, uint pid) {
        string result = null;
        EnumThreadWindows(thread, (window, _) => {
            uint owner;
            if (GetWindowThreadProcessId(window, out owner) != thread || owner != pid ||
                !IsWindowVisible(window) || Read(window, true) != "#32770") return true;
            string title = Read(window, false);
            if (title != "Update Downloaded" && title != "Restart CafeLauncher" && title != "Update Check Failed") return true;
            EnumChildWindows(window, (widget, ignored) => {
                uint widgetOwner;
                if (GetWindowThreadProcessId(widget, out widgetOwner) != thread || widgetOwner != pid ||
                    Read(widget, true) != "Button" || !IsWindowEnabled(widget) || GetDlgCtrlID(widget) != 1 ||
                    Read(widget, false).TrimStart('&') != "OK") return true;
                if (!PostMessage(window, 0x111, new UIntPtr(1u), widget)) return true;
                result = title;
                return false;
            }, IntPtr.Zero);
            return result == null;
        }, IntPtr.Zero);
        return result;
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
                string text = Read(widget, false);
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
            bool exact = intro && consent && yesControl != IntPtr.Zero && noControl != IntPtr.Zero;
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
$dialogThread=[CafeConsentDialogFixture]::GetCurrentThreadId()
$interactor={
    param([uint32]$FixtureTid,[uint32]$FixturePid,[string]$Choice,[Threading.ManualResetEventSlim]$Done)
    $ErrorActionPreference='Stop'
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $verified=$null
    while($clock.Elapsed.TotalSeconds -lt 60){
        $failure=[CafeConsentDialogFixture]::CloseOwnFailure($FixtureTid,$FixturePid)
        if($failure){return ('KnownFailureDialog:'+$failure)}
        if(-not $verified){
            $observed=[CafeConsentDialogFixture]::Choose($FixtureTid,$FixturePid,$Choice -ceq 'Yes')
            if($observed){
                $verified=$observed
                [Console]::WriteLine('PHASE: native message box choice '+$observed)
            }elseif($clock.Elapsed.TotalSeconds -ge 18){
                [Console]::WriteLine('PHASE: expected native message box was not observed within 18 seconds.')
                return 'PromptNotObserved'
            }
        }
        if($Done.Wait(100)){return $verified}
    }
    return 'ModalWorkerTimedOut'
}
function Invoke-FixtureChoice([ValidateSet('Yes','No')][string]$Choice){
    $worker=[PowerShell]::Create()
    $done=[Threading.ManualResetEventSlim]::new($false)
    try{
        $null=$worker.AddScript($interactor.ToString()).AddArgument($dialogThread).AddArgument($PID).AddArgument($Choice).AddArgument($done)
        $async=$worker.BeginInvoke()
        [Console]::WriteLine('PHASE: enter actual updater for '+$Choice)
        try{Check-CafeLauncherUpdates -RemoteMetadata $metadata}finally{$done.Set()}
        [Console]::WriteLine('PHASE: actual updater returned for '+$Choice)
        if(-not $async.AsyncWaitHandle.WaitOne(4000)){throw 'Fixture prompt response not confirmed.'}
        $reply=@($worker.EndInvoke($async))
        if($worker.HadErrors -or $reply.Count -ne 1 -or [string]$reply[0] -cne ('True:'+$Choice)){
            throw ('The intended setup-specific prompt was not verified: '+($reply -join ','))
        }
    }finally{$worker.Dispose();$done.Dispose()}
}
Invoke-FixtureChoice No
if((Get-CafeSetupSha ([IO.File]::ReadAllBytes($env:CAFE_SCRIPT))) -cne $seedHash -or
   (Test-Path -LiteralPath $pending) -or (Test-Path -LiteralPath $env:CAFE_RESTART_SIGNAL)){
    throw 'No altered the seed, created setup consent, or requested restart.'
}
'PASS: exact GUI consent and No leaves portable seed/receipt unchanged.'
if($Protected15){
    # In the separate protected-artifact case only, the parent can stage the
    # verified bytes. The public-network case forbids this and reaches the
    # exact production Receive-CafeSetupAsset function on a genuinely empty cache.
    $assetRoot=Join-Path $root 'UpdateBridgeAssets\2026.12.19.15-318ac02615cb8476'
    if(Test-Path -LiteralPath $root){throw 'No unexpectedly created local Cafe state.'}
    $names=[ordered]@{'CafeManagedSetup.exe'='Installer';'setup-policy.json'='Signer';'publisher-key.xml'='Publisher';
        'CafeManagedUpdateBridge.psm1'='Bridge';'CafeManagedInstallerAttestation.psm1'='Verifier';
        'gh.exe'='Gh';'trusted-root.jsonl'='Root';'setup-proof.jsonl'='Proof'}
    $approvedPins=Get-CafeManagedSetupPins $targetVersion
    if($approvedPins.Scheme -cne 'GitHubAttestation' -or $approvedPins.Installer -cne '318ac02615cb84768575b193b709afce44bdedf99b42fb27f5eba9e00c5fdf2a'){
        throw 'Protected pair does not contain independently approved .15 installer.'
    }
    if($Public15Network){
        if(Test-Path -LiteralPath $assetRoot){throw 'Network asset acceptance must start without any bridge cache.'}
        'PHASE: empty bridge cache verified before Yes.'
    }else{
        [void][IO.Directory]::CreateDirectory($assetRoot)
        foreach($name in $names.Keys){
            $from=Assert-CafeSetupAssetPath (Join-Path $ApprovedSetup $name) $false
            $bytes=Read-Exact $from $approvedPins[$names[$name]]
            [IO.File]::WriteAllBytes((Join-Path $assetRoot $name),$bytes)
        }
        'PHASE: approved protected assets staged after No.'
    }
}
Invoke-FixtureChoice Yes
if((Get-CafeSetupSha ([IO.File]::ReadAllBytes($env:CAFE_SCRIPT))) -cne $targetHash -or
   -not (Test-Path -LiteralPath $pending -PathType Leaf) -or
   -not (Test-Path -LiteralPath $env:CAFE_RESTART_SIGNAL -PathType Leaf)){
    throw 'Yes did not verify, replace, record one-use consent, and request restart.'
}
'PASS: exact GUI Yes verified the target, replaced the BAT, recorded one-use consent and requested restart.'
if($Public15Network){
    if(@(Get-ChildItem -LiteralPath $assetRoot -Force).Count -ne $names.Count){throw 'Network did not populate the eight exact bridge inputs.'}
    foreach($name in $names.Keys){
        $downloaded=Assert-CafeSetupAssetPath (Join-Path $assetRoot $name) $false
        if((Get-FileHash -LiteralPath $downloaded -Algorithm SHA256).Hash.ToLowerInvariant() -cne $approvedPins[$names[$name]]){
            throw 'Downloaded bridge asset did not match independently reviewed SHA.'
        }
    }
    'PASS: real portable updater downloaded and verified all eight public .15 assets without test pre-cache.'
}
# Import the exact target's startup functions. This proves the restart handoff,
# not a new complete Cafe GUI process or a later signed version transition.
foreach($definition in @(Get-FixtureUpdaterDefinitions $targetBytes)){. ([scriptblock]::Create($definition))}
$script:LauncherRunningRelease=$targetVersion
'PHASE: enter actual target startup handoff.'
Start-CafeManagedSetupAfterUpdate
'PHASE: actual startup handoff returned.'
if(Test-Path -LiteralPath $pending){throw 'Replacement startup did not consume the one-use receipt.'}
if($script:ObservedSetupStarts -ne 1){throw 'Verified setup did not start exactly once after consumption.'}
'PHASE: repeat exact target startup to check consumed receipt.'
Start-CafeManagedSetupAfterUpdate
if($script:ObservedSetupStarts -ne 1 -or (Test-Path -LiteralPath $pending)){
    throw 'Repeated startup launched setup again or created another receipt.'
}
'PASS: repeated startup did not start setup again.'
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
    $verifier=Assert-CafeSetupAssetPath $ApprovedCore $false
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
