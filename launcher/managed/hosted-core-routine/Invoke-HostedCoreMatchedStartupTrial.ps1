# Disposable exact-profile only. No production files, profile actions or proof shortcuts.
function Measure-HostedCoreMatchedWindow([string]$Link,[string]$ExpectedBat,[string]$OwnerSid,[string]$Version,[int]$Trial) {
    if($Version -cnotin @('2026.12.24.8','2026.12.25.1') -or $Trial -notin 1,2,3,4 -or
       $Link -notmatch '\\CafeCoreTest[a-f0-9]{8}\\Desktop\\Cafe\.lnk\z' -or
       $ExpectedBat -notmatch ('\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\\CafeLauncher\\GitHubRuntimeIntake\\Core\\cafe-core-runtime-'+[regex]::Escape($Version)+'\\cafe\.bat\z')){throw 'Wrong disposable matched startup route'}
    $my=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{if($my.User.Value -cne $OwnerSid -or ([Security.Principal.WindowsPrincipal]::new($my)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Wrong disposable matched startup owner'}}finally{$my.Dispose()}
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    if(-not ('CafeHostedMatchedWindowNativeV1' -as [type])){Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class CafeHostedMatchedWindowNativeV1 {
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    [DllImport("user32.dll",SetLastError=true)] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
}
"@}
    function Send-ExactMatchedMessage([IntPtr]$Handle,[uint32]$PidWitness,[uint32]$Message){
        $actual=[uint32]0;$null=[CafeHostedMatchedWindowNativeV1]::GetWindowThreadProcessId($Handle,[ref]$actual)
        if($Handle -eq [IntPtr]::Zero -or $actual -ne $PidWitness -or -not [CafeHostedMatchedWindowNativeV1]::PostMessage($Handle,$Message,[IntPtr]::Zero,[IntPtr]::Zero)){throw 'Exact matched window message failed'}
    }
    function Find-ExactMatchedChildren($Element,[string]$Name){
        $c=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,$Name)
        @($Element.FindAll([Windows.Automation.TreeScope]::Descendants,$c)|Where-Object {-not $_.Current.IsOffscreen})
    }
    $info=[Diagnostics.ProcessStartInfo]::new($Link);$info.UseShellExecute=$true;$info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden;$info.WorkingDirectory=[IO.Path]::GetDirectoryName($Link)
    $clock=[Diagnostics.Stopwatch]::StartNew();$proc=$null;$gui=$null;$window=$null;$handle=[IntPtr]::Zero;$dialogHandle=[IntPtr]::Zero;$pidWitness=[uint32]0
    $visible=-1L;$settled=-1L;$source='Unavailable';$appPaint=-1L;$appChecks=-1L
    try{
        $proc=[Diagnostics.Process]::Start($info)
        while($clock.ElapsedMilliseconds -lt 30000 -and -not $gui){
            foreach($row in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue)){
                if($row.CommandLine -notmatch '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)'){continue}
                try{$body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))}catch{continue}
                if(-not $body.Contains($ExpectedBat) -or -not $body.Contains('$env:CAFE_MANAGED_LAUNCH=')){continue}
                if((Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -cne $OwnerSid){continue}
                $p=Get-Process -Id $row.ProcessId -ErrorAction SilentlyContinue
                if($p -and $p.MainWindowTitle -ceq 'CafeLauncher | CS2 Setup Center' -and $p.MainWindowHandle){
                    $candidate=[Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
                    if($candidate.Current.ProcessId -eq $p.Id -and -not $candidate.Current.IsOffscreen){$gui=$p;$window=$candidate;$handle=$p.MainWindowHandle;$pidWitness=[uint32]$p.Id;$visible=$clock.ElapsedMilliseconds;break}
                }
                if($p){$p.Dispose()}
            }
            if(-not $gui){Start-Sleep -Milliseconds 100}
        }
        if(-not $gui){throw 'Exact managed startup window absent'}
        while($clock.ElapsedMilliseconds -lt 45000){
            if($gui.HasExited){throw 'Exact managed window exited before profile settled'}
            $footer=@(Find-ExactMatchedChildren $window '  CAFE | Checks finished | %TEMP%\CafeLauncher.log')
            if(-not $footer.Count){$footer=@(Find-ExactMatchedChildren $window 'CAFE | Checks finished | %TEMP%\CafeLauncher.log')}
            if($footer.Count -eq 1){
                $sources=@(foreach($pair in @(@('Read source: Backend API','Backend'),@('Read source: GitHub fallback','Mirror'),@('Read source: Local data','LocalFallback'),@('Read source: Local pending edits','LocalPending'))){if(@(Find-ExactMatchedChildren $window $pair[0]).Count -eq 1){$pair[1]}})
                if($sources.Count -eq 1){$source=$sources[0];$settled=$clock.ElapsedMilliseconds;break}
            }
            Start-Sleep -Milliseconds 100
        }
        if($settled -lt $visible){throw 'Startup checks or source label did not settle'}
        # A read-only diagnostic window reports app-internal timing. Only the
        # exact two numeric timing fields leave the disposable profile.
        $buttons=@(Find-ExactMatchedChildren $window 'Startup & API Timings')
        if($buttons.Count -eq 1 -and $buttons[0].Current.ControlType -eq [Windows.Automation.ControlType]::Button -and $buttons[0].Current.IsEnabled){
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
        Write-Host ("PHASE: matched $Version run $Trial visible $visible settled $settled source $source appPaint $appPaint appChecks $appChecks")
    }finally{
        if($dialogHandle -ne [IntPtr]::Zero){try{Send-ExactMatchedMessage $dialogHandle $pidWitness 0x0010}catch{}}
        if($handle -ne [IntPtr]::Zero){try{Send-ExactMatchedMessage $handle $pidWitness 0x0010}catch{}}
        if($gui){$gui.Dispose()};if($proc){$proc.Dispose()}
    }
}
