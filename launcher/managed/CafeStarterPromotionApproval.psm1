#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Get-CafeStarterPromotionRecord($Record){
    $common=@('tag','source','runId','artifactId','artifactSha256','manifestSha256','runtimeSha256','proofSha256','approvalKind')
    if($Record.approvalKind -ceq 'PairedBaseline'){$required=$common+@('pairedTrialEvidenceSha256')}
    elseif($Record.approvalKind -ceq 'DisposableUpdate'){$required=$common+@('candidateTestEvidenceSha256','baselineTag')}
    else{throw 'Unknown Starter approval kind.'}
    if(@($Record.PSObject.Properties.Name).Count -ne $required.Count){throw 'Unexpected Starter approval shape.'}
    foreach($key in $required){if($key -cnotin $Record.PSObject.Properties.Name){throw 'Incomplete Starter approval.'}}
    if($Record.tag -cnotmatch '\Acafe-github-starter-v([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})\z'){throw 'Invalid Starter tag.'}
    $version=[version]$Matches[1]
    if($version -lt [version]'2026.12.23.2'){throw 'Starter version below supported floor.'}
    $hashKeys=@('source','artifactSha256','manifestSha256','runtimeSha256','proofSha256')
    if($Record.approvalKind -ceq 'PairedBaseline'){$hashKeys+='pairedTrialEvidenceSha256'}else{$hashKeys+='candidateTestEvidenceSha256'}
    foreach($key in $hashKeys){
        $width=if($key -ceq 'source'){40}else{64}
        if($Record.$key -isnot [string] -or $Record.$key -cnotmatch "\A[a-f0-9]{$width}\z"){throw 'Invalid Starter approval digest.'}
    }
    foreach($key in @('runId','artifactId')){
        if(($Record.$key -isnot [int] -and $Record.$key -isnot [long]) -or $Record.$key -lt 1){throw 'Invalid retained run or artifact ID.'}
    }
    return $Record
}
function Get-CafeStarterPromotionApproval([string]$Version,[string]$Receipt){
    if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or -not $Receipt){throw 'Expected exact protected Starter approval.'}
    $records=ConvertFrom-Json -InputObject $Receipt -ErrorAction Stop
    if($records -isnot [array] -or $records.Count -lt 1){throw 'Expected nonempty Starter approval array.'}
    $seen=@{}
    foreach($record in $records){
        $null=Get-CafeStarterPromotionRecord $record
        if($seen.ContainsKey($record.tag)){throw 'Duplicate protected Starter approval.'}
        $seen[$record.tag]=$record
    }
    $tag='cafe-github-starter-v'+$Version
    if(-not $seen.ContainsKey($tag)){throw 'No exact protected Starter approval.'}
    $selected=$seen[$tag]
    $baseline=$null
    if($selected.approvalKind -ceq 'DisposableUpdate'){
        if($selected.baselineTag -isnot [string] -or -not $seen.ContainsKey($selected.baselineTag)){throw 'Missing protected paired baseline approval.'}
        $baseline=$seen[$selected.baselineTag]
        if($baseline.approvalKind -cne 'PairedBaseline' -or
            [version]$Version -le [version]$baseline.tag.Substring('cafe-github-starter-v'.Length)){throw 'Update requires an older genuinely paired baseline.'}
        # Separate exact artifacts; a test fixture or baseline may never be
        # relabelled as a newer package.
        if($selected.runId -eq $baseline.runId -or $selected.artifactId -eq $baseline.artifactId -or
           $selected.runtimeSha256 -ceq $baseline.runtimeSha256 -or $selected.manifestSha256 -ceq $baseline.manifestSha256 -or
           $selected.proofSha256 -ceq $baseline.proofSha256){throw 'Update cannot reuse baseline artifact bytes.'}
    }
    [pscustomobject]@{Selected=$selected;Baseline=$baseline}
}
function Assert-CafeStarterPromotionRun($Approval,$Run,$Artifact,$Jobs){
    $workflow='.github/workflows/cafe-starter-github-release.yml'
    if($Run.id -ne $Approval.runId -or $Run.head_sha -cne $Approval.source -or $Run.head_branch -cne $Approval.tag -or
       $Run.status -cne 'completed' -or $Run.conclusion -cne 'success' -or $Run.event -cne 'workflow_dispatch' -or
       $Run.path -cnotin @($workflow,($workflow+'@refs/tags/'+$Approval.tag)) -or
       $Run.repository.full_name -cne 'fabjoncela/Cs-script' -or $Run.head_repository.full_name -cne 'fabjoncela/Cs-script'){throw 'Wrong exact Starter build-only run.'}
    if(@($Jobs|Where-Object {$_.name -ceq 'fixtures' -and $_.conclusion -ceq 'success'}).Count -ne 1 -or
       @($Jobs|Where-Object {$_.name -ceq 'candidate' -and $_.conclusion -ceq 'success'}).Count -ne 1 -or
       @($Jobs|Where-Object {$_.name -cin @('publish','legacy-publish-refused') -and $_.conclusion -cne 'skipped'}).Count){throw 'Starter must be a successful build-only fixture and candidate run.'}
    if($Artifact.id -ne $Approval.artifactId -or $Artifact.name -cne 'cafe-github-starter-pilot-inputs' -or
       $Artifact.expired -isnot [bool] -or $Artifact.expired -or $Artifact.digest -cne ('sha256:'+$Approval.artifactSha256) -or
       $Artifact.workflow_run.id -ne $Approval.runId -or $Artifact.workflow_run.head_sha -cne $Approval.source -or
       $Artifact.workflow_run.head_branch -cne $Approval.tag){throw 'Wrong exact retained Starter artifact.'}
}
function Get-CafeStarterApprovalFiles($Approval){
    return @{'cafe-starter-runtime.manifest.json'=$Approval.manifestSha256;'cafe-starter-runtime.zip'=$Approval.runtimeSha256;'runtime-proof.jsonl'=$Approval.proofSha256}
}
function Assert-CafeStarterPromotionAssets($Release,$Approval,[bool]$Draft,[hashtable]$VerifiedFiles){
    $wanted=Get-CafeStarterApprovalFiles $Approval
    if($Release.tag_name -cne $Approval.tag -or $Release.draft -isnot [bool] -or $Release.draft -ne $Draft -or
       $Release.prerelease -isnot [bool] -or -not $Release.prerelease -or
       $Release.immutable -isnot [bool] -or $Release.immutable -eq $Draft -or
       ($Draft -and $Release.published_at) -or (-not $Draft -and -not $Release.published_at) -or
       @($Release.assets).Count -ne $wanted.Count){throw 'Starter release state or assets mismatch.'}
    $seen=@{};$ids=@{}
    foreach($a in $Release.assets){
        if(($a.id -isnot [int] -and $a.id -isnot [long]) -or $a.id -lt 1 -or $ids.ContainsKey($a.id) -or
           $a.name -cnotin $wanted.Keys -or $seen.ContainsKey($a.name) -or $a.state -cne 'uploaded' -or
           $a.digest -cne ('sha256:'+$wanted[$a.name]) -or ($VerifiedFiles -and $a.size -ne $VerifiedFiles[$a.name].Size)){throw 'Starter release asset identity, digest or size mismatch.'}
        $seen[$a.name]=$true;$ids[$a.id]=$true
    }
}
Export-ModuleMember -Function Get-CafeStarterPromotionApproval,Assert-CafeStarterPromotionRun,Get-CafeStarterApprovalFiles,Assert-CafeStarterPromotionAssets
