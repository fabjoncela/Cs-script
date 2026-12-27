#Requires -Version 5.1
# Inert HttpMessageHandler only; no actual network, credentials, release or publisher execution.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Net.Http
Add-Type -ReferencedAssemblies 'System.dll','System.Core.dll','System.Net.Http.dll' -TypeDefinition @'
using System;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
public sealed class CafeCoreUploadFixtureHandler : HttpMessageHandler {
    public int Calls;
    public int Status=201;
    public bool ThrowTransport;
    public string Endpoint;
    public string Method;
    public string TokenScheme;
    public string Token;
    public string ContentType;
    public string UserAgent;
    public long ContentLength;
    public byte[] Bytes;
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) {
        Calls++;
        Endpoint=request.RequestUri.AbsoluteUri;
        Method=request.Method.Method;
        TokenScheme=request.Headers.Authorization.Scheme;
        Token=request.Headers.Authorization.Parameter;
        ContentType=request.Content.Headers.ContentType.MediaType;
        ContentLength=request.Content.Headers.ContentLength.Value;
        UserAgent=request.Headers.UserAgent.ToString();
        Bytes=request.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult();
        if(ThrowTransport) throw new HttpRequestException("DO_NOT_LOG_SYNTHETIC_TOKEN");
        var answer=new HttpResponseMessage((HttpStatusCode)Status);
        answer.Content=new StringContent("DO_NOT_LOG_SYNTHETIC_BODY");
        if(Status>=300 && Status<400) answer.Headers.Location=new Uri("https://not-the-upload-host.invalid/");
        return Task.FromResult(answer);
    }
}
'@
$module=Import-Module (Join-Path $PSScriptRoot 'CafeCoreExactAssetUpload.psm1') -Force -PassThru
$handler=& $module {New-CafeCoreUploadHandler}
try{
    if($handler.AllowAutoRedirect -or $handler.UseCookies -or $handler.UseDefaultCredentials){throw 'Production HTTP handler is not isolated.'}
}finally{$handler.Dispose()}
if(@($module.ExportedFunctions.Keys).Count -ne 1 -or -not $module.ExportedFunctions.ContainsKey('Invoke-CafeCoreExactAssetUpload')){throw 'Unexpected transport export.'}

$path=Join-Path ([IO.Path]::GetTempPath()) ('CafeCoreUploadFixture-'+[guid]::NewGuid().ToString('N'))
$bytes=[byte[]](0,1,13,10,127,128,255)
[IO.File]::WriteAllBytes($path,$bytes)
$stream=$null
try{
    $stream=[IO.FileStream]::new($path,'Open','Read','Read')
    $file=@{Path=$path;Stream=$stream;Size=$stream.Length;Hash=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
    $stream.Position=$stream.Length
    function Do-SyntheticUpload($Client,$Record,$Id=123456,$Name='cafe-core-runtime.zip',$TestToken='DO_NOT_LOG_SYNTHETIC_TOKEN'){
        & $module {
            param($TestClient,$TestRecord,$TestId,$TestName,$TestCredential)
            Invoke-CafeCoreUploadWithClient $TestId $TestName $TestRecord $TestCredential $TestClient
        } $Client $Record $Id $Name $TestToken
    }
    function Assert-Refusal([scriptblock]$Action,[string]$Expected){
        try{& $Action;throw 'Unexpected upload pass'}catch{
            if($_.Exception.Message -cne $Expected -or $_.Exception.Message -match 'DO_NOT_LOG'){throw}
        }
    }
    foreach($status in 201,302,403,422,500){
        $stub=[CafeCoreUploadFixtureHandler]::new();$stub.Status=$status
        $client=[Net.Http.HttpClient]::new($stub)
        try{
            if($status -eq 201){Do-SyntheticUpload $client $file}
            else{Assert-Refusal {Do-SyntheticUpload $client $file} "Exact ID-bound Core upload refused (HTTP $status); inspect the draft before retrying."}
            if($stub.Calls -ne 1 -or $stub.Endpoint -cne 'https://uploads.github.com/repos/fabjoncela/Cs-script/releases/123456/assets?name=cafe-core-runtime.zip' -or
               $stub.Method -cne 'POST' -or $stub.TokenScheme -cne 'Bearer' -or $stub.Token -cne 'DO_NOT_LOG_SYNTHETIC_TOKEN' -or
               $stub.ContentType -cne 'application/octet-stream' -or $stub.UserAgent -cne 'CafeCoreExactAssetUpload/1.0' -or $stub.ContentLength -ne $bytes.Length -or
               [Convert]::ToBase64String($stub.Bytes) -cne [Convert]::ToBase64String($bytes)){throw 'Exact ID-bound request or bytes changed.'}
            if($stream.Position -ne $stream.Length -or -not $stream.CanRead){throw 'Originally verified handle was not retained.'}
        }finally{$client.Dispose()}
    }
    # Valid opaque bearer shapes must not be rejected by an undocumented token prefix/charset assumption.
    foreach($credential in 'v1.example.token','opaque~plus+slash/pad==','x',('a'*2048)){
        $stub=[CafeCoreUploadFixtureHandler]::new();$client=[Net.Http.HttpClient]::new($stub)
        try{
            Do-SyntheticUpload $client $file 123456 'cafe-core-runtime.zip' $credential
            if($stub.Calls -ne 1 -or $stub.TokenScheme -cne 'Bearer' -or $stub.Token -cne $credential){throw 'Valid opaque bearer was not transmitted exactly.'}
        }finally{$client.Dispose()}
    }
    foreach($credential in '', ' ', 'a=b', 'a,b', "a`tb", "a`r`nb", ('a'*2049), [string][char]0x00E9){
        $stub=[CafeCoreUploadFixtureHandler]::new();$client=[Net.Http.HttpClient]::new($stub)
        try{
            Assert-Refusal {Do-SyntheticUpload $client $file 123456 'cafe-core-runtime.zip' $credential} 'Invalid exact Core upload credential.'
            if($stub.Calls -ne 0){throw 'Invalid opaque bearer reached transport.'}
        }finally{$client.Dispose()}
    }
    $stub=[CafeCoreUploadFixtureHandler]::new();$stub.ThrowTransport=$true
    $client=[Net.Http.HttpClient]::new($stub)
    try{
        Assert-Refusal {Do-SyntheticUpload $client $file} 'Exact ID-bound Core upload failed (http-transport); inspect the draft before retrying.'
        if($stub.Calls -ne 1){throw 'Unexpected transport retry.'}
    }finally{$client.Dispose()}
    $stub=[CafeCoreUploadFixtureHandler]::new();$client=[Net.Http.HttpClient]::new($stub)
    try{
        $bad=$file.Clone();$bad.Hash='0'*64
        Assert-Refusal {Do-SyntheticUpload $client $bad} 'Core upload byte digest changed.'
        $bad=$file.Clone();$bad.Size=$file.Size+1
        Assert-Refusal {Do-SyntheticUpload $client $bad} 'Core upload byte size changed.'
        Assert-Refusal {Do-SyntheticUpload $client $file 0} 'Invalid exact Core upload destination.'
        Assert-Refusal {Do-SyntheticUpload $client $file 123456 '../other'} 'Invalid exact Core upload destination.'
        if($stub.Calls -ne 0){throw 'Invalid input reached transport.'}
    }finally{$client.Dispose()}
}finally{
    if($null -ne $stream){$stream.Dispose()}
    Remove-Item -LiteralPath $path -ErrorAction Stop
}
'PASS: exact ID-bound binary POST, 201 only, redirects and HTTP failures refused, no retry, bounded diagnostics, byte mismatch preflight, held stream.'
