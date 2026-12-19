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
    Assert-True ($new.Mode -ceq 'Managed' -and $old.Mode -ceq 'Legacy' -and $new.Security -ceq $old.Security) 'Must preserve task owner/group/DACL.'
    Assert-True ($new.Command.InnerText -ceq $policy.ControllerPath -and $new.Arguments.InnerText -ceq '--home-sign-in') 'Only use exact fixed controller entry.'
    $new.Command.InnerText=$old.Command.InnerText
    $new.Arguments.InnerText=$old.Arguments.InnerText
    Assert-True ($new.Document.DocumentElement.OuterXml -ceq $old.Document.DocumentElement.OuterXml) 'All non-action XML, including disabled states, must survive.'

    $enabledXml=$xml.Replace('<Enabled>false</Enabled>','<Enabled>true</Enabled>')
    $eligibleBefore=ConvertTo-CafeRouteSnapshot $enabledXml $sddl
    $eligibleAfter=Get-CafePlannedSignInRoute $policy $eligibleBefore
    $continue=Get-CafeProvisionalLegacySignInCommand $policy $eligibleBefore $eligibleAfter $eligibleAfter 4
    Assert-True ($continue.FileName -ceq $policy.PowerShellPath -and $continue.Arguments -ceq $legacyArgs) 'Exact staged sign-in route must resolve only the signed legacy command.'
    Assert-True ($null -eq (Get-CafeProvisionalLegacySignInCommand $policy $before $after $after 4)) 'Do not continue a previously disabled task.'
    Assert-True ($null -eq (Get-CafeProvisionalLegacySignInCommand $policy $eligibleBefore $eligibleAfter $eligibleAfter 3)) 'Do not dispatch from a ready but non-running task.'
    Assert-True ($null -eq (Get-CafeProvisionalLegacySignInCommand $policy $eligibleBefore $eligibleAfter $eligibleBefore 4)) 'Do not dispatch when the live action already is legacy.'
    Assert-True ($null -eq (Get-CafeProvisionalLegacySignInCommand $policy $before $eligibleAfter $eligibleAfter 4)) 'The journal pair must have exact unchanged task settings.'
    Assert-True ($null -eq (Get-CafeProvisionalLegacySignInCommand $policy '' $eligibleAfter $eligibleAfter 4)) 'Do not synthesize a legacy action for an absent startup task.'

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

    $entry=[pscustomobject]@{Path=$script:Path;Xml=$xml;Security=$sddl;State=1}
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
    Write-Output 'Home sign-in route fixture OK (preserve, apply/rollback, conflict and trust rejection). No task accessed.'
}

# Validate closure resolution and consent/test gates without Task Scheduler.
$prior=$env:CAFE_LAUNCHER_TEST_MODE
try{
    $env:CAFE_LAUNCHER_TEST_MODE='1'
    $adapter=New-CafeManagedHomeSignInTaskRoute -PairedUserSid 'S-1-5-21-1-2-3-1001' -ApprovedLegacyArgumentsSha256 ('1'*64) -AuthenticatedControllerSha256 ('2'*64) -ExplicitConsent
    $blocked=$false
    try{$null=& $adapter.ReadRoute SignIn}catch{$blocked=$_.Exception.Message -like '*Test launch cannot access*'}
    if(-not $blocked){throw 'Fixture should be blocked before native route access.'}
    $blocked=$false
    try{$null=New-CafeManagedHomeSignInTaskRoute -PairedUserSid 'S-1-5-21-1-2-3-1001' -ApprovedLegacyArgumentsSha256 ('1'*64) -AuthenticatedControllerSha256 ('2'*64) -ExplicitConsent:$false}catch{$blocked=$_.Exception.Message -like '*consent*'}
    if(-not $blocked){throw 'Missing consent should refuse the adapter.'}
}finally{$env:CAFE_LAUNCHER_TEST_MODE=$prior}
