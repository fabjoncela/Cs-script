#Requires -Version 5.1
# Hosted-only acceptance of the real verified Core banner. Dot-source only from
# the disposable standard-user supervisor after genuine .6 setup is installed.
# Network delivery is substituted with a real independently verified .7 artifact.
function Start-HostedCoreBackgroundOfferObserver([string]$ExpectedBat,[string]$OwnerSid,[int]$FixtureParent,[string]$FixtureScript,
    [ValidateSet('Decline','Accept','Close')][string]$Decision,[string]$CandidateVersion,[string]$ReadyFlag){
    Start-Job -ScriptBlock {
        param($expected,$sid,$parent,$scriptPath,$decision,$version,$flag)
        $ErrorActionPreference='Stop'
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $trace=$flag+'.trace'
        function Record-ObserverPhase([string]$Phase){
            if($Phase -cnotin @('ObserverStart','RootObserved','PendingSeen','OfferClickPosted','ConsentDialogSeen','OwnedErrorDialogSeen','YesPosted','NoPosted','ChildExit43','UnexpectedExit','ClosingRoot','RootClosed','ObserverTimeout','CleanupModalCancel','CleanupRootClose','CleanupUnconfirmed','CleanupExited')){throw 'Unexpected observer phase.'}
            $attrs=[IO.File]::GetAttributes([IO.Path]::GetDirectoryName($trace))
            if($attrs -band [IO.FileAttributes]::ReparsePoint){throw 'Observer scratch redirected.'}
            if([IO.File]::Exists($trace)){
                if(([IO.File]::GetAttributes($trace) -band [IO.FileAttributes]::ReparsePoint) -or [IO.FileInfo]::new($trace).Length -gt 2048){throw 'Observer trace invalid.'}
            }
            [IO.File]::AppendAllText($trace,$Phase+[Environment]::NewLine,[Text.Encoding]::ASCII)
        }
        Record-ObserverPhase 'ObserverStart'
        $row=Get-CimInstance Win32_Process -Filter ('ProcessId='+$parent)
        if(-not $row -or $row.Name -ine 'powershell.exe' -or -not $row.CommandLine.Contains('-File "'+$scriptPath+'" -ExpectedSid '+$sid) -or
           (Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid).Sid -cne $sid){return 'BackgroundObserverParentRejected'}
        Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class CafeHostedBackgroundOfferUi {
    private delegate bool EnumProc(IntPtr hwnd, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f,IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr root,EnumProc f,IntPtr p);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd,StringBuilder text,int length);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd,StringBuilder text,int length);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] static extern IntPtr SendText(IntPtr hwnd,uint msg,IntPtr wp,StringBuilder lp,uint flags,uint timeout,out IntPtr result);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr hwnd,uint msg,IntPtr wp,IntPtr lp);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr hwnd,out RECT r);
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int L,T,R,B; }
    static bool Owned(IntPtr h,uint p){uint owner;return GetWindowThreadProcessId(h,out owner)!=0 && owner==p;}
    static string Text(IntPtr h){var b=new StringBuilder(512);IntPtr result;return SendText(h,0x000D,new IntPtr(b.Capacity),b,2,1000,out result)==IntPtr.Zero ? "" : b.ToString();}
    static string Class(IntPtr h){var b=new StringBuilder(128);GetClassName(h,b,b.Capacity);return b.ToString();}
    public static IntPtr Find(IntPtr root,uint pid,string text,bool button){
        if(!Owned(root,pid))return IntPtr.Zero;
        var hits=new List<IntPtr>();
        EnumChildWindows(root,delegate(IntPtr h,IntPtr unused){
            if(!Owned(h,pid)||!IsWindowVisible(h)||!IsWindowEnabled(h))return true;
            var cls=Class(h);
            bool correct=button?(cls.Equals("Button",StringComparison.OrdinalIgnoreCase)||cls.StartsWith("WindowsForms10.BUTTON.",StringComparison.OrdinalIgnoreCase)):(cls.Equals("Static",StringComparison.OrdinalIgnoreCase)||cls.StartsWith("WindowsForms10.STATIC.",StringComparison.OrdinalIgnoreCase));
            if(correct && Text(h).Replace("&","").Equals(text,StringComparison.Ordinal))hits.Add(h);
            return true;
        },IntPtr.Zero);
        return hits.Count==1?hits[0]:IntPtr.Zero;
    }
    public static IntPtr FindDialog(uint pid,string title){
        var hits=new List<IntPtr>();
        EnumWindows(delegate(IntPtr h,IntPtr unused){
            if(Owned(h,pid)&&IsWindowVisible(h)){
                var text=new StringBuilder(256);GetWindowText(h,text,text.Capacity);
                if(text.ToString().Equals(title,StringComparison.Ordinal))hits.Add(h);
            }return true;
        },IntPtr.Zero);
        return hits.Count==1?hits[0]:IntPtr.Zero;
    }
    public static bool ClickLabel(IntPtr h,uint pid){
        RECT r;
        if(!Owned(h,pid)||!IsWindowVisible(h)||!IsWindowEnabled(h)||!GetClientRect(h,out r)||r.R-r.L<3||r.B-r.T<3)return false;
        int x=(r.L+r.R)/2,y=(r.T+r.B)/2;
        IntPtr pos=new IntPtr((y<<16)|(x&0xffff));
        return PostMessage(h,0x0201,new IntPtr(1),pos)&&PostMessage(h,0x0202,IntPtr.Zero,pos);
    }
    public static bool ClickButton(IntPtr h,uint pid){return Owned(h,pid)&&IsWindowVisible(h)&&IsWindowEnabled(h)&&PostMessage(h,0x00F5,IntPtr.Zero,IntPtr.Zero);}
    public static bool CloseOwnedWindow(IntPtr h,uint pid,string exactTitle){
        if(!Owned(h,pid)||!IsWindowVisible(h)||!IsWindowEnabled(h))return false;
        var text=new StringBuilder(256);GetWindowText(h,text,text.Capacity);
        return text.ToString().Equals(exactTitle,StringComparison.Ordinal)&&PostMessage(h,0x0010,IntPtr.Zero,IntPtr.Zero);
    }
}
"@
        $observed=$null;$rootHandle=[IntPtr]::Zero;$pending=$false;$clicked=$false;$consented=$false;$dialogSeen=$false;$errorSeen=$false
        try{
            while($clock.Elapsed.TotalSeconds -lt 100){
                if($observed -and $observed.HasExited){
                    if($decision -ceq 'Accept' -and $consented -and $observed.ExitCode -eq 43){Record-ObserverPhase 'ChildExit43';return 'ObservedBackgroundConsentAccepted'}
                    Record-ObserverPhase 'UnexpectedExit'
                    return 'BackgroundObserverUnexpectedExit'
                }
                if(-not $observed){
                    foreach($process in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue)){
                        if($process.ParentProcessId -ne $parent -or $process.CommandLine -notmatch '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)'){continue}
                        try{$body=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))}catch{continue}
                        if(-not $body.Contains($expected) -or -not $body.Contains('$env:CAFE_MANAGED_LAUNCH=') -or
                           (Invoke-CimMethod -InputObject $process -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -cne $sid){continue}
                        $p=Get-Process -Id $process.ProcessId -ErrorAction SilentlyContinue
                        if($p -and $p.MainWindowTitle -ceq 'CafeLauncher | CS2 Setup Center' -and $p.MainWindowHandle){
                            if($observed){return 'BackgroundObserverAmbiguousWindow'}
                            $observed=$p;$null=$observed.Handle;$rootHandle=$p.MainWindowHandle;Record-ObserverPhase 'RootObserved'
                        }
                    }
                }
                if(-not $observed){Start-Sleep -Milliseconds 100;continue}
                $observed.Refresh()
                $id=[uint32]$observed.Id
                # Read only known same-process error-window categories. Do
                # not inspect message content or click a different modal.
                if(-not $errorSeen){
                    foreach($caption in @('Microsoft .NET Framework','Windows PowerShell','CafeLauncher Startup Error')){
                        if([CafeHostedBackgroundOfferUi]::FindDialog($id,$caption) -ne [IntPtr]::Zero){Record-ObserverPhase 'OwnedErrorDialogSeen';$errorSeen=$true;break}
                    }
                }
                if($decision -ceq 'Close'){
                    Record-ObserverPhase 'ClosingRoot'
                    if([CafeHostedBackgroundOfferUi]::CloseOwnedWindow($rootHandle,$id,'CafeLauncher | CS2 Setup Center') -and $observed.WaitForExit(10000) -and $observed.ExitCode -eq 0){Record-ObserverPhase 'RootClosed';return 'ObservedExactBackgroundTrialWindow'}
                    return 'BackgroundObserverNormalCloseUnconfirmed'
                }
                if(-not $pending){
                    $label=[CafeHostedBackgroundOfferUi]::Find($rootHandle,$id,'Checking for verified Cafe updates...',$false)
                    if($label -ne [IntPtr]::Zero){
                        $f=[IO.FileStream]::new($flag,'CreateNew','Write','None');$f.Dispose();$pending=$true;Record-ObserverPhase 'PendingSeen'
                    }
                }elseif(-not $clicked){
                    $label=[CafeHostedBackgroundOfferUi]::Find($rootHandle,$id,('Verified Cafe update '+$version+' available - click to update'),$false)
                    if($label -ne [IntPtr]::Zero){$clicked=[CafeHostedBackgroundOfferUi]::ClickLabel($label,$id);if($clicked){Record-ObserverPhase 'OfferClickPosted'}}
                }elseif(-not $consented){
                    $dialog=[CafeHostedBackgroundOfferUi]::FindDialog($id,'Verified Cafe Update')
                    if($dialog -ne [IntPtr]::Zero){
                        $message='Update managed Cafe to '+$version+'? Cafe will close and reopen. Choose No to keep the current copy.'
                        if([CafeHostedBackgroundOfferUi]::Find($dialog,$id,$message,$false) -eq [IntPtr]::Zero){return 'BackgroundObserverConsentIdentityRejected'}
                        if(-not $dialogSeen){Record-ObserverPhase 'ConsentDialogSeen';$dialogSeen=$true}
                        $choice=if($decision -ceq 'Accept'){'Yes'}else{'No'}
                        $button=[CafeHostedBackgroundOfferUi]::Find($dialog,$id,$choice,$true)
                        if($button -ne [IntPtr]::Zero){$consented=[CafeHostedBackgroundOfferUi]::ClickButton($button,$id);if($consented){Record-ObserverPhase ($choice+'Posted')}}
                    }
                }elseif($decision -ceq 'Decline' -and [CafeHostedBackgroundOfferUi]::FindDialog($id,'Verified Cafe Update') -eq [IntPtr]::Zero -and $observed.MainWindowTitle -ceq 'CafeLauncher | CS2 Setup Center'){
                    # No must keep the exact caller's current window open.
                    Record-ObserverPhase 'ClosingRoot'
                    if([CafeHostedBackgroundOfferUi]::CloseOwnedWindow($rootHandle,$id,'CafeLauncher | CS2 Setup Center') -and $observed.WaitForExit(10000) -and $observed.ExitCode -eq 0){Record-ObserverPhase 'RootClosed';return 'ObservedBackgroundConsentDeclined'}
                    return 'BackgroundObserverDeclineCloseUnconfirmed'
                }
                Start-Sleep -Milliseconds 100
            }
            Record-ObserverPhase 'ObserverTimeout'
            'BackgroundObserverTimeout-'+[int][bool]$observed+'-'+[int]$pending+'-'+[int]$clicked+'-'+[int]$consented
        }finally{
            # A consent modal can replace Process.MainWindowHandle. On a
            # failure, cancel only the exact authenticated child's matching
            # consent dialog, then close the original authenticated root HWND.
            # Cleanup never changes a timeout/refusal into a successful trial.
            if($observed){
                try{
                    if(-not $observed.HasExited){
                        $id=[uint32]$observed.Id
                        $dialog=[CafeHostedBackgroundOfferUi]::FindDialog($id,'Verified Cafe Update')
                        $message='Update managed Cafe to '+$version+'? Cafe will close and reopen. Choose No to keep the current copy.'
                        if($dialog -ne [IntPtr]::Zero -and [CafeHostedBackgroundOfferUi]::Find($dialog,$id,$message,$false) -ne [IntPtr]::Zero){
                            $no=[CafeHostedBackgroundOfferUi]::Find($dialog,$id,'No',$true)
                            $cancelled=$false
                            if($no -ne [IntPtr]::Zero){$cancelled=[CafeHostedBackgroundOfferUi]::ClickButton($no,$id)}
                            if(-not $cancelled){$cancelled=[CafeHostedBackgroundOfferUi]::CloseOwnedWindow($dialog,$id,'Verified Cafe Update')}
                            if($cancelled){
                                try{Record-ObserverPhase 'CleanupModalCancel'}catch{}
                                $closeClock=[Diagnostics.Stopwatch]::StartNew()
                                while(-not $observed.HasExited -and [CafeHostedBackgroundOfferUi]::FindDialog($id,'Verified Cafe Update') -ne [IntPtr]::Zero -and $closeClock.ElapsedMilliseconds -lt 2000){Start-Sleep -Milliseconds 100}
                            }
                        }
                        if(-not $observed.HasExited -and [CafeHostedBackgroundOfferUi]::CloseOwnedWindow($rootHandle,$id,'CafeLauncher | CS2 Setup Center')){
                            try{Record-ObserverPhase 'CleanupRootClose'}catch{}
                            $null=$observed.WaitForExit(5000)
                        }
                        try{Record-ObserverPhase $(if($observed.HasExited){'CleanupExited'}else{'CleanupUnconfirmed'})}catch{}
                    }
                }finally{$observed.Dispose()}
            }
        }
    } -ArgumentList $ExpectedBat,$OwnerSid,$FixtureParent,$FixtureScript,$Decision,$CandidateVersion,$ReadyFlag
}

