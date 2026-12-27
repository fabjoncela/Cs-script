#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Net.Http

function New-CafeCoreUploadHandler {
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false
    $handler.UseCookies=$false
    $handler.UseDefaultCredentials=$false
    return $handler
}

function Get-CafeCoreUploadErrorKind([Exception]$Exception){
    # Never print received body, headers, URI, credential or raw exception text.
    for($i=0;$i -lt 8 -and $null -ne $Exception;$i++){
        switch($Exception.GetType().FullName){
            'System.Threading.Tasks.TaskCanceledException' {return 'timeout-or-cancelled'}
            'System.OperationCanceledException' {return 'timeout-or-cancelled'}
            'System.Net.Http.HttpRequestException' {return 'http-transport'}
            'System.Net.WebException' {return 'web-transport'}
            'System.IO.IOException' {return 'io-transport'}
        }
        $Exception=$Exception.InnerException
    }
    return 'transport'
}

function Invoke-CafeCoreUploadWithClient([long]$Id,[string]$Name,[hashtable]$File,[string]$Token,[Net.Http.HttpClient]$Client){
    $limits=@{'cafe-core-runtime.manifest.json'=8KB;'cafe-core-runtime.zip'=16MB;'runtime-proof.jsonl'=4MB;
              'cafe-core-setup.zip'=2MB;'core-setup-proof.jsonl'=4MB}
    if($Id -lt 1 -or $Name -cnotin @($limits.Keys)){
        throw 'Invalid exact Core upload destination.'
    }
    # RFC 6750 b64token: credentials remain opaque, bounded, ASCII-only, with
    # optional trailing padding. Never inspect or echo the actual credential.
    if([string]::IsNullOrEmpty($Token) -or $Token.Length -gt 2048 -or
       $Token -cnotmatch '\A[A-Za-z0-9._~+/-]+=*\z'){
        throw 'Invalid exact Core upload credential.'
    }
    if($File.Stream -isnot [IO.FileStream] -or $File.Hash -cnotmatch '\A[a-f0-9]{64}\z' -or
       ($File.Size -isnot [int] -and $File.Size -isnot [long]) -or $File.Size -lt 1 -or $File.Size -gt $limits[$Name]){
        throw 'Invalid verified Core upload input.'
    }
    # Upload exactly the originally verified, still-held file. Take a bounded
    # in-memory snapshot and compare size/hash before any HTTP request.
    $stream=$File.Stream
    $before=$stream.Position
    try{
        if($stream.Length -ne $File.Size){throw 'Core upload byte size changed.'}
        $stream.Position=0
        $bytes=[byte[]]::new([int]$File.Size)
        $offset=0
        while($offset -lt $bytes.Length){
            $read=$stream.Read($bytes,$offset,$bytes.Length-$offset)
            if($read -lt 1){throw 'Core upload byte size changed.'}
            $offset+=$read
        }
        if($stream.ReadByte() -ne -1){throw 'Core upload byte size changed.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($hash -cne $File.Hash){throw 'Core upload byte digest changed.'}
    }finally{$stream.Position=$before}

    $uri=[Uri]("https://uploads.github.com/repos/fabjoncela/Cs-script/releases/$Id/assets?name=$([Uri]::EscapeDataString($Name))")
    $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Post,$uri)
    $response=$null
    try{
        $request.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$Token)
        $request.Headers.Accept.ParseAdd('application/vnd.github+json')
        $request.Headers.UserAgent.ParseAdd('CafeCoreExactAssetUpload/1.0')
        $request.Headers.Add('X-GitHub-Api-Version','2022-11-28')
        $request.Content=[Net.Http.ByteArrayContent]::new($bytes)
        $request.Content.Headers.ContentType=[Net.Http.Headers.MediaTypeHeaderValue]::new('application/octet-stream')
        $request.Content.Headers.ContentLength=$bytes.Length
        try{
            $response=$Client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        }catch{
            $kind=Get-CafeCoreUploadErrorKind $_.Exception
            throw "Exact ID-bound Core upload failed ($kind); inspect the draft before retrying."
        }
        $status=[int]$response.StatusCode
        if($status -ne 201){
            if($status -lt 100 -or $status -gt 599){throw 'Exact ID-bound Core upload returned an unexpected status; inspect the draft before retrying.'}
            throw "Exact ID-bound Core upload refused (HTTP $status); inspect the draft before retrying."
        }
        # Caller still requires exact ID-bound draft asset inventory and digest
        # before the next upload, and again before final immutable publication.
    }finally{
        if($null -ne $response){$response.Dispose()}
        $request.Dispose()
    }
}

function Invoke-CafeCoreExactAssetUpload([long]$Id,[string]$Name,[hashtable]$File,[string]$Token){
    # Only this production entry is exported. No handler/host/URI is accepted
    # from callers, workflow inputs, or a received API response.
    $handler=New-CafeCoreUploadHandler
    $client=$null
    try{
        $client=[Net.Http.HttpClient]::new($handler)
        $client.Timeout=[TimeSpan]::FromSeconds(60)
        Invoke-CafeCoreUploadWithClient $Id $Name $File $Token $client
    }finally{
        if($null -ne $client){$client.Dispose()}else{$handler.Dispose()}
    }
}

Export-ModuleMember -Function Invoke-CafeCoreExactAssetUpload
