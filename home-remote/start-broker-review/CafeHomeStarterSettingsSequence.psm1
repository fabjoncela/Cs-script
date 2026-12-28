#Requires -Version 5.1
# Review-only Settings transaction. No default/native adapter or binding to
# portable Cafe. All callbacks belong to the independently authenticated host.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Test-CafeStarterSettingsFacts($Facts) {
    if($Facts -isnot [pscustomobject]){return $false}
    $fields=@('OwnerSid','PairTag','Origin','StarterVersion','AgentSha256','ContextVerified','PrivateServeVerified','LocalPhase')
    if(@($Facts.PSObject.Properties.Name).Count -ne $fields.Count){return $false}
    foreach($name in $fields){if($name -cnotin $Facts.PSObject.Properties.Name){return $false}}
    return ($Facts.ContextVerified -is [bool] -and $Facts.ContextVerified -and
        $Facts.PrivateServeVerified -is [bool] -and $Facts.PrivateServeVerified -and
        $Facts.OwnerSid -is [string] -and $Facts.OwnerSid -cmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -and
        $Facts.PairTag -is [string] -and $Facts.PairTag -cmatch '\A[a-f0-9]{64}\z' -and
        $Facts.Origin -is [string] -and $Facts.Origin -cmatch '\Ahttps://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.ts\.net(?::[1-9][0-9]{0,4})?\z' -and
        $Facts.StarterVersion -is [string] -and $Facts.StarterVersion -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -and
        $Facts.AgentSha256 -is [string] -and $Facts.AgentSha256 -cmatch '\A[a-f0-9]{64}\z' -and
        $Facts.LocalPhase -is [string] -and $Facts.LocalPhase -cin @('Empty','Prepared','Enabled','Off'))
}

function Read-CafeStarterSettingsBinding([scriptblock]$Probe) {
    $p=& $Probe
    if(-not (Test-CafeStarterSettingsFacts $p)){return $null}
    $uri=[uri]$p.Origin
    if($uri.GetLeftPart([UriPartial]::Authority) -cne $p.Origin){return $null}
    # Copy known primitive fields: a later probe must not be able to mutate
    # the original comparison object through a shared reference.
    return [pscustomobject]@{OwnerSid=$p.OwnerSid;PairTag=$p.PairTag;Origin=$p.Origin;StarterVersion=$p.StarterVersion
        AgentSha256=$p.AgentSha256;ContextVerified=$true;PrivateServeVerified=$true;LocalPhase=$p.LocalPhase}
}

function Test-CafeStarterSettingsSamePair($Before,$Current,[string]$Phase) {
    if($null -eq $Before -or $null -eq $Current -or $Current.LocalPhase -cne $Phase){return $false}
    foreach($field in @('OwnerSid','PairTag','Origin','StarterVersion','AgentSha256')){
        if($Current.$field -cne $Before.$field){return $false}
    }
    return $true
}

function Assert-CafeStarterSettingsAdapter([hashtable]$HostAdapter) {
    $keys=@('ConfirmLocal','TryEnterOwnedFence','ProbeVerifiedBinding','OpenFullPairSecret','EnrollOnce',
        'PublishProtectedConsent','RecordLocalOff','OpenScopedSecret','RevokeOnce')
    if($HostAdapter.Count -ne $keys.Count){throw 'Unexpected Settings adapter.'}
    foreach($key in $keys){
        if($key -cnotin $HostAdapter.Keys -or $HostAdapter[$key] -isnot [scriptblock]){throw 'Unexpected Settings adapter.'}
    }
}

