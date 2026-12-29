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
        'ContinuationJobs' {if($RunId -ne 52413818344L){throw 'Runner continuation history path refused.'};"actions/runs/$RunId/jobs?filter=all&per_page=100"}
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
        if(-not (Test-CafeRunnerExactId $environment.id) -or $environment.id -ne 32446897166L -or
           @($environment.protection_rules).Count -ne 2 -or
           @($environment.protection_rules|Where-Object {(Test-CafeRunnerExactId $_.id) -and $_.id -eq 78576107L -and $_.type -ceq 'required_reviewers'}).Count -ne 1 -or
           @($environment.protection_rules|Where-Object {(Test-CafeRunnerExactId $_.id) -and $_.id -eq 78576119L -and $_.type -ceq 'branch_policy'}).Count -ne 1 -or
           @($branches.branch_policies).Count -ne 1 -or -not (Test-CafeRunnerExactId $branches.branch_policies[0].id) -or
           $branches.branch_policies[0].id -ne 73065286L){return $refused}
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


# Fixed retained .18 transaction. No general release/tag/version surface.
$script:Runner018Source='2df77962b8e6b7b1b349ca9014953e39a7f3c773'
$script:Runner017Tag='cafelauncher-web-runner-v0.7.17'
$script:Runner017Id=498859513L
$script:Runner017Source='ab9a8f1d65330ae1410cf35f1e9fbe21d5fbcc86'
$script:Runner017Pins=[ordered]@{
    'CafeLauncherWebRunner.exe'=@{Id=948624211L;Size=73216L;Hash='ff826c1f3b2fe65e3f4e62078d46e2226115a787f5155c585c745e15ec06bc6c'}
    'CafeLauncherWebRunner.exe.sha256'=@{Id=948624204L;Size=91L;Hash='45ba4c45c0121d4e7c93d964a701cf69b32c2c304f7f5357c5b463a35d93031d'}
    'CafeLauncherWebRunner.release.json'=@{Id=948624203L;Size=109L;Hash='8eb87922306a64f4fda03514142a5376e2a3687734a687f11d4578f87111730b'}
}
$script:Runner018Pins=[ordered]@{
    'CafeLauncherWebRunner.exe'=@{Size=74240L;Hash='3d20915a60553d23e3f6256d09ed367d3f69c4d7c420c19db3ea78020db6cdd7'}
    'CafeLauncherWebRunner.exe.sha256'=@{Size=91L;Hash='245ba79e875db54d6e4ed170dd1ecb0432629c60279bf530a25f87afb18bf373'}
    'CafeLauncherWebRunner.release.json'=@{Size=109L;Hash='fe2fea59d60ed53b389ae814a6a5570b9ee213a9e62a1b97adfbdc55fc2681c6'}
    'runner-proof.jsonl'=@{Size=11610L;Hash='9d1354fd200f5232403dd4c654761d72333b3c82ff707e306425d2452b73fa0a'}
}
function Convert-CafeRunnerInventoryPage([byte[]]$Bytes,[Net.Http.HttpResponseMessage]$Response){
    if($bytes.Length -lt 2 -or $bytes.Length -gt 65536){throw 'size'}
    $raw=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    if(-not $raw.TrimStart().StartsWith('[',[StringComparison]::Ordinal) -or -not [CafeRunnerNativeJsonClosureReview]::Valid($raw)){throw 'shape'}
    $serializer=[System.Web.Script.Serialization.JavaScriptSerializer]::new()
    $serializer.MaxJsonLength=65536;$serializer.RecursionLimit=20
    $rows=Convert-CafeRunnerReviewJsonValue ($serializer.DeserializeObject($raw))
    if($rows -isnot [array] -or @($rows).Count -gt 4){throw 'inventory-page'}
    $next=0
    if($response.Headers.Contains('Link')){
        $links=@($response.Headers.GetValues('Link'))
        foreach($line in $links){$next+=([regex]::Matches($line,';\s*rel="next"')).Count}
    }
    if($next -gt 1 -or ($next -eq 1 -and @($rows).Count -ne 4)){throw 'inventory-pagination'}
    return [pscustomobject]@{Rows=$rows;HasNext=(@($rows).Count -eq 4)}
}

