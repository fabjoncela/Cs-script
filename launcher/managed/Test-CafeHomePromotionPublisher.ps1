#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$scratch=Join-Path ([IO.Path]::GetTempPath()) ('cafe-home-promote-fixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($scratch)
$before=@{}
$settings=@('PATH','GH_TOKEN','CAFE_IMMUTABILITY_READ_TOKEN','GITHUB_ACTIONS','GITHUB_EVENT_NAME','GITHUB_REPOSITORY','GITHUB_REF',
 'GITHUB_WORKFLOW_REF','GITHUB_SHA','APPROVED_HOME_PROMOTIONS','RUNNER_TEMP','CAFE_HOME_PROMOTE_MOCK','CAFE_HOME_PROMOTE_FAIL_READ','CAFE_HOME_PROMOTE_TEST_PARALLEL')
foreach($n in $settings){$before[$n]=[Environment]::GetEnvironmentVariable($n,'Process')}
try {
    $exe=Join-Path $scratch 'gh.exe'
    Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Linq;
public class FakeGh {
    public static int Main(string[] a) {
        string dir=Environment.GetEnvironmentVariable("CAFE_HOME_PROMOTE_MOCK");
        string path=a.FirstOrDefault(x=>x.StartsWith("repos/fabjoncela/Cs-script/"));
        string home="cafe-github-home-v2026.12.23.5";
        string kind=null;
        if(a[0]=="api" && path!=null) {
            if(path.EndsWith("/immutable-releases")) {
                if(Environment.GetEnvironmentVariable("GH_TOKEN")!="mock_lock") return 97;
                kind="lock";
            } else if(Environment.GetEnvironmentVariable("GH_TOKEN")!="mock_release") return 96;
            else if(path.EndsWith("/git/ref/tags/"+home)) kind="tag";
            else if(path.EndsWith("/actions/runs/12")) kind="run";
            else if(path.EndsWith("/actions/artifacts/34")) kind="artifact";
            else if(path.EndsWith("/actions/runs/12/attempts/1/jobs")) kind="jobs";
            else if(path.EndsWith("/artifacts?name=cafe-github-runtime-review-not-for-install")) kind="listed";
            else if(path.Contains("/compare/")) kind="compare";
            else if(path.EndsWith("/releases") && a.Contains("POST") && a.Contains("draft=true") && a.Contains("make_latest=false")) kind="create";
            else if(path.EndsWith("/releases/7") && a.Contains("PATCH") && a.Contains("draft=false") && a.Contains("make_latest=false")) {
                kind="patch";
                File.WriteAllText(Path.Combine(dir,"patched"),"yes");
            } else if(path.EndsWith("/releases/7")) kind=File.Exists(Path.Combine(dir,"patched"))?"published":"draft";
        } else if(a[0]=="run" && a[1]=="download" && a[2]=="12" && a.Contains("cafe-github-runtime-review-not-for-install")) kind="download";
        else if(a[0]=="attestation" && a[1]=="verify" && a.Contains("refs/tags/"+home) && a.Contains(new string('1',40)) && a.Contains("--deny-self-hosted-runners")) kind="verify";
        else if(a[0]=="release" && a[1]=="upload" && a[2]==home && !a.Contains("--clobber")) kind="upload";
        if(kind==null) return 98;
        // Serialize trace writes; only the separate shared-helper negative
        // fixture requests actual overlapping native reads.
        using(var gate=new System.Threading.Mutex(false,"CafeHomePromotionFixtureTrace")) {
            if(!gate.WaitOne(5000)) return 95;
            try { File.AppendAllText(Path.Combine(dir,"trace"),kind+Environment.NewLine); }
            finally { gate.ReleaseMutex(); }
        }
        string mark=kind=="verify" ? "verify-"+Path.GetFileName(a[2]) : kind;
        string peer=kind=="run" ? "artifact" : kind=="artifact" ? "run" :
            mark=="verify-cafe-home-runtime.manifest.json" ? "verify-cafe-home-runtime.zip" :
            mark=="verify-cafe-home-runtime.zip" ? "verify-cafe-home-runtime.manifest.json" : null;
        if(peer!=null && Environment.GetEnvironmentVariable("CAFE_HOME_PROMOTE_TEST_PARALLEL")=="1") {
            File.WriteAllText(Path.Combine(dir,"started-"+mark),"started");
            var watch=System.Diagnostics.Stopwatch.StartNew();
            while(!File.Exists(Path.Combine(dir,"started-"+peer))) {
                if(watch.ElapsedMilliseconds>5000) return 94;
                System.Threading.Thread.Sleep(20);
            }
        }
        if(Environment.GetEnvironmentVariable("CAFE_HOME_PROMOTE_FAIL_READ")==mark) return 93;
        if(kind=="download") {
            string target=a[Array.IndexOf(a,"--dir")+1];
            foreach(var f in Directory.GetFiles(Path.Combine(dir,"files"))) File.Copy(f,Path.Combine(target,Path.GetFileName(f)));
            return 0;
        }
        if(kind=="verify" || kind=="upload" || kind=="patch") return 0;
        Console.Write(File.ReadAllText(Path.Combine(dir,kind+".json")));
        return 0;
    }
}
"@ -OutputType ConsoleApplication -OutputAssembly $exe
    $env:PATH="$scratch;$env:PATH"
    if((Get-Command gh.exe -CommandType Application | Select-Object -First 1).Source -ine $exe){throw "Offline fixture CLI is not first on PATH."}
    $env:GH_TOKEN='mock_release'
    $env:CAFE_IMMUTABILITY_READ_TOKEN='mock_lock'
    $env:GITHUB_ACTIONS='true'
    $env:GITHUB_EVENT_NAME='workflow_dispatch'
    $env:GITHUB_REPOSITORY='fabjoncela/Cs-script'
    $env:GITHUB_REF='refs/heads/main'
    $env:GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-home-github-promote.yml@refs/heads/main'
    $env:GITHUB_SHA='2'*40
    $env:RUNNER_TEMP=$scratch
    $env:CAFE_HOME_PROMOTE_MOCK=$scratch
    $env:CAFE_HOME_PROMOTE_FAIL_READ=$null
    $env:CAFE_HOME_PROMOTE_TEST_PARALLEL=$null
    $src='1'*40;$ver='2026.12.23.5';$tag='cafe-github-home-v'+$ver
    $files=Join-Path $scratch 'files'
    $null=[IO.Directory]::CreateDirectory($files)
    [IO.File]::WriteAllText((Join-Path $files 'cafe-home-runtime.zip'),'not-an-executable-fixture')
    [IO.File]::WriteAllText((Join-Path $files 'runtime-proof.jsonl'),'mock-proof-do-not-use')
    $runtime=(Get-FileHash (Join-Path $files 'cafe-home-runtime.zip')).Hash.ToLowerInvariant()
    function Save-Json($Path,$Object) {
        [IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Object -Depth 15 -Compress),[Text.UTF8Encoding]::new($false))
    }
    Save-Json (Join-Path $files 'cafe-home-runtime.manifest.json') @{schema=1;version=$ver;packageSha256=$runtime;
        packageBytes=(Get-Item (Join-Path $files 'cafe-home-runtime.zip')).Length;files=@(@{name='cafe.bat'},@{name='HomeRemote.ps1'})}
    $receipt=@{tag=$tag;source=$src;runId=12;runAttempt=1;artifactId=34;artifactSha256='a'*64;
        manifestSha256=(Get-FileHash (Join-Path $files 'cafe-home-runtime.manifest.json')).Hash.ToLowerInvariant();
        runtimeSha256=$runtime;proofSha256=(Get-FileHash (Join-Path $files 'runtime-proof.jsonl')).Hash.ToLowerInvariant()}
    $env:APPROVED_HOME_PROMOTIONS=ConvertTo-Json -InputObject @($receipt) -Compress
    $repo=@{full_name='fabjoncela/Cs-script'}
    $data=@{
      lock=@{enabled=$true}
      tag=@{ref="refs/tags/$tag";object=@{type='commit';sha=$src}}
      run=@{id=12;run_attempt=1;head_branch=$tag;head_sha=$src;event='workflow_dispatch';status='completed';conclusion='success';
        path='.github/workflows/cafe-managed-github-release.yml';repository=$repo;head_repository=$repo}
      artifact=@{id=34;name='cafe-github-runtime-review-not-for-install';digest=('sha256:'+$receipt.artifactSha256);expired=$false;
        workflow_run=@{id=12;head_branch=$tag;head_sha=$src}}
      jobs=@{jobs=@(@{name='fixtures';run_attempt=1;conclusion='success'},@{name='candidate';run_attempt=1;conclusion='success'},@{name='publish-home';run_attempt=1;conclusion='skipped'})}
      listed=@{total_count=1;artifacts=@(@{id=34})}
      compare=@{status='ahead';merge_base_commit=@{sha=$src}}
      create=@{id=7;tag_name=$tag;draft=$true;assets=@()}
    }
    $assets=@(Get-ChildItem -LiteralPath $files -File | ForEach-Object {
        @{name=$_.Name;size=$_.Length;state='uploaded';digest=('sha256:'+(Get-FileHash $_.FullName).Hash.ToLowerInvariant())}
    })
    $data.draft=@{tag_name=$tag;draft=$true;prerelease=$true;assets=$assets}
    $data.published=@{tag_name=$tag;draft=$false;prerelease=$true;immutable=$true;published_at='2026-12-23T10:00:00Z';assets=$assets}
    function Save-State {foreach($k in $data.Keys){Save-Json (Join-Path $scratch ($k+'.json')) $data[$k]}}
    $publisher=Join-Path $PSScriptRoot 'Publish-CafeGitHubHomeRuntime.ps1'
    function Trace {if(Test-Path (Join-Path $scratch 'trace')){Get-Content -LiteralPath (Join-Path $scratch 'trace')}}
    function Reset-Trace {
        foreach($n in @('trace','patched','started-run','started-artifact','started-verify-cafe-home-runtime.manifest.json','started-verify-cafe-home-runtime.zip')){
            $p=Join-Path $scratch $n;if(Test-Path -LiteralPath $p){[IO.File]::Delete($p)}
        }
    }
    function Reject([string]$Label,[string]$Forbidden) {
        $failed=$false
        try{$null=& $publisher -ExactArtifactVersion $ver}catch{$failed=$true}
        if(-not $failed -or $Forbidden -cin @(Trace)){throw "Did not stop $Label before $Forbidden."}
        Reset-Trace
    }
    Save-State
    $success=& $publisher -ExactArtifactVersion $ver
    $trace=@(Trace)
    # Home retains the known serial metadata/proof path. All exact reads
    # succeed before the existing ordered publication mutations.
    if($success -notlike '*Published immutable Home release*' -or $trace.Count -ne 19 -or
        ($trace[0..1] -join ',') -cne 'lock,tag' -or
        ($trace[2..6] -join ',') -cne 'run,artifact,jobs,listed,compare' -or
        ($trace[7..18] -join ',') -cne 'download,verify,verify,lock,tag,create,upload,draft,lock,tag,patch,published'){
       throw 'Expected verified exact artifact to reach only the mock immutable Home prerelease.'
    }
    Reset-Trace
    $data.lock.enabled=$false;Save-State
    Reject 'disabled immutability' 'download'
    $data.lock.enabled=$true;$data.compare.status='diverged';Save-State
    Reject 'non-main source' 'download'
    $data.compare.status='ahead';Save-State
    $env:CAFE_HOME_PROMOTE_FAIL_READ='artifact'
    Reject 'one failed serial metadata read' 'download'
    $env:CAFE_HOME_PROMOTE_FAIL_READ='verify-cafe-home-runtime.zip'
    Reject 'one failed serial proof' 'create'
    $env:CAFE_HOME_PROMOTE_FAIL_READ=$null
    # A write-shaped command or unapproved read scope cannot enter the batch,
    # even if an otherwise valid read precedes it.
    Import-Module (Join-Path $PSScriptRoot 'CafePromotionParallelReads.psm1') -Force
    # Reproduce an opaque failed parallel native-read batch (synthetic
    # nonzero peer exit, not a claim about the hosted provider's cause). Core
    # still owns this shared helper; all started reads drain and no write runs.
    $env:CAFE_HOME_PROMOTE_TEST_PARALLEL='1'
    $env:CAFE_HOME_PROMOTE_FAIL_READ='artifact'
    $batchFailed=$false
    try{$null=Invoke-CafePromotionReadBatch $exe ([ordered]@{
        Run=@('api','--hostname','github.com','repos/fabjoncela/Cs-script/actions/runs/12')
        Artifact=@('api','--hostname','github.com','repos/fabjoncela/Cs-script/actions/artifacts/34')
    })}catch{$batchFailed=$_.Exception.Message -ceq 'Independent promotion read failed; no publication is authorized.'}
    if(-not $batchFailed -or ((@(Trace)|Sort-Object) -join ',') -cne 'artifact,run'){throw 'Shared parallel failure did not drain both reads without writes.'}
    $env:CAFE_HOME_PROMOTE_TEST_PARALLEL=$null
    $env:CAFE_HOME_PROMOTE_FAIL_READ=$null
    Reset-Trace
    foreach($bad in @(
      @('api','--hostname','github.com','repos/fabjoncela/Cs-script/releases'),
      @('api','--hostname','github.com','repos/fabjoncela/Cs-script/actions/runs/12','--method','POST'),
      @('release','upload','anything'))){
        $refused=$false
        try{$null=Invoke-CafePromotionReadBatch $exe ([ordered]@{Run=@('api','--hostname','github.com','repos/fabjoncela/Cs-script/actions/runs/12');Unsafe=$bad})}catch{$refused=$true}
        if(-not $refused -or @(Trace).Count){throw 'Independent read batch did not reject invalid commands before starting.'}
    }
    $modified=Join-Path $files 'runtime-proof.jsonl'
    $prior=[IO.File]::ReadAllText($modified)
    [IO.File]::AppendAllText($modified,'changed')
    Reject 'changed bundle from the retained archive' 'verify'
    [IO.File]::WriteAllText($modified,$prior)
    $data.draft.assets[0].digest='sha256:'+('0'*64);Save-State
    Reject 'different uploaded digest' 'patch'
    $env:GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-home-github-promote.yml@refs/heads/review'
    Reject 'wrong workflow ref' 'lock'
    'PASS: actual serial Home publisher with offline fake GitHub; exact ordered reads and proofs, unchanged mutation order, failed serial reads/proofs and overlapping shared-helper failure stop before writes, disabled locking, non-main source, replaced proof and changed upload refused.'
} finally {
    foreach($n in $settings){[Environment]::SetEnvironmentVariable($n,$before[$n],'Process')}
    if([IO.Path]::GetDirectoryName($scratch) -ieq ([IO.Path]::GetTempPath().TrimEnd('\')) -and (Split-Path $scratch -Leaf) -match '^cafe-home-promote-fixture-[a-f0-9]{32}$'){
        [IO.Directory]::Delete($scratch,$true)
    }
}