function Invoke-HostedCoreBackgroundOfferTrial([ValidateSet('BackgroundDecline','BackgroundAccept','BackgroundRollback')][string]$Scenario,
    [string]$BeforeVersion,[string]$BeforeSource,[string]$NextVersion,[string]$NextSource,
    [string]$RepoPath,[string]$TestInputs,[string]$Owner,[hashtable]$TrustInputs){
    if($BeforeVersion -cne '2026.12.24.6' -or $NextVersion -cne '2026.12.24.8' -or
       $BeforeSource -cnotmatch '\A[a-f0-9]{40}\z' -or $NextSource -cnotmatch '\A[a-f0-9]{40}\z' -or $BeforeSource -ceq $NextSource){throw 'Unapproved background trial coordinates.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{
        if($local -notmatch '(?i)\\CafeCoreTest[a-f0-9]{8}\\AppData\\Local\z' -or $id.User.Value -cne $Owner -or
           $id.IsSystem -or ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Background trial requires the disposable standard-user profile.'
        }
    }finally{$id.Dispose()}
    $ta=$TrustInputs.Clone();$ta.Version=$NextVersion
    $setup=Join-Path $TestInputs 'next-setup'
    $nextProof=Invoke-CafeTrustedCoreSetupUpdate @ta -ArchivePath (Join-Path $setup 'cafe-core-setup.zip') -ProofPath (Join-Path $setup 'core-setup-proof.jsonl') -ApprovedSourceSha $NextSource
    if($nextProof.Status -cne 'CoreSetupProofVerifiedNotInstalled'){throw 'Next genuine setup proof failed.'}
    $update=@{Family='Core';Version=$NextVersion;MinimumVersion=$BeforeVersion;SourceSha=$NextSource;ReleaseDirectory=(Join-Path $TestInputs 'next-runtime')}
    foreach($key in $ta.Keys){if($key -cne 'Version'){$update[$key]=$ta[$key]}}
    $rt=Import-Module (Join-Path $RepoPath 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -DisableNameChecking -PassThru
    $staged=& $rt {param($p) $approved=Open-CafeGitHubRuntimeInputs @p;Write-CafeVerifiedRuntimeStage (Get-CafePublishedRuntimeIntakeRoot 'Core') $approved $p $true} $update
    if($staged.Status -cne 'ProofVerifiedSlotNotActivated' -or $staged.Version -cne $NextVersion -or $staged.SourceSha -cne $NextSource -or
       [IO.File]::Exists((Join-Path $staged.Directory 'HomeRemote.ps1'))){throw 'Next Core slot was not genuine/unactivated/Core-only.'}
    Write-Host 'PHASE: genuine next background candidate proof verified'
    $managed=Join-Path $local 'CafeLauncher\Managed'
    $entry=Join-Path $managed 'github-core'
    $entryModule=Join-Path $entry 'launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1'
    $desk=Import-Module $entryModule -Force -DisableNameChecking -PassThru
    if($desk.Path -ine $entryModule){throw 'Wrong installed corrected Core entry module.'}
    $runtime=Join-Path $entry 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1'
    # Supervisor inputs are intentionally read-only to the disposable user.
    # Keep the test-only delivery module and marker in that user's own fresh
    # scratch directory, not the approved input bundle or managed entry.
    $scratch=Join-Path $local ('CafeCoreBackgroundFixture-'+[guid]::NewGuid().ToString('N'))
    if([IO.Directory]::Exists($scratch)){throw 'Unexpected fixture reuse.'}
    [void][IO.Directory]::CreateDirectory($scratch)
    $ready=Join-Path $scratch 'background-current-window-seen.flag'
    $transport=Join-Path $scratch 'background-fixture-delivery.psm1'
    $policy=@{Family='Core';Version=$BeforeVersion;MinimumVersion='2026.12.19.14';ApprovedSourceSha=$BeforeSource;
        VerifierPath=(Join-Path $entry 'trust\gh.exe');TrustedRootPath=(Join-Path $entry 'trust\trusted-root.jsonl');
        IndependentVerifierSha256=$TrustInputs.IndependentVerifierSha256;IndependentRootSha256=$TrustInputs.IndependentRootSha256}
    # Substitute only the unpublished candidate delivery boundary. The real
    # background worker opens the genuine held retained candidate through the
    # installed proof verifier, after the observer sees the current window.
    $body=@'
Import-Module '__RUNTIME__' -DisableNameChecking -ErrorAction Stop
function Save-CafeGitHubCoreUpdateCandidate($HighWaterVersion,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256){
    if($HighWaterVersion -cne '__BEFORE__'){return 'UpToDate'}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    while(-not [IO.File]::Exists('__READY__')){
        if($clock.Elapsed.TotalSeconds -ge 45){throw 'Current verified window was not observed before optional delivery.'}
        Start-Sleep -Milliseconds 100
    }
    Open-CafePublishedGitHubRuntimeSlot -Family Core -Version '__NEXT__' -MinimumVersion '__BEFORE__' -ApprovedSourceSha '__SOURCE__' -VerifierPath $VerifierPath -TrustedRootPath $TrustedRootPath -IndependentVerifierSha256 $IndependentVerifierSha256 -IndependentRootSha256 $IndependentRootSha256
}
Export-ModuleMember Save-CafeGitHubCoreUpdateCandidate
'@
    $body=$body.Replace('__RUNTIME__',$runtime.Replace("'","''")).Replace('__READY__',$ready.Replace("'","''")).Replace('__BEFORE__',$BeforeVersion).Replace('__NEXT__',$NextVersion).Replace('__SOURCE__',$NextSource)
    $outFile=[IO.FileStream]::new($transport,'CreateNew','Write','None')
    try{$bytes=[Text.UTF8Encoding]::new($false).GetBytes($body);$outFile.Write($bytes,0,$bytes.Length)}finally{$outFile.Dispose()}
    $observer=(Get-Item Function:\Start-HostedCoreBackgroundOfferObserver).ScriptBlock
    try{
        & $desk {
            param($root,$entryRoot,$p,$ownerSid,$next,$nextSource,$scenario,$observer,$fixtureScript,$transport,$ready,$fixtureParent)
            $controller=[IO.FileStream]::new((Join-Path $root 'github-core-desktop.lock'),'OpenOrCreate','ReadWrite','None')
            $case=@{Accepted=0;Failed=$false;Seen=[Collections.Generic.List[string]]::new();Outcomes=[Collections.Generic.List[string]]::new()}
            try{
                Assert-CoreMode ([IO.Path]::GetDirectoryName($root))
                if([IO.File]::Exists((Join-Path $root 'github-core-entry-maintenance.v1'))){throw 'Unexpected pending entry maintenance in disposable fresh setup.'}
                if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){throw 'Unexpected game in disposable Core fixture.'}
                $context=New-CoreStateContext $root $p $ownerSid
                $initial=Read-CoreState $context
                if($initial.Active -cne $p.Version -or $initial.Source -cne $p.ApprovedSourceSha -or $initial.High -cne $p.Version){throw 'Unexpected initial Core selection.'}
                $baseline=Open-CoreDesktopSlot $p $initial.Active $initial.Source
                try{if(-not (Test-CoreBackgroundUpdateCapability $baseline)){throw 'Exact retained current runtime lacks the background capability marker.'}}
                finally{$baseline.Dispose()}
                $windowLock=Join-Path $root 'github-core-live-window.lock'
                Invoke-CoreManualRecheckLoop {
                    param($manual)
                    $answer=Invoke-CoreDesktopSelection $context $p {
                        param($policy,$v,$s) Open-CoreDesktopSlot $policy $v $s
                    } {
                        param($policy,$floor,$current)
                        if(-not $manual.Repeat){
                            if(-not (Test-CoreBackgroundUpdateCapability $current)){throw 'Installed current runtime has no background capability marker.'}
                            $manual.BackgroundFloor=$floor
                            return 'UpToDate'
                        }
                        if(-not $manual.Accepted -or $manual.Accepted.Version -cne $next -or $manual.Accepted.Source -cne $nextSource){throw 'No exact user-approved background offer.'}
                        $approved=$manual.Accepted;$manual.Accepted=$null
                        $candidate=Open-CoreAcceptedBackgroundCandidate $approved $policy $floor {param($q,$v,$s) Open-CoreDesktopSlot $q $v $s}
                        $manual.ConsentVersion=$candidate.Version
                        return $candidate
                    } {
                        param($old,$new)
                        if($manual.ConsentVersion -cne $new -or $old -cne $p.Version -or $new -cne $next){throw 'Background consent was not exactly bound.'}
                        $manual.ConsentVersion='';$case.Accepted++
                        return $true
                    } {
                        param($selected)
                        if($scenario -ceq 'BackgroundRollback' -and $selected.Version -ceq $next){
                            # Genuine held candidate child fails its real fixed
                            # file-open requirement before launching a window.
                            $fault=Join-Path $root 'hosted-failed-background-window.lock'
                            $held=[IO.FileStream]::new($fault,'OpenOrCreate','ReadWrite','None')
                            try{if(Invoke-CoreLauncherChild $selected $fault $manual){throw 'Expected real window-lock failure.'}}
                            finally{$held.Dispose()}
                            $case.Failed=$true;return $false
                        }
                        $bg=$null;$decision='Close';$wanted='ObservedExactBackgroundTrialWindow'
                        if(-not $manual.Repeat){
                            $decision=if($scenario -ceq 'BackgroundDecline'){'Decline'}else{'Accept'}
                            $wanted=if($decision -ceq 'Decline'){'ObservedBackgroundConsentDeclined'}else{'ObservedBackgroundConsentAccepted'}
                            $bg=@{
                                Start={
                                    $leases=[Collections.Generic.List[IO.FileStream]]::new()
                                    try{
                                        foreach($name in $script:CoreEntryFiles){$leases.Add([IO.FileStream]::new((Join-Path $entryRoot $name),'Open','Read','Read'))}
                                        $leases.Add([IO.FileStream]::new($transport,'Open','Read','Read'))
                                        return New-CoreBackgroundStageWorker $transport $p $manual.BackgroundFloor $leases
                                    }catch{foreach($lease in $leases){$lease.Dispose()};throw}
                                }
                                Poll={param($work) Read-CoreBackgroundStage $work}
                                Open={param($v,$s) if($v -cne $next -or $s -cne $nextSource){throw 'Unexpected candidate coordinates'};Open-CoreDesktopSlot $p $v $s}
                                Stop={param($work) Stop-CoreBackgroundStage $work}
                                Idle={Assert-CoreMode ([IO.Path]::GetDirectoryName($root));return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))}
                            }
                        }
                        Write-Host ('PHASE: background launch '+$decision)
                        $watch=& $observer $selected.LauncherPath $ownerSid $fixtureParent $fixtureScript $decision $next $ready
                        try{
                            $success=Invoke-CoreLauncherChild $selected $windowLock $manual $bg
                            $rows=@(Receive-Job -Job $watch -Wait -ErrorAction Stop)
                            Write-Host ('PHASE: background observer returned '+$decision)
                            if(-not $success -or $rows.Count -ne 1 -or $rows[0] -cne $wanted){
                                if($rows.Count -eq 1 -and $rows[0] -cmatch '^BackgroundObserver[A-Za-z]*(?:-[01](?:-[01]){3})?$'){Write-Host ('PHASE: '+$rows[0])}
                                throw 'Real background offer/consent or verified window was not observed.'
                            }
                            $case.Seen.Add($selected.Version)
                            return $true
                        }finally{Remove-Job -Job $watch -Force}
                    } {Assert-CoreMode ([IO.Path]::GetDirectoryName($root));return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))}
                    $case.Outcomes.Add($answer)
                } {Assert-CoreMode ([IO.Path]::GetDirectoryName($root));return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))}
                $final=Read-CoreState $context
                if(-not [IO.File]::Exists($ready)){throw 'Current verified window was not observed before delivery.'}
                if($scenario -ceq 'BackgroundDecline'){
                    if($case.Accepted -ne 0 -or $case.Failed -or ($case.Seen -join ',') -cne $p.Version -or ($case.Outcomes -join ',') -cne 'Closed' -or $final.Active -cne $p.Version -or $final.Source -cne $p.ApprovedSourceSha -or $final.High -cne $p.Version -or $final.Previous -cne $initial.Previous){throw 'Real No changed the current selection or trial floor.'}
                    return 'PASS: real verified background banner No kept the current UI and selection.'
                }
                if($case.Accepted -ne 1 -or $final.High -cne $next){throw 'Real Yes did not consume the exact candidate once.'}
                if($scenario -ceq 'BackgroundAccept'){
                    if($case.Failed -or ($case.Seen -join ',') -cne ($p.Version+','+$next) -or ($case.Outcomes -join ',') -cne 'Closed,Updated' -or $final.Active -cne $next -or $final.Source -cne $nextSource -or $final.Previous -cne $p.Version -or $final.PreviousSource -cne $p.ApprovedSourceSha){throw 'Real banner Yes did not commit the genuine new UI.'}
                    return 'PASS: real verified background banner Yes opened and committed the genuine higher UI.'
                }
                if(-not $case.Failed -or ($case.Seen -join ',') -cne ($p.Version+','+$p.Version) -or ($case.Outcomes -join ',') -cne 'Closed,PreviousKept' -or $final.Active -cne $p.Version -or $final.Source -cne $p.ApprovedSourceSha){throw 'Accepted candidate launch failure did not restore the prior verified UI.'}
                $retry=Invoke-CoreDesktopSelection $context $p {
                    param($q,$v,$s) Open-CoreDesktopSlot $q $v $s
                } {
                    param($q,$floor)
                    if($floor -cne $next){throw 'Rollback lost the attempted high-water floor.'}
                    return 'UpToDate'
                } {throw 'Failed version prompted again.'} {
                    param($selected)
                    return ($selected.Version -ceq $p.Version -and $selected.SourceSha -ceq $p.ApprovedSourceSha)
                } {$true}
                if($retry -cne 'Closed'){throw 'Prior proof could not reopen after background rollback.'}
                return 'PASS: real background banner Yes failed its candidate launch and restored the verified prior UI.'
            }finally{$controller.Dispose()}
        } $managed $entry $policy $Owner $NextVersion $NextSource $Scenario $observer (Join-Path $TestInputs 'Invoke-CafeHostedCoreSetupChild.ps1') $transport $ready $PID | Write-Host
    }finally{[IO.File]::Delete($transport);[IO.File]::Delete($ready);[IO.File]::Delete($ready+'.trace');[IO.Directory]::Delete($scratch,$false)}
}
