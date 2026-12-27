#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Run only the copied wrapper with an inert sibling publisher; never the real
# publisher, a live install, a credential or any HTTP endpoint.
$version='2026.12.30.1'
$row=[ordered]@{tag="cafe-github-core-v$version";source='a'*40;runId=123;artifactId=456;artifactSha256='b'*64;
    manifestSha256='c'*64;runtimeSha256='d'*64;proofSha256='e'*64;setupArtifactId=789;setupArtifactSha256='f'*64;
    setupSha256='1'*64;setupProofSha256='2'*64}
$receipt='['+(ConvertTo-Json -InputObject $row -Compress)+']'
$sha=[Security.Cryptography.SHA256]::Create()
try{$pin=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($receipt))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
$fixture=[ordered]@{GITHUB_ACTIONS='true';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_REPOSITORY='fabjoncela/Cs-script';
    GITHUB_REF='refs/heads/main';GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-core-github-promote.yml@refs/heads/main';
    GITHUB_ACTOR='github-actions[bot]';GITHUB_TRIGGERING_ACTOR='github-actions[bot]';GITHUB_RUN_ATTEMPT='1';
    CAFE_ROUTINE_RELEASES_ENABLED='true';CAFE_CORE_ROUTINE_BOTH_ENABLED='true';CAFE_CORE_PAIRED_PROMOTION_ENABLED='true';
    CAFE_CORE_ROUTINE_PROMOTION_ENABLED='false';REQUESTED_CORE_PACKAGE='RoutineBoth';REQUESTED_CORE_VERSION=$version;
    ROUTINE_PILOT_RUN='321';ROUTINE_SNAPSHOT_SHA256='7'*64;ROUTINE_ADMITTED_SNAPSHOT_SHA256='7'*64;REQUESTED_PAIR_SHA256=$pin;
    GH_TOKEN='fixture-not-token';APPROVED_CORE_PROMOTIONS=$receipt;CAFE_CORE_PAIRED_LATEST='fixture-original';CAFE_ROUTINE_PAIR_FIXTURE_STOP=''}
$prior=@{};$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$leaf='CafeRoutineBothWrapperFixture-'+[guid]::NewGuid().ToString('N')
$root=Join-Path $parent $leaf
try{
    $null=[IO.Directory]::CreateDirectory($root)
    foreach($key in $fixture.Keys){$prior[$key]=[Environment]::GetEnvironmentVariable($key,'Process');[Environment]::SetEnvironmentVariable($key,$fixture[$key],'Process')}
    foreach($name in 'CafeCorePromotionApproval.psm1','Invoke-CafeCoreRoutineBothPromotion.ps1'){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $root}
    $stub=@'
param([string]$Version,[string]$Package,[switch]$VerifyOnly)
$ErrorActionPreference='Stop'
$rows=@(ConvertFrom-Json -InputObject $env:APPROVED_CORE_PROMOTIONS)
if($Version -cne '2026.12.30.1' -or $rows.Count -ne 1 -or $rows[0].tag -cne 'cafe-github-core-v2026.12.30.1' -or
   $rows[0].artifactId -ne 456 -or $rows[0].setupArtifactId -ne 789 -or $env:REQUESTED_CORE_PACKAGE -cne 'RoutineBoth'){
   throw 'Unexpected inert wrapper handoff.'
}
$step=$Package+':'+$VerifyOnly.IsPresent
[IO.File]::AppendAllText((Join-Path $PSScriptRoot 'trace.txt'),$step+[Environment]::NewLine)
if($step -ceq $env:CAFE_ROUTINE_PAIR_FIXTURE_STOP){throw 'Fixture stopped at first refusal.'}
'@
    [IO.File]::WriteAllText((Join-Path $root 'Publish-CafeGitHubCoreRuntime.ps1'),$stub,[Text.UTF8Encoding]::new($false))
    $wrapper=Join-Path $root 'Invoke-CafeCoreRoutineBothPromotion.ps1'
    $trace=Join-Path $root 'trace.txt'
    foreach($invalid in @(
        @{key='GITHUB_ACTOR';value='fabjoncela'},@{key='GITHUB_TRIGGERING_ACTOR';value='fabjoncela'},
        @{key='GITHUB_RUN_ATTEMPT';value='2'},@{key='CAFE_ROUTINE_RELEASES_ENABLED';value='false'},
        @{key='CAFE_CORE_ROUTINE_BOTH_ENABLED';value='false'},@{key='CAFE_CORE_PAIRED_PROMOTION_ENABLED';value='false'},
        @{key='CAFE_CORE_ROUTINE_PROMOTION_ENABLED';value='true'},@{key='REQUESTED_CORE_PACKAGE';value='Both'},
        @{key='REQUESTED_CORE_VERSION';value='2026.12.30.2'},@{key='ROUTINE_PILOT_RUN';value=''},
        @{key='REQUESTED_PAIR_SHA256';value='0'*64},@{key='ROUTINE_ADMITTED_SNAPSHOT_SHA256';value='0'*64},
        @{key='APPROVED_CORE_PROMOTIONS';value=$receipt+' '}
    )){
        [Environment]::SetEnvironmentVariable($invalid.key,$invalid.value,'Process')
        $refused=$false;try{& $wrapper -Version $version}catch{$refused=$true}
        if(-not $refused -or [IO.File]::Exists($trace)){throw 'Invalid routine pair scope invoked inert publisher.'}
        [Environment]::SetEnvironmentVariable($invalid.key,$fixture[$invalid.key],'Process')
    }
    $expected=@('Runtime:True','Setup:True','Runtime:False','Setup:False')
    foreach($stop in @('','Runtime:True','Setup:True','Runtime:False','Setup:False')){
        if([IO.File]::Exists($trace)){[IO.File]::Delete($trace)}
        $env:CAFE_ROUTINE_PAIR_FIXTURE_STOP=$stop
        $refused=$false;try{& $wrapper -Version $version}catch{$refused=$true}
        $wanted=if($stop){@($expected[0..([Array]::IndexOf($expected,$stop))])}else{$expected}
        if(($refused -ne [bool]$stop) -or ([IO.File]::ReadAllLines($trace)-join ',') -cne ($wanted-join ',') -or
           $env:APPROVED_CORE_PROMOTIONS -cne $receipt -or $env:CAFE_CORE_PAIRED_LATEST -cne 'fixture-original'){
            throw 'Routine pair wrapper sequence, refusal or scope restoration differs.'
        }
    }
    'PASS: native RoutineBoth wrapper exact admitted pin, owner/manual isolation, four ordered shared calls, no retries after first failure.'
}finally{
    foreach($key in $prior.Keys){[Environment]::SetEnvironmentVariable($key,$prior[$key],'Process')}
    if([IO.Directory]::Exists($root) -and [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($root)) -ieq $parent -and
       [IO.Path]::GetFileName($root) -ceq $leaf -and -not ((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint) -and
       -not @(Get-ChildItem -LiteralPath $root -Recurse -Force|Where-Object{$_.Attributes -band [IO.FileAttributes]::ReparsePoint}).Count){
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
