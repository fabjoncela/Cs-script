#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInTaskRoute.psm1') -PassThru -Force

& $module {
    function Assert-True([bool]$Value,[string]$Message){if(-not $Value){throw $Message}}
    function Assert-Rejected([scriptblock]$Call,[string]$Message){
        $reject=$false
        try{$null=& $Call}catch{$reject=$true}
        Assert-True $reject $Message
    }

    $sid='S-1-5-21-1-2-3-1001'
    $other='S-1-5-21-1-2-3-1002'
    $sddl='O:'+$sid+'G:SYD:P(A;;FA;;;SY)(A;;FA;;;'+$sid+')'
    $legacyArgs='-NoProfile -STA -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('Write-Output fixture'))
    $policy=@{OwnerSid=$sid;PowerShellPath='C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
        LegacyArgumentsSha256=(Get-CafeRouteDigest ($script:Utf8.GetBytes($legacyArgs)))
        ControllerPath='C:\Local & Testing\CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe';ControllerSha256=('1'*64)}
    $xml=@"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="$script:XmlNs">
  <RegistrationInfo><Author>Fixture owner</Author><URI>$script:Path</URI><Description>Existing option &amp; history</Description></RegistrationInfo>
  <Triggers><LogonTrigger><Enabled>false</Enabled><UserId>$sid</UserId></LogonTrigger></Triggers>
  <Principals><Principal id="Author"><UserId>$sid</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><Enabled>false</Enabled><ExecutionTimeLimit>PT0S</ExecutionTimeLimit></Settings>
  <Actions Context="Author"><Exec><Command>$($policy.PowerShellPath)</Command><Arguments>$legacyArgs</Arguments></Exec></Actions>
</Task>
"@
    $before=ConvertTo-CafeRouteSnapshot $xml $sddl
    $after=Get-CafePlannedSignInRoute $policy $before
    $old=Read-CafeRouteSnapshot $before $policy
    $new=Read-CafeRouteSnapshot $after $policy
    Assert-True ((Get-CafeApprovedLegacyArgumentsDigest $before) -ceq $policy.LegacyArgumentsSha256) 'Controller must derive the exact approved legacy arguments digest.'
    Assert-Rejected {Get-CafeApprovedLegacyArgumentsDigest $after} 'A managed snapshot is not a legacy approval.'
    Assert-Rejected {Get-CafeApprovedLegacyArgumentsDigest 'not-base64!'} 'Malformed signed snapshot must be rejected.'
    Assert-True ($new.Mode -ceq 'Managed' -and $old.Mode -ceq 'Legacy' -and $new.Security -ceq $old.Security) 'Must preserve task owner/group/DACL.'
    Assert-True ($new.Command.InnerText -ceq $policy.ControllerPath -and $new.Arguments.InnerText -ceq '--home-sign-in') 'Only use exact fixed controller entry.'
    $new.Command.InnerText=$old.Command.InnerText
    $new.Arguments.InnerText=$old.Arguments.InnerText
    Assert-True ($new.Document.DocumentElement.OuterXml -ceq $old.Document.DocumentElement.OuterXml) 'All non-action XML, including disabled states, must survive.'

    $restart=@{Snapshot=$before;RunLevel=0;State=3;Requests=0;Accepted=$true}
    $observe={return $restart}.GetNewClosure()
    $request={
        param($exact)
        if($exact -cne $restart.Snapshot){throw 'Restart attempted a different registered task.'}
        $restart.Requests++
        return $restart.Accepted
    }.GetNewClosure()
    Assert-True ((Request-CafeExactLegacySignInRestart $policy $before $observe $request) -ceq 'LegacyRestartRequested' -and
        $restart.Requests -eq 1) 'Only request an exact idle original task, without promising health.'
    $restart.Snapshot=$after
    Assert-True ((Request-CafeExactLegacySignInRestart $policy $after $observe $request) -ceq 'LegacyRouteConflict' -and
        $restart.Requests -eq 1) 'A managed startup route is not a legacy rollback.'
    Assert-True ((Request-CafeExactLegacySignInRestart $policy $before $observe $request) -ceq 'LegacyRouteConflict' -and
        $restart.Requests -eq 1) 'Do not run an edited task.'
    $restart.Snapshot=$before
    foreach($stateNumber in @(1,2,4)){
        $restart.State=$stateNumber
        Assert-True ((Request-CafeExactLegacySignInRestart $policy $before $observe $request) -ceq 'LegacyRouteConflict' -and
            $restart.Requests -eq 1) 'Do not restart a disabled, queued or running task.'
    }
    $restart.State=3
    $restart.Accepted=$false
    Assert-True ((Request-CafeExactLegacySignInRestart $policy $before $observe $request) -ceq 'LegacyRestartUnconfirmed' -and
        $restart.Requests -eq 2) 'Do not retry a launch with an uncertain result.'
    $now=[DateTime]::UtcNow.Ticks
    $requestTime=$now-[TimeSpan]::FromSeconds(2).Ticks
    $started=$requestTime+1
    $pulse=@{version=1;pid=719;started=$started;lastPoll=($now-1);updated=$now;connection='online'}
    $originalProcess=@{ProcessId=719;ProcessStartedUtcTicks=$started;SessionId=3;OwnerSid=$sid;Exe=$policy.PowerShellPath
        CommandLine=('"'+$policy.PowerShellPath+'" '+$legacyArgs)}
    $process=$originalProcess.Clone()
    $readProcess={param($n) if($n -eq 719){return $process}}.GetNewClosure()
    Assert-True (Test-CafeFreshLegacyRestart $policy $old $pulse $requestTime $now 3 $readProcess) 'Exact restarted worker must prove a fresh dashboard poll.'
    foreach($wrong in @(
        @{ProcessStartedUtcTicks=$requestTime},
        @{CommandLine=($policy.PowerShellPath+' '+$legacyArgs+' -fake')},
        @{OwnerSid=$other},
        @{SessionId=4},
        @{Exe='C:\Unexpected\powershell.exe'}
    )){
        foreach($k in $wrong.Keys){$process[$k]=$wrong[$k]}
        Assert-True (-not (Test-CafeFreshLegacyRestart $policy $old $pulse $requestTime $now 3 $readProcess)) 'Unrelated Windows process cannot prove recovery.'
        foreach($k in $wrong.Keys){$process[$k]=$originalProcess[$k]}
    }
    $pulse.lastPoll=$requestTime-1
    Assert-True (-not (Test-CafeFreshLegacyRestart $policy $old $pulse $requestTime $now 3 $readProcess)) 'Pre-restart result cannot prove profile recovery.'
    $pulse.lastPoll=$now-1
    $pulse.connection='unreachable'
    Assert-True (-not (Test-CafeFreshLegacyRestart $policy $old $pulse $requestTime $now 3 $readProcess)) 'A running process with no dashboard connection is not healthy.'
    $state=@{Current=$before;Writes=0}
    $read={$state.Current}
    $update={param($newXml,$security,$expected)
        if($state.Current -cne $expected){throw 'Stale fixture write.'}
        $state.Writes++
        $state.Current=ConvertTo-CafeRouteSnapshot $newXml $security
    }
    Assert-True (Invoke-CafeSignInRouteChange $policy $before $after $read $update) 'Exact legacy-to-managed apply.'
    Assert-True ($state.Writes -eq 1 -and $state.Current -ceq $after) 'One exact verified write.'
    Assert-True (Invoke-CafeSignInRouteChange $policy $after $before $read $update) 'Exact managed-to-legacy rollback.'
    Assert-True ($state.Writes -eq 2 -and $state.Current -ceq $before) 'Exact original task restored.'

    $modified=ConvertTo-CafeRouteSnapshot ($xml.Replace('PT0S','PT2H')) $sddl
    $state.Current=$modified
    Assert-True (-not (Invoke-CafeSignInRouteChange $policy $before $after $read $update)) 'Refuse edited settings before writing.'
    $state.Current=$before
    Assert-True (-not (Invoke-CafeSignInRouteChange $policy $modified $after $read $update)) 'Refuse injected before/after pair with non-action mismatch.'
    $afterXml=(Read-CafeRouteSnapshot $after $policy).Document.DocumentElement.OuterXml
    $managedEdit=ConvertTo-CafeRouteSnapshot ($afterXml.Replace('PT0S','PT2H')) $sddl
    $state.Current=$managedEdit
    Assert-True (-not (Invoke-CafeSignInRouteChange $policy $after $before $read $update)) 'Do not roll back an externally edited task.'
    $state.Current=$null
    Assert-True (-not (Invoke-CafeSignInRouteChange $policy $before $after $read $update)) 'Missing task stays missing.'
    Assert-True (-not (Invoke-CafeSignInRouteChange $policy $before '' $read $update)) 'A replacement may not delete a task.'
    Assert-True ($state.Writes -eq 2) 'Conflicts should not reach the update backend.'

    $state.Current=$before
    $mismatchAfter={param($newXml,$security,$expected) $state.Writes++; $state.Current=$managedEdit}
    Assert-True (-not (Invoke-CafeSignInRouteChange $policy $before $after $read $mismatchAfter)) 'Mismatched post-write state needs review, not a blind restore.'
    Assert-True ($state.Current -ceq $managedEdit -and $state.Writes -eq 3) 'Unknown state is left as observed for the journal.'
    Assert-Rejected {Get-CafePlannedSignInRoute $policy $null} 'No create path for absent task.'
    Assert-Rejected {Get-CafePlannedSignInRoute $policy $after} 'No replacement of an already prepared task.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot $xml ($sddl.Replace('O:'+$sid,'O:'+$other))) $policy} 'Foreign owner denied.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot ($xml.Replace('<UserId>'+ $sid +'</UserId></LogonTrigger>', '<UserId>'+ $other +'</UserId></LogonTrigger>')) $sddl) $policy} 'Foreign trigger denied.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot ($xml.Replace('LeastPrivilege','HighestAvailable')) $sddl) $policy} 'Elevation denied.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot ($xml.Replace('InteractiveToken','Password')) $sddl) $policy} 'Password-based task denied.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot ($xml.Replace('</Actions>','<Exec><Command>foreign.exe</Command></Exec></Actions>')) $sddl) $policy} 'Another action denied.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot ($xml.Replace('</Triggers>','<RegistrationTrigger /></Triggers>')) $sddl) $policy} 'Another trigger denied.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot ($xml.Replace($legacyArgs,($legacyArgs+'AAAA'))) $sddl) $policy} 'Edited legacy arguments denied.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot ($afterXml.Replace('--home-sign-in','--scheduled')) $sddl) $policy} 'Other controller entry denied.'
    Assert-Rejected {Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot ($xml.Replace($script:Path,'\SomeOtherTask')) $sddl) $policy} 'Different registered path metadata denied.'
    Assert-Rejected {ConvertTo-CafeRouteSnapshot ('<!DOCTYPE foo><Task xmlns="'+$script:XmlNs+'" />') $sddl} 'DTD denied.'

    $entry=[pscustomobject]@{Path=$script:Path;Xml=$xml;Security=$sddl;State=1;NativeLevel=0;NativeXml=$null}
    $entry | Add-Member ScriptProperty Definition {
        $native=if($null -eq $this.NativeXml){$this.Xml}else{$this.NativeXml}
        return [pscustomobject]@{XmlText=$native;Principal=[pscustomobject]@{RunLevel=$this.NativeLevel}}
    }
    $entry | Add-Member ScriptMethod GetSecurityDescriptor {
        param($parts)
        if($parts -ne 7){throw 'Retain owner, group and DACL.'}
        return $this.Security
    }
    $folder=[pscustomobject]@{Entry=$entry;Calls=0}
    $folder | Add-Member ScriptMethod GetTask {
        param($name)
        if($name -cne 'CafeLauncherHomeRemote'){throw 'Wrong task key.'}
        return $this.Entry
    }
    $setAction={
        param($action)
        if($action.Count -ne 2 -or $action.Execute -cne $policy.ControllerPath -or $action.Argument -cne '--home-sign-in'){
            throw 'Unexpected native action-only update arguments.'
        }
        $folder.Calls++
        $folder.Entry.Xml=$afterXml
    }
    Assert-True ((Read-CafeNativeSignInTask $folder $policy) -ceq $before) 'Native reader preserves scoped descriptor.'
    Assert-Rejected {Update-CafeNativeSignInTask $folder $policy $afterXml $sddl $modified $setAction} 'Native backend rechecks the expected snapshot.'
    $entry.State=2
    Assert-Rejected {Update-CafeNativeSignInTask $folder $policy $afterXml $sddl $before $setAction} 'Queued sign-in task cannot be updated.'
    $entry.State=4
    Assert-Rejected {Update-CafeNativeSignInTask $folder $policy $afterXml $sddl $before $setAction} 'Running sign-in task cannot be updated.'
    Assert-True ($folder.Calls -eq 0) 'No native writes for conflict or busy state.'
    $entry.State=1
    Update-CafeNativeSignInTask $folder $policy $afterXml $sddl $before $setAction
    Assert-True ($folder.Calls -eq 1 -and (Read-CafeNativeSignInTask $folder $policy) -ceq $after) 'Only update the intended definition and read back exactly.'

    # Windows can omit the default literal in its serialized XML. Only live
    # registered COM evidence for the exact XML/SDDL allows that case.
    $absentXml=$xml.Replace('<RunLevel>LeastPrivilege</RunLevel>','')
    $absentBefore=ConvertTo-CafeRouteSnapshot $absentXml $sddl
    $entry.Xml=$absentXml
    Assert-Rejected {Read-CafeRouteSnapshot $absentBefore $policy} 'Offline/unsigned absence must not infer least privilege.'
    $least=Get-CafeNativeSignInObservation $folder $policy
    Assert-True (($least.RunLevel -eq 0) -and ($least.Snapshot -ceq $absentBefore)) 'Absent XML + exact live COM 0 should qualify.'
    Assert-True ((Read-CafeNativeSignInTask $folder $policy) -ceq $absentBefore) 'Native read must preserve omitted XML byte representation.'
    $absentAfter=Get-CafePlannedSignInRoute $policy $absentBefore $least
    Assert-Rejected {Read-CafeRouteSnapshot $absentAfter $policy $least} 'Old evidence cannot authorize a different prospective snapshot.'
    $entry.NativeLevel=1
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy} 'Absent with elevated native COM must fail.'
    $entry.NativeLevel=$null
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy} 'Unavailable native level must fail before coercion.'
    $entry.NativeLevel='0'
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy} 'Noninteger native level must not be coerced.'
    $entry.NativeLevel=0
    $entry.NativeXml=$xml
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy} 'Native definition XML disagrees without the trusted scheduler parser.'
    $normalizeFixture={
        param($raw)
        if($raw -cne $absentXml){throw 'Different registered XML reached the normalizer.'}
        return $xml
    }
    Assert-True ((Read-CafeNativeSignInTask $folder $policy $normalizeFixture) -ceq $absentBefore) 'Same representation from unregistered parser must not rewrite raw snapshot.'
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy {param($raw) $raw}} 'Trusted parser disagreement must fail closed.'
    $entry.NativeLevel=1
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy $normalizeFixture} 'Matching normalized XML cannot authorize elevated COM.'
    $entry.NativeLevel=0
    $entry.NativeXml=$null
    $entry.Xml=$xml.Replace('LeastPrivilege','HighestAvailable')
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy} 'Explicit elevated XML cannot be overridden by native COM 0.'
    $entry.Xml=$xml.Replace('</RunLevel>','</RunLevel><RunLevel>LeastPrivilege</RunLevel>')
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy} 'Duplicate XML cannot borrow native COM 0.'
    $entry.Xml=$xml
    $entry.NativeLevel=1
    Assert-Rejected {Read-CafeNativeSignInTask $folder $policy} 'Explicit LeastPrivilege still requires exact COM 0 on native paths.'
    $entry.NativeLevel=0
    $entry.Xml=$absentXml
    $afterText=$script:Utf8.GetString([Convert]::FromBase64String($absentAfter))
    $state.After=$afterText.Substring($afterText.IndexOf([char]10)+1)
    $applyAbsent={
        param($action)
        if($action.Execute -cne $policy.ControllerPath -or $action.Argument -cne '--home-sign-in'){throw 'Unexpected absent-XML action.'}
        ++$folder.Calls
        $entry.Xml=$state.After
    }
    Update-CafeNativeSignInTask $folder $policy $state.After $sddl $absentBefore $applyAbsent
    Assert-True ($folder.Calls -eq 2 -and (Read-CafeNativeSignInTask $folder $policy) -ceq $absentAfter) 'Forward action-only native readback with omitted XML.'
    $restoreAbsent={
        param($action)
        if($action.Execute -cne $policy.PowerShellPath -or $action.Argument -cne $legacyArgs){throw 'Unexpected rollback action.'}
        ++$folder.Calls
        $entry.Xml=$absentXml
    }
    Update-CafeNativeSignInTask $folder $policy $absentXml $sddl $absentAfter $restoreAbsent
    Assert-True ($folder.Calls -eq 3 -and (Read-CafeNativeSignInTask $folder $policy) -ceq $absentBefore) 'Rollback preserves original omission and exact action.'
    $lossOfEvidenceAfterWrite={param($a) ++$folder.Calls; $entry.Xml=$state.After; $entry.NativeLevel=1}
    Assert-Rejected {Update-CafeNativeSignInTask $folder $policy $state.After $sddl $absentBefore $lossOfEvidenceAfterWrite} 'A post-write level mismatch may not be reported as success.'
    Assert-True ($folder.Calls -eq 4) 'An uncertain write must not trigger a second mutation.'
    $calls=[pscustomobject]@{Count=0}
    $obs=[pscustomobject]@{Snapshot=$after;RunLevel=0;State=3}
    $observe={$obs}
    $run={param($expected) if($expected -cne $after){throw 'Wrong managed snapshot.'};$calls.Count++;return $true}
    Assert-True ((Request-CafeExactManagedSignInStart $policy $after $observe $run {$true}) -ceq 'ManagedStartRequested') 'Exact Ready managed route should request once.'
    Assert-True ($calls.Count -eq 1) 'One request only.'
    $obs.State=4
    Assert-True ((Request-CafeExactManagedSignInStart $policy $after $observe $run {$true}) -ceq 'ManagedStartRouteConflict') 'Running task refused.'
    $obs.State=3
    Assert-True ((Request-CafeExactManagedSignInStart $policy $after $observe $run {$false}) -ceq 'ManagedStartDeferred') 'Busy session refused.'
    $obs.Snapshot=$before
    Assert-True ((Request-CafeExactManagedSignInStart $policy $before $observe $run {$true}) -ceq 'ManagedStartRouteConflict') 'Legacy task refused.'
    Assert-True ($calls.Count -eq 1) 'No request on rejected state.'

    Assert-True ('Request-CafeExactHomeFirstSignInReceipt' -cnotin @(Get-Module CafeManagedHomeSignInTaskRoute).ExportedFunctions.Keys -and
                 'Invoke-CafeNativeSignInRoute' -cnotin @(Get-Module CafeManagedHomeSignInTaskRoute).ExportedFunctions.Keys) 'First-use receipt modes must not be exported.'
    # Private first-enrollment receipt mode: disposable exact scheduler
    # registration and actual native UTC timestamps, no real Windows task.
    $testBase=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $testRoot=Join-Path $testBase ('CafeHomeFirstSchedulerReceipt-'+[Guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($testRoot)
    $managedRoot=Join-Path $testRoot 'Managed';$null=[IO.Directory]::CreateDirectory($managedRoot)
    $fencePath=Join-Path $managedRoot 'activity.lock'
    $fence=[IO.FileStream]::new($fencePath,'CreateNew','ReadWrite','None')
    $wrongFencePath=Join-Path $managedRoot 'other.lock'
    $wrongFence=[IO.FileStream]::new($wrongFencePath,'CreateNew','ReadWrite','None')
    try{
        $receiptPolicy=$policy.Clone();$receiptPolicy.ControllerPath=Join-Path $managedRoot 'entry\CafeManagedUpdateHost.exe'
        $managedSnapshot=Get-CafePlannedSignInRoute $receiptPolicy $before
        $managedRecord=Read-CafeRouteSnapshot $managedSnapshot $receiptPolicy
        $receiptEntry=[pscustomobject]@{Xml=$managedRecord.Document.OuterXml;Security=$sddl;State=3;Requests=0;LastRunUtc=[long]0;Accepted=$true;BadGuid=$false}
        $receiptEntry | Add-Member ScriptMethod GetSecurityDescriptor {param($parts) if($parts -ne 7){throw 'wrong SD flags'};return $this.Security}
        $receiptEntry | Add-Member ScriptMethod Run {
            param($empty)
            if($null -ne $empty){throw 'Scheduler request must retain the exact existing action.'}
            $this.Requests++;$this.LastRunUtc=[DateTime]::UtcNow.Ticks
            if($this.Accepted){return [pscustomobject]@{InstanceGuid=$(if($this.BadGuid){'invalid'}else{'{f8371e35-ec30-4e85-bec4-95990e115ee0}'})}}
            return
        }
        $observedState=@{Snapshot=$managedSnapshot;RunLevel=0;State=3;GateCalls=0;RejectAt=0;Idle=$true}
        $receiptObserve={
            return [pscustomobject]@{Snapshot=$observedState.Snapshot;RunLevel=$observedState.RunLevel;State=$observedState.State}
        }.GetNewClosure()
        $receiptEntryRead={$receiptEntry}.GetNewClosure()
        $receiptIdle={$observedState.Idle}.GetNewClosure()
        $receiptGuard={
            param($held,$expectedOwner,$legacyDigest,$controllerDigest,$exact,$mode)
            if($held.Name -ine $fencePath -or $expectedOwner -cne $sid -or $legacyDigest -cne $receiptPolicy.LegacyArgumentsSha256 -or $controllerDigest -cne $receiptPolicy.ControllerSha256 -or $exact -cne $observedState.Snapshot -or $mode -cnotin @('Managed','Legacy')){
                throw 'Receipt guard received a different owner/route/fence.'
            }
            $observedState.GateCalls++
            return ($observedState.RejectAt -eq 0 -or $observedState.GateCalls -lt $observedState.RejectAt)
        }.GetNewClosure()
        $floor=[DateTime]::UtcNow.Ticks
        $receipt=Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $fence $receiptGuard $floor $receiptObserve $receiptEntryRead $receiptIdle
        Assert-True ($receipt.Status -ceq 'ManagedStartRequested' -and $receipt.RequestedUtcTicks -is [long] -and
           $receipt.RequestedUtcTicks -ge $floor -and $receipt.RequestedUtcTicks -le $receiptEntry.LastRunUtc -and $receiptEntry.Requests -eq 1) 'Actual managed request tick must be sampled at exact Run boundary, not a readiness claim.'
        $observedState.GateCalls=0;$observedState.RejectAt=3
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $fence $receiptGuard ([DateTime]::UtcNow.Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'ManagedStartNotAuthorized' -and
           $receiptEntry.Requests -eq 1) 'Final changed committed gate must refuse before scheduler.'
        $observedState.RejectAt=0;$observedState.Idle=$false
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $fence $receiptGuard ([DateTime]::UtcNow.Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'ManagedStartNotAuthorized' -and
           $receiptEntry.Requests -eq 1) 'Busy desktop cannot request managed task.'
        $observedState.Idle=$true
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $wrongFence $receiptGuard ([DateTime]::UtcNow.Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'ManagedStartNotAuthorized' -and
           $receiptEntry.Requests -eq 1) 'Wrong shared activity fence refused.'
        $observedState.State=4
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $fence $receiptGuard ([DateTime]::UtcNow.Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'ManagedStartRouteConflict' -and
           $receiptEntry.Requests -eq 1) 'Non-ready native task cannot receive first-use request.'
        $observedState.State=3;$receiptEntry.State=4
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $fence $receiptGuard ([DateTime]::UtcNow.Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'ManagedStartUnconfirmed' -and
           $receiptEntry.Requests -eq 1) 'Final registration must be Ready at Run boundary.'
        $receiptEntry.State=3
        $receiptEntry.Xml=$xml
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $fence $receiptGuard ([DateTime]::UtcNow.Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'ManagedStartUnconfirmed' -and
           $receiptEntry.Requests -eq 1) 'Final changed exact registration refused.'
        $receiptEntry.Xml=$managedRecord.Document.OuterXml
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $fence $receiptGuard ([DateTime]::UtcNow.Ticks+[TimeSpan]::FromSeconds(30).Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'ManagedStartNotAuthorized' -and
           $receiptEntry.Requests -eq 1) 'Future scheduler floor cannot submit.'
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Managed $managedSnapshot $fence $receiptGuard ([DateTime]::UtcNow.Ticks-[TimeSpan]::FromSeconds(30).Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'ManagedStartUnconfirmed' -and
           $receiptEntry.Requests -eq 1) 'Expired scheduler window cannot submit.'
        $observedState.Snapshot=$before;$receiptEntry.Xml=$xml
        $floor=[DateTime]::UtcNow.Ticks
        $receipt=Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Legacy $before $fence $receiptGuard $floor $receiptObserve $receiptEntryRead $receiptIdle
        Assert-True ($receipt.Status -ceq 'LegacyRestartRequested' -and $receipt.RequestedUtcTicks -is [long] -and
           $receipt.RequestedUtcTicks -ge $floor -and $receipt.RequestedUtcTicks -le $receiptEntry.LastRunUtc -and $receiptEntry.Requests -eq 2) 'Legacy route submission returns actual request tick only.'
        $receiptEntry.BadGuid=$true
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Legacy $before $fence $receiptGuard ([DateTime]::UtcNow.Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'LegacyRestartUnconfirmed' -and
           $receiptEntry.Requests -eq 3) 'Malformed non-null native instance does not mint a request receipt or retry.'
        $receiptEntry.BadGuid=$false
        $receiptEntry.Accepted=$false
        Assert-True ((Request-CafeExactHomeFirstSignInReceipt $receiptPolicy Legacy $before $fence $receiptGuard ([DateTime]::UtcNow.Ticks) $receiptObserve $receiptEntryRead $receiptIdle) -ceq 'LegacyRestartUnconfirmed' -and
           $receiptEntry.Requests -eq 4) 'Lost scheduler acknowledgement does not mint receipt or retry.'
    }finally{
        $fence.Dispose();$wrongFence.Dispose()
        if([IO.Path]::GetDirectoryName($testRoot) -ieq $testBase -and [IO.Path]::GetFileName($testRoot) -cmatch '\ACafeHomeFirstSchedulerReceipt-[a-f0-9]{32}\z' -and
           ([IO.File]::GetAttributes($testRoot)-band [IO.FileAttributes]::ReparsePoint) -eq 0 -and ([IO.File]::GetAttributes($managedRoot)-band [IO.FileAttributes]::ReparsePoint) -eq 0){
            [IO.File]::Delete($fencePath);[IO.File]::Delete($wrongFencePath);[IO.Directory]::Delete($managedRoot,$false);[IO.Directory]::Delete($testRoot,$false)
        }
    }


    $now=[DateTime]::UtcNow.Ticks
    $quit=[pscustomobject]@{version=1;packageBuild='abcdef123456';ready=$true;paused=$false;advancedBusy=$false;pid=42;started=($now-10000000);updated=$now}
    Assert-True (Test-CafeExactLocalQuitObservation $quit 'abcdef123456' $now $false) 'Fresh exact idle quit observation.'
    Assert-True (-not(Test-CafeExactLocalQuitObservation $quit '000000000000' $now $false)) 'Unverified build refused.'
    Assert-True (-not(Test-CafeExactLocalQuitObservation $quit 'abcdef123456' $now $true)) 'CS2 running refused.'
    $quit.advancedBusy=$true
    Assert-True (-not(Test-CafeExactLocalQuitObservation $quit 'abcdef123456' $now $false)) 'Active work refused.'
    $quit.advancedBusy=$false;$quit.ready='true'
    Assert-True (-not(Test-CafeExactLocalQuitObservation $quit 'abcdef123456' $now $false)) 'Untrusted typed status refused.'
    $quit.ready=$true;$quit.updated=$now-[TimeSpan]::FromSeconds(11).Ticks
    Assert-True (-not(Test-CafeExactLocalQuitObservation $quit 'abcdef123456' $now $false)) 'Stale status refused.'

    # Native identity/route verification may outlive the first observation.
    # The second snapshot must stay recent and belong to that exact worker.
    $first=[pscustomobject]@{version=1;packageBuild='abcdef123456';ready=$true;paused=$false;advancedBusy=$false;pid=42;started=($now-[TimeSpan]::FromSeconds(30).Ticks);updated=($now-[TimeSpan]::FromSeconds(11).Ticks)}
    $fresh=[pscustomobject]@{version=1;packageBuild='abcdef123456';ready=$true;paused=$false;advancedBusy=$false;pid=42;started=$first.started;updated=$now}
    Assert-True ((Get-CafeExactLocalControlObservationReason $first 'abcdef123456' ($now-[TimeSpan]::FromSeconds(11).Ticks) $false) -ceq 'Ready') 'The initial observation was fresh before identity checks.'
    Assert-True ((Get-CafeExactLocalControlObservationReason $first 'abcdef123456' $now $false) -ceq 'StatusStale') 'An aged original observation is still stale.'
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'Ready') 'A fresh same-worker status after native checks resolves a transient stale snapshot.'
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $true) -ceq 'CS2Running') 'The final observation must still be game-idle.'
    $fresh.pid=43
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'WorkerIdentityChanged') 'A new worker PID cannot replace the verified worker.'
    $fresh.pid=42;$fresh.started=$first.started+1
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'WorkerIdentityChanged') 'A recycled worker PID cannot replace the verified process.'
    $fresh.started=$first.started;$fresh.packageBuild='000000000000'
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'AgentBuildMismatch') 'Foreign runtime rejected even after successful earlier identity checks.'
    $fresh.packageBuild='abcdef123456';$fresh.updated=$now-[TimeSpan]::FromSeconds(12).Ticks
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'StatusStale') 'Final stale status must never authorize a signal.'
    $first.updated=$now;$fresh.updated=$now-1
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'StatusRewound') 'A still-fresh but backwards status cannot authorize a signal.'
    $fresh.updated=$now+1
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'StatusFromFuture') 'Future heartbeat rejected.'
    $fresh.updated=$now;$fresh.advancedBusy=$true
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'AgentBusy') 'Active work beginning before signal remains blocked.'
    $fresh.advancedBusy=$false;$fresh.paused=$true
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'AgentPaused') 'Paused agent cannot be quit by maintenance.'
    $fresh.paused=$false;$fresh.ready=$false
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'AgentNotReady') 'Unready agent cannot be quit by maintenance.'
    $fresh.ready='true'
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'StatusBooleanInvalid') 'Malformed typed status rejected with stable diagnostic.'
    $fresh.ready=$true;$fresh.updated=[string]$now
    Assert-True ((Get-CafeExactLocalControlRefreshReason $first $fresh 'abcdef123456' $now $false) -ceq 'StatusTimeInvalid') 'Malformed timestamp cannot pass final validation.'

    $quit.updated=$now;$quit.ready=$false;$quit.paused=$true
    Assert-True (Test-CafeExactLocalQuitObservation $quit 'abcdef123456' $now $false Resume) 'Paused agent may request local resume without claiming readiness.'
    Assert-True (-not(Test-CafeExactLocalQuitObservation $quit 'abcdef123456' $now $false Quit)) 'Paused state still refuses maintenance Quit.'
    $quit.paused=$false
    Assert-True (Test-CafeExactLocalQuitObservation $quit 'abcdef123456' $now $false Pause) 'Offline idle agent may request pause.'

    # Native disposable event and pre-signal observations: waiting is not
    # dispatch. No worker, task, real named event or real profile is touched.
    $now=[DateTime]::UtcNow.Ticks;$released=$now-[TimeSpan]::FromSeconds(1).Ticks
    $old=[pscustomobject]@{version=1;packageBuild='abcdef123456';ready=$false;paused=$false;advancedBusy=$false;connection='online';pid=42;started=($now-[TimeSpan]::FromSeconds(30).Ticks);updated=$now;lastPoll=($released-10)}
    $ready=[pscustomobject]@{version=1;packageBuild='abcdef123456';ready=$true;paused=$false;advancedBusy=$false;connection='online';pid=42;started=$old.started;updated=$now;lastPoll=($released+10)}
    Assert-True ((Get-CafeQuitPostReleaseObservationReason $old $old 'abcdef123456' $now $released $false) -ceq 'WaitingForFreshReadyPoll') 'Unready pre-release status may wait, not signal.'
    Assert-True ((Get-CafeQuitPostReleaseObservationReason $old $ready 'abcdef123456' $now $released $false) -ceq 'Ready') 'Fresh same-worker post-release ready poll required.'
    $newest=$ready.PSObject.Copy();$newest.lastPoll=$released
    Assert-True ((Get-CafeQuitPostReleaseObservationReason $old $newest 'abcdef123456' $now $released $false) -ceq 'WaitingForFreshReadyPoll') 'Same timestamp as release is not new proof.'
    foreach($case in @(@{Field='pid';Value=43;Reason='WorkerIdentityChanged'},@{Field='started';Value=($old.started+1);Reason='WorkerIdentityChanged'},@{Field='paused';Value=$true;Reason='AgentPaused'},@{Field='advancedBusy';Value=$true;Reason='AgentBusy'},@{Field='packageBuild';Value=('0'*12);Reason='AgentBuildMismatch'},@{Field='connection';Value='unreachable';Reason='AgentNotOnline'},@{Field='lastPoll';Value=($now+1);Reason='PollTimeInvalid'},@{Field='lastPoll';Value=($old.lastPoll-1);Reason='PollRewound'},@{Field='updated';Value=($now+1);Reason='StatusFromFuture'})){
        $bad=$ready.PSObject.Copy();$bad.($case.Field)=$case.Value
        Assert-True ((Get-CafeQuitPostReleaseObservationReason $old $bad 'abcdef123456' $now $released $false) -ceq $case.Reason) ('Pre-signal observation accepted '+$case.Field)
    }
    Assert-True ((Get-CafeQuitPostReleaseObservationReason $old $ready 'abcdef123456' $now $released $true) -ceq 'CS2Running') 'CS2 remains terminal.'
    $event=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset)
    try{
        $q=[Collections.Generic.Queue[object]]::new();$q.Enqueue($old);$q.Enqueue($ready);$q.Enqueue($ready)
        $result=Wait-CafeQuitPostReleaseReady $old 'abcdef123456' $released ({$q.Dequeue()}.GetNewClosure()) {$true} {}
        Assert-True ($result.Reason -ceq 'Ready' -and $result.WaitClock -is [Diagnostics.Stopwatch] -and $q.Count -eq 0 -and -not $event.WaitOne(0)) 'Bounded observation itself must not send.'
        $deadlineClock=$result.WaitClock
        Assert-True ((Send-CafeExactLocalControlSignalOnce $event $deadlineClock) -ceq 'Sent') 'Single disposable native signal.'
        Assert-True ($event.WaitOne(0) -and -not $event.WaitOne(0)) 'One signal; no replay on absent acknowledgement.'
        $reads=@{Count=0}
        $result=Wait-CafeQuitPostReleaseReady $old 'abcdef123456' $released ({$reads.Count++;$old}.GetNewClosure()) {$true} {}
        Assert-True ($result.Reason -ceq 'FreshReadyPollTimeout' -and $reads.Count -eq 33 -and -not $event.WaitOne(0)) 'No fresh poll is bounded and zero signals.'
        $q=[Collections.Generic.Queue[object]]::new();$q.Enqueue($ready);$bad=$ready.PSObject.Copy();$bad.ready=$false;$bad.advancedBusy=$true;$q.Enqueue($bad)
        $result=Wait-CafeQuitPostReleaseReady $old 'abcdef123456' $released ({$q.Dequeue()}.GetNewClosure()) {$true} {}
        Assert-True ($result.Reason -ceq 'AgentBusy' -and -not $event.WaitOne(0)) 'Changed state after final route gate cannot signal.'
        # A -> later unready B -> earlier Ready C (but still after A):
        # neither a loop iteration nor the final re-read may forget B.
        $initial=$old.PSObject.Copy();$initial.updated=$now-3000
        $unready=$ready.PSObject.Copy();$unready.ready=$false;$unready.updated=$now-1000;$unready.lastPoll=$released+30
        $rewind=$ready.PSObject.Copy();$rewind.updated=$now-2000;$rewind.lastPoll=$released+20
        $q=[Collections.Generic.Queue[object]]::new();$q.Enqueue($unready);$q.Enqueue($rewind)
        $result=Wait-CafeQuitPostReleaseReady $initial 'abcdef123456' $released ({$q.Dequeue()}.GetNewClosure()) {$true} {}
        Assert-True ($result.Reason -ceq 'StatusRewound' -and -not $event.WaitOne(0)) 'A later unready observation may not be rewound to earlier Ready.'
        $firstReady=$ready.PSObject.Copy();$firstReady.updated=$now-2500;$firstReady.lastPoll=$released+15
        $q=[Collections.Generic.Queue[object]]::new();$q.Enqueue($firstReady);$q.Enqueue($unready);$q.Enqueue($rewind)
        $result=Wait-CafeQuitPostReleaseReady $initial 'abcdef123456' $released ({$q.Dequeue()}.GetNewClosure()) {$true} {}
        Assert-True ($result.Reason -ceq 'StatusRewound' -and -not $event.WaitOne(0)) 'Final unready re-read must advance the next loop witness.'
        $rewind.updated=$now;$q=[Collections.Generic.Queue[object]]::new();$q.Enqueue($unready);$q.Enqueue($rewind)
        $result=Wait-CafeQuitPostReleaseReady $initial 'abcdef123456' $released ({$q.Dequeue()}.GetNewClosure()) {$true} {}
        Assert-True ($result.Reason -ceq 'PollRewound' -and -not $event.WaitOne(0)) 'Later timestamp may not rewind the latest observed poll.'
        $calls=@{Count=0};$result=Wait-CafeQuitPostReleaseReady $old 'abcdef123456' $released ({$ready}.GetNewClosure()) ({$calls.Count++;$calls.Count -eq 1}.GetNewClosure()) {}
        Assert-True ($result.Reason -ceq 'PreSignalGuardChanged' -and -not $event.WaitOne(0)) 'Route/desktop/owner guard change cannot signal.'
        # Native callbacks are not forcibly interrupted. If a gate blocks
        # beyond the budget, no further read or event send may be admitted.
        $reads=@{Count=0}
        $result=Wait-CafeQuitPostReleaseReady $old 'abcdef123456' $released ({$reads.Count++;$ready}.GetNewClosure()) {Start-Sleep -Milliseconds 8100;$true} {}
        Assert-True ($result.Reason -ceq 'FreshReadyPollTimeout' -and $reads.Count -eq 0 -and -not $event.WaitOne(0)) 'Overrunning gate cannot read or signal after deadline.'
        Assert-True ((Send-CafeExactLocalControlSignalOnce $event $deadlineClock) -ceq 'DeadlineExpired' -and -not $event.WaitOne(0)) 'Expired readiness clock cannot send at native call site.'
    }finally{$event.Dispose()}
    # Source contract: one send site in native action, outside any loop; no
    # event acquisition or send inside pre-signal wait. Actual production
    # native identity and route checks remain separately exercised above.
    $native=(Get-Command Request-CafeExactLocalHomeAgentQuit -CommandType Function).ScriptBlock.Ast
    $sites=@($native.FindAll({param($a) $a -is [Management.Automation.Language.CommandAst] -and $a.GetCommandName() -ceq 'Send-CafeExactLocalControlSignalOnce'},$true))
    Assert-True ($sites.Count -eq 1) 'Native action must have exactly one signal call.'
    for($node=$sites[0].Parent;$node;$node=$node.Parent){Assert-True ($node -isnot [Management.Automation.Language.LoopStatementAst]) 'Native signal cannot be in a retry loop.'}
    $waiting=(Get-Command Wait-CafeQuitPostReleaseReady -CommandType Function).ScriptBlock.ToString()
    Assert-True ($waiting -notmatch 'EventWaitHandle|Send-CafeExactLocalControlSignalOnce|\.Set\(') 'Wait helper cannot access a signal.'

    $beforeState=[pscustomobject]@{pid=42;started=$quit.started}
    $quit.paused=$true;$quit.updated=$now
    Assert-True (Test-CafeLocalPauseResumeAcknowledgement $beforeState $quit 'abcdef123456' ($now-10) $now $false Pause) 'Fresh exact same-process pause acknowledgement.'
    Assert-True (-not(Test-CafeLocalPauseResumeAcknowledgement $beforeState $quit 'abcdef123456' $now $now $false Pause)) 'Pre-request snapshot cannot acknowledge.'
    Assert-True (-not(Test-CafeLocalPauseResumeAcknowledgement $beforeState $quit 'abcdef123456' ($now-10) $now $false Resume)) 'Wrong requested target cannot acknowledge.'
    $quit.pid=43
    Assert-True (-not(Test-CafeLocalPauseResumeAcknowledgement $beforeState $quit 'abcdef123456' ($now-10) $now $false Pause)) 'Different worker cannot acknowledge.'
    Write-Output 'Home sign-in route fixture OK (preserve, apply/rollback, conflict and trust rejection). No task accessed.'
}

