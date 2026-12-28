# Disposable exact-profile only. No production files, profile actions or proof shortcuts.
function Read-CafeHostedCoreNumericStages([string]$stageText,[string]$source){
    $compile=$null;$layout=$null
    if($stageText.Length -gt 450 -or $stageText -cnotmatch '\ACafeStartupStagesV[12] entryBeforeProof=([0-9]{1,6}) proof=([0-9]{1,6}) proofToPreflight=([0-9]{1,6}) preflight=([0-9]{1,6}) spawnPrep=([0-9]{1,6}) hostBoot=([0-9]{1,6}) childReverify=([0-9]{1,6}) payloadPrep=([0-9]{1,6}) payloadParse=([0-9]{1,6}) uiShown=([0-9]{1,6}) uiPaint=([0-9]{1,6}) profileSettled=([0-9]{1,6}) checksSettled=([0-9]{1,6})(?: startupCompile=([0-9]{1,6}) dashboardLayout=([0-9]{1,6}))? source=(Backend|GitHubMirror|LocalFallback|LocalPending)\z'){
        throw 'Missing exact numeric stage evidence'
    }
    $values=@(1..13|ForEach-Object {[long]$Matches[$_]});$stageSource=$Matches[16]
    $hasDetail=$Matches.ContainsKey(14) -and $Matches.ContainsKey(15)
    if($hasDetail -ne $stageText.StartsWith('CafeStartupStagesV2 ',[StringComparison]::Ordinal)){throw 'Diagnostic stage version and detail mismatch'}
    if($hasDetail){
        $compile=[long]$Matches[14];$layout=[long]$Matches[15]
        if($compile -gt 120000 -or $layout -gt 120000 -or $compile+$layout -gt ($values[10]+2)){throw 'Inconsistent nonoverlapping compile/layout stages'}
    }
    if(@($values|Where-Object {$_ -gt 120000}).Count -or $stageSource -cne $(if($source -ceq 'Mirror'){'GitHubMirror'}else{$source})){throw 'Inconsistent bounded diagnostic stages or source'}
    return [pscustomobject]@{Values=$values;Source=$stageSource;HasDetail=$hasDetail;Compile=$compile;Layout=$layout}
}
# Closed, diagnostic-only categories for an absent exact main window. No
# caption, HWND, process ID, path, command line or exception leaves this helper.
function Resolve-CafeHostedSplashWindowFailure([bool]$MainVisible,[bool]$MainOffscreen,[bool]$KnownErrorVisible,[bool]$OtherVisible){
    if($KnownErrorVisible){return 'KnownStartupErrorWindow'}
    if($MainVisible){return 'MainVisibleNotSelected'}
    if($MainOffscreen){return 'MainOffscreen'}
    if($OtherVisible){return 'OtherWindowOnly'}
    return 'NoMatchedVisibleWindow'
}
function Get-CafeHostedSplashLaunchFailure([bool]$PayloadObserved,[object[]]$LastExactPayloads,[string]$ExpectedBat,[string]$OwnerSid){
    if(-not $LastExactPayloads.Count){if($PayloadObserved){return 'PayloadNoLongerObserved'};return 'PayloadNotObserved'}
    if($LastExactPayloads.Count -ne 1){return 'AmbiguousPayload'}
    try{
        # Revalidate the last exact payload process and creation identity before
        # any native/UIA inspection, so a recycled PID cannot identify a window.
        $exact=$LastExactPayloads[0];$witness=[uint32]$exact.ProcessId
        $rows=@(Get-CimInstance Win32_Process -Filter "ProcessId=$witness" -ErrorAction Stop)
        if($rows.Count -ne 1 -or -not $exact.CreationDate -or $rows[0].CreationDate -ne $exact.CreationDate){return 'PayloadNoLongerObserved'}
        $row=$rows[0]
        if($row.CommandLine -notmatch '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)'){return 'NativeObservationUnavailable'}
        $body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))
        if(-not $body.Contains($ExpectedBat) -or -not $body.Contains('$env:CAFE_MANAGED_LAUNCH=') -or
           (Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -ErrorAction Stop).Sid -cne $OwnerSid){return 'NativeObservationUnavailable'}
        $condition=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$witness)
        $windows=[Windows.Automation.AutomationElement]::RootElement.FindAll([Windows.Automation.TreeScope]::Children,$condition)
        if($windows.Count -gt 8){return 'NativeObservationUnavailable'}
        $mainVisible=$false;$mainOffscreen=$false;$knownError=$false;$otherVisible=$false
        foreach($element in $windows){
            $current=$element.Current;$windowHandle=[IntPtr]$current.NativeWindowHandle;$actual=[uint32]0
            $null=[CafeHostedMatchedWindowNativeV1]::GetWindowThreadProcessId($windowHandle,[ref]$actual)
            if($windowHandle -eq [IntPtr]::Zero -or $actual -ne $witness -or $current.ProcessId -ne $witness){return 'NativeObservationUnavailable'}
            if($current.Name -ceq 'CafeLauncher | CS2 Setup Center'){
                if($current.IsOffscreen){$mainOffscreen=$true}else{$mainVisible=$true}
            }elseif(-not $current.IsOffscreen){
                if($current.Name -cin @('Cafe','CafeLauncher Startup Error')){$knownError=$true}else{$otherVisible=$true}
            }
        }
        Resolve-CafeHostedSplashWindowFailure $mainVisible $mainOffscreen $knownError $otherVisible
    }catch{return 'NativeObservationUnavailable'}
}
function Measure-HostedCoreMatchedWindow([string]$Link,[string]$ExpectedBat,[string]$OwnerSid,[string]$Version,[int]$Trial,[switch]$RequireStages,[switch]$Post370Comparison,[switch]$SplashComparison,[switch]$ManagedSplashComparison,[switch]$RequireCompileLayout) {
    $stageVersions=if($ManagedSplashComparison){@('2026.12.28.4','2026.12.29.1')}elseif($SplashComparison){@('2026.12.28.2','2026.12.28.3','2026.12.28.4')}elseif($RequireCompileLayout){if($Post370Comparison){@('2026.12.26.3','2026.12.26.4')}else{@('2026.12.26.2')}}elseif($Post370Comparison){@('2026.12.25.3','2026.12.26.1')}else{@('2026.12.25.2','2026.12.25.3')}
    if(($ManagedSplashComparison -and -not $SplashComparison) -or ($SplashComparison -and (-not $Post370Comparison -or -not $RequireStages)) -or ($RequireCompileLayout -and -not $RequireStages) -or ($Post370Comparison -and -not $RequireStages) -or ($RequireStages -and ($Version -cnotin $stageVersions -or $Trial -notin 1,2,3)) -or (-not $RequireStages -and $Version -cnotin @('2026.12.24.8','2026.12.25.1')) -or $Trial -notin 1,2,3,4 -or
       $Link -notmatch '\\CafeCoreTest[a-f0-9]{8}\\Desktop\\Cafe\.lnk\z' -or
       $ExpectedBat -notmatch ('\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\\CafeLauncher\\GitHubRuntimeIntake\\Core\\cafe-core-runtime-'+[regex]::Escape($Version)+'\\cafe\.bat\z')){throw 'Wrong disposable matched startup route'}
    $my=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{if($my.User.Value -cne $OwnerSid -or ([Security.Principal.WindowsPrincipal]::new($my)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Wrong disposable matched startup owner'}}finally{$my.Dispose()}
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,Accessibility
    if(-not ('CafeHostedMatchedWindowNativeV1' -as [type])){Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class CafeHostedMatchedWindowNativeV1 {
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    [DllImport("user32.dll",SetLastError=true)] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
    [DllImport("oleacc.dll")] public static extern int AccessibleObjectFromWindow(IntPtr h,uint objectId,ref Guid iid,[MarshalAs(UnmanagedType.Interface)] out object obj);
    // Diagnostic only: inspect bounded exact-PID native HWNDs, never activate, wait,
    // move, send a message, or expose a caption, handle, PID or other window.
    private delegate bool EnumFn(IntPtr h, IntPtr data);
    [StructLayout(LayoutKind.Sequential)] private struct RECT { public int l,t,r,b; }
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumFn callback,IntPtr data);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h,System.Text.StringBuilder value,int count);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h,System.Text.StringBuilder value,int count);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr h);
    [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr h,uint cmd);
    [DllImport("user32.dll",EntryPoint="GetWindowLongW")] private static extern int GetWindowLong(IntPtr h,int idx);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr h,out RECT rect);
    [DllImport("user32.dll")] private static extern IntPtr MonitorFromWindow(IntPtr h,uint flags);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr h,uint attr,out int value,uint count);
    private static bool SamePid(IntPtr h,uint pid){uint actual;return h!=IntPtr.Zero&&GetWindowThreadProcessId(h,out actual)!=0&&actual==pid;}
    public static bool IsExactFcClass(string cls){return cls!=null&&System.Text.RegularExpressions.Regex.IsMatch(cls,@"\ACafeFcSplash[0-9a-f]{32}\z",System.Text.RegularExpressions.RegexOptions.CultureInvariant);}
    private static string Text(IntPtr h,bool cls){var b=new System.Text.StringBuilder(128);int n=cls?GetClassName(h,b,b.Capacity):GetWindowText(h,b,b.Capacity);return n>0?b.ToString():"";}
    public static string ObserveFcBeforeMain(uint pid){
        if(pid==0)return "Unavailable";
        try{
            bool splash=false,main=false,invalid=false;int seen=0,matched=0,popups=0;
            EnumFn cb=delegate(IntPtr h,IntPtr data){try{
                if(++seen>2048){invalid=true;return false;}
                if(!SamePid(h,pid))return true;
                if(++matched>8){invalid=true;return false;}
                if(!IsWindowVisible(h))return true;
                string name=Text(h,false);
                if(name=="CafeLauncher | CS2 Setup Center"){main=true;return true;}
                string cls=Text(h,true);
                if(!IsExactFcClass(cls))return true;
                if(++popups>1||name!="FC"){invalid=true;return false;}
                IntPtr owner=GetWindow(h,4);int ex=GetWindowLong(h,-20);int mask=0x80|0x08000000|0x20|0x80000;RECT rect;int cloaked;
                if(!SamePid(owner,pid)||IsWindowVisible(owner)||IsWindowEnabled(h)||(ex&mask)!=mask||
                   !GetWindowRect(h,out rect)||rect.r<=rect.l||rect.b<=rect.t||rect.r-rect.l>512||rect.b-rect.t>512||
                   MonitorFromWindow(h,0)==IntPtr.Zero||DwmGetWindowAttribute(h,14,out cloaked,4)!=0||cloaked!=0){invalid=true;return false;}
                splash=true;return true;
            }catch{invalid=true;return false;}};
            bool result=EnumWindows(cb,IntPtr.Zero);GC.KeepAlive(cb);
            if(!result||invalid)return "Unavailable";
            return splash&&!main?"ObservedBeforeMain":"NotObserved";
        }catch{return "Unavailable";}
    }
    public static string ObserveMainOwner(IntPtr h,uint pid){
        try{if(!SamePid(h,pid)||!IsWindowVisible(h)||Text(h,false)!="CafeLauncher | CS2 Setup Center")return "Unavailable";return GetWindow(h,4)==IntPtr.Zero?"Ownerless":"Owned";}
        catch{return "Unavailable";}
    }
}
"@}
    function Get-ExactNativeFcProcessKey($Row,$Process){
        # A native snapshot is supplemental only; do not attach to a recycled PID.
        try{
            if(-not $Process -or -not $Row.CreationDate -or $Process.Id -ne $Row.ProcessId -or $Process.HasExited){return ''}
            $actual=$Process.StartTime.ToUniversalTime();$expected=([DateTime]$Row.CreationDate).ToUniversalTime()
            if([Math]::Abs(($actual-$expected).TotalMilliseconds) -gt 10){return ''}
            return ([string]$Process.Id+':'+[string]$actual.Ticks)
        }catch{return ''}
    }
    function Send-ExactMatchedMessage([IntPtr]$Handle,[uint32]$PidWitness,[uint32]$Message){
        $actual=[uint32]0;$null=[CafeHostedMatchedWindowNativeV1]::GetWindowThreadProcessId($Handle,[ref]$actual)
        if($Handle -eq [IntPtr]::Zero -or $actual -ne $PidWitness -or -not [CafeHostedMatchedWindowNativeV1]::PostMessage($Handle,$Message,[IntPtr]::Zero,[IntPtr]::Zero)){throw 'Exact matched window message failed'}
    }
    function Find-ExactMatchedChildren($Element,[string]$Name){
        $c=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,$Name)
        @($Element.FindAll([Windows.Automation.TreeScope]::Descendants,$c)|Where-Object {-not $_.Current.IsOffscreen})
    }
    function Read-ExactStageDescription($Element,[uint32]$PidWitness){
        if(-not $Element -or $Element.Current.ProcessId -ne $PidWitness){return ''}
        $help='';try{$help=[string]$Element.Current.HelpText}catch{}
        if($help -cmatch '^CafeStartupStagesV[12] '){return $help}
        # WinForms MSAA may expose AccessibleDescription instead of UIA HelpText.
        # Read only the exact footer's native HWND and never another window.
        $hwnd=[IntPtr]$Element.Current.NativeWindowHandle;$actual=[uint32]0
        $null=[CafeHostedMatchedWindowNativeV1]::GetWindowThreadProcessId($hwnd,[ref]$actual)
        if($hwnd -eq [IntPtr]::Zero -or $actual -ne $PidWitness){return ''}
        $iid=[Guid]'618736e0-3c3d-11cf-810c-00aa00389b71';$obj=$null
        try{
            if([CafeHostedMatchedWindowNativeV1]::AccessibleObjectFromWindow($hwnd,[uint32]4294967292,[ref]$iid,[ref]$obj) -eq 0 -and $obj){
                return [string]$obj.accDescription(0)
            }
        }catch{}finally{if($obj -and [Runtime.InteropServices.Marshal]::IsComObject($obj)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($obj)}}
        return ''
    }
    $info=[Diagnostics.ProcessStartInfo]::new($Link);$info.UseShellExecute=$true;$info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden;$info.WorkingDirectory=[IO.Path]::GetDirectoryName($Link)
    $clock=[Diagnostics.Stopwatch]::StartNew();$proc=$null;$gui=$null;$window=$null;$handle=[IntPtr]::Zero;$dialogHandle=[IntPtr]::Zero;$pidWitness=[uint32]0
    $payloadObserved=$false;$lastExactPayloads=@()
    $nativeFcByIdentity=@{};$nativeFcReadFailed=@{};$nativeFcStatus='NotObserved';$nativeFcMs=-1L;$nativeMainOwner='Unavailable'
    $visible=-1L;$settled=-1L;$source='Unavailable';$appPaint=-1L;$appChecks=-1L;$stageText=''
    try{
        $proc=[Diagnostics.Process]::Start($info)
        while($clock.ElapsedMilliseconds -lt 30000 -and -not $gui){
            if($SplashComparison){$lastExactPayloads=@()}
            foreach($row in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue)){
                if($row.CommandLine -notmatch '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)'){continue}
                try{$body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))}catch{continue}
                if(-not $body.Contains($ExpectedBat) -or -not $body.Contains('$env:CAFE_MANAGED_LAUNCH=')){continue}
                if((Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -cne $OwnerSid){continue}
                if($SplashComparison){$payloadObserved=$true;$lastExactPayloads+=@{ProcessId=$row.ProcessId;CreationDate=$row.CreationDate}}
                $p=Get-Process -Id $row.ProcessId -ErrorAction SilentlyContinue
                if($p -and $p.MainWindowTitle -ceq 'CafeLauncher | CS2 Setup Center' -and $p.MainWindowHandle){
                    $candidate=[Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
                    if($candidate.Current.ProcessId -eq $p.Id -and -not $candidate.Current.IsOffscreen){
                        $gui=$p;$window=$candidate;$handle=$p.MainWindowHandle;$pidWitness=[uint32]$p.Id;$visible=$clock.ElapsedMilliseconds
                        if($SplashComparison){
                            $key=Get-ExactNativeFcProcessKey $row $p
                            if($key){
                                $nativeMainOwner=[CafeHostedMatchedWindowNativeV1]::ObserveMainOwner($handle,$pidWitness)
                                if($nativeFcByIdentity.ContainsKey($key) -and $nativeFcByIdentity[$key] -lt $visible){$nativeFcStatus='ObservedBeforeMain';$nativeFcMs=$nativeFcByIdentity[$key]}
                                elseif($nativeFcReadFailed.ContainsKey($key)){$nativeFcStatus='Unavailable'}
                            }else{$nativeFcStatus='Unavailable'}
                        }
                        break
                    }
                }
                if($SplashComparison -and $p){
                    $key=Get-ExactNativeFcProcessKey $row $p
                    if($key -and -not $nativeFcByIdentity.ContainsKey($key) -and $nativeFcByIdentity.Count -lt 8 -and $nativeFcReadFailed.Count -lt 8){
                        $read=[CafeHostedMatchedWindowNativeV1]::ObserveFcBeforeMain([uint32]$p.Id)
                        if($read -ceq 'ObservedBeforeMain'){$nativeFcByIdentity[$key]=$clock.ElapsedMilliseconds}
                        elseif($read -ceq 'Unavailable'){$nativeFcReadFailed[$key]=$true}
                    }
                }
                if($p){$p.Dispose()}
            }
            if(-not $gui){Start-Sleep -Milliseconds 100}
        }
        if(-not $gui){
            # One bounded read-only snapshot on failure only. The exact
            # existing title/owner/native-handle acceptance remains unchanged.
            if($SplashComparison){Write-Host ('PHASE: splash launch diagnostic '+(Get-CafeHostedSplashLaunchFailure $payloadObserved $lastExactPayloads $ExpectedBat $OwnerSid))}
            throw 'Exact managed startup window absent'
        }
        if($SplashComparison){
            # Preserve the original visible/settled timestamps and acceptance.
            # Missing observations may be quick suppression OR polling gaps.
            Write-Host ("PHASE: native FC $Version run $Trial $nativeFcStatus ms $nativeFcMs main $nativeMainOwner")
        }
        while($clock.ElapsedMilliseconds -lt 45000){
            if($gui.HasExited){throw 'Exact managed window exited before profile settled'}
            $footer=@(Find-ExactMatchedChildren $window '  CAFE | Checks finished | %TEMP%\CafeLauncher.log')
            if(-not $footer.Count){$footer=@(Find-ExactMatchedChildren $window 'CAFE | Checks finished | %TEMP%\CafeLauncher.log')}
            if($footer.Count -eq 1){
                $sources=@(foreach($pair in @(@('Read source: Backend API','Backend'),@('Read source: GitHub fallback','Mirror'),@('Read source: Local data','LocalFallback'),@('Read source: Local pending edits','LocalPending'))){if(@(Find-ExactMatchedChildren $window $pair[0]).Count -eq 1){$pair[1]}})
                if($sources.Count -eq 1){
                    $source=$sources[0]
                    if($RequireStages){$stageText=Read-ExactStageDescription $footer[0] $pidWitness;if($stageText -cnotmatch '^CafeStartupStagesV[12] '){Start-Sleep -Milliseconds 100;continue}}
                    $settled=$clock.ElapsedMilliseconds;break
                }
            }
            Start-Sleep -Milliseconds 100
        }
        if($settled -lt $visible){if($RequireStages){Write-Host 'FAIL: exact diagnostic stage footer or source did not settle'};throw 'Startup checks or source label did not settle'}
        if($RequireStages){
            $stages=Read-CafeHostedCoreNumericStages $stageText $source
            $values=$stages.Values;$stageSource=$stages.Source
            if($RequireCompileLayout -and -not $stages.HasDetail){throw 'Expected exact V2 compile/layout observation'}
            if($stages.HasDetail){Write-Host ("PHASE: compile-layout $Trial compile "+$stages.Compile+" layout "+$stages.Layout)}
            Write-Host ("PHASE: stages $Trial entry "+$values[0]+" proof "+$values[1]+" gap "+$values[2]+" preflight "+$values[3]+" spawn "+$values[4]+" host "+$values[5]+" reverify "+$values[6])
            Write-Host ("PHASE: stages $Trial prep "+$values[7]+" parse "+$values[8]+" shown "+$values[9]+" paint "+$values[10]+" profile "+$values[11]+" checks "+$values[12]+" source "+$stageSource)
        }
        # A read-only diagnostic window reports app-internal timing. Only the
        # exact two numeric timing fields leave the disposable profile.
        $buttons=@(Find-ExactMatchedChildren $window 'Startup & API Timings')
        if(-not $RequireStages -and $buttons.Count -eq 1 -and $buttons[0].Current.ControlType -eq [Windows.Automation.ControlType]::Button -and $buttons[0].Current.IsEnabled){
            $button=[IntPtr]$buttons[0].Current.NativeWindowHandle
            if($button -ne [IntPtr]::Zero){
                Send-ExactMatchedMessage $button $pidWitness 0x00F5
                $until=[Diagnostics.Stopwatch]::StartNew()
                $condition=[Windows.Automation.AndCondition]::new([Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$pidWitness),[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,'Startup & API Timings'))
                while($until.ElapsedMilliseconds -lt 4000){
                    $dialog=[Windows.Automation.AutomationElement]::RootElement.FindFirst([Windows.Automation.TreeScope]::Children,$condition)
                    if($dialog -and -not $dialog.Current.IsOffscreen){
                        $dialogHandle=[IntPtr]$dialog.Current.NativeWindowHandle
                        $texts=$dialog.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::Text))
                        foreach($item in $texts){if($item.Current.Name -cmatch '^First dashboard paint: ([0-9,.]+) ms\s+\|\s+Startup checks: ([0-9,.]+) ms \(complete\)'){
                            $appPaint=[long][double]::Parse($Matches[1],[Globalization.CultureInfo]::InvariantCulture);$appChecks=[long][double]::Parse($Matches[2],[Globalization.CultureInfo]::InvariantCulture);break
                        }}
                        if($appPaint -ge 0 -and $appChecks -ge $appPaint){break}
                    }
                    Start-Sleep -Milliseconds 150
                }
            }
        }
        if($dialogHandle -ne [IntPtr]::Zero){Send-ExactMatchedMessage $dialogHandle $pidWitness 0x0010;$dialogHandle=[IntPtr]::Zero;Start-Sleep -Milliseconds 150}
        Send-ExactMatchedMessage $handle $pidWitness 0x0010;$handle=[IntPtr]::Zero
        if($proc -and (-not $proc.WaitForExit(15000) -or $proc.ExitCode -ne 0)){throw 'Matched shortcut did not close normally'}
        if(-not $gui.WaitForExit(15000)){throw 'Matched exact managed window did not exit'}
        if($SplashComparison -and $Trial -eq 1){
            if($visible -lt 0 -or $visible -gt 95000){throw 'Invalid observed first-window timing'}
            Write-Host ('PHASE: exact first visible window '+$Version+' observed in '+$visible+' ms')
        }
        Write-Host ("PHASE: matched $Version run $Trial visible $visible settled $settled source $source appPaint $appPaint appChecks $appChecks")
    }finally{
        if($dialogHandle -ne [IntPtr]::Zero){try{Send-ExactMatchedMessage $dialogHandle $pidWitness 0x0010}catch{}}
        if($handle -ne [IntPtr]::Zero){try{Send-ExactMatchedMessage $handle $pidWitness 0x0010}catch{}}
        if($gui){$gui.Dispose()};if($proc){$proc.Dispose()}
    }
}
