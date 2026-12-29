#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Read-only historical candidate pins, not a production authorization.
$repo='fabjoncela/Cs-script'
$version='2026.12.29.2'
$source='26e4c4a9ee930d570d8fe572b03402167e3b5686'
$tag="cafe-github-home-v$version"
$first=$env:CAFE_DIAGNOSTIC_FIRST
if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne $repo -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_WORKFLOW_REF -cne "$repo/.github/workflows/cafe-home-promotion-read-diagnostic.yml@refs/heads/main" -or $env:GITHUB_SHA -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:CAFE_DIAGNOSTIC_SOURCE -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_ACTOR_ID -cne '99296979' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or $first -cnotin @('Parallel','Instrumented','Serial','NativeParallel','NativeParallelRepeat','NativeSerial') -or -not $env:GH_TOKEN){throw 'Hosted read-only diagnostic gate refused.'}
$nativeMode=$first -cin @('NativeParallel','NativeParallelRepeat','NativeSerial')
$approval=[pscustomobject]@{
    tag=$tag;source=$source;runId=[long]52411570023;runAttempt=1;artifactId=[long]18098858266
    artifactSha256='a087f89ed40e2e8a6e430440bfd990d6e45f87166ec052d5d041612a45be1786'
    manifestSha256='851f5a7be04cea39abf6e39bd7263b23a82bfcfedb50a50b74d2e2d47d5df046'
    runtimeSha256='482e0490ec9d2e8fc961883f0cfa5320c5d83c9a041c77b640ab95373f06af02'
    proofSha256='4f2090e4099d48e35a75f741fd8b46b83341079564a03d06fe95fc6185fa886b'
}
Import-Module (Join-Path $PSScriptRoot 'CafeHomePromotionApproval.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafePromotionParallelReads.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeHomeParallelReadDiagnostic.psm1') -Force
$gh=(Get-Command gh.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$metadata=[ordered]@{
 Run=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approval.runId)")
 Artifact=@('api','--hostname','github.com',"repos/$repo/actions/artifacts/$($approval.artifactId)")
 Jobs=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approval.runId)/attempts/$($approval.runAttempt)/jobs")
 Listed=@('api','--hostname','github.com',"repos/$repo/actions/runs/$($approval.runId)/artifacts?name=cafe-github-runtime-review-not-for-install")
 Comparison=@('api','--hostname','github.com',"repos/$repo/compare/$source...$($env:GITHUB_SHA)")
}
$script:observedFailure=$false
function Observe-Original($Commands,[string]$Phase){
    $start=[Diagnostics.Stopwatch]::StartNew()
    $status='Success'
    try{$null=Invoke-CafePromotionReadBatch $gh $Commands}catch{$status='BatchRejected';$script:observedFailure=$true}
    $start.Stop()
    Write-Host ("{0} Original {1} {2}ms" -f $Phase,$status,$start.ElapsedMilliseconds)
}
function Observe-Diagnostic($Commands,[string]$Phase,[bool]$Serial){
    $start=[Diagnostics.Stopwatch]::StartNew()
    $results=Invoke-CafeHomeDiagnosticReads $gh $Commands -Serial:$Serial
    $start.Stop()
    foreach($key in $Commands.Keys){
        $r=$results[$key]
        if($r.Status -cnotin @('Success','SuccessWithStderr')){$script:observedFailure=$true}
        Write-Host ("{0} {1} {2} {3}ms" -f $Phase,$key,$r.Status,$r.Milliseconds)
    }
    Write-Host ("{0} Total {1}ms" -f $Phase,$start.ElapsedMilliseconds)
    return $results
}
function Observe-NativeProof($Commands,[string]$Phase,[bool]$Serial){
    Assert-CafeHomeDiagnosticCommands $gh $Commands
    if($Commands.Count -ne 2 -or ($Commands.Keys -join ',') -cne 'ManifestProof,ZipProof'){throw 'Native proof stage inventory refused.'}
    $argsMatrix=New-Object 'string[][]' 2
    $argsMatrix[0]=[string[]]$Commands.ManifestProof
    $argsMatrix[1]=[string[]]$Commands.ZipProof
    $start=[Diagnostics.Stopwatch]::StartNew()
    $receipts=[CafeHomeNativeProofObserver]::Observe($gh,$argsMatrix,$Serial,45000,4194304)
    $start.Stop()
    if($receipts.Count -ne 2){throw 'Native receipt inventory refused.'}
    for($i=0;$i -lt 2;$i++){
        $r=$receipts[$i]
        if($r.Status -cnotin @('Success','SuccessWithStderr','NativeExitNonzero','OutputEmpty','OutputLimit','DeadlineObserved','LaunchRefused','CaptureRefused','CleanupUnconfirmed') -or $r.StdoutBytes -lt 0 -or $r.StdoutBytes -gt 4202496 -or $r.StderrBytes -lt 0 -or $r.StderrBytes -gt 4202496 -or $r.Milliseconds -lt 0 -or $r.Milliseconds -gt 300000){throw 'Native receipt shape refused.'}
        $exit=if($null -eq $r.ExitCode){'Unknown'}else{[string][int]$r.ExitCode}
        if($r.Status -cnotin @('Success','SuccessWithStderr') -or $null -eq $r.ExitCode -or $r.ExitCode -ne 0){$script:observedFailure=$true}
        Write-Host ('{0} {1} {2} ExitCode={3} StdoutBytes={4} StderrBytes={5} {6}ms' -f $Phase,@('ManifestProof','ZipProof')[$i],$r.Status,$exit,$r.StdoutBytes,$r.StderrBytes,$r.Milliseconds)
    }
    Write-Host ('{0} Total {1}ms' -f $Phase,$start.ElapsedMilliseconds)
}
$held=[Collections.Generic.List[IO.FileStream]]::new()
$stage='Metadata'
try{
    if($first -ceq 'Parallel'){Observe-Original $metadata 'MetadataCold'}
    if($first -ceq 'Instrumented'){$null=Observe-Diagnostic $metadata 'MetadataInstrumentedCold' $false}
    $serial=Observe-Diagnostic $metadata 'MetadataSerial' $true
    foreach($key in $metadata.Keys){if($serial[$key].Status -cnotin @('Success','SuccessWithStderr')){throw 'Serial read refused.'}}
    $run=$serial.Run.Output | ConvertFrom-Json -ErrorAction Stop
    $artifact=$serial.Artifact.Output | ConvertFrom-Json -ErrorAction Stop
    $jobs=($serial.Jobs.Output | ConvertFrom-Json -ErrorAction Stop).jobs
    $listed=$serial.Listed.Output | ConvertFrom-Json -ErrorAction Stop
    Assert-CafeHomePromotionRun $approval $run $artifact $jobs $listed
    $comparison=$serial.Comparison.Output | ConvertFrom-Json -ErrorAction Stop
    if($comparison.status -cnotin @('ahead','identical') -or $comparison.merge_base_commit.sha -cne $source){throw 'Ancestry refused.'}
    if(-not $nativeMode){
        $null=Observe-Diagnostic $metadata 'MetadataInstrumented' $false
        Observe-Original $metadata 'MetadataWarm'
    }
    $stage='Download'
    $dir=Join-Path $env:RUNNER_TEMP ('CafeHomeReadDiagnostic-'+[guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($dir)
    $saved=$ErrorActionPreference;$ErrorActionPreference='Continue';try{$null=& $gh run download $approval.runId --repo "github.com/$repo" --name cafe-github-runtime-review-not-for-install --dir $dir 2>&1}finally{$ErrorActionPreference=$saved}
    if($LASTEXITCODE -ne 0){throw 'Download refused.'}
    $names=@('cafe-home-runtime.manifest.json','cafe-home-runtime.zip','runtime-proof.jsonl')
    $limits=@(8KB,16MB,4MB);$files=@{}
    $stage='ExactFiles'
    $di=Get-Item -LiteralPath $dir
    if(-not $di.PSIsContainer -or ($di.Attributes -band [IO.FileAttributes]::ReparsePoint) -or @([IO.Directory]::EnumerateFileSystemEntries($dir)).Count -ne 3){throw 'Inventory refused.'}
    for($i=0;$i -lt 3;$i++){
        $name=$names[$i];$path=Join-Path $dir $name;$item=Get-Item -LiteralPath $path
        if($item.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)){throw 'Input refused.'}
        $stream=[IO.FileStream]::new($path,'Open','Read','Read');$held.Add($stream)
        if($stream.Length -lt 1 -or $stream.Length -gt $limits[$i]){throw 'Size refused.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        $files[$name]=@{Path=$path;Size=$stream.Length;Hash=$digest}
    }
    Assert-CafeHomePromotionFileHashes $approval $files
    $manifest=Get-Content -LiteralPath $files[$names[0]].Path -Raw | ConvertFrom-Json -ErrorAction Stop
    if($manifest.schema -ne 1 -or @($manifest.files).Count -ne 2 -or 'cafe.bat' -cnotin @($manifest.files.name) -or 'HomeRemote.ps1' -cnotin @($manifest.files.name) -or $manifest.version -cne $version -or $manifest.packageSha256 -cne $files[$names[1]].Hash -or $manifest.packageBytes -ne $files[$names[1]].Size){throw 'Manifest refused.'}
    $stage='Proof'
    $proof=[ordered]@{}
    for($i=0;$i -lt 2;$i++){
        $key=@('ManifestProof','ZipProof')[$i]
        $proof[$key]=@('attestation','verify',$files[$names[$i]].Path,'--bundle',$files[$names[2]].Path,'--repo',$repo,
          '--signer-workflow',"$repo/.github/workflows/cafe-managed-github-release.yml",'--signer-digest',$source,
          '--source-ref',"refs/tags/$tag",'--source-digest',$source,'--cert-oidc-issuer','https://token.actions.githubusercontent.com',
          '--predicate-type','https://slsa.dev/provenance/v1','--deny-self-hosted-runners','--hostname','github.com')
    }
    if($nativeMode){
        Add-Type -Path (Join-Path $PSScriptRoot 'CafeHomeNativeProofObserver.cs') -ErrorAction Stop
        Observe-NativeProof $proof 'ProofNativeCold' ($first -ceq 'NativeSerial')
        # Genuine serial cryptographic check independent of observer receipts.
        $serial=Observe-Diagnostic $proof 'ProofSerial' $true
        foreach($key in $proof.Keys){if($serial[$key].Status -cnotin @('Success','SuccessWithStderr')){throw 'Serial proof refused.'}}
        Observe-NativeProof $proof 'ProofNativeWarm' $false
    }else{
        if($first -ceq 'Parallel'){Observe-Original $proof 'ProofCold'}
        if($first -ceq 'Instrumented'){$null=Observe-Diagnostic $proof 'ProofInstrumentedCold' $false}
        $serial=Observe-Diagnostic $proof 'ProofSerial' $true
        foreach($key in $proof.Keys){if($serial[$key].Status -cnotin @('Success','SuccessWithStderr')){throw 'Serial proof refused.'}}
        $null=Observe-Diagnostic $proof 'ProofInstrumented' $false
        Observe-Original $proof 'ProofWarm'
    }
    Write-Host 'Exact historical read diagnostic completed; no publication authority.'
}catch{
    Write-Host ("Exact historical diagnostic refused at fixed stage {0}." -f $stage)
    throw 'Read-only diagnostic incomplete; no publication authority.'
}finally{foreach($stream in $held){$stream.Dispose()}}
if($script:observedFailure){throw 'One or more diagnostic reads refused; no publication authority.'}
