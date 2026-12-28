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
    'PASS: disarmed native exact held bundle, proof argv, numeric mutations, no redirect/retry, strict reply and default-off no-authority gate.'
}finally{
    if($heldBundle){foreach($file in $heldBundle.Files.Values){$file.Stream.Dispose()}}
    if(Test-Path -LiteralPath $root){
        $resolved=(Resolve-Path -LiteralPath $root -ErrorAction Stop).ProviderPath
        if($resolved -cne [IO.Path]::GetFullPath($root) -or ([IO.File]::GetAttributes($root) -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected fixture cleanup path.'}
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
