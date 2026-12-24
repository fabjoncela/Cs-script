#Requires -Version 5.1
# Disposable loopback transport prototype only. No production URL or files.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Net.Http
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
public sealed class CafeLoopbackStartupFixture : IDisposable {
    TcpListener listener;
    TcpClient accepted;
    readonly ManualResetEventSlim stop = new ManualResetEventSlim(false);
    readonly Task worker;
    public int Port { get; private set; }
    public int Accepted;
    public CafeLoopbackStartupFixture(string kind) {
        listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start(1);
        Port = ((IPEndPoint)listener.LocalEndpoint).Port;
        worker = Task.Factory.StartNew(() => Serve(kind), CancellationToken.None,
            TaskCreationOptions.LongRunning, TaskScheduler.Default);
    }
    void Send(NetworkStream stream, string text) {
        byte[] bytes = Encoding.ASCII.GetBytes(text); stream.Write(bytes,0,bytes.Length); stream.Flush();
    }
    void Serve(string kind) {
        try {
            using (TcpClient client = listener.AcceptTcpClient()) {
                accepted = client; Interlocked.Increment(ref Accepted);
                using (NetworkStream stream = client.GetStream()) {
                    stream.ReadTimeout = 3000;
                    int n, tail = 0, total = 0;
                    do {
                        n = stream.ReadByte();
                        if (n < 0) return;
                        total++;
                        tail = (tail << 8) | n;
                        if (total > 16000) return;
                    } while (tail != 0x0D0A0D0A);
                    if (kind == "header-stall") { stop.Wait(5000); return; }
                    if (kind == "body-stall") {
                        Send(stream, "HTTP/1.1 200 OK\r\nContent-Length: 80\r\nConnection: close\r\n\r\npartial");
                        stop.Wait(5000); return;
                    }
                    if (kind == "oversize-length") {
                        Send(stream, "HTTP/1.1 200 OK\r\nContent-Length: 2048\r\nConnection: close\r\n\r\n");
                        stop.Wait(100); return;
                    }
                    if (kind == "oversize-chunked") {
                        Send(stream, "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n800\r\n" +
                            new string('x',2048) + "\r\n0\r\n\r\n"); return;
                    }
                    if (kind == "redirect") {
                        Send(stream,"HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:" + Port +
                            "/must-not-follow\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); return;
                    }
                    Send(stream,"HTTP/1.1 200 OK\r\nX-Profile-Revision: 11\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}");
                }
            }
        } catch (IOException) {} catch (SocketException) {} catch (ObjectDisposedException) {}
    }
    public void Dispose() {
        stop.Set(); listener.Stop(); TcpClient c = accepted; if (c != null) c.Close();
        if (!worker.Wait(5000)) throw new InvalidOperationException("fixture shutdown timed out");
        stop.Dispose(); worker.Dispose();
    }
}
'@
function Read-InertLoopbackCandidate([uri]$Uri,[int]$Limit,[Threading.CancellationToken]$Token,[int]$DeadlineMilliseconds){
    if($Uri.Scheme -cne 'http' -or $Uri.Host -cne '127.0.0.1' -or $Uri.AbsolutePath -cne '/fixture' -or $Limit -lt 1 -or $Limit -gt 4096){throw 'Fixture is loopback-only.'}
    $handler=[Net.Http.HttpClientHandler]::new()
    $client=$null;$req=$null;$response=$null
    try{
        $handler.AllowAutoRedirect=$false
        $handler.UseProxy=$false
        $handler.SslProtocols=[Security.Authentication.SslProtocols]::Tls12
        $client=[Net.Http.HttpClient]::new($handler)
        $client.MaxResponseContentBufferSize=$Limit
        $client.Timeout=[TimeSpan]::FromMilliseconds($DeadlineMilliseconds)
        $req=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,$Uri)
        $req.Headers.CacheControl=[Net.Http.Headers.CacheControlHeaderValue]::new()
        $req.Headers.CacheControl.NoCache=$true
        $response=$client.SendAsync($req,[Net.Http.HttpCompletionOption]::ResponseContentRead,$Token).GetAwaiter().GetResult()
        if($response.StatusCode -ne [Net.HttpStatusCode]::OK){throw 'Fixture HTTP refused.'}
        $bytes=$response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        if($bytes.Length -gt $Limit){throw 'Fixture response exceeded cap.'}
        $rev=@($response.Headers.GetValues('X-Profile-Revision'))
        if($rev.Count -ne 1){throw 'Fixture revision not unique.'}
        [pscustomobject]@{Bytes=$bytes;Revision=$rev[0]}
    }finally{
        if($response){$response.Dispose()};if($req){$req.Dispose()};if($client){$client.Dispose()}else{$handler.Dispose()}
    }
}
$prior=[Net.ServicePointManager]::SecurityProtocol
foreach($kind in @('valid','header-stall','body-stall','oversize-length','oversize-chunked','redirect','timeout')){
    $actual=if($kind -ceq 'timeout'){'body-stall'}else{$kind}
    $server=[CafeLoopbackStartupFixture]::new($actual);$cancel=[Threading.CancellationTokenSource]::new()
    try{
        if($kind -cin @('header-stall','body-stall')){$cancel.CancelAfter(120)}
        $elapsed=[Diagnostics.Stopwatch]::StartNew();$failure=$false;$value=$null
        $deadline=if($kind -ceq 'timeout'){160}else{3000}
        try{$value=Read-InertLoopbackCandidate ([uri]('http://127.0.0.1:'+$server.Port+'/fixture')) 512 $cancel.Token $deadline}
        catch{$failure=$true}
        if($kind -ceq 'valid'){
            if($failure -or [Text.Encoding]::UTF8.GetString($value.Bytes) -cne '{}' -or $value.Revision -cne '11'){throw 'Valid fixed fixture rejected.'}
        }elseif(-not $failure -or $null -ne $value){throw ('Unexpected partial/invalid acceptance: '+$kind)}
        if($kind -cin @('header-stall','body-stall','timeout') -and $elapsed.ElapsedMilliseconds -gt 1500){throw ('Cancellation was not timely: '+$kind)}
        if($server.Accepted -ne 1){throw ('Unexpected fixture connection count: '+$kind)}
        Write-Output ('Loopback '+$kind+' result='+$(if($failure){'Rejected'}else{'Complete'})+' elapsed='+$elapsed.ElapsedMilliseconds+'ms')
    }finally{$cancel.Dispose();$server.Dispose()}
}
if([Net.ServicePointManager]::SecurityProtocol -ne $prior){throw 'Per-handler transport altered process-global TLS protocol.'}
'PASS: loopback valid, blocked redirect, oversize, delayed headers/body and deadline; no partial bytes and unchanged process TLS. This is not production network or UI close acceptance.'
