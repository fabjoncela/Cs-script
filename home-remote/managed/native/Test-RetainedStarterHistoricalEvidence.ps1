#Requires -Version 7.4
param([string]$OriginalArchive)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Disposable source fixtures only. Optional genuine original public archive
# exercises exact transport/proof bytes; no synthetic positive provenance.
$prepare=Join-Path $PSScriptRoot 'Prepare-NativeStarterObserverBuild.ps1'
$build=Join-Path $PSScriptRoot 'Build-NativeStarterObserverReadOnly.ps1'
foreach($row in @(@($prepare,'Assert-OriginalStarterArtifactIdUnavailable'),@($prepare,'Read-RetainedStarterArchive'),@($prepare,'Read-ReviewedHistoricalStarterArchive'),@($build,'Assert-ReviewedStarterHistoricalInvocation'))){
    $t=$null;$e=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($row[0],[ref]$t,[ref]$e)
    if($e.Count){throw 'Source parse error.'}
    $name=$row[1];$found=$ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if($found.Count -ne 1){throw 'Exact fixture function not found.'};. ([scriptblock]::Create($found[0].Extent.Text))
}
function Refuse([scriptblock]$Operation){$denied=$false;try{& $Operation|Out-Null}catch{$denied=$true};if(-not $denied){throw 'Negative fixture admitted.'}}
Assert-OriginalStarterArtifactIdUnavailable 1 @('HTTP/2.0 404 Not Found','content-type: application/json','{"message":"Not Found"}')
foreach($row in @(@(0,@('HTTP/2.0 404 Not Found')),@(1,@('HTTP/2.0 403 Forbidden')),@(1,@('HTTP/2.0 500 Internal Server Error')),@(1,@('HTTP/2.0 404 Not Found','HTTP/2.0 200 OK')),@(1,@('body','HTTP/2.0 404 Not Found')),@(1,@('network error')))){Refuse {Assert-OriginalStarterArtifactIdUnavailable $row[0] $row[1]}}
Refuse {Read-ReviewedHistoricalStarterArchive @{} ''}
Refuse {Read-RetainedStarterArchive 'refs/heads/main' 'absent.fixture'}
if(-not $OriginalArchive){'PASS: historical recovery status/refusal source fixtures; no original proof provided.';return}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeRetainedStarterFixture-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($root)
try{
    $bytes=[IO.File]::ReadAllBytes($OriginalArchive)
    if($bytes.Length -ne 112622 -or (Get-FileHash -LiteralPath $OriginalArchive).Hash.ToLowerInvariant() -cne 'ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737'){throw 'Original archive required.'}
    $commit='a'*40 # mocked transport address, NOT a real reviewed GitHub commit
    $known=[pscustomobject]@{type='file';path='review-evidence/starter233/approved-baseline-2026.12.23.3.zip';sha='b29f047732f7a83a08858ca3734d6d8af9416f0c';size=112622;encoding='base64';content=[Convert]::ToBase64String($bytes,[Base64FormattingOptions]::InsertLineBreaks)}
    $mock=$known.PSObject.Copy()
    function Read-Api([string]$Endpoint){if($Endpoint -cne ('contents/review-evidence/starter233/approved-baseline-2026.12.23.3.zip?ref='+$commit)){throw 'Unexpected fixture endpoint.'};return $mock}
    $archive=Join-Path $root 'archive.zip'
    Read-RetainedStarterArchive $commit $archive
    if((Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne 'ea180caabe0479f257be5810951365e5a534f5fa254997bfa6612ef9db90c737'){throw 'Transport changed original bytes.'}
    foreach($test in @(@{Field='path';Value='other.zip'},@{Field='sha';Value=('b'*40)},@{Field='size';Value=112621},@{Field='encoding';Value='none'},@{Field='content';Value=[Convert]::ToBase64String(([byte[]]::new(112622)))},@{Field='type';Value='symlink'})){
        $mock=$known.PSObject.Copy();$mock.($test.Field)=$test.Value;$bad=Join-Path $root 'bad.zip';Refuse {Read-RetainedStarterArchive $commit $bad};if(Test-Path -LiteralPath $bad){throw 'Rejected transport wrote a file.'}
    }
    $mock=$known;Refuse {Read-RetainedStarterArchive $commit $archive}
    $z=[IO.Compression.ZipFile]::OpenRead($archive)
    try{if($z.Entries.Count -ne 3){throw 'Archive inventory differs.'};$proof=Join-Path $root 'runtime-proof.jsonl';[IO.Compression.ZipFileExtensions]::ExtractToFile($z.GetEntry('runtime-proof.jsonl'),$proof,$false)}finally{$z.Dispose()}
    # This fixture tests signed-payload SHAPE on exact public bytes. The hosted
    # build must first independently verify both signatures with pinned gh/root.
    Assert-ReviewedStarterHistoricalInvocation $proof
    $original=Get-Content -LiteralPath $proof -Raw|ConvertFrom-Json
    foreach($field in 'Invocation','Source','Tag','Subject'){
        $bundle=Get-Content -LiteralPath $proof -Raw|ConvertFrom-Json
        $stmt=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($bundle.dsseEnvelope.payload))|ConvertFrom-Json
        switch($field){
            Invocation {$stmt.predicate.runDetails.metadata.invocationId='https://github.com/fabjoncela/Cs-script/actions/runs/51301180534/attempts/2'}
            Source {$stmt.predicate.buildDefinition.resolvedDependencies[0].digest.gitCommit='0'*40}
            Tag {$stmt.predicate.buildDefinition.externalParameters.workflow.ref='refs/heads/main'}
            Subject {$stmt.subject[0].digest.sha256='0'*64}
        }
        $bundle.dsseEnvelope.payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($stmt|ConvertTo-Json -Depth 100 -Compress)))
        $bad=Join-Path $root ($field+'.jsonl');[IO.File]::WriteAllText($bad,($bundle|ConvertTo-Json -Depth 100 -Compress));Refuse {Assert-ReviewedStarterHistoricalInvocation $bad}
    }
    # Mock only transport/metadata. These are refusal fixtures, not fresh
    # hosted evidence. The loaded archive and exact signed payload are genuine.
    $t=$null;$e=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($prepare,[ref]$t,[ref]$e)
    $assignment=$ast.Find({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$starter'},$true)
    . ([scriptblock]::Create($assignment.Extent.Text))
    $repo='fabjoncela/Cs-script';$repoObj=[pscustomobject]@{full_name=$repo;id=1}
    $run=[pscustomobject]@{id=51301180534;run_attempt=1;head_branch=$starter.Tag;head_sha=$starter.Source;event='workflow_dispatch';actor=[pscustomobject]@{login='fabjoncela'};triggering_actor=[pscustomobject]@{login='fabjoncela'};status='completed';conclusion='success';path=$starter.Workflow;repository=$repoObj;head_repository=$repoObj}
    $ref=[pscustomobject]@{ref=('refs/tags/'+$starter.Tag);object=[pscustomobject]@{type='commit';sha=$starter.Source}}
    $listing=[pscustomobject]@{total_count=0;artifacts=@()}
    $jobs=[pscustomobject]@{jobs=@([pscustomobject]@{id=158476384916L;name='fixtures';run_attempt=1;status='completed';conclusion='success'},[pscustomobject]@{id=158476794171L;name='candidate';run_attempt=1;status='completed';conclusion='success'},[pscustomobject]@{id=158476797415L;name='publish';run_attempt=1;status='completed';conclusion='skipped'})}
    $cut=$root;$root=Join-Path $cut 'review';[void][IO.Directory]::CreateDirectory($root)
    function Read-Api([string]$Endpoint){switch($Endpoint){
        'actions/runs/51301180534' {return $run}
        'actions/runs/51301180534/artifacts' {return $listing}
        'actions/runs/51301180534/jobs?per_page=100' {return $jobs}
        'git/ref/tags/cafe-github-starter-v2026.12.23.3' {return $ref}
        ('contents/review-evidence/starter233/approved-baseline-2026.12.23.3.zip?ref='+$commit){return $known}
        default {throw 'Unexpected fixture endpoint.'}
    }}
    function Test-OriginalStarterArtifactIdUnavailable {Assert-OriginalStarterArtifactIdUnavailable 1 @('HTTP/2.0 404 Not Found')}
    function Exact-File([string]$Path,[long]$Length,[string]$Digest){if((Get-Item -LiteralPath $Path).Length -ne $Length -or (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant() -cne $Digest){throw 'Exact fixture file differs.'}}
    $prevMode=$env:RETAINED_STARTER_RECOVERY
    try{
        $env:RETAINED_STARTER_RECOVERY='RECOVER-EXACT-UNPUBLISHED-STARTER233-NO-AUTHORITY'
        $run.head_sha='0'*40;Refuse {Read-ReviewedHistoricalStarterArchive $starter $commit};$run.head_sha=$starter.Source
        $listing.total_count=1;Refuse {Read-ReviewedHistoricalStarterArchive $starter $commit};$listing.total_count=0
        $jobs.jobs[2].conclusion='success';Refuse {Read-ReviewedHistoricalStarterArchive $starter $commit};$jobs.jobs[2].conclusion='skipped'
        $jobs.jobs[0].id=1;Refuse {Read-ReviewedHistoricalStarterArchive $starter $commit};$jobs.jobs[0].id=158476384916L
        $ref.object.sha='0'*40;Refuse {Read-ReviewedHistoricalStarterArchive $starter $commit};$ref.object.sha=$starter.Source
        if(@(Get-ChildItem -LiteralPath $root -Force).Count){throw 'Rejected metadata created archive output.'}
        Read-ReviewedHistoricalStarterArchive $starter $commit|Out-Null
        Exact-File (Join-Path $root 'starter233.zip') $starter.Length $starter.Hash
        foreach($name in $starter.Entries.Keys){$pin=$starter.Entries[$name];Exact-File (Join-Path $root ('starter233/'+$name)) $pin[0] $pin[1]}
    }finally{
        $env:RETAINED_STARTER_RECOVERY=$prevMode
        foreach($name in 'starter233/cafe-starter-runtime.manifest.json','starter233/cafe-starter-runtime.zip','starter233/runtime-proof.jsonl','starter233','starter233.zip'){$q=Join-Path $root $name;if(Test-Path -LiteralPath $q){Remove-Item -LiteralPath $q}}
        Remove-Item -LiteralPath $root;$root=$cut
    }
    'PASS: exact original archived transport and signed invocation shape, tampered metadata/bytes/subject/run/source/tag/overwrite rejected; no hosted proof claim.'
}finally{
    # Only the private unique disposable fixture root and explicitly created leaves.
    foreach($name in 'archive.zip','runtime-proof.jsonl','Invocation.jsonl','Source.jsonl','Tag.jsonl','Subject.jsonl'){ $path=Join-Path $root $name;if(Test-Path -LiteralPath $path){Remove-Item -LiteralPath $path} }
    Remove-Item -LiteralPath $root
}
