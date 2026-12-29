#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'CafeCorePromotionApproval.psm1') -Force -DisableNameChecking
function Assert-Rejected([scriptblock]$Try,[string]$Reason) {
    try{& $Try}catch{return}
    throw "Accepted $Reason before upload."
}
$first=[ordered]@{tag='cafe-github-core-v2026.12.22.4';source='1'*40;runId=51295823258;artifactId=17646262533;
    artifactSha256='a'*64;manifestSha256='b'*64;runtimeSha256='c'*64;proofSha256='d'*64;
    setupArtifactId=17647710005;setupArtifactSha256='4'*64;setupSha256='5'*64;setupProofSha256='6'*64}
$second=[ordered]@{tag='cafe-github-core-v2026.12.22.5';source='1'*40;runId=51295840087;artifactId=17646377827;
    artifactSha256='e'*64;manifestSha256='f'*64;runtimeSha256='2'*64;proofSha256='3'*64}
$receipt=ConvertTo-Json -InputObject @($first,$second) -Compress
$a=Get-CafeCorePromotionApproval '2026.12.22.4' $receipt
$b=Get-CafeCorePromotionApproval '2026.12.22.5' $receipt
if($a.runId -ne $first.runId -or $b.runId -ne $second.runId){throw 'Two versions sharing a source did not select distinct artifacts.'}
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.6' $receipt} 'unapproved same-source release'
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.4' (ConvertTo-Json -InputObject @($first,$first) -Compress)} 'duplicate receipt'
Assert-Rejected {Get-CafeCorePromotionApproval 'v0.7.15' $receipt} 'Web Runner version'
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.4' ($receipt.Replace('cafe-github-core-v','cafe-github-home-v'))} 'Home receipt'
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.4' ($receipt.Replace(('b'*64),('b'*63)))} 'invalid digest'
$id=[pscustomobject]@{full_name='fabjoncela/Cs-script'}
$r=[pscustomobject]@{id=$a.runId;head_branch=$a.tag;head_sha=$a.source;event='workflow_dispatch';status='completed';conclusion='success';
    path='.github/workflows/cafe-managed-github-release.yml';repository=$id;head_repository=$id}
$d=[pscustomobject]@{id=$a.artifactId;name='cafe-github-runtime-review-not-for-install';digest=('sha256:'+$a.artifactSha256);expired=$false;
    workflow_run=[pscustomobject]@{id=$a.runId;head_branch=$a.tag;head_sha=$a.source}}
$jobs=@([pscustomobject]@{name='candidate';conclusion='success'},[pscustomobject]@{name='publish-home';conclusion='skipped'},
    [pscustomobject]@{name='publish-core';conclusion='skipped'})
Assert-CafeCorePromotionRun $a $r $d $jobs
Assert-Rejected {Assert-CafeCorePromotionRun $b $r $d $jobs} 'different version built from same source'
$jobs[2].conclusion='success'
Assert-Rejected {Assert-CafeCorePromotionRun $a $r $d $jobs} 'publication run as candidate'
$jobs[2].conclusion='skipped'
$r.path='.github/workflows/cafe-core-hosted-rollout-review.yml'
Assert-Rejected {Assert-CafeCorePromotionRun $a $r $d $jobs} 'different signing workflow'
$r.path='.github/workflows/cafe-managed-github-release.yml'
$d.expired=$true
Assert-Rejected {Assert-CafeCorePromotionRun $a $r $d $jobs} 'expired artifact'
$d.expired=$false
foreach($prop in @('id','name','digest')){
    $saved=$d.$prop
    $d.$prop='changed'
    Assert-Rejected {Assert-CafeCorePromotionRun $a $r $d $jobs} ('wrong artifact '+$prop)
    $d.$prop=$saved
}
$f=@{'cafe-core-runtime.manifest.json'=@{Hash=$a.manifestSha256};'cafe-core-runtime.zip'=@{Hash=$a.runtimeSha256};'runtime-proof.jsonl'=@{Hash=$a.proofSha256}}
Assert-CafeCorePromotionFileHashes $a $f
foreach($key in @($f.Keys)) {
    $saved=$f[$key].Hash
    $f[$key].Hash='0'*64
    Assert-Rejected {Assert-CafeCorePromotionFileHashes $a $f} ('changed '+$key)
    $f[$key].Hash=$saved
}
$f['HomeRemote.ps1']=@{Hash='0'*64}
Assert-Rejected {Assert-CafeCorePromotionFileHashes $a $f} 'a Home asset in Core'
$approvedSetup=Get-CafeCorePromotionApproval '2026.12.22.4' $receipt 'Setup'
if($approvedSetup.SelectedArtifactId -ne $first.setupArtifactId){throw 'Core setup picked a runtime artifact.'}
Assert-Rejected {Get-CafeCorePromotionApproval '2026.12.22.5' $receipt 'Setup'} 'runtime-only approval for setup'
Assert-Rejected {Assert-CafeCorePromotionRun $approvedSetup $r $d $jobs} 'runtime archive used as setup'
$d.id=$approvedSetup.SelectedArtifactId
$d.name=$approvedSetup.SelectedArtifactName
$d.digest='sha256:'+$approvedSetup.SelectedArtifactSha256
Assert-CafeCorePromotionRun $approvedSetup $r $d $jobs
$sf=@{'cafe-core-setup.zip'=@{Hash=$approvedSetup.setupSha256};'core-setup-proof.jsonl'=@{Hash=$approvedSetup.setupProofSha256}}
Assert-CafeCorePromotionFileHashes $approvedSetup $sf
Assert-Rejected {Assert-CafeCorePromotionFileHashes $a $sf} 'setup file inventory used as runtime'
foreach($key in @($sf.Keys)){
    $saved=$sf[$key].Hash
    $sf[$key].Hash='9'*64
    Assert-Rejected {Assert-CafeCorePromotionFileHashes $approvedSetup $sf} ('altered '+$key)
    $sf[$key].Hash=$saved
}

