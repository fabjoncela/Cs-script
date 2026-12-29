#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeStarterCompatibilityReview.psm1') -Force -PassThru
function Hash([string]$Text){& $module {param($t) Get-CafeStableClaimHash $t} $Text}
function Desc($min=1,$max=2,$support=@('StableStarterStateV2','StartAgentV1'),$req=@('StableStarterStateV2')){
    ConvertTo-Json -Compress -Depth 3 -InputObject ([ordered]@{
        schema=1;protocolMin=1;protocolMax=1;stateMin=$min;stateMax=$max;
        supported=[array]$support;required=[array]$req
    })
}
$stable=Desc
$legacy=Desc 1 1 @('StartAgentV1') @()
$onlySchema=Desc 2 2 @('StableStarterStateV2') @('StableStarterStateV2')
function Claim($gen,$controller,$source,$release,$desc,$prior,$caps=@('StableStarterStateV2','StartAgentV1')){
    ConvertTo-Json -Compress -Depth 3 -InputObject ([ordered]@{
        schema=1;issuer=('1'*64);owner='S-1-5-21-101-202-303-1001';rootIdentity=('2'*64);pairTag=('3'*64)
        generation=$gen;controller=$controller;controllerSource=$source;controllerRelease=$release;
        controllerDescriptor=(Hash $desc);starterDescriptor=(Hash $stable);previousReceipt=$prior;
        stateInventory=('4'*64);protocol=1;state=2;capabilities=[array]$caps
    })
}
$old=Claim 7 ('5'*64) ('6'*40) '2026.12.28.1' $stable ('7'*64)
$oldHash=Hash $old
$new=Claim 8 ('8'*64) ('9'*40) '2026.12.29.1' $stable $oldHash
function Propose($before=$old,$after=$new,$pin=$oldHash,$image=('8'*64),$source=('9'*40),
                 $version='2026.12.29.1',$s=$stable,$c=$stable,$r=$stable){
    Get-CafeStableStarterTransitionConsistency $before $after $pin $image $source $version $s $c $r
}
function Require($result,$reason){
    if($result.Status -cne 'Refused'){throw "Unexpected proposal instead of refusal $reason"}
    if($result.Reason -cne $reason){throw "Expected $reason; got $($result.Reason)"}
    if(@($result.PSObject.Properties.Name).Count -ne 2){throw 'Refusal leaked extra output'}
}
$ok=Propose
if($ok.Status -cne 'ConsistentProposalAnchorUnavailable' -or @($ok.PSObject.Properties.Name).Count -ne 1){throw 'Consistency gave admission or leaked claim'}
$narrow=Claim 8 ('8'*64) ('9'*40) '2026.12.29.1' $onlySchema $oldHash @('StableStarterStateV2')
$ok=Propose -after $narrow -c $onlySchema
if($ok.Status -cne 'ConsistentProposalAnchorUnavailable'){throw 'Narrow authorized intersection refused'}
foreach($field in @('issuer','rootIdentity','pairTag')){
    $d=ConvertFrom-Json $new
    Require (Propose -after ($new.Replace('"' + $field + '":"' + $d.$field + '"','"' + $field + '":"' + ('a'*64) + '"'))) 'StableIdentityMismatch'
}
Require (Propose -after ($new.Replace('S-1-5-21-101-202-303-1001','S-1-5-21-101-202-303-1002'))) 'StableIdentityMismatch'
Require (Propose -after ($new.Replace('"generation":8','"generation":7'))) 'GenerationMismatch'
Require (Propose -after ($new.Replace('"generation":8','"generation":9'))) 'GenerationMismatch'
Require (Propose -after ($new.Replace('"generation":8','"generation":0'))) 'ClaimUnsupported'
Require (Propose -after ($new.Replace('"generation":8','"generation":2147483648'))) 'ClaimUnsupported'
$beforeMax=Claim ([int]::MaxValue) ('5'*64) ('6'*40) '2026.12.28.1' $stable ('7'*64)
$afterMax=Claim ([int]::MaxValue) ('8'*64) ('9'*40) '2026.12.29.1' $stable (Hash $beforeMax)
Require (Propose -before $beforeMax -after $afterMax -pin (Hash $beforeMax)) 'GenerationMismatch'
Require (Propose -pin ('a'*64)) 'PredecessorMismatch'
Require (Propose -after ($new.Replace($oldHash,('a'*64)))) 'PredecessorMismatch'
Require (Propose -pin @($oldHash)) 'ExpectedPinMalformed'
Require (Propose -image ('a'*64)) 'CandidateMismatch'
Require (Propose -image @(('8'*64))) 'ExpectedPinMalformed'
Require (Propose -source ('a'*40)) 'CandidateMismatch'
Require (Propose -version '2026.12.30.1') 'CandidateMismatch'
Require (Propose -after ($new.Replace(('8'*64),('5'*64))) -image ('5'*64)) 'CandidateMismatch'
Require (Propose -after ($new.Replace('2026.12.29.1','2026.12.28.1')) -version '2026.12.28.1') 'ReleaseNotIncreasing'
Require (Propose -after ($new.Replace('2026.12.29.1','2026.12.27.1')) -version '2026.12.27.1') 'ReleaseNotIncreasing'
$padded=Claim 8 ('8'*64) ('9'*40) '2027.01.01.1' $stable $oldHash
$ok=Propose -after $padded -version '2027.01.01.1'
if($ok.Status -cne 'ConsistentProposalAnchorUnavailable'){throw 'Padded release refused'}
Require (Propose -after ($new.Replace('2026.12.29.1','2027.1.1.1')) -version '2027.1.1.1') 'ClaimMalformed'
Require (Propose -after ($new.Replace('2026.12.29.1','2026.02.30.1')) -version '2026.02.30.1') 'ClaimMalformed'
Require (Propose -after ($new.Replace(('4'*64),('a'*64)))) 'InventoryMismatch'
Require (Propose -r $legacy) 'DescriptorBindingMismatch'
$oldLegacy=Claim 7 ('5'*64) ('6'*40) '2026.12.28.1' $legacy ('7'*64)
$newLegacy=Claim 8 ('8'*64) ('9'*40) '2026.12.29.1' $stable (Hash $oldLegacy)
Require (Propose -before $oldLegacy -after $newLegacy -pin (Hash $oldLegacy) -r $legacy) 'CurrentCompatibilityRefused'
$oldImpossible=Claim 7 ('5'*64) ('6'*40) '2026.12.28.1' $onlySchema ('7'*64)
$newFromImpossible=Claim 8 ('8'*64) ('9'*40) '2026.12.29.1' $onlySchema (Hash $oldImpossible) @('StableStarterStateV2')
Require (Propose -before $oldImpossible -after $newFromImpossible -pin (Hash $oldImpossible) -c $onlySchema -r $onlySchema) 'CurrentCompatibilityRefused'
Require (Propose -s $onlySchema) 'DescriptorBindingMismatch'
Require (Propose -c @($stable)) 'DescriptorBindingMismatch'
Require (Propose -after $new -c $onlySchema) 'DescriptorBindingMismatch'
Require (Propose -after ($new.Replace(',"StartAgentV1"',''))) 'NegotiationMismatch'
$oldNarrow=Claim 7 ('5'*64) ('6'*40) '2026.12.28.1' $stable ('7'*64) @('StableStarterStateV2')
$newWide=Claim 8 ('8'*64) ('9'*40) '2026.12.29.1' $stable (Hash $oldNarrow)
Require (Propose -before $oldNarrow -after $newWide -pin (Hash $oldNarrow)) 'NegotiationMismatch'
Require (Propose -after ($new.Replace('"schema":1','"schema":1,"schema":1'))) 'ClaimNoncanonical'
Require (Propose -after (' '+$new)) 'ClaimNoncanonical'
Require (Propose -after ($new.Replace('"schema":1','"schema":1,"extra":1'))) 'ClaimMalformed'
Require (Propose -after ($new.Replace('"schema":1','"schema":true'))) 'ClaimMalformed'
Require (Propose -after ($new.Replace('"owner":','"Owner":'))) 'ClaimMalformed'
Require (Propose -after ($new.Replace('S-1-5-21-101-202-303-1001','S-1-5-21-0101-202-303-1001'))) 'ClaimMalformed'
Require (Propose -after ($new.Replace(('1'*64),('0'*64)))) 'ClaimMalformed'
Require (Propose -after @($new)) 'ClaimMalformed'
Require (Propose -after ($new.Replace('"state":2','"state":1'))) 'ClaimUnsupported'
'PASS: exact forward transition consistency only, closed refusals, no epoch/admission authority.'