function Get-CafeRunnerReleaseReply([string]$Path,[string]$Token,[Net.Http.HttpClient]$Client,[switch]$Missing){
    if($Path -cnotmatch '\A(?:releases/(?:latest|[1-9][0-9]{0,18}|tags/cafelauncher-web-runner-v0\.7\.(?:17|18))|git/ref/tags/cafelauncher-web-runner-v0\.7\.(?:17|18)|releases\?per_page=4&page=[1-9][0-9]{0,2})\z'){throw 'Runner release read path refused.'}
    if($Missing -and $Path -cnotin @("releases/tags/$script:RunnerTag","git/ref/tags/$script:RunnerTag")){throw 'Runner absence path refused.'}
    Assert-CafeRunnerReviewBearer $Token
    $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,[Uri]("https://api.github.com/repos/fabjoncela/Cs-script/$Path"))
    $response=$null
    try{
        $request.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$Token)
        $request.Headers.UserAgent.ParseAdd('CafeLauncher-Retained-Runner-Publisher')
        $request.Headers.Accept.ParseAdd('application/vnd.github+json')
        $request.Headers.Add('X-GitHub-Api-Version','2022-11-28')
        $response=$Client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseContentRead).GetAwaiter().GetResult()
        if($Missing -and [int]$response.StatusCode -eq 404){return $null}
        if([int]$response.StatusCode -ne 200){throw 'status'}
        $bytes=$response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        if($Path -notlike 'releases?per_page*'){return Get-CafeRunnerReviewJsonObject $bytes 65536}
        return Convert-CafeRunnerInventoryPage $bytes $response
    }catch{throw 'Runner exact authenticated release read refused.'}
    finally{if($null -ne $response){$response.Dispose()};$request.Dispose()}
}

# Fixed read-only bounded cohort: every full page still requires the next
# sequentially numbered page. No larger/bypassed response cap, skipped page,
# release mutation, or changed per-mutation policy gate. HTTP completion can
# overlap; parsed pages are consumed in page-number order.
function Get-CafeRunnerInventoryPageBatch([int]$FirstPage,[int]$Count,[string]$Token,[Net.Http.HttpClient]$Client,[switch]$Fresh){
    Assert-CafeRunnerReviewBearer $Token
    if($FirstPage -lt 1 -or $Count -lt 1 -or $Count -gt 4 -or $FirstPage+$Count-1 -gt 100 -or
       $Client.Timeout.TotalSeconds -le 0 -or $Client.Timeout.TotalSeconds -gt 60 -or
       $Client.MaxResponseContentBufferSize -gt 65536){throw 'Runner inventory batch refused.'}
    $pending=@();$replies=@()
    try{
        for($page=$FirstPage;$page -lt $FirstPage+$Count;$page++){
            $uri=[Uri]("https://api.github.com/repos/fabjoncela/Cs-script/releases?per_page=4&page=$page")
            $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,$uri)
            $entry=[pscustomobject]@{Request=$request;Task=$null;Response=$null}
            $pending+=@($entry)
            $request.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$Token)
            $request.Headers.UserAgent.ParseAdd('CafeLauncher-Retained-Runner-Publisher')
            $request.Headers.Accept.ParseAdd('application/vnd.github+json')
            $request.Headers.Add('X-GitHub-Api-Version','2022-11-28')
            if($Fresh){$request.Headers.CacheControl=[Net.Http.Headers.CacheControlHeaderValue]::new();$request.Headers.CacheControl.NoCache=$true}
            $entry.Task=$Client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseContentRead)
        }
        foreach($entry in $pending){
            $entry.Response=$entry.Task.GetAwaiter().GetResult()
            if([int]$entry.Response.StatusCode -ne 200){throw 'status'}
            $bytes=$entry.Response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
            $replies+=@(Convert-CafeRunnerInventoryPage $bytes $entry.Response)
        }
        return $replies
    }catch{throw 'Runner exact authenticated release read refused.'}
    finally{
        # Drain the already-started, bounded GETs before disposing requests;
        # no batch retry and no write if any page is refused.
        foreach($entry in $pending){
            if($null -eq $entry.Response -and $null -ne $entry.Task){
                try{$entry.Response=$entry.Task.GetAwaiter().GetResult()}catch{}
            }
            if($null -ne $entry.Response){$entry.Response.Dispose()}
            $entry.Request.Dispose()
        }
    }
}

