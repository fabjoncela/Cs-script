#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Seed,[Parameter(Mandatory)][string]$Target)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafePortableProofPlan.psm1') -Force
$commit='f032fdd933d33baa114cd32465d1e82616be33fd'
$ref='refs/tags/cafe-portable-transition-v2026.12.19.14-to-v2026.12.19.15'
$approved=@{Repository='fabjoncela/Cs-script';EventName='workflow_dispatch';Ref=$ref;
    WorkflowRef=('fabjoncela/Cs-script/.github/workflows/cafe-portable-transition-attest.yml@'+$ref);
    Commit=$commit;WorkflowCommit=$commit;ReviewedCommit=$commit;
    ApprovedSeedSha256='e43981deae810c6eb9cffed3bcf15e6ed9cc3c0f15385a542a98024d3bea0d63';
    ApprovedTargetSha256='9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5';
    Confirmation='APPROVE EXACT .14 TO .15 PORTABLE PROOF ONLY'}
if(-not (Confirm-CafePortableProofGate @approved)){throw 'Expected independently approved gate outcome.'}
foreach($case in @(
    @('Ref','refs/heads/main'),@('EventName','pull_request'),@('ReviewedCommit',''),
    @('WorkflowCommit',('0'*40)),@('ApprovedSeedSha256',$approved.ApprovedTargetSha256),@('Confirmation','')
)){
    $rejected=$approved.Clone()
    $rejected[$case[0]]=$case[1]
    try{Confirm-CafePortableProofGate @rejected;throw 'Unexpected pass.'}
    catch{if($_.Exception.Message -cnotlike 'Submission is not the exact*'){throw}}
}
Assert-CafePortableProofPair -Seed $Seed -Target $Target
try{Assert-CafePortableProofPair -Seed $Target -Target $Seed;throw 'Unexpected pass.'}
catch{if($_.Exception.Message -cnotlike 'Portable attestation subject is not*'){throw}}
$root=Join-Path $env:TEMP ('CafePortableProofNegative-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$wrong=Join-Path $root 'wrong.bat'
$bytes=[IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Target).Path)
$bytes[$bytes.Length-1]=$bytes[$bytes.Length-1] -bxor 1
[IO.File]::WriteAllBytes($wrong,$bytes)
try{
    try{Assert-CafePortableProofPair -Seed $Seed -Target $wrong;throw 'Unexpected pass.'}
    catch{if($_.Exception.Message -cnotlike 'Portable attestation subject is not*'){throw}}
}finally{Remove-Item -LiteralPath $wrong;Remove-Item -LiteralPath $root}
'PASS: native exact pair; wrong context, missing reviews, swapped roles and same-size tampering refused.'
