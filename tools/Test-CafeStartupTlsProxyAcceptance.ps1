#Requires -Version 5.1
# Genuine disposable-hosted TLS/proxy acceptance of exact startup transport.
# This deliberately must never change a real installed user's trust store.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ManagedWorkerSource)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:RUNNER_OS -cne 'Windows' -or -not $env:RUNNER_TEMP){
    throw 'TLS trust fixture requires a disposable GitHub-hosted Windows runner.'
}
# The job is disposable and administrator-owned. Use the temporary machine
# Root store to avoid Windows' interactive CurrentUser root trust warning;
# a unique certificate's public bytes only, removed in finally.
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{
    $principal=[Security.Principal.WindowsPrincipal]::new($identity)
    if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Disposable fixture requires its administrator runner account.'}
}finally{$identity.Dispose()}
Add-Type -AssemblyName System.Net.Http
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Net.Security;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
public sealed class CafeStartupInvalidProxyFixture : IWebProxy {
    readonly Uri route;
    public CafeStartupInvalidProxyFixture(Uri value) { route=value; }
    public ICredentials Credentials { get; set; }
    public Uri GetProxy(Uri destination) { return route; }
    public bool IsBypassed(Uri destination) { return false; }
}
public sealed class CafeStartupTlsFixture : IDisposable {
    readonly TcpListener listener;
    readonly Task worker;
    readonly ManualResetEventSlim stop=new ManualResetEventSlim(false);
    TcpClient acceptedClient;
    public int Port {get; private set;}
    public int Accepted;
    public bool LeakedHeader;
    public CafeStartupTlsFixture(string mode,X509Certificate2 cert) {
        listener=new TcpListener(IPAddress.Loopback,0);listener.Start(1);
        Port=((IPEndPoint)listener.LocalEndpoint).Port;
        worker=Task.Factory.StartNew(()=>Serve(mode,cert),CancellationToken.None,TaskCreationOptions.LongRunning,TaskScheduler.Default);
    }
    void Inspect(Stream stream) {
        int tail=0,n,total=0;var header=new StringBuilder();
        do { n=stream.ReadByte();if(n<0)return;total++;if(total>16000)return;
            header.Append((char)n);tail=(tail<<8)|n;
        }while(tail!=0x0D0A0D0A);
        foreach(string line in header.ToString().Split(new string[]{"\r\n"},StringSplitOptions.RemoveEmptyEntries))
            if(line.StartsWith("Authorization:",StringComparison.OrdinalIgnoreCase)
                ||line.StartsWith("Proxy-Authorization:",StringComparison.OrdinalIgnoreCase)
                ||line.StartsWith("Cookie:",StringComparison.OrdinalIgnoreCase))LeakedHeader=true;
    }
    void Send(Stream stream,string text) {byte[] data=Encoding.ASCII.GetBytes(text);stream.Write(data,0,data.Length);stream.Flush();}
    void Serve(string mode,X509Certificate2 cert) {
        try {
            using(TcpClient c=listener.AcceptTcpClient()){
                acceptedClient=c;Interlocked.Increment(ref Accepted);
                using(NetworkStream network=c.GetStream()){
                    network.ReadTimeout=4000;network.WriteTimeout=4000;
                    if(mode=="tls-stall"){stop.Wait(5000);return;}
                    if(mode=="proxy"){
                        Inspect(network);
                        Send(network,"HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=fixture\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                    }else{
                        using(SslStream ssl=new SslStream(network,false)){
                            ssl.AuthenticateAsServer(cert,false,SslProtocols.Tls12,false);
                            ssl.ReadTimeout=4000; ssl.WriteTimeout=4000;
                            Inspect(ssl);
                            Send(ssl,"HTTP/1.1 200 OK\r\nX-Profile-Revision: 11\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}");
                        }
                    }
                }
            }
            if(mode=="proxy"){
                // Refuse unexpected automatic credential retry and count it
                // without exposing any received header value.
                for(int i=0;i<40&&!stop.IsSet;i++){
                    if(listener.Pending()){
                        using(TcpClient second=listener.AcceptTcpClient()){
                            Interlocked.Increment(ref Accepted);second.ReceiveTimeout=500;
                            using(NetworkStream stream=second.GetStream()){Inspect(stream);}
                        }break;
                    }
                    stop.Wait(20);
                }
            }
        }catch(IOException){}catch(SocketException){}catch(AuthenticationException){}catch(ObjectDisposedException){}
    }
    public void Dispose(){
        stop.Set();listener.Stop();TcpClient c=acceptedClient;if(c!=null)c.Close();
        if(!worker.Wait(6000))throw new InvalidOperationException("TLS fixture did not stop.");
        stop.Dispose();worker.Dispose();
    }
}
'@
# Read exactly the candidate transport-body statements, with the URI intake
# replaced only in this hosted fixture to allow the ephemeral local server.
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($ManagedWorkerSource,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Startup worker source parse failed.'}
$workerType=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Initialize-CafeManagedStartupReadType'})
if($workerType.Count -ne 1){throw 'Managed transport cleanup unavailable.'}
. ([scriptblock]::Create($workerType[0].Extent.Text))
Initialize-CafeManagedStartupReadType
$fn=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Get-CafeManagedCancellableStartupHttpBytes'})
if($fn.Count -ne 1){throw 'Production transport function not unique.'}
$parts=@($fn[0].Body.EndBlock.Statements);$start=-1
for($i=0;$i -lt $parts.Count;$i++){if($parts[$i].Extent.Text -ceq 'Add-Type -AssemblyName System.Net.Http'){$start=$i;break}}
if($start -lt 0){throw 'Exact production transport body absent.'}
$body=($parts[$start..($parts.Length-1)]|ForEach-Object {$_.Extent.Text})-join [Environment]::NewLine
$transport=[scriptblock]::Create('param([uri]$parsed,[int]$MaxBytes,[Threading.CancellationToken]$token); $script:CafeStartupReadCancel=$token;$parsedUris=@($parsed);'+$body)
$priorProxy=[Net.WebRequest]::DefaultWebProxy;$priorTls=[Net.ServicePointManager]::SecurityProtocol
$cert=$null;$publicCert=$null;$store=$null;$added=$false
try{
    # Disposable hosted account only, unique short-lived fixture certificate.
    $fixtureName='CafeStartupTlsFixture-'+[guid]::NewGuid().ToString('N')
    $cert=New-SelfSignedCertificate -DnsName 'localhost' -CertStoreLocation 'Cert:\CurrentUser\My' -FriendlyName $fixtureName -NotAfter ([datetime]::Now.AddHours(1)) -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 -Type SSLServerAuthentication
    if(-not $cert -or -not $cert.HasPrivateKey){throw 'Hosted fixture certificate unavailable.'}
    Write-Output 'TLS fixture ephemeral certificate generated.'
    $publicCert=[Security.Cryptography.X509Certificates.X509Certificate2]::new($cert.Export([Security.Cryptography.X509Certificates.X509ContentType]::Cert))
    $store=[Security.Cryptography.X509Certificates.X509Store]::new('Root','LocalMachine')
    $store.Open([Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
    if(@($store.Certificates|Where-Object Thumbprint -CEQ $cert.Thumbprint).Count){throw 'Unexpected pre-existing fixture trust.'}
    [Net.WebRequest]::DefaultWebProxy=[Net.WebProxy]::new()
    foreach($mode in @('untrusted','trusted','mismatch','tls-stall','proxy')){
        Write-Output ('TLS fixture starting '+$mode)
        if($mode -ceq 'trusted'){$store.Add($publicCert);$added=$true;Write-Output 'TLS fixture temporary public root installed.'}
        $kind=if($mode -ceq 'proxy'){'proxy'}elseif($mode -ceq 'tls-stall'){'tls-stall'}else{'tls'}
        $server=[CafeStartupTlsFixture]::new($kind,$cert);$cts=[Threading.CancellationTokenSource]::new()
        try{
            if($mode -ceq 'proxy'){
                # Disposable process only; default proxy should be consulted
                # without credentials. Reserve .invalid, no live user host.
                [Net.WebRequest]::DefaultWebProxy=[Net.WebProxy]::new(('http://127.0.0.1:'+$server.Port),$false)
                # Inert fixture-only credentials prove ambient proxy authentication is not reused.
                [Net.WebRequest]::DefaultWebProxy.Credentials=[Net.NetworkCredential]::new('fixture-user','non-secret-fixture-value')
                $uri=[uri]'https://cafe-startup-test.invalid/fixture'
            }else{
                [Net.WebRequest]::DefaultWebProxy=[Net.WebProxy]::new()
                $hostName=if($mode -cin @('mismatch','tls-stall')){'127.0.0.1'}else{'localhost'}
                $uri=[uri]("https://${hostName}:$($server.Port)/fixture")
                if($mode -ceq 'tls-stall'){$cts.CancelAfter(1000)}
            }
            $proxyAtEntry=[Net.WebRequest]::DefaultWebProxy
            $proxyCredentialAtEntry=if($proxyAtEntry){$proxyAtEntry.Credentials}else{$null}
            $watch=[Diagnostics.Stopwatch]::StartNew();$failed=$false;$value=$null
            try{$value=& $transport $uri 512 $cts.Token}catch{$failed=$true}
            if($mode -ceq 'trusted'){
                if($failed -or [Text.Encoding]::UTF8.GetString($value.Bytes) -cne '{}' -or $value.Headers['X-Profile-Revision'] -cne '11'){throw 'Trusted local TLS server rejected.'}
            }elseif(-not $failed -or $null -ne $value){throw ('Unexpected TLS/proxy acceptance: '+$mode)}
            if($mode -ceq 'tls-stall' -and $watch.ElapsedMilliseconds -gt 3000){throw 'TLS stall cancellation was not bounded.'}
            if(-not [object]::ReferenceEquals($proxyAtEntry,[Net.WebRequest]::DefaultWebProxy) -or -not [object]::ReferenceEquals($proxyCredentialAtEntry,$proxyAtEntry.Credentials) -or [Net.ServicePointManager]::SecurityProtocol -ne $priorTls){throw 'Transport mutated global proxy/TLS policy.'}
            if($mode -ceq 'proxy'){Start-Sleep -Milliseconds 850}
            if($server.Accepted -ne 1 -or $server.LeakedHeader){throw ('TLS fixture '+$mode+' accepted='+$server.Accepted+' headerLeak='+$server.LeakedHeader+'; expected exactly one loopback connection and no credential headers.')}
            Write-Output ('Actual TLS/proxy '+$mode+' = '+$(if($failed){'Refused'}else{'Verified'})+', no partial payload/credentials, elapsed '+$watch.ElapsedMilliseconds+'ms')
        }finally{$cts.Dispose();$server.Dispose()}
    }
    foreach($route in @($null,[uri]'http://fixture-user:inert@127.0.0.1:1')){
        [Net.WebRequest]::DefaultWebProxy=[CafeStartupInvalidProxyFixture]::new($route)
        $cts=[Threading.CancellationTokenSource]::new()
        try{
            $refused=$false
            try{$null=& $transport ([uri]'https://cafe-startup-test.invalid/fixture') 512 $cts.Token}
            catch{$refused=$_.Exception.Message -cin @('Startup proxy routing unavailable.','Unexpected startup proxy route.')}
            if(-not $refused){throw 'Invalid configured proxy route did not fail closed before transport.'}
        }finally{$cts.Dispose()}
    }
    'PASS: genuine disposable trusted HTTPS only, untrusted and mismatched certificate rejected, stalled handshake cancellation, default proxy 407 no ambient auth or retry; global TLS/proxy policy unchanged.'
}finally{
    [Net.WebRequest]::DefaultWebProxy=$priorProxy
    if($store){try{if($added -and $publicCert){$store.Remove($publicCert)}}finally{$store.Close();$store.Dispose()}}
    if($publicCert){$publicCert.Dispose()}
    if($cert){
        $thumb=$cert.Thumbprint
        if($thumb -cmatch '\A[A-F0-9]{40}\z'){
            $cert.Dispose()
            $path='Cert:\CurrentUser\My\'+$thumb
            if(Test-Path -LiteralPath $path){Remove-Item -LiteralPath $path -DeleteKey -Force}
        }else{throw 'Unexpected fixture certificate thumbprint.'}
    }
}