function Get-CafeRunnerInventoryState([long]$ExpectedId,[string]$Token,[Net.Http.HttpClient]$Client,[switch]$Sequential){
    $seen=@{};$matching=@();$terminal=$false;$firstRows=$null
    for($page=1;$page -le 100;){
        # First page may be the whole inventory. Only prefetch following
        # cohorts after a full page; stop at the same 100-page boundary.
        $count=if($page -eq 1 -or $Sequential){1}else{[Math]::Min(4,101-$page)}
        $replies=@(Get-CafeRunnerInventoryPageBatch $page $count $Token $Client -Fresh:$Sequential)
        if($replies.Count -ne $count){throw 'Runner release inventory cohort incomplete.'}
        if($page -eq 1){$firstRows=@($replies[0].Rows)}
        foreach($reply in $replies){
            if($terminal){
                # A prefetched page beyond a short page must be empty; a
                # contradictory/nonempty page suggests a changing inventory.
                if(@($reply.Rows).Count -or $reply.HasNext){throw 'Runner release inventory ambiguous.'}
                continue
            }
            foreach($r in $reply.Rows){
                if(-not (Test-CafeRunnerExactId $r.id) -or $r.tag_name -isnot [string] -or $r.tag_name -cnotmatch '\A[^\s]+\z'){throw 'Runner release inventory ambiguous.'}
                if($seen.ContainsKey([long]$r.id)){throw 'Runner release inventory duplicate id.'}
                $seen[[long]$r.id]=$true
                if($ExpectedId -gt 0 -and $r.id -eq $ExpectedId -and $r.tag_name -cne $script:RunnerTag){throw 'Runner exact destination changed.'}
                if($r.tag_name -ceq $script:RunnerTag){$matching+=@([long]$r.id)}
            }
            if(-not $reply.HasNext){$terminal=$true}
        }
        if($terminal){
            # The provider does not promise a transactional listing snapshot.
            # Re-read the head once after multi-page traversal to refuse a
            # common concurrent insert/delete/tag-change race. This is an
            # additional observation, not a substitute for per-write gates.
            if($page -gt 1){
                $closed=@(Get-CafeRunnerInventoryPageBatch 1 1 $Token $Client -Fresh:$Sequential)
                if($closed.Count -ne 1 -or -not $closed[0].HasNext -or @($closed[0].Rows).Count -ne $firstRows.Count){throw 'Runner release inventory head changed.'}
                for($i=0;$i -lt $firstRows.Count;$i++){
                    $current=$closed[0].Rows[$i]
                    if(-not (Test-CafeRunnerExactId $current.id) -or $current.id -ne $firstRows[$i].id -or
                       -not (Test-CafeRunnerExactString $current.tag_name $firstRows[$i].tag_name)){throw 'Runner release inventory head changed.'}
                }
            }
            if($ExpectedId -eq 0 -and $matching.Count -eq 0){return 'Exact'}
            if($ExpectedId -gt 0 -and $matching.Count -eq 0){return 'MissingExpected'}
            if($ExpectedId -gt 0 -and $matching.Count -eq 1 -and $matching[0] -eq $ExpectedId){return 'Exact'}
            throw 'Runner release destination occupied or ambiguous.'
        }
        $page+=$count
    }
    throw 'Runner release inventory exceeded bounded pagination.'
}

# Only the separately approved fixed empty-draft continuation may discard a
# raced listing and start one complete fresh sequential read. No malformed,
# wrong-target, provider/status, or unclosed snapshot is ever accepted.
function Get-CafeRunnerContinuationInventoryState([long]$ExpectedId,[string]$Token,[Net.Http.HttpClient]$Client){
    if($ExpectedId -ne 501645908L){throw 'Runner continuation inventory identity refused.'}
    try{return Get-CafeRunnerInventoryState $ExpectedId $Token $Client}
    catch{
        if($_.Exception.Message -cnotin @('Runner release inventory duplicate id.','Runner release inventory head changed.')){throw}
        # Prior snapshot is discarded entirely; same typed row/target/page-cap
        # checks and closing head read, no union or retained rows. One read-only
        # recovery observation, not a retry of any mutation.
        return Get-CafeRunnerInventoryState $ExpectedId $Token $Client -Sequential
    }
}

