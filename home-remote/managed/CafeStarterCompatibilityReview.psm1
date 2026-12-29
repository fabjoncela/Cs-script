#Requires -Version 5.1
# Review-only pure compatibility policy. No imports, proof admission, file or
# native operations. Output is a proposal, never enrollment/dispatch authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:KnownCapabilities=@('StableStarterStateV2','StartAgentV1')
$script:Fields=@('schema','protocolMin','protocolMax','stateMin','stateMax','supported','required')

function Test-CafeStarterCapabilityList($Value) {
    if($Value -isnot [array] -or $Value.Count -gt $script:KnownCapabilities.Count){return $false}
    $previous=''
    foreach($v in $Value){
        if($v -isnot [string] -or $script:KnownCapabilities -cnotcontains $v){return $false}
        if($previous -and [string]::CompareOrdinal($previous,$v) -ge 0){return $false}
        $previous=$v
    }
    return $true
}

function Read-CafeStarterCompatibilityDescriptor([string]$Json){
    # The closed compact canonical format rejects duplicate/case-folded keys,
    # extra fields, alternative encodings and reordered/duplicate capabilities.
    if([string]::IsNullOrEmpty($Json) -or $Json.Length -gt 1024){throw 'DescriptorMalformed'}
    try{$d=ConvertFrom-Json -InputObject $Json -ErrorAction Stop}catch{throw 'DescriptorMalformed'}
    if($null -eq $d -or $d -isnot [pscustomobject]){throw 'DescriptorMalformed'}
    $names=@($d.PSObject.Properties.Name)
    if($names.Count -ne $script:Fields.Count){throw 'DescriptorMalformed'}
    for($i=0;$i -lt $names.Count;$i++){if($names[$i] -cne $script:Fields[$i]){throw 'DescriptorMalformed'}}
    foreach($name in $script:Fields[0..4]){
        $n=$d.$name
        if($n -isnot [int] -and $n -isnot [long]){throw 'DescriptorMalformed'}
    }
    if($d.schema -ne 1 -or $d.protocolMin -ne 1 -or $d.protocolMax -ne 1 -or
       $d.stateMin -lt 1 -or $d.stateMax -gt 2 -or $d.stateMin -gt $d.stateMax){throw 'DescriptorUnsupported'}
    if(-not (Test-CafeStarterCapabilityList $d.supported) -or -not (Test-CafeStarterCapabilityList $d.required)){throw 'DescriptorUnsupported'}
    foreach($cap in $d.required){if($d.supported -cnotcontains $cap){throw 'DescriptorUnsupported'}}
    # A stable schema must explicitly advertise its known capability.
    if(($d.stateMax -eq 2) -ne ($d.supported -ccontains 'StableStarterStateV2')){throw 'DescriptorUnsupported'}
    $ordered=[ordered]@{}
    foreach($name in $script:Fields){$ordered[$name]=$d.$name}
    if((ConvertTo-Json -InputObject $ordered -Compress -Depth 3) -cne $Json){throw 'DescriptorNoncanonical'}
    return [pscustomobject]$ordered
}

function Get-CafeStableStarterCompatibilityProposal {
    param([string]$StarterDescriptor,[string]$CandidateControllerDescriptor,
          [string]$RollbackControllerDescriptor,[object[]]$PriorAuthorizedCapabilities)
    # This negotiation intentionally includes the retained rollback reader and
    # refuses state V1 postcommit. Legacy restore is a different transaction.
    try{
        $s=Read-CafeStarterCompatibilityDescriptor $StarterDescriptor
        $c=Read-CafeStarterCompatibilityDescriptor $CandidateControllerDescriptor
        $r=Read-CafeStarterCompatibilityDescriptor $RollbackControllerDescriptor
        if(-not (Test-CafeStarterCapabilityList $PriorAuthorizedCapabilities)){throw 'PriorPolicyUnsupported'}
        $min=[Math]::Max($s.stateMin,[Math]::Max($c.stateMin,$r.stateMin))
        $max=[Math]::Min($s.stateMax,[Math]::Min($c.stateMax,$r.stateMax))
        if($min -gt $max -or $max -ne 2){throw 'StableRollbackStateUnsupported'}
        $caps=@(foreach($cap in $script:KnownCapabilities){
            if($s.supported -ccontains $cap -and $c.supported -ccontains $cap -and
               $r.supported -ccontains $cap -and $PriorAuthorizedCapabilities -ccontains $cap){$cap}
        })
        # Stable state capability is required for proposal even if a descriptor
        # omitted it from required. Never silently widen prior owner policy.
        if($caps -cnotcontains 'StableStarterStateV2'){throw 'RequiredCapabilityUnavailable'}
        foreach($d in @($s,$c,$r)){
            foreach($cap in $d.required){if($caps -cnotcontains $cap){throw 'RequiredCapabilityUnavailable'}}
        }
        return [pscustomobject][ordered]@{Status='CompatibleProposalOnly';Protocol=1;State=2;Capabilities=$caps}
    }catch{
        # Only closed refusal codes, no exception strings or input material.
        $known=@('DescriptorMalformed','DescriptorUnsupported','DescriptorNoncanonical',
            'PriorPolicyUnsupported','StableRollbackStateUnsupported','RequiredCapabilityUnavailable')
        $reason=$_.Exception.Message
        if($known -cnotcontains $reason){$reason='DescriptorMalformed'}
        return [pscustomobject][ordered]@{Status='Refused';Reason=$reason}
    }
}
Export-ModuleMember -Function Get-CafeStableStarterCompatibilityProposal
