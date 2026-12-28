#Requires -Version 5.1
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeCoreRoutinePilotApproval.psm1') -Force
$id=123L;$version='2026.12.25.1';$sha='a'*40
$run=[pscustomobject]@{id=$id;head_sha=$sha;head_branch='main';event='workflow_dispatch';status='completed';conclusion='success';
    path='.github/workflows/cafe-core-routine-pilot.yml';repository=[pscustomobject]@{full_name='fabjoncela/Cs-script'};
    head_repository=[pscustomobject]@{full_name='fabjoncela/Cs-script'};run_attempt=1}
$jobs=@(foreach($name in @('prepare','standard-user (Setup)','standard-user (Update)','standard-user (Rollback)','receipt')){
    [pscustomobject]@{name=$name;conclusion='success';run_attempt=1}
})
$artifact=[pscustomobject]@{id=567L;name='routine-core-pilot-receipt';expired=$false;digest=('sha256:'+('b'*64));
    workflow_run=[pscustomobject]@{id=$id;head_sha=$sha}}
$listed=[pscustomobject]@{total_count=1;artifacts=@($artifact)}
Assert-CafeCoreRoutinePilot $run $jobs $artifact $listed $id $version
function Refuses([scriptblock]$Change,[scriptblock]$Restore) {
    & $Change
    $refused=$false
    try{Assert-CafeCoreRoutinePilot $run $jobs $artifact $listed $id $version}catch{$refused=$true}
    finally{& $Restore}
    if(-not $refused){throw 'Unsafe routine pilot receipt accepted.'}
}
Refuses {$run.event='pull_request'} {$run.event='workflow_dispatch'}
Refuses {$run.head_repository.full_name='other/repo'} {$run.head_repository.full_name='fabjoncela/Cs-script'}
Refuses {$jobs[3].conclusion='failure'} {$jobs[3].conclusion='success'}
Refuses {$jobs[2].run_attempt=2} {$jobs[2].run_attempt=1}
Refuses {$artifact.expired=$true} {$artifact.expired=$false}
Refuses {$artifact.workflow_run.head_sha='c'*40} {$artifact.workflow_run.head_sha=$sha}
Refuses {$listed.total_count=2} {$listed.total_count=1}
$refused=$false
try{Get-CafeCoreRoutinePilotReceipt $version $id $sha}catch{$refused=$true}
if(-not $refused){throw 'Routine receipt access lacked required protected environment'}
'PASS: exact main hosted pilot provenance, three real pilot jobs in same attempt, unique retained receipt; forged and incomplete evidence rejected.'
