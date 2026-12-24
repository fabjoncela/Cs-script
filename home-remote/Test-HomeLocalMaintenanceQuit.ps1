#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$path=Join-Path $PSScriptRoot 'HomeRemote.ps1'
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errors)
if($errors){throw 'HomeRemote syntax failure.'}
foreach($name in @('New-HomeLocalMaintenanceQuitSignal','Request-HomeGitHubIdleYield')){
    $def=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $def){throw "Missing $name"}
    . ([scriptblock]::Create($def.Extent.Text))
}
function Test-HomeGitHubAgentDispatch($Managed){$true}
function Test-HomeUnlockedDesktop {$true}
function Test-HomeAgentCS2Session {$script:fixtureCs2}
function Test-HomeGitHubLauncherFence($Managed,$Activity){$true}
function Enter-HomeManagedActivity($Managed){[IO.FileStream]::new((Join-Path $Managed.Root 'activity.lock'),'OpenOrCreate','ReadWrite','None')}
function Write-HomeGitHubTrayTrialDiagnostic($Managed,$Step,$Code){}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$started=[DateTime]::UtcNow.Ticks
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeLocalQuit-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$script:fixtureCs2=$false
$sig=$null;$client=$null;$wake=$null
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
    $script:fixtureCs2=$false;$st.ManagedInFlight=$true
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit
    if($st.Quitting -or $ctx.Exited){throw 'Active job blocked request not respected'}
    $st.ManagedInFlight=$false
    Request-HomeGitHubIdleYield $m $st $view $wake $ctx -LocalQuit
    if(-not $st.Quitting -or $st.Ready -or $st.YieldForUpdate -or -not $ctx.Exited -or -not $wake.WaitOne(0)){
        throw 'Normal graceful local quit failed'
    }
    'PASS: same-owner one-shot event, collision refusal, CS2 and job gates, graceful quit without auto-update yield.'
}finally{
    if($client){$client.Dispose()};if($sig){$sig.Dispose()};if($wake){$wake.Dispose()}
    foreach($leaf in @('activity.lock','desktop-session.lock')){[IO.File]::Delete((Join-Path $root $leaf))}
    [IO.Directory]::Delete($root,$false)
}
