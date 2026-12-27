#Requires -Version 5.1
# Exact shared optional app lookup and actual invisible WinForms Close regression.
# No real application launch, signal, task or update.
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Native Windows PowerShell 5.1 required'}
function Check($value,[string]$message){if(-not $value){throw $message}}
$source=[IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'cafe.bat'))
$marker=[regex]::Match($source,'(?m)^# POWERSHELL_GUI\r?\n')
if(-not $marker.Success){throw 'Missing launcher marker'}
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source.Substring($marker.Index+$marker.Length),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Launcher parse failed'}
function Definition([string]$name){
    $matches=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object {$_.Name -ceq $name})
    if($matches.Count -ne 1){throw 'Exact launcher function missing'}
    return $matches[0].Extent.Text
}
$newFind=Definition 'Find-App'
$callback=Definition 'Request-CafeManagedUpdateNow'
if(([regex]::Matches($callback,'\[Windows\.Forms\.MessageBox\]::Show')).Count -ne 4){throw 'Unexpected update dialog boundary'}
$callback=$callback.Replace('[Windows.Forms.MessageBox]','[CafeFindAppReviewDialog]')
$oldFind=@'
function Find-App {
    param([string[]]$Paths)
    foreach ($path in $Paths) {
        if ($path -and (Test-Path -LiteralPath $path)) {
            return $path
        }
    }
    return $null
}
'@
$header=@'
param([string]$Leaf,[string]$Directory,[bool]$IncludeDirectory)
Add-Type -AssemblyName System.Windows.Forms
class CafeFindAppReviewDialog {
    static [int] $Prompts=0
    static [string] Show([object]$form,[string]$message,[string]$title,[string]$buttons,[string]$icon,[string]$default) {
        if($title -cne 'Update Managed Cafe' -or $default -cne 'Button2' -or $message -notmatch 'verified Home update'){throw 'Unexpected approval interface'}
        [CafeFindAppReviewDialog]::Prompts++
        return 'Yes'
    }
    static [string] Show([string]$message,[string]$title){throw 'Unexpected alternate update dialog'}
}
function Get-Process {param($Name,$ErrorAction) if($Name -cne 'cs2'){throw 'Unexpected process lookup'}}
function Write-Log {param($Message) if($Message -cne 'Home update check queued; closing Cafe. Discovery and installation are not confirmed.'){throw 'Unexpected log'};$script:Logged++}
function Request-CafeGitHubHomeUpdateNow {$script:Signals++;return $true}
$script:CafeLauncherTestMode=$false
$script:FaceitDeviceSettings=@{Environment='HomePC'}
$script:Signals=0;$script:Logged=0;$script:Closed=0
'@
$body=@'
$paths=@((Join-Path $Directory 'CafeSyntheticMissing-9ea49c4d.exe'),($Directory+'\CafeSyntheticBad'+[char]12+'name.exe'),($Directory+'\CafeSyntheticBad'+[char]0+'name.exe'))
if($IncludeDirectory){$paths+=@($Directory,'Function:Find-App','')}
$paths+=@($Leaf)
$found=Find-App -Paths $paths
if($found -cne $Leaf){throw 'Valid later executable leaf was not retained'}
if($IncludeDirectory -and (Find-App -Paths @($Directory,'Function:Find-App',($Directory+'\CafeSyntheticBad'+[char]0+'name.exe')))){throw 'Directory, provider or invalid candidate was accepted'}
# A real WinForms handle and FormClosed event, never shown, no message box.
$form=[Windows.Forms.Form]::new()
try{
    $form.ShowInTaskbar=$false
    $form.Add_FormClosed({$script:Closed++})
    $null=$form.Handle
    Request-CafeManagedUpdateNow $form
    if(-not $form.IsDisposed -or $script:Closed -ne 1 -or $script:Signals -ne 1 -or $script:Logged -ne 1 -or [CafeFindAppReviewDialog]::Prompts -ne 1){throw 'Accepted update close lifecycle incorrect'}
    'ClosedOnceAfterAcceptedSyntheticSignal'
}finally{if(-not $form.IsDisposed){$form.Dispose()}}
'@
# Only inspect the current native PowerShell executable and its existing
# directory as known read-only leaf/directory sentinels; never launch by path.
$leaf=Join-Path $PSHOME 'powershell.exe'
$directory=$PSHOME
Check ([IO.File]::Exists($leaf) -and [IO.Directory]::Exists($directory)) 'Native file sentinel unavailable'
$oldEnv=$env:CAFE_MANAGED_LAUNCH
function Run-Case([string]$definition,[bool]$includeDirectory){
    $rs=[RunspaceFactory]::CreateRunspace()
    $rs.ApartmentState=[Threading.ApartmentState]::STA
    $rs.ThreadOptions=[Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
    $power=$null
    try{
        $rs.Open()
        $power=[PowerShell]::Create();$power.Runspace=$rs
        $code=@($header,$definition,$callback,$body) -join [Environment]::NewLine
        $null=$power.AddScript($code,$false).AddArgument($leaf).AddArgument($directory).AddArgument($includeDirectory)
        $output=@($power.Invoke())
        Check ($power.InvocationStateInfo.State -ceq 'Completed' -and $output.Count -eq 1 -and [string]$output[0] -ceq 'ClosedOnceAfterAcceptedSyntheticSignal') 'Fixture update did not complete exactly once'
        return @($power.Streams.Error|ForEach-Object {@{Type=$_.Exception.GetType().Name;Category=$_.CategoryInfo.Category.ToString()}})
    }finally{if($power){$power.Dispose()};$rs.Dispose()}
}
try{
    $env:CAFE_MANAGED_LAUNCH='1'
    $old=@(Run-Case $oldFind $false)
    Check ($old.Count -eq 2 -and @($old|Where-Object {$_.Type -ceq 'ArgumentException' -and $_.Category -ceq 'InvalidArgument'}).Count -eq 2) 'Historical invalid candidate did not accumulate the delayed error stream'
    $new=@(Run-Case $newFind $true)
    Check ($new.Count -eq 0) 'Optional Find-App probe escaped an ErrorRecord after accepted close'
    'PASS: malformed form-feed/NUL candidate errors accumulated by historical probe; corrected shared leaf lookup skips both, missing, directory and function-provider candidates, keeps later exact leaf and closes actual invisible form once after accepted synthetic update signal with zero escaped errors.'
}finally{$env:CAFE_MANAGED_LAUNCH=$oldEnv}
