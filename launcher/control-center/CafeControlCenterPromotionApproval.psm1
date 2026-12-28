#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Repo='fabjoncela/Cs-script'
$script:BuildWorkflow='.github/workflows/cafe-control-center-github-release-review.yml'
$script:AcceptanceWorkflow='.github/workflows/cafe-control-center-independent-acceptance.yml'
$script:Names=@('CafeControlCenter.ps1','control-center-proof.jsonl')
function Assert-CenterPromotionFields($Value,[string[]]$Names){
    if($Value -isnot [pscustomobject] -or @($Value.PSObject.Properties.Name).Count -ne $Names.Count -or
       @($Value.PSObject.Properties.Name | Where-Object {$_ -cnotin $Names}).Count){throw 'Unexpected independent promotion receipt fields.'}
}
function Assert-CenterPromotionDigest($Value,[int]$Length=64){
    if($Value -isnot [string] -or $Value -cnotmatch "\A[a-f0-9]{$Length}\z"){throw 'Expected exact promotion digest.'}
}
function Assert-CenterPromotionInt($Value,[long]$Max=[long]::MaxValue){
    if(($Value -isnot [int] -and $Value -isnot [long]) -or $Value -lt 1 -or $Value -gt $Max){throw 'Expected bounded positive promotion integer.'}
}
function Get-CafeCenterPromotionApproval([string]$Version,[string]$Receipt){
    if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or -not $Receipt -or $Receipt.Length -gt 64KB){throw 'Independent promotion requires exact protected owner approval.'}
    $date=[DateTime]::MinValue
    if(-not [DateTime]::TryParseExact($Version.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)){throw 'Invalid independent version.'}
    $tag='cafe-github-control-center-v'+$Version
    $rows=ConvertFrom-Json -InputObject $Receipt -ErrorAction Stop
    if(@($rows).Count -gt 25){throw 'Too many protected promotion receipts.'}
    $approvedRows=@($rows | Where-Object {$_.tag -ceq $tag})
    if($approvedRows.Count -ne 1){throw 'Expected unique protected independent promotion approval.'}
    $r=$approvedRows[0]
    $fields=@('schema','tag','source','runId','runAttempt','artifactId','artifactSha256','artifactBytes','companionSha256','companionBytes','proofSha256','proofBytes','acceptance')
    Assert-CenterPromotionFields $r $fields
    if($r.schema -isnot [int] -or $r.schema -ne 1){throw 'Unsupported independent promotion approval schema.'}
    Assert-CenterPromotionDigest $r.source 40
    foreach($key in @('artifactSha256','companionSha256','proofSha256')){Assert-CenterPromotionDigest $r.$key}
    foreach($key in @('runId','runAttempt','artifactId')){Assert-CenterPromotionInt $r.$key}
    Assert-CenterPromotionInt $r.artifactBytes 5MB;Assert-CenterPromotionInt $r.companionBytes 128KB;Assert-CenterPromotionInt $r.proofBytes 4MB
    $a=$r.acceptance
    Assert-CenterPromotionFields $a @('source','runId','runAttempt','artifactId','artifactBytes','artifactSha256','receiptSha256','pairedEvidenceSha256','ownerEnrollmentSha256')
    Assert-CenterPromotionDigest $a.source 40
    foreach($key in @('artifactSha256','receiptSha256','pairedEvidenceSha256','ownerEnrollmentSha256')){Assert-CenterPromotionDigest $a.$key}
    foreach($key in @('runId','runAttempt','artifactId')){Assert-CenterPromotionInt $a.$key}
    Assert-CenterPromotionInt $a.artifactBytes 1MB
    if($a.runId -eq $r.runId -or $a.artifactId -eq $r.artifactId){throw 'Independent acceptance must be a separate retained run.'}
    return $r
}
function Assert-CafeCenterPromotionBuild($Approval,$Run,$Artifact,$Jobs,$Listed){
    if($Run.id -ne $Approval.runId -or $Run.run_attempt -ne $Approval.runAttempt -or $Run.head_branch -cne $Approval.tag -or
       $Run.head_sha -cne $Approval.source -or $Run.event -cne 'workflow_dispatch' -or $Run.status -cne 'completed' -or $Run.conclusion -cne 'success' -or
       $Run.path -cnotin @($script:BuildWorkflow,($script:BuildWorkflow+'@refs/tags/'+$Approval.tag)) -or
       $Run.repository.full_name -cne $script:Repo -or $Run.head_repository.full_name -cne $script:Repo -or @($Jobs).Count -ne 3){throw 'Unexpected independent build run.'}
    foreach($name in @('fixtures','preflight','candidate')){
        $job=@($Jobs | Where-Object {$_.name -ceq $name})
        if($job.Count -ne 1 -or $job[0].run_attempt -ne $Approval.runAttempt -or $job[0].conclusion -cne 'success'){throw 'Exact independent build jobs not all successful.'}
    }
    $name='cafe-control-center-independent-review-not-installed-'+$Approval.runId
    Assert-CenterPromotionArtifact $Approval $Run $Artifact $Listed $name $Approval.tag
}
function Assert-CenterPromotionArtifact($Coordinates,$Run,$Artifact,$Listed,[string]$Name,[string]$Branch){
    if($Artifact.id -ne $Coordinates.artifactId -or $Artifact.name -cne $Name -or $Artifact.expired -isnot [bool] -or $Artifact.expired -or
       $Artifact.digest -cne ('sha256:'+$Coordinates.artifactSha256) -or $Artifact.size_in_bytes -ne $Coordinates.artifactBytes -or
       $Artifact.workflow_run.id -ne $Coordinates.runId -or $Artifact.workflow_run.head_sha -cne $Coordinates.source -or $Artifact.workflow_run.head_branch -cne $Branch -or
       $Artifact.workflow_run.repository_id -ne $Run.repository.id -or $Artifact.workflow_run.head_repository_id -ne $Run.head_repository.id -or
       $Listed.total_count -ne 1 -or @($Listed.artifacts).Count -ne 1 -or $Listed.artifacts[0].id -ne $Coordinates.artifactId){throw 'Exact unique unexpired archive not confirmed.'}
}
function Assert-CafeCenterPromotionAcceptance($Approval,$Run,$Artifact,$Jobs,$Listed,$Receipt){
    $a=$Approval.acceptance
    if($Run.id -ne $a.runId -or $Run.run_attempt -ne $a.runAttempt -or $Run.head_branch -cne 'main' -or $Run.head_sha -cne $a.source -or
       $Run.event -cne 'workflow_dispatch' -or $Run.status -cne 'completed' -or $Run.conclusion -cne 'success' -or
       $Run.path -cnotin @($script:AcceptanceWorkflow,($script:AcceptanceWorkflow+'@refs/heads/main')) -or
       $Run.repository.full_name -cne $script:Repo -or $Run.head_repository.full_name -cne $script:Repo -or @($Jobs).Count -ne 2){throw 'Separate exact acceptance run missing.'}
    foreach($name in @('native-disposable','paired-evidence-review')){
        $job=@($Jobs | Where-Object {$_.name -ceq $name})
        if($job.Count -ne 1 -or $job[0].run_attempt -ne $a.runAttempt -or $job[0].conclusion -cne 'success'){throw 'Native/paired acceptance not both passed.'}
    }
    Assert-CenterPromotionArtifact $a $Run $Artifact $Listed ('cafe-control-center-independent-acceptance-'+$a.runId) 'main'
    Assert-CenterPromotionFields $Receipt @('schema','tag','source','companionSha256','proofSha256','pairedEvidenceSha256','ownerEnrollmentSha256','disposableNative','pairedSameBytes','ownerEnrollment')
    if($Receipt.schema -isnot [int] -or $Receipt.schema -ne 1 -or $Receipt.tag -cne $Approval.tag -or $Receipt.source -cne $Approval.source -or
       $Receipt.companionSha256 -cne $Approval.companionSha256 -or $Receipt.proofSha256 -cne $Approval.proofSha256 -or
       $Receipt.pairedEvidenceSha256 -cne $a.pairedEvidenceSha256 -or $Receipt.ownerEnrollmentSha256 -cne $a.ownerEnrollmentSha256 -or
       $Receipt.disposableNative -cne 'ExactNativeSelectionAndRollbackVerified' -or $Receipt.pairedSameBytes -cne 'ExactPairedSameBytesVerified' -or
       $Receipt.ownerEnrollment -cne 'ExplicitLocalIndependentEnrollmentVerified'){throw 'Exact native, paired and separate owner-enrollment evidence was not accepted.'}
}
function Assert-CafeCenterPromotionEnvironment($Environment,$BranchPolicies,$Immutable){
    if($Environment.name -cne 'cafe-control-center-production' -or $Immutable.enabled -isnot [bool] -or -not $Immutable.enabled -or
       $Environment.deployment_branch_policy.custom_branch_policies -isnot [bool] -or -not $Environment.deployment_branch_policy.custom_branch_policies -or
       $Environment.deployment_branch_policy.protected_branches -isnot [bool] -or $Environment.deployment_branch_policy.protected_branches -or
       $BranchPolicies.total_count -ne 1 -or @($BranchPolicies.branch_policies).Count -ne 1 -or $BranchPolicies.branch_policies[0].name -cne 'main' -or
       $BranchPolicies.branch_policies[0].type -cne 'branch'){throw 'Dedicated main-only protected environment or immutable release setting missing.'}
    $reviewers=@($Environment.protection_rules | Where-Object {$_.type -ceq 'required_reviewers'})
    if($reviewers.Count -ne 1 -or $reviewers[0].prevent_self_review -isnot [bool] -or -not $reviewers[0].prevent_self_review -or
       @($reviewers[0].reviewers).Count -lt 1){throw 'Separate environment reviewer protection is required.'}
}
function Assert-CafeCenterPromotionFiles($Approval,[hashtable]$Files){
    if($Files.Count -ne 2 -or $Files['CafeControlCenter.ps1'].Hash -cne $Approval.companionSha256 -or $Files['CafeControlCenter.ps1'].Size -ne $Approval.companionBytes -or
       $Files['control-center-proof.jsonl'].Hash -cne $Approval.proofSha256 -or $Files['control-center-proof.jsonl'].Size -ne $Approval.proofBytes){throw 'Exact retained companion/proof bytes differ from approved artifact.'}
}
function Assert-CafeCenterPromotionRelease($Approval,$Release,[hashtable]$Files,[bool]$Draft,[long]$ExpectedId,[string[]]$ExpectedNames=$script:Names){
    if($ExpectedId -lt 1 -or ($Release.id -isnot [int] -and $Release.id -isnot [long]) -or $Release.id -ne $ExpectedId -or
       $Release.tag_name -cne $Approval.tag -or $Release.draft -isnot [bool] -or $Release.draft -ne $Draft -or
       $Release.prerelease -isnot [bool] -or -not $Release.prerelease -or
       $Release.immutable -isnot [bool] -or $Release.immutable -eq $Draft -or
       ($Draft -and $null -ne $Release.published_at) -or (-not $Draft -and ($Release.published_at -isnot [string] -or [string]::IsNullOrWhiteSpace($Release.published_at))) -or @($Release.assets).Count -ne $ExpectedNames.Count -or
       (-not $Draft -and $ExpectedNames.Count -ne $script:Names.Count) -or @($ExpectedNames|Where-Object {$_ -cnotin $script:Names}).Count -or
       @($ExpectedNames|Select-Object -Unique).Count -ne $ExpectedNames.Count){throw 'Unexpected independent release state.'}
    $seen=@{};$ids=@{}
    foreach($asset in $Release.assets){
        if($asset.name -cnotin $ExpectedNames -or $seen.ContainsKey($asset.name) -or $asset.state -cne 'uploaded' -or
           ($asset.id -isnot [int] -and $asset.id -isnot [long]) -or $asset.id -lt 1 -or $ids.ContainsKey($asset.id) -or
           ($asset.size -isnot [int] -and $asset.size -isnot [long]) -or
           $asset.size -ne $Files[$asset.name].Size -or $asset.digest -cne ('sha256:'+$Files[$asset.name].Hash)){throw 'Unexpected independent released asset.'}
        $seen[$asset.name]=$true;$ids[$asset.id]=$true
    }
}
function Assert-CafeCenterDestinationInventory([string]$Tag,[int]$ExitCode,[object[]]$Rows,[long]$ExpectedId=0){
    if($Tag -cnotmatch '\Acafe-github-control-center-v[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or $ExitCode -ne 0 -or $ExpectedId -lt 0){throw 'Independent release inventory could not be verified.'}
    $matching=@();$ids=@{};$tags=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($row in $Rows){
        if($row -isnot [string] -or $row -cnotmatch '\A([^\s]+)\t([1-9][0-9]{0,18})\z'){throw 'Malformed independent release inventory.'}
        $rowTag=$Matches[1];$rowId=[long]$Matches[2]
        if($ids.ContainsKey($rowId) -or -not $tags.Add($rowTag)){throw 'Ambiguous independent release inventory.'}
        $ids[$rowId]=$true
        if($rowTag -ceq $Tag){$matching+=@($rowId)}
    }
    if(($ExpectedId -eq 0 -and $matching.Count -ne 0) -or
       ($ExpectedId -ne 0 -and ($matching.Count -ne 1 -or $matching[0] -ne $ExpectedId))){throw 'Independent release destination occupied, changed or ambiguous; inspect before continuing.'}
}
function Get-CafeCenterLatestIdentity($Release){
    # Immutable public Web Runner identity including exact asset IDs and digests;
    # comparing the tag alone does not establish that Latest remained unchanged.
    if(($Release.id -isnot [int] -and $Release.id -isnot [long]) -or $Release.id -lt 1 -or
       $Release.tag_name -isnot [string] -or $Release.tag_name -cnotmatch '\Acafelauncher-web-runner-v[0-9]+\.[0-9]+\.[0-9]+\z' -or
       $Release.draft -isnot [bool] -or $Release.draft -or $Release.prerelease -isnot [bool] -or $Release.prerelease -or
       $Release.immutable -isnot [bool] -or -not $Release.immutable -or -not $Release.published_at -or @($Release.assets).Count -lt 1){throw 'Latest immutable Web Runner identity is uncertain.'}
    $seen=@{};$ids=@{}
    $rows=@(foreach($asset in ($Release.assets|Sort-Object -Property name)){
        if(($asset.id -isnot [int] -and $asset.id -isnot [long]) -or $asset.id -lt 1 -or
           ($asset.size -isnot [int] -and $asset.size -isnot [long]) -or $asset.size -lt 1 -or
           $asset.name -isnot [string] -or -not $asset.name -or $asset.digest -cnotmatch '\Asha256:[a-f0-9]{64}\z' -or
           $asset.state -cne 'uploaded' -or $seen.ContainsKey($asset.name) -or $ids.ContainsKey($asset.id)){throw 'Latest immutable asset identity is uncertain.'}
        $seen[$asset.name]=$true;$ids[$asset.id]=$true
        [ordered]@{id=$asset.id;name=$asset.name;size=$asset.size;digest=$asset.digest}
    })
    $canonical=[ordered]@{id=$Release.id;tag=$Release.tag_name;immutable=$true;assets=$rows}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $canonical -Depth 5 -Compress)))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
Export-ModuleMember -Function Get-CafeCenterPromotionApproval,Assert-CafeCenterPromotionBuild,Assert-CafeCenterPromotionAcceptance,Assert-CafeCenterPromotionEnvironment,Assert-CafeCenterPromotionFiles,Assert-CafeCenterPromotionRelease,Assert-CafeCenterDestinationInventory,Get-CafeCenterLatestIdentity
