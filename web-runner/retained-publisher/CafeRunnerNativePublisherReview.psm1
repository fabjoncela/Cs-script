#Requires -Version 5.1
# Native review-only transport primitives. No exported writer, environment,
# workflow, credentials discovery, live call, or production admission exists.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Net.Http
Add-Type -AssemblyName System.Web.Extensions
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

// Structural guard for the bounded provider reply before PowerShell JSON
// conversion. Refuses duplicate/case-colliding decoded keys at every depth.
public static class CafeRunnerNativeJsonClosureReview {
    private sealed class Reader {
        private readonly string s;
        private int p;
        private static readonly UTF8Encoding Utf8 = new UTF8Encoding(false,true);
        private static readonly Regex NumberPattern = new Regex(@"\G-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?",RegexOptions.CultureInvariant);
        internal Reader(string value){s=value;}
        private void Need(bool ok){if(!ok)throw new FormatException();}
        private void White(){while(p<s.Length&&(s[p]==' '||s[p]=='\t'||s[p]=='\r'||s[p]=='\n'))p++;}
        private bool Take(char c){White();if(p<s.Length&&s[p]==c){p++;return true;}return false;}
        private string Text(){
            Need(Take('"'));var b=new StringBuilder();
            while(p<s.Length){
                char c=s[p++];
                if(c=='"'){string result=b.ToString();Utf8.GetByteCount(result);return result;}
                Need(c>=32);
                if(c!='\\'){b.Append(c);continue;}
                Need(p<s.Length);char q=s[p++];
                switch(q){
                    case '"':case '\\':case '/':b.Append(q);break;
                    case 'b':b.Append('\b');break;case 'f':b.Append('\f');break;
                    case 'n':b.Append('\n');break;case 'r':b.Append('\r');break;case 't':b.Append('\t');break;
                    case 'u':
                        Need(p+4<=s.Length);
                        int v;Need(Int32.TryParse(s.Substring(p,4),NumberStyles.AllowHexSpecifier,CultureInfo.InvariantCulture,out v));
                        p+=4;b.Append((char)v);break;
                    default:throw new FormatException();
                }
            }
            throw new FormatException();
        }
        private void Value(int depth){
            Need(depth<=20);White();Need(p<s.Length);
            char c=s[p];
            if(c=='{'){
                p++;var keys=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                if(Take('}'))return;
                do{Need(keys.Add(Text()));Need(Take(':'));Value(depth+1);}while(Take(','));
                Need(Take('}'));return;
            }
            if(c=='['){p++;if(Take(']'))return;do{Value(depth+1);}while(Take(','));Need(Take(']'));return;}
            if(c=='"'){Text();return;}
            foreach(string literal in new string[]{"true","false","null"}){
                if(p+literal.Length<=s.Length&&String.CompareOrdinal(s,p,literal,0,literal.Length)==0){p+=literal.Length;return;}
            }
            Match m=NumberPattern.Match(s,p);Need(m.Success&&m.Index==p);p+=m.Length;
        }
        internal bool Run(){Value(0);White();return p==s.Length;}
    }
    public static bool Valid(string text){
        if(String.IsNullOrEmpty(text)||text.Length>65536)return false;
        try{return new Reader(text).Run();}catch{return false;}
    }
}
'@ -ErrorAction Stop


$script:RunnerTag='cafelauncher-web-runner-v0.7.18'
$script:RunnerNames=@('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')
$script:RunnerLimits=@{
    'CafeLauncherWebRunner.exe'=@(10000,4MB)
    'CafeLauncherWebRunner.exe.sha256'=@(1,1KB)
    'CafeLauncherWebRunner.release.json'=@(1,1KB)
}

