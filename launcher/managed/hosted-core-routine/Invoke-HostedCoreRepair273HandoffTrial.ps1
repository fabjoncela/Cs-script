#Requires -Version 5.1
# Disposable standard-user acceptance only, never a production operator.
function Invoke-HostedCoreRepair273HandoffTrial {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,
          [Parameter(Mandatory)][string]$FixtureRoot)
    $OriginalSetup='2026.12.26.10';$ApprovedSource='a1c1e4e56539af55f92d3adf8cf2d95a1efbf3df'
    $ErrorActionPreference='Stop'
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $local=[Environment]::GetFolderPath('LocalApplicationData');$desktop=[Environment]::GetFolderPath('DesktopDirectory')
    $common=[Environment]::GetFolderPath('CommonApplicationData')
    try{
        if($identity.User.Value -cne $ExpectedSid -or $identity.IsSystem -or ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::UserInteractive -or $local -notmatch '(?i)\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\z' -or -not $FixtureRoot.StartsWith($common.TrimEnd('\')+'\CafeCoreHostedPilot-',[StringComparison]::OrdinalIgnoreCase)){throw 'Disposable repair fixture authority required.'}
    }finally{$identity.Dispose()}
    $env:TEMP=Join-Path $local 'Temp';$env:TMP=$env:TEMP;$null=[IO.Directory]::CreateDirectory($env:TEMP)
    $parent=Join-Path $local 'CafeLauncher';$root=Join-Path $parent 'Managed';$link=Join-Path $desktop 'Cafe.lnk'
    $state=Join-Path $root 'github-core-state.v1';$receipt=Join-Path $root 'github-core-portable-redirect.v1';$entry=Join-Path $root 'entry\cafe.bat'
    $expectedBat=Join-Path $parent ('GitHubRuntimeIntake\Core\cafe-core-runtime-'+$OriginalSetup+'\cafe.bat')
    $gh=Join-Path $root 'github-core\trust\gh.exe';$trust=Join-Path $root 'github-core\trust\trusted-root.jsonl'
    if((Get-FileHash -LiteralPath $gh).Hash.ToLowerInvariant() -cne '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' -or (Get-FileHash -LiteralPath $trust).Hash.ToLowerInvariant() -cne '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940' -or (Get-AuthenticodeSignature -LiteralPath $gh).Status -ne 'Valid'){throw 'Independent installed verifier pins failed.'}
    $repair=Join-Path $FixtureRoot 'repair\Repair-Managed-Cafe-2026.12.26.10-to-2026.12.27.3.cmd'
    $restore=Join-Path $FixtureRoot 'restore\Restore-Managed-Cafe-2026.12.26.10-to-2026.12.27.3.cmd'
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
    $rows=@(
        @{Cmd=$repair;Sha='db057c218276123f483594cdc5d33bab004ddbcad4977b30b6ff079e540432d8';Size=34706;Proof='4f141cf9f8ec3c5e7cde811e434628991844bed3ea54776cb23ef68ef29ca1fb';ProofSize=11476;Dll='7301044d41548e11ee1bc6cea9095306c06791d9bfdec8f380363ce05d16639c'},
        @{Cmd=$restore;Sha='5bf083e827d0aaae1fcb06d161c8b052b096219f1269ee82d69337b88be3a98d';Size=34714;Proof='304bef92b0a3f6d2025c28f78c30ff4f8f5a872f517ac04dd3dd28f6f0fae6fa';ProofSize=11531;Dll='19954d2f973a373a014e35c2ffd3c7fe31db808587468a9fe3302504cfac21f1'})
    foreach($item in $rows){
        $dir=[IO.Path]::GetDirectoryName($item.Cmd);$proof=Join-Path $dir 'repair-companion-proof.jsonl';$dll=Join-Path $dir 'CafeCoreRepairPathFence27_3.dll'
        if(@([IO.Directory]::EnumerateFileSystemEntries($dir)).Count -ne 3){throw 'Exact 27.3 child companion inventory differs.'}
        foreach($pin in @(@($item.Cmd,$item.Sha,$item.Size),@($proof,$item.Proof,$item.ProofSize),@($dll,$item.Dll,9216))){
            $file=Get-Item -LiteralPath $pin[0]
            if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Exact child companion path differs.'}
            $lease=[IO.FileStream]::new($pin[0],'Open','Read','Read');$held.Add($lease)
            if($lease.Length -ne $pin[2] -or (Get-FileHash -LiteralPath $pin[0]).Hash.ToLowerInvariant() -cne $pin[1]){throw 'Exact held child companion bytes differ.'}
        }
        $text=[IO.File]::ReadAllText($item.Cmd,[Text.Encoding]::ASCII)
        $pinMatch=[regex]::Matches($text,'(?m)^    \$expected=''([a-f0-9]{64})''\r?$')
        $encodedMatch=[regex]::Matches($text,'(?m)^    \$encoded=''([A-Za-z0-9+/=]+)''\r?$')
        if($pinMatch.Count -ne 1 -or $encodedMatch.Count -ne 1 -or $pinMatch[0].Groups[1].Value -cne $item.Dll -or
            [Convert]::ToBase64String([IO.File]::ReadAllBytes($dll)) -cne $encodedMatch[0].Groups[1].Value){throw 'Embedded companion DLL differs from exact separately attested subject.'}
        foreach($target in @($item.Cmd,$dll)){
            & $gh attestation verify $target --bundle $proof --custom-trusted-root $trust --repo 'fabjoncela/Cs-script' --signer-workflow 'fabjoncela/Cs-script/.github/workflows/cafe-core-repair-273-handoff-review.yml' --signer-digest $ApprovedSource --source-ref 'refs/heads/main' --source-digest $ApprovedSource --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com | Out-Null
            if($LASTEXITCODE){throw 'Independent exact child CMD or DLL proof failed.'}
        }
    }
    Write-Host 'PASS: exact Core 27.3 repair and restore companion native DLL proofs verified.'
    $before=@{};foreach($path in @($state,$receipt,$entry,$link,$expectedBat)){$before[$path]=(Get-FileHash -LiteralPath $path).Hash}
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class CafeRepair273SmokeNative {
    [DllImport("user32.dll", SetLastError=true)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint flags, uint timeout, out UIntPtr result);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr h, int id);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    private delegate bool EnumWindowProc(IntPtr hwnd, IntPtr state);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowProc callback, IntPtr state);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr hwnd, EnumWindowProc callback, IntPtr state);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd, StringBuilder text, int capacity);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, StringBuilder l, uint flags, uint timeout, out UIntPtr result);
    private static string ReadText(IntPtr hwnd) {
        var text = new StringBuilder(512); UIntPtr result;
        return SendMessageTimeout(hwnd, 0x000D, (IntPtr)text.Capacity, text, 2, 200, out result) == IntPtr.Zero ? null : text.ToString();
    }
    // Exact process already witnessed at local default-No consent. Never accept another dialog.
    public static string AcknowledgeExactResult(uint owner, string expected) {
        if(owner == 0 || String.IsNullOrEmpty(expected)) return "InvalidResultIdentity";
        string state = "NoOwnedResult";
        EnumWindows(delegate(IntPtr hwnd, IntPtr unused) {
            uint pid; GetWindowThreadProcessId(hwnd,out pid);
            if(pid != owner || !IsWindowVisible(hwnd)) return true;
            var klass = new StringBuilder(40); GetClassName(hwnd,klass,klass.Capacity);
            if(klass.ToString() != "#32770" || ReadText(hwnd) != "Managed Cafe repair") return true;
            state = "OwnedDialogWithoutExactText";
            bool textMatches = false;
            EnumChildWindows(hwnd,delegate(IntPtr child,IntPtr ignored) {
                uint childPid; GetWindowThreadProcessId(child,out childPid);
                var kind = new StringBuilder(40); GetClassName(child,kind,kind.Capacity);
                if(childPid == owner && kind.ToString() == "Static" && ReadText(child) == expected) { textMatches = true; return false; }
                return true;
            },IntPtr.Zero);
            if(!textMatches) return true;
            // The success dialog is informational. Close only its exact full
            // text, never a window with any visible consent button.
            state = "ExactTextWithConsentControl";
            var yes = GetDlgItem(hwnd,6); var no = GetDlgItem(hwnd,7);
            if((yes != IntPtr.Zero && IsWindowVisible(yes)) || (no != IntPtr.Zero && IsWindowVisible(no))) return true;
            state = PostMessage(hwnd,0x0010,IntPtr.Zero,IntPtr.Zero) ? "ExactResultAcknowledged" : "ExactResultNotificationFailed";
            return false;
        },IntPtr.Zero);
        return state;
    }
}
'@
    function Find-RepairDialog($Launcher){
        foreach($row in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'"|Where-Object {$_.ParentProcessId -eq $Launcher.Id -and $_.CommandLine -like '*CAFE_REPAIR_SCRIPT*'})){
            if((Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid).Sid -cne $ExpectedSid){continue}
            $cond=[Windows.Automation.AndCondition]::new([Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$row.ProcessId),[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,'Managed Cafe repair'))
            $win=[Windows.Automation.AutomationElement]::RootElement.FindFirst([Windows.Automation.TreeScope]::Children,$cond)
            if($win -and -not $win.Current.IsOffscreen){return $win}
        }
    }
    function Find-RepairButton($Window,[string]$Name,[string]$Id){
        $cond=[Windows.Automation.AndCondition]::new([Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,$Name),[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::AutomationIdProperty,$Id))
        return $Window.FindFirst([Windows.Automation.TreeScope]::Descendants,$cond)
    }
    function Test-RepairDialogText($Window,[string]$Needle){
        $all=$Window.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)
        foreach($element in $all){if($element.Current.Name -and $element.Current.Name.Contains($Needle)){return $true}}
        return $false
    }
    function Read-RepairSmokePhases($Worker,$Trace){
        while($Trace.Line -and $Trace.Line.IsCompleted){
            $row=$Trace.Line.Result
            if($null -eq $row){$Trace.Line=$null;break}
            if($row -cmatch '^REPAIR_PHASE: (Declined|ConsentAccepted|TrustVerified|OperatorFilesVerified|SetupFilesVerified|OperatorImported|Failed|TransactionReturned (?:CoreEntryUpgraded|PreviousEntryRestored|AlreadyCoreEntryUpgraded|AlreadyPreviousEntryRestored|ExistingEntryNotVerified|DeferredBusy|EntryMaintenanceNotVerified|RecoveryRequired|ActiveCoreNotVerified|SameEntry|NotAuthorized|NewEntryMaintenanceCapabilityMissing|SetupVersionNotNewer|UnrecognizedResult))$'){
                $phase=$Matches[1]
                if($Trace.Rows.Count -ge 8){throw 'Unexpected excess repair diagnostics.'}
                $Trace.Rows.Add($phase)
                Write-Host ('PHASE: repair handoff '+$phase)
            }
            $Trace.Line=$Worker.StandardOutput.ReadLineAsync()
        }
    }
    function Run-RepairHandoff([string]$Path,[bool]$Accept,[bool]$Restore){
        $worker=$null
        $question=if($Restore){'Restore the previous verified Cafe entry?'}else{'Upgrade the verified Cafe entry for safe last-working recovery?'}
        $success=if($Restore){'The previous verified Cafe entry was restored. Open your existing Cafe shortcut.'}else{'The verified Cafe entry is ready. Open your existing Cafe shortcut.'}
        try{
            if($Path -match '[%!?^&"]'){throw 'Unexpected command path.'}
            $info=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'cmd.exe'),('/d /c ""'+$Path+'""'));$info.UseShellExecute=$false;$info.WorkingDirectory=[IO.Path]::GetDirectoryName($Path)
            $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
            $worker=[Diagnostics.Process]::Start($info);$worker.BeginErrorReadLine();$trace=@{Line=$worker.StandardOutput.ReadLineAsync();Rows=[Collections.Generic.List[string]]::new()};$sw=[Diagnostics.Stopwatch]::StartNew();$win=$null
            while($sw.Elapsed.TotalSeconds -lt 30){Read-RepairSmokePhases $worker $trace;$win=Find-RepairDialog $worker;if($win){break};if($worker.HasExited){throw 'No exact repair dialog.'};Start-Sleep -Milliseconds 200}
            if(-not $win -or -not (Test-RepairDialogText $win $question) -or -not (Test-RepairDialogText $win ('Original setup: '+$OriginalSetup))){throw 'Exact repair question not observed.'}
            $no=Find-RepairButton $win 'No' '7';$yes=Find-RepairButton $win 'Yes' '6'
            $handle=[IntPtr]$win.Current.NativeWindowHandle;$pidWitness=[uint32]0;$default=[UIntPtr]::Zero
            $null=[CafeRepair273SmokeNative]::GetWindowThreadProcessId($handle,[ref]$pidWitness)
            $sent=[CafeRepair273SmokeNative]::SendMessageTimeout($handle,0x400,[IntPtr]::Zero,[IntPtr]::Zero,2,1000,[ref]$default)
            if(-not $no -or -not $yes -or -not $no.Current.IsEnabled -or -not $yes.Current.IsEnabled -or $pidWitness -ne $win.Current.ProcessId -or $sent -eq [IntPtr]::Zero -or $default.ToUInt64() -ne 0x534B0007){throw 'Default-No consent not observed.'}
            $resultOwner=[uint32]$pidWitness
            $button=if($Accept){$yes}else{$no};$button.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
            if(-not $Accept){if(-not $worker.WaitForExit(10000) -or $worker.ExitCode -ne 0){throw 'Repair decline did not finish.'};Read-RepairSmokePhases $worker $trace;if($trace.Rows -cnotcontains 'Declined'){throw 'Exact decline diagnostic missing.'};return}

            $sw.Restart()
            $reportedResultState=$null
            $expected=if($Restore){'TransactionReturned PreviousEntryRestored'}else{'TransactionReturned CoreEntryUpgraded'}
            while($sw.Elapsed.TotalSeconds -lt 240){
                Read-RepairSmokePhases $worker $trace
                $terminal=@($trace.Rows|Where-Object {$_ -clike 'TransactionReturned *' -or $_ -ceq 'Failed'})
                if($terminal.Count -and $terminal[0] -cne $expected){throw 'Repair returned explicit failure.'}
                if($worker.HasExited){throw 'Repair exited before success message.'}
                $nativeResult=if($terminal.Count -eq 1 -and $terminal[0] -ceq $expected){[CafeRepair273SmokeNative]::AcknowledgeExactResult($resultOwner,$success)}else{'AwaitExactTerminal'}
                if($nativeResult -cne $reportedResultState){
                    Write-Host ('PHASE:'+' repair result observer '+$nativeResult)
                    $reportedResultState=$nativeResult
                }
                if($nativeResult -ceq 'ExactResultAcknowledged'){
                    if(-not $worker.WaitForExit(10000) -or $worker.ExitCode -ne 0){throw 'Repair reported failure rather than exact success.'}
                    Read-RepairSmokePhases $worker $trace
                    if($trace.Rows -cnotcontains $expected){throw 'Exact successful transaction diagnostic missing.'};return
                }
                Start-Sleep -Milliseconds 250
            }
            throw 'Repair result timed out.'
        }finally{
            if($worker){
                if(-not $worker.HasExited){
                    # Only the exact owned handoff dialog may be dismissed, never accept on timeout.
                    try{$w=Find-RepairDialog $worker;if($w){$cancel=Find-RepairButton $w 'No' '7';if($cancel -and $cancel.Current.IsEnabled){$cancel.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()}}}catch{}
                    $null=$worker.WaitForExit(3000)
                }
                $worker.Dispose()
            }
        }
    }
    function Assert-RepairRetained([bool]$Previous){
        foreach($path in @($state,$link,$expectedBat)){if((Get-FileHash -LiteralPath $path).Hash -cne $before[$path]){throw 'Repair changed retained runtime or shortcut.'}}
        if(([IO.Directory]::Exists((Join-Path $parent 'HomeRemote'))) -or ([IO.File]::Exists((Join-Path $root 'github-core-entry-maintenance.v1')))){throw 'Unexpected Home state or pending repair journal.'}
        $same=((Get-FileHash -LiteralPath $entry).Hash -ceq $before[$entry]);if($same -ne $Previous){throw 'Stable entry direction was not verified.'}
    }
    function Show-RetainedCafe {
        $observer=Start-HostedCoreWindowObserver $expectedBat $ExpectedSid;$proc=$null
        try{
            $info=[Diagnostics.ProcessStartInfo]::new($link);$info.UseShellExecute=$true;$info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden;$info.WorkingDirectory=$desktop
            $proc=[Diagnostics.Process]::Start($info);if($proc -and -not $proc.WaitForExit(105000)){throw 'Retained Cafe window did not finish.'}
            if((Receive-Job -Job $observer -Wait) -cne 'ObservedVerifiedCafeWindow' -or ($proc -and $proc.ExitCode -ne 0)){throw 'Retained Cafe did not open through actual shortcut.'}
        }finally{if($proc){if(-not $proc.HasExited){$proc.Kill()};$proc.Dispose()};Remove-Job -Job $observer -Force}
    }
    Run-RepairHandoff $repair $false $false;Assert-RepairRetained $true
    if((Get-FileHash -LiteralPath $receipt).Hash -cne $before[$receipt]){throw 'Decline changed protected redirect receipt.'}
    Write-Host 'PHASE: actual default No left exact entry and receipt unchanged'
    Run-RepairHandoff $repair $true $false;Assert-RepairRetained $false;Show-RetainedCafe;Assert-RepairRetained $false
    Write-Host 'PHASE: actual repair Yes opened retained verified Core through existing shortcut'
    Run-RepairHandoff $restore $true $true;Assert-RepairRetained $true;Show-RetainedCafe;Assert-RepairRetained $true
    foreach($item in $rows){
        $dir=[IO.Path]::GetDirectoryName($item.Cmd)
        foreach($pin in @(@($item.Cmd,$item.Sha),@((Join-Path $dir 'CafeCoreRepairPathFence27_3.dll'),$item.Dll),@((Join-Path $dir 'repair-companion-proof.jsonl'),$item.Proof))){
            if((Get-FileHash -LiteralPath $pin[0]).Hash.ToLowerInvariant() -cne $pin[1]){throw 'Held companion readback changed.'}
        }
    }
    Write-Host 'PASS: exact repair No, Yes and Restore preserved the selected Core runtime and existing shortcut.'
    }finally{foreach($lease in $held){$lease.Dispose()}}
}