function Invoke-CafeHomeStarterSettingsChoice {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Enable','Disable')][string]$Choice,[Parameter(Mandatory)][hashtable]$HostAdapter)
    # This review entry MUST NOT be exported from the mutable portable BAT.
    # Its host must prove the signed controller and exact module closure,
    # current user/login + authenticated Home state and independently private
    # Serve origin before supplying callbacks. No browser/query-supplied facts.
    $lease=$null;$full=$null;$scoped=$null
    $off=$false;$offAttempted=$false;$serverMayHaveEnrolled=$false
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $Choice -cnotin @('Enable','Disable')){return 'NotEligible'}
        Assert-CafeStarterSettingsAdapter $HostAdapter
        $visible=$null
        if($Choice -ceq 'Enable'){
            $visible=Read-CafeStarterSettingsBinding $HostAdapter.ProbeVerifiedBinding
            if(-not $visible -or $visible.LocalPhase -cne 'Empty'){return 'UnavailableOrRecoveryRequired'}
        }
        # UI is fixed local wording and defaults to No; there are no secrets
        # in its input. Do not hold a native fence while awaiting the user.
        $answer=& $HostAdapter.ConfirmLocal $Choice
        if($answer -isnot [bool] -or -not $answer){return 'NotApproved'}
        $lease=& $HostAdapter.TryEnterOwnedFence
        if($lease -isnot [IDisposable]){return 'DeferredBusy'}
        if($Choice -ceq 'Disable'){
            # This must work even when the Starter EXE, remote transport,
            # pairing, or signed approval is missing. The callback still
            # verifies the ordinary Windows owner and fixed local state path.
            $offAttempted=$true
            $stored=& $HostAdapter.RecordLocalOff
            if($stored -isnot [string]){return 'LocalOffNotConfirmed'}
            if($stored -ceq 'StarterNotInstalled'){return 'NotInstalled'}
            if($stored -cne 'LocalOptOutRecorded'){return 'LocalOffNotConfirmed'}
            $off=$true
            $p=Read-CafeStarterSettingsBinding $HostAdapter.ProbeVerifiedBinding
            if(-not $p -or $p.LocalPhase -cne 'Off'){return 'LocalOffRemoteUnconfirmed'}
            $scoped=& $HostAdapter.OpenScopedSecret $p
            if($scoped -isnot [Security.SecureString]){return 'LocalOffRemoteUnconfirmed'}
            $still=Read-CafeStarterSettingsBinding $HostAdapter.ProbeVerifiedBinding
            if(-not (Test-CafeStarterSettingsSamePair $p $still 'Off')){return 'LocalOffRemoteUnconfirmed'}
            $response=& $HostAdapter.RevokeOnce $p $scoped
            if($response -is [pscustomobject]){
                if($response.ScopedToken -is [Security.SecureString] -and -not [object]::ReferenceEquals($response.ScopedToken,$scoped)){
                    $response.ScopedToken.Dispose()
                }
                if($response.Status -ceq 'Revoked' -and $null -eq $response.ScopedToken){return 'LocalOffRevoked'}
            }
            return 'LocalOffRemoteUnconfirmed'
        }
        $locked=Read-CafeStarterSettingsBinding $HostAdapter.ProbeVerifiedBinding
        if(-not (Test-CafeStarterSettingsSamePair $visible $locked 'Empty')){return 'UnavailableOrRecoveryRequired'}
        # Open the existing protected pairing directly into SecureString
        # under the controller's verified pairing snapshot, not Read-HomeConfig.
        $full=& $HostAdapter.OpenFullPairSecret $locked
        if($full -isnot [Security.SecureString]){return 'UnavailableOrRecoveryRequired'}
        $current=Read-CafeStarterSettingsBinding $HostAdapter.ProbeVerifiedBinding
        if(-not (Test-CafeStarterSettingsSamePair $locked $current 'Empty')){return 'UnavailableOrRecoveryRequired'}
        # The backend rotates an enrolled token. Do not retry or silently ask
        # a second installation to enable if the response could have been lost.
        $serverMayHaveEnrolled=$true
        try{$response=& $HostAdapter.EnrollOnce $locked $full}
        finally{$full.Dispose();$full=$null}
        if($response -isnot [pscustomobject]){return 'EnrollmentUnknownReviewRequired'}
        $scoped=$response.ScopedToken
        if($response.Status -cne 'Enrolled' -or $scoped -isnot [Security.SecureString] -or
           $scoped.Length -ne 43 -or -not $scoped.IsReadOnly()){return 'EnrollmentUnknownReviewRequired'}
        $after=Read-CafeStarterSettingsBinding $HostAdapter.ProbeVerifiedBinding
        if(-not (Test-CafeStarterSettingsSamePair $locked $after 'Empty')){return 'EnrollmentUnknownReviewRequired'}
        $saved=& $HostAdapter.PublishProtectedConsent $after $scoped
        if($saved -isnot [string] -or $saved -cne 'RecordsPreparedNotStarted'){return 'EnrollmentUnknownReviewRequired'}
        # Nothing starts or installs a task here. A separate trusted native
        # setup may start the exact verified persistent host in this logon.
        return 'RecordsPreparedNotStarted'
    }catch{
        if($off){return 'LocalOffRemoteUnconfirmed'}
        if($offAttempted){return 'LocalOffNotConfirmed'}
        if($serverMayHaveEnrolled){return 'EnrollmentUnknownReviewRequired'}
        return 'UnavailableOrRecoveryRequired'
    }finally{
        if($full -is [Security.SecureString]){$full.Dispose()}
        if($scoped -is [Security.SecureString]){$scoped.Dispose()}
        if($lease -is [IDisposable]){try{$lease.Dispose()}catch{}}
    }
}

Export-ModuleMember -Function Invoke-CafeHomeStarterSettingsChoice