function Assert-CafeRunnerContinuationHistory([string]$Token,[Net.Http.HttpClient]$Client){
    $priorId=52413818344L;$priorSource='cfcaed314b24f11dd67ec779273ef57afad10a2d'
    $run=Get-CafeRunnerProviderReadWithClient 'Run' $priorId $Token $Client
    $jobs=Get-CafeRunnerProviderReadWithClient 'ContinuationJobs' $priorId $Token $Client
    $approvals=Get-CafeRunnerProviderReadWithClient 'Approvals' $priorId $Token $Client
    if(-not (Test-CafeRunnerExactId $run.id) -or $run.id -ne $priorId -or
       -not (Test-CafeRunnerExactId $run.workflow_id) -or $run.workflow_id -ne 472101500L -or
       -not (Test-CafeRunnerExactId $run.run_attempt) -or $run.run_attempt -ne 1 -or
       -not (Test-CafeRunnerExactString $run.display_title $script:Runner018RunTitle) -or
       -not (Test-CafeRunnerExactString $run.head_sha $priorSource) -or
       -not (Test-CafeRunnerExactString $run.head_branch 'main') -or
       -not (Test-CafeRunnerExactString $run.path '.github/workflows/web-runner-retained-publish.yml') -or
       -not (Test-CafeRunnerExactString $run.event 'workflow_dispatch') -or
       -not (Test-CafeRunnerExactString $run.status 'completed') -or -not (Test-CafeRunnerExactString $run.conclusion 'failure') -or
       -not (Test-CafeRunnerExactString $run.created_at '2026-12-29T00:05:11Z') -or
       -not (Test-CafeRunnerExactString $run.updated_at '2026-12-29T00:06:44Z') -or
       -not (Test-CafeRunnerExactString $run.repository.full_name 'fabjoncela/Cs-script') -or
       -not (Test-CafeRunnerExactString $run.head_repository.full_name 'fabjoncela/Cs-script') -or
       -not (Test-CafeRunnerExactId $run.actor.id) -or $run.actor.id -ne 41898282L -or
       -not (Test-CafeRunnerExactString $run.actor.login 'github-actions[bot]') -or
       -not (Test-CafeRunnerExactId $run.triggering_actor.id) -or $run.triggering_actor.id -ne 41898282L -or
       -not (Test-CafeRunnerExactString $run.triggering_actor.login 'github-actions[bot]') -or
       -not (Test-CafeRunnerExactId $jobs.total_count) -or $jobs.total_count -ne 1 -or
       $jobs.jobs -isnot [array] -or @($jobs.jobs).Count -ne 1 -or
       $approvals -isnot [array] -or @($approvals).Count -ne 1){throw 'Runner prior exact failed continuation history refused.'}
    $j=$jobs.jobs[0];$a=$approvals[0]
    if(-not (Test-CafeRunnerExactId $j.id) -or $j.id -ne 162132193494L -or
       -not (Test-CafeRunnerExactId $j.run_id) -or $j.run_id -ne $priorId -or
       -not (Test-CafeRunnerExactId $j.run_attempt) -or $j.run_attempt -ne 1 -or
       -not (Test-CafeRunnerExactString $j.head_sha $priorSource) -or -not (Test-CafeRunnerExactString $j.name 'publish') -or
       -not (Test-CafeRunnerExactString $j.status 'completed') -or -not (Test-CafeRunnerExactString $j.conclusion 'failure') -or
       $j.steps -isnot [array] -or @($j.steps).Count -ne 5 -or
       -not (Test-CafeRunnerExactString $a.state 'approved') -or -not (Test-CafeRunnerExactId $a.user.id) -or $a.user.id -ne 99296979L -or
       -not (Test-CafeRunnerExactString $a.user.login 'fabjoncela') -or $a.environments -isnot [array] -or @($a.environments).Count -ne 1 -or
       -not (Test-CafeRunnerExactId $a.environments[0].id) -or $a.environments[0].id -ne 32446897166L -or
       -not (Test-CafeRunnerExactString $a.environments[0].name 'cafe-web-runner-production')){throw 'Runner prior exact failed continuation history refused.'}
    $names=@('Set up job','Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1','Acquire and hold exact retained proof, independently verify and run protected transaction','Post Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1','Complete job')
    $numbers=@(1,2,3,6,7)
    for($i=0;$i -lt $names.Count;$i++){
        $step=$j.steps[$i];$conclusion=if($i -eq 2){'failure'}else{'success'}
        if(-not (Test-CafeRunnerExactId $step.number) -or $step.number -ne $numbers[$i] -or
          -not (Test-CafeRunnerExactString $step.name $names[$i]) -or -not (Test-CafeRunnerExactString $step.status 'completed') -or
          -not (Test-CafeRunnerExactString $step.conclusion $conclusion)){throw 'Runner prior exact failed continuation history refused.'}
    }
}

