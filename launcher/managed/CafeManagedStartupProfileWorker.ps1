#Requires -Version 5.1
# Injected only into independently attested managed payloads. The original
# portable/process worker remains the fixed fallback; no host trust is changed.
function Initialize-CafeManagedStartupReadType {
    if('CafeManagedStartupReadWorkerV1' -as [type]){return}
    $assembly=[Management.Automation.PowerShell].Assembly.Location
    Add-Type -ReferencedAssemblies @($assembly,'System.dll','System.Core.dll') -TypeDefinition @'
using System;
using System.Collections.ObjectModel;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Threading;
public sealed class CafeManagedStartupReadWorkerV1 {
    readonly PowerShell power; readonly Runspace space; readonly CancellationTokenSource cancel;
    readonly IAsyncResult pending; RegisteredWaitHandle lateCleanup; int taken; int draining; int disposing; int released;
    public CafeManagedStartupReadWorkerV1(PowerShell p,Runspace r,CancellationTokenSource c) {
        power=p; space=r; cancel=c; pending=power.BeginInvoke();
    }
    public string State { get { return power.InvocationStateInfo.State.ToString(); } }
    public bool Completed { get { return pending.IsCompleted; } }
    public bool Released { get { return Interlocked.CompareExchange(ref released,0,0)!=0; } }
    void ReleaseTerminal() {
        if (!pending.IsCompleted || Interlocked.Exchange(ref disposing,1)!=0) return;
        try { power.Dispose(); } finally { try { space.Dispose(); } finally { try { cancel.Dispose(); } finally { GC.KeepAlive(lateCleanup);lateCleanup=null;Interlocked.Exchange(ref released,1); } } }
    }
    public string TakeSnapshot() {
        if (!pending.IsCompleted || Interlocked.Exchange(ref taken,1)!=0) throw new InvalidOperationException("Worker not ready.");
        try {
            PSDataCollection<PSObject> values=power.EndInvoke(pending);
            if(power.InvocationStateInfo.State!=PSInvocationState.Completed || power.Streams.Error.Count!=0 ||
                values.Count!=1 || !(values[0].BaseObject is string)) throw new InvalidOperationException("Profile read failed.");
            string s=(string)values[0].BaseObject;
            if(String.IsNullOrEmpty(s) || s.Length>16777216) throw new InvalidOperationException("Profile result bound.");
            return s;
        } finally { ThreadPool.QueueUserWorkItem(delegate { try { ReleaseTerminal(); } catch {} }); }
    }
    void DrainCancellation() {
        if(!pending.IsCompleted || Interlocked.Exchange(ref draining,1)!=0) return;
        try { power.EndInvoke(pending); } catch {} finally { try { ReleaseTerminal(); } catch {} }
    }
    void ObserveLateTerminal() {
        // A still-running pipeline is not safe to dispose. Register one
        // completion witness instead of indefinitely blocking a pool thread.
        if(pending.IsCompleted) { DrainCancellation(); return; }
        try { lateCleanup=ThreadPool.RegisterWaitForSingleObject(pending.AsyncWaitHandle,
            delegate(object state,bool timedOut) { DrainCancellation(); },
            null,Timeout.Infinite,true); }
        catch { if(pending.IsCompleted) DrainCancellation(); }
    }
    // Do not block the STA/UI during close. Cancel before asking pipeline
    // to stop, and do not dispose a still-running runspace.
    public void CancelAndRelease() {
        if(Interlocked.Exchange(ref taken,1)!=0) return;
        ThreadPool.QueueUserWorkItem(delegate {
            try {
                try { cancel.Cancel(); } catch {}
                if(!pending.AsyncWaitHandle.WaitOne(2000)) {
                    try { power.BeginStop(null,null); } catch {}
                    if(!pending.AsyncWaitHandle.WaitOne(2000)) { ObserveLateTerminal(); return; }
                }
                DrainCancellation();
            } catch { ObserveLateTerminal(); }
        });
    }
}
'@
}
function Get-CafeManagedCancellableStartupHttpBytes {
    param([Parameter(Mandatory=$true)][string]$Uri,[int]$MaxBytes=1048576)
    if($MaxBytes -lt 1 -or $MaxBytes -gt 4194304){throw 'Cloud response size limit is invalid.'}
    $parsed=$null
    if(-not [Uri]::TryCreate($Uri,[UriKind]::Absolute,[ref]$parsed) -or $parsed.Scheme -ne 'https' -or
       $parsed.UserInfo -or $parsed.Fragment -or $parsed.Host -notin @('fabjon-hp.tail681ec9.ts.net','raw.githubusercontent.com')){
        throw 'Unexpected cloud URL.'
    }
    # Startup reads have fixed profile/graphics/CFG or verified mirror paths.
    # Permit the existing backend port and existing public GitHub mirror only.
    $cfg=[string]$script:GamingProfiles['FabMode'].ConfigFile
    if($cfg -cnotmatch '\A[A-Za-z0-9_.-]+\.cfg\z'){throw 'Unexpected startup CFG path.'}
    if($parsed.Host -ceq 'fabjon-hp.tail681ec9.ts.net'){
        if($parsed.Port -ne 10000 -or $parsed.AbsolutePath -cnotin @('/v1/profiles/FabMode','/v1/graphics/FabMode',('/v1/cfg/'+$cfg)) -or $parsed.Query){throw 'Unexpected startup backend path.'}
    }else{
        if($parsed.Port -ne 443 -or $parsed.AbsolutePath -cnotin @('/fabjoncela/cafelauncher-backend-mirror/main/mirror-manifest.json','/fabjoncela/cafelauncher-backend-mirror/main/profiles/FabMode.json','/fabjoncela/cafelauncher-backend-mirror/main/graphics/FabMode.json',('/fabjoncela/cafelauncher-backend-mirror/main/cfg/'+$cfg)) -or
           ($parsed.Query -and $parsed.Query -cnotmatch '\A\?fresh=[a-f0-9]{32}\z')){throw 'Unexpected startup mirror path.'}
    }
    $script:CafeStartupReadCancel.ThrowIfCancellationRequested()
    Add-Type -AssemblyName System.Net.Http
    $handler=[Net.Http.HttpClientHandler]::new()
    $client=$null;$request=$null;$response=$null
    try{
        $handler.AllowAutoRedirect=$false;$handler.UseCookies=$false;$handler.UseDefaultCredentials=$false
        $handler.Credentials=$null;$handler.DefaultProxyCredentials=$null
        # Use the configured routing decision, not its credential-bearing IWebProxy.
        # .NET Framework may otherwise retry CONNECT using ambient proxy credentials
        # even when DefaultProxyCredentials is explicitly null.
        $configuredProxy=[Net.WebRequest]::DefaultWebProxy
        if($null -eq $configuredProxy -or $configuredProxy.IsBypassed($parsed)){
            $handler.UseProxy=$false
        }else{
            $proxyRoute=$configuredProxy.GetProxy($parsed)
            if($null -eq $proxyRoute -or $proxyRoute -eq $parsed){throw 'Startup proxy routing unavailable.'}
            if(-not $proxyRoute.IsAbsoluteUri -or $proxyRoute.Scheme -notin @('http','https') -or $proxyRoute.UserInfo){throw 'Unexpected startup proxy route.'}
            $handler.Proxy=[Net.WebProxy]::new($proxyRoute,$false)
            $handler.Proxy.Credentials=$null
            $handler.UseProxy=$true
        }
        $script:CafeStartupReadCancel.ThrowIfCancellationRequested()
        $handler.SslProtocols=[Security.Authentication.SslProtocols](([int][Net.ServicePointManager]::SecurityProtocol) -bor [int][Security.Authentication.SslProtocols]::Tls12)
        $client=[Net.Http.HttpClient]::new($handler)
        $client.MaxResponseContentBufferSize=$MaxBytes;$client.Timeout=[TimeSpan]::FromSeconds(12)
        $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,$parsed)
        $request.Headers.UserAgent.ParseAdd('CafeLauncher-BackendRead')
        $request.Headers.Accept.ParseAdd('application/json, text/plain')
        $request.Headers.CacheControl=[Net.Http.Headers.CacheControlHeaderValue]::new()
        $request.Headers.CacheControl.NoCache=$true
        $response=$client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseContentRead,$script:CafeStartupReadCancel).GetAwaiter().GetResult()
        if($response.StatusCode -ne [Net.HttpStatusCode]::OK){throw 'Cloud read failed.'}
        $bytes=$response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        $script:CafeStartupReadCancel.ThrowIfCancellationRequested()
        if($bytes.Length -gt $MaxBytes){throw 'Cloud response exceeds its size limit.'}
        $revision=@()
        if($response.Headers.Contains('X-Profile-Revision')){$revision=@($response.Headers.GetValues('X-Profile-Revision'))}
        # Multiple revisions cannot become a single valid integer.
        [pscustomobject]@{Bytes=$bytes;Headers=@{'X-Profile-Revision'=($revision -join ',')}}
    }finally{
        if($response){$response.Dispose()};if($request){$request.Dispose()};if($client){$client.Dispose()}else{$handler.Dispose()}
    }
}
function Stop-CafeManagedStartupProfileWorker($Worker){
    if($Worker -is [Management.Automation.Job]){Remove-Job $Worker -Force;return}
    if($Worker -and $Worker.GetType().FullName -ceq 'CafeManagedStartupReadWorkerV1'){$Worker.CancelAndRelease()}
}
function Start-CafeInitialProfileRefresh {
    # The managed package itself has been verified before dispatch. Older
    # portable entries keep the existing process-isolated worker.
    if($env:CAFE_MANAGED_LAUNCH -cne '1' -and $env:CAFE_SHARED_VERIFIED_PAYLOAD -cne '1'){Start-CafeProcessInitialProfileRefresh;return}
    if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){return}
    if($script:PendingSync['FabMode']){Start-CafeProcessInitialProfileRefresh;return}
    $space=$null;$power=$null;$cancel=$null;$timingStarted=$false
    try{
        Initialize-CafeManagedStartupReadType
        $defs=@('function Get-CafeHttpBytes {'+(Get-Command Get-CafeManagedCancellableStartupHttpBytes -CommandType Function).Definition+'}')
        foreach($name in @('ConvertFrom-CafeCloudJson','Assert-CafeCloudSnapshot','ConvertTo-CafeGraphicsPreset','Get-CafeCS2CfgSensitivity','ConvertTo-CafeCS2Sensitivity','Get-CafeBackendSnapshotData','Get-CafeMirrorSnapshotData')){
            $defs+=('function '+$name+' {'+(Get-Command $name -CommandType Function).Definition+'}')
        }
        $space=[RunspaceFactory]::CreateRunspace();$space.ApartmentState=[Threading.ApartmentState]::MTA
        $space.ThreadOptions=[Management.Automation.Runspaces.PSThreadOptions]::ReuseThread;$space.Open()
        $cancel=[Threading.CancellationTokenSource]::new();$cancel.CancelAfter([TimeSpan]::FromSeconds(90));$power=[PowerShell]::Create();$power.Runspace=$space
        $workerText={
            param($definitions,$cfg,$scale,$backend,$mirror,[Threading.CancellationToken]$token)
            $ErrorActionPreference='Stop';$script:CafeStartupReadCancel=$token
            $script:GamingProfiles=@{FabMode=@{ConfigFile=$cfg;ScalingMode=$scale}}
            $script:BackendBaseUrl=$backend;$script:MirrorRawBase=$mirror
            . ([scriptblock]::Create($definitions))
            try{$result=Get-CafeBackendSnapshotData 'FabMode'}catch{$token.ThrowIfCancellationRequested();$result=Get-CafeMirrorSnapshotData 'FabMode'}
            $token.ThrowIfCancellationRequested()
            if(-not $result -or @($result).Count -ne 1){throw 'Missing startup profile snapshot.'}
            $serialized=[Management.Automation.PSSerializer]::Serialize($result,12)
            if($serialized.Length -gt 16777216){throw 'Startup result exceeds its bound.'}
            return $serialized
        }
        $null=$power.AddScript($workerText.ToString())
        foreach($arg in @(($defs -join [Environment]::NewLine),[string]$script:GamingProfiles['FabMode'].ConfigFile,[int]$script:GamingProfiles['FabMode'].ScalingMode,[string]$script:BackendBaseUrl,[string]$script:MirrorRawBase,$cancel.Token)){
            $null=$power.AddArgument($arg)
        }
        $script:InitialProfileRefreshTimingId=Start-CafeTimingOperation -Type 'Local' -Name 'Initial selected profile refresh' -Group Startup;$timingStarted=$true
        $script:StartupProfileToken=Get-CafeStartupProfileToken;$script:StartupProfileInvalid=$false
        $script:StartupProfileJob=[CafeManagedStartupReadWorkerV1]::new($power,$space,$cancel)
        $power=$null;$space=$null;$cancel=$null
        $script:StartupProfileTimer=New-Object System.Windows.Forms.Timer
        $script:StartupProfileTimer.Interval=100
        $script:StartupProfileTimer.Add_Tick({Complete-CafeInitialProfileRefresh})
        $script:StartupProfileTimer.Start()
    }catch{
        if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){
            $script:StartupProfileInvalid=$true;Stop-CafeManagedStartupProfileWorker $script:StartupProfileJob
            Remove-Variable StartupProfileJob -Scope Script
            $script:ProfileRefreshStatus['FabMode']='LocalFallback';Set-CafeCloudReadSourceDisplay LocalFallback
            Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId Failed;Complete-CafeStartupPart $true
            return
        }
        if($power){$power.Dispose()};if($space){$space.Dispose()};if($cancel){$cancel.Dispose()}
        if($timingStarted){Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId Failed}
        # Only pre-dispatch failure may select existing process worker; no
        # overlapping reads or fallback after a managed job has started.
        Start-CafeProcessInitialProfileRefresh
    }
}
function Complete-CafeInitialProfileRefresh {
    if(-not (Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue)){return}
    $worker=$script:StartupProfileJob
    if($worker -is [Management.Automation.Job]){Complete-CafeProcessInitialProfileRefresh;return}
    if(-not $worker -or $worker.GetType().FullName -cne 'CafeManagedStartupReadWorkerV1' -or -not $worker.Completed -or -not $form.Enabled){return}
    $script:StartupProfileTimer.Stop();$script:StartupProfileTimer.Dispose()
    try{
        if($script:StartupProfileInvalid -or $script:SelectedProfile -cne 'FabMode' -or $script:PendingSync['FabMode'] -or (Get-CafeStartupProfileToken) -cne $script:StartupProfileToken){
            Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId Skipped;return
        }
        $snapshot=[Management.Automation.PSSerializer]::Deserialize($worker.TakeSnapshot())
        if(-not $snapshot -or @($snapshot).Count -ne 1){throw 'Missing initial profile response.'}
        $source=Refresh-ProfileFromBackend -ProfileName 'FabMode' -StartupSnapshot $snapshot -TimingGroup Startup
        if($source -ne 'Superseded'){Update-SelectedProfileCard -Name 'FabMode'}
        Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId $(if($source -in @('Backend','GitHubMirror')){'Success'}else{'Failed'})
    }catch{
        if(-not $script:StartupProfileInvalid){$script:ProfileRefreshStatus['FabMode']='LocalFallback';Set-CafeCloudReadSourceDisplay LocalFallback;Update-SelectedProfileCard -Name 'FabMode'}
        Complete-CafeTimingOperation $script:InitialProfileRefreshTimingId Failed
    }finally{
        $worker.CancelAndRelease();Remove-Variable StartupProfileJob -Scope Script;Complete-CafeStartupPart $true
    }
}
