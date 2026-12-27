#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$src=Join-Path (Split-Path -Parent $PSScriptRoot) 'launcher\managed\CafeManagedStartupProfileWorker.ps1'
$tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($src,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Managed source parser failed.'}
$workerType=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Initialize-CafeManagedStartupReadType'})
if($workerType.Count -ne 1){throw 'Managed transport cleanup unavailable.'}
. ([scriptblock]::Create($workerType[0].Extent.Text))
Initialize-CafeManagedStartupReadType
$late=[Threading.Tasks.TaskCompletionSource[Net.Http.HttpResponseMessage]]::new()
$lateResponse=[Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::OK)
$lateResponse.Content=[Net.Http.ByteArrayContent]::new([byte[]]@(1))
[CafeManagedStartupReadWorkerV1]::ReleaseLateHttpResponse($late.Task)
$late.SetResult($lateResponse)
$disposed=$false
try{$null=$lateResponse.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()}catch{$disposed=$_.Exception.InnerException -is [ObjectDisposedException]}
if(-not $disposed){throw 'Native late response was not disposed.'}
$fn=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Get-CafeManagedCancellableStartupHttpBytes'})
if($fn.Count -ne 1){throw 'Managed transport source absent.'}
. ([scriptblock]::Create($fn[0].Extent.Text))
$script:GamingProfiles=@{FabMode=@{ConfigFile='fab.cfg'}}
$blocked=[Threading.CancellationTokenSource]::new();$blocked.Cancel();$script:CafeStartupReadCancel=$blocked.Token
$base='https://fabjon-hp.tail681ec9.ts.net:10000'
$exact=@("$base/v1/profiles/FabMode","$base/v1/graphics/FabMode","$base/v1/cfg/fab.cfg")
try{
    foreach($bad in @(@($exact[0],$exact[0],$exact[2]),@($exact[0],$exact[2],$exact[1]),@($exact[0],$exact[1],'https://raw.githubusercontent.com/fabjoncela/cafelauncher-backend-mirror/main/cfg/fab.cfg'))){
        $rejected=$false
        try{$null=Get-CafeManagedCancellableStartupHttpBytes -BatchUris $bad}catch{$rejected=$_.Exception.Message -ceq 'Unexpected startup backend batch.'}
        if(-not $rejected){throw 'Unexpected backend batch accepted.'}
    }
    $rejected=$false;try{$null=Get-CafeManagedCancellableStartupHttpBytes -BatchUris $exact}catch{$rejected=$_.Exception.InnerException -is [OperationCanceledException]}
    if(-not $rejected){throw 'Exact backend batch did not respect canceled parent.'}
}finally{$blocked.Dispose()}
$statements=@($fn[0].Body.EndBlock.Statements);$start=-1
for($i=0;$i -lt $statements.Count;$i++){if($statements[$i].Extent.Text -ceq 'Add-Type -AssemblyName System.Net.Http'){$start=$i;break}}
if($start -lt 0){throw 'Exact transport body missing.'}
$body=($statements[$start..($statements.Count-1)]|ForEach-Object {$_.Extent.Text})-join [Environment]::NewLine
$batch=[scriptblock]::Create('param([uri[]]$parsedUris,[int]$MaxBytes,[Threading.CancellationToken]$token); $script:CafeStartupReadCancel=$token;'+$body)
Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
public sealed class CafeLoopbackStartupBatchFixture : IDisposable {
    readonly TcpListener listener = new TcpListener(IPAddress.Loopback,0);
    readonly ManualResetEventSlim stop = new ManualResetEventSlim(false);
    readonly Task accept;
    readonly System.Collections.Concurrent.ConcurrentBag<Task> clients = new System.Collections.Concurrent.ConcurrentBag<Task>();
    int active;
    public int Peak;
    public int Accepted;
    public bool LeakedHeader;
    public int Port { get; private set; }
    public CafeLoopbackStartupBatchFixture(string kind) {
        listener.Start(3); Port=((IPEndPoint)listener.LocalEndpoint).Port;
        accept=Task.Factory.StartNew(()=> {
            try { for(int i=0;i<3||kind=="proxy";i++){
                if(stop.IsSet)return;
                TcpClient c=listener.AcceptTcpClient(); Interlocked.Increment(ref Accepted);
                clients.Add(Task.Factory.StartNew(()=> Serve(c,kind),CancellationToken.None,TaskCreationOptions.LongRunning,TaskScheduler.Default));}
            } catch(SocketException){} catch(ObjectDisposedException){}
        },CancellationToken.None,TaskCreationOptions.LongRunning,TaskScheduler.Default);
    }
    void Serve(TcpClient c,string kind){
        using(c){
            try{
                c.ReceiveTimeout=2000;NetworkStream s=c.GetStream();var bytes=new MemoryStream();int n,tail=0;
                do {n=s.ReadByte();if(n<0)return;bytes.WriteByte((byte)n);tail=(tail<<8)|n;if(bytes.Length>16000)return;}while(tail!=0x0D0A0D0A);
                string request=Encoding.ASCII.GetString(bytes.ToArray());
                if(kind=="proxy"){
                    foreach(string line in request.Split(new string[]{"\r\n"},StringSplitOptions.RemoveEmptyEntries))
                        if(line.StartsWith("Authorization:",StringComparison.OrdinalIgnoreCase)||line.StartsWith("Proxy-Authorization:",StringComparison.OrdinalIgnoreCase)||line.StartsWith("Cookie:",StringComparison.OrdinalIgnoreCase))LeakedHeader=true;
                    stop.Wait(500);
                    Write(s,"HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=fixture\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");return;
                }
                int i=request.StartsWith("GET /0 ")?0:request.StartsWith("GET /1 ")?1:request.StartsWith("GET /2 ")?2:-1;
                if(i<0)return;
                int a=Interlocked.Increment(ref active),p;
                do{p=Peak;if(a<=p)break;}while(Interlocked.CompareExchange(ref Peak,a,p)!=p);
                try{
                    if(kind=="failure" && i==2){Write(s,"HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");return;}
                    if(kind=="failure" || kind=="cancel"){stop.Wait(5000);return;}
                    stop.Wait(500);
                    Write(s,"HTTP/1.1 200 OK\r\nX-Profile-Revision: 11\r\nContent-Length: 1\r\nConnection: close\r\n\r\n"+i.ToString());
                }finally{Interlocked.Decrement(ref active);}
            }catch(IOException){}catch(SocketException){}
        }
    }
    static void Write(NetworkStream s,string v){byte[] b=Encoding.ASCII.GetBytes(v);s.Write(b,0,b.Length);s.Flush();}
    public void Dispose(){stop.Set();listener.Stop();if(!accept.Wait(3000)||!Task.WaitAll(clients.ToArray(),3000))throw new InvalidOperationException("Batch fixture shutdown timeout");stop.Dispose();}
}
"@
$prior=[Net.ServicePointManager]::SecurityProtocol;$oldProxy=[Net.WebRequest]::DefaultWebProxy
try{
    [Net.WebRequest]::DefaultWebProxy=[Net.WebProxy]::new()
    foreach($kind in 'valid','failure','cancel','proxy'){
        $server=[CafeLoopbackStartupBatchFixture]::new($kind);$cts=[Threading.CancellationTokenSource]::new()
        try{
            $uris=@(0..2|ForEach-Object {[uri]("http://127.0.0.1:"+$server.Port+"/"+$_)})
            if($kind -ceq 'proxy'){
                $proxy=[Net.WebProxy]::new(('http://127.0.0.1:'+$server.Port),$false)
                $proxy.Credentials=[Net.NetworkCredential]::new('fixture-user','non-secret-fixture-value')
                [Net.WebRequest]::DefaultWebProxy=$proxy
                $uris=@(0..2|ForEach-Object {[uri]("https://cafe-startup-batch-"+$_+".invalid/fixture")})
            }
            if($kind -ceq 'cancel'){$cts.CancelAfter(350)}
            $clock=[Diagnostics.Stopwatch]::StartNew();$value=@();$failed=$false
            try{$value=@(& $batch $uris 512 $cts.Token)}catch{$failed=$true;Write-Output ('Batch rejection: '+$_.Exception.GetType().Name)}
            if($kind -ceq 'valid'){
                if($failed -or $value.Count -ne 3 -or $server.Accepted -ne 3 -or $server.Peak -lt 2 -or
                    (@($value|ForEach-Object {[Text.Encoding]::ASCII.GetString($_.Bytes)})-join ',') -cne '0,1,2' -or
                    @($value|Where-Object {$_.Headers['X-Profile-Revision'] -cne '11'}).Count){throw 'Actual batch order/concurrency/revision proof failed.'}
            }elseif(-not $failed -or $value.Count -ne 0 -or $server.Accepted -lt 1 -or $clock.ElapsedMilliseconds -gt 4000){throw 'Actual failed batch was not bounded and atomic.'}
            if($kind -ceq 'proxy'){
                Start-Sleep -Milliseconds 850
                if($server.Accepted -ne 3 -or $server.LeakedHeader -or -not [object]::ReferenceEquals($proxy,[Net.WebRequest]::DefaultWebProxy)){throw 'Batch default proxy credential leakage, retry, or mutation.'}
            }
            Write-Output ("Actual batch "+$kind+" accepted="+$server.Accepted+" peak="+$server.Peak+" elapsed="+$clock.ElapsedMilliseconds+"ms")
        }finally{$cts.Dispose();$server.Dispose()}
    }
    if([Net.ServicePointManager]::SecurityProtocol -ne $prior){throw 'Process TLS was changed.'}
}finally{[Net.WebRequest]::DefaultWebProxy=$oldProxy}
'PASS: exact parallel transport body, ordered complete response set, independently bounded failures and parent cancellation, unchanged process TLS. No live requests.'