function Assert-CafeRunnerExactTag([string]$Tag,[string]$Source,[string]$Token,[Net.Http.HttpClient]$Client){
    if($Tag -cnotin @($script:RunnerTag,$script:Runner017Tag)){throw 'Runner tag route refused.'}
    $r=Get-CafeRunnerReleaseReply "git/ref/tags/$Tag" $Token $Client
    if(-not (Test-CafeRunnerExactString $r.ref "refs/tags/$Tag") -or -not (Test-CafeRunnerExactString $r.object.type 'commit') -or
       -not (Test-CafeRunnerExactString $r.object.sha $Source)){throw 'Runner exact tag source differs.'}
}

function Assert-CafeRunnerReleaseRow($Row,[long]$Id,[string]$Tag,[string]$Source,[bool]$Draft,$Pins){
    if(-not (Test-CafeRunnerExactId $Row.id) -or $Row.id -ne $Id -or -not (Test-CafeRunnerExactString $Row.tag_name $Tag) -or
       -not (Test-CafeRunnerExactString $Row.target_commitish $Source) -or $Row.draft -isnot [bool] -or $Row.draft -ne $Draft -or
       $Row.prerelease -isnot [bool] -or $Row.prerelease -or $Row.immutable -isnot [bool] -or $Row.immutable -eq $Draft -or
       ($Draft -and $null -ne $Row.published_at) -or (-not $Draft -and ($Row.published_at -isnot [string] -or $Row.published_at -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z')) -or
       $Row.assets -isnot [array] -or @($Row.assets).Count -ne $Pins.Count){throw 'Runner exact release row differs.'}
    if($Tag -ceq $script:Runner017Tag -and $Row.published_at -cne '2026-12-26T21:06:12Z'){throw 'Runner prior publication timestamp differs.'}
    $seen=@{};$ids=@{}
    foreach($asset in $Row.assets){
        if($asset.name -isnot [string] -or $asset.name -cnotin @($Pins.Keys) -or $seen.ContainsKey($asset.name) -or
           -not (Test-CafeRunnerExactId $asset.id) -or $ids.ContainsKey([long]$asset.id)){throw 'Runner exact asset inventory differs.'}
        $pin=$Pins[$asset.name]
        if($asset.id -ne $pin.Id -or -not (Test-CafeRunnerExactId $asset.size) -or $asset.size -ne $pin.Size -or
           -not (Test-CafeRunnerExactString $asset.state 'uploaded') -or -not (Test-CafeRunnerExactString $asset.digest ('sha256:'+$pin.Hash))){throw 'Runner exact asset pin differs.'}
        $seen[$asset.name]=$true;$ids[[long]$asset.id]=$true
    }
}

function Assert-CafeRunnerAssetBytes([long]$Id,[long]$Size,[string]$Hash,[string]$Token,[Net.Http.HttpClient]$Client){
    if($Id -lt 1 -or $Size -lt 1 -or $Size -gt 4MB -or -not (Test-CafeRunnerExactSha $Hash)){throw 'Runner numeric asset coordinates refused.'}
    Assert-CafeRunnerReviewBearer $Token
    $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,[Uri]("https://api.github.com/repos/fabjoncela/Cs-script/releases/assets/$Id"))
    $response=$null;$redirect=$null;$download=$null
    try{
        $request.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$Token)
        $request.Headers.UserAgent.ParseAdd('CafeLauncher-Retained-Runner-Publisher')
        $request.Headers.Accept.ParseAdd('application/octet-stream')
        $request.Headers.Add('X-GitHub-Api-Version','2022-11-28')
        $response=$Client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseContentRead).GetAwaiter().GetResult()
        if([int]$response.StatusCode -eq 302){
            $uri=$response.Headers.Location
            if($null -eq $uri -or -not $uri.IsAbsoluteUri -or $uri.Scheme -cne 'https' -or $uri.Port -ne 443 -or
               $uri.Host -cnotin @('release-assets.githubusercontent.com','objects.githubusercontent.com') -or
               $uri.UserInfo -or $uri.Fragment){throw 'asset-redirect'}
            # The signed HTTPS asset redirect receives no GitHub bearer.
            $redirect=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,$uri)
            $redirect.Headers.UserAgent.ParseAdd('CafeLauncher-Retained-Runner-Publisher')
            $download=$Client.SendAsync($redirect,[Net.Http.HttpCompletionOption]::ResponseContentRead).GetAwaiter().GetResult()
        }else{$download=$response}
        if([int]$download.StatusCode -ne 200){throw 'asset-status'}
        $bytes=$download.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        if($bytes.Length -ne $Size -or (Get-CafeRunnerReviewSha256 $bytes) -cne $Hash){throw 'asset-pin'}
    }catch{throw 'Runner numeric asset byte readback refused.'}
    finally{
        if($null -ne $download -and -not [object]::ReferenceEquals($download,$response)){$download.Dispose()}
        if($null -ne $response){$response.Dispose()};if($null -ne $redirect){$redirect.Dispose()};$request.Dispose()
    }
}

