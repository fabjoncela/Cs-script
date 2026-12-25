#Requires -Version 5.1
Set-StrictMode -Version Latest;$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Invoke-CafeHostedStarterMaintainerOffer.ps1')
function Assert([bool]$Ok,[string]$Label){if(-not $Ok){throw $Label}}
function Reject([scriptblock]$Action,[string]$Label){$failed=$false;try{& $Action|Out-Null}catch{$failed=$true};Assert $failed $Label}
# Safe positive exact archive fixture; no real controller, user approval or
# native trial is simulated by this pure input test.
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeReviewedStarterOfferFixture-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($root)
$utf=[Text.UTF8Encoding]::new($false,$true);Add-Type -AssemblyName System.IO.Compression
function Digest([byte[]]$Bytes){$h=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
function Write-Archive([string]$Path,$Entries){
    $stream=[IO.FileStream]::new($Path,'CreateNew','ReadWrite','None');$zip=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$true)
    try{foreach($item in $Entries){$entry=$zip.CreateEntry($item.Name);$output=$entry.Open();try{$output.Write($item.Bytes,0,$item.Bytes.Length)}finally{$output.Dispose()}}}
    finally{$zip.Dispose();$stream.Dispose()}
}
try{
    $assets=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl'|ForEach-Object {[pscustomobject]@{Name=$_;Bytes=$utf.GetBytes('inert '+$_)}})
    $archive=Join-Path $root 'starter-artifact.zip';Write-Archive $archive $assets
    $receipt=[pscustomobject]@{version='2026.12.24.19';source=('a'*40);runId=1L;runAttempt=1;artifactId=2L;artifactSha256=(Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant();
        manifestSha256=(Digest $assets[0].Bytes);packageSha256=(Digest $assets[1].Bytes);proofSha256=(Digest $assets[2].Bytes);
        controllerSha256=('b'*64);homeVersion='2026.12.24.20';homeSource=('c'*40);agentSha256=('d'*64);launcherSha256=('e'*64)}
    $positive=Get-CafeHostedReviewedStarterOffer $receipt $archive
    Assert ($positive.Coordinates -ceq ('{0}|{1}|{2}|{3}|{4}' -f $receipt.version,$receipt.source,$receipt.manifestSha256,$receipt.packageSha256,$receipt.proofSha256) -and $positive.Files.Count -eq 3) 'Reviewed coordinate construction changed.'
    $prior=$receipt.artifactSha256;$receipt.artifactSha256='f'*64;Reject {Get-CafeHostedReviewedStarterOffer $receipt $archive} 'Wrong outer digest accepted.';$receipt.artifactSha256=$prior
    $prior=$receipt.manifestSha256;$receipt.manifestSha256='f'*64;Reject {Get-CafeHostedReviewedStarterOffer $receipt $archive} 'Wrong inner digest accepted.';$receipt.manifestSha256=$prior
    foreach($case in @('duplicate','extra','traversal')){
        $bad=Join-Path $root ($case+'.zip');$entries=@($assets)
        if($case -ceq 'duplicate'){$entries=@($assets[0],$assets[0],$assets[2])}
        elseif($case -ceq 'extra'){$entries+=@([pscustomobject]@{Name='unapproved';Bytes=[byte[]](1)})}
        else{$entries=@([pscustomobject]@{Name='../runtime-proof.jsonl';Bytes=[byte[]](1)},$assets[0],$assets[1])}
        Write-Archive $bad $entries;$receipt.artifactSha256=(Get-FileHash -LiteralPath $bad).Hash.ToLowerInvariant()
        Reject {Get-CafeHostedReviewedStarterOffer $receipt $bad} 'Wrong archive inventory accepted.'
    }
    $before=@(Get-ChildItem -LiteralPath $root -Force).Count
    Reject {Invoke-CafeHostedStarterMaintainerOffer $null 'not-a-path' $null $null Prepare} 'Ordinary process passed hosted guard.'
    $envs=@{GITHUB_ACTIONS='true';RUNNER_ENVIRONMENT='github-hosted';GITHUB_REPOSITORY='fabjoncela/Cs-script';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_REF='refs/heads/main';GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/cafe-starter-reviewed-first-acceptance.yml@refs/heads/main'}
    $old=@{}
    try{foreach($n in $envs.Keys){$old[$n]=[Environment]::GetEnvironmentVariable($n,'Process');[Environment]::SetEnvironmentVariable($n,$envs[$n],'Process')}
        Reject {Invoke-CafeHostedStarterMaintainerOffer $null 'not-a-path' $null $null Trial} 'Ordinary or invalid hosted profile passed.'
    }finally{foreach($n in $old.Keys){[Environment]::SetEnvironmentVariable($n,$old[$n],'Process')}}
    Assert (@(Get-ChildItem -LiteralPath $root -Force).Count -eq $before) 'Rejected host guard changed fixture.'
    'PASS: exact bounded reviewed archive coordinates, tamper/duplicate/extra/traversal refusal and ordinary-host refusal. No actual approval, Home route or enrollment simulated.'
}finally{
    foreach($leaf in 'starter-artifact.zip','duplicate.zip','extra.zip','traversal.zip'){[IO.File]::Delete((Join-Path $root $leaf))}
    [IO.Directory]::Delete($root,$false)
}