# Validate closure resolution and consent/test gates without Task Scheduler.
$prior=$env:CAFE_LAUNCHER_TEST_MODE
try{
    $env:CAFE_LAUNCHER_TEST_MODE='1'
    $observationRefusal='PriorDiagnostic'
    if((Request-CafeExactLocalHomeAgentQuit -ExpectedControllerSha256 ('0'*64) -ExpectedAgentBuild ('0'*12) -ObservationRefusal ([ref]$observationRefusal)) -cne 'NotInteractive' -or $null -ne $observationRefusal){throw 'Test launch must not deliver a local signal or preserve an old refusal.'}
    $adapter=New-CafeManagedHomeSignInTaskRoute -PairedUserSid 'S-1-5-21-1-2-3-1001' -ApprovedLegacyArgumentsSha256 ('1'*64) -AuthenticatedControllerSha256 ('2'*64) -ExplicitConsent
    $blocked=$false
    try{$null=& $adapter.ReadRoute SignIn}catch{$blocked=$_.Exception.Message -like '*Test launch cannot access*'}
    if(-not $blocked){throw 'Fixture should be blocked before native route access.'}
    $blocked=$false
    try{$null=New-CafeManagedHomeSignInTaskRoute -PairedUserSid 'S-1-5-21-1-2-3-1001' -ApprovedLegacyArgumentsSha256 ('1'*64) -AuthenticatedControllerSha256 ('2'*64) -ExplicitConsent:$false}catch{$blocked=$_.Exception.Message -like '*consent*'}
    if(-not $blocked){throw 'Missing consent should refuse the adapter.'}
}finally{$env:CAFE_LAUNCHER_TEST_MODE=$prior}
