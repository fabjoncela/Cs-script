#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$path=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errors)
if($errors){throw 'HomeRemote syntax failure.'}
foreach($name in @('New-HomeLocalMaintenanceQuitSignal','Request-HomeGitHubIdleYield','Update-HomeLocalMaintenanceQuit','New-HomeLocalPauseResumeSignal','Update-HomeLocalPauseResume')){
    $def=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $def){throw "Missing $name"}
    . ([scriptblock]::Create($def.Extent.Text))
}
function Test-HomeGitHubAgentDispatch($Managed){$true}
function Test-HomeUnlockedDesktop {$true}
function Test-HomeAgentCS2Session {$script:fixtureCs2}
function Test-HomeGitHubLauncherFence($Managed,$Activity){$true}
function Enter-HomeManagedActivity($Managed){if($script:fixtureActivityBusy){return};[IO.FileStream]::new((Join-Path $Managed.Root 'activity.lock'),'OpenOrCreate','ReadWrite','None')}
function Write-HomeGitHubTrayTrialDiagnostic($Managed,$Step,$Code){}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$started=[DateTime]::UtcNow.Ticks
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeLocalQuit-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$script:fixtureActivityBusy=$false
$script:fixtureCs2=$false
$sig=$null;$client=$null;$wake=$null;$pauseSignal=$null;$resumeSignal=$null;$pauseClient=$null;$resumeClient=$null
try{
    $m=@{Root=$root;GitHubStartupOnly=$true;GitHubBoot=[pscustomobject]@{Record=@{owner=$sid}}}
    $sig=New-HomeLocalMaintenanceQuitSignal $m $sid $started
    if(-not $sig){throw 'Verified local quit event unavailable'}
    if(New-HomeLocalMaintenanceQuitSignal $m $sid $started){throw 'Existing event accepted'}
    $client=[Threading.EventWaitHandle]::OpenExisting(('Local\CafeHomeMaintenanceQuit-'+$sid+'-'+$PID+'-'+$started),[Security.AccessControl.EventWaitHandleRights]::Modify)
    if(-not $client.Set() -or -not $sig.WaitOne(0) -or $sig.WaitOne(0)){throw 'One-shot event failed'}
    $st=[hashtable]::Synchronized(@{Paused=$false;Quitting=$false;Ready=$true;ManagedInFlight=$false;AdvancedBusy=$false;YieldForUpdate=$false})
    $view=@{Enabled=$true}
    $wake=[Threading.AutoResetEvent]::new($false)
    $ctx=[pscustomobject]@{Exited=$false};$ctx|Add-Member ScriptMethod ExitThread {$this.Exited=$true}
    $script:fixtureCs2=$true
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit
    if($st.Quitting -or $ctx.Exited){throw 'CS2 blocked request not respected'}
    $script:fixtureActivityBusy=$false
$script:fixtureCs2=$false;$st.ManagedInFlight=$true
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit
    if($st.Quitting -or $ctx.Exited){throw 'Active job blocked request not respected'}
    $st.ManagedInFlight=$false
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit
    if(-not $st.Quitting -or $st.Ready -or $st.YieldForUpdate -or -not $ctx.Exited -or -not $wake.WaitOne(0)){
        throw 'Normal graceful local quit failed'
    }
    # A local quit signal arriving during a short activity lock must not be lost.
    $st.Quitting=$false;$st.Ready=$true;$st.YieldForUpdate=$false;$ctx.Exited=$false
    $request=@{Pending=$false;Deadline=[long]0}
    $script:fixtureActivityBusy=$true
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 1000 $true
    if(-not $request.Pending -or $st.Quitting -or $ctx.Exited){throw 'Lost/deferred local quit or unsafe quit while fence was held'}
    $script:fixtureActivityBusy=$false
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 1200 $false
    if($request.Pending -or -not $st.Quitting -or -not $ctx.Exited -or -not $wake.WaitOne(0)){throw 'Transient busy local quit was not retried'}
    $st.Quitting=$false;$st.Ready=$true;$ctx.Exited=$false
    $script:fixtureActivityBusy=$true
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 2000 $true
    $script:fixtureCs2=$true
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 2100 $false
    if($request.Pending -or $st.Quitting -or $ctx.Exited){throw 'Game activity must cancel the pending local quit'}
    $script:fixtureCs2=$false
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 3000 $true
    Update-HomeLocalMaintenanceQuit $m $st $view $wake $ctx $request 18001 $false
    if($request.Pending -or $st.Quitting -or $ctx.Exited){throw 'Local quit exceeded its bounded retry window'}

    $pauseSignal=New-HomeLocalPauseResumeSignal $m $sid $started Pause
    $resumeSignal=New-HomeLocalPauseResumeSignal $m $sid $started Resume
    if(-not $pauseSignal -or -not $resumeSignal){throw 'Fixed Pause/Resume event missing'}
    if(New-HomeLocalPauseResumeSignal $m $sid $started Pause){throw 'Duplicate Pause event admitted'}
    $pauseClient=[Threading.EventWaitHandle]::OpenExisting(('Local\CafeHomeLocalPause-'+$sid+'-'+$PID+'-'+$started),[Security.AccessControl.EventWaitHandleRights]::Modify)
    $resumeClient=[Threading.EventWaitHandle]::OpenExisting(('Local\CafeHomeLocalResume-'+$sid+'-'+$PID+'-'+$started),[Security.AccessControl.EventWaitHandleRights]::Modify)
    if(-not $pauseClient.Set() -or -not $pauseSignal.WaitOne(0) -or $pauseSignal.WaitOne(0) -or $resumeSignal.WaitOne(0)){throw 'Pause signal not isolated one-shot'}
    $script:fixtureActivityBusy=$false;$script:fixtureCs2=$false;$st.Quitting=$false;$st.ManagedInFlight=$false;$st.AdvancedBusy=$false;$st.Paused=$false;$st.Ready=$true
    if((Update-HomeLocalPauseResume $m $st $view $wake Pause) -cne 'Applied' -or -not $st.Paused -or $st.Ready -or -not $wake.WaitOne(0)){throw 'Pause did not set exact desired state'}
    if((Update-HomeLocalPauseResume $m $st $view $wake Pause) -cne 'Already' -or -not $st.Paused){throw 'Duplicate pause toggled state'}
    $script:fixtureCs2=$true
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Refused' -or -not $st.Paused){throw 'CS2 Resume accepted'}
    $script:fixtureCs2=$false;$st.ManagedInFlight=$true
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Refused' -or -not $st.Paused){throw 'Busy Resume accepted'}
    $st.ManagedInFlight=$false;$script:fixtureActivityBusy=$true
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Deferred' -or -not $st.Paused){throw 'Contended Resume accepted'}
    $script:fixtureActivityBusy=$false
    if(-not $resumeClient.Set() -or -not $resumeSignal.WaitOne(0) -or $resumeSignal.WaitOne(0)){throw 'Resume signal not one-shot'}
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Applied' -or $st.Paused -or $st.Ready -or -not $wake.WaitOne(0)){throw 'Resume claimed readiness or failed target state'}
    if((Update-HomeLocalPauseResume $m $st $view $wake Resume) -cne 'Already' -or $st.Paused){throw 'Duplicate resume toggled state'}
    'PASS: same-owner fixed one-shot Quit/Pause/Resume signals, collision refusal, target state idempotence, CS2/job/fence gates, graceful quit without auto-update yield.'
}finally{
    foreach($handle in @($client,$sig,$wake,$pauseSignal,$resumeSignal,$pauseClient,$resumeClient)){if($handle){$handle.Dispose()}}
    foreach($leaf in @('activity.lock','desktop-session.lock')){[IO.File]::Delete((Join-Path $root $leaf))}
    [IO.Directory]::Delete($root,$false)
}
