# Fixed future worker seam. Deliberately no approved native host or controller
# yet. A later independently attested source revision must replace this
# CLOSED admission table; never derive an admission from local binding alone.
function Get-CafeCenterIndependentHomeStatusAdmissionReview { return }

function Test-CafeCenterIndependentHomeStatusAdmissionReview($Admission) {
    if($null -eq $Admission -or $Admission -isnot [System.Collections.IDictionary] -or $Admission.Count -ne 4){return $false}
    foreach($key in @('Capability','ControllerDigest','ControllerVersion','IndependentProofDigest')){
        if(-not $Admission.Contains($key) -or $Admission[$key] -isnot [string]){return $false}
    }
    return ($Admission.Capability -ceq 'HeldReadOnlyHomeStatusContainedV1' -and
        $Admission.ControllerDigest -cmatch '\A[a-f0-9]{64}\z' -and
        $Admission.ControllerVersion -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -and
        $Admission.IndependentProofDigest -cmatch '\A[a-f0-9]{64}\z')
}

function Set-CafeCenterRetainedHomeStatusReview($Rows,[string]$Root,[long]$Started){
    # Only the canonical four-row, conflict-free Home path can enter here.
    if(@($Rows).Count -ne 4 -or ($Rows.Id -join ',') -cne 'cafe,agent,controller,starter' -or
       $Rows[0].ReasonCode -cne 'HomeRuntimeUnverified'){return}
    # Do not promote local build labels or stale observations to proof of a
    # semantic version. Preserve their separate running and health wording.
    foreach($row in $Rows){$row.Version='Unknown';$row.VersionState='Unavailable'}
    $admitted=Get-CafeCenterIndependentHomeStatusAdmissionReview
    if(-not (Test-CafeCenterIndependentHomeStatusAdmissionReview $admitted)){return}
    if(-not (Test-CafeCenterHomeTransportMode $Root)){return}
    $status=Get-CafeCenterHeldHomeStatusReview $Root $admitted.ControllerDigest $admitted.ControllerVersion
    $now=[DateTime]::UtcNow.Ticks
    if($now -lt $Started -or $now-$Started -gt [TimeSpan]::FromSeconds(15).Ticks -or
       -not $status -or $status.Reason -cne 'HomeRuntimeVerified' -or
       $status.Cafe -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $status.Agent -cne $status.Cafe -or $status.Controller -cne $admitted.ControllerVersion){return}
    foreach($row in $Rows){if(-not (Get-CafeCenterStatusFreshness $row $now)){return}}
    if($status.AgentHealth -cnotin @('Not confirmed','Matching reported process and recent check-in','Matching reported process; check-in not confirmed')){return}
    # Independent retained proof does not prove a running agent, a Starter
    # receiver or update discovery. Keep the earlier observation time; never
    # refresh a stale process row merely because retained proof succeeded.
    $Rows[0].Version=$status.Cafe;$Rows[0].VersionState='VerifiedRuntime'
    $Rows[0].ReasonCode='HomeRuntimeVerified';$Rows[0].Health='Active retained Home runtime proof verified'
    $Rows[1].Version=$status.Agent;$Rows[1].VersionState='VerifiedRuntime'
    $Rows[1].Health=$status.AgentHealth
    $Rows[1].Running=if($status.AgentHealth -ceq 'Not confirmed'){'Not confirmed'}else{'Matching local process observed'}
    $Rows[2].Version=$status.Controller;$Rows[2].VersionState='VerifiedRuntime'
    $Rows[2].Health='Independently admitted controller and retained runtime proof verified'
    $Rows[2].ReasonCode='HomeRuntimeVerified'
}