$now=[DateTimeOffset]::Parse('2026-12-23T09:06:00+00:00')
Assert-CafeCoreRecentImmutabilityRead ($now.AddMinutes(-1).ToString('o')) $now
Assert-Rejected {Assert-CafeCoreRecentImmutabilityRead '' $now} 'missing release-lock result'
Assert-Rejected {Assert-CafeCoreRecentImmutabilityRead ($now.AddMinutes(-11).ToString('o')) $now} 'stale release-lock result'
Assert-Rejected {Assert-CafeCoreRecentImmutabilityRead ($now.AddMinutes(1).ToString('o')) $now} 'future release-lock result'
if((Get-CafeCoreSetupDestinationProbe 0 @('HTTP/2.0 200 OK','{approved-ref}')) -cne 'Present' -or
   (Get-CafeCoreSetupDestinationProbe 1 @('HTTP/2.0 404 Not Found','gh: Not Found (HTTP 404)')) -cne 'Missing'){
    throw 'Setup tag probe did not distinguish an expected missing tag from a present tag.'
}
foreach($status in @(401,403,429,500,502)){
    Assert-Rejected {Get-CafeCoreSetupDestinationProbe 1 @("HTTP/2.0 $status Error")} ("HTTP "+$status)
}
Assert-Rejected {Get-CafeCoreSetupDestinationProbe 1 @('gh: timed out while resolving a reported 404')} 'transport failure as missing tag'
Assert-Rejected {Get-CafeCoreSetupDestinationProbe 0 @('HTTP/2.0 404 Not Found')} 'mismatched native status'
Assert-Rejected {Get-CafeCoreSetupDestinationProbe 1 @('HTTP/2.0 403 Forbidden','HTTP/2.0 404 Not Found')} 'ambiguous HTTP response'
$tag='cafe-github-core-setup-v2026.12.22.4'
Assert-CafeCoreReleaseInventory $tag 0 @("unrelated-tag`t42")
Assert-CafeCoreReleaseInventory $tag 0 @("$tag`t123") 123
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @("$tag`t123")} 'existing hidden setup draft'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @("$tag`t123","$tag`t124") 123} 'duplicate draft on later page'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @("$tag`t124") 123} 'draft ID changed'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 1 @("other-tag`t42")} 'partial release inventory'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @('malformed row')} 'malformed release inventory'
Assert-Rejected {Assert-CafeCoreReleaseInventory $tag 0 @("other-tag`t42") 123} 'created draft disappeared'

