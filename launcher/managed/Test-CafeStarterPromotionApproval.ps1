#Requires -Version 5.1
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeStarterPromotionApproval.psm1') -Force
function New-Baseline{
    [pscustomobject]@{tag='cafe-github-starter-v2026.12.23.3';source=('1'*40);runId=10;artifactId=11;
        artifactSha256=('2'*64);manifestSha256=('3'*64);runtimeSha256=('4'*64);proofSha256=('5'*64);
        approvalKind='PairedBaseline';pairedTrialEvidenceSha256=('6'*64)}
}
function New-Update{
    [pscustomobject]@{tag='cafe-github-starter-v2026.12.24.1';source=('7'*40);runId=20;artifactId=21;
        artifactSha256=('8'*64);manifestSha256=('9'*64);runtimeSha256=('a'*64);proofSha256=('b'*64);
        approvalKind='DisposableUpdate';candidateTestEvidenceSha256=('c'*64);baselineTag='cafe-github-starter-v2026.12.23.3'}
}
function Json($r){ConvertTo-Json -InputObject @($r) -Depth 5 -Compress}
function Reject([scriptblock]$action){$no=$false;try{& $action|Out-Null}catch{$no=$true};if(-not $no){throw 'Fixture wrongly accepted.'}}
$b=New-Baseline;$u=New-Update
$selected=Get-CafeStarterPromotionApproval '2026.12.23.3' (Json @($b,$u))
if($selected.Selected.runId -ne 10 -or $selected.Baseline){throw 'Wrong paired baseline.'}
$selected=Get-CafeStarterPromotionApproval '2026.12.24.1' (Json @($b,$u))
if($selected.Selected.runId -ne 20 -or $selected.Baseline.runId -ne 10){throw 'Wrong exact candidate and baseline.'}
Reject {Get-CafeStarterPromotionApproval '2026.12.24.1' (Json @($u))}
Reject {Get-CafeStarterPromotionApproval '2026.12.24.1' (Json @($b,$u,$u))}
Reject {Get-CafeStarterPromotionApproval '2026.12.24.2' (Json @($b,$u))}
$bad=New-Update;$bad.source='wrong';Reject {Get-CafeStarterPromotionApproval '2026.12.24.1' (Json @($b,$bad))}
$bad=New-Update;$bad.baselineTag=$bad.tag;Reject {Get-CafeStarterPromotionApproval '2026.12.24.1' (Json @($b,$bad))}
foreach($key in @('runId','artifactId','runtimeSha256','manifestSha256','proofSha256')){
    $bad=New-Update;$bad.$key=$b.$key;Reject {Get-CafeStarterPromotionApproval '2026.12.24.1' (Json @($b,$bad))}
}
$bad=New-Baseline;$bad.tag='cafe-github-home-v2026.12.23.3';Reject {Get-CafeStarterPromotionApproval '2026.12.23.3' (Json @($bad))}
$bad=New-Baseline;$bad.PSObject.Properties.Remove('pairedTrialEvidenceSha256');Reject {Get-CafeStarterPromotionApproval '2026.12.23.3' (Json @($bad))}
$bad=New-Update;$bad.candidateTestEvidenceSha256=$null;Reject {Get-CafeStarterPromotionApproval '2026.12.24.1' (Json @($b,$bad))}
$bad=New-Update;$bad|Add-Member -NotePropertyName extra -NotePropertyValue $true;Reject {Get-CafeStarterPromotionApproval '2026.12.24.1' (Json @($b,$bad))}
$run=[pscustomobject]@{id=10;head_sha=$b.source;head_branch=$b.tag;completed=$true;status='completed';conclusion='success';event='workflow_dispatch';path='.github/workflows/cafe-starter-github-release.yml';repository=@{full_name='fabjoncela/Cs-script'};head_repository=@{full_name='fabjoncela/Cs-script'}}
$artifact=[pscustomobject]@{id=11;name='cafe-github-starter-pilot-inputs';expired=$false;digest=('sha256:'+$b.artifactSha256);workflow_run=@{id=10;head_sha=$b.source;head_branch=$b.tag}}
$jobs=@([pscustomobject]@{name='fixtures';conclusion='success'},[pscustomobject]@{name='candidate';conclusion='success'},[pscustomobject]@{name='publish';conclusion='skipped'})
Assert-CafeStarterPromotionRun $b $run $artifact $jobs
$jobs[2].conclusion='success';Reject {Assert-CafeStarterPromotionRun $b $run $artifact $jobs};$jobs[2].conclusion='skipped'
$artifact.expired=$true;Reject {Assert-CafeStarterPromotionRun $b $run $artifact $jobs};$artifact.expired=$false
$run.head_branch=$u.tag;Reject {Assert-CafeStarterPromotionRun $b $run $artifact $jobs};$run.head_branch=$b.tag
$wanted=Get-CafeStarterApprovalFiles $b
$assets=@();$i=1;$sizes=@{}
foreach($leaf in $wanted.Keys){$assets+=@([pscustomobject]@{id=$i;name=$leaf;state='uploaded';digest=('sha256:'+$wanted[$leaf]);size=128});$sizes[$leaf]=@{Size=128};$i++}
$release=[pscustomobject]@{tag_name=$b.tag;draft=$false;prerelease=$true;immutable=$true;published_at='2026-12-24T18:00:00Z';assets=$assets}
Assert-CafeStarterPromotionAssets $release $b $false $sizes
$release.immutable=$false;Reject {Assert-CafeStarterPromotionAssets $release $b $false $sizes};$release.immutable=$true
$release.assets[0].size=127;Reject {Assert-CafeStarterPromotionAssets $release $b $false $sizes};$release.assets[0].size=128
$release.assets[0].digest='bad';Reject {Assert-CafeStarterPromotionAssets $release $b $false $sizes}
'PASS: independent exact Starter baseline/update approvals, build-only run and assets, protected paired baseline relationship; disposable mock only, no publication.'
