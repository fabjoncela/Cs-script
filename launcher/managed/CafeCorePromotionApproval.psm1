#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Get-CafeCorePromotionApproval([string]$Version,[string]$Receipt,[ValidateSet('Runtime','Setup')][string]$Package='Runtime') {
    if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or -not $Receipt){
        throw 'The exact version and retained files must match protected standard-user pilot approval.'
    }
    $approvals=ConvertFrom-Json -InputObject $Receipt -ErrorAction Stop
    $match=@($approvals | Where-Object {$_.tag -ceq ('cafe-github-core-v'+$Version)})
    if($match.Count -ne 1){throw 'Core tag does not have exactly one protected standard-user pilot approval.'}
    $a=$match[0]
    $digestKeys=@('source','manifestSha256','runtimeSha256','proofSha256','artifactSha256')
    $idKeys=@('runId','artifactId')
    if($Package -ceq 'Setup'){
        $digestKeys+=@('setupSha256','setupProofSha256','setupArtifactSha256')
        $idKeys+='setupArtifactId'
    }
    foreach($key in $digestKeys){
        $width=if($key -ceq 'source'){40}else{64}
        if($a.$key -isnot [string] -or $a.$key -cnotmatch "\A[a-f0-9]{$width}\z"){throw 'Invalid Core promotion digest.'}
    }
    foreach($key in $idKeys){
        if(($a.$key -isnot [int] -and $a.$key -isnot [long]) -or $a.$key -lt 1){throw 'Invalid Core promotion run or artifact ID.'}
    }
    $selected=if($Package -ceq 'Setup'){
        @($a.setupArtifactId,$a.setupArtifactSha256,'cafe-github-core-setup-not-activated')
    }else{
        @($a.artifactId,$a.artifactSha256,'cafe-github-runtime-review-not-for-install')
    }
    $a|Add-Member -NotePropertyName SelectedArtifactId -NotePropertyValue $selected[0]
    $a|Add-Member -NotePropertyName SelectedArtifactSha256 -NotePropertyValue $selected[1]
    $a|Add-Member -NotePropertyName SelectedArtifactName -NotePropertyValue $selected[2]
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
    if($Artifact.id -ne $Approval.SelectedArtifactId -or $Artifact.name -cne $Approval.SelectedArtifactName -or
       $Artifact.expired -isnot [bool] -or $Artifact.expired -or $Artifact.digest -cne ('sha256:'+$Approval.SelectedArtifactSha256) -or
       $Artifact.workflow_run.id -ne $Approval.runId -or $Artifact.workflow_run.head_sha -cne $Approval.source -or
       $Artifact.workflow_run.head_branch -cne $Approval.tag){
        throw 'Core artifact is not the exact retained archive approved from the pilot.'
    }
}

function Assert-CafeCorePromotionFileHashes($Approval,[hashtable]$Files) {
    if($Approval.SelectedArtifactName -ceq 'cafe-github-core-setup-not-activated'){
        if($Files.Count -ne 2 -or $Files['cafe-core-setup.zip'].Hash -cne $Approval.setupSha256 -or
           $Files['core-setup-proof.jsonl'].Hash -cne $Approval.setupProofSha256){
            throw 'Core setup files differ from the exact approved pilot bytes; refusing to publish a rebuild.'
        }
        return
    }
    if($Files.Count -ne 3 -or
       $Files['cafe-core-runtime.manifest.json'].Hash -cne $Approval.manifestSha256 -or
       $Files['cafe-core-runtime.zip'].Hash -cne $Approval.runtimeSha256 -or
       $Files['runtime-proof.jsonl'].Hash -cne $Approval.proofSha256){
        throw 'Core runtime files differ from the exact approved pilot bytes; refusing to publish a rebuild.'
    }
}