function Assert-CafeRunnerLatest017([string]$Token,[Net.Http.HttpClient]$Client){
    $r=Get-CafeRunnerReleaseReply 'releases/latest' $Token $Client
    Assert-CafeRunnerReleaseRow $r $script:Runner017Id $script:Runner017Tag $script:Runner017Source $false $script:Runner017Pins
    Assert-CafeRunnerExactTag $script:Runner017Tag $script:Runner017Source $Token $Client
}
function Assert-CafeRunnerPublicationGate($RunId,[string]$PublisherSource,[string]$Token,[Net.Http.HttpClient]$Client){
    $g=Get-CafeRunnerProviderObservationWithClient $true $RunId $PublisherSource $Token $Client
    if($g.Status -cne 'FreshProviderProtectionObserved' -or -not $g.SupportedFieldsObserved){throw 'Runner actual protected provider evidence refused.'}
}
function Assert-CafeRunnerBundlePins($Bundle){
    if($null -eq $Bundle -or $Bundle.ReceiptSha256 -cne $script:Runner018ReceiptSha -or $Bundle.Source -cne $script:Runner018Source -or
       $Bundle.BuildRunId -ne 52159625225L -or $Bundle.ArtifactId -ne 17996340348L -or $Bundle.ArtifactBytes -ne 35932L -or
       $Bundle.ArtifactSha256 -cne 'b5a4d858806f2ffd38298bd1dfec5ff53d68b097eca84b65eb530670bc160a56' -or $Bundle.Files.Count -ne 4){throw 'Runner exact retained bundle differs.'}
    foreach($name in $script:Runner018Pins.Keys){
        $p=$script:Runner018Pins[$name];$f=$Bundle.Files[$name]
        if($null -eq $f -or $f.Size -ne $p.Size -or $f.Hash -cne $p.Hash -or $f.Stream -isnot [IO.FileStream]){throw 'Runner exact retained file differs.'}
        $bytes=Read-CafeRunnerHeldReviewFile $f.Stream 1 4MB
        if($bytes.Length -ne $p.Size -or (Get-CafeRunnerReviewSha256 $bytes) -cne $p.Hash){throw 'Runner exact retained bytes changed.'}
    }
}

