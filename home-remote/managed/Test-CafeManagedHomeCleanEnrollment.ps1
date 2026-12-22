#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeCleanEnrollment.psm1') -PassThru
Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskPlan.psm1') -Force
$sid='S-1-5-21-101-102-103-1001'
$a=New-CafeManagedCleanSignInTaskPlan -OwnerSid $sid -InteractiveSid $sid -Mode HomePC -LocalAppData 'C:\Fixture' -FreshCheckInVerified -ControllerVerified -LocalOptIn
$b=New-CafeManagedHomeTaskPlan -PairOwnerSid $sid -InteractiveUserSid $sid -Mode HomePC -LocalAppData 'C:\Fixture' -HomeUpdateOptIn -SignedPairVerified -TrustedControllerVerified -MigrationVerified
$request=@($a.Task,$b.Task)
foreach($kind in @('Success','Existing','Decline','Drop','CreateFailure','Drift','CommitFailure')){
    $s=@{Checks=0;Prepared=0;Creates=0;Commits=0;Records=@{}}
    $authority=@{
        CheckFresh={$s.Checks++;return -not ($kind -ceq 'Drop' -and $s.Checks -gt 1)}.GetNewClosure()
        CaptureConsent={return ($kind -cne 'Decline')}.GetNewClosure()
        WritePrepared={param($t) $s.Prepared++;return $true}.GetNewClosure()
        Commit={param($t) $s.Commits++;return ($kind -cne 'CommitFailure')}.GetNewClosure()
    }
    $tasks=@{
        Read={param($t) if($kind -ceq 'Existing'){return 'Conflict'};if($s.Records.ContainsKey($t.Name)){return $s.Records[$t.Name]};return 'Absent'}.GetNewClosure()
        Create={param($t) $s.Creates++;if($kind -ceq 'CreateFailure' -and $s.Creates -eq 2){return 'Refused'}
            $s.Records[$t.Name]=if($kind -ceq 'Drift' -and $s.Creates -eq 2){'Conflict'}else{'Exact'}
            return 'Created'
        }.GetNewClosure()
    }
    $value=& $mod {param($r,$a,$t) Invoke-CafeCleanEnrollmentAtRoot $r $a $t} $request $authority $tasks
    $wanted=@{Success='Enrolled';Existing='ExistingTaskNeedsReview';Decline='NotApproved';Drop='CheckInRequired';
        CreateFailure='EnrollmentRecoveryRequired';Drift='EnrollmentRecoveryRequired';CommitFailure='EnrollmentRecoveryRequired'}[$kind]
    if($value -cne $wanted){throw "Expected $wanted in $kind, got $value."}
    if($kind -cin @('Existing','Decline','Drop') -and ($s.Prepared -ne 0 -or $s.Creates -ne 0)){throw 'Unsafe state prepared or created a task.'}
    if($kind -cin @('Existing','Decline','Drop','CreateFailure','Drift') -and $s.Commits -ne 0){throw 'Unsafe state attempted activation.'}
    if($kind -ceq 'Success' -and ($s.Prepared -ne 1 -or $s.Creates -ne 2 -or $s.Commits -ne 1)){throw 'Wrong successful transaction counts.'}
}
'PASS: consent, exact task read-back, stale check-in and partial failure all precede activation. No native task accessed.'

$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$root=Join-Path $base ('CafeCleanCommit-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
try{
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{$owner=$actor.User.Value}finally{$actor.Dispose()}
    $keyFile=Join-Path $root 'publisher-key.xml'
    [IO.File]::WriteAllText($keyFile,'isolated clean enrollment test publisher')
    $pin=(Get-FileHash -LiteralPath $keyFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $policy=@{OwnerSid=$owner;Nonce=('1'*32);PublisherSha256=$pin;ControllerSha256=('3'*64);
        ControllerManifestSha256=('4'*64);ControllerVersion='2026.12.20.1';TaskPairSha256=('5'*64)}
    & $mod {
        param($r,$a)
        $refused=$false
        try{Write-CafeCleanEnrollmentRecord $r $a 'Committed'}catch{$refused=$true}
        if(-not $refused){throw 'Commit without preparation was allowed.'}
        Write-CafeCleanEnrollmentRecord $r $a 'Prepared'
        $forged=$a.Clone()
        $forged.TaskPairSha256='6'*64
        $refused=$false
        try{Write-CafeCleanEnrollmentRecord $r $forged 'Committed'}catch{$refused=$true}
        if(-not $refused){throw 'Changed task route passed the commit.'}
        Write-CafeCleanEnrollmentRecord $r $a 'Committed'
        $result=Read-CafeCleanEnrollmentRecord $r 'Committed'
        $runtime=& $script:Migration {param($p,$pin) Read-MigrationCleanEnrollment $p $pin} $r $a.PublisherSha256
        if($runtime.taskPairSha256 -cne $a.TaskPairSha256){throw 'Runtime did not recognize the separate authorized clean commit.'}
        $refused=$false
        try{$null=& $script:Migration {param($p,$pin) Read-MigrationCleanEnrollment $p $pin} $r ('0'*64)}catch{$refused=$true}
        if(-not $refused){throw 'Runtime accepted a different publisher.'}
        if($result.TaskPairSha256 -cne $a.TaskPairSha256 -or $result.OwnerSid -cne $a.OwnerSid){throw 'Protected commit changed authority.'}
        $refused=$false
        try{Write-CafeCleanEnrollmentRecord $r $a 'Committed'}catch{$refused=$true}
        if(-not $refused){throw 'Existing commit was overwritten.'}
    } $root $policy
    'PASS: protected clean enrollment commits are create-only, owner-bound, and require an identical prepare record.'
}finally{
    [IO.File]::Delete((Join-Path $root 'home-clean-enrolled.bin'))
    [IO.File]::Delete((Join-Path $root 'home-clean-prepared.bin'))
    [IO.File]::Delete((Join-Path $root 'publisher-key.xml'))
    [IO.Directory]::Delete($root)
}

& $mod {
    $state=@{CreateCalls=0;Value=$null;Checks=0}
    $route=@{
        ReadRoute={param($kind) return $state.Value}.GetNewClosure()
        PlanRoute={param($kind,$old) return 'exact-link-proof'}
        CompareAndSetRoute={param($kind,$before,$after)
            $state.CreateCalls++
            if($state.Value -ne $before){return $false}
            $state.Value=$after
            return $true
        }.GetNewClosure()
    }
    $revoked={ $state.Checks++; return ($state.Checks -eq 1) }.GetNewClosure()
    if((Publish-CafeCleanDesktopAfterEnrollment $route $revoked) -cne 'ShortcutNeedsReview' -or $state.CreateCalls -ne 0){throw 'Changed enrollment did not stop shortcut publishing.'}
    $state.Value='unrelated-existing-link'
    if((Publish-CafeCleanDesktopAfterEnrollment $route {$true}) -cne 'ExistingShortcutUnchanged' -or $state.CreateCalls -ne 0){throw 'Existing Desktop link was not preserved.'}
    $state.Value=$null
    if((Publish-CafeCleanDesktopAfterEnrollment $route {$true}) -cne 'ShortcutCreated' -or $state.CreateCalls -ne 1 -or $state.Value -cne 'exact-link-proof'){throw 'Approved Desktop link was not created once.'}
}
'PASS: Desktop link is create-only, with changed consent and conflicts leaving it unchanged.'