function Test-CafeRunnerExactId($Value){
    return (($Value -is [int] -or $Value -is [long]) -and $Value -gt 0)
}
function Test-CafeRunnerExactString($Value,[string]$Expected){
    return ($Value -is [string] -and $Value -ceq $Expected)
}
function Test-CafeRunnerExactSha([string]$Value){
    return ($Value -cmatch '\A[a-f0-9]{64}\z')
}
function New-CafeRunnerReviewHandler{
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false
    $handler.UseCookies=$false
    $handler.UseDefaultCredentials=$false
    return $handler
}
function New-CafeRunnerReviewClient{
    $handler=New-CafeRunnerReviewHandler
    try{
        $client=[Net.Http.HttpClient]::new($handler,$true)
        $client.Timeout=[TimeSpan]::FromSeconds(60)
        $client.MaxResponseContentBufferSize=65536
        return $client
    }catch{$handler.Dispose();throw}
}
function Get-CafeRunnerReviewErrorKind([Exception]$Exception){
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
function Get-CafeRunnerHeldUploadBytes([string]$Name,[hashtable]$File){
    if($Name -cnotin $script:RunnerNames -or $null -eq $File -or
       @($File.Keys).Count -ne 3 -or @($File.Keys|Where-Object {$_ -cnotin @('Stream','Size','Hash')}).Count -or
       $File.Stream -isnot [IO.FileStream] -or -not $File.Stream.CanRead -or
       $File.Hash -isnot [string] -or -not (Test-CafeRunnerExactSha $File.Hash) -or
       ($File.Size -isnot [int] -and $File.Size -isnot [long]) -or
       $File.Size -lt $script:RunnerLimits[$Name][0] -or $File.Size -gt $script:RunnerLimits[$Name][1]){
        throw 'Invalid exact Runner held upload input.'
    }
    $stream=$File.Stream
    $before=$stream.Position
    try{
        if($stream.Length -ne $File.Size){throw 'Runner held upload byte size changed.'}
        $stream.Position=0
        $bytes=[byte[]]::new([int]$File.Size)
        $offset=0
        while($offset -lt $bytes.Length){
            $read=$stream.Read($bytes,$offset,$bytes.Length-$offset)
            if($read -lt 1){throw 'Runner held upload byte size changed.'}
            $offset+=$read
        }
        if($stream.ReadByte() -ne -1){throw 'Runner held upload byte size changed.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($hash -cne $File.Hash){throw 'Runner held upload byte digest changed.'}
        return ,$bytes
    }finally{$stream.Position=$before}
}
function Assert-CafeRunnerReviewBearer([string]$Token){
    # Same audited RFC 6750 opaque-bearer shape, no prefix assumption.
    if([string]::IsNullOrEmpty($Token) -or $Token.Length -gt 2048 -or
       $Token -cnotmatch '\A[A-Za-z0-9._~+/-]+=*\z'){throw 'Invalid exact Runner review credential.'}
}
function New-CafeRunnerReviewMutationRequest([string]$Operation,$Id,[string]$Source,[string]$Name,[hashtable]$File,[string]$Token){
    Assert-CafeRunnerReviewBearer $Token
    $repo='https://api.github.com/repos/fabjoncela/Cs-script'
    $method=[Net.Http.HttpMethod]::Post;$body=$null;$expected=201
    switch -CaseSensitive ($Operation){
        'CreateTag' {
            if($null -ne $Id -or $Source -cnotmatch '\A[a-f0-9]{40}\z' -or $Name -or $null -ne $File){throw 'Invalid exact Runner review mutation coordinate.'}
            $uri=[Uri]("$repo/git/refs")
            $body=[ordered]@{ref="refs/tags/$script:RunnerTag";sha=$Source}
        }
        'CreateDraft' {
            if($null -ne $Id -or $Source -cnotmatch '\A[a-f0-9]{40}\z' -or $Name -or $null -ne $File){throw 'Invalid exact Runner review mutation coordinate.'}
            $uri=[Uri]("$repo/releases")
            $body=[ordered]@{tag_name=$script:RunnerTag;target_commitish=$Source;name='CafeLauncher Web Runner v0.7.18';body='Exact independently reviewed retained Web Runner release.';draft=$true;prerelease=$false;make_latest='false'}
        }
        'Upload' {
            if(-not (Test-CafeRunnerExactId $Id) -or $Source -or $Name -cnotin $script:RunnerNames -or $null -eq $File){throw 'Invalid exact Runner review mutation coordinate.'}
            $uri=[Uri]("https://uploads.github.com/repos/fabjoncela/Cs-script/releases/$Id/assets?name=$([Uri]::EscapeDataString($Name))")
            $bytes=Get-CafeRunnerHeldUploadBytes $Name $File
        }
        'PublishNonLatest' {
            if(-not (Test-CafeRunnerExactId $Id) -or $Source -or $Name -or $null -ne $File){throw 'Invalid exact Runner review mutation coordinate.'}
            $uri=[Uri]("$repo/releases/$Id");$method=[Net.Http.HttpMethod]::new('PATCH');$expected=200
            $body=[ordered]@{draft=$false;prerelease=$false;make_latest='false'}
        }
        'MakeLatest' {
            if(-not (Test-CafeRunnerExactId $Id) -or $Source -or $Name -or $null -ne $File){throw 'Invalid exact Runner review mutation coordinate.'}
            $uri=[Uri]("$repo/releases/$Id");$method=[Net.Http.HttpMethod]::new('PATCH');$expected=200
            $body=[ordered]@{make_latest='true'}
        }
        default {throw 'Invalid exact Runner review mutation operation.'}
    }
    $request=[Net.Http.HttpRequestMessage]::new($method,$uri)
    try{
        $request.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$Token)
        $request.Headers.Accept.ParseAdd('application/vnd.github+json')
        $request.Headers.UserAgent.ParseAdd('CafeRunnerRetainedPublisherReview/1.0')
        $request.Headers.Add('X-GitHub-Api-Version','2022-11-28')
        if($Operation -ceq 'Upload'){
            $request.Content=[Net.Http.ByteArrayContent]::new($bytes)
            $request.Content.Headers.ContentType=[Net.Http.Headers.MediaTypeHeaderValue]::new('application/octet-stream')
            $request.Content.Headers.ContentLength=$bytes.Length
        }else{
            $json=$body|ConvertTo-Json -Compress -Depth 3
            $request.Content=[Net.Http.StringContent]::new($json,[Text.UTF8Encoding]::new($false),'application/json')
        }
        return @{Request=$request;ExpectedStatus=$expected}
    }catch{$request.Dispose();throw}
}
function Get-CafeRunnerReviewMutationReceipt([string]$Operation,$Id,[string]$Source,[string]$Name,[hashtable]$File,$Row){
    # Only fixed typed projections leave the native transport. Independent
    # numeric API/byte readback is mandatory after every mutation; this receipt
    # alone can never establish publication or authority.
    if($Row -isnot [pscustomobject]){throw 'Exact Runner review response refused; inspect before any new operation.'}
    try{
        switch -CaseSensitive ($Operation){
            'CreateTag' {
                if(-not (Test-CafeRunnerExactString $Row.ref "refs/tags/$script:RunnerTag") -or $Row.object -isnot [pscustomobject] -or
                   -not (Test-CafeRunnerExactString $Row.object.type 'commit') -or -not (Test-CafeRunnerExactString $Row.object.sha $Source)){throw 'ref'}
                return [pscustomobject]@{Ref=$Row.ref;Source=$Row.object.sha}
            }
            'CreateDraft' {
                if(-not (Test-CafeRunnerExactId $Row.id) -or -not (Test-CafeRunnerExactString $Row.tag_name $script:RunnerTag) -or
                   -not (Test-CafeRunnerExactString $Row.target_commitish $Source) -or $Row.draft -isnot [bool] -or -not $Row.draft -or
                   $Row.prerelease -isnot [bool] -or $Row.prerelease -or $Row.immutable -isnot [bool] -or $Row.immutable -or
                   $null -ne $Row.published_at -or $Row.assets -isnot [array] -or @($Row.assets).Count){throw 'draft'}
                return [pscustomobject]@{Id=$Row.id;Draft=$true}
            }
            'Upload' {
                if(-not (Test-CafeRunnerExactId $Row.id) -or -not (Test-CafeRunnerExactString $Row.name $Name) -or -not (Test-CafeRunnerExactString $Row.state 'uploaded') -or
                   ($Row.size -isnot [int] -and $Row.size -isnot [long]) -or $Row.size -ne $File.Size -or
                   -not (Test-CafeRunnerExactString $Row.digest ('sha256:'+$File.Hash))){throw 'asset'}
                return [pscustomobject]@{Id=$Row.id;Name=$Name;Size=$Row.size;Sha256=$File.Hash}
            }
            {$_ -cin @('PublishNonLatest','MakeLatest')} {
                if(-not (Test-CafeRunnerExactId $Row.id) -or $Row.id -ne $Id -or -not (Test-CafeRunnerExactString $Row.tag_name $script:RunnerTag) -or
                   $Row.draft -isnot [bool] -or $Row.draft -or $Row.prerelease -isnot [bool] -or $Row.prerelease -or
                   $Row.immutable -isnot [bool] -or -not $Row.immutable -or $Row.published_at -isnot [string] -or $Row.published_at -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z' ){throw 'publication'}
                return [pscustomobject]@{Id=$Row.id;Immutable=$true}
            }
            default {throw 'operation'}
        }
    }catch{throw 'Exact Runner review response refused; inspect before any new operation.'}
}
function Invoke-CafeRunnerReviewMutationWithClient([string]$Operation,$Id,[string]$Source,[string]$Name,[hashtable]$File,[string]$Token,[Net.Http.HttpClient]$Client){
    # Private dependency injection for the native disposable handler only.
    # A future admitted caller may use New-CafeRunnerReviewClient, never a
    # caller-controlled host/URI, credential source, redirect, or retry.
    if($Client.Timeout.TotalSeconds -gt 60 -or $Client.Timeout.TotalSeconds -le 0 -or $Client.MaxResponseContentBufferSize -gt 65536){throw 'Unbounded Runner review client refused.'}
    $spec=New-CafeRunnerReviewMutationRequest $Operation $Id $Source $Name $File $Token
    $response=$null
    try{
        try{
            # ResponseContentRead + bounded client buffer/timeout covers the
            # response body, not only headers. Exactly one SendAsync call.
            $response=$Client.SendAsync($spec.Request,[Net.Http.HttpCompletionOption]::ResponseContentRead).GetAwaiter().GetResult()
        }catch{
            $kind=Get-CafeRunnerReviewErrorKind $_.Exception
            throw "Exact Runner review mutation failed ($kind); inspect before any new operation."
        }
        $status=[int]$response.StatusCode
        if($status -ne $spec.ExpectedStatus){
            if($status -lt 100 -or $status -gt 599){throw 'Exact Runner review mutation unexpected status; inspect before any new operation.'}
            throw "Exact Runner review mutation refused (HTTP $status); inspect before any new operation."
        }
        try{
            $bytes=$response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
            if($bytes.Length -lt 2 -or $bytes.Length -gt 65536){throw 'size'}
            $row=Get-CafeRunnerReviewJsonObject $bytes 65536
        }catch{throw 'Exact Runner review response refused; inspect before any new operation.'}
        Get-CafeRunnerReviewMutationReceipt $Operation $Id $Source $Name $File $row
    }finally{
        if($null -ne $response){$response.Dispose()}
        $spec.Request.Dispose()
    }
}

function Test-CafeRunnerReviewShape($Object,[string[]]$Names){
    if($Object -isnot [pscustomobject]){return $false}
    $actual=@($Object.PSObject.Properties.Name)
    return ($actual.Count -eq $Names.Count -and @($actual|Where-Object {$_ -cnotin $Names}).Count -eq 0)
}
function Convert-CafeRunnerReviewJsonValue($Value){
    # JavaScriptSerializer preserves ordinary ISO timestamp strings where
    # PowerShell versions may automatically coerce ConvertFrom-Json dates.
    if($null -eq $Value){return $null}
    if($Value -is [System.Collections.IDictionary]){
        $map=[ordered]@{}
        foreach($key in $Value.Keys){$map[[string]$key]=Convert-CafeRunnerReviewJsonValue $Value[$key]}
        return [pscustomobject]$map
    }
    if($Value -is [System.Collections.IList]){
        $list=New-Object 'System.Collections.Generic.List[object]'
        foreach($entry in $Value){$list.Add((Convert-CafeRunnerReviewJsonValue $entry))}
        return ,$list.ToArray()
    }
    return $Value
}
function Get-CafeRunnerReviewJsonObject([byte[]]$Bytes,[int]$Maximum){
    if($null -eq $Bytes -or $Bytes.Length -lt 2 -or $Bytes.Length -gt $Maximum){throw 'Runner review JSON refused.'}
    try{
        $raw=[Text.UTF8Encoding]::new($false,$true).GetString($Bytes)
        if(-not $raw.TrimStart().StartsWith('{',[StringComparison]::Ordinal) -or -not [CafeRunnerNativeJsonClosureReview]::Valid($raw)){throw 'shape'}
        $serializer=[System.Web.Script.Serialization.JavaScriptSerializer]::new()
        $serializer.MaxJsonLength=$Maximum;$serializer.RecursionLimit=20
        $row=Convert-CafeRunnerReviewJsonValue ($serializer.DeserializeObject($raw))
        if($row -isnot [pscustomobject]){throw 'object'}
        return $row
    }catch{throw 'Runner review JSON refused.'}
}
function Get-CafeRunnerReviewSha256([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Read-CafeRunnerHeldReviewFile([IO.FileStream]$Stream,[long]$Minimum,[long]$Maximum){
    if($null -eq $Stream -or -not $Stream.CanRead -or $Stream.Length -lt $Minimum -or $Stream.Length -gt $Maximum){throw 'Runner retained review file size refused.'}
    $before=$Stream.Position
    try{
        $Stream.Position=0;$data=[byte[]]::new([int]$Stream.Length);$offset=0
        while($offset -lt $data.Length){
            $count=$Stream.Read($data,$offset,$data.Length-$offset)
            if($count -lt 1){throw 'Runner retained review file truncated.'}
            $offset+=$count
        }
        if($Stream.ReadByte() -ne -1){throw 'Runner retained review file length changed.'}
        return ,$data
    }finally{$Stream.Position=$before}
}
function Open-CafeRunnerRetainedReviewBundle([string]$Directory,[byte[]]$ApprovedRowBytes,[string]$ExpectedReceiptSha){
    # Private, read-only closed materialized artifact review. Raw numeric ZIP
    # digest/source/run/proof trust remain separate genuine prerequisites.
    if(-not (Test-CafeRunnerExactSha $ExpectedReceiptSha) -or $null -eq $ApprovedRowBytes -or
       (Get-CafeRunnerReviewSha256 $ApprovedRowBytes) -cne $ExpectedReceiptSha){throw 'Runner approved row bytes differ.'}
    $row=Get-CafeRunnerReviewJsonObject $ApprovedRowBytes 16384
    $names=$script:RunnerNames+@('runner-proof.jsonl')
    if(-not (Test-CafeRunnerReviewShape $row @('schema','version','source','buildRunId','artifactId','artifactSha256','artifactBytes','files')) -or
       ($row.schema -isnot [int] -and $row.schema -isnot [long]) -or $row.schema -ne 1 -or -not (Test-CafeRunnerExactString $row.version '0.7.18') -or
       $row.source -isnot [string] -or $row.source -cnotmatch '\A[a-f0-9]{40}\z' -or -not (Test-CafeRunnerExactId $row.buildRunId) -or
       -not (Test-CafeRunnerExactId $row.artifactId) -or $row.artifactSha256 -isnot [string] -or -not (Test-CafeRunnerExactSha $row.artifactSha256) -or
       -not (Test-CafeRunnerExactId $row.artifactBytes) -or $row.artifactBytes -gt 10MB -or
       -not (Test-CafeRunnerReviewShape $row.files $names)){throw 'Runner approved row coordinates refused.'}
    $dir=[IO.Path]::GetFullPath($Directory).TrimEnd('\')
    if($dir -cnotmatch '\A[A-Za-z]:\\' -or $dir -cne $Directory.TrimEnd('\')){throw 'Runner retained review directory not canonical local path.'}
    for($p=$dir;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $item=Get-Item -LiteralPath $p -Force
        if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Runner retained review ancestor redirected.'}
    }
    $inventory=@(Get-ChildItem -LiteralPath $dir -Force)
    if($inventory.Count -ne $names.Count -or @($inventory|Where-Object {$_.PSIsContainer -or ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $_.Name -cnotin $names}).Count){throw 'Runner retained review inventory refused.'}
    $files=@{};$held=New-Object 'System.Collections.Generic.List[System.IO.FileStream]'
    try{
        foreach($name in $names){
            $pin=$row.files.PSObject.Properties[$name].Value
            $limits=if($name -ceq 'runner-proof.jsonl'){@(1,4MB)}else{$script:RunnerLimits[$name]}
            if(-not (Test-CafeRunnerReviewShape $pin @('size','sha256')) -or -not (Test-CafeRunnerExactId $pin.size) -or
               $pin.size -lt $limits[0] -or $pin.size -gt $limits[1] -or $pin.sha256 -isnot [string] -or -not (Test-CafeRunnerExactSha $pin.sha256)){throw 'Runner retained review file pin refused.'}
            $path=Join-Path $dir $name
            $stream=[IO.FileStream]::new($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
            $held.Add($stream)
            $bytes=Read-CafeRunnerHeldReviewFile $stream $limits[0] $limits[1]
            if($bytes.Length -ne $pin.size -or (Get-CafeRunnerReviewSha256 $bytes) -cne $pin.sha256){throw 'Runner retained review bytes differ.'}
            $files[$name]=@{Stream=$stream;Size=$stream.Length;Hash=$pin.sha256}
        }
        $exe=$files['CafeLauncherWebRunner.exe']
        if([Diagnostics.FileVersionInfo]::GetVersionInfo($exe.Stream.Name).FileVersion -cne '0.7.18.0'){throw 'Runner retained binary version differs.'}
        $manifestBytes=Read-CafeRunnerHeldReviewFile $files['CafeLauncherWebRunner.release.json'].Stream 1 1KB
        $manifest=Get-CafeRunnerReviewJsonObject $manifestBytes 1024
        if(-not (Test-CafeRunnerReviewShape $manifest @('version','sha256','size')) -or -not (Test-CafeRunnerExactString $manifest.version '0.7.18') -or
           -not (Test-CafeRunnerExactString $manifest.sha256 $exe.Hash) -or -not (Test-CafeRunnerExactId $manifest.size) -or $manifest.size -ne $exe.Size){throw 'Runner retained manifest differs.'}
        $line=[Text.UTF8Encoding]::new($false,$true).GetString((Read-CafeRunnerHeldReviewFile $files['CafeLauncherWebRunner.exe.sha256'].Stream 1 1KB))
        if($line -cne ($exe.Hash+'  CafeLauncherWebRunner.exe')){throw 'Runner retained SHA-list differs.'}
        return [pscustomobject]@{ReviewOnly=$true;Authority='None';Source=$row.source;BuildRunId=$row.buildRunId;ArtifactId=$row.artifactId;ArtifactSha256=$row.artifactSha256;ArtifactBytes=$row.artifactBytes;ReceiptSha256=$ExpectedReceiptSha;Files=$files}
    }catch{foreach($stream in $held){$stream.Dispose()};throw}
}
function Get-CafeRunnerRetainedProofArgumentReview($Bundle,[string]$Name,[string]$IndependentlyApprovedRootPath){
    # Returns exact argv only; never runs gh or accepts proof success. The real
    # independently approved verifier/root must be selected and held separately.
    if($Bundle.ReviewOnly -isnot [bool] -or -not $Bundle.ReviewOnly -or $Bundle.Authority -cne 'None' -or
       $Bundle.Source -isnot [string] -or $Bundle.Source -cnotmatch '\A[a-f0-9]{40}\z' -or $Name -cnotin $script:RunnerNames -or
       $IndependentlyApprovedRootPath -cnotmatch '\A[A-Za-z]:\\' -or
       [IO.Path]::GetFullPath($IndependentlyApprovedRootPath) -cne $IndependentlyApprovedRootPath){throw 'Runner retained proof coordinates refused.'}
    $file=$Bundle.Files[$Name];$proof=$Bundle.Files['runner-proof.jsonl']
    $null=Get-CafeRunnerHeldUploadBytes $Name $file
    $proofBytes=Read-CafeRunnerHeldReviewFile $proof.Stream 1 4MB
    if((Get-CafeRunnerReviewSha256 $proofBytes) -cne $proof.Hash){throw 'Runner retained proof bytes differ.'}
    return @('attestation','verify',$file.Stream.Name,'--bundle',$proof.Stream.Name,
        '--repo','fabjoncela/Cs-script','--signer-workflow','fabjoncela/Cs-script/.github/workflows/web-runner-build-only-review.yml',
        '--signer-digest',$Bundle.Source,'--source-ref','refs/heads/main','--source-digest',$Bundle.Source,
        '--cert-oidc-issuer','https://token.actions.githubusercontent.com','--predicate-type','https://slsa.dev/provenance/v1',
        '--deny-self-hosted-runners','--hostname','github.com','--custom-trusted-root',$IndependentlyApprovedRootPath)
}
function Get-CafeRunnerProviderGateReview($Evidence){
    # Shape-only observation, not production admission. Actual authenticated
    # GET exposes can_admins_bypass; missing/unknown is never false.
    $result=[ordered]@{ReviewOnly=$true;Authority='None';Status='DefaultOff';SupportedFieldsObserved=$false}
    try{if($null -eq $Evidence -or $Evidence.Enabled -isnot [bool] -or -not $Evidence.Enabled){return [pscustomobject]$result}}catch{return [pscustomobject]$result}
    $result.Status='ProviderEvidenceRefused'
    try{
        $run=$Evidence.Run;$envRow=$Evidence.Environment;$branches=$Evidence.Branches
        if($Evidence.ExpectedReceiptSha -isnot [string] -or -not (Test-CafeRunnerExactSha $Evidence.ExpectedReceiptSha) -or
           -not (Test-CafeRunnerExactString $Evidence.ApprovedReceiptSha $Evidence.ExpectedReceiptSha) -or
           $Evidence.PublisherSource -isnot [string] -or $Evidence.PublisherSource -cnotmatch '\A[a-f0-9]{40}\z' -or
           -not (Test-CafeRunnerExactId $run.id) -or -not (Test-CafeRunnerExactId $run.run_attempt) -or $run.run_attempt -ne 1 -or
           -not (Test-CafeRunnerExactString $run.repository.full_name 'fabjoncela/Cs-script') -or -not (Test-CafeRunnerExactString $run.head_repository.full_name 'fabjoncela/Cs-script') -or
           -not (Test-CafeRunnerExactString $run.head_sha $Evidence.PublisherSource) -or -not (Test-CafeRunnerExactString $run.head_branch 'main') -or
           -not (Test-CafeRunnerExactString $run.event 'workflow_dispatch') -or -not (Test-CafeRunnerExactString $run.status 'in_progress') -or
           -not (Test-CafeRunnerExactString $run.actor.login 'github-actions[bot]') -or -not (Test-CafeRunnerExactString $run.triggering_actor.login 'github-actions[bot]') -or
           -not (Test-CafeRunnerExactId $run.actor.id) -or -not (Test-CafeRunnerExactId $run.triggering_actor.id) -or $run.actor.id -ne 41898282 -or $run.triggering_actor.id -ne 41898282 -or
           -not (Test-CafeRunnerExactString $run.path '.github/workflows/web-runner-retained-publish.yml') -or
           -not (Test-CafeRunnerExactId $envRow.id) -or -not (Test-CafeRunnerExactString $envRow.name 'cafe-web-runner-production') -or
           $envRow.deployment_branch_policy.protected_branches -isnot [bool] -or $envRow.deployment_branch_policy.protected_branches -or
           $envRow.deployment_branch_policy.custom_branch_policies -isnot [bool] -or -not $envRow.deployment_branch_policy.custom_branch_policies -or
           $envRow.protection_rules -isnot [array] -or @($envRow.protection_rules).Count -ne 2 -or
           ($branches.total_count -isnot [int] -and $branches.total_count -isnot [long]) -or $branches.total_count -ne 1 -or
           $branches.branch_policies -isnot [array] -or @($branches.branch_policies).Count -ne 1 -or
           -not (Test-CafeRunnerExactString $branches.branch_policies[0].name 'main') -or -not (Test-CafeRunnerExactString $branches.branch_policies[0].type 'branch') -or
           -not (Test-CafeRunnerExactId $branches.branch_policies[0].id) -or
           $Evidence.ImmutablePolicy.enabled -isnot [bool] -or -not $Evidence.ImmutablePolicy.enabled -or
           ($Evidence.PolicyAgeSeconds -isnot [int] -and $Evidence.PolicyAgeSeconds -isnot [long]) -or $Evidence.PolicyAgeSeconds -lt 0 -or $Evidence.PolicyAgeSeconds -gt 60){return [pscustomobject]$result}
        $review=@($envRow.protection_rules|Where-Object {Test-CafeRunnerExactString $_.type 'required_reviewers'})
        $branchRule=@($envRow.protection_rules|Where-Object {Test-CafeRunnerExactString $_.type 'branch_policy'})
        if($review.Count -ne 1 -or $branchRule.Count -ne 1 -or $review[0].prevent_self_review -isnot [bool] -or -not $review[0].prevent_self_review -or
           $review[0].reviewers -isnot [array] -or @($review[0].reviewers).Count -ne 1 -or
           -not (Test-CafeRunnerExactString $review[0].reviewers[0].type 'User')){return [pscustomobject]$result}
        $reviewer=$review[0].reviewers[0].reviewer
        if(-not (Test-CafeRunnerExactId $reviewer.id) -or $reviewer.id -ne 99296979 -or -not (Test-CafeRunnerExactString $reviewer.login 'fabjoncela') -or $reviewer.id -eq $run.actor.id -or
           $Evidence.Approvals -isnot [array] -or @($Evidence.Approvals).Count -ne 1){return [pscustomobject]$result}
        $approval=$Evidence.Approvals[0]
        if(-not (Test-CafeRunnerExactString $approval.state 'approved') -or -not (Test-CafeRunnerExactId $approval.user.id) -or $approval.user.id -ne $reviewer.id -or
           -not (Test-CafeRunnerExactString $approval.user.login $reviewer.login) -or $approval.environments -isnot [array] -or @($approval.environments).Count -ne 1 -or
           -not (Test-CafeRunnerExactId $approval.environments[0].id) -or $approval.environments[0].id -ne $envRow.id -or
           -not (Test-CafeRunnerExactString $approval.environments[0].name 'cafe-web-runner-production')){return [pscustomobject]$result}
        if($envRow.can_admins_bypass -isnot [bool] -or $envRow.can_admins_bypass){return [pscustomobject]$result}
        $result.SupportedFieldsObserved=$true
        $result.Status='ProviderProtectionShapeObserved'
        return [pscustomobject]$result
    }catch{return [pscustomobject]$result}
}


# Fixed read-only adapter. Caller supplies the dedicated independently
# authorized read-only bearer; no secret discovery and never a release token.
# These GETs cannot themselves authorize publication. Future orchestration
# must bind the actual protected job and fixed source/receipt before writes.
$script:Runner018ReceiptSha='e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd'
$script:Runner018RunTitle='Runner 0.7.18 retained receipt '+$script:Runner018ReceiptSha
function Get-CafeRunnerProviderReadWithClient([string]$Kind,$RunId,[string]$Token,[Net.Http.HttpClient]$Client){
    Assert-CafeRunnerReviewBearer $Token
    if(-not (Test-CafeRunnerExactId $RunId) -or $Client.Timeout.TotalSeconds -le 0 -or
       $Client.Timeout.TotalSeconds -gt 60 -or $Client.MaxResponseContentBufferSize -gt 65536){throw 'Runner provider read refused.'}
    $repo='https://api.github.com/repos/fabjoncela/Cs-script'
    $path=switch -CaseSensitive($Kind){
        'Run' {"actions/runs/$RunId"}
        'Approvals' {"actions/runs/$RunId/approvals"}
        'Environment' {'environments/cafe-web-runner-production'}
        'Branches' {'environments/cafe-web-runner-production/deployment-branch-policies?per_page=100&page=1'}
        'Immutable' {'immutable-releases'}
        'Main' {'branches/main'}
        default {throw 'Runner provider read refused.'}
    }
    $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,[Uri]("$repo/$path"))
    $response=$null
    try{
        $request.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$Token)
        $request.Headers.UserAgent.ParseAdd('CafeLauncher-Retained-Runner-Provider-Review')
        $request.Headers.Accept.ParseAdd('application/vnd.github+json')
        $request.Headers.Add('X-GitHub-Api-Version','2022-11-28')
        $response=$Client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseContentRead).GetAwaiter().GetResult()
        if([int]$response.StatusCode -ne 200){throw 'provider-status'}
        $bytes=$response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        if($Kind -cne 'Approvals'){return Get-CafeRunnerReviewJsonObject $bytes 65536}
        if($bytes.Length -lt 2 -or $bytes.Length -gt 65536){throw 'provider-size'}
        $raw=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        if(-not $raw.TrimStart().StartsWith('[',[StringComparison]::Ordinal) -or -not [CafeRunnerNativeJsonClosureReview]::Valid($raw)){throw 'provider-shape'}
        $serializer=[System.Web.Script.Serialization.JavaScriptSerializer]::new()
        $serializer.MaxJsonLength=65536;$serializer.RecursionLimit=20
        $rows=Convert-CafeRunnerReviewJsonValue ($serializer.DeserializeObject($raw))
        if($rows -isnot [array]){throw 'provider-array'}
        return ,$rows
    }catch{throw 'Runner exact authenticated provider GET refused.'}
    finally{if($null -ne $response){$response.Dispose()};$request.Dispose()}
}

function Get-CafeRunnerProviderObservationWithClient($Enabled,$RunId,[string]$PublisherSource,[string]$Token,[Net.Http.HttpClient]$Client){
    $refused=[pscustomobject]@{ReviewOnly=$true;Authority='None';Status='ProviderEvidenceRefused';SupportedFieldsObserved=$false}
    if($Enabled -isnot [bool] -or -not $Enabled){return [pscustomobject]@{ReviewOnly=$true;Authority='None';Status='DefaultOff';SupportedFieldsObserved=$false}}
    try{
        if(-not (Test-CafeRunnerExactId $RunId) -or $PublisherSource -cnotmatch '\A[a-f0-9]{40}\z'){return $refused}
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $run=Get-CafeRunnerProviderReadWithClient 'Run' $RunId $Token $Client
        if(-not (Test-CafeRunnerExactId $run.id) -or $run.id -ne $RunId -or
           -not (Test-CafeRunnerExactString $run.display_title $script:Runner018RunTitle)){return $refused}
        $environment=Get-CafeRunnerProviderReadWithClient 'Environment' $RunId $Token $Client
        $branches=Get-CafeRunnerProviderReadWithClient 'Branches' $RunId $Token $Client
        $policy=Get-CafeRunnerProviderReadWithClient 'Immutable' $RunId $Token $Client
        $approvals=Get-CafeRunnerProviderReadWithClient 'Approvals' $RunId $Token $Client
        $main=Get-CafeRunnerProviderReadWithClient 'Main' $RunId $Token $Client
        if(-not (Test-CafeRunnerExactString $main.name 'main') -or
           -not (Test-CafeRunnerExactString $main.commit.sha $PublisherSource) -or
           $clock.Elapsed.TotalSeconds -gt 60){return $refused}
        # The exact fixed receipt appears in the actual reviewed run title,
        # and GitHub's approval-history record identifies that run's owner
        # reviewer and dedicated environment. It is not a caller boolean.
        $evidence=[pscustomobject]@{
            Enabled=$true;ExpectedReceiptSha=$script:Runner018ReceiptSha;ApprovedReceiptSha=$script:Runner018ReceiptSha
            PublisherSource=$PublisherSource;PolicyAgeSeconds=[int][Math]::Ceiling($clock.Elapsed.TotalSeconds)
            Run=$run;Environment=$environment;Branches=$branches;ImmutablePolicy=$policy;Approvals=$approvals
        }
        $shape=Get-CafeRunnerProviderGateReview $evidence
        if($shape.Status -cne 'ProviderProtectionShapeObserved' -or -not $shape.SupportedFieldsObserved){return $refused}
        return [pscustomobject]@{ReviewOnly=$true;Authority='None';Status='FreshProviderProtectionObserved';SupportedFieldsObserved=$true}
    }catch{return $refused}
}

function Get-CafeRunnerProviderObservation($Enabled,$RunId,[string]$PublisherSource,[string]$Token){
    $client=New-CafeRunnerReviewClient
    try{return Get-CafeRunnerProviderObservationWithClient $Enabled $RunId $PublisherSource $Token $client}
    finally{$client.Dispose()}
}

# There is deliberately no exported production transport or mutation entry.
# Module privacy is not a security boundary; only an independently admitted
# protected workflow may ever obtain a real write credential and call these.
Export-ModuleMember -Function @()
