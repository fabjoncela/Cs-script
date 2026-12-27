#Requires -Version 5.1
# Injected only into independently attested managed payloads. The original
# portable/process worker remains the fixed fallback; no host trust is changed.
function Initialize-CafeManagedStartupReadType {
    if('CafeManagedStartupReadWorkerV1' -as [type]){return}
    Add-Type -AssemblyName System.Net.Http
    $assembly=[Management.Automation.PowerShell].Assembly.Location
    $httpAssembly=[Net.Http.HttpClient].Assembly.Location
    Add-Type -ReferencedAssemblies @($assembly,$httpAssembly,'System.dll','System.Core.dll') -TypeDefinition @'
using System;
using System.Collections.ObjectModel;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Threading;
using System.Threading.Tasks;
using System.Net.Http;
public sealed class CafeManagedStartupReadWorkerV1 {
    readonly PowerShell power; readonly Runspace space; readonly CancellationTokenSource cancel;
    readonly IAsyncResult pending; RegisteredWaitHandle lateCleanup; int taken; int draining; int disposing; int released;
    public CafeManagedStartupReadWorkerV1(PowerShell p,Runspace r,CancellationTokenSource c) {
        power=p; space=r; cancel=c; pending=power.BeginInvoke();
    }
    // A transport task that outlives bounded cancellation must still release
    // any racing successful response, and observe any late fault. This is
    // native cleanup only; it never emits results or invokes PowerShell.
    public static void ReleaseLateHttpResponse(Task<HttpResponseMessage> pendingHttp) {
        pendingHttp.ContinueWith(t => {
            try {
                if(t.Status==TaskStatus.RanToCompletion) t.Result.Dispose();
                else if(t.IsFaulted) { var observed=t.Exception; }
            } catch {}
        }, CancellationToken.None, TaskContinuationOptions.ExecuteSynchronously, TaskScheduler.Default);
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
    [CmdletBinding(DefaultParameterSetName='Single')]
    param([Parameter(Mandatory=$true,Position=0,ParameterSetName='Single')][string]$Uri,[int]$MaxBytes=1048576,
          [Parameter(Mandatory=$true,ParameterSetName='BackendBatch')][string[]]$BatchUris)
    if($MaxBytes -lt 1 -or $MaxBytes -gt 4194304){throw 'Cloud response size limit is invalid.'}
    $cfg=[string]$script:GamingProfiles['FabMode'].ConfigFile
    if($cfg -cnotmatch '\A[A-Za-z0-9_.-]+\.cfg\z'){throw 'Unexpected startup CFG path.'}
    $batch=$PSCmdlet.ParameterSetName -ceq 'BackendBatch'
    if($batch){
        $expected=@('/v1/profiles/FabMode','/v1/graphics/FabMode',('/v1/cfg/'+$cfg))
        if($BatchUris.Count -ne 3 -or $MaxBytes -gt 2097152){throw 'Unexpected startup backend batch.'}
        # Validate all three exact independent reads before any network activity.
        for($i=0;$i -lt 3;$i++){
            if($BatchUris[$i] -cne ('https://fabjon-hp.tail681ec9.ts.net:10000'+$expected[$i])){throw 'Unexpected startup backend batch.'}
        }
        $inputUris=$BatchUris
    }else{$inputUris=@($Uri)}
    $parsedUris=@()
    foreach($value in $inputUris){
        $parsed=$null
        if(-not [Uri]::TryCreate($value,[UriKind]::Absolute,[ref]$parsed) -or $parsed.Scheme -ne 'https' -or
           $parsed.UserInfo -or $parsed.Fragment -or $parsed.Host -notin @('fabjon-hp.tail681ec9.ts.net','raw.githubusercontent.com')){
            throw 'Unexpected cloud URL.'
        }
        if($parsed.Host -ceq 'fabjon-hp.tail681ec9.ts.net'){
            if($parsed.Port -ne 10000 -or $parsed.AbsolutePath -cnotin @('/v1/profiles/FabMode','/v1/graphics/FabMode',('/v1/cfg/'+$cfg)) -or $parsed.Query){throw 'Unexpected startup backend path.'}
        }else{
            if($parsed.Port -ne 443 -or $parsed.AbsolutePath -cnotin @('/fabjoncela/cafelauncher-backend-mirror/main/mirror-manifest.json','/fabjoncela/cafelauncher-backend-mirror/main/profiles/FabMode.json','/fabjoncela/cafelauncher-backend-mirror/main/graphics/FabMode.json',('/fabjoncela/cafelauncher-backend-mirror/main/cfg/'+$cfg)) -or
               ($parsed.Query -and $parsed.Query -cnotmatch '\A\?fresh=[a-f0-9]{32}\z')){throw 'Unexpected startup mirror path.'}
        }
        $parsedUris+=,$parsed
    }
    $script:CafeStartupReadCancel.ThrowIfCancellationRequested()
    Add-Type -AssemblyName System.Net.Http
    $requests=[Collections.Generic.List[object]]::new()
    $cancel=[Threading.CancellationTokenSource]::CreateLinkedTokenSource($script:CafeStartupReadCancel)
    $results=[object[]]::new($parsedUris.Count)
    try{
        # Prepare all routes separately (PAC/proxy routing may vary by path).
        # Never share a configured credential-bearing IWebProxy.
        foreach($parsed in $parsedUris){
            $context=[pscustomobject]@{Index=$requests.Count;Handler=[Net.Http.HttpClientHandler]::new();Client=$null;Request=$null;Task=$null}
            $requests.Add($context)
            $handler=$context.Handler
            $handler.AllowAutoRedirect=$false;$handler.UseCookies=$false;$handler.UseDefaultCredentials=$false
            $handler.Credentials=$null;$handler.DefaultProxyCredentials=$null
            $configuredProxy=[Net.WebRequest]::DefaultWebProxy
            if($null -eq $configuredProxy -or $configuredProxy.IsBypassed($parsed)){
                $handler.UseProxy=$false
            }else{
                $proxyRoute=$configuredProxy.GetProxy($parsed)
                if($null -eq $proxyRoute -or $proxyRoute -eq $parsed){throw 'Startup proxy routing unavailable.'}
                if(-not $proxyRoute.IsAbsoluteUri -or $proxyRoute.Scheme -notin @('http','https') -or $proxyRoute.UserInfo){throw 'Unexpected startup proxy route.'}
                $handler.Proxy=[Net.WebProxy]::new($proxyRoute,$false)
                $handler.Proxy.Credentials=$null;$handler.UseProxy=$true
            }
            $cancel.Token.ThrowIfCancellationRequested()
            $handler.SslProtocols=[Security.Authentication.SslProtocols](([int][Net.ServicePointManager]::SecurityProtocol) -bor [int][Security.Authentication.SslProtocols]::Tls12)
            $context.Client=[Net.Http.HttpClient]::new($handler)
            $context.Client.MaxResponseContentBufferSize=$MaxBytes;$context.Client.Timeout=[TimeSpan]::FromSeconds(12)
            $context.Request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,$parsed)
            $context.Request.Headers.UserAgent.ParseAdd('CafeLauncher-BackendRead')
            $context.Request.Headers.Accept.ParseAdd('application/json, text/plain')
            $context.Request.Headers.CacheControl=[Net.Http.Headers.CacheControlHeaderValue]::new()
            $context.Request.Headers.CacheControl.NoCache=$true
        }
        # Issue the independent reads before waiting. Each has the same
        # response cap and 12-second deadline; single/manifest reads still
        # issue exactly one request. No global connection settings change.
        foreach($context in $requests){
            $cancel.Token.ThrowIfCancellationRequested()
            $context.Task=$context.Client.SendAsync($context.Request,[Net.Http.HttpCompletionOption]::ResponseContentRead,$cancel.Token)
        }
        $remaining=[Collections.Generic.List[object]]::new()
        foreach($context in $requests){$remaining.Add($context)}
        while($remaining.Count){
            $tasks=[Threading.Tasks.Task[]]@($remaining|ForEach-Object {$_.Task})
            $finished=[Threading.Tasks.Task]::WaitAny($tasks)
            $context=$remaining[$finished];$remaining.RemoveAt($finished)
            $response=$context.Task.GetAwaiter().GetResult()
            if($response.StatusCode -ne [Net.HttpStatusCode]::OK){throw 'Cloud read failed.'}
            $bytes=$response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
            $cancel.Token.ThrowIfCancellationRequested()
            if($bytes.Length -gt $MaxBytes){throw 'Cloud response exceeds its size limit.'}
            $revision=@()
            if($response.Headers.Contains('X-Profile-Revision')){$revision=@($response.Headers.GetValues('X-Profile-Revision'))}
            $results[$context.Index]=[pscustomobject]@{Bytes=$bytes;Headers=@{'X-Profile-Revision'=($revision -join ',')}}
        }
        $cancel.Token.ThrowIfCancellationRequested()
    }finally{
        # Drain all requests before allowing mirror fallback; no partial output
        # and no overlapping fallback when cancellation has not reached terminal.
        try{$cancel.Cancel()}catch{}
        $pending=@($requests|ForEach-Object {if($_.Task){$_.Task}})
        $terminal=$true
        if($pending.Count){
            try{$terminal=[Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]$pending,2000)}
            catch{$terminal=@($pending|Where-Object {-not $_.IsCompleted}).Count -eq 0}
        }
        foreach($context in $requests){
            if($context.Task){[CafeManagedStartupReadWorkerV1]::ReleaseLateHttpResponse($context.Task)}
            if($context.Request){$context.Request.Dispose()}
            if($context.Client){$context.Client.Dispose()}else{$context.Handler.Dispose()}
        }
        $cancel.Dispose()
        if(-not $terminal){throw 'Startup batch cancellation did not complete.'}
    }
    # Emit only a full response set, in original path order. The unchanged
    # snapshot reader independently requires all revisions to match.
    foreach($result in $results){$result}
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
        $featureSource=Get-Command Expand-CafeFeatureSource -CommandType Function -ErrorAction SilentlyContinue
        if($featureSource){$defs+=('function Expand-CafeFeatureSource {'+$featureSource.Definition+'}')}
        foreach($name in @('ConvertFrom-CafeCloudJson','Assert-CafeCloudSnapshot','ConvertTo-CafeGraphicsPreset','Get-CafeCS2CfgSensitivity','ConvertTo-CafeCS2Sensitivity','Get-CafeBackendSnapshotData','Get-CafeMirrorSnapshotData')){
            $definition=(Get-Command $name -CommandType Function).Definition
            if($name -ceq 'Get-CafeBackendSnapshotData'){
                $serial='$responses=@($paths|ForEach-Object{Get-CafeHttpBytes -Uri ($script:BackendBaseUrl+$_) -MaxBytes 2097152})'
                if(([regex]::Matches($definition,[regex]::Escape($serial))).Count -ne 1){throw 'Unexpected startup backend read anchor.'}
                $definition=$definition.Replace($serial,'$responses=@(Get-CafeHttpBytes -BatchUris @($paths|ForEach-Object {$script:BackendBaseUrl+$_}) -MaxBytes 2097152)')
            }
            $defs+=('function '+$name+' {'+$definition+'}')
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
            try{$result=Get-CafeBackendSnapshotData 'FabMode'}catch{$token.ThrowIfCancellationRequested();if($_.Exception.Message -ceq 'Startup batch cancellation did not complete.'){throw};$result=Get-CafeMirrorSnapshotData 'FabMode'}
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
