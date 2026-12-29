#Requires -Version 5.1
# Disposable native HTTP-message fixture. No sockets, gh, Runner execution,
# environment configuration, profile/action routes or publication.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Net.Http
Add-Type -ReferencedAssemblies @('System.Net.Http.dll','System.dll','System.Core.dll') -TypeDefinition @'
using System;
using System.Net;
using System.Collections.Generic;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public sealed class CafeRunnerSequenceStep {
    public string Method, Endpoint, Bearer, ContentType, Location, Link;
    public int Status, DelayMilliseconds;
    public byte[] Body;
}
public sealed class CafeRunnerSequenceHandler : HttpMessageHandler {
    public Queue<CafeRunnerSequenceStep> Queue = new Queue<CafeRunnerSequenceStep>();
    public int Calls, Writes, Pending, Peak;
    public bool Mismatch;
    private async Task<HttpResponseMessage> Delayed(HttpResponseMessage result, int delay, CancellationToken token){
        int active=Interlocked.Increment(ref Pending);
        int old; do { old=Peak; if(active<=old)break; } while(Interlocked.CompareExchange(ref Peak,active,old)!=old);
        try { await Task.Delay(delay,token).ConfigureAwait(false); return result; }
        catch { result.Dispose(); throw; }
        finally { Interlocked.Decrement(ref Pending); }
    }
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken token){
        Calls++;
        if(request.Method.Method!="GET") Writes++;
        if(Queue.Count==0){Mismatch=true;throw new HttpRequestException("fixture-queue-empty");}
        var step=Queue.Dequeue();
        string bearer=request.Headers.Authorization==null?null:request.Headers.Authorization.Parameter;
        if(request.Method.Method!=step.Method || request.RequestUri.AbsoluteUri!=step.Endpoint ||
           (bearer??String.Empty)!=(step.Bearer??String.Empty) || (step.Method=="GET" && request.Content!=null)){
            Mismatch=true;throw new HttpRequestException("fixture-identity-mismatch");
        }
        var result=new HttpResponseMessage((HttpStatusCode)step.Status);
        result.Content=new ByteArrayContent(step.Body ?? new byte[0]);
        if(step.Location!=null)result.Headers.Location=new Uri(step.Location);
        if(step.Link!=null)result.Headers.Add("Link",step.Link);
        if(step.DelayMilliseconds>0)return Delayed(result,step.DelayMilliseconds,token);
        return Task.FromResult(result);
    }
}
public sealed class CafeRunnerNativeReviewFixtureHandler : HttpMessageHandler {
    public int Calls, Status=201;
    public string Reply="{}";
    public bool ThrowTransport;
    public string Method, Endpoint, Token, Scheme, ContentType, UserAgent, ApiVersion;
    public byte[] Bytes;
    public Dictionary<string,string> Replies = new Dictionary<string,string>(StringComparer.Ordinal);
    public List<string> Endpoints = new List<string>();
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken token){
        Calls++;
        Method=request.Method.Method;Endpoint=request.RequestUri.AbsoluteUri;Endpoints.Add(Endpoint);
        Token=request.Headers.Authorization.Parameter;Scheme=request.Headers.Authorization.Scheme;
        ContentType=request.Content == null ? null : request.Content.Headers.ContentType.MediaType;
        UserAgent=request.Headers.UserAgent.ToString();
        ApiVersion=String.Join(",",request.Headers.GetValues("X-GitHub-Api-Version"));
        Bytes=request.Content == null ? null : request.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult();
        if(ThrowTransport)throw new HttpRequestException("DO_NOT_LOG_SYNTHETIC_TOKEN");
        var result=new HttpResponseMessage((HttpStatusCode)Status);
        string response=Replies.Count>0 ? Replies[Endpoint] : Reply;
        result.Content=new StringContent(response,Encoding.UTF8,"application/json");
        if(Status==302)result.Headers.Location=new Uri("https://outside.test/refused");
        return Task.FromResult(result);
    }
}
'@ -ErrorAction Stop
$module=Import-Module (Join-Path $PSScriptRoot '..\web-runner\retained-publisher\CafeRunnerNativePublisherReview.psm1') -Force -PassThru
if(@($module.ExportedFunctions.Keys).Count){throw 'Unexpected native transport export.'}
$handler=& $module {New-CafeRunnerReviewHandler}
try{if($handler.AllowAutoRedirect -or $handler.UseCookies -or $handler.UseDefaultCredentials){throw 'Native handler not isolated.'}}finally{$handler.Dispose()}
$c=& $module {New-CafeRunnerReviewClient}
try{if($c.Timeout.TotalSeconds -ne 60 -or $c.MaxResponseContentBufferSize -ne 65536){throw 'Native client bounds differ.'}}finally{$c.Dispose()}
function New-Stub([int]$Status,[string]$Reply){
    $stub=[CafeRunnerNativeReviewFixtureHandler]::new();$stub.Status=$Status;$stub.Reply=$Reply
    $client=[Net.Http.HttpClient]::new($stub)
    $client.Timeout=[TimeSpan]::FromSeconds(60);$client.MaxResponseContentBufferSize=65536
    return @{Handler=$stub;Client=$client}
}
function Do-Mutation($Stub,[string]$Operation,$Id,[string]$Source,[string]$Name,[hashtable]$File,[string]$Credential='DO_NOT_LOG_SYNTHETIC_TOKEN'){
    & $module {
        param($Op,$NumericId,$Commit,$FixedName,$HeldFile,$Opaque,$Client)
        Invoke-CafeRunnerReviewMutationWithClient $Op $NumericId $Commit $FixedName $HeldFile $Opaque $Client
    } $Operation $Id $Source $Name $File $Credential $Stub.Client
}
function Assert-Refusal([scriptblock]$Action,[string]$Expected){
    try{$null=& $Action;throw 'Unexpected native review pass.'}catch{
        if($_.Exception.Message -cne $Expected -or $_.Exception.Message -match 'DO_NOT_LOG'){throw}
    }
}
$source='b'*40;$tag='cafelauncher-web-runner-v0.7.18';$repo='https://api.github.com/repos/fabjoncela/Cs-script'
$fixtureId=900001L
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeRunnerNativePublisherFixture-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$heldBundle=$null
try{
    $utf8=[Text.UTF8Encoding]::new($false)
    $candidate=Join-Path $root 'candidate';$null=New-Item -ItemType Directory -Path $candidate
    $exe=Join-Path $candidate 'CafeLauncherWebRunner.exe'
    # Inert PE only to exercise real version metadata, never executed.
    $inert=Join-Path $root 'Inert.cs';$resource=Join-Path $root 'fixture.bin'
    [IO.File]::WriteAllText($inert,'using System.Reflection; [assembly:AssemblyVersion("0.7.18.0")] [assembly:AssemblyFileVersion("0.7.18.0")] internal static class NoAction { static int Main(){return 64;} }',$utf8)
    [IO.File]::WriteAllBytes($resource,[byte[]]::new(16000))
    $csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:exe "/out:$exe" "/resource:$resource" $inert
    if($LASTEXITCODE){throw 'Could not compile inert version fixture.'}
    $exeHash=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    $exeSize=(Get-Item -LiteralPath $exe).Length
    [IO.File]::WriteAllText((Join-Path $candidate 'CafeLauncherWebRunner.exe.sha256'),($exeHash+'  CafeLauncherWebRunner.exe'),$utf8)
    [IO.File]::WriteAllText((Join-Path $candidate 'CafeLauncherWebRunner.release.json'),([ordered]@{version='0.7.18';sha256=$exeHash;size=$exeSize}|ConvertTo-Json -Compress),$utf8)
    [IO.File]::WriteAllText((Join-Path $candidate 'runner-proof.jsonl'),'synthetic held proof fixture not cryptographic authority',$utf8)
    $pins=[ordered]@{}
    foreach($item in Get-ChildItem -LiteralPath $candidate -File){
        $pins[$item.Name]=[ordered]@{size=$item.Length;sha256=(Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}
    }
    $row=[ordered]@{schema=1;version='0.7.18';source=$source;buildRunId=100001;artifactId=100002;artifactSha256=('c'*64);artifactBytes=25000;files=$pins}
    $rowBytes=$utf8.GetBytes(($row|ConvertTo-Json -Compress -Depth 5))
    $receiptSha=& $module {param($b) Get-CafeRunnerReviewSha256 $b} $rowBytes
    $heldBundle=& $module {param($d,$b,$h) Open-CafeRunnerRetainedReviewBundle $d $b $h} $candidate $rowBytes $receiptSha
    if(-not $heldBundle.ReviewOnly -or $heldBundle.Authority -cne 'None' -or $heldBundle.Files.Count -ne 4){throw 'Inert held bundle result differs.'}
    $proofRoot=Join-Path $root 'independent-root.fixture'
    foreach($name in @('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')){
        $arguments=@(& $module {param($b,$n,$r) Get-CafeRunnerRetainedProofArgumentReview $b $n $r} $heldBundle $name $proofRoot)
        $expected=@('attestation','verify',$heldBundle.Files[$name].Stream.Name,'--bundle',$heldBundle.Files['runner-proof.jsonl'].Stream.Name,
            '--repo','fabjoncela/Cs-script','--signer-workflow','fabjoncela/Cs-script/.github/workflows/web-runner-build-only-review.yml',
            '--signer-digest',$source,'--source-ref','refs/heads/main','--source-digest',$source,
            '--cert-oidc-issuer','https://token.actions.githubusercontent.com','--predicate-type','https://slsa.dev/provenance/v1',
            '--deny-self-hosted-runners','--hostname','github.com','--custom-trusted-root',$proofRoot)
        if(($arguments -join '|') -cne ($expected -join '|')){throw 'Exact proof argv differs.'}
    }
    # No proof command is executed.
    try{$bad=[IO.File]::OpenWrite($exe);$bad.Dispose();throw 'Held file write unexpectedly allowed.'}catch [IO.IOException]{}
    $tagReply=([ordered]@{ref="refs/tags/$tag";object=[ordered]@{type='commit';sha=$source}}|ConvertTo-Json -Compress)
    $draftReply=([ordered]@{id=$fixtureId;tag_name=$tag;target_commitish=$source;draft=$true;prerelease=$false;immutable=$false;published_at=$null;assets=@()}|ConvertTo-Json -Compress)
    $immutableReply=([ordered]@{id=$fixtureId;tag_name=$tag;draft=$false;prerelease=$false;immutable=$true;published_at='2026-12-27T18:00:00Z'}|ConvertTo-Json -Compress)
    $stub=New-Stub 201 $tagReply
    try{
        $result=Do-Mutation $stub 'CreateTag' $null $source '' $null
        $body=$utf8.GetString($stub.Handler.Bytes)|ConvertFrom-Json
        if($stub.Handler.Calls -ne 1 -or $stub.Handler.Endpoint -cne "$repo/git/refs" -or $stub.Handler.Method -cne 'POST' -or $body.ref -cne "refs/tags/$tag" -or $body.sha -cne $source -or $result.Source -cne $source){throw 'Fixed tag encoding differs.'}
    }finally{$stub.Client.Dispose()}
    $stub=New-Stub 201 $draftReply
    try{
        $result=Do-Mutation $stub 'CreateDraft' $null $source '' $null
        $body=$utf8.GetString($stub.Handler.Bytes)|ConvertFrom-Json
        if($stub.Handler.Calls -ne 1 -or $stub.Handler.Endpoint -cne "$repo/releases" -or $body.tag_name -cne $tag -or $body.target_commitish -cne $source -or
           $body.draft -isnot [bool] -or -not $body.draft -or $body.prerelease -isnot [bool] -or $body.prerelease -or $body.make_latest -cne 'false' -or $result.Id -ne $fixtureId){throw 'Fixed draft encoding differs.'}
    }finally{$stub.Client.Dispose()}
    foreach($name in @('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')){
        $file=$heldBundle.Files[$name]
        $reply=([ordered]@{id=910001;name=$name;size=$file.Size;digest=('sha256:'+$file.Hash);state='uploaded'}|ConvertTo-Json -Compress)
        $stub=New-Stub 201 $reply
        try{
            $file.Stream.Position=$file.Stream.Length
            $result=Do-Mutation $stub 'Upload' $fixtureId '' $name $file
            $fixedUri="https://uploads.github.com/repos/fabjoncela/Cs-script/releases/$fixtureId/assets?name=$([Uri]::EscapeDataString($name))"
            if($stub.Handler.Calls -ne 1 -or $stub.Handler.Endpoint -cne $fixedUri -or $stub.Handler.Method -cne 'POST' -or $stub.Handler.ContentType -cne 'application/octet-stream' -or
               $stub.Handler.Scheme -cne 'Bearer' -or $stub.Handler.Token -cne 'DO_NOT_LOG_SYNTHETIC_TOKEN' -or $stub.Handler.ApiVersion -cne '2022-11-28' -or
               (Get-FileHash -LiteralPath $file.Stream.Name -Algorithm SHA256).Hash.ToLowerInvariant() -cne $result.Sha256 -or
               [Convert]::ToBase64String($stub.Handler.Bytes) -cne [Convert]::ToBase64String([IO.File]::ReadAllBytes($file.Stream.Name)) -or $file.Stream.Position -ne $file.Stream.Length){throw 'Exact held numeric upload differs.'}
        }finally{$stub.Client.Dispose()}
    }
    foreach($operation in @('PublishNonLatest','MakeLatest')){
        $stub=New-Stub 200 $immutableReply
        try{
            $result=Do-Mutation $stub $operation $fixtureId '' '' $null
            $body=$utf8.GetString($stub.Handler.Bytes)|ConvertFrom-Json
            if($stub.Handler.Calls -ne 1 -or $stub.Handler.Endpoint -cne "$repo/releases/$fixtureId" -or $stub.Handler.Method -cne 'PATCH' -or $result.Id -ne $fixtureId -or -not $result.Immutable){throw 'Fixed numeric publication differs.'}
            if($operation -ceq 'PublishNonLatest'){
                if(@($body.PSObject.Properties.Name).Count -ne 3 -or $body.draft -isnot [bool] -or $body.draft -or $body.prerelease -isnot [bool] -or $body.prerelease -or $body.make_latest -cne 'false'){throw 'Non-Latest patch differs.'}
            }elseif(@($body.PSObject.Properties.Name).Count -ne 1 -or $body.make_latest -cne 'true'){throw 'Latest-only patch differs.'}
        }finally{$stub.Client.Dispose()}
    }
    $file=$heldBundle.Files['CafeLauncherWebRunner.exe']
    $reply=([ordered]@{id=910001;name='CafeLauncherWebRunner.exe';size=$file.Size;digest=('sha256:'+$file.Hash);state='uploaded'}|ConvertTo-Json -Compress)
    foreach($status in 302,403,422,500){
        $stub=New-Stub $status 'DO_NOT_LOG_SYNTHETIC_TOKEN'
        try{
            Assert-Refusal {Do-Mutation $stub 'Upload' $fixtureId '' 'CafeLauncherWebRunner.exe' $file} "Exact Runner review mutation refused (HTTP $status); inspect before any new operation."
            if($stub.Handler.Calls -ne 1){throw 'Unexpected retry.'}
        }finally{$stub.Client.Dispose()}
    }
    $stub=New-Stub 201 $reply;$stub.Handler.ThrowTransport=$true
    try{Assert-Refusal {Do-Mutation $stub 'Upload' $fixtureId '' 'CafeLauncherWebRunner.exe' $file} 'Exact Runner review mutation failed (http-transport); inspect before any new operation.';if($stub.Handler.Calls -ne 1){throw 'Transport retried.'}}
    finally{$stub.Client.Dispose()}
    $stub=New-Stub 201 $reply
    try{
        foreach($bad in @([double]900001,'900001',$true,0,-1)){Assert-Refusal {Do-Mutation $stub 'Upload' $bad '' 'CafeLauncherWebRunner.exe' $file} 'Invalid exact Runner review mutation coordinate.'}
        foreach($name in @('../other','runner-proof.jsonl','cafe-core-runtime.zip','CafeLauncherWebRunner.EXE')){Assert-Refusal {Do-Mutation $stub 'Upload' $fixtureId '' $name $file} 'Invalid exact Runner review mutation coordinate.'}
        foreach($credential in @('','a=b',([string]::Concat('a',[char]13,[char]10,'b')),('a'*2049))){Assert-Refusal {Do-Mutation $stub 'Upload' $fixtureId '' 'CafeLauncherWebRunner.exe' $file $credential} 'Invalid exact Runner review credential.'}
        $badFile=$file.Clone();$badFile.Hash='0'*64
        Assert-Refusal {Do-Mutation $stub 'Upload' $fixtureId '' 'CafeLauncherWebRunner.exe' $badFile} 'Runner held upload byte digest changed.'
        if($stub.Handler.Calls){throw 'Invalid input reached transport.'}
    }finally{$stub.Client.Dispose()}
    foreach($credential in @('v1.example.token','opaque~plus+slash/pad==','x',('a'*2048))){
        $stub=New-Stub 201 $reply
        try{$null=Do-Mutation $stub 'Upload' $fixtureId '' 'CafeLauncherWebRunner.exe' $file $credential;if($stub.Handler.Token -cne $credential -or $stub.Handler.Calls -ne 1){throw 'Opaque bearer changed.'}}
        finally{$stub.Client.Dispose()}
    }
    foreach($malformed in @(
        ($reply -replace '"id":910001','"id":910001,"id":910001'),
        ($reply -replace '"id":910001','"ID":910001,"id":910001'),
        ($reply -replace '"id":910001','"id":910001.0'),
        ($reply -replace '"name":"CafeLauncherWebRunner.exe"','"name":["CafeLauncherWebRunner.exe"]'),
        ('['+$reply+']'),($reply -replace '"state":"uploaded"','"state":"new"'),
        '{"id":910001,"name":"CafeLauncherWebRunner.exe","a":{"x":1,"\u0078":2}}',
        '{"id":NaN}',('{'+('x'*65536)+'}'))){
        $stub=New-Stub 201 $malformed
        try{
            try{$null=Do-Mutation $stub 'Upload' $fixtureId '' 'CafeLauncherWebRunner.exe' $file;throw 'Unexpected native review pass.'}
            catch{if($_.Exception.Message -cnotmatch '\AExact Runner review (?:response refused|mutation failed \([a-z-]+\)); inspect before any new operation\.\z'){throw}}
            if($stub.Handler.Calls -ne 1){throw 'Malformed response retried.'}
        }finally{$stub.Client.Dispose()}
    }
    $gate=& $module {Get-CafeRunnerProviderGateReview $null}
    if($gate.Status -cne 'DefaultOff' -or $gate.Authority -cne 'None'){throw 'Default-off gate changed.'}
    $evidence=[pscustomobject]@{
        Enabled=$true;ExpectedReceiptSha=$receiptSha;ApprovedReceiptSha=$receiptSha;PublisherSource=$source;PolicyAgeSeconds=5
        ImmutablePolicy=[pscustomobject]@{enabled=$true}
        Run=[pscustomobject]@{id=1;run_attempt=1;head_sha=$source;head_branch='main';event='workflow_dispatch';status='in_progress';path='.github/workflows/web-runner-retained-publish.yml';repository=[pscustomobject]@{full_name='fabjoncela/Cs-script'};head_repository=[pscustomobject]@{full_name='fabjoncela/Cs-script'};actor=[pscustomobject]@{login='github-actions[bot]';id=41898282};triggering_actor=[pscustomobject]@{login='github-actions[bot]';id=41898282}}
        Environment=[pscustomobject]@{id=7;name='cafe-web-runner-production';deployment_branch_policy=[pscustomobject]@{protected_branches=$false;custom_branch_policies=$true};protection_rules=@([pscustomobject]@{type='required_reviewers';prevent_self_review=$true;reviewers=@([pscustomobject]@{type='User';reviewer=[pscustomobject]@{id=99296979;login='fabjoncela'}})},[pscustomobject]@{type='branch_policy'})}
        Branches=[pscustomobject]@{total_count=1;branch_policies=@([pscustomobject]@{id=8;name='main';type='branch'})}
        Approvals=@([pscustomobject]@{state='approved';user=[pscustomobject]@{id=99296979;login='fabjoncela'};environments=@([pscustomobject]@{id=7;name='cafe-web-runner-production'})})
    }
    $gate=& $module {param($e) Get-CafeRunnerProviderGateReview $e} $evidence
    if($gate.Authority -cne 'None' -or $gate.Status -cne 'ProviderEvidenceRefused' -or $gate.SupportedFieldsObserved){throw 'Missing bypass evidence passed.'}
    $evidence.Environment|Add-Member -NotePropertyName can_admins_bypass -NotePropertyValue $false
    $gate=& $module {param($e) Get-CafeRunnerProviderGateReview $e} $evidence
    if($gate.Authority -cne 'None' -or $gate.Status -cne 'ProviderProtectionShapeObserved' -or -not $gate.SupportedFieldsObserved){throw 'Typed false provider shape not recognized.'}
    foreach($badValue in @($true,$null,'false',0)){
        $evidence.Environment.can_admins_bypass=$badValue
        $gate=& $module {param($e) Get-CafeRunnerProviderGateReview $e} $evidence
        if($gate.Authority -cne 'None' -or $gate.Status -cne 'ProviderEvidenceRefused' -or $gate.SupportedFieldsObserved){throw 'Wrong bypass evidence passed.'}
    }
    $evidence.Environment.can_admins_bypass=$false
    foreach($mutate in @(
        {param($e) $e.Run.actor.login='fabjoncela';$e.Run.actor.id=99296979;$e.Run.triggering_actor.login='fabjoncela';$e.Run.triggering_actor.id=99296979},
        {param($e) $e.Run.actor.id=41898283},
        {param($e) $e.Run.actor.login='other[bot]'},
        {param($e) $e.Run.triggering_actor.id=41898283},
        {param($e) $e.Run.triggering_actor.login='fabjoncela'},
        {param($e) $e.Run.actor.id='41898282'},
        {param($e) $e.Environment.protection_rules[0].reviewers[0].reviewer.id=41898282;$e.Environment.protection_rules[0].reviewers[0].reviewer.login='github-actions[bot]'},
        {param($e) $e.Environment.protection_rules[0].reviewers[0].reviewer.id=99296980},
        {param($e) $e.Environment.protection_rules[0].reviewers[0].reviewer.login='other'},
        {param($e) $e.Environment.protection_rules[0].prevent_self_review=$false},
        {param($e) $e.Approvals[0].user.id=99296980},
        {param($e) $e.Approvals[0].user.login='other'},
        {param($e) $e.Approvals[0].state='rejected'},
        {param($e) $e.Run.run_attempt=2}
    )){
        $bad=$evidence|ConvertTo-Json -Depth 20|ConvertFrom-Json
        & $mutate $bad
        $gate=& $module {param($e) Get-CafeRunnerProviderGateReview $e} $bad
        if($gate.Authority -cne 'None' -or $gate.Status -cne 'ProviderEvidenceRefused' -or $gate.SupportedFieldsObserved){throw 'Wrong bot, owner, approval or attempt considered observed.'}
    }
    # Actual request construction and sequential fixed authenticated GET
    # shape review, no sockets: caller rows alone never create authority.
    $evidence.Environment.id=32446897166L
    $evidence.Environment.protection_rules[0]|Add-Member -NotePropertyName id -NotePropertyValue 78576107L
    $evidence.Environment.protection_rules[1]|Add-Member -NotePropertyName id -NotePropertyValue 78576119L
    $evidence.Branches.branch_policies[0].id=73065286L
    $evidence.Approvals[0].environments[0].id=32446897166L
    $evidence.Run|Add-Member -NotePropertyName display_title -NotePropertyValue ('Runner 0.7.18 retained receipt e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd')
    $readPaths=@(
        "$repo/actions/runs/1",
        "$repo/environments/cafe-web-runner-production",
        "$repo/environments/cafe-web-runner-production/deployment-branch-policies?per_page=100&page=1",
        "$repo/immutable-releases",
        "$repo/actions/runs/1/approvals",
        "$repo/branches/main"
    )
    $stub=New-Stub 200 '{}'
    try{
        $stub.Handler.Replies.Add($readPaths[0],($evidence.Run|ConvertTo-Json -Depth 20 -Compress))
        $stub.Handler.Replies.Add($readPaths[1],($evidence.Environment|ConvertTo-Json -Depth 20 -Compress))
        $stub.Handler.Replies.Add($readPaths[2],($evidence.Branches|ConvertTo-Json -Depth 20 -Compress))
        $stub.Handler.Replies.Add($readPaths[3],($evidence.ImmutablePolicy|ConvertTo-Json -Depth 20 -Compress))
        $stub.Handler.Replies.Add($readPaths[4],(ConvertTo-Json -InputObject $evidence.Approvals -Depth 20 -Compress))
        $stub.Handler.Replies.Add($readPaths[5],([pscustomobject]@{name='main';commit=[pscustomobject]@{sha=$source}}|ConvertTo-Json -Depth 20 -Compress))
        $gate=& $module {param($s,$c) Get-CafeRunnerProviderObservationWithClient $false 1 $s 'DO_NOT_LOG_SYNTHETIC_TOKEN' $c} $source $stub.Client
        if($gate.Status -cne 'DefaultOff' -or $gate.Authority -cne 'None' -or $stub.Handler.Calls){throw 'Default-off requested provider.'}
        $gate=& $module {param($s,$c) Get-CafeRunnerProviderObservationWithClient $true 1 $s 'DO_NOT_LOG_SYNTHETIC_TOKEN' $c} $source $stub.Client
        if($gate.Status -cne 'FreshProviderProtectionObserved' -or $gate.Authority -cne 'None' -or -not $gate.SupportedFieldsObserved -or
           $stub.Handler.Calls -ne 6 -or ($stub.Handler.Endpoints -join '|') -cne ($readPaths -join '|') -or
           $stub.Handler.Method -cne 'GET' -or $stub.Handler.ApiVersion -cne '2022-11-28' -or $null -ne $stub.Handler.Bytes -or
           $stub.Handler.Scheme -cne 'Bearer'){throw 'Fixed fresh provider observation differed.'}
        $evidence.Environment.can_admins_bypass='false'
        $stub.Handler.Replies[$readPaths[1]]=($evidence.Environment|ConvertTo-Json -Depth 20 -Compress)
        $gate=& $module {param($s,$c) Get-CafeRunnerProviderObservationWithClient $true 1 $s 'DO_NOT_LOG_SYNTHETIC_TOKEN' $c} $source $stub.Client
        if($gate.Status -cne 'ProviderEvidenceRefused' -or $gate.Authority -cne 'None'){throw 'Untyped false provider accepted.'}
        $evidence.Environment.can_admins_bypass=$false
        $stub.Handler.Replies[$readPaths[1]]=($evidence.Environment|ConvertTo-Json -Depth 20 -Compress)
        $stub.Handler.Replies[$readPaths[5]]='{"name":"main","commit":{"sha":"0000000000000000000000000000000000000000"}}'
        $gate=& $module {param($s,$c) Get-CafeRunnerProviderObservationWithClient $true 1 $s 'DO_NOT_LOG_SYNTHETIC_TOKEN' $c} $source $stub.Client
        if($gate.Status -cne 'ProviderEvidenceRefused' -or $gate.Authority -cne 'None'){throw 'Changed main accepted.'}
        $stub.Handler.Status=302
        $gate=& $module {param($s,$c) Get-CafeRunnerProviderObservationWithClient $true 1 $s 'DO_NOT_LOG_SYNTHETIC_TOKEN' $c} $source $stub.Client
        if($gate.Status -cne 'ProviderEvidenceRefused' -or $gate.Authority -cne 'None'){throw 'Provider redirect accepted.'}
    }finally{$stub.Client.Dispose()}

    # The exact fixed protected entry remains refused in the local test.
    Assert-Refusal { & $module {param($b) Invoke-CafeRunner018ProtectedTransaction $b 1 ('b'*40) 'POLICY_FIXTURE' 'RELEASE_FIXTURE'} $heldBundle } 'Runner protected exact publication route refused.'
    # Complete native transaction sequence on a private no-socket scripted
    # handler. Fixture replaces only .17 prior pins with synthetic bytes;
    # no actual policy, candidate or provider is manufactured.
    $fixtureOld=[ordered]@{};$fixtureOldData=@{}
    $fixtureId=998001L;$counter=980001L
    foreach($name in @('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')){
        $data=$utf8.GetBytes('synthetic-retained-baseline-'+$name)
        $hash=& $module {param($b) Get-CafeRunnerReviewSha256 $b} $data
        $fixtureOld[$name]=@{Id=$counter;Size=$data.Length;Hash=$hash}
        $fixtureOldData[$name]=$data;$counter++
    }
    $actualPrior=& $module {$script:Runner017Pins}
    & $module {param($p) $script:Runner017Pins=$p} $fixtureOld
    $priorTag='cafelauncher-web-runner-v0.7.17';$targetTag='cafelauncher-web-runner-v0.7.18'
    $priorSource='ab9a8f1d65330ae1410cf35f1e9fbe21d5fbcc86';$targetSource='2df77962b8e6b7b1b349ca9014953e39a7f3c773'
    $policyBearer='POLICY_FIXTURE';$releaseBearer='RELEASE_FIXTURE'
    function Add-Sequence($Handler,[string]$Method,[string]$Path,[string]$Bearer,[int]$Status,$Body,[string]$Location=''){
        $step=[CafeRunnerSequenceStep]::new();$step.Method=$Method
        $step.Endpoint=if($Path.StartsWith('https://')){$Path}else{"$repo/$Path"}
        $step.Bearer=if($Bearer){$Bearer}else{$null};$step.Status=$Status
        if($Body -is [byte[]]){$step.Body=$Body}
        elseif($null -ne $Body){$step.Body=$utf8.GetBytes((ConvertTo-Json -InputObject $Body -Depth 20 -Compress))}
        if($Location){$step.Location=$Location}
        $Handler.Queue.Enqueue($step)
    }
    function New-ReleaseFixture([long]$Id,[string]$Tag,[string]$Source,[bool]$Draft,$Pins){
        $assetRows=@(foreach($name in $Pins.Keys){$r=$Pins[$name];[pscustomobject]@{id=$r.Id;name=$name;size=$r.Size;digest=('sha256:'+$r.Hash);state='uploaded'}})
        return [pscustomobject]@{id=$Id;tag_name=$Tag;target_commitish=$Source;draft=$Draft;immutable=(-not $Draft);prerelease=$false;published_at=$(if($Draft){$null}elseif($Tag -ceq $priorTag){'2026-12-26T21:06:12Z'}else{'2026-12-28T20:00:00Z'});assets=$assetRows}
    }
    function Add-TagStep($Handler,[string]$Tag,[string]$Source){
        Add-Sequence $Handler 'GET' "git/ref/tags/$Tag" $releaseBearer 200 ([pscustomobject]@{ref="refs/tags/$Tag";object=[pscustomobject]@{type='commit';sha=$Source}})
    }
    function Add-Latest017($Handler){
        Add-Sequence $Handler 'GET' 'releases/latest' $releaseBearer 200 (New-ReleaseFixture 498859513L $priorTag $priorSource $false $fixtureOld)
        Add-TagStep $Handler $priorTag $priorSource
    }
    function Add-Inventory($Handler,[long]$Id){
        $inventory=@([pscustomobject]@{id=498859513L;tag_name=$priorTag})
        if($Id){$inventory+=@([pscustomobject]@{id=$Id;tag_name=$targetTag})}
        # Exercise exact multi-page READ sequencing in the complete native
        # mutation fixture too, including empty tail prefetch and closing head.
        for($i=0;$inventory.Count -lt 10;$i++){$inventory+=@([pscustomobject]@{id=800000L+$i;tag_name="fixture-unrelated-$i"})}
        for($page=1;$page -le 5;$page++){
            $rows=@(for($i=4*($page-1);$i -lt [Math]::Min(4*$page,$inventory.Count);$i++){$inventory[$i]})
            Add-Sequence $Handler 'GET' "releases?per_page=4&page=$page" $releaseBearer 200 $rows
        }
        Add-Sequence $Handler 'GET' 'releases?per_page=4&page=1' $releaseBearer 200 @($inventory[0..3])
    }
    # Actual HTTP-message async overlap on a deterministic fake transport;
    # 88 rows/22 full pages matches the observed current release inventory. Never a socket,
    # policy change, deployment or production benchmark.
    function New-InventoryMatrixFixture([int]$RequestPages,[int]$RealRows,[string]$Fault='',[int]$Delay=0,[switch]$CloseHead) {
        $h=[CafeRunnerSequenceHandler]::new()
        for($page=1;$page -le $RequestPages;$page++){
            $rows=@(for($i=4*($page-1);$i -lt [Math]::Min(4*$page,$RealRows);$i++){
                [pscustomobject]@{id=1000L+$i;tag_name=$(if($i -eq $RealRows-1){$targetTag}else{"fixture-release-$i"})}
            })
            if($Fault -ceq 'Duplicate' -and $page -eq 3){$rows[0].id=1000L}
            if($Fault -ceq 'Contradiction' -and $page -eq 4){$rows=@([pscustomobject]@{id=1999L;tag_name='late-conflicting-row'})}
            if($Fault -ceq 'MissingTarget' -and $page -eq 3){$rows[-1].tag_name='fixture-unrelated'}
            if($Fault -ceq 'TargetWrongId' -and $page -eq 3){$rows[-1].id=9988L}
            if($Fault -ceq 'CaseCollision' -and $page -eq 3){$rows=$utf8.GetBytes('[{"id":1100,"ID":1100,"tag_name":"conflicting"}]')}
            if($Fault -ceq 'Oversize' -and $page -eq 3){$rows=$utf8.GetBytes(' '*65537)}
            $status=if($Fault -ceq 'Fail' -and $page -eq 3){500}else{200}
            Add-Sequence $h 'GET' "releases?per_page=4&page=$page" $releaseBearer $status $rows
            $step=@($h.Queue)[-1]
            $step.DelayMilliseconds=if($Delay -gt 0 -and $page%2 -eq 0){$Delay+20}else{$Delay}
            if($Fault -ceq 'MalformedPagination' -and $page -eq 3){$step.Link='<https://api.github.com/example>; rel="next"'}
        }
        if($CloseHead){
            $headRows=@(for($i=0;$i -lt 4;$i++){[pscustomobject]@{id=1000L+$i;tag_name="fixture-release-$i"}})
            if($Fault -ceq 'HeadChanged'){$headRows[0].tag_name='changed-release'}
            Add-Sequence $h 'GET' 'releases?per_page=4&page=1' $releaseBearer 200 $headRows
            $step=@($h.Queue)[-1];$step.DelayMilliseconds=$Delay
        }
        return $h
    }
    $inventoryDelay=100
    $baselineHandler=New-InventoryMatrixFixture 23 88 '' $inventoryDelay
    $c=[Net.Http.HttpClient]::new($baselineHandler,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
    try {
        $sw=[Diagnostics.Stopwatch]::StartNew()
        for($page=1;$page -le 23;$page++){
            $reply=& $module {param($p,$t,$c) Get-CafeRunnerReleaseReply "releases?per_page=4&page=$p" $t $c} $page $releaseBearer $c
            if($reply.HasNext -ne ($page -lt 23)){throw 'Sequential baseline pagination differs.'}
        }
        $sequentialMs=$sw.ElapsedMilliseconds
        if($baselineHandler.Peak -ne 1 -or $baselineHandler.Pending -ne 0 -or $baselineHandler.Queue.Count -ne 0){throw 'Sequential baseline not exact.'}
    }finally{$c.Dispose();$baselineHandler.Dispose()}
    $batchHandler=New-InventoryMatrixFixture 25 88 '' $inventoryDelay -CloseHead
    $c=[Net.Http.HttpClient]::new($batchHandler,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
    try {
        $sw=[Diagnostics.Stopwatch]::StartNew()
        $state=& $module {param($t,$c) Get-CafeRunnerInventoryState 1087L $t $c} $releaseBearer $c
        $parallelMs=$sw.ElapsedMilliseconds
        if($state -cne 'Exact' -or $batchHandler.Calls -ne 26 -or $batchHandler.Writes -ne 0 -or $batchHandler.Pending -ne 0 -or
           $batchHandler.Queue.Count -ne 0 -or $batchHandler.Mismatch -or $batchHandler.Peak -ne 4){throw 'Concurrent exact inventory did not fully drain and preserve identity.'}
        Write-Host ('Read-only 88-row/22-full-page synthetic inventory: sequential '+$sequentialMs+'ms; bounded batch '+$parallelMs+'ms; four concurrent GETs, zero writes.')
    }finally{$c.Dispose();$batchHandler.Dispose()}
    foreach($fault in @('Duplicate','Contradiction','TargetWrongId','CaseCollision','Oversize','Fail','MalformedPagination','HeadChanged')){
        $close=$fault -cin @('TargetWrongId','HeadChanged')
        $h=New-InventoryMatrixFixture 5 10 $fault 5 -CloseHead:$close
        $c=[Net.Http.HttpClient]::new($h,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
        try{
            $expected=if($fault -ceq 'Duplicate'){'Runner release inventory duplicate id.'}
                elseif($fault -ceq 'Contradiction'){'Runner release inventory ambiguous.'}
                elseif($fault -ceq 'TargetWrongId'){'Runner release destination occupied or ambiguous.'}
                elseif($fault -ceq 'HeadChanged'){'Runner release inventory head changed.'}
                else{'Runner exact authenticated release read refused.'}
            Assert-Refusal {& $module {param($t,$c) Get-CafeRunnerInventoryState 1009L $t $c} $releaseBearer $c} $expected
            if($h.Writes -ne 0 -or $h.Pending -ne 0 -or $h.Queue.Count -ne 0 -or $h.Mismatch){throw 'Refused inventory left in-flight reads or mutated.'}
        }finally{$c.Dispose();$h.Dispose()}
    }
    $h=New-InventoryMatrixFixture 5 10 'MissingTarget'
    $c=[Net.Http.HttpClient]::new($h,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
    try{
        # Missing expected ID is allowed only when the entire closed inventory
        # does not contain that ID or a target tag. This case changes the tag,
        # so it is exact-destination-changed, not silently accepted as absent.
        Assert-Refusal {& $module {param($t,$c) Get-CafeRunnerInventoryState 1009L $t $c} $releaseBearer $c} 'Runner exact destination changed.'
        if($h.Writes -ne 0 -or $h.Queue.Count -ne 0 -or $h.Mismatch){throw 'Changed destination inventory did not fully drain.'}
    }finally{$c.Dispose();$h.Dispose()}
    foreach($id in @(0L,1998L)){
        $h=New-InventoryMatrixFixture 5 10 'MissingTarget' -CloseHead
        $c=[Net.Http.HttpClient]::new($h,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
        try{
            $state=& $module {param($id,$t,$c) Get-CafeRunnerInventoryState $id $t $c} $id $releaseBearer $c
            $expected=if($id -eq 0L){'Exact'}else{'MissingExpected'}
            if($state -cne $expected -or $h.Writes -ne 0 -or $h.Queue.Count -ne 0 -or $h.Mismatch){throw 'Closed absent-target inventory differs.'}
        }finally{$c.Dispose();$h.Dispose()}
    }
    $h=New-InventoryMatrixFixture 100 400
    $c=[Net.Http.HttpClient]::new($h,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
    try{
        Assert-Refusal {& $module {param($t,$c) Get-CafeRunnerInventoryState 1399L $t $c} $releaseBearer $c} 'Runner release inventory exceeded bounded pagination.'
        if($h.Calls -ne 100 -or $h.Writes -ne 0 -or $h.Queue.Count -ne 0 -or $h.Mismatch){throw 'Inventory exceeded original 100-page limit.'}
    }finally{$c.Dispose();$h.Dispose()}
    function Add-Gate($Handler){
        Add-Sequence $Handler 'GET' 'actions/runs/1' $policyBearer 200 $evidence.Run
        Add-Sequence $Handler 'GET' 'environments/cafe-web-runner-production' $policyBearer 200 $evidence.Environment
        Add-Sequence $Handler 'GET' 'environments/cafe-web-runner-production/deployment-branch-policies?per_page=100&page=1' $policyBearer 200 $evidence.Branches
        Add-Sequence $Handler 'GET' 'immutable-releases' $policyBearer 200 $evidence.ImmutablePolicy
        Add-Sequence $Handler 'GET' 'actions/runs/1/approvals' $policyBearer 200 $evidence.Approvals
        Add-Sequence $Handler 'GET' 'branches/main' $policyBearer 200 ([pscustomobject]@{name='main';commit=[pscustomobject]@{sha=$source}})
    }
    function Add-DraftRead($Handler,$Pins,[bool]$Draft=$true){
        $row=New-ReleaseFixture $fixtureId $targetTag $targetSource $Draft $Pins
        if($fixtureId -eq 501645908L){
            $row|Add-Member -NotePropertyName author -NotePropertyValue ([pscustomobject]@{id=41898282L;login='github-actions[bot]'})
            $row|Add-Member -NotePropertyName created_at -NotePropertyValue '2026-12-27T18:47:25Z'
            $row|Add-Member -NotePropertyName name -NotePropertyValue 'CafeLauncher Web Runner v0.7.18'
        }
        Add-Sequence $Handler 'GET' "releases/$fixtureId" $releaseBearer 200 $row
    }
    function Add-ContinuationHistoryFixture($Handler){
        $oldSource='cfcaed314b24f11dd67ec779273ef57afad10a2d'
        $oldRun=[pscustomobject]@{id=52413818344L;workflow_id=472101500L;run_attempt=1;display_title=$evidence.Run.display_title;head_sha=$oldSource;head_branch='main';path='.github/workflows/web-runner-retained-publish.yml';event='workflow_dispatch';status='completed';conclusion='failure';created_at='2026-12-29T00:05:11Z';updated_at='2026-12-29T00:06:44Z';repository=$evidence.Run.repository;head_repository=$evidence.Run.head_repository;actor=$evidence.Run.actor;triggering_actor=$evidence.Run.triggering_actor}
        $steps=@();$names=@('Set up job','Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1','Acquire and hold exact retained proof, independently verify and run protected transaction','Post Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1','Complete job');$numbers=@(1,2,3,6,7)
        for($i=0;$i -lt $names.Count;$i++){$steps+=@([pscustomobject]@{name=$names[$i];number=$numbers[$i];status='completed';conclusion=$(if($i -eq 2){'failure'}else{'success'})})}
        $job=[pscustomobject]@{id=162132193494L;run_id=52413818344L;run_attempt=1;head_sha=$oldSource;name='publish';status='completed';conclusion='failure';steps=$steps}
        Add-Sequence $Handler 'GET' 'actions/runs/52413818344' $policyBearer 200 $oldRun
        Add-Sequence $Handler 'GET' 'actions/runs/52413818344/jobs?filter=all&per_page=100' $policyBearer 200 ([pscustomobject]@{total_count=1;jobs=@($job)})
        Add-Sequence $Handler 'GET' 'actions/runs/52413818344/approvals' $policyBearer 200 $evidence.Approvals
    }
    function New-TransactionFixture([switch]$Continuation){
        $handler=[CafeRunnerSequenceHandler]::new();$newPins=[ordered]@{}
        if($Continuation){Add-ContinuationHistoryFixture $handler}
        Add-Latest017 $handler
        foreach($name in $fixtureOld.Keys){$p=$fixtureOld[$name];Add-Sequence $handler 'GET' "releases/assets/$($p.Id)" $releaseBearer 200 $fixtureOldData[$name]}
        if($Continuation){
            Add-TagStep $handler $targetTag $targetSource
            Add-DraftRead $handler $newPins;Add-Inventory $handler $fixtureId
        }else{
            Add-Sequence $handler 'GET' "releases/tags/$targetTag" $releaseBearer 404 $null
            Add-Sequence $handler 'GET' "git/ref/tags/$targetTag" $releaseBearer 404 $null
            Add-Inventory $handler 0;Add-Gate $handler
            Add-Sequence $handler 'POST' 'git/refs' $releaseBearer 201 ([pscustomobject]@{ref="refs/tags/$targetTag";object=[pscustomobject]@{type='commit';sha=$targetSource}})
            Add-TagStep $handler $targetTag $targetSource;Add-Latest017 $handler
            Add-Sequence $handler 'GET' "releases/tags/$targetTag" $releaseBearer 404 $null
            Add-Inventory $handler 0;Add-Gate $handler
            Add-Sequence $handler 'POST' 'releases' $releaseBearer 201 (New-ReleaseFixture $fixtureId $targetTag $targetSource $true $newPins)
            Add-DraftRead $handler $newPins;Add-Inventory $handler $fixtureId
        }
        $assetId=999001L
        foreach($name in @('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')){
            Add-Latest017 $handler;Add-TagStep $handler $targetTag $targetSource
            Add-Inventory $handler $fixtureId;Add-DraftRead $handler $newPins;Add-Gate $handler
            $file=$heldBundle.Files[$name]
            $asset=[pscustomobject]@{id=$assetId;name=$name;size=$file.Size;digest=('sha256:'+$file.Hash);state='uploaded'}
            Add-Sequence $handler 'POST' "https://uploads.github.com/repos/fabjoncela/Cs-script/releases/$fixtureId/assets?name=$name" $releaseBearer 201 $asset
            $newPins[$name]=@{Id=$assetId;Size=$file.Size;Hash=$file.Hash}
            Add-DraftRead $handler $newPins
            $raw=[IO.File]::ReadAllBytes($file.Stream.Name)
            $signed="https://release-assets.githubusercontent.com/fixture/$assetId"
            Add-Sequence $handler 'GET' "releases/assets/$assetId" $releaseBearer 302 $null $signed
            Add-Sequence $handler 'GET' $signed $null 200 $raw
            $assetId++
        }
        Add-Latest017 $handler;Add-TagStep $handler $targetTag $targetSource;Add-Inventory $handler $fixtureId;Add-DraftRead $handler $newPins;Add-Gate $handler
        $published=New-ReleaseFixture $fixtureId $targetTag $targetSource $false $newPins
        Add-Sequence $handler 'PATCH' "releases/$fixtureId" $releaseBearer 200 $published
        Add-DraftRead $handler $newPins $false
        foreach($name in $newPins.Keys){$p=$newPins[$name];Add-Sequence $handler 'GET' "releases/assets/$($p.Id)" $releaseBearer 200 ([IO.File]::ReadAllBytes($heldBundle.Files[$name].Stream.Name))}
        Add-TagStep $handler $targetTag $targetSource;Add-Latest017 $handler;Add-Inventory $handler $fixtureId;Add-Gate $handler
        Add-Sequence $handler 'PATCH' "releases/$fixtureId" $releaseBearer 200 $published
        Add-Sequence $handler 'GET' 'releases/latest' $releaseBearer 200 $published
        Add-TagStep $handler $targetTag $targetSource
        Add-Sequence $handler 'GET' 'releases/498859513' $releaseBearer 200 (New-ReleaseFixture 498859513L $priorTag $priorSource $false $fixtureOld)
        foreach($name in $newPins.Keys){$p=$newPins[$name];Add-Sequence $handler 'GET' "releases/assets/$($p.Id)" $releaseBearer 200 ([IO.File]::ReadAllBytes($heldBundle.Files[$name].Stream.Name))}
        return $handler
    }
    try{
        $handler=New-TransactionFixture
        $c=[Net.Http.HttpClient]::new($handler,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
        $assetClient=[Net.Http.HttpClient]::new($handler,$false);$assetClient.Timeout=[TimeSpan]::FromSeconds(60);$assetClient.MaxResponseContentBufferSize=4MB
        try{
            $result=& $module {param($b,$s,$p,$w,$c,$a) Invoke-CafeRunner018TransactionWithClients $b 1 $s $p $w $c $a} $heldBundle $source $policyBearer $releaseBearer $c $assetClient
            if($result.Status -cne 'ImmutableRunnerLatestReadbackVerified' -or $result.ReleaseId -ne $fixtureId -or $handler.Queue.Count -ne 0 -or $handler.Writes -ne 7 -or $handler.Mismatch){throw 'Exact scripted transaction sequence differs.'}
        }catch{Write-Host ('Fixture progress Calls='+$handler.Calls+' Writes='+$handler.Writes+' Mismatch='+$handler.Mismatch);throw}finally{$c.Dispose();$assetClient.Dispose();$handler.Dispose()}
        $handler=New-TransactionFixture
        # Fail closed before the first write by altering the fixed protected
        # provider environment response to a positive bypass value.
        foreach($step in $handler.Queue){if($step.Endpoint -ceq "$repo/environments/cafe-web-runner-production"){$step.Body=$utf8.GetBytes(($evidence.Environment|ConvertTo-Json -Depth 20 -Compress).Replace('"can_admins_bypass":false','"can_admins_bypass":true'));break}}
        $c=[Net.Http.HttpClient]::new($handler,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
        $assetClient=[Net.Http.HttpClient]::new($handler,$false);$assetClient.Timeout=[TimeSpan]::FromSeconds(60);$assetClient.MaxResponseContentBufferSize=4MB
        try{
            Assert-Refusal {& $module {param($b,$s,$p,$w,$c,$a) Invoke-CafeRunner018TransactionWithClients $b 1 $s $p $w $c $a} $heldBundle $source $policyBearer $releaseBearer $c $assetClient} 'Runner actual protected provider evidence refused.'
            if($handler.Writes -ne 0 -or $handler.Mismatch){throw 'Provider refusal performed a mutation.'}
        }finally{$c.Dispose();$assetClient.Dispose();$handler.Dispose()}
        $handler=New-TransactionFixture
        foreach($step in $handler.Queue){if($step.Method -ceq 'POST' -and $step.Endpoint -ceq "$repo/git/refs"){$step.Status=500;break}}
        $c=[Net.Http.HttpClient]::new($handler,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
        $assetClient=[Net.Http.HttpClient]::new($handler,$false);$assetClient.Timeout=[TimeSpan]::FromSeconds(60);$assetClient.MaxResponseContentBufferSize=4MB
        try{
            Assert-Refusal {& $module {param($b,$s,$p,$w,$c,$a) Invoke-CafeRunner018TransactionWithClients $b 1 $s $p $w $c $a} $heldBundle $source $policyBearer $releaseBearer $c $assetClient} 'Exact Runner review mutation refused (HTTP 500); inspect before any new operation.'
            if($handler.Writes -ne 1 -or $handler.Mismatch){throw 'Uncertain write retried or continued.'}
        }finally{$c.Dispose();$assetClient.Dispose();$handler.Dispose()}
        $handler=New-TransactionFixture
        foreach($step in $handler.Queue){if($step.Endpoint -clike 'https://release-assets.githubusercontent.com/fixture/*'){$step.Body=[byte[]]@(1,2,3);break}}
        $c=[Net.Http.HttpClient]::new($handler,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
        $assetClient=[Net.Http.HttpClient]::new($handler,$false);$assetClient.Timeout=[TimeSpan]::FromSeconds(60);$assetClient.MaxResponseContentBufferSize=4MB
        try{
            Assert-Refusal {& $module {param($b,$s,$p,$w,$c,$a) Invoke-CafeRunner018TransactionWithClients $b 1 $s $p $w $c $a} $heldBundle $source $policyBearer $releaseBearer $c $assetClient} 'Runner numeric asset byte readback refused.'
            if($handler.Writes -ne 3 -or $handler.Mismatch){throw 'Asset byte refusal continued or repeated a mutation.'}
        }finally{$c.Dispose();$assetClient.Dispose();$handler.Dispose()}
        # Exact fixed historical draft continuation: never create a tag/draft,
        # require actual fresh current gate, and permit exactly 3 uploads/2 PATCH.
        $fixtureId=501645908L
        foreach($fault in @('None','WrongHistory','WrongDraft','Nonempty','DuplicateThenClean','PersistentDuplicate','UnknownHistory','FreshReviewMissing','UncertainUpload')){
            $handler=New-TransactionFixture -Continuation
            $expect='';$writes=0
            switch($fault){
                'WrongHistory' {$handler.Queue.ToArray()[0].Body=$utf8.GetBytes(([Text.Encoding]::UTF8.GetString($handler.Queue.ToArray()[0].Body)).Replace('"run_attempt":1','"run_attempt":2'));$expect='Runner prior exact failed continuation history refused.'}
                'UnknownHistory' {$handler.Queue.ToArray()[0].Status=404;$expect='Runner exact authenticated provider GET refused.'}
                'WrongDraft' {foreach($step in $handler.Queue){if($step.Endpoint -ceq "$repo/releases/$fixtureId"){$step.Body=$utf8.GetBytes(([Text.Encoding]::UTF8.GetString($step.Body)).Replace('501645908','501645909'));break}};$expect='Runner exact release row differs.'}
                'Nonempty' {foreach($step in $handler.Queue){if($step.Endpoint -ceq "$repo/releases/$fixtureId"){$step.Body=$utf8.GetBytes(([Text.Encoding]::UTF8.GetString($step.Body)).Replace('"assets":[]','"assets":[{"id":91}]'));break}};$expect='Runner exact release row differs.'}
                'FreshReviewMissing' {foreach($step in $handler.Queue){if($step.Endpoint -ceq "$repo/actions/runs/1/approvals"){$step.Body=$utf8.GetBytes('[]');break}};$expect='Runner actual protected provider evidence refused.'}
                'UncertainUpload' {foreach($step in $handler.Queue){if($step.Method -ceq 'POST'){$step.Status=500;break}};$expect='Exact Runner review mutation refused (HTTP 500); inspect before any new operation.';$writes=1}
                {$_ -cin @('DuplicateThenClean','PersistentDuplicate')} {
                    # Corrupt the first pagination cohort's second page by
                    # duplicating a head row, then optionally supply a complete
                    # clean sequential 3-page snapshot with closing head.
                    $original=$handler.Queue.ToArray();$handler.Queue.Clear();$first=-1
                    for($q=0;$q -lt $original.Count;$q++){if($original[$q].Endpoint -ceq "$repo/releases?per_page=4&page=1"){$first=$q;break}}
                    if($first -lt 0){throw 'Continuation inventory fixture missing.'}
                    for($q=0;$q -lt $first;$q++){$handler.Queue.Enqueue($original[$q])}
                    $headRaw=[Text.Encoding]::UTF8.GetString($original[$first].Body);$head=$headRaw|ConvertFrom-Json
                    $pageRaw=[Text.Encoding]::UTF8.GetString($original[$first+1].Body);$pageRows=$pageRaw|ConvertFrom-Json;$pageRows[0].id=$head[0].id
                    $original[$first+1].Body=$utf8.GetBytes((ConvertTo-Json -InputObject @($pageRows) -Depth 20 -Compress))
                    for($q=$first;$q -le $first+4;$q++){$handler.Queue.Enqueue($original[$q])}
                    # Preserve exact original head and generate a complete
                    # replacement sequence; the ambiguous first is discarded.
                    $inventory=@([pscustomobject]@{id=498859513L;tag_name=$priorTag},[pscustomobject]@{id=$fixtureId;tag_name=$targetTag})
                    for($q=0;$inventory.Count -lt 10;$q++){$inventory+=@([pscustomobject]@{id=800000L+$q;tag_name="fixture-unrelated-$q"})}
                    for($page=1;$page -le 3;$page++){
                        $arr=@(for($q=4*($page-1);$q -lt [Math]::Min(4*$page,$inventory.Count);$q++){$inventory[$q]})
                        if($fault -ceq 'PersistentDuplicate' -and $page -eq 2){$arr[0]=[pscustomobject]@{id=498859513L;tag_name=$priorTag}}
                        Add-Sequence $handler 'GET' "releases?per_page=4&page=$page" $releaseBearer 200 $arr
                        if($fault -ceq 'PersistentDuplicate' -and $page -eq 2){break}
                    }
                    if($fault -ceq 'PersistentDuplicate'){$expect='Runner release inventory duplicate id.'}
                    else{Add-Sequence $handler 'GET' 'releases?per_page=4&page=1' $releaseBearer 200 @($inventory[0..3]);for($q=$first+6;$q -lt $original.Count;$q++){$handler.Queue.Enqueue($original[$q])}}
                }
            }
            $c=[Net.Http.HttpClient]::new($handler,$false);$c.Timeout=[TimeSpan]::FromSeconds(60);$c.MaxResponseContentBufferSize=65536
            $assetClient=[Net.Http.HttpClient]::new($handler,$false);$assetClient.Timeout=[TimeSpan]::FromSeconds(60);$assetClient.MaxResponseContentBufferSize=4MB
            try{
                if($expect){Assert-Refusal {& $module {param($b,$s,$p,$w,$c,$a) Invoke-CafeRunner018TransactionWithClients $b 1 $s $p $w $c $a '52413818344'} $heldBundle $source $policyBearer $releaseBearer $c $assetClient} $expect
                    if($handler.Writes -ne $writes -or $handler.Mismatch -or $handler.Pending){throw 'Continuation refusal mutated or replayed.'}}
                else{$result=& $module {param($b,$s,$p,$w,$c,$a) Invoke-CafeRunner018TransactionWithClients $b 1 $s $p $w $c $a '52413818344'} $heldBundle $source $policyBearer $releaseBearer $c $assetClient
                    if($result.Status -cne 'ImmutableRunnerLatestReadbackVerified' -or $result.ReleaseId -ne $fixtureId -or $handler.Writes -ne 5 -or $handler.Queue.Count -ne 0 -or $handler.Mismatch -or $handler.Pending){throw 'Exact continuation sequence differs.'}}
            }catch{Write-Host ('Continuation fixture '+$fault+' Calls='+$handler.Calls+' Writes='+$handler.Writes+' Mismatch='+$handler.Mismatch);throw}finally{$c.Dispose();$assetClient.Dispose();$handler.Dispose()}
        }
        Write-Host 'PASS: exact empty-draft continuation with current owner review gate; five fixed writes only, no create/delete; one fresh sequential snapshot on raced duplicates; persistent ambiguity and wrong history/draft refused without mutation.'
    }finally{& $module {param($p) $script:Runner017Pins=$p} $actualPrior}
    'PASS: disarmed native exact held bundle, proof argv, numeric mutations, no redirect/retry, strict reply and default-off no-authority gate.'
}finally{
    if($heldBundle){foreach($file in $heldBundle.Files.Values){$file.Stream.Dispose()}}
    if(Test-Path -LiteralPath $root){
        $resolved=(Resolve-Path -LiteralPath $root -ErrorAction Stop).ProviderPath
        if($resolved -cne [IO.Path]::GetFullPath($root) -or ([IO.File]::GetAttributes($root) -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected fixture cleanup path.'}
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
