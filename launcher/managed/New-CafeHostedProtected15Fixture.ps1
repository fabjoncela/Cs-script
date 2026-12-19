#Requires -Version 5.1
# Read-only acquisition and independently pinned reconstruction for disposable .15 CI.
param([Parameter(Mandatory)][string]$StageRoot,[switch]$PortableProofBuild)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:RUNNER_OS -cne 'Windows' -or -not $env:GH_TOKEN){
    throw 'Protected candidate acceptance is limited to the approved disposable workflow.'
}
if($PortableProofBuild){
    Import-Module (Join-Path $PSScriptRoot 'CafePortableProofPlan.psm1') -Force
    $review=@{Repository=$env:GITHUB_REPOSITORY;EventName=$env:GITHUB_EVENT_NAME;Ref=$env:GITHUB_REF;
        WorkflowRef=$env:GITHUB_WORKFLOW_REF;Commit=$env:GITHUB_SHA;WorkflowCommit=$env:GITHUB_WORKFLOW_SHA;
        ReviewedCommit=$env:PORTABLE_REVIEWED_COMMIT;ApprovedSeedSha256=$env:PORTABLE_APPROVED_SEED_SHA256;
        ApprovedTargetSha256=$env:PORTABLE_APPROVED_TARGET_SHA256;Confirmation=$env:PORTABLE_PROOF_CONFIRMATION}
    if(-not (Confirm-CafePortableProofGate @review)){throw 'Portable proof approval was not granted.'}
    $checkout=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
    if((& git -C $checkout rev-parse HEAD) -cne $env:GITHUB_SHA -or $LASTEXITCODE){throw 'Proof workflow checkout does not match the independently approved commit.'}
    $expectedParent=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path
    $expectedName='\ACafePortableProof-[a-f0-9]{32}\z'
}else{
    if($env:GITHUB_EVENT_NAME -cne 'pull_request' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
       $env:GITHUB_HEAD_REF -cne 'dot/review-cafe-hosted-acceptance-14' -or $env:CAFE_TEST_CASE -cnotin @('protected15','public15') -or
       $env:TEST_INSTALL_AUTHORIZED -cne 'true'){
        throw 'Protected candidate acceptance is limited to the approved disposable workflow.'
    }
    $expectedParent=[Environment]::GetFolderPath('CommonDocuments')
    $expectedName='\ACafeInstallerAcceptance-[a-f0-9]{32}\z'
}
$StageRoot=(Resolve-Path -LiteralPath $StageRoot).Path
if([IO.Path]::GetDirectoryName($StageRoot) -ine $expectedParent -or [IO.Path]::GetFileName($StageRoot) -cnotmatch $expectedName){
    throw 'Unexpected protected setup or portable proof stage.'
}
for($p=$StageRoot;$p;$p=[IO.Path]::GetDirectoryName($p)){
    if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected acceptance stage.'}
}
$source='730608bdbe2d1ca97a13f8819d8ac55f1a579d5f'
$seedCommit='dc3ef21416c18254dc38d5bbb0f50765f026b6a5'
$generatorCommit='dae233fb3bd0438bb3e8d1ee6ff1b59e4b9c97ef'
$seedSource=Join-Path $env:GITHUB_WORKSPACE 'protected15-seed'
$generatorSource=Join-Path $env:GITHUB_WORKSPACE 'protected15-generator'
foreach($src in @(@($seedSource,$seedCommit),@($generatorSource,$generatorCommit))){
    if((& git -C $src[0] rev-parse HEAD) -cne $src[1] -or $LASTEXITCODE){throw 'Pinned portable source not checked out.'}
}
$apiBase='https://api.github.com/repos/fabjoncela/Cs-script'
$safeHeaders=@{Accept='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28'}
$authHeaders=$safeHeaders.Clone()
$authHeaders.Authorization='Bearer '+$env:GH_TOKEN
function Assert-ExactFile([string]$Path,[string]$Sha,[long]$Size){
    $r=Get-Item -LiteralPath $Path
    if($r.PSIsContainer -or $r.Length -ne $Size -or (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Sha){
        throw 'Received file failed its independent size or SHA-256 pin.'
    }
}
function Receive-ExactResource([uri]$Uri,[string]$Path,[long]$Size,[string]$Sha,[switch]$Authenticated){
    if($Uri.Scheme -cne 'https' -or $Uri.UserInfo -or ($Authenticated -and $Uri.Host -cne 'api.github.com') -or
       (-not $Authenticated -and $Uri.Host -cne 'github.com') -or $Size -lt 1 -or $Size -gt 128MB -or
       $Sha -cnotmatch '\A[a-f0-9]{64}\z' -or (Test-Path -LiteralPath $Path)){
        throw 'Invalid fixed test download.'
    }
    $cur=$Uri
    for($i=0;$i -le 3;$i++){
        $q=[Net.HttpWebRequest]::Create($cur)
        $q.Method='GET';$q.AllowAutoRedirect=$false;$q.Timeout=25000;$q.ReadWriteTimeout=25000
        $q.UserAgent='CafeDisposableAcceptance';$q.UseDefaultCredentials=$false
        $q.Accept='application/octet-stream'
        if($i -eq 0 -and $Authenticated){
            $q.Accept='application/vnd.github+json'
            $q.Headers['Authorization']=$authHeaders.Authorization
            $q.Headers['X-GitHub-Api-Version']='2022-11-28'
        }
        $resp=$null;$read=$null;$writer=$null
        try{
            try{$resp=$q.GetResponse()}catch [Net.WebException]{
                $failed=$_.Exception.Response
                if($failed){$status=[int]$failed.StatusCode;$failed.Dispose();throw ('Pinned resource network response HTTP '+$status+'.')}
                throw 'Pinned resource network request did not complete.'
            }
            $code=[int]$resp.StatusCode
            if($code -in @(301,302,303,307,308)){
                $next=[uri]::new($cur,[string]$resp.Headers['Location'])
                if($next.Scheme -cne 'https' -or -not $next.IsDefaultPort -or $next.UserInfo -or
                   ($next.Host -cnotin @('objects.githubusercontent.com','release-assets.githubusercontent.com','github-production-release-asset-2e65be.s3.amazonaws.com') -and
                    $next.Host -cnotmatch '\A[a-z0-9-]+\.blob\.core\.windows\.net\z')){
                    throw 'Unexpected GitHub binary redirect; credentials were not forwarded.'
                }
                $cur=$next
                continue
            }
            if($code -ne 200 -or ($resp.ContentLength -ge 0 -and $resp.ContentLength -ne $Size)){throw 'Unexpected binary download response.'}
            $writer=[IO.FileStream]::new($Path,'CreateNew','Write','None')
            $read=$resp.GetResponseStream()
            $buf=[byte[]]::new(65536)
            $clock=[Diagnostics.Stopwatch]::StartNew()
            $total=0L
            while(($n=$read.Read($buf,0,$buf.Length)) -gt 0){
                $total+=$n
                if($total -gt $Size -or $clock.Elapsed.TotalSeconds -gt 90){throw 'Bounded pinned resource download exceeded its limit.'}
                $writer.Write($buf,0,$n)
            }
            if($total -ne $Size){throw 'Incomplete pinned resource.'}
        }finally{
            if($writer){$writer.Dispose()};if($read){$read.Dispose()};if($resp){$resp.Dispose()}
        }
        Assert-ExactFile $Path $Sha $Size
        return
    }
    throw 'Too many pinned resource redirects.'
}
$specs=[ordered]@{
    Installer=@('CafeManagedSetup.exe','318ac02615cb84768575b193b709afce44bdedf99b42fb27f5eba9e00c5fdf2a',393728)
    Signer=@('setup-policy.json','d4de8a0a4d1bad1d6d0303a06cee6451a4cb437c5e77410d3bd915bf337726b5',693)
    Publisher=@('publisher-key.xml','150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba',583)
    Bridge=@('CafeManagedUpdateBridge.psm1','c2b99bb5c31f397dc2af05533d7600a4893bd5b3dd24bf7438380bcbac66ffcd',13979)
    Verifier=@('CafeManagedInstallerAttestation.psm1','95518958eed8b9d9503d7b1227b0dc137ed2ab17a8fa7789e4b1ec557c26ca73',7756)
    Gh=@('gh.exe','0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab',42445624)
    Root=@('trusted-root.jsonl','5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940',39441)
    Proof=@('setup-proof.jsonl','6afa4caaafeaa17170d73811b4d38d34d461f62b33e99a714f0ec9f770b39c7b',11869)
}
if($PortableProofBuild -or $env:CAFE_TEST_CASE -ceq 'public15'){
    $tag15='cafe-managed-setup-v2026.12.19.15'
    $rel15=Invoke-RestMethod -Uri "$apiBase/releases/tags/$tag15" -Headers $authHeaders -TimeoutSec 20
    $latest=Invoke-RestMethod -Uri "$apiBase/releases/latest" -Headers $authHeaders -TimeoutSec 20
    if($rel15.id -ne 489359041 -or $rel15.tag_name -cne $tag15 -or $rel15.immutable -isnot [bool] -or
       -not $rel15.immutable -or $rel15.draft -or -not $rel15.prerelease -or
       $latest.id -eq $rel15.id -or @($rel15.assets).Count -ne $specs.Count){
        throw 'The exact public immutable .15 non-Latest release is not independently verifiable.'
    }
    $ref15=(Invoke-RestMethod -Uri "$apiBase/git/ref/tags/$tag15" -Headers $authHeaders -TimeoutSec 20).object
    for($i=0;$i -lt 2 -and $ref15.type -ceq 'tag';$i++){
        if($ref15.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Untrusted .15 tag reference.'}
        $ref15=(Invoke-RestMethod -Uri "$apiBase/git/tags/$($ref15.sha)" -Headers $authHeaders -TimeoutSec 20).object
    }
    if($ref15.type -cne 'commit' -or $ref15.sha -cne $source){throw 'Public tag does not match the approved setup source.'}
    foreach($key in $specs.Keys){
        $name,$sha,$size=$specs[$key]
        $url='https://github.com/fabjoncela/Cs-script/releases/download/'+$tag15+'/'+$name
        $candidate=@($rel15.assets|Where-Object {$_.name -ceq $name})
        if($candidate.Count -ne 1 -or $candidate[0].digest -cne ('sha256:'+$sha) -or $candidate[0].size -ne $size -or
           $candidate[0].state -cne 'uploaded' -or $candidate[0].browser_download_url -cne $url){throw 'Published .15 asset differs from approved artifact pin.'}
    }
    'Exact public immutable .15 non-Latest tag, source and eight released asset envelopes verified.'
}
$artifactId=17325521295
$artifactSha='af403d66abd68c70cd608642d09fbcfb5ebe01265b7446e7531d0f8e451689d0'
$artifactSize=265898
$artifact=Invoke-RestMethod -Uri "$apiBase/actions/artifacts/$artifactId" -Headers $authHeaders -TimeoutSec 20
if($artifact.id -ne $artifactId -or $artifact.expired -or $artifact.name -cne 'cafe-managed-setup-candidate' -or
   $artifact.workflow_run.id -ne 50526424608 -or $artifact.workflow_run.head_sha -cne $source -or
   $artifact.digest -cne ('sha256:'+$artifactSha) -or $artifact.size_in_bytes -ne $artifactSize){
    throw 'Wrong protected candidate provenance envelope.'
}
$zipPath=Join-Path $StageRoot 'protected-candidate.zip'
'Verified protected candidate API metadata; acquiring exact ZIP.'
Receive-ExactResource "$apiBase/actions/artifacts/$artifactId/zip" $zipPath $artifactSize $artifactSha -Authenticated
'Exact protected ZIP digest verified.'
$setup=Join-Path $StageRoot 'approved-setup15'
[void][IO.Directory]::CreateDirectory($setup)
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=[IO.Compression.ZipFile]::OpenRead($zipPath)
try{
    if($zip.Entries.Count -ne 2){throw 'Unreviewed entries in protected setup ZIP.'}
    foreach($record in @(@('CafeSetupCandidate/CafeManagedSetup.exe','Installer'),@('fkls63/attestation.json','Proof'))){
        $entries=@($zip.Entries|Where-Object {$_.FullName -ceq $record[0]})
        $expected=$specs[$record[1]]
        if($entries.Count -ne 1 -or $entries[0].Length -ne $expected[2]){throw 'Unexpected protected setup ZIP entry.'}
        $dest=Join-Path $setup $expected[0]
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entries[0],$dest,$false)
        Assert-ExactFile $dest $expected[1] $expected[2]
    }
}finally{$zip.Dispose()}
# The protected artifact proves the .15 EXE/stapled proof. The other five
# unchanged support assets are already public on immutable .14. Reproduce the
# exact .15 policy from the separately pinned public .14 policy and check its
# independent SHA, so this never needs draft visibility or release writes.
$setup14Tag='cafe-managed-setup-v2026.12.19.14'
$publishedSetup=Invoke-RestMethod -Uri "$apiBase/releases/489315420" -Headers $authHeaders -TimeoutSec 20
if($publishedSetup.id -ne 489315420 -or $publishedSetup.tag_name -cne $setup14Tag -or
   $publishedSetup.immutable -isnot [bool] -or -not $publishedSetup.immutable -or $publishedSetup.draft){
    throw 'Known immutable .14 setup support is not independently verifiable.'
}
function Get-PublicSetupSupport([string]$Name,[string]$Sha,[long]$Size,[string]$Destination){
    $url='https://github.com/fabjoncela/Cs-script/releases/download/'+$setup14Tag+'/'+$Name
    $matches=@($publishedSetup.assets|Where-Object {$_.name -ceq $Name})
    if($matches.Count -ne 1 -or $matches[0].digest -cne ('sha256:'+$Sha) -or
       $matches[0].size -ne $Size -or $matches[0].state -cne 'uploaded' -or $matches[0].browser_download_url -cne $url){
        throw 'Published support differs from independently approved bytes.'
    }
    Receive-ExactResource $url $Destination $Size $Sha
}
$pins=@{}
foreach($key in $specs.Keys){
    $name,$sha,$size=$specs[$key]
    if($key -cnotin @('Installer','Proof','Signer')){Get-PublicSetupSupport $name $sha $size (Join-Path $setup $name)}
    $pins[$key]=$sha
}
$policy14=Join-Path $StageRoot 'approved-policy14.json'
Get-PublicSetupSupport 'setup-policy.json' 'eb279d6ec7d5b29b729aac875a63b0870eadf258eb800a9306f578cd59cecda6' 693 $policy14
$policyCodec=[Text.UTF8Encoding]::new($false,$true)
$policy=$policyCodec.GetString([IO.File]::ReadAllBytes($policy14))
$policyFields=@(
    @('2026.12.19.14','2026.12.19.15',2),
    @('8e21195e472369855fbfda8f3fa45f054fb045f2',$source,2),
    @('080fe572b4c677e01bcb5b55ff7d0fc14e7c19fdc37c2fe9b0a7b15678423566',$pins.Installer,1),
    @('0486d600e06bd92f7837fb3c9d0a3026c17e77db37d34566d1b5351b9bd864f7',$pins.Proof,1)
)
foreach($field in $policyFields){
    if(([regex]::Matches($policy,[regex]::Escape($field[0]))).Count -ne $field[2]){throw 'Unexpected immutable .14 policy token count.'}
    $policy=$policy.Replace($field[0],$field[1])
}
$policy15=Join-Path $setup 'setup-policy.json'
[IO.File]::WriteAllText($policy15,$policy,$policyCodec)
Assert-ExactFile $policy15 $pins.Signer $specs.Signer[2]
'Protected EXE, stapled proof and approved .15 policy bytes verified.'
if($PortableProofBuild){
    # Verify the public bytes themselves as well as the protected original.
    $publicSetup=Join-Path $StageRoot 'public-exact-setup15'
    [void][IO.Directory]::CreateDirectory($publicSetup)
    foreach($key in $specs.Keys){
        $name,$sha,$size=$specs[$key]
        $url='https://github.com/fabjoncela/Cs-script/releases/download/'+$tag15+'/'+$name
        Receive-ExactResource $url (Join-Path $publicSetup $name) $size $sha
    }
    $setup=$publicSetup
    'All eight publicly served .15 assets matched independently pinned bytes.'
}

$runtimePins=@{
    Manifest='a4082dff071bc3473a1ccb0e96c967397a71ca050a4a70b4892f1ae0efdbfb47';Signature='47a9c81c908ced5650308b4edec93b3e061da33977a74c07c94357fd2edd7bae';Package='aa76abac4a6d1488777b1738d5cca224ef13d33b9359a654b2fdef387142120b';Publisher='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
    SharedManifest='b94228623388abdff527cf5bf0e5f0eb339245158f2e373abb28d3ddc8ebb2ca';SharedSignature='b270d55402415c62b12f4b32e3516c5825333d1944132b9029ddd8cd34527ba8';SharedCore='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d';SharedResolver='cdb9f32e896d84bc0ff4f645badb632852abcf04a7f987544a9fed07cdabbae0'
    RuntimeRelease='77fba51b7114b31e9ae78b7f0c72d436be6e924b785fa4ca0ecfc1b05f1ab92d';SharedEntryRelease='6d01851cf291b3e5892e5e51f6d93e29c91c07779bb39613f196142bb7dbebe5'
}
$sets=@(
    @{Name='runtime';Tag='cafe-core-runtime-v2026.12.19.14';Id=489311513;EvidenceKey='RuntimeRelease';EvidenceSize=8162;Assets=@(
        @('cafe-core-runtime.manifest.json','Manifest',295), @('cafe-core-runtime.manifest.sig','Signature',384),
        @('cafe-core-runtime.zip','Package',211838), @('publisher-key.xml','Publisher',583))}
    @{Name='shared';Tag='cafe-shared-entry-v2026.12.19.14';Id=489311602;EvidenceKey='SharedEntryRelease';EvidenceSize=8169;Assets=@(
        @('cafe-bootstrap.manifest.json','SharedManifest',386), @('cafe-bootstrap.manifest.sig','SharedSignature',384),
        @('CafeManagedCore.psm1','SharedCore',25487), @('Resolve-CafeSharedEntry.ps1','SharedResolver',5530))}
)
$evidence=@{}
$assetDirectories=@{}
foreach($set in $sets){
    $fixture=Join-Path (Join-Path $PSScriptRoot 'hosted-release-evidence') ($set.Name+'.json')
    Assert-ExactFile $fixture $runtimePins[$set.EvidenceKey] $set.EvidenceSize
    $original=[IO.File]::ReadAllText($fixture)|ConvertFrom-Json
    $published=Invoke-RestMethod -Uri "$apiBase/releases/$($set.Id)" -Headers $authHeaders -TimeoutSec 20
    if($original.id -ne $set.Id -or $published.id -ne $set.Id -or $published.tag_name -cne $set.Tag -or
       $published.immutable -isnot [bool] -or -not $published.immutable -or $published.draft){throw 'Approved .14 immutable release is no longer verifiable.'}
    $dir=Join-Path $StageRoot ('immutable14-'+$set.Name)
    [void][IO.Directory]::CreateDirectory($dir)
    foreach($item in $set.Assets){
        $name,$key,$size=$item
        $sha=$runtimePins[$key]
        $url='https://github.com/fabjoncela/Cs-script/releases/download/'+$set.Tag+'/'+$name
        $live=@($published.assets|Where-Object {$_.name -ceq $name})
        if($live.Count -ne 1 -or $live[0].digest -cne ('sha256:'+$sha) -or $live[0].size -ne $size -or
           $live[0].browser_download_url -cne $url -or $live[0].state -cne 'uploaded'){throw 'Published .14 runtime asset changed.'}
        Receive-ExactResource $url (Join-Path $dir $name) $size $sha
    }
    $evidence[$set.Name]=$fixture
    $assetDirectories[$set.Name]=$dir
}
'Immutable signed .14 supporting assets byte-verified.'
$seedDigest='45e999d7129dd2920eae1a5f84f6e9ca023abd29f0734a8b1bd9b1622cf626b8'
$targetTemplateDigest='5a773089fef3496b6f3a709d024225ab4d20950b967cdc6621a6ec904fdf71c1'
$seed=Join-Path $seedSource 'cafe.bat'
$codec=[Text.UTF8Encoding]::new($false,$true)
$originalText=$codec.GetString([IO.File]::ReadAllBytes($seed))
if(([regex]::Matches($originalText,'(?m)^# CAFE_RELEASE=2026\.12\.19\.14(?=\r?$)')).Count -ne 1 -or
   (Get-FileHash -LiteralPath $seed -Algorithm SHA256).Hash.ToLowerInvariant() -cne $seedDigest){throw 'Wrong independently approved .14 portable template.'}
$targetTemplate=Join-Path $StageRoot 'portable15-template.bat'
[IO.File]::WriteAllText($targetTemplate,[regex]::Replace($originalText,'(?m)^# CAFE_RELEASE=2026\.12\.19\.14(?=\r?$)','# CAFE_RELEASE=2026.12.19.15'),$codec)
if((Get-FileHash -LiteralPath $targetTemplate -Algorithm SHA256).Hash.ToLowerInvariant() -cne $targetTemplateDigest){throw 'Derived .15 portable template differs from approved input.'}
Import-Module (Join-Path $generatorSource 'launcher\managed\CafeManagedTransitionRelease.psm1') -DisableNameChecking -Force
$plan=@{
    SeedTemplate=$seed;IndependentlyApprovedSeedTemplateSha256=$seedDigest
    TargetPortableTemplate=$targetTemplate;IndependentlyApprovedTargetPortableTemplateSha256=$targetTemplateDigest
    SetupAssetDirectory=$setup;IndependentlyApprovedSetupPins=$pins;ApprovedSourceCommit=$source;ApprovedSignerCommit=$source
    RuntimeAssetDirectory=$assetDirectories.runtime;SharedEntryAssetDirectory=$assetDirectories.shared
    RuntimeReleaseEvidencePath=$evidence.runtime;SharedEntryReleaseEvidencePath=$evidence.shared
    IndependentlyApprovedRuntimePins=$runtimePins
    OutputDirectory=(Join-Path $StageRoot 'approved-portables15');ReleaseInputsIndependentlyApproved=$true
}
$prepared=New-CafeManagedTransitionReleaseWithRuntime14 @plan
if($prepared.Status -cne 'PreparedForReview' -or
   $prepared.PortableSeedSha256 -cne 'e43981deae810c6eb9cffed3bcf15e6ed9cc3c0f15385a542a98024d3bea0d63' -or
   $prepared.PortableTargetSha256 -cne '9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5'){
    throw 'Portable pair did not match independently approved .15 and .14 bytes.'
}
'Protected .15 candidate ZIP, GitHub build proof, immutable signed .14 runtime and exact portable pair verified.'