function Assert-CafeCoreRecentImmutabilityRead([string]$Timestamp,[DateTimeOffset]$Now) {
    $parsed=[DateTimeOffset]::MinValue
    if(-not [DateTimeOffset]::TryParseExact($Timestamp,'o',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$parsed) -or
       $parsed -gt $Now -or ($Now-$parsed).TotalMinutes -gt 10){
        throw 'The read-only repository release immutability check must have succeeded in the last ten minutes.'
    }
}
function Get-CafeCoreSetupDestinationProbe([int]$ExitCode,[object[]]$Response) {
    # gh --include returns the HTTP status even when its request fails.
    # Never confuse transport/auth failures or a misleading stderr message
    # with the explicit API "tag missing" response.
    $statuses=@($Response | ForEach-Object {[string]$_} | Where-Object {$_ -cmatch '\AHTTP/[0-9]+(?:\.[0-9]+)? [0-9]{3}(?: |$)'})
    if($statuses.Count -ne 1){throw 'Setup tag request did not return one HTTP status.'}
    if($ExitCode -eq 0 -and $statuses[0] -cmatch '\AHTTP/[0-9]+(?:\.[0-9]+)? 200(?: |$)'){return 'Present'}
    if($ExitCode -ne 0 -and $statuses[0] -cmatch '\AHTTP/[0-9]+(?:\.[0-9]+)? 404(?: |$)'){return 'Missing'}
    throw 'Setup tag request failed; refusing to create a tag.'
}
function Get-CafeCoreReleaseInventoryState([string]$Tag,[int]$ExitCode,[object[]]$Rows,[long]$ExpectedReleaseId=0) {
    if($Tag -cnotmatch '\Acafe-github-core(?:-setup)?-v[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or $ExitCode -ne 0 -or $ExpectedReleaseId -lt 0){throw 'Core release inventory could not be verified.'}
    $matching=@()
    foreach($row in $Rows){
        if([string]$row -cnotmatch '\A([^\s]+)\t([1-9][0-9]{0,18})\z'){throw 'Malformed Core release inventory response.'}
        $rowTag=$Matches[1];$rowId=[long]$Matches[2]
        if($ExpectedReleaseId -gt 0 -and $rowId -eq $ExpectedReleaseId -and $rowTag -cne $Tag){
            throw 'Core release destination is occupied, changed or ambiguous; inspect before continuing.'
        }
        if($rowTag -ceq $Tag){$matching+=@($rowId)}
    }
    # A successful, well-formed list can briefly omit the newly returned own
    # draft. No other mismatch, malformed data or API error is retryable.
    if($ExpectedReleaseId -gt 0 -and $matching.Count -eq 0){return 'MissingExpected'}
    if(($ExpectedReleaseId -eq 0 -and $matching.Count -ne 0) -or
       ($ExpectedReleaseId -ne 0 -and ($matching.Count -ne 1 -or $matching[0] -ne $ExpectedReleaseId))){
        throw 'Core release destination is occupied, changed or ambiguous; inspect before continuing.'
    }
    return 'Exact'
}
function Assert-CafeCoreReleaseInventory([string]$Tag,[int]$ExitCode,[object[]]$Rows,[long]$ExpectedReleaseId=0) {
    if((Get-CafeCoreReleaseInventoryState $Tag $ExitCode $Rows $ExpectedReleaseId) -cne 'Exact'){
        throw 'Core release destination is occupied, changed or ambiguous; inspect before continuing.'
    }
}
function Wait-CafeCoreCreatedDraftInventory([string]$Tag,[long]$ExpectedReleaseId,[scriptblock]$ReadInventory,[scriptblock]$AssertPristineDraft,[scriptblock]$Delay={Start-Sleep -Seconds 2}) {
    if($ExpectedReleaseId -lt 1 -or -not $ReadInventory -or -not $AssertPristineDraft -or -not $Delay){throw 'Exact newly created draft inventory check required.'}
    # At most four read-only observations, three two-second waits. An absent
    # list row never authorizes a mutation. Validate the pristine exact own ID
    # before EACH list observation; all other ambiguities fail immediately.
    for($i=0;$i -lt 4;$i++){
        & $AssertPristineDraft $ExpectedReleaseId
        $snapshot=& $ReadInventory
        if($snapshot -isnot [pscustomobject] -or $snapshot.ExitCode -isnot [int] -or $snapshot.Rows -isnot [array]){
            throw 'Core release inventory could not be verified.'
        }
        $state=Get-CafeCoreReleaseInventoryState $Tag $snapshot.ExitCode $snapshot.Rows $ExpectedReleaseId
        if($state -ceq 'Exact'){return}
        if($state -cne 'MissingExpected' -or $i -eq 3){throw 'Exact created Core draft did not appear in bounded release inventory; inspect before continuing.'}
        & $Delay
    }
}
# The protected approval supplies exactly one complete release-set row. Freeze
# it once and pass identical bytes to every preflight/publication invocation.
function Get-CafeCorePairedPromotionReceipt([string]$Version,[string]$Receipt){
    $rt=Get-CafeCorePromotionApproval $Version $Receipt Runtime
    $st=Get-CafeCorePromotionApproval $Version $Receipt Setup
    $fields=@('tag','source','runId','artifactId','artifactSha256','manifestSha256','runtimeSha256','proofSha256','setupArtifactId','setupArtifactSha256','setupSha256','setupProofSha256')
    $row=[ordered]@{}
    foreach($field in $fields){
        if($rt.$field -cne $st.$field){throw 'Runtime and Setup approval identities differ.'}
        $row[$field]=$rt.$field
    }
    if(@($rt.PSObject.Properties).Count -ne ($fields.Count+3) -or $rt.artifactId -eq $rt.setupArtifactId -or $rt.artifactSha256 -ceq $rt.setupArtifactSha256){throw 'A complete distinct Core package pair is required.'}
    return ('['+(ConvertTo-Json -InputObject $row -Compress)+']')
}
function Invoke-CafeCorePairedPromotion([string]$Version,[string]$Receipt,[scriptblock]$Publish){
    if(-not $Publish){throw 'Fixed Core publisher is required.'}
    $frozen=Get-CafeCorePairedPromotionReceipt $Version $Receipt
    foreach($package in 'Runtime','Setup'){& $Publish $package $true $frozen}
    foreach($package in 'Runtime','Setup'){& $Publish $package $false $frozen}
}
Export-ModuleMember -Function Get-CafeCorePromotionApproval,Assert-CafeCorePromotionRun,Assert-CafeCorePromotionFileHashes,Assert-CafeCoreRecentImmutabilityRead,Get-CafeCoreSetupDestinationProbe,Assert-CafeCoreReleaseInventory,Wait-CafeCoreCreatedDraftInventory,Get-CafeCorePairedPromotionReceipt,Invoke-CafeCorePairedPromotion
