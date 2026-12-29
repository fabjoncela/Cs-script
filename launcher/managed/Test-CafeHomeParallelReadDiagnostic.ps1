#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeHomeParallelReadDiagnostic.psm1') -Force
$scratch=Join-Path ([IO.Path]::GetTempPath()) ('cafe-home-diagnostic-fixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($scratch)
$old=$env:CAFE_HOME_DIAGNOSTIC_FIXTURE
try{
    $exe=Join-Path $scratch 'gh.exe'
    Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @"
using System; using System.IO; using System.Threading;
public class DiagnosticFakeGh {
 public static int Main(string[] a) {
  if(a.Length!=4 || a[0]!="api") return 99;
  string endpoint=a[3], dir=Environment.GetEnvironmentVariable("CAFE_HOME_DIAGNOSTIC_FIXTURE");
  string mark=endpoint.EndsWith("/12")?"run":endpoint.EndsWith("/34")?"artifact":endpoint.EndsWith("/attempts/1/jobs")?"jobs":"other";
  File.WriteAllText(Path.Combine(dir,mark),"started");
  if(mark=="run"){
   for(int n=0;n<100 && !File.Exists(Path.Combine(dir,"artifact"));n++) Thread.Sleep(20);
   if(!File.Exists(Path.Combine(dir,"artifact"))) return 97;
   Console.WriteLine("SENSITIVE_SYNTHETIC_STDOUT");return 0;
  }
  if(mark=="artifact"){Console.Error.WriteLine("SENSITIVE_SYNTHETIC_STDERR");return 7;}
  if(mark=="jobs"){Console.Error.WriteLine("SENSITIVE_SYNTHETIC_BENIGN_STDERR");Console.WriteLine("SENSITIVE_SYNTHETIC_STDOUT");return 0;}
  return 8;
 }
}
"@
    $env:CAFE_HOME_DIAGNOSTIC_FIXTURE=$scratch
    $commands=[ordered]@{
        Run=@('api','--hostname','github.com','repos/fabjoncela/Cs-script/actions/runs/12')
        Artifact=@('api','--hostname','github.com','repos/fabjoncela/Cs-script/actions/artifacts/34')
        Jobs=@('api','--hostname','github.com','repos/fabjoncela/Cs-script/actions/runs/56/attempts/1/jobs')
    }
    $r=Invoke-CafeHomeDiagnosticReads $exe $commands
    if($r.Count -ne 3 -or $r.Run.Status -cne 'Success' -or $r.Run.Output[0] -cne 'SENSITIVE_SYNTHETIC_STDOUT' -or $r.Artifact.Status -cnotin @('NativeExitNonzero','NativeStderrOrStreamError') -or @($r.Artifact.Output).Count -ne 0 -or $r.Jobs.Status -cnotin @('Success','NativeStderrOrStreamError')){throw 'Unexpected closed native fixture result.'}
    foreach($n in @('run','artifact','jobs')){if(-not (Test-Path -LiteralPath (Join-Path $scratch $n))){throw 'Sibling did not run.'}}
    $r2=Invoke-CafeHomeDiagnosticReads $exe ([ordered]@{Artifact=$commands.Artifact}) -Serial
    if($r2.Artifact.Status -cne 'NativeExitNonzero'){throw 'Direct serial nonzero exit not classified.'}
    $r3=Invoke-CafeHomeDiagnosticReads $exe ([ordered]@{Jobs=$commands.Jobs;Run=$commands.Run}) -Serial
    if($r3.Jobs.Status -cne 'SuccessWithStderr' -or $r3.Jobs.Output[0] -cne 'SENSITIVE_SYNTHETIC_STDOUT' -or $r3.Run.Status -cne 'Success'){throw 'Direct serial benign stderr semantics failed.'}
    $refused=$false
    try{$null=Invoke-CafeHomeDiagnosticReads $exe ([ordered]@{Run=$commands.Run;Comparison=@('api','--hostname','github.com','repos/fabjoncela/Cs-script/releases')})}catch{$refused=$_.Exception.Message -ceq 'Diagnostic command rejected.'}
    if(-not $refused){throw 'Unsafe read accepted.'}
    $refused=$false
    try{$null=Invoke-CafeHomeDiagnosticReads $exe ([ordered]@{Run=@('api','--hostname','github.com','repos/fabjoncela/Cs-script/actions/runs/12','--method','POST')})}catch{$refused=$_.Exception.Message -ceq 'Diagnostic command rejected.'}
    if(-not $refused){throw 'Write-shaped native command accepted.'}
    # Reproduce the real proof argument list against fake gh. A nonzero
    # fake native return confirms this exact closed command reached the worker.
    $digest='1'*40
    $proof=@('attestation','verify',(Join-Path $scratch 'cafe-home-runtime.manifest.json'),'--bundle',(Join-Path $scratch 'runtime-proof.jsonl'),'--repo','fabjoncela/Cs-script','--signer-workflow','fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml','--signer-digest',$digest,'--source-ref','refs/tags/cafe-github-home-v2026.12.29.2','--source-digest',$digest,'--cert-oidc-issuer','https://token.actions.githubusercontent.com','--predicate-type','https://slsa.dev/provenance/v1','--deny-self-hosted-runners','--hostname','github.com')
    $proofResult=Invoke-CafeHomeDiagnosticReads $exe ([ordered]@{ManifestProof=$proof}) -Serial
    if($proofResult.ManifestProof.Status -cne 'NativeExitNonzero'){throw 'Exact proof arguments were not admitted to native fixture.'}
    $refused=$false
    try{$null=Invoke-CafeHomeDiagnosticReads $exe ([ordered]@{ZipProof=$proof})}catch{$refused=$_.Exception.Message -ceq 'Diagnostic command rejected.'}
    if(-not $refused){throw 'Mislabeled proof subject accepted.'}
    $src=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Measure-CafeHomeParallelReads.ps1') -Raw
    if($src -match '(?i)Publish-Cafe|CAFE_IMMUTABILITY_READ_TOKEN|APPROVED_HOME_PROMOTIONS|--method|release upload|Write-Host.+Output'){throw 'Diagnostic source crossed read-only boundary.'}
    $wf=Get-Content -LiteralPath (Join-Path $PSScriptRoot '../../.github/workflows/cafe-home-promotion-read-diagnostic.yml') -Raw
    if($wf -match '(?m)^[ ]+(?:environment:|contents: write|actions: write|attestations: write)' -or $wf -match 'secrets\.|upload-artifact'){throw 'Diagnostic workflow crossed read-only boundary.'}
    'PASS: closed native stdout/stderr/exit fixture, all siblings joined, serial refusal, unsafe args rejected and read-only workflow.'
}finally{
    $env:CAFE_HOME_DIAGNOSTIC_FIXTURE=$old
    # All fixture processes have joined; only this exact new scratch directory.
    $resolved=(Resolve-Path -LiteralPath $scratch).Path; if($resolved -ceq $scratch -and -not ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint) -and [IO.Path]::GetDirectoryName($resolved) -ieq ([IO.Path]::GetTempPath().TrimEnd('\')) -and (Split-Path $scratch -Leaf) -match '^cafe-home-diagnostic-fixture-[a-f0-9]{32}$'){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
