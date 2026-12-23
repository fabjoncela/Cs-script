#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Get-CafeCorePromotionApproval([string]$Version,[string]$Receipt) {
    if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or -not $Receipt){
        throw 'The exact version and retained files must match protected standard-user pilot approval.'
    }
    $approvals=ConvertFrom-Json -InputObject $Receipt -ErrorAction Stop
    $match=@($approvals | Where-Object {$_.tag -ceq ('cafe-github-core-v'+$Version)})
    if($match.Count -ne 1){throw 'Core tag does not have exactly one protected standard-user pilot approval.'}
    $a=$match[0]
    foreach($key in @('source','manifestSha256','runtimeSha256','proofSha256','artifactSha256')){
        $width=if($key -ceq 'source'){40}else{64}
        if($a.$key -isnot [string] -or $a.$key -cnotmatch "\A[a-f0-9]{$width}\z"){throw 'Invalid Core promotion digest.'}
    }
    foreach($key in @('runId','artifactId')){
        if(($a.$key -isnot [int] -and $a.$key -isnot [long]) -or $a.$key -lt 1){throw 'Invalid Core promotion run or artifact ID.'}
    }
    return $a
}

function Assert-CafeCorePromotionRun($Approval,$Run,$Artifact,$Jobs) {
    if($Run.id -ne $Approval.runId -or $Run.head_branch -cne $Approval.tag -or $Run.head_sha -cne $Approval.source -or
       $Run.event -cne 'workflow_dispatch' -or $Run.status -cne 'completed' -or $Run.conclusion -cne 'success' -or
       $Run.path -cnotin @('.github/workflows/cafe-managed-github-release.yml',('.github/workflows/cafe-managed-github-release.yml@refs/tags/'+$Approval.tag)) -or
       $Run.repository.full_name -cne 'fabjoncela/Cs-script' -or $Run.head_repository.full_name -cne 'fabjoncela/Cs-script'){
        throw 'Core staging run differs from the approved successful tagged build.'
    }
    $candidate=@($Jobs | Where-Object {$_.name -ceq 'candidate' -and $_.conclusion -ceq 'success'})
    $publishers=@($Jobs | Where-Object {$_.name -cin @('publish-home','publish-core') -and $_.conclusion -cne 'skipped'})
    if($candidate.Count -ne 1 -or $publishers.Count){throw 'The original Core run must be build-only.'}
    if($Artifact.id -ne $Approval.artifactId -or $Artifact.name -cne 'cafe-github-runtime-review-not-for-install' -or
       $Artifact.expired -isnot [bool] -or $Artifact.expired -or $Artifact.digest -cne ('sha256:'+$Approval.artifactSha256) -or
       $Artifact.workflow_run.id -ne $Approval.runId -or $Artifact.workflow_run.head_sha -cne $Approval.source -or
       $Artifact.workflow_run.head_branch -cne $Approval.tag){
        throw 'Core runtime artifact is not the exact retained archive approved from the pilot.'
    }
}

function Assert-CafeCorePromotionFileHashes($Approval,[hashtable]$Files) {
    if($Files.Count -ne 3 -or
       $Files['cafe-core-runtime.manifest.json'].Hash -cne $Approval.manifestSha256 -or
       $Files['cafe-core-runtime.zip'].Hash -cne $Approval.runtimeSha256 -or
       $Files['runtime-proof.jsonl'].Hash -cne $Approval.proofSha256){
        throw 'Core files differ from the exact approved pilot bytes; refusing to publish a rebuild.'
    }
}
function Assert-CafeCoreRecentImmutabilityRead([string]$Timestamp,[DateTimeOffset]$Now) {
    $parsed=[DateTimeOffset]::MinValue
    if(-not [DateTimeOffset]::TryParseExact($Timestamp,'o',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$parsed) -or
       $parsed -gt $Now -or ($Now-$parsed).TotalMinutes -gt 10){
        throw 'The read-only repository release immutability check must have succeeded in the last ten minutes.'
    }
}
Export-ModuleMember -Function Get-CafeCorePromotionApproval,Assert-CafeCorePromotionRun,Assert-CafeCorePromotionFileHashes,Assert-CafeCoreRecentImmutabilityRead