# No transport injection is exposed by the protected wrapper. The module-
# private WithClients lane is for disposable native fixture only.
function Invoke-CafeRunner018TransactionWithClients($Bundle,$RunId,[string]$PublisherSource,[string]$PolicyToken,[string]$ReleaseToken,[Net.Http.HttpClient]$Client,[Net.Http.HttpClient]$AssetClient,[string]$ContinuationFailedRun=''){
    if($ContinuationFailedRun -cnotin @('','52413818344')){throw 'Runner continuation input refused.'}
    $continuing=$ContinuationFailedRun -ceq '52413818344'
    $id=0L;$pins=[ordered]@{}
    if($continuing){Assert-CafeRunnerContinuationHistory $PolicyToken $Client}
    Assert-CafeRunnerLatest017 $ReleaseToken $Client
    foreach($p in $script:Runner017Pins.Values){Assert-CafeRunnerAssetBytes $p.Id $p.Size $p.Hash $ReleaseToken $AssetClient}
    if($continuing){
        # Prior approval is historical evidence only. The exact current job
        # must still have its separate genuine reviewer before every write.
        $id=501645908L
        Assert-CafeRunnerExactTag $script:RunnerTag $script:Runner018Source $ReleaseToken $Client
        $row=Get-CafeRunnerReleaseReply "releases/$id" $ReleaseToken $Client
        Assert-CafeRunnerReleaseRow $row $id $script:RunnerTag $script:Runner018Source $true $pins
        if(-not (Test-CafeRunnerExactId $row.author.id) -or $row.author.id -ne 41898282L -or
           -not (Test-CafeRunnerExactString $row.author.login 'github-actions[bot]') -or
           -not (Test-CafeRunnerExactString $row.created_at '2026-12-27T18:47:25Z') -or
           -not (Test-CafeRunnerExactString $row.name 'CafeLauncher Web Runner v0.7.18') -or
           (Get-CafeRunnerContinuationInventoryState $id $ReleaseToken $Client) -cne 'Exact'){throw 'Runner exact empty continuation draft refused.'}
    }else{
        if($null -ne (Get-CafeRunnerReleaseReply "releases/tags/$script:RunnerTag" $ReleaseToken $Client -Missing) -or
           $null -ne (Get-CafeRunnerReleaseReply "git/ref/tags/$script:RunnerTag" $ReleaseToken $Client -Missing) -or
           (Get-CafeRunnerInventoryState 0 $ReleaseToken $Client) -cne 'Exact'){throw 'Runner destination already exists or uncertain.'}
        Assert-CafeRunnerPublicationGate $RunId $PublisherSource $PolicyToken $Client
        $null=Invoke-CafeRunnerReviewMutationWithClient 'CreateTag' $null $script:Runner018Source '' $null $ReleaseToken $Client
        Assert-CafeRunnerExactTag $script:RunnerTag $script:Runner018Source $ReleaseToken $Client
        Assert-CafeRunnerLatest017 $ReleaseToken $Client
        if($null -ne (Get-CafeRunnerReleaseReply "releases/tags/$script:RunnerTag" $ReleaseToken $Client -Missing) -or
           (Get-CafeRunnerInventoryState 0 $ReleaseToken $Client) -cne 'Exact'){throw 'Runner draft destination uncertain.'}
        Assert-CafeRunnerPublicationGate $RunId $PublisherSource $PolicyToken $Client
        $r=Invoke-CafeRunnerReviewMutationWithClient 'CreateDraft' $null $script:Runner018Source '' $null $ReleaseToken $Client
        $id=[long]$r.Id
        # Only the newly returned pristine own draft may briefly be absent from
        # the paginated list. Four read-only observations, never retry a write.
        for($i=0;$i -lt 4;$i++){
            $row=Get-CafeRunnerReleaseReply "releases/$id" $ReleaseToken $Client
            Assert-CafeRunnerReleaseRow $row $id $script:RunnerTag $script:Runner018Source $true $pins
            $inventory=Get-CafeRunnerInventoryState $id $ReleaseToken $Client
            if($inventory -ceq 'Exact'){break}
            if($inventory -cne 'MissingExpected' -or $i -eq 3){throw 'Runner new draft did not appear in bounded inventory.'}
            Start-Sleep -Seconds 2
        }
    }
    foreach($name in $script:RunnerNames){
        Assert-CafeRunnerLatest017 $ReleaseToken $Client
        Assert-CafeRunnerExactTag $script:RunnerTag $script:Runner018Source $ReleaseToken $Client
        if($(if($continuing){Get-CafeRunnerContinuationInventoryState $id $ReleaseToken $Client}else{Get-CafeRunnerInventoryState $id $ReleaseToken $Client}) -cne 'Exact'){throw 'Runner draft inventory changed.'}
        Assert-CafeRunnerReleaseRow (Get-CafeRunnerReleaseReply "releases/$id" $ReleaseToken $Client) $id $script:RunnerTag $script:Runner018Source $true $pins
        Assert-CafeRunnerPublicationGate $RunId $PublisherSource $PolicyToken $Client
        $file=$Bundle.Files[$name]
        $asset=Invoke-CafeRunnerReviewMutationWithClient 'Upload' $id '' $name $file $ReleaseToken $Client
        $pins[$name]=@{Id=[long]$asset.Id;Size=$file.Size;Hash=$file.Hash}
        Assert-CafeRunnerReleaseRow (Get-CafeRunnerReleaseReply "releases/$id" $ReleaseToken $Client) $id $script:RunnerTag $script:Runner018Source $true $pins
        Assert-CafeRunnerAssetBytes $asset.Id $file.Size $file.Hash $ReleaseToken $AssetClient
    }
    Assert-CafeRunnerLatest017 $ReleaseToken $Client
    Assert-CafeRunnerExactTag $script:RunnerTag $script:Runner018Source $ReleaseToken $Client
    if($(if($continuing){Get-CafeRunnerContinuationInventoryState $id $ReleaseToken $Client}else{Get-CafeRunnerInventoryState $id $ReleaseToken $Client}) -cne 'Exact'){throw 'Runner draft inventory changed.'}
    Assert-CafeRunnerReleaseRow (Get-CafeRunnerReleaseReply "releases/$id" $ReleaseToken $Client) $id $script:RunnerTag $script:Runner018Source $true $pins
    Assert-CafeRunnerPublicationGate $RunId $PublisherSource $PolicyToken $Client
    $null=Invoke-CafeRunnerReviewMutationWithClient 'PublishNonLatest' $id '' '' $null $ReleaseToken $Client
    Assert-CafeRunnerReleaseRow (Get-CafeRunnerReleaseReply "releases/$id" $ReleaseToken $Client) $id $script:RunnerTag $script:Runner018Source $false $pins
    foreach($p in $pins.Values){Assert-CafeRunnerAssetBytes $p.Id $p.Size $p.Hash $ReleaseToken $AssetClient}
    Assert-CafeRunnerExactTag $script:RunnerTag $script:Runner018Source $ReleaseToken $Client
    Assert-CafeRunnerLatest017 $ReleaseToken $Client
    if($(if($continuing){Get-CafeRunnerContinuationInventoryState $id $ReleaseToken $Client}else{Get-CafeRunnerInventoryState $id $ReleaseToken $Client}) -cne 'Exact'){throw 'Runner immutable target inventory changed.'}
    Assert-CafeRunnerPublicationGate $RunId $PublisherSource $PolicyToken $Client
    $null=Invoke-CafeRunnerReviewMutationWithClient 'MakeLatest' $id '' '' $null $ReleaseToken $Client
    Assert-CafeRunnerReleaseRow (Get-CafeRunnerReleaseReply 'releases/latest' $ReleaseToken $Client) $id $script:RunnerTag $script:Runner018Source $false $pins
    Assert-CafeRunnerExactTag $script:RunnerTag $script:Runner018Source $ReleaseToken $Client
    Assert-CafeRunnerReleaseRow (Get-CafeRunnerReleaseReply "releases/$script:Runner017Id" $ReleaseToken $Client) $script:Runner017Id $script:Runner017Tag $script:Runner017Source $false $script:Runner017Pins
    foreach($p in $pins.Values){Assert-CafeRunnerAssetBytes $p.Id $p.Size $p.Hash $ReleaseToken $AssetClient}
    return [pscustomobject]@{Status='ImmutableRunnerLatestReadbackVerified';ReleaseId=$id;Source=$script:Runner018Source;Assets=$pins}
}
function Invoke-CafeRunner018ProtectedTransaction($Bundle,$RunId,[string]$PublisherSource,[string]$PolicyReadToken,[string]$ReleaseToken,[string]$ContinuationFailedRun=''){
    if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
       $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
       $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/web-runner-retained-publish.yml@refs/heads/main' -or
       $env:GITHUB_ACTOR -cne 'github-actions[bot]' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'github-actions[bot]' -or
       $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:CAFE_RUNNER_PUBLISH_ENABLED -cne 'true' -or
       -not (Test-CafeRunnerExactId $RunId) -or $env:GITHUB_RUN_ID -cne [string]$RunId -or
       $env:GITHUB_SHA -cne $PublisherSource -or $PublisherSource -cnotmatch '\A[a-f0-9]{40}\z' -or
       $PolicyReadToken -ceq $ReleaseToken -or $ContinuationFailedRun -cnotin @('','52413818344') -or
       $ContinuationFailedRun -cne [string]$env:CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN -or
       ($ContinuationFailedRun -and $RunId -eq 52413818344L)){throw 'Runner protected exact publication route refused.'}
    Assert-CafeRunnerReviewBearer $PolicyReadToken;Assert-CafeRunnerReviewBearer $ReleaseToken
    Assert-CafeRunnerBundlePins $Bundle
    $client=New-CafeRunnerReviewClient
    $assetClient=New-CafeRunnerReviewClient;$assetClient.MaxResponseContentBufferSize=4MB
    try{return Invoke-CafeRunner018TransactionWithClients $Bundle $RunId $PublisherSource $PolicyReadToken $ReleaseToken $client $assetClient $ContinuationFailedRun}
    finally{$client.Dispose();$assetClient.Dispose()}
}

# There is deliberately no exported transport or mutation entry.
# Module privacy is not a security boundary; only the exact independently
# admitted protected workflow may call the fixed transaction with real tokens.
Export-ModuleMember -Function @()
