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
          [string]$RollbackControllerDescriptor,[object]$PriorAuthorizedCapabilities)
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


# Review-only successor consistency. Claims are not authenticated merely
# because they parse or match. No independent monotonic anchor exists.
$script:StableFields=@('schema','issuer','owner','rootIdentity','pairTag','generation',
    'controller','controllerSource','controllerRelease','controllerDescriptor','starterDescriptor',
    'previousReceipt','stateInventory','protocol','state','capabilities')
function Get-CafeStableClaimHash([string]$Text){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{([BitConverter]::ToString($sha.ComputeHash([Text.UTF8Encoding]::new($false,$true).GetBytes($Text)))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Test-CafeStableClaimDigest($Value,[int]$Length=64){
    return ($Value -is [string] -and $Value.Length -eq $Length -and $Value -cmatch '\A[a-f0-9]+\z' -and $Value -cnotmatch '\A0+\z')
}
function Read-CafeStableControllerClaim($Json){
    if($Json -isnot [string] -or [string]::IsNullOrEmpty($Json) -or $Json.Length -gt 4096){throw 'ClaimMalformed'}
    try{$d=ConvertFrom-Json -InputObject $Json -ErrorAction Stop}catch{throw 'ClaimMalformed'}
    if($null -eq $d -or $d -isnot [pscustomobject]){throw 'ClaimMalformed'}
    $names=@($d.PSObject.Properties.Name)
    if($names.Count -ne $script:StableFields.Count){throw 'ClaimMalformed'}
    for($i=0;$i -lt $names.Count;$i++){if($names[$i] -cne $script:StableFields[$i]){throw 'ClaimMalformed'}}
    foreach($name in @('schema','generation','protocol','state')){
        if($d.$name -isnot [int] -and $d.$name -isnot [long]){throw 'ClaimMalformed'}
    }
    if($d.schema -ne 1 -or $d.protocol -ne 1 -or $d.state -ne 2 -or
       $d.generation -lt 1 -or $d.generation -gt [int]::MaxValue){throw 'ClaimUnsupported'}
    foreach($name in @('issuer','rootIdentity','pairTag','controller','controllerDescriptor','starterDescriptor','previousReceipt','stateInventory')){
        if(-not (Test-CafeStableClaimDigest $d.$name)){throw 'ClaimMalformed'}
    }
    if(-not (Test-CafeStableClaimDigest $d.controllerSource 40)){throw 'ClaimMalformed'}
    if($d.owner -isnot [string] -or $d.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){throw 'ClaimMalformed'}
    try{
        $sid=[Security.Principal.SecurityIdentifier]::new($d.owner)
        if($sid.Value -cne $d.owner){throw 'ClaimMalformed'}
    }catch{throw 'ClaimMalformed'}
    # Match the existing Get-CafeManagedVersion grammar without importing the
    # production Core module into this isolated review policy.
    if($d.controllerRelease -isnot [string] -or $d.controllerRelease -cnotmatch '\A([0-9]{4}\.[0-9]{2}\.[0-9]{2})\.[1-9][0-9]{0,8}\z'){throw 'ClaimMalformed'}
    try{
        $null=[DateTime]::ParseExact($Matches[1],'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture)
        $null=[Version]::Parse($d.controllerRelease)
    }catch{throw 'ClaimMalformed'}
    if(-not (Test-CafeStarterCapabilityList $d.capabilities) -or $d.capabilities -cnotcontains 'StableStarterStateV2'){throw 'ClaimUnsupported'}
    $ordered=[ordered]@{}
    foreach($name in $script:StableFields){$ordered[$name]=$d.$name}
    if((ConvertTo-Json -InputObject $ordered -Compress -Depth 3) -cne $Json){throw 'ClaimNoncanonical'}
    return [pscustomobject]$ordered
}
function Get-CafeStableStarterTransitionConsistency {
    param([object]$CurrentClaim,[object]$SuccessorClaim,[object]$ExpectedCurrentClaimSha256,
          [object]$ExpectedCandidateControllerSha256,[object]$ExpectedCandidateSource,[object]$ExpectedCandidateRelease,
          [object]$StarterDescriptor,[object]$CandidateControllerDescriptor,[object]$RollbackControllerDescriptor)
    try{
        $before=Read-CafeStableControllerClaim $CurrentClaim
        $after=Read-CafeStableControllerClaim $SuccessorClaim
        foreach($pin in @($ExpectedCurrentClaimSha256,$ExpectedCandidateControllerSha256)){
            if(-not (Test-CafeStableClaimDigest $pin)){throw 'ExpectedPinMalformed'}
        }
        if(-not (Test-CafeStableClaimDigest $ExpectedCandidateSource 40) -or $ExpectedCandidateRelease -isnot [string]){throw 'ExpectedPinMalformed'}
        if((Get-CafeStableClaimHash $CurrentClaim) -cne $ExpectedCurrentClaimSha256 -or
           $after.previousReceipt -cne $ExpectedCurrentClaimSha256){throw 'PredecessorMismatch'}
        foreach($field in @('issuer','owner','rootIdentity','pairTag')){
            if($before.$field -cne $after.$field){throw 'StableIdentityMismatch'}
        }
        if($before.generation -ge [int]::MaxValue -or $after.generation -ne ([long]$before.generation+1)){throw 'GenerationMismatch'}
        if($after.controller -ceq $before.controller -or $after.controller -cne $ExpectedCandidateControllerSha256 -or
           $after.controllerSource -cne $ExpectedCandidateSource -or $after.controllerRelease -cne $ExpectedCandidateRelease){throw 'CandidateMismatch'}
        # This is a forward-upgrade consistency check only, never a rollback
        # selector. A future explicit rollback requires its own reviewed policy.
        if([Version]::Parse($after.controllerRelease) -le [Version]::Parse($before.controllerRelease)){throw 'ReleaseNotIncreasing'}
        if($after.stateInventory -cne $before.stateInventory){throw 'InventoryMismatch'}
        foreach($d in @($StarterDescriptor,$CandidateControllerDescriptor,$RollbackControllerDescriptor)){
            if($d -isnot [string] -or [string]::IsNullOrEmpty($d) -or $d.Length -gt 1024){throw 'DescriptorBindingMismatch'}
        }
        $starterHash=Get-CafeStableClaimHash $StarterDescriptor
        if($before.starterDescriptor -cne $starterHash -or $after.starterDescriptor -cne $starterHash -or
           $before.controllerDescriptor -cne (Get-CafeStableClaimHash $RollbackControllerDescriptor) -or
           $after.controllerDescriptor -cne (Get-CafeStableClaimHash $CandidateControllerDescriptor)){throw 'DescriptorBindingMismatch'}
        # Reject an impossible already-current claim; a candidate that merely
        # narrows unsupported prior capabilities cannot repair its provenance.
        $currentProposal=Get-CafeStableStarterCompatibilityProposal $StarterDescriptor $RollbackControllerDescriptor $RollbackControllerDescriptor $before.capabilities
        if($currentProposal.Status -cne 'CompatibleProposalOnly' -or
           $before.protocol -ne $currentProposal.Protocol -or $before.state -ne $currentProposal.State -or
           ($before.capabilities -join ',') -cne ($currentProposal.Capabilities -join ',')){throw 'CurrentCompatibilityRefused'}
        $proposal=Get-CafeStableStarterCompatibilityProposal $StarterDescriptor $CandidateControllerDescriptor $RollbackControllerDescriptor $before.capabilities
        if($proposal.Status -cne 'CompatibleProposalOnly'){throw 'CompatibilityRefused'}
        if($after.protocol -ne $proposal.Protocol -or $after.state -ne $proposal.State -or
           ($after.capabilities -join ',') -cne ($proposal.Capabilities -join ',')){throw 'NegotiationMismatch'}
        # Neither caller-provided pins nor coherent local records authenticate
        # provenance or resist restoration of all files. Never admit a rotation.
        return [pscustomobject][ordered]@{Status='ConsistentProposalAnchorUnavailable'}
    }catch{
        $known=@('ClaimMalformed','ClaimUnsupported','ClaimNoncanonical','ExpectedPinMalformed',
            'PredecessorMismatch','StableIdentityMismatch','GenerationMismatch','CandidateMismatch',
            'ReleaseNotIncreasing','InventoryMismatch','DescriptorBindingMismatch','CurrentCompatibilityRefused','CompatibilityRefused','NegotiationMismatch')
        $reason=$_.Exception.Message
        if($known -cnotcontains $reason){$reason='ClaimMalformed'}
        return [pscustomobject][ordered]@{Status='Refused';Reason=$reason}
    }
}
Export-ModuleMember -Function Get-CafeStableStarterCompatibilityProposal,Get-CafeStableStarterTransitionConsistency