# Bounded post-create LIST propagation only; inert callbacks count every GET
# and delay, with no create, upload, delete or publication callback available.
function Test-CreatedInventoryWait([string]$Case,[object[]]$Snapshots,[int]$Reads,[int]$Checks,[int]$Delays,[bool]$Pass,[int]$PristineFailureAt=0){
    $trace=@{Read=0;Check=0;Delay=0;Index=0}
    $read={ $trace.Read++;$snapshot=$Snapshots[[Math]::Min($trace.Index,$Snapshots.Count-1)];$trace.Index++;$snapshot }.GetNewClosure()
    $pristine={param($id) if($id -ne 123){throw 'Wrong own ID'};$trace.Check++;if($trace.Check -eq $PristineFailureAt){throw 'Pristine identity failed'} }.GetNewClosure()
    $sleep={ $trace.Delay++ }.GetNewClosure()
    $failed=$false
    try{Wait-CafeCoreCreatedDraftInventory $tag 123 $read $pristine $sleep}catch{$failed=$true}
    if($failed -eq $Pass -or $trace.Read -ne $Reads -or $trace.Check -ne $Checks -or $trace.Delay -ne $Delays){throw "Unexpected bounded release inventory result: $Case"}
}
$missing=[pscustomobject]@{ExitCode=0;Rows=@("other-tag`t42")}
$exact=[pscustomobject]@{ExitCode=0;Rows=@("$tag`t123")}
$wrong=[pscustomobject]@{ExitCode=0;Rows=@("$tag`t124")}
$duplicate=[pscustomobject]@{ExitCode=0;Rows=@("$tag`t123","$tag`t123")}
$otherDuplicate=[pscustomobject]@{ExitCode=0;Rows=@("$tag`t123","$tag`t124")}
$malformed=[pscustomobject]@{ExitCode=0;Rows=@('malformed row')}
$failedRead=[pscustomobject]@{ExitCode=1;Rows=@("other-tag`t42")}
$foreignOwnId=[pscustomobject]@{ExitCode=0;Rows=@("other-tag`t123")}
$exactAndForeignOwnId=[pscustomobject]@{ExitCode=0;Rows=@("$tag`t123","other-tag`t123")}
Test-CreatedInventoryWait 'immediate exact' @($exact) 1 1 0 $true
Test-CreatedInventoryWait 'transient missing then exact' @($missing,$missing,$exact) 3 3 2 $true
Test-CreatedInventoryWait 'persistent missing' @($missing) 4 4 3 $false
foreach($s in @($wrong,$duplicate,$otherDuplicate,$malformed,$failedRead,$foreignOwnId,$exactAndForeignOwnId)){Test-CreatedInventoryWait 'immediate nonretryable' @($s,$exact) 1 1 0 $false}
Test-CreatedInventoryWait 'missing then wrong ID' @($missing,$wrong,$exact) 2 2 1 $false
Test-CreatedInventoryWait 'direct readback changed after missing' @($missing,$exact) 1 2 1 $false 2
# Actual publisher call site: retry occurs only for the initial pristine
# direct ID after a single POST; no create/upload/edit inside the helper.
$tokens=$null;$errors=$null
$publisherAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Publish-CafeGitHubCoreRuntime.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Core publisher parse failed'}
$waitCalls=@($publisherAst.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ceq 'Assert-CafeCreatedDraft' -and $n.Extent.Text.Contains('-InitialInventoryWait')},$true))
$draftGuard=@($publisherAst.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Assert-CafeCreatedDraft'},$true))
$pristineGuard=@($publisherAst.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Assert-CafePristineCreatedDraftById'},$true))
if($waitCalls.Count -ne 1 -or $waitCalls[0].Extent.Text -cne 'Assert-CafeCreatedDraft $draft.id $true -InitialInventoryWait' -or
   $draftGuard.Count -ne 1 -or $pristineGuard.Count -ne 1 -or $draftGuard[0].Extent.Text -notmatch '(?s)\$Empty.*?Wait-CafeCoreCreatedDraftInventory' -or
   $pristineGuard[0].Extent.Text -notmatch 'Read-CafeApi "releases/\$Id"' -or $pristineGuard[0].Extent.Text -notmatch '\$r\.target_commitish -cne \$approved\.source' -or
   $publisherAst.Extent.Text -notmatch '(?s)\$created=& \$gh @create.*?Assert-CafeCreatedDraft \$draft\.id \$true -InitialInventoryWait.*?Send-CafeExactDraftAsset'){
    throw 'Initial bounded wait not fenced by one create and exact pristine own ID'
}

# Execute the actual pristine direct-read function in an inert local scope.
# The fixture exposes only the exact GET path; wrong identity/shape fails.
& {
    $approved=[pscustomobject]@{source=('a'*40)}
    $direct=[pscustomobject]@{id=[long]123;tag_name=$tag;target_commitish=$approved.source;draft=$true;prerelease=$true;immutable=$false;published_at=$null;assets=@()}
    function Read-CafeApi([string]$Path){if($Path -cne 'releases/123'){throw 'Unexpected direct ID'};$direct}
    . ([scriptblock]::Create($pristineGuard[0].Extent.Text))
    Assert-CafePristineCreatedDraftById 123
    foreach($pair in @(@('id',[long]124),@('id','123'),@('tag_name','wrong'),@('target_commitish',('b'*40)),@('draft',$false),@('prerelease',$false),@('immutable',$true),@('published_at','now'),@('published_at',''),@('assets',$null))){
        $name=$pair[0];$saved=$direct.$name;$direct.$name=$pair[1]
        Assert-Rejected {Assert-CafePristineCreatedDraftById 123} "changed direct $name"
        $direct.$name=$saved
    }
    $direct.assets=@([pscustomobject]@{name='unexpected'})
    Assert-Rejected {Assert-CafePristineCreatedDraftById 123} 'nonempty direct draft'
}
'PASS: bounded newly created draft inventory, transient/persistent absence, conflict/transport/direct-ID refusal and read-only mutation ordering.'
'PASS: exact pilot approval, hosted build-only run, original artifact and all three file digests; different sources and rebuilt or cross-family bytes rejected.'

# The same protected manual pilot approval must supply the whole pair before
# either archive is written; no retry or Setup after a failed Runtime.
$frozen=Get-CafeCorePairedPromotionReceipt '2026.12.22.4' $receipt
if(@(ConvertFrom-Json $frozen).Count -ne 1 -or (Get-CafeCorePromotionApproval '2026.12.22.4' $frozen Runtime).artifactId -ne $first.artifactId -or (Get-CafeCorePromotionApproval '2026.12.22.4' $frozen Setup).setupArtifactId -ne $first.setupArtifactId){throw 'Paired approval did not freeze exactly the complete row.'}
Assert-Rejected {Get-CafeCorePairedPromotionReceipt '2026.12.22.5' $receipt} 'missing Setup approval in pair'
Assert-Rejected {Get-CafeCorePairedPromotionReceipt '2026.12.22.4' (ConvertTo-Json -InputObject @($first,$first) -Compress)} 'duplicate pair approval'
$aliased=[ordered]@{};foreach($k in $first.Keys){$aliased[$k]=$first[$k]};$aliased.setupArtifactId=$first.artifactId
Assert-Rejected {Get-CafeCorePairedPromotionReceipt '2026.12.22.4' (ConvertTo-Json -InputObject @($aliased) -Compress)} 'aliased paired archives'
$extra=[ordered]@{};foreach($k in $first.Keys){$extra[$k]=$first[$k]};$extra.unexpected='extra'
Assert-Rejected {Get-CafeCorePairedPromotionReceipt '2026.12.22.4' (ConvertTo-Json -InputObject @($extra) -Compress)} 'unexpected pair field'
foreach($stopAt in @('','Runtime:True','Setup:True','Runtime:False','Setup:False')){
    $trace=New-Object 'System.Collections.Generic.List[string]'
    $publisher={param($package,$verifyOnly,$row)
        if($row -cne $frozen){throw 'Protected pair row drifted across stages.'}
        $step="$package`:$verifyOnly";$trace.Add($step)
        if($step -ceq $stopAt){throw 'Synthetic publisher refusal; no actual action'}
    }.GetNewClosure()
    $failed=$false
    try{Invoke-CafeCorePairedPromotion '2026.12.22.4' $receipt $publisher}catch{$failed=$true}
    $expected=@('Runtime:True','Setup:True','Runtime:False','Setup:False')
    if($stopAt){$expected=@($expected[0..([array]::IndexOf($expected,$stopAt))])}
    if($failed -ne [bool]$stopAt -or ($trace -join ',') -cne ($expected -join ',')){throw 'Paired sequence failed to stop at first refusal.'}
}
'PASS: exact frozen paired approval, both preflights before any publication, stop at first failure, no retries.'

# Run the actual wrapper with a disposable fixed sibling publisher, never the
# real publisher or a GitHub request. Confirm the scope/environment binding.
$nativeRoot=Join-Path ([IO.Path]::GetTempPath()) ('CafePairFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($nativeRoot)
$fixtureEnvironment=@{GITHUB_ACTIONS='true';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_REPOSITORY='fabjoncela/Cs-script';GITHUB_REF='refs/heads/main';GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-github-promote.yml@refs/heads/main';GITHUB_ACTOR='fabjoncela';GITHUB_TRIGGERING_ACTOR='fabjoncela';GITHUB_RUN_ATTEMPT='1';CAFE_CORE_PAIRED_PROMOTION_ENABLED='true';REQUESTED_CORE_PACKAGE='Both';ROUTINE_PILOT_RUN='';GH_TOKEN='fixture-not-a-token';APPROVED_CORE_PROMOTIONS=$receipt}
$priorEnvironment=@{}
try{
    foreach($name in $fixtureEnvironment.Keys){$priorEnvironment[$name]=[Environment]::GetEnvironmentVariable($name,'Process');[Environment]::SetEnvironmentVariable($name,$fixtureEnvironment[$name],'Process')}
    foreach($file in 'CafeCorePromotionApproval.psm1','Invoke-CafeCorePairedPromotion.ps1'){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $nativeRoot}
    $stub=@"
param([string]`$Version,[string]`$Package,[switch]`$VerifyOnly)
if(`$Version -cne '2026.12.22.4'){throw 'Unexpected fixture version'}
`$row=ConvertFrom-Json -InputObject `$env:APPROVED_CORE_PROMOTIONS
if(@(`$row).Count -ne 1 -or `$row.tag -cne 'cafe-github-core-v2026.12.22.4'){throw 'Fixture approval not frozen'}
[IO.File]::AppendAllText((Join-Path `$PSScriptRoot 'trace.txt'),(`$Package+':'+`$VerifyOnly.IsPresent+[Environment]::NewLine))
"@
    [IO.File]::WriteAllText((Join-Path $nativeRoot 'Publish-CafeGitHubCoreRuntime.ps1'),$stub,[Text.UTF8Encoding]::new($false))
    $wrapper=Join-Path $nativeRoot 'Invoke-CafeCorePairedPromotion.ps1'
    foreach($invalid in @(@{Key='GITHUB_ACTOR';Value='other'},@{Key='GITHUB_TRIGGERING_ACTOR';Value='other'},@{Key='GITHUB_RUN_ATTEMPT';Value='2'},@{Key='CAFE_CORE_PAIRED_PROMOTION_ENABLED';Value='false'},@{Key='ROUTINE_PILOT_RUN';Value='123'},@{Key='REQUESTED_CORE_PACKAGE';Value='Setup'})){
        [Environment]::SetEnvironmentVariable($invalid.Key,$invalid.Value,'Process')
        Assert-Rejected {& $wrapper -Version '2026.12.22.4'} ('invalid pair scope '+$invalid.Key)
        [Environment]::SetEnvironmentVariable($invalid.Key,$fixtureEnvironment[$invalid.Key],'Process')
    }
    if(Test-Path -LiteralPath (Join-Path $nativeRoot 'trace.txt')){throw 'Refused pair scope invoked publisher.'}
    & $wrapper -Version '2026.12.22.4'
    if(([IO.File]::ReadAllLines((Join-Path $nativeRoot 'trace.txt')) -join ',') -cne 'Runtime:True,Setup:True,Runtime:False,Setup:False' -or $env:APPROVED_CORE_PROMOTIONS -cne $receipt){throw 'Native paired wrapper order or scope restoration failed.'}
}finally{
    foreach($name in $priorEnvironment.Keys){[Environment]::SetEnvironmentVariable($name,$priorEnvironment[$name],'Process')}
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    $resolved=[IO.Path]::GetFullPath($nativeRoot)
    if($resolved.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $resolved) -cmatch '^CafePairFixture-[a-f0-9]{32}$' -and -not ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
'PASS: actual paired wrapper rejects unadmitted/nonowner/rerun/routine modes; inert sibling only receives one exact frozen row, four ordered calls.'
# Exact publisher-to-transport boundary is inert here; native HTTP request
# construction and rejection paths have their own real HttpClient fixture.
$publisherSource=Join-Path $PSScriptRoot 'Publish-CafeGitHubCoreRuntime.ps1'
$tokens=$null;$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($publisherSource,[ref]$tokens,[ref]$parseErrors)
if($parseErrors.Count){throw 'Publisher parse errors.'}
$helper=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Send-CafeExactDraftAsset'},$true)
if(-not $helper){throw 'Missing exact ID upload helper.'}
. ([scriptblock]::Create($helper.Extent.Text))
$names=@('cafe-core-setup.zip')
$fixtureRecord=@{Path='fixture.zip';Stream='fixture-held-handle';Size=7;Hash=('a'*64)}
$files=@{'cafe-core-setup.zip'=$fixtureRecord}
$script:uploadCalls=0
$oldUploadToken=$env:GH_TOKEN
function Invoke-CafeCoreExactAssetUpload([long]$Id,[string]$Name,[hashtable]$File,[string]$Token) {
    $script:uploadCalls++
    if($Id -ne 123 -or $Name -cne 'cafe-core-setup.zip' -or
       -not [object]::ReferenceEquals($File,$fixtureRecord) -or $Token -cne 'fixture-not-a-token'){
        throw 'Unexpected exact transport handoff.'
    }
}
try{
    $env:GH_TOKEN='fixture-not-a-token'
    Send-CafeExactDraftAsset 123 'cafe-core-setup.zip'
    Assert-Rejected {Send-CafeExactDraftAsset 0 'cafe-core-setup.zip'} 'zero upload id'
    Assert-Rejected {Send-CafeExactDraftAsset 123 '../bad.zip'} 'foreign upload leaf'
    if($script:uploadCalls -ne 1){throw 'Unexpected mocked upload count.'}
}finally{$env:GH_TOKEN=$oldUploadToken;Remove-Item Function:\Invoke-CafeCoreExactAssetUpload}
'PASS: paired publisher delegates only exact release ID, allowed leaf and same held verification record; invalid targets never invoke transport.'
# Pair-wide Latest baseline: disposable in-memory API response only.
foreach($fn in 'Read-CafeLatestIdentity','Assert-CafePairLatest'){
    $helper=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $fn},$true)
    if(-not $helper){throw 'Missing pair-wide Latest verifier.'}
    . ([scriptblock]::Create($helper.Extent.Text))
}
$script:fakeLatest=[pscustomobject]@{
    id=101;tag_name='web-runner-fixture';draft=$false;prerelease=$false;immutable=$true;published_at='fixture'
    assets=@([pscustomobject]@{id=201;name='one.zip';size=17;digest=('sha256:'+('a'*64));state='uploaded'},
             [pscustomobject]@{id=202;name='two.json';size=19;digest=('sha256:'+('b'*64));state='uploaded'})
}
function Read-CafeApi([string]$Endpoint){if($Endpoint -cne 'releases/latest'){throw 'Unexpected fixture endpoint'};$script:fakeLatest}
$oldLatest=$env:CAFE_CORE_PAIRED_LATEST
try{
    $paired=$true
    $env:CAFE_CORE_PAIRED_LATEST=Read-CafeLatestIdentity
    Assert-CafePairLatest
    [array]::Reverse($script:fakeLatest.assets)
    Assert-CafePairLatest
    $script:fakeLatest.assets[0].size=20
    Assert-Rejected {Assert-CafePairLatest} 'drift in pair-wide Latest asset size'
    $script:fakeLatest.assets[0].size=19
    $script:fakeLatest.assets[0].digest='sha256:'+('c'*64)
    Assert-Rejected {Assert-CafePairLatest} 'drift in pair-wide Latest asset digest'
    $script:fakeLatest.assets[0].digest='sha256:'+('b'*64)
    $script:fakeLatest.assets[0].id=203
    Assert-Rejected {Assert-CafePairLatest} 'drift in pair-wide Latest asset ID'
    $script:fakeLatest.assets[0].id=202
    $script:fakeLatest.immutable=$false
    Assert-Rejected {Assert-CafePairLatest} 'mutable Latest identity'
    $script:fakeLatest.immutable=$true
    Assert-CafePairLatest
    $env:CAFE_CORE_PAIRED_LATEST=$null
    Assert-Rejected {Assert-CafePairLatest} 'missing pair-wide Latest baseline'
}finally{$env:CAFE_CORE_PAIRED_LATEST=$oldLatest;Remove-Item Function:\Read-CafeApi}
'PASS: immutable release/asset identity baseline is canonical and rejects drift or missing baseline.'

# Host-local native proof ordering fixture. Execute the actual publisher's
# proof loop only, against a newly compiled inert gh.exe; no API or uploader.
$proofLoops=@($publisherAst.FindAll({param($n) $n -is [Management.Automation.Language.ForEachStatementAst] -and $n.Condition.Extent.Text -ceq '$subjects' -and $n.Extent.Text.Contains("'attestation','verify'")},$true))
$batchCalls=@($publisherAst.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ceq 'Invoke-CafePromotionReadBatch'},$true))
$sourceText=$publisherAst.Extent.Text
if($proofLoops.Count -ne 1 -or $batchCalls.Count -ne 1 -or $batchCalls[0].Extent.Text -notmatch 'actions/runs' -or $batchCalls[0].Extent.Text -match 'attestation' -or
   $proofLoops[0].Extent.Text -notmatch '(?s)& \$gh @proof\s+if\(\$LASTEXITCODE -ne 0\)\{throw ''Core attestation rejected\.''\}' -or
   $sourceText.IndexOf('Assert-CafeCorePromotionFileHashes $approved $files',[StringComparison]::Ordinal) -lt 0 -or
   $sourceText.IndexOf('Assert-CafeCorePromotionFileHashes $approved $files',[StringComparison]::Ordinal) -ge $proofLoops[0].Extent.StartOffset -or
   $sourceText.IndexOf('$null=& $gh api --hostname github.com --method POST',[StringComparison]::Ordinal) -le $proofLoops[0].Extent.EndOffset -or
   $sourceText.IndexOf('$created=& $gh @create',[StringComparison]::Ordinal) -le $proofLoops[0].Extent.EndOffset){
    throw 'Core proof ordering/metadata-only parallel or mutation fence changed.'
}
$proofScratch=Join-Path ([IO.Path]::GetTempPath()) ('CafeSerialProofFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($proofScratch)
$oldFixtureRoot=$env:CAFE_SERIAL_PROOF_FIXTURE;$oldFailProof=$env:CAFE_SERIAL_PROOF_FAIL
$proofHeld=[Collections.Generic.List[IO.FileStream]]::new()
try{
    $gh=Join-Path $proofScratch 'gh.exe'
    Add-Type -OutputAssembly $gh -OutputType ConsoleApplication -TypeDefinition @"
using System;
using System.IO;
using System.Threading;
public class SerialCoreFakeGh {
 public static int Main(string[] a) {
  if(a.Length!=22 || a[0]!="attestation" || a[1]!="verify" || a[3]!="--bundle" || a[5]!="--repo" || a[6]!="fabjoncela/Cs-script" ||
     a[7]!="--signer-workflow" || a[8]!="fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml" ||
     a[9]!="--signer-digest" || a[10]!=new string('1',40) || a[11]!="--source-ref" || a[12]!="refs/tags/cafe-github-core-v2026.12.22.4" ||
     a[13]!="--source-digest" || a[14]!=a[10] || a[15]!="--cert-oidc-issuer" || a[16]!="https://token.actions.githubusercontent.com" ||
     a[17]!="--predicate-type" || a[18]!="https://slsa.dev/provenance/v1" || a[19]!="--deny-self-hosted-runners" || a[20]!="--hostname" || a[21]!="github.com") return 98;
  string dir=Environment.GetEnvironmentVariable("CAFE_SERIAL_PROOF_FIXTURE");
  if(Path.GetDirectoryName(a[2])!=dir || Path.GetDirectoryName(a[4])!=dir) return 97;
  string leaf=Path.GetFileName(a[2]), bundle=Path.GetFileName(a[4]);
  if(leaf=="cafe-core-runtime.manifest.json" || leaf=="cafe-core-runtime.zip"){if(bundle!="runtime-proof.jsonl")return 96;}
  else if(leaf=="cafe-core-setup.zip"){if(bundle!="core-setup-proof.jsonl")return 96;}else return 96;
  // Real held read-only native inputs are still inaccessible for writing.
  foreach(string path in new[]{a[2],a[4]}) {
   try { using(var s=File.Open(path,FileMode.Open,FileAccess.Write,FileShare.ReadWrite)) return 95; }
   catch(IOException) {}
  }
  string trace=Path.Combine(dir,"trace");
  using(var gate=new Mutex(false,"CafeCoreSerialProofFixture")) {
   if(!gate.WaitOne(2000))return 94;
   try {
    if(leaf=="cafe-core-runtime.zip" && (!File.Exists(trace) || !File.ReadAllText(trace).Contains("cafe-core-runtime.manifest.json:end"))) return 93;
    File.AppendAllText(trace,leaf+":start"+Environment.NewLine);
   } finally {gate.ReleaseMutex();}
  }
  Thread.Sleep(120);
  if(Environment.GetEnvironmentVariable("CAFE_SERIAL_PROOF_FAIL")==leaf){File.AppendAllText(trace,leaf+":rejected"+Environment.NewLine);return 7;}
  File.AppendAllText(trace,leaf+":end"+Environment.NewLine);
  return 0;
 }
}
"@
    $env:CAFE_SERIAL_PROOF_FIXTURE=$proofScratch
    $repo='fabjoncela/Cs-script';$approved=[pscustomobject]@{source=('1'*40)}
    $sourceRef='refs/tags/cafe-github-core-v2026.12.22.4'
    $files=@{}
    foreach($leaf in @('cafe-core-runtime.manifest.json','cafe-core-runtime.zip','runtime-proof.jsonl','cafe-core-setup.zip','core-setup-proof.jsonl')){
        $path=Join-Path $proofScratch $leaf;[IO.File]::WriteAllText($path,'fixture')
        $stream=[IO.FileStream]::new($path,'Open','Read','Read');$proofHeld.Add($stream)
        $files[$leaf]=@{Path=$path;Stream=$stream}
    }
    $tracePath=Join-Path $proofScratch 'trace'
    $actualLoop=[scriptblock]::Create($proofLoops[0].Extent.Text)
    foreach($case in @(
        @{Subjects=@('cafe-core-runtime.manifest.json','cafe-core-runtime.zip');Bundle='runtime-proof.jsonl';Fail='';Expected='cafe-core-runtime.manifest.json:start,cafe-core-runtime.manifest.json:end,cafe-core-runtime.zip:start,cafe-core-runtime.zip:end,mutation'},
        @{Subjects=@('cafe-core-runtime.manifest.json','cafe-core-runtime.zip');Bundle='runtime-proof.jsonl';Fail='cafe-core-runtime.manifest.json';Expected='cafe-core-runtime.manifest.json:start,cafe-core-runtime.manifest.json:rejected'},
        @{Subjects=@('cafe-core-runtime.manifest.json','cafe-core-runtime.zip');Bundle='runtime-proof.jsonl';Fail='cafe-core-runtime.zip';Expected='cafe-core-runtime.manifest.json:start,cafe-core-runtime.manifest.json:end,cafe-core-runtime.zip:start,cafe-core-runtime.zip:rejected'},
        @{Subjects=@('cafe-core-setup.zip');Bundle='core-setup-proof.jsonl';Fail='';Expected='cafe-core-setup.zip:start,cafe-core-setup.zip:end,mutation'},
        @{Subjects=@('cafe-core-setup.zip');Bundle='core-setup-proof.jsonl';Fail='cafe-core-setup.zip';Expected='cafe-core-setup.zip:start,cafe-core-setup.zip:rejected'}
    )){
        [IO.File]::WriteAllText($tracePath,'')
        $subjects=$case.Subjects;$proofName=$case.Bundle;$env:CAFE_SERIAL_PROOF_FAIL=$case.Fail
        $failed=$false
        try{& $actualLoop;[IO.File]::AppendAllText($tracePath,'mutation'+[Environment]::NewLine)}catch{$failed=$_.Exception.Message -ceq 'Core attestation rejected.';if(-not $failed){throw}}
        if($failed -ne [bool]$case.Fail -or ([IO.File]::ReadAllLines($tracePath) -join ',') -cne $case.Expected){throw 'Serial Core proof native ordering, strict native failure, or mutation fence failed.'}
    }
}finally{
    foreach($stream in $proofHeld){$stream.Dispose()}
    $env:CAFE_SERIAL_PROOF_FIXTURE=$oldFixtureRoot;$env:CAFE_SERIAL_PROOF_FAIL=$oldFailProof
    $resolved=(Resolve-Path -LiteralPath $proofScratch).Path
    if($resolved -ceq $proofScratch -and [IO.Path]::GetDirectoryName($resolved) -ieq ([IO.Path]::GetTempPath().TrimEnd('\')) -and (Split-Path $resolved -Leaf) -cmatch '^CafeSerialProofFixture-[a-f0-9]{32}$' -and -not ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
'PASS: actual Core serial native attestation arguments, held read-only subjects/bundle, metadata-only parallel call, manifest-before-ZIP and single Setup proof, either native nonzero stops before any mutation.'
