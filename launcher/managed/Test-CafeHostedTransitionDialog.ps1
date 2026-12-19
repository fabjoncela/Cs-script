#Requires -Version 5.1
# Consent fixture only. For a fresh standard account on the disposable Windows host.
param([Parameter(Mandatory)][string]$Seed,
      [Parameter(Mandatory)][string]$Target,
      [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedUserSid)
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
$seedHash='4c582abd596acb03f807e882c5a4c78fc53a039c16479ea1abda8bfab93217a4'
$targetHash='8e32c8a4ad8b3b4294fb2b3cc3e79ab1267f6eaac1d507488806c1c0be683412'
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
$script:LauncherRunningRelease='2026.12.19.13'
Add-Type -AssemblyName System.Windows.Forms
function Write-Log([string]$Message,[string]$Level){if($Level -eq 'ERROR'){Write-Warning 'Fixture updater error.'}}
function Invoke-CafeTimedRequest([string]$Name,[string]$Uri,[string]$Group,[scriptblock]$Request){& $Request}
# Simulate the raw CDN response from the same exact reviewed bytes as the
# injected Contents metadata. The real immutable setup asset fetch and proof
# remain untouched; do not depend on or mutate live main.
function Invoke-WebRequest([uri]$Uri,[string]$OutFile,[hashtable]$Headers,[switch]$UseBasicParsing,[int]$TimeoutSec){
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
$metadata=[pscustomobject]@{path='cafe.bat';sha=(Get-GitBlobSha $targetBytes);size=$targetBytes.Length;
                             encoding='base64';content=[Convert]::ToBase64String($targetBytes)}
$root=Join-Path $local 'CafeLauncher'
$pending=Join-Path $root 'UpdateBridge\pending.json'

$interactor={
    param([int]$FixturePid,[string]$Choice)
    $ErrorActionPreference='Stop'
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    $pidCondition=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty,$FixturePid)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    while($clock.Elapsed.TotalSeconds -lt 18){
        $windows=[Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children,$pidCondition)
        foreach($window in $windows){
            if($window.Current.Name -cne 'CafeLauncher Update Available'){continue}
            $elements=$window.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)
            $text=($elements|ForEach-Object { $_.Current.Name }) -join ' '
            # Never accept a legacy prompt whose Yes does not authorize setup.
            $exact=$text.Contains('Update Cafe and set up the official copy and Desktop shortcut?') -and
                   $text.Contains('Yes applies the update and starts verified setup.')
            $wanted=if($exact){$Choice}else{'No'}
            foreach($el in $elements){
                if($el.Current.ControlType -ne [Windows.Automation.ControlType]::Button -or
                   $el.Current.Name.TrimStart('&') -cne $wanted -or -not $el.Current.IsEnabled){continue}
                $pattern=$null
                if($el.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern,[ref]$pattern)){
                    $pattern.Invoke()
                    return (($exact.ToString())+':'+$wanted)
                }
            }
        }
        Start-Sleep -Milliseconds 100
    }
    throw 'Could not observe and invoke the exact fixture prompt. No other window was touched.'
}
function Invoke-FixtureChoice([ValidateSet('Yes','No')][string]$Choice){
    $worker=[PowerShell]::Create()
    try{
        $null=$worker.AddScript($interactor.ToString()).AddArgument($PID).AddArgument($Choice)
        $async=$worker.BeginInvoke()
        Check-CafeLauncherUpdates -RemoteMetadata $metadata
        if(-not $async.AsyncWaitHandle.WaitOne(4000)){throw 'Fixture prompt response not confirmed.'}
        $reply=@($worker.EndInvoke($async))
        if($worker.HadErrors -or $reply.Count -ne 1 -or [string]$reply[0] -cne ('True:'+$Choice)){
            throw 'The intended setup-specific prompt was not verified.'
        }
    }finally{$worker.Dispose()}
}
Invoke-FixtureChoice No
if((Get-CafeSetupSha ([IO.File]::ReadAllBytes($env:CAFE_SCRIPT))) -cne $seedHash -or
   (Test-Path -LiteralPath $pending) -or (Test-Path -LiteralPath $env:CAFE_RESTART_SIGNAL)){
    throw 'No altered the seed, created setup consent, or requested restart.'
}
'PASS: exact GUI consent and No leaves portable seed/receipt unchanged.'
Invoke-FixtureChoice Yes
if((Get-CafeSetupSha ([IO.File]::ReadAllBytes($env:CAFE_SCRIPT))) -cne $targetHash -or
   -not (Test-Path -LiteralPath $pending -PathType Leaf) -or
   -not (Test-Path -LiteralPath $env:CAFE_RESTART_SIGNAL -PathType Leaf)){
    throw 'Yes did not verify, replace, record one-use consent, and request restart.'
}
'PASS: exact GUI Yes verified the target, replaced the BAT, recorded one-use consent and requested restart.'
# Import the exact target's startup functions. This proves the restart handoff,
# not a new complete Cafe GUI process or a later signed version transition.
foreach($definition in @(Get-FixtureUpdaterDefinitions $targetBytes)){. ([scriptblock]::Create($definition))}
$script:LauncherRunningRelease='2026.12.19.14'
Start-CafeManagedSetupAfterUpdate
if(Test-Path -LiteralPath $pending){throw 'Replacement startup did not consume the one-use receipt.'}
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
