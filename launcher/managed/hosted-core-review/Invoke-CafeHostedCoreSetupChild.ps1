#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$FirstSource,
      [Parameter(Mandatory)][ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$FirstVersion,
      [ValidatePattern('\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z')][string]$NextVersion,
      [ValidateSet('Setup','Manual','Update','Rollback')][string]$Scenario='Setup',[string]$NextSource,[switch]$Published)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Start-HostedCoreWindowObserver([string]$ExpectedBat,[string]$OwnerSid,[switch]$Manual,[int]$DirectFixtureParentPid=0,[string]$DirectFixtureScript) {
    Start-Job -ScriptBlock {
        param($expected,$sid,$manual,$directPid,$directScript)
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $firstPid=0;$firstProcess=$null;$parentPid=0;$requested=$false;$confirmed=$false;$outcome=$false;$pendingInvoke=$null; $parentSeen=$false;$childSeen=$false;$windowSeen=$false; $ownerSeen=$false;$titleSeen=$false;$settingsSeen=$false;$selectedTab=$false;$buttonSeen=$false
        if($manual){
            Add-Type -AssemblyName UIAutomationClient
            Add-Type -AssemblyName UIAutomationTypes
            $references=@([Windows.Automation.AutomationElement].Assembly.Location,[Windows.Automation.ControlType].Assembly.Location)|Select-Object -Unique
            Add-Type -ReferencedAssemblies $references -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Automation;
public static class CafeHostedCoreUiFixture {
    private delegate bool EnumChildProc(IntPtr child, IntPtr data);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumChildProc cb, IntPtr data);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd, StringBuilder text,int count);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, EnumChildProc cb, IntPtr data);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd, StringBuilder text, int count);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr SendMessageTimeout(IntPtr hwnd,uint msg,IntPtr wp,IntPtr lp,uint flags,uint timeout,out IntPtr result);
    [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW", CharSet=CharSet.Unicode)] private static extern IntPtr SendText(IntPtr hwnd,uint msg,IntPtr wp,StringBuilder lp,uint flags,uint timeout,out IntPtr result);
    private static List<IntPtr> Children(IntPtr root, uint expectedPid) {
        uint pid;
        if(GetWindowThreadProcessId(root,out pid)==0 || pid!=expectedPid) return new List<IntPtr>();
        var rows=new List<IntPtr>();
        EnumChildWindows(root,delegate(IntPtr c,IntPtr d){uint cp; if(GetWindowThreadProcessId(c,out cp)!=0 && cp==expectedPid)rows.Add(c); return true;},IntPtr.Zero);
        return rows;
    }
    private static string Class(IntPtr hwnd) {
        var text=new StringBuilder(128); GetClassName(hwnd,text,text.Capacity); return text.ToString();
    }
    private static int Query(IntPtr hwnd,uint msg) {
        IntPtr result;
        return SendMessageTimeout(hwnd,msg,IntPtr.Zero,IntPtr.Zero,2,1000,out result)==IntPtr.Zero ? -1 : result.ToInt32();
    }
    public static int SelectSettingsTab(IntPtr root,uint pid) {
        var tabs=new List<IntPtr>();
        foreach(var c in Children(root,pid)) {
            if(IsWindowVisible(c) && Class(c).StartsWith("WindowsForms10.SysTabControl32.",StringComparison.OrdinalIgnoreCase) && Query(c,0x1304)==3)tabs.Add(c);
        }
        if(tabs.Count!=1)return -2;
        var tab=tabs[0];
        if(Query(tab,0x130B)==2)return 2;
        // Native user-like End keyboard navigation, not a raw state write.
        IntPtr result;
        SendMessageTimeout(tab,0x0100,new IntPtr(0x23),IntPtr.Zero,2,1000,out result);
        SendMessageTimeout(tab,0x0101,new IntPtr(0x23),IntPtr.Zero,2,1000,out result);
        return Query(tab,0x130B);
    }
    public static IntPtr FindDialogButton(uint pid,string title,string expected) {
        var windows=new List<IntPtr>();
        EnumWindows(delegate(IntPtr hwnd,IntPtr d){
            uint owner;
            if(GetWindowThreadProcessId(hwnd,out owner)==0||owner!=pid||!IsWindowVisible(hwnd))return true;
            var text=new StringBuilder(256); GetWindowText(hwnd,text,text.Capacity);
            if(text.ToString().Equals(title,StringComparison.Ordinal))windows.Add(hwnd);
            return true;
        },IntPtr.Zero);
        return windows.Count==1?FindButton(windows[0],pid,expected):IntPtr.Zero;
    }
    public static IntPtr FindButton(IntPtr root,uint pid,string expected) {
        var matches=new List<IntPtr>();
        foreach(var child in Children(root,pid)) {
            if(!IsWindowVisible(child)||!IsWindowEnabled(child))continue;
            var cls=Class(child);
            if(!cls.StartsWith("WindowsForms10.BUTTON.",StringComparison.OrdinalIgnoreCase)&&!cls.Equals("Button",StringComparison.OrdinalIgnoreCase))continue;
            var text=new StringBuilder(256);IntPtr result;
            if(SendText(child,0x000D,new IntPtr(text.Capacity),text,2,1000,out result)==IntPtr.Zero)continue;
            if(text.ToString().Replace("&","").Equals(expected,StringComparison.Ordinal))matches.Add(child);
        }
        return matches.Count==1?matches[0]:IntPtr.Zero;
    }
    public static Task ClickAsync(IntPtr hwnd) {
        return Task.Run(() => {
            IntPtr result;
            if(SendMessageTimeout(hwnd,0x00F5,IntPtr.Zero,IntPtr.Zero,2,30000,out result)==IntPtr.Zero)
                throw new InvalidOperationException("Native fixture button click timed out.");
        });
    }
    public static Task InvokeAsync(AutomationElement element) {
        return Task.Run(() => ((InvokePattern)element.GetCurrentPattern(InvokePattern.Pattern)).Invoke());
    }
}
"@
            function Find-HostedControl($element,[string]$label,$type){
                if(-not $element){return}
                $name=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,$label)
                $kind=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,$type)
                $condition=[Windows.Automation.AndCondition]::new($name,$kind)
                $element.FindFirst([Windows.Automation.TreeScope]::Descendants,$condition)
            }
            function Find-HostedDialog([int]$proc,[string]$title){
                $pidCondition=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty,$proc)
                $titleCondition=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,$title)
                $condition=[Windows.Automation.AndCondition]::new($pidCondition,$titleCondition)
                [Windows.Automation.AutomationElement]::RootElement.FindFirst([Windows.Automation.TreeScope]::Children,$condition)
            }
        }
        function Format-HostedObservation([string]$status) {
            return ($status+'-'+[int]$ownerSeen+'-'+[int]$parentSeen+'-'+[int]$childSeen+'-'+[int]$windowSeen+'-'+[int]$requested+'-'+[int]$confirmed+'-'+[int]$outcome+'-'+[int]$titleSeen+'-'+[int]$settingsSeen+'-'+[int]$selectedTab+'-'+[int]$buttonSeen)
        }
        if($directPid -ne 0){
            # The two-version test calls the exact verified child directly
            # under its own standard-user fixture process rather than using
            # the Desktop bootstrap. Independently confirm the one supplied
            # parent is that fixed fixture, with the same actual owner SID.
            if($manual -or $directPid -lt 1 -or [IO.Path]::GetFileName($directScript) -cne 'Invoke-CafeHostedCoreSetupChild.ps1'){
                return (Format-HostedObservation 'ManualControlInvocationFailed')
            }
            $direct=Get-CimInstance Win32_Process -Filter ('ProcessId='+$directPid) -ErrorAction SilentlyContinue
            $commandIdentity='-File "'+$directScript+'" -ExpectedSid '+$sid
            if(-not $direct -or $direct.Name -ine 'powershell.exe' -or -not $direct.CommandLine -or
               -not $direct.CommandLine.Contains($commandIdentity) -or
               (Invoke-CimMethod -InputObject $direct -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -cne $sid){
                return (Format-HostedObservation 'ManualControlInvocationFailed')
            }
            $parentPid=[int]$directPid;$parentSeen=$true;$ownerSeen=$true
        }
        $limit=if($manual){145}else{95}
        while($clock.Elapsed.TotalSeconds -lt $limit){
            if($pendingInvoke -and $pendingInvoke.IsFaulted){return (Format-HostedObservation 'ManualControlInvocationFailed')}
            $all=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue)
            foreach($row in $all){
                if($row.CommandLine -notmatch '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)'){continue}
                try{$body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))}catch{continue}
                $isParent=$body.Contains('Start-CafeGitHubCoreDesktop')
                $isChild=$body.Contains($expected) -and $body.Contains('$env:CAFE_MANAGED_LAUNCH=')
                if(-not $isParent -and -not $isChild){continue}
                if((Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -cne $sid){continue}
                $ownerSeen=$true
                if($isParent -and $directPid -eq 0){
                    $parentSeen=$true
                    if($parentPid -ne 0 -and $parentPid -ne $row.ProcessId){return (Format-HostedObservation 'ManualControlInvocationFailed')}
                    $parentPid=[int]$row.ProcessId
                    $startup=Get-Process -Id $row.ProcessId -ErrorAction SilentlyContinue
                    if($startup -and $startup.MainWindowTitle -ceq 'Cafe' -and $startup.CloseMainWindow()){
                        return 'CoreBootstrapErrorWindow'
                    }
                    if($manual -and $confirmed -and -not $outcome){
                        try{
                            $dialog=Find-HostedDialog $row.ProcessId 'Managed Cafe update'
                            $ok=Find-HostedControl $dialog 'OK' ([Windows.Automation.ControlType]::Button)
                            if($ok -and $ok.Current.IsEnabled){
                                $null=[CafeHostedCoreUiFixture]::InvokeAsync($ok)
                                $outcome=$true
                            }
                        }catch{}
                        if(-not $outcome){
                            $native=[CafeHostedCoreUiFixture]::FindDialogButton([uint32]$row.ProcessId,'Managed Cafe update','OK')
                            if($native -ne [IntPtr]::Zero){$null=[CafeHostedCoreUiFixture]::ClickAsync($native);$outcome=$true}
                        }
                    }
                }
                if(-not $isChild -or $parentPid -eq 0 -or $row.ParentProcessId -ne $parentPid){continue}
                $childSeen=$true
                $gui=Get-Process -Id $row.ProcessId -ErrorAction SilentlyContinue
                if(-not $gui){continue}
                if($gui.MainWindowHandle){$windowSeen=$true}
                if(-not $manual){
                    if($gui.MainWindowTitle -ceq 'CafeLauncher | CS2 Setup Center' -and $gui.CloseMainWindow()){return 'ObservedVerifiedCafeWindow'}
                    continue
                }
                # Only the exact genuine standard-user Windows child can own
                # the Settings control and confirmation used in this fixture.
                if($firstPid -ne 0 -and $gui.Id -eq $firstPid -and $requested -and -not $confirmed){
                    try{
                        $dialog=Find-HostedDialog $firstPid 'Update Managed Cafe'
                        $yes=Find-HostedControl $dialog 'Yes' ([Windows.Automation.ControlType]::Button)
                        if($yes -and $yes.Current.IsEnabled){
                            $null=[CafeHostedCoreUiFixture]::InvokeAsync($yes)
                            $confirmed=$true
                        }
                    }catch{}
                    if(-not $confirmed){
                        $native=[CafeHostedCoreUiFixture]::FindDialogButton([uint32]$firstPid,'Update Managed Cafe','Yes')
                        if($native -ne [IntPtr]::Zero){$null=[CafeHostedCoreUiFixture]::ClickAsync($native);$confirmed=$true}
                    }
                    continue
                }
                if($gui.MainWindowTitle -cne 'CafeLauncher | CS2 Setup Center' -or -not $gui.MainWindowHandle){continue}
                $titleSeen=$true
                if($firstPid -ne 0 -and $gui.Id -ne $firstPid){
                    # Closing a new visible window is not itself proof that it
                    # finished. Require the original process to have exited,
                    # the exact same verified parent and a bounded clean exit.
                    if($confirmed -and $outcome -and $firstProcess -and $firstProcess.HasExited){
                        # Get-Process does not retain an exit-code handle by
                        # default in Windows PowerShell 5.1; acquire it while
                        # this exact child is alive, before requesting close.
                        $null=$gui.Handle
                        if(-not $gui.CloseMainWindow()){continue}
                        if(-not $gui.WaitForExit(10000)){return (Format-HostedObservation 'ManualReopenedWindowExitTimeout')}
                        if($gui.ExitCode -ne 0){return (Format-HostedObservation 'ManualReopenedWindowExitUnconfirmed')}
                        return 'ObservedManualVerifiedCafeReopen'
                    }
                    continue
                }
                if($requested){continue}
                if($firstPid -eq 0){
                    $firstPid=$gui.Id
                    $firstProcess=$gui
                    $null=$firstProcess.Handle # retain the exact process identity across its exit
                }
                try{
                    $element=[Windows.Automation.AutomationElement]::FromHandle($gui.MainWindowHandle)
                    $settings=Find-HostedControl $element 'Settings' ([Windows.Automation.ControlType]::TabItem)
                    if($settings){
                        $settingsSeen=$true
                        $select=$settings.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern)
                        if(-not $select.Current.IsSelected){$select.Select()}
                        else{$selectedTab=$true}
                    }
                    $update=Find-HostedControl $element 'Update Managed Cafe' ([Windows.Automation.ControlType]::Button)
                    if($update -and $update.Current.IsEnabled -and -not $update.Current.IsOffscreen){
                        $buttonSeen=$true
                        $pendingInvoke=[CafeHostedCoreUiFixture]::InvokeAsync($update)
                        $requested=$true
                    }
                }catch{}
                if(-not $requested){
                    # Owner-drawn WinForms tabs sometimes omit the UIA TabItem.
                    # Only target the exact managed process/window, with one
                    # known three-tab control and one visible exact-text button.
                    $selection=[CafeHostedCoreUiFixture]::SelectSettingsTab($gui.MainWindowHandle,[uint32]$gui.Id)
                    if($selection -ne -2){$settingsSeen=$true}
                    if($selection -eq 2){
                        $selectedTab=$true
                        $button=[CafeHostedCoreUiFixture]::FindButton($gui.MainWindowHandle,[uint32]$gui.Id,'Update Managed Cafe')
                        if($button -ne [IntPtr]::Zero){
                            $buttonSeen=$true
                            $pendingInvoke=[CafeHostedCoreUiFixture]::ClickAsync($button)
                            $requested=$true
                        }
                    }
                }
            }
            Start-Sleep -Milliseconds 200
        }
        return (Format-HostedObservation 'ObserverTimeout')
    } -ArgumentList $ExpectedBat,$OwnerSid,([bool]$Manual),$DirectFixtureParentPid,$DirectFixtureScript
}
function Write-HostedCoreFailureMarkerSafe($Record){
    $type=$Record.Exception.GetType().Name
    if($type -cmatch '\A[A-Za-z0-9]+\z'){
        Write-Host ('FAIL: fixture '+$type+' line '+[int]$Record.InvocationInfo.ScriptLineNumber)
    }
}
$phase='standard user identity'
try{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $p=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.User.Value -cne $ExpectedSid -or $p.SessionId -eq 0 -or -not [Environment]::UserInteractive -or $id.IsSystem -or
           ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Expected non-admin interactive Windows identity.'
        }
    }finally{$p.Dispose();$id.Dispose()}
    foreach($key in @([Environment]::GetEnvironmentVariables().Keys)){
        if($key -match '\A(?:GH_TOKEN|GITHUB_TOKEN|ACTIONS_RUNTIME_TOKEN|ACTIONS_ID_TOKEN_REQUEST_TOKEN|CAFE_.*)\z'){
            [Environment]::SetEnvironmentVariable($key,$null,'Process')
        }
    }
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    if(-not $local -or -not $desktop -or $local -notmatch '(?i)\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\z'){
        throw 'The standard user does not own a clean throwaway profile.'
    }
    $env:LOCALAPPDATA=$local
    if(-not [IO.Directory]::Exists($desktop)){$null=[IO.Directory]::CreateDirectory($desktop)}
    $parent=Join-Path $local 'CafeLauncher'
    $managed=Join-Path $parent 'Managed'
    if([IO.Directory]::Exists($parent) -or [IO.File]::Exists((Join-Path $desktop 'Cafe.lnk'))){throw 'Nonempty disposable profile.'}
    Write-Host 'PHASE: fresh Windows standard user'
    $phase='independent setup and runtime proof'
    $trust=Join-Path $local 'CafeIndependentTestVerifier'
    $null=[IO.Directory]::CreateDirectory($trust)
    foreach($leaf in @('gh.exe','trusted-root.jsonl')){
        Copy-Item -LiteralPath (Join-Path (Join-Path $PSScriptRoot 'independent-trust') $leaf) -Destination $trust
    }
    $repo=Join-Path $PSScriptRoot 'trusted-checkout'
    Import-Module -Name (Join-Path $repo 'launcher\managed\CafeManagedGitHubCoreSetup.psm1') -DisableNameChecking
    $source=$FirstSource
    $version=$FirstVersion
    $setup=Join-Path $PSScriptRoot 'setup'
    $inputs=@{ArchivePath=(Join-Path $setup 'cafe-core-setup.zip');ProofPath=(Join-Path $setup 'core-setup-proof.jsonl');
        Version=$version;ApprovedSourceSha=$source;VerifierPath=(Join-Path $trust 'gh.exe');
        TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');
        IndependentVerifierSha256='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';
        IndependentRootSha256='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'}
    $verified=Invoke-CafeTrustedCoreSetupUpdate @inputs
    if($verified.Status -cne 'CoreSetupProofVerifiedNotInstalled' -or $verified.SourceSha -cne $source){
        throw 'Genuine setup proof did not verify before attempt.'
    }
    Write-Host 'PHASE: genuine setup proof verified'
    $phase='decline made no changes'
    $runtime=Join-Path $PSScriptRoot 'runtime'
    $pilot=@{}
    if(-not $Published){$pilot.ApprovedUnpublishedPilot=$true}
    $decline=Invoke-CafeTrustedCoreSetupUpdate @inputs @pilot -Install -WhatIf -ReleaseDirectory $runtime -MinimumVersion '2026.12.19.14'
    if($decline -cne 'NotApproved' -or [IO.Directory]::Exists($parent)){throw 'A declined setup would have written profile state.'}
    # Explicit test approval is supplied by the reviewed hosted test caller only.
    # This never relaxes the genuine proof or non-admin runtime checks.
    $phase='real standard user install'
    $fresh=Invoke-CafeTrustedCoreSetupUpdate @inputs @pilot -Install -Confirm:$false -ReleaseDirectory $runtime -MinimumVersion '2026.12.19.14'
    if($fresh.Status -cne 'Installed' -or $fresh.Shortcut -cne 'Created' -or $fresh.Runtime -cne $version){
        throw 'Independently verified setup did not return a completed standard-user install.'
    }
    $link=Join-Path $desktop 'Cafe.lnk'
    $entry=Join-Path $managed 'entry\cafe.bat'
    $expectedBat=Join-Path $parent ('GitHubRuntimeIntake\Core\cafe-core-runtime-'+$version+'\cafe.bat')
    if(-not [IO.File]::Exists($expectedBat) -or -not [IO.File]::Exists($entry) -or [IO.Directory]::Exists((Join-Path $parent 'HomeRemote'))){
        throw 'Wrong Core route state or unexpected Home payload.'
    }
    $shell=New-Object -ComObject WScript.Shell
    $shortcut=$shell.CreateShortcut($link)
    try{if($shortcut.TargetPath -ine $entry -or $shortcut.Arguments){throw 'Shortcut points outside its managed Core entry.'}}
    finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut);[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
    Write-Host 'PHASE: verified installer wrote actual Cafe shortcut'
    $phase='real Core desktop startup'
    $watch=Start-HostedCoreWindowObserver $expectedBat $ExpectedSid -Manual:($Scenario -ceq 'Manual')
    $proc=$null
    try{
        if($link -match '[%!?^&"]'){throw 'Unsafe fixture shortcut path.'}
        $info=[Diagnostics.ProcessStartInfo]::new($link)
        $info.UseShellExecute=$true
        $info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
        $info.WorkingDirectory=[IO.Path]::GetDirectoryName($link)
        # Use the actual installed .lnk, not a private shortcut to the
        # controller. Windows must resolve the stored target as it normally does.
        $proc=[Diagnostics.Process]::Start($info)
        $wait=if($Scenario -ceq 'Manual'){155000}else{105000}
        $exited=(-not $proc -or $proc.WaitForExit($wait))
        try{$observation=Receive-Job -Job $watch -Wait -ErrorAction Stop}
        catch{
            $phase='observer '+$_.Exception.GetType().Name+' line '+[int]$_.InvocationInfo.ScriptLineNumber
            throw
        }
        # Receive-Job can stream several records. Never lose the one bounded
        # state marker by implicitly comparing an array to a scalar, and never
        # log arbitrary job output (which may contain paths/process metadata).
        $rows=@($observation)
        $markers=@($rows|Where-Object {$_ -is [string] -and $_ -cmatch '^(?:(?:ObserverTimeout|ManualControlInvocationFailed|ManualReopenedWindowExitTimeout|ManualReopenedWindowExitUnconfirmed)-[01](?:-[01]){10}|CoreBootstrapErrorWindow|ObservedManualVerifiedCafeReopen|ObservedVerifiedCafeWindow)$'})
        $observation=if($rows.Count -eq 1 -and $markers.Count -eq 1){[string]$markers[0]}else{$null}
        if($observation){Write-Host ('PHASE: observer '+$observation)}
        elseif($rows.Count -eq 0){Write-Host 'PHASE: observer returned no marker'}
        else{Write-Host 'PHASE: observer output missing or ambiguous'}
        if(-not $exited){
            if($observation -cmatch '^(?:ObserverTimeout|ManualControlInvocationFailed|ManualReopenedWindowExitTimeout|ManualReopenedWindowExitUnconfirmed)-[01](?:-[01]){10}$'){$phase=$observation}
            elseif($observation -ceq 'ObservedManualVerifiedCafeReopen'){$phase='manual UI reopened and was closed but managed parent did not exit'}
            else{$phase='desktop timeout after observer '+$watch.State}
            throw 'Managed desktop did not finish.'
        }
        if($observation -ceq 'CoreBootstrapErrorWindow'){
            $phase='verified desktop bootstrap displayed its error'
            . (Join-Path $PSScriptRoot 'Get-HostedCoreBootstrapDiagnostic.ps1')
            Test-HostedCoreBootstrapFailure $managed $expectedBat $ExpectedSid $version $source $inputs
        }
        elseif(-not $observation){$phase='no managed UI was observed'}
        $wanted=if($Scenario -ceq 'Manual'){'ObservedManualVerifiedCafeReopen'}else{'ObservedVerifiedCafeWindow'}
        if(($proc -and $proc.ExitCode -ne 0) -or $observation -cne $wanted){
            if($observation -cmatch '^(?:ObserverTimeout|ManualControlInvocationFailed|ManualReopenedWindowExitTimeout|ManualReopenedWindowExitUnconfirmed)-[01](?:-[01]){10}$'){$phase=$observation}
            throw 'Real verified Cafe window could not be confirmed.'
        }
    }finally{
        if($proc){if(-not $proc.HasExited){$proc.Kill()};$proc.Dispose()}
        Remove-Job -Job $watch -Force
    }
    if($Published){Write-Host 'PASS: public immutable Core release enrolled, Desktop shortcut created and verified Cafe window opened.'}
    else{Write-Host 'PASS: genuine Core setup, current-user Cafe shortcut and real managed Cafe window.'}
    if($Scenario -ceq 'Manual'){Write-Host 'PASS: Settings Update Managed Cafe initiated verified Core check and reopened Cafe.'}
    if($Scenario -cin @('Update','Rollback')){
        $phase='genuine two-version Core trial'
        . (Join-Path $PSScriptRoot 'Invoke-HostedCoreUpgradeTrial.ps1')
        $tp=@{VerifierPath=$inputs.VerifierPath;TrustedRootPath=$inputs.TrustedRootPath;
            IndependentVerifierSha256=$inputs.IndependentVerifierSha256;IndependentRootSha256=$inputs.IndependentRootSha256}
        Invoke-HostedCoreUpgradeTrial $Scenario $version $source $NextVersion $NextSource $repo $PSScriptRoot $ExpectedSid $tp
    }
}catch{
    Write-Host ('FAIL: '+$phase)
    Write-HostedCoreFailureMarkerSafe $_
    exit 1
}
