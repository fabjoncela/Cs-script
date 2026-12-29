#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'CafeStarterCompatibilityReview.psm1') -Force
function New-Descriptor($min=1,$max=2,$supported=@('StableStarterStateV2','StartAgentV1'),$required=@('StableStarterStateV2')){
    ConvertTo-Json -Compress -Depth 3 -InputObject ([ordered]@{
        schema=1;protocolMin=1;protocolMax=1;stateMin=$min;stateMax=$max;
        supported=[array]$supported;required=[array]$required
    })
}
function Assert-Refused($s,$c,$r,$policy,$expected){
    $got=Get-CafeStableStarterCompatibilityProposal $s $c $r $policy
    if($got.Status -cne 'Refused' -or $got.Reason -cne $expected){throw "Expected $expected; got $($got.Status)/$($got.Reason)"}
}
$v2=New-Descriptor
$v1=New-Descriptor 1 1 @('StartAgentV1') @()
$policy=@('StableStarterStateV2','StartAgentV1')
$ok=Get-CafeStableStarterCompatibilityProposal $v2 $v2 $v2 $policy
if($ok.Status -cne 'CompatibleProposalOnly' -or $ok.Protocol -ne 1 -or $ok.State -ne 2 -or
   ($ok.Capabilities -join ',') -cne ($policy -join ',')){throw 'Exact deterministic negotiation failed'}
$limited=Get-CafeStableStarterCompatibilityProposal $v2 $v2 $v2 @('StableStarterStateV2')
if($limited.Status -cne 'CompatibleProposalOnly' -or ($limited.Capabilities -join ',') -cne 'StableStarterStateV2'){throw 'Prior policy widened'}
$reqStart=New-Descriptor 2 2 $policy $policy
Assert-Refused $reqStart $v2 $v2 @('StableStarterStateV2') 'RequiredCapabilityUnavailable'
Assert-Refused $v2 $v2 $v1 $policy 'StableRollbackStateUnsupported'
Assert-Refused $v1 $v2 $v2 $policy 'StableRollbackStateUnsupported'
Assert-Refused $v2 $v2 $v2 @('StartAgentV1') 'RequiredCapabilityUnavailable'
Assert-Refused $v2 $v2 $v2 'StableStarterStateV2' 'PriorPolicyUnsupported'
Assert-Refused $v2 $v2 $v2 @('Unknown') 'PriorPolicyUnsupported'
Assert-Refused $v2 $v2 $v2 @('StartAgentV1','StableStarterStateV2') 'PriorPolicyUnsupported'
Assert-Refused $v2 $v2 $v2 @('StableStarterStateV2','StableStarterStateV2') 'PriorPolicyUnsupported'
Assert-Refused '' $v2 $v2 $policy 'DescriptorMalformed'
Assert-Refused (' ' + $v2) $v2 $v2 $policy 'DescriptorNoncanonical'
Assert-Refused ($v2.Replace('"schema":1','"schema":1,"schema":1')) $v2 $v2 $policy 'DescriptorNoncanonical'
Assert-Refused ($v2.Replace('"schema":1','"schema":1,"extra":1')) $v2 $v2 $policy 'DescriptorMalformed'
Assert-Refused ($v2.Replace('"schema":1','"Schema":1')) $v2 $v2 $policy 'DescriptorMalformed'
Assert-Refused ($v2.Replace('"schema":1','"schema":true')) $v2 $v2 $policy 'DescriptorMalformed'
Assert-Refused ($v2.Replace('"schema":1','"schema":2')) $v2 $v2 $policy 'DescriptorUnsupported'
Assert-Refused ($v2.Replace('"protocolMax":1','"protocolMax":2')) $v2 $v2 $policy 'DescriptorUnsupported'
Assert-Refused ($v2.Replace('"stateMin":1','"stateMin":3')) $v2 $v2 $policy 'DescriptorUnsupported'
Assert-Refused (New-Descriptor 2 2 @('StableStarterStateV2','Unknown') @()) $v2 $v2 $policy 'DescriptorUnsupported'
Assert-Refused (New-Descriptor 2 2 @('StableStarterStateV2') @('StartAgentV1')) $v2 $v2 $policy 'DescriptorUnsupported'
Assert-Refused (New-Descriptor 2 2 @('StartAgentV1') @()) $v2 $v2 $policy 'DescriptorUnsupported'
Assert-Refused (New-Descriptor 2 2 @('StableStarterStateV2','StableStarterStateV2') @()) $v2 $v2 $policy 'DescriptorUnsupported'
Assert-Refused ($v2.Replace('"required":["StableStarterStateV2"]','"required":"StableStarterStateV2"')) $v2 $v2 $policy 'DescriptorUnsupported'
'PASS: closed compatibility descriptor, deterministic intersection, rollback reader, refusal and no authority output.'
