#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:HomeArtifactName='cafe-github-runtime-review-not-for-install'
function Get-CafeHomePromotionApproval([string]$Version,[string]$Receipt) {
    if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or -not $Receipt){
        throw 'The exact Home tag and retained bytes require protected Home approval.'
    }
    $wanted='cafe-github-home-v'+$Version
    $rows=ConvertFrom-Json -InputObject $Receipt -ErrorAction Stop
    $match=@($rows | Where-Object {$_.tag -ceq $wanted})
    if($match.Count -ne 1){throw 'The exact Home tag must have one protected pilot approval.'}
    $approval=$match[0]
    $digests=@('source','artifactSha256','manifestSha256','runtimeSha256','proofSha256')
    $ids=@('runId','artifactId','runAttempt')
    $fields=@('tag')+$digests+$ids
    if(@($approval.PSObject.Properties.Name | Where-Object {$_ -cnotin $fields}).Count){throw 'Unexpected Home approval field.'}
    foreach($key in $digests){
        $width=if($key -ceq 'source'){40}else{64}
        if($approval.$key -isnot [string] -or $approval.$key -cnotmatch "\A[a-f0-9]{$width}\z"){throw 'Invalid Home promotion digest.'}
    }
    foreach($key in $ids){
        if(($approval.$key -isnot [int] -and $approval.$key -isnot [long]) -or $approval.$key -lt 1){
            throw 'Invalid Home promotion run, attempt or artifact ID.'
        }
    }
    $approval
}
function Assert-CafeHomePromotionRun($Approval,$Run,$Artifact,$Jobs,$Listed) {
    if($Run.id -ne $Approval.runId -or $Run.run_attempt -ne $Approval.runAttempt -or
       $Run.head_branch -cne $Approval.tag -or $Run.head_sha -cne $Approval.source -or
       $Run.event -cne 'workflow_dispatch' -or $Run.status -cne 'completed' -or $Run.conclusion -cne 'success' -or
       $Run.path -cnotin @('.github/workflows/cafe-managed-github-release.yml',('.github/workflows/cafe-managed-github-release.yml@refs/tags/'+$Approval.tag)) -or
       $Run.repository.full_name -cne 'fabjoncela/Cs-script' -or $Run.head_repository.full_name -cne 'fabjoncela/Cs-script'){
        throw 'Home staging run does not match the approved tagged, successful build attempt.'
    }
    foreach($name in @('fixtures','candidate')){
        $job=@($Jobs | Where-Object {$_.name -ceq $name})
        if($job.Count -ne 1 -or $job[0].run_attempt -ne $Approval.runAttempt -or $job[0].conclusion -cne 'success'){
            throw 'Both fixture and candidate jobs must have passed in the approved Home build attempt.'
        }
    }
    foreach($job in @($Jobs | Where-Object {$_.name -cmatch 'publish|promote'})){
        if($job.conclusion -cne 'skipped'){throw 'The approved source run must be build-only.'}
    }
    if($Artifact.id -ne $Approval.artifactId -or $Artifact.name -cne $script:HomeArtifactName -or
       $Artifact.expired -isnot [bool] -or $Artifact.expired -or
       $Artifact.digest -cne ('sha256:'+$Approval.artifactSha256) -or
       $Artifact.workflow_run.id -ne $Approval.runId -or $Artifact.workflow_run.head_sha -cne $Approval.source -or
       $Artifact.workflow_run.head_branch -cne $Approval.tag -or
       $Listed.total_count -ne 1 -or @($Listed.artifacts).Count -ne 1 -or $Listed.artifacts[0].id -ne $Approval.artifactId){
        throw 'Did not find a unique, unexpired retained Home archive with the approved exact digest.'
    }
}
function Assert-CafeHomePromotionFileHashes($Approval,[hashtable]$Files) {
    if($Files.Count -ne 3 -or
       $Files['cafe-home-runtime.manifest.json'].Hash -cne $Approval.manifestSha256 -or
       $Files['cafe-home-runtime.zip'].Hash -cne $Approval.runtimeSha256 -or
       $Files['runtime-proof.jsonl'].Hash -cne $Approval.proofSha256){
        throw 'Home runtime or proof differs from the approved exact artifact; refusing to publish a rebuild.'
    }
}
Export-ModuleMember -Function Get-CafeHomePromotionApproval,Assert-CafeHomePromotionRun,Assert-CafeHomePromotionFileHashes
