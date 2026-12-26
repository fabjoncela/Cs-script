#Requires -Version 5.1
# Independently authenticated Home installer only. No task access on import.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:TaskName='CafeLauncherHomeRemote'
$script:Path='\CafeLauncherHomeRemote'
$script:XmlNs='http://schemas.microsoft.com/windows/2004/02/mit/task'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru

function Get-CafeRouteDigest([byte[]]$Bytes) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}

function Test-CafeRouteSid([string]$Value,[string]$Expected) {
    if($Value -ceq $Expected){return $true}
    if(-not $Value){return $false}
    try{return ([Security.Principal.NTAccount]::new($Value).Translate([Security.Principal.SecurityIdentifier]).Value -ceq $Expected)}
    catch{return $false}
}

function ConvertFrom-CafeRouteXml([string]$Text) {
    $settings=[Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver=$null
    $settings.MaxCharactersInDocument=120000
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($Text),$settings)
    try{
        $doc=[Xml.XmlDocument]::new()
        $doc.XmlResolver=$null
        $doc.Load($reader)
        if($doc.DocumentElement.LocalName -cne 'Task' -or $doc.DocumentElement.NamespaceURI -cne $script:XmlNs){throw 'Unknown task XML.'}
        return ,$doc
    }finally{$reader.Dispose()}
}

function ConvertTo-CafeRouteSnapshot([string]$Xml,[string]$Security) {
    if(-not $Security -or $Security -match '[\r\n]' -or $Security.Length -gt 8192){throw 'Unknown task security.'}
    $doc=ConvertFrom-CafeRouteXml $Xml
    $snapshot=[Convert]::ToBase64String($script:Utf8.GetBytes($Security+"`n"+$doc.DocumentElement.OuterXml))
    if($snapshot.Length -gt 175000){throw 'Oversized sign-in route.'}
    return $snapshot
}

function Get-CafeApprovedLegacyArgumentsDigest([string]$Snapshot){
    # Only call this on the Before snapshot from a verified signed intent.
    # Derive the hash without executing or returning the command arguments.
    if($Snapshot.Length -lt 4 -or $Snapshot.Length -gt 175000){throw 'Invalid sign-in route snapshot.'}
    $decoded=$script:Utf8.GetString([Convert]::FromBase64String($Snapshot))
    $sep=$decoded.IndexOf([char]10)
    if($sep -lt 1){throw 'Missing task security.'}
    $doc=ConvertFrom-CafeRouteXml ($decoded.Substring($sep+1))
    if((ConvertTo-CafeRouteSnapshot $doc.DocumentElement.OuterXml $decoded.Substring(0,$sep)) -cne $Snapshot){throw 'Noncanonical route snapshot.'}
    $ns=[Xml.XmlNamespaceManager]::new($doc.NameTable)
    $ns.AddNamespace('t',$script:XmlNs)
    $actions=$doc.DocumentElement.SelectNodes('t:Actions/*',$ns)
    if($actions.Count -ne 1 -or $actions[0].LocalName -cne 'Exec' -or $actions[0].NamespaceURI -cne $script:XmlNs){throw 'Unexpected sign-in action.'}
    $arguments=$actions[0].SelectNodes('t:Arguments',$ns)
    if($arguments.Count -ne 1 -or $arguments[0].InnerText -cnotmatch '\A-NoProfile (?:-STA )?-WindowStyle Hidden -EncodedCommand [A-Za-z0-9+/]+={0,2}\z'){throw 'Not an approved legacy sign-in action.'}
    return (Get-CafeRouteDigest ($script:Utf8.GetBytes($arguments[0].InnerText)))
}

function Read-CafeRouteSnapshot([string]$Snapshot,$Policy,$NativeObservation) {
    if($Snapshot.Length -lt 4 -or $Snapshot.Length -gt 175000){throw 'Invalid sign-in route snapshot.'}
    $decoded=$script:Utf8.GetString([Convert]::FromBase64String($Snapshot))
    $sep=$decoded.IndexOf("`n",[StringComparison]::Ordinal)
    if($sep -lt 1){throw 'Missing task security.'}
    $security=$decoded.Substring(0,$sep)
    $doc=ConvertFrom-CafeRouteXml ($decoded.Substring($sep+1))
    if((ConvertTo-CafeRouteSnapshot $doc.DocumentElement.OuterXml $security) -cne $Snapshot){throw 'Noncanonical route snapshot.'}
    $descriptor=[Security.AccessControl.RawSecurityDescriptor]::new($security)
    if($null -eq $descriptor.Owner -or $descriptor.Owner.Value -cne $Policy.OwnerSid -or
       $null -eq $descriptor.DiscretionaryAcl -or $null -ne $descriptor.SystemAcl){
        throw 'The sign-in task is not owned by the paired Windows account.'
    }
    $ns=[Xml.XmlNamespaceManager]::new($doc.NameTable)
    $ns.AddNamespace('t',$script:XmlNs)
    $root=$doc.DocumentElement
    $principals=$root.SelectNodes('t:Principals/*',$ns)
    $triggers=$root.SelectNodes('t:Triggers/*',$ns)
    $actions=$root.SelectNodes('t:Actions/*',$ns)
    $uri=$root.SelectNodes('t:RegistrationInfo/t:URI',$ns)
    if($root.SelectNodes('t:Principals',$ns).Count -ne 1 -or $root.SelectNodes('t:Triggers',$ns).Count -ne 1 -or
       $root.SelectNodes('t:Actions',$ns).Count -ne 1 -or
       $principals.Count -ne 1 -or $triggers.Count -ne 1 -or $actions.Count -ne 1 -or $uri.Count -gt 1 -or
       ($uri.Count -eq 1 -and $uri[0].InnerText -cne $script:Path) -or
       $principals[0].LocalName -cne 'Principal' -or $triggers[0].LocalName -cne 'LogonTrigger' -or $actions[0].LocalName -cne 'Exec' -or
       $principals[0].NamespaceURI -cne $script:XmlNs -or $triggers[0].NamespaceURI -cne $script:XmlNs -or $actions[0].NamespaceURI -cne $script:XmlNs){
        throw 'Unknown Home sign-in task shape.'
    }
    $p=$principals[0]; $t=$triggers[0]; $action=$actions[0]
    $pu=$p.SelectNodes('t:UserId',$ns); $tu=$t.SelectNodes('t:UserId',$ns)
    $logon=$p.SelectNodes('t:LogonType',$ns); $level=$p.SelectNodes('t:RunLevel',$ns)
    $command=$action.SelectNodes('t:Command',$ns); $args=$action.SelectNodes('t:Arguments',$ns); $cwd=$action.SelectNodes('t:WorkingDirectory',$ns)
    $context=$action.ParentNode.GetAttribute('Context')
    # Only the live native reader may bind an omitted RunLevel to this
    # exact task snapshot. Journal/offline reads still require explicit XML.
    $nativeLeast=($null -ne $NativeObservation -and $NativeObservation.Snapshot -ceq $Snapshot -and
        $NativeObservation.RunLevel -is [int] -and $NativeObservation.RunLevel -eq 0)
    if($null -ne $NativeObservation -and -not $nativeLeast){throw 'Native privilege evidence does not match this exact task.'}
    if($level.Count -gt 1 -or ($level.Count -eq 0 -and -not $nativeLeast) -or
       ($level.Count -eq 1 -and ($level[0].InnerText -cne 'LeastPrivilege' -or
         $level[0].Attributes.Count -or $level[0].SelectNodes('*').Count))){
        throw 'The sign-in task does not have verified least privilege.'
    }
    if($pu.Count -ne 1 -or $tu.Count -ne 1 -or $logon.Count -ne 1 -or
       $command.Count -ne 1 -or $args.Count -ne 1 -or $cwd.Count -gt 1 -or
       $action.SelectNodes('*').Count -ne (2+$cwd.Count) -or ($cwd.Count -and $cwd[0].InnerText) -or
       ($action.Attributes.Count -and ($action.Attributes.Count -ne 1 -or -not $action.HasAttribute('id'))) -or
       $logon[0].InnerText -cne 'InteractiveToken' -or
       $p.SelectNodes('t:GroupId',$ns).Count -or
       ($context -and $context -cne $p.GetAttribute('id')) -or
       $t.SelectNodes('t:Repetition | t:StartBoundary | t:EndBoundary | t:Delay',$ns).Count -or
       -not (Test-CafeRouteSid $pu[0].InnerText $Policy.OwnerSid) -or -not (Test-CafeRouteSid $tu[0].InnerText $Policy.OwnerSid)){
        throw 'Unrecognized or differently owned Home sign-in route.'
    }
    foreach($element in @($command[0],$args[0],$pu[0],$tu[0],$logon[0])){
        if($element.Attributes.Count -or $element.SelectNodes('*').Count){throw 'Unexpected task value.'}
    }
    $mode=if($command[0].InnerText -ieq $Policy.PowerShellPath -and
        $args[0].InnerText -cmatch '\A-NoProfile (?:-STA )?-WindowStyle Hidden -EncodedCommand [A-Za-z0-9+/]+={0,2}\z' -and
        (Get-CafeRouteDigest ($script:Utf8.GetBytes($args[0].InnerText))) -ceq $Policy.LegacyArgumentsSha256){'Legacy'}
    elseif($command[0].InnerText -ceq $Policy.ControllerPath -and $args[0].InnerText -ceq '--home-sign-in'){'Managed'}
    else{throw 'The action is not the exact approved legacy or managed entry.'}
    return @{Document=$doc;Security=$security;Command=$command[0];Arguments=$args[0];Mode=$mode}
}

function Get-CafePlannedSignInRoute($Policy,[AllowNull()][string]$Before,$NativeObservation) {
    if(-not $Before){throw 'An absent sign-in task cannot be planned.'}
    $record=Read-CafeRouteSnapshot $Before $Policy $NativeObservation
    if($record.Mode -cne 'Legacy'){throw 'The existing task is not the approved legacy route.'}
    $record.Command.InnerText=$Policy.ControllerPath
    $record.Arguments.InnerText='--home-sign-in'
    return ConvertTo-CafeRouteSnapshot $record.Document.DocumentElement.OuterXml $record.Security
}

function Invoke-CafeSignInRouteChange($Policy,[string]$Expected,[string]$Replacement,[scriptblock]$Read,[scriptblock]$Update) {
    # Neither direction can create or delete a task, change ACL/trigger/settings,
    # or journal an arbitrary action. Recompute managed from the exact legacy.
    try{
        $old=Read-CafeRouteSnapshot $Expected $Policy
        $new=Read-CafeRouteSnapshot $Replacement $Policy
        if($old.Mode -ceq $new.Mode){return $false}
        $legacy=if($old.Mode -ceq 'Legacy'){$Expected}else{$Replacement}
        $managed=if($old.Mode -ceq 'Managed'){$Expected}else{$Replacement}
        if((Get-CafePlannedSignInRoute $Policy $legacy) -cne $managed){return $false}
        if((& $Read) -cne $Expected){return $false}
        $null=& $Update $new.Document.DocumentElement.OuterXml $new.Security $Expected
        return ((& $Read) -ceq $Replacement)
    }catch{return $false}
}

function Get-CafeNativeSignInTask($Folder) {
    try{
        $entry=$Folder.GetTask($script:TaskName)
        if(-not $entry -or $entry.Path -cne $script:Path){throw 'Unrecognized sign-in task path.'}
        return $entry
    }catch{
        $code=$_.Exception.HResult
        if($code -ne -2147024894 -and $_.Exception.InnerException){$code=$_.Exception.InnerException.HResult}
        if($code -ne -2147024894){throw}
        return $null
    }
}

function Test-CafeNativeDefinitionMatches($Definition,[string]$RegisteredXml,[string]$Security,[string]$Snapshot,[scriptblock]$NormalizeDefinition) {
    $native=ConvertTo-CafeRouteSnapshot ([string]$Definition.XmlText) $Security
    if($native -ceq $Snapshot){return $true}
    # COM Definition can materialize documented defaults not in the registered
    # XML. Let only the same native scheduler's unregistered parser produce
    # its representation; never ignore arbitrary XML fields or SDDL.
    if(-not $NormalizeDefinition){return $false}
    $normalizedXml=& $NormalizeDefinition $RegisteredXml
    if($normalizedXml -isnot [string]){return $false}
    return ((ConvertTo-CafeRouteSnapshot $normalizedXml $Security) -ceq $native)
}

function Get-CafeNativeSignInObservation($Folder,$Policy,[scriptblock]$NormalizeDefinition) {
    $entry=Get-CafeNativeSignInTask $Folder
    if($null -eq $entry){return $null}
    $state=[int]$entry.State
    $security=[string]$entry.GetSecurityDescriptor(7)
    $registeredXml=[string]$entry.Xml
    $snapshot=ConvertTo-CafeRouteSnapshot $registeredXml $security
    # Principal and XmlText must come from the same native definition.
    $definition=$entry.Definition
    $level=$definition.Principal.RunLevel
    if($level -isnot [int] -or $level -ne 0 -or
       -not (Test-CafeNativeDefinitionMatches $definition $registeredXml $security $snapshot $NormalizeDefinition)){
        throw 'Could not bind native least privilege to the exact registered definition.'
    }
    $again=Get-CafeNativeSignInTask $Folder
    if($null -eq $again -or [int]$again.State -ne $state -or
       (ConvertTo-CafeRouteSnapshot ([string]$again.Xml) ([string]$again.GetSecurityDescriptor(7))) -cne $snapshot){
        throw 'The registered task changed during native privilege verification.'
    }
    $checkDefinition=$again.Definition
    $checkLevel=$checkDefinition.Principal.RunLevel
    if($checkLevel -isnot [int] -or $checkLevel -ne 0 -or
       -not (Test-CafeNativeDefinitionMatches $checkDefinition $registeredXml $security $snapshot $NormalizeDefinition)){
        throw 'The registered task privilege evidence changed during verification.'
    }
    $observed=[pscustomobject]@{Snapshot=$snapshot;RunLevel=$level;State=$state}
    $null=Read-CafeRouteSnapshot $snapshot $Policy $observed
    return $observed
}

function Read-CafeNativeSignInTask($Folder,$Policy,[scriptblock]$NormalizeDefinition) {
    $observed=Get-CafeNativeSignInObservation $Folder $Policy $NormalizeDefinition
    if($null -ne $observed){return $observed.Snapshot}
}

function New-CafeObservedSignInAction($Policy,$Observed,[string]$Replacement) {
    $current=Read-CafeRouteSnapshot $Observed.Snapshot $Policy $Observed
    if($current.Mode -ceq 'Legacy'){
        $current.Command.InnerText=$Policy.ControllerPath
        $current.Arguments.InnerText='--home-sign-in'
    }else{
        # Extract only the independently pinned original args and exact system
        # program. Rebuild from the observed task; the supplied XML cannot
        # authorize a different principal, SDDL, options, or command.
        if($Replacement.Length -lt 4 -or $Replacement.Length -gt 175000){throw 'Invalid rollback snapshot.'}
        $raw=$script:Utf8.GetString([Convert]::FromBase64String($Replacement))
        $sep=$raw.IndexOf([char]10)
        if($sep -lt 1){throw 'Invalid rollback descriptor.'}
        $old=ConvertFrom-CafeRouteXml ($raw.Substring($sep+1))
        $ns=[Xml.XmlNamespaceManager]::new($old.NameTable)
        $ns.AddNamespace('t',$script:XmlNs)
        $args=$old.SelectNodes('/t:Task/t:Actions/t:Exec/t:Arguments',$ns)
        $command=$old.SelectNodes('/t:Task/t:Actions/t:Exec/t:Command',$ns)
        if($command.Count -ne 1 -or $command[0].InnerText -ine $Policy.PowerShellPath -or
           $args.Count -ne 1 -or $args[0].InnerText -cnotmatch '\A-NoProfile (?:-STA )?-WindowStyle Hidden -EncodedCommand [A-Za-z0-9+/]+={0,2}\z' -or
           (Get-CafeRouteDigest ($script:Utf8.GetBytes($args[0].InnerText))) -cne $Policy.LegacyArgumentsSha256){
            throw 'Rollback action does not match the independent original approval.'
        }
        $current.Command.InnerText=$command[0].InnerText
        $current.Arguments.InnerText=$args[0].InnerText
    }
    if((ConvertTo-CafeRouteSnapshot $current.Document.DocumentElement.OuterXml $current.Security) -cne $Replacement){
        throw 'The requested change is not the exact approved action-only change.'
    }
    $action=@{Execute=$current.Command.InnerText;Argument=$current.Arguments.InnerText}
    if($current.Command.ParentNode.HasAttribute('id')){$action.Id=$current.Command.ParentNode.GetAttribute('id')}
    return $action
}

function Set-CafeNativeSignInTaskAction([hashtable]$Action) {
    # Use the native action-only operation, not re-registration with a partial
    # SDDL. The ordinary user must not replace an audit ACL they cannot read.
    $native=ScheduledTasks\New-ScheduledTaskAction @Action -ErrorAction Stop
    ScheduledTasks\Set-ScheduledTask -TaskName $script:TaskName -TaskPath '\' -Action $native -ErrorAction Stop | Out-Null
}

function Update-CafeNativeSignInTask($Folder,$Policy,[string]$Xml,[string]$Security,[string]$Expected,[scriptblock]$SetAction,[scriptblock]$NormalizeDefinition) {
    $replacement=ConvertTo-CafeRouteSnapshot $Xml $Security
    $current=Get-CafeNativeSignInObservation $Folder $Policy $NormalizeDefinition
    if(-not $current -or $current.State -notin @(1,3) -or $current.Snapshot -cne $Expected){
        throw 'The sign-in task changed, is active, or is not readable.'
    }
    $action=New-CafeObservedSignInAction $Policy $current $replacement
    $null=& $SetAction $action
    $after=Get-CafeNativeSignInObservation $Folder $Policy $NormalizeDefinition
    if(-not $after -or $after.State -ne $current.State -or $after.Snapshot -cne $replacement){
        throw 'The sign-in task did not preserve the exact approved definition and native least privilege.'
    }
}

function Request-CafeExactLegacySignInRestart($Policy,[string]$Expected,[scriptblock]$Observe,[scriptblock]$Run) {
    # Used only after the installer independently confirms candidate exit.
    # The task still has to be the exact safe, enabled and idle old action.
    # Request at most once. Never report healthy merely because Task
    # Scheduler accepted it, and never retry after ambiguous delivery.
    try{
        if(-not $Expected){return 'LegacyRouteConflict'}
        $first=& $Observe
        if(-not $first -or $first.Snapshot -cne $Expected -or $first.State -ne 3){return 'LegacyRouteConflict'}
        $record=Read-CafeRouteSnapshot $Expected $Policy $first
        if($record.Mode -cne 'Legacy'){return 'LegacyRouteConflict'}
        $accepted=& $Run $Expected
        if($accepted -is [bool] -and $accepted){return 'LegacyRestartRequested'}
        return 'LegacyRestartUnconfirmed'
    }catch{return 'LegacyRestartUnconfirmed'}
}

function Request-CafeExactManagedSignInStart($Policy,[string]$Expected,[scriptblock]$Observe,[scriptblock]$Run,[scriptblock]$IsIdle) {
    # Reject disabled, queued, running, wrong owner/action and changed task.
    # The native Run adapter must hold the approved controller and recheck
    # the task immediately before the one scheduler request.
    try{
        $safe=& $IsIdle
        if($safe -isnot [bool] -or -not $safe){return 'ManagedStartDeferred'}
        if(-not $Expected){return 'ManagedStartRouteConflict'}
        $first=& $Observe
        if(-not $first -or $first.Snapshot -cne $Expected -or $first.State -ne 3){return 'ManagedStartRouteConflict'}
        $record=Read-CafeRouteSnapshot $Expected $Policy $first
        if($record.Mode -cne 'Managed'){return 'ManagedStartRouteConflict'}
        $safe=& $IsIdle
        if($safe -isnot [bool] -or -not $safe){return 'ManagedStartDeferred'}
        $accepted=& $Run $Expected
        if($accepted -is [bool] -and $accepted){return 'ManagedStartRequested'}
        return 'ManagedStartUnconfirmed'
    }catch{return 'ManagedStartUnconfirmed'}
}

# Private first-enrollment receipt bridge. This is not exported through
# New-CafeManagedHomeSignInTaskRoute and must remain unwired until the distinct
# independently authenticated first-enrollment coordinator exists.
function Test-CafeFirstHomeReceiptFence($Policy,[IO.FileStream]$Fence){
    try{
        if(-not $Fence -or -not $Fence.CanWrite -or $Fence.SafeFileHandle.IsClosed){return $false}
        $root=[IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($Policy.ControllerPath))
        if([IO.Path]::GetFileName($root) -ine 'Managed' -or
           $Policy.ControllerPath -ine (Join-Path $root 'entry\CafeManagedUpdateHost.exe')){return $false}
        $root=& $script:Core {param($r) Get-CafeManagedRoot $r} $root
        $path=Join-Path $root 'activity.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $path
        if($Fence.Name -ine $path){return $false}
        try{
            $other=[IO.FileStream]::new($path,'Open','Read','ReadWrite')
            $other.Dispose();return $false
        }catch [IO.IOException]{return (($_.Exception.HResult -band 65535) -eq 32)}
    }catch{return $false}
}

function Invoke-CafeExactHomeFirstTaskRunReceipt($Entry,[string]$Expected,[ValidateSet('Managed','Legacy')][string]$Mode,[long]$MinimumRequestUtcTicks){
    # Exact COM registration and final state are checked again immediately
    # before its one Run call. Record the real clock at this boundary; no
    # scheduler submission receipt asserts readiness or fresh check-in.
    $unconfirmed=if($Mode -ceq 'Managed'){'ManagedStartUnconfirmed'}else{'LegacyRestartUnconfirmed'}
    try{
        if(-not $Entry -or [int]$Entry.State -ne 3 -or
           (ConvertTo-CafeRouteSnapshot ([string]$Entry.Xml) ([string]$Entry.GetSecurityDescriptor(7))) -cne $Expected){return $unconfirmed}
        $requested=[DateTime]::UtcNow.Ticks
        if($MinimumRequestUtcTicks -le 0 -or $requested -lt $MinimumRequestUtcTicks -or
           $requested-$MinimumRequestUtcTicks -gt [TimeSpan]::FromSeconds(15).Ticks){return $unconfirmed}
        $instance=$Entry.Run($null)
        if($null -eq $instance){return $unconfirmed}
        # IRunningTask supplies an actual instance GUID. An arbitrary
        # non-null scalar or malformed response is not a native receipt.
        $instanceGuid=[Guid]::Empty
        if($instance.InstanceGuid -isnot [string] -or -not [Guid]::TryParse($instance.InstanceGuid,[ref]$instanceGuid) -or $instanceGuid -eq [Guid]::Empty){return $unconfirmed}
        $status=if($Mode -ceq 'Managed'){'ManagedStartRequested'}else{'LegacyRestartRequested'}
        return [pscustomobject]@{Status=$status;RequestedUtcTicks=[long]$requested;SchedulerInstanceGuid=$instanceGuid.ToString('D')}
    }catch{return $unconfirmed}
}

function Request-CafeExactHomeFirstSignInReceipt($Policy,[ValidateSet('Managed','Legacy')][string]$Mode,[string]$Expected,
    [IO.FileStream]$Fence,[scriptblock]$ProveExactCommittedPairRouteIdleAndAbsence,[long]$MinimumRequestUtcTicks,
    [scriptblock]$Observe,[scriptblock]$ReadEntry,[scriptblock]$IsIdle){
    # The trusted future coordinator must supply its independently verified
    # committed nonce, pair, route, held artifact, and native process absence
    # gate under this existing shared Cafe activity fence. Never accept an
    # externally sourced callback, unverified arguments or alternate task.
    $unconfirmed=if($Mode -ceq 'Managed'){'ManagedStartUnconfirmed'}else{'LegacyRestartUnconfirmed'}
    $notAuthorized=if($Mode -ceq 'Managed'){'ManagedStartNotAuthorized'}else{'LegacyRestartNotAuthorized'}
    $routeConflict=if($Mode -ceq 'Managed'){'ManagedStartRouteConflict'}else{'LegacyRouteConflict'}
    try{
        if(-not $Expected -or -not $ProveExactCommittedPairRouteIdleAndAbsence -or
           -not (Test-CafeFirstHomeReceiptFence $Policy $Fence) -or
           $MinimumRequestUtcTicks -le 0 -or $MinimumRequestUtcTicks -gt [DateTime]::UtcNow.Ticks){return $notAuthorized}
        $idle=& $IsIdle
        if($idle -isnot [bool] -or -not $idle){return $notAuthorized}
        $approved=& $ProveExactCommittedPairRouteIdleAndAbsence $Fence $Policy.OwnerSid $Policy.LegacyArgumentsSha256 $Policy.ControllerSha256 $Expected $Mode
        if($approved -isnot [bool] -or -not $approved){return $notAuthorized}
        $first=& $Observe
        if(-not $first -or $first.Snapshot -cne $Expected -or $first.State -ne 3){return $routeConflict}
        if((Read-CafeRouteSnapshot $Expected $Policy $first).Mode -cne $Mode){return $routeConflict}
        # Revalidate protected commitment and native task after initial
        # observation. Any change or busy process prevents the single Run.
        $approved=& $ProveExactCommittedPairRouteIdleAndAbsence $Fence $Policy.OwnerSid $Policy.LegacyArgumentsSha256 $Policy.ControllerSha256 $Expected $Mode
        $idle=& $IsIdle
        if($approved -isnot [bool] -or -not $approved -or $idle -isnot [bool] -or -not $idle -or
           -not (Test-CafeFirstHomeReceiptFence $Policy $Fence)){return $notAuthorized}
        $second=& $Observe
        if(-not $second -or $second.Snapshot -cne $Expected -or $second.State -ne 3 -or
           (Read-CafeRouteSnapshot $Expected $Policy $second).Mode -cne $Mode){return $routeConflict}
        $entry=& $ReadEntry
        # The task cannot be constructed from untrusted XML: this is the
        # native fixed registered task returned by the existing local adapter.
        $approved=& $ProveExactCommittedPairRouteIdleAndAbsence $Fence $Policy.OwnerSid $Policy.LegacyArgumentsSha256 $Policy.ControllerSha256 $Expected $Mode
        $idle=& $IsIdle
        if($approved -isnot [bool] -or -not $approved -or $idle -isnot [bool] -or -not $idle -or
           -not (Test-CafeFirstHomeReceiptFence $Policy $Fence)){return $notAuthorized}
        return Invoke-CafeExactHomeFirstTaskRunReceipt $entry $Expected $Mode $MinimumRequestUtcTicks
    }catch{return $unconfirmed}
}

function Test-CafeFreshLegacyRestart($Policy,$Task,$Signal,[long]$Requested,[long]$Now,[int]$Session,[scriptblock]$ObserveProcess) {
    # A task start receipt or an old AgentStatus file is not restored service.
    try{
        if($Requested -le 0 -or $Requested -gt $Now -or $Session -le 0 -or
           $Task.Mode -cne 'Legacy' -or $Signal.version -ne 1 -or $Signal.connection -cne 'online' -or
           ($Signal.pid -isnot [int] -and $Signal.pid -isnot [long]) -or
           $Signal.pid -lt 1 -or $Signal.pid -gt [int]::MaxValue){return $false}
        foreach($stamp in @($Signal.started,$Signal.lastPoll,$Signal.updated)){if($stamp -isnot [long]){return $false}}
        if($Signal.started -lt $Requested -or $Signal.lastPoll -lt $Signal.started -or
           $Signal.updated -lt $Signal.lastPoll -or $Signal.updated -gt $Now -or
           $Signal.lastPoll -lt ($Now-[TimeSpan]::FromSeconds(12).Ticks) -or
           $Signal.updated -lt ($Now-[TimeSpan]::FromSeconds(8).Ticks)){return $false}
        $process=& $ObserveProcess ([int]$Signal.pid)
        if(-not $process -or $process.ProcessId -ne $Signal.pid -or
           $process.ProcessStartedUtcTicks -ne $Signal.started -or $process.OwnerSid -cne $Policy.OwnerSid -or
           $process.SessionId -ne $Session -or $process.Exe -ine $Policy.PowerShellPath -or
           $process.CommandLine -isnot [string]){return $false}
        $argsText=$Task.Arguments.InnerText
        $prefix=$Policy.PowerShellPath
        if(-not $process.CommandLine.EndsWith(' '+$argsText,[StringComparison]::Ordinal)){return $false}
        return ($process.CommandLine -ieq ($prefix+' '+$argsText) -or $process.CommandLine -ieq ('"'+$prefix+'" '+$argsText))
    }catch{return $false}
}

function Wait-CafeNativeLegacyRestart($Policy,[string]$Expected,[long]$RequestTicks,[scriptblock]$ObserveTask) {
    try{
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{$session=$self.SessionId}finally{$self.Dispose()}
        $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $statusFile=Join-Path $profile 'CafeLauncher\HomeRemote\AgentStatus.json'
        $lifecycle=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
        $observe={param($idValue) & $lifecycle {param($i) Find-CafeWindowsAgentProcess $i} $idValue}.GetNewClosure()
        $clock=[Diagnostics.Stopwatch]::StartNew()
        do{
            $native=& $ObserveTask
            if(-not $native -or $native.Snapshot -cne $Expected){return 'LegacyRouteConflict'}
            $task=Read-CafeRouteSnapshot $Expected $Policy $native
            try{
                $bytes=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 4096)} $statusFile
                $signal=$script:Utf8.GetString($bytes)|ConvertFrom-Json -ErrorAction Stop
                if(Test-CafeFreshLegacyRestart $Policy $task $signal $RequestTicks ([DateTime]::UtcNow.Ticks) $session $observe){
                    $seen=& $ObserveTask
                    if($seen -and $seen.Snapshot -ceq $Expected){return 'LegacyCheckInVerified'}
                    return 'LegacyRouteConflict'
                }
            }catch{}
            Start-Sleep -Milliseconds 250
        }while($clock.Elapsed.TotalSeconds -lt 15)
    }catch{}
    return 'LegacyRestartUnconfirmed'
}

function Invoke-CafeNativeSignInRoute($Policy,[string]$Mode,[string]$Expected,[string]$Replacement,[IO.FileStream]$FirstReceiptFence,[scriptblock]$FirstReceiptGuard,[long]$FirstReceiptFloor) {
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){throw 'Test launch cannot access the real sign-in route.'}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $principal=[Security.Principal.WindowsPrincipal]::new($identity)
        if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or $identity.IsSystem -or
           $identity.User.Value -cne $Policy.OwnerSid -or $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'The sign-in route requires the non-elevated paired Windows account.'
        }
    }finally{$self.Dispose();$identity.Dispose()}
    $held=$null
    try{
        $service=New-Object -ComObject 'Schedule.Service'
        $service.Connect()
        $folder=$service.GetFolder('\')
        $normalize={
            param([string]$xml)
            $definition=$service.NewTask(0)
            $definition.XmlText=$xml
            return [string]$definition.XmlText
        }.GetNewClosure()
        if($Mode -ceq 'Read'){return Read-CafeNativeSignInTask $folder $Policy $normalize}
        if($Mode -cin @('StartManagedFirstReceipt','RestartLegacyFirstReceipt')){
            # Source-only private bridge for the authenticated future
            # first-install coordinator. No exported or production route calls
            # these modes. Existing normal start/restart behavior is unchanged.
            $kind=if($Mode -ceq 'StartManagedFirstReceipt'){'Managed'}else{'Legacy'}
            if(-not $FirstReceiptGuard -or -not (Test-CafeFirstHomeReceiptFence $Policy $FirstReceiptFence)){
                if($kind -ceq 'Managed'){return 'ManagedStartNotAuthorized'}
                return 'LegacyRestartNotAuthorized'
            }
            if($kind -ceq 'Managed'){
                & $script:Core {param($f) Assert-CafeManagedPath (Get-CafeManagedLocalPath $f)} $Policy.ControllerPath
                $held=[IO.FileStream]::new($Policy.ControllerPath,'Open','Read','Read')
                if($held.Length -lt 1 -or $held.Length -gt 32MB){return 'ManagedStartRouteConflict'}
                $sha=[Security.Cryptography.SHA256]::Create()
                try{$hash=[BitConverter]::ToString($sha.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
                finally{$sha.Dispose()}
                if($hash -cne $Policy.ControllerSha256){return 'ManagedStartRouteConflict'}
            }
            $observe={Get-CafeNativeSignInObservation $folder $Policy $normalize}
            $entryRead={Get-CafeNativeSignInTask $folder}
            $idle={-not (Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue)}
            return Request-CafeExactHomeFirstSignInReceipt $Policy $kind $Expected $FirstReceiptFence $FirstReceiptGuard $FirstReceiptFloor $observe $entryRead $idle
        }

        if($Mode -ceq 'StartManaged'){
            & $script:Core {param($f) Assert-CafeManagedPath (Get-CafeManagedLocalPath $f)} $Policy.ControllerPath
            $held=[IO.FileStream]::new($Policy.ControllerPath,'Open','Read','Read')
            if($held.Length -lt 1 -or $held.Length -gt 32MB){return 'ManagedStartRouteConflict'}
            $sha=[Security.Cryptography.SHA256]::Create()
            try{$hash=[BitConverter]::ToString($sha.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
            finally{$sha.Dispose()}
            if($hash -cne $Policy.ControllerSha256){return 'ManagedStartRouteConflict'}
            $observe={Get-CafeNativeSignInObservation $folder $Policy $normalize}
            $idle={
                # Never start into CS2 or duplicate an existing controller.
                -not(Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue)
            }
            $request={
                param($snapshot)
                $again=& $observe
                if(-not $again -or $again.State -ne 3 -or $again.Snapshot -cne $snapshot -or -not (& $idle)){return $false}
                $entry=Get-CafeNativeSignInTask $folder
                if(-not $entry -or [int]$entry.State -ne 3 -or
                   (ConvertTo-CafeRouteSnapshot ([string]$entry.Xml) ([string]$entry.GetSecurityDescriptor(7))) -cne $snapshot){return $false}
                $instance=$entry.Run($null)
                return ($null -ne $instance)
            }
            return Request-CafeExactManagedSignInStart $Policy $Expected $observe $request $idle
        }
        if($Mode -ceq 'RestartLegacy'){
            $observe={Get-CafeNativeSignInObservation $folder $Policy $normalize}
            $request={
                param($snapshot)
                # Re-read just before using the scheduler's existing local
                # registration; do not construct or execute a command line.
                $again=& $observe
                if(-not $again -or $again.State -ne 3 -or $again.Snapshot -cne $snapshot){
                    return $false
                }
                $entry=Get-CafeNativeSignInTask $folder
                if(-not $entry -or [int]$entry.State -ne 3 -or
                   (ConvertTo-CafeRouteSnapshot ([string]$entry.Xml) ([string]$entry.GetSecurityDescriptor(7))) -cne $snapshot){
                    return $false
                }
                $instance=$entry.Run($null)
                return ($null -ne $instance)
            }
            $requested=[DateTime]::UtcNow.Ticks
            $outcome=Request-CafeExactLegacySignInRestart $Policy $Expected $observe $request
            if($outcome -cne 'LegacyRestartRequested'){return $outcome}
            return Wait-CafeNativeLegacyRestart $Policy $Expected $requested $observe
        }
        if($Mode -cnotin @('Plan','Change')){throw 'Unexpected native route operation.'}
        $observed=Get-CafeNativeSignInObservation $folder $Policy $normalize
        if(-not $observed -or $observed.Snapshot -cne $Expected){return $false}
        $source=Read-CafeRouteSnapshot $Expected $Policy $observed
        # An exact rollback must not depend on new controller files still existing.
        if($Mode -ceq 'Plan' -or $source.Mode -ceq 'Legacy'){
            & $script:Core {param($f) Assert-CafeManagedPath (Get-CafeManagedLocalPath $f)} $Policy.ControllerPath
            $held=[IO.FileStream]::new($Policy.ControllerPath,'Open','Read','Read')
            if($held.Length -lt 1 -or $held.Length -gt 32MB){throw 'Invalid installed Home controller.'}
            $sha=[Security.Cryptography.SHA256]::Create()
            try{$hash=[BitConverter]::ToString($sha.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
            finally{$sha.Dispose()}
            if($hash -cne $Policy.ControllerSha256){throw 'The installed Home controller is not independently authenticated.'}
        }
        if($Mode -ceq 'Plan'){return Get-CafePlannedSignInRoute $Policy $Expected $observed}
        try{
            if($Replacement -isnot [string] -or $Replacement.Length -lt 4 -or $Replacement.Length -gt 175000){return $false}
            $desired=$script:Utf8.GetString([Convert]::FromBase64String($Replacement))
            $sep=$desired.IndexOf([char]10)
            if($sep -lt 1){return $false}
            $xml=$desired.Substring($sep+1)
            $sddl=$desired.Substring(0,$sep)
            if((ConvertTo-CafeRouteSnapshot $xml $sddl) -cne $Replacement){return $false}
            Update-CafeNativeSignInTask $folder $Policy $xml $sddl $Expected {
                param($action)
                Set-CafeNativeSignInTaskAction $action
            } $normalize
            return $true
        }catch{return $false}
    }finally{if($held){$held.Dispose()}}
}

function New-CafeManagedHomeSignInTaskRoute {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-\d+(?:-\d+){1,15}\z')][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedLegacyArgumentsSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][switch]$ExplicitConsent
    )
    # Only the verified installer may pin the previously authenticated legacy
    # Args. Never derive the trusted pin from a snapshot or recovery journal.
    if(-not $ExplicitConsent){throw 'Explicit Home migration consent is required.'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){throw 'Invalid local Windows profile.'}
    $system=[Environment]::GetFolderPath([Environment+SpecialFolder]::System)
    if(-not $system){throw 'Windows system directory is unavailable.'}
    $policy=@{OwnerSid=$PairedUserSid;LegacyArgumentsSha256=$ApprovedLegacyArgumentsSha256
        PowerShellPath=(Join-Path $system 'WindowsPowerShell\v1.0\powershell.exe')
        ControllerPath=(Join-Path $local 'CafeLauncher\Managed\entry\CafeManagedUpdateHost.exe')
        ControllerSha256=$AuthenticatedControllerSha256}
    $invoke=$ExecutionContext.InvokeCommand.GetCommand('Invoke-CafeNativeSignInRoute',[Management.Automation.CommandTypes]::Function)
    return @{
        ReadRoute={param($name) if($name -cne 'SignIn'){throw 'Not the sign-in route.'}; & $invoke $policy Read}.GetNewClosure()
        PlanRoute={param($name,$before) if($name -cne 'SignIn'){throw 'Not the sign-in route.'}; & $invoke $policy Plan $before}.GetNewClosure()
        CompareAndSetRoute={param($name,$expected,$replacement) if($name -cne 'SignIn'){return $false}; & $invoke $policy Change $expected $replacement}.GetNewClosure()
        RequestManagedStart={
            param($expected,[scriptblock]$ProveExactCommittedHomeAndIdle)
            if(-not $ProveExactCommittedHomeAndIdle){return 'ManagedStartNotAuthorized'}
            try{$safe=& $ProveExactCommittedHomeAndIdle}catch{return 'ManagedStartNotAuthorized'}
            if($safe -isnot [bool] -or -not $safe){return 'ManagedStartNotAuthorized'}
            & $invoke $policy StartManaged $expected
        }.GetNewClosure()
        RequestLegacyRestart={
            param($before,[scriptblock]$ProveCandidateExitAndIdle)
            if(-not $ProveCandidateExitAndIdle){return 'LegacyRestartNotAuthorized'}
            try{$safe=& $ProveCandidateExitAndIdle}catch{return 'LegacyRestartNotAuthorized'}
            if($safe -isnot [bool] -or -not $safe){return 'LegacyRestartNotAuthorized'}
            & $invoke $policy RestartLegacy $before
        }.GetNewClosure()
    }
}

# Fixed, non-sensitive diagnostic codes for the controller's pre-signal
# observation, distinct from the Agent's later signal-refusal diagnostics.
function Get-CafeExactLocalControlObservationReason($Status,[string]$ExpectedAgentBuild,[long]$Now,[bool]$CS2Running,[ValidateSet('Quit','Pause','Resume')][string]$Action='Quit'){
    try{
        if($CS2Running){return 'CS2Running'}
        if($Status.version -ne 1){return 'StatusVersionMismatch'}
        if($Status.packageBuild -cne $ExpectedAgentBuild){return 'AgentBuildMismatch'}
        if($Status.ready -isnot [bool] -or $Status.paused -isnot [bool] -or $Status.advancedBusy -isnot [bool]){return 'StatusBooleanInvalid'}
        if($Action -ceq 'Quit' -and -not $Status.ready){return 'AgentNotReady'}
        if($Action -ceq 'Quit' -and $Status.paused){return 'AgentPaused'}
        if($Status.advancedBusy){return 'AgentBusy'}
        if(($Status.pid -isnot [int] -and $Status.pid -isnot [long]) -or $Status.pid -lt 1 -or $Status.pid -gt [int]::MaxValue){return 'WorkerPidInvalid'}
        if($Status.started -isnot [long] -or $Status.updated -isnot [long] -or $Status.started -le 0 -or $Status.updated -lt $Status.started){return 'StatusTimeInvalid'}
        if($Status.updated -gt $Now){return 'StatusFromFuture'}
        if(($Now-$Status.updated) -gt [TimeSpan]::FromSeconds(10).Ticks){return 'StatusStale'}
        return 'Ready'
    }catch{return 'StatusMalformed'}
}

function Test-CafeExactLocalQuitObservation($Status,[string]$ExpectedAgentBuild,[long]$Now,[bool]$CS2Running,[ValidateSet('Quit','Pause','Resume')][string]$Action='Quit'){
    return ((Get-CafeExactLocalControlObservationReason $Status $ExpectedAgentBuild $Now $CS2Running $Action) -ceq 'Ready')
}

function Get-CafeExactLocalControlRefreshReason($Before,$Fresh,[string]$ExpectedAgentBuild,[long]$Now,[bool]$CS2Running,[ValidateSet('Quit','Pause','Resume')][string]$Action='Quit'){
    $reason=Get-CafeExactLocalControlObservationReason $Fresh $ExpectedAgentBuild $Now $CS2Running $Action
    if($reason -cne 'Ready'){return $reason}
    try{
        # A fresh observation cannot substitute a different worker or rewind
        # the status of the worker whose native process/owner was verified.
        if($Fresh.pid -ne $Before.pid -or $Fresh.started -ne $Before.started){return 'WorkerIdentityChanged'}
        if($Fresh.updated -lt $Before.updated){return 'StatusRewound'}
        return 'Ready'
    }catch{return 'StatusMalformed'}
}

function Test-CafeLocalPauseResumeAcknowledgement($Before,$Fresh,[string]$Build,[long]$Sent,[long]$Now,[bool]$CS2,[ValidateSet('Pause','Resume')][string]$Action){
    try{
        return ($Fresh.pid -eq $Before.pid -and $Fresh.started -eq $Before.started -and $Fresh.updated -gt $Sent -and
            (Test-CafeExactLocalQuitObservation $Fresh $Build $Now $CS2 $Action) -and
            $Fresh.paused -eq ($Action -ceq 'Pause'))
    }catch{return $false}
}

# Only an observation for the bounded, pre-signal local Quit path. A
# waiting status never grants permission to signal. Pause validation checks
# the existing typed identity/timestamp/busy guards without requiring Ready;
# explicitly reject Paused and require a real, fresh, online post-release poll.
function Get-CafeQuitPostReleaseObservationReason($Before,$Fresh,[string]$Build,[long]$Now,[long]$ReleasedAt,[bool]$CS2Running){
    $reason=Get-CafeExactLocalControlRefreshReason $Before $Fresh $Build $Now $CS2Running Pause
    if($reason -cne 'Ready'){return $reason}
    try{
        if($Fresh.paused){return 'AgentPaused'}
        if($Fresh.connection -cne 'online'){return 'AgentNotOnline'}
        if($ReleasedAt -le 0 -or $ReleasedAt -gt $Now -or $Fresh.lastPoll -isnot [long] -or $Before.lastPoll -isnot [long] -or
           $Fresh.lastPoll -lt $Fresh.started -or $Fresh.lastPoll -gt $Fresh.updated -or $Fresh.lastPoll -gt $Now){return 'PollTimeInvalid'}
        if($Fresh.lastPoll -lt $Before.lastPoll){return 'PollRewound'}
        if(($Now-$Fresh.lastPoll) -gt [TimeSpan]::FromSeconds(15).Ticks){return 'PollStale'}
        if($Fresh.lastPoll -le $ReleasedAt -or -not $Fresh.ready){return 'WaitingForFreshReadyPoll'}
        return (Get-CafeExactLocalControlRefreshReason $Before $Fresh $Build $Now $CS2Running Quit)
    }catch{return 'StatusMalformed'}
}

# No signal object/callback is accepted here. Stop on changed identity, route,
# game, paused/busy/ineligible state, or missed deadline; no sent-command retry.
function Wait-CafeQuitPostReleaseReady($Before,[string]$Build,[long]$ReleasedAt,[scriptblock]$ReadObservation,[scriptblock]$StillAllowed,[scriptblock]$Delay={Start-Sleep -Milliseconds 250}){
    $clock=[Diagnostics.Stopwatch]::StartNew()
    # Carry forward every structurally valid same-worker observation, even
    # an unready one. A later Ready cannot rewind past an intervening state.
    $last=$Before
    for($i=0;$i -lt 33 -and $clock.ElapsedMilliseconds -lt 8000;$i++){
        try{
            $safe=& $StillAllowed
            if($safe -isnot [bool] -or -not $safe){return @{Reason='PreSignalGuardChanged'}}
            if($clock.ElapsedMilliseconds -ge 8000){break}
            $fresh=& $ReadObservation
            if($null -eq $fresh){return @{Reason='StatusUnreadable'}}
            $reason=Get-CafeQuitPostReleaseObservationReason $last $fresh $Build ([DateTime]::UtcNow.Ticks) $ReleasedAt $false
            if($clock.ElapsedMilliseconds -ge 8000){break}
            if($reason -cnotin @('Ready','WaitingForFreshReadyPoll')){return @{Reason=$reason}}
            $last=$fresh
            if($reason -ceq 'Ready'){
                $safe=& $StillAllowed
                if($safe -isnot [bool] -or -not $safe){return @{Reason='PreSignalGuardChanged'}}
                if($clock.ElapsedMilliseconds -ge 8000){break}
                # Gate work may have consumed freshness or changed the
                # worker state. Re-read immediately after it, not just the
                # cached snapshot, and refuse rewound/foreign evidence.
                $again=& $ReadObservation
                if($null -eq $again){return @{Reason='StatusUnreadable'}}
                $reason=Get-CafeQuitPostReleaseObservationReason $last $again $Build ([DateTime]::UtcNow.Ticks) $ReleasedAt $false
                if($clock.ElapsedMilliseconds -ge 8000){break}
                if($reason -cnotin @('Ready','WaitingForFreshReadyPoll')){return @{Reason=$reason}}
                $last=$again
                if($reason -ceq 'Ready'){return @{Reason='Ready';Status=$again;WaitClock=$clock}}
            }
            if($reason -cne 'WaitingForFreshReadyPoll'){return @{Reason=$reason}}
        }catch{return @{Reason='PreSignalObservationFailed'}}
        if($i -lt 32 -and $clock.ElapsedMilliseconds -lt 8000){$null=& $Delay}
    }
    return @{Reason='FreshReadyPollTimeout'}
}

# The only send point. The native waiter owns acknowledgement handling and
# never calls this again, including after ambiguous/lost acknowledgement.
function Send-CafeExactLocalControlSignalOnce([Threading.EventWaitHandle]$Signal,[Diagnostics.Stopwatch]$ReadyClock=$null){
    # Last admission check at the one native send site. A blocking caller
    # cannot use an expired pre-signal readiness witness.
    if($ReadyClock -and $ReadyClock.ElapsedMilliseconds -ge 8000){return 'DeadlineExpired'}
    if($Signal.Set()){return 'Sent'}
    return 'Rejected'
}

# Same fixed local maintenance Quit helper used by the reviewed
# standalone maintenance entry. No process kill or task state changes.
function Request-CafeExactLocalHomeAgentQuit {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedControllerSha256,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{12}\z')][string]$ExpectedAgentBuild,
          [scriptblock]$RecheckRoute,[ValidateSet('Quit','Pause','Resume')][string]$Action='Quit',[ref]$ObservationRefusal,[long]$RequirePollAfterUtcTicks=0)
    if($null -ne $ObservationRefusal){$ObservationRefusal.Value=$null}
    if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotInteractive'}
    if($RequirePollAfterUtcTicks -ne 0 -and ($RequirePollAfterUtcTicks -lt 0 -or $Action -cne 'Quit' -or -not $RecheckRoute)){return 'NotIdleOrStale'}
    $event=$null;$worker=$null;$controllers=@()
    try{
        $owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
        $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
        $entry=Join-Path $root 'Managed\entry\CafeManagedUpdateHost.exe'
        $status=Join-Path $root 'HomeRemote\AgentStatus.json'
        if((Get-Item -LiteralPath $status).Length -gt 4096 -or
           ((Get-Item -LiteralPath $status).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
           (Get-FileHash -LiteralPath $entry).Hash.ToLowerInvariant() -cne $ExpectedControllerSha256){return 'IdentityNotVerified'}
        try{
            $s=& $script:Core {param($p) [Text.UTF8Encoding]::new($false,$true).GetString((Read-CafeManagedBytes $p 4096))|ConvertFrom-Json} $status
        }catch{
            if($null -ne $ObservationRefusal){$ObservationRefusal.Value='Initial.StatusUnreadable'}
            return 'NotIdleOrStale'
        }
        $now=[DateTime]::UtcNow.Ticks
        $game=[bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue)
        $reason=if($RequirePollAfterUtcTicks){Get-CafeQuitPostReleaseObservationReason $s $s $ExpectedAgentBuild $now $RequirePollAfterUtcTicks $game}
                else{Get-CafeExactLocalControlObservationReason $s $ExpectedAgentBuild $now $game $Action}
        if($reason -cne 'Ready' -and -not ($RequirePollAfterUtcTicks -and $reason -ceq 'WaitingForFreshReadyPoll')){
            if($null -ne $ObservationRefusal){$ObservationRefusal.Value='Initial.'+$reason}
            return 'NotIdleOrStale'
        }
        $task=Get-ScheduledTask -TaskName CafeLauncherHomeRemote -TaskPath '\'
        if($task.State -ne 'Running' -or @($task.Actions).Count -ne 1 -or
           $task.Actions.Execute -ine $entry -or $task.Actions.Arguments -cne '--home-sign-in'){return 'StartupRouteChanged'}
        $worker=Get-Process -Id ([int]$s.pid) -ErrorAction Stop
        $controllers=@(Get-Process -Name CafeManagedUpdateHost -ErrorAction SilentlyContinue)
        if($controllers.Count -ne 1 -or $controllers[0].Path -ine $entry -or
           $controllers[0].SessionId -ne $session -or
           $worker.ProcessName -ine 'powershell' -or $worker.SessionId -ne $session -or
           $worker.StartTime.ToUniversalTime().Ticks -ne [long]$s.started){return 'IdentityNotVerified'}
        $child=Get-CimInstance Win32_Process -Filter ('ProcessId='+[int]$s.pid)
        if($child.ParentProcessId -ne $controllers[0].Id -or
           (Invoke-CimMethod -InputObject $child -MethodName GetOwnerSid).Sid -cne $owner){return 'IdentityNotVerified'}
        if($RecheckRoute){
            $same=& $RecheckRoute
            if($same -isnot [bool] -or -not $same){return 'StartupRouteChanged'}
        }
        # Task/owner/CIM and route checks can consume part of the observation
        # lifetime. Keep the 10-second limit, but validate a new status from
        # the same native worker immediately before opening its exact signal.
        # Only the local Quit path with a genuine released-fence threshold
        # may wait for a fresh poll. No signal has been opened or sent yet.
        if($worker.HasExited -or $controllers[0].HasExited){return 'IdentityNotVerified'}
        $readyClock=$null
        if($RequirePollAfterUtcTicks){
            $observed=Wait-CafeQuitPostReleaseReady $s $ExpectedAgentBuild $RequirePollAfterUtcTicks {
                & $script:Core {param($p) [Text.UTF8Encoding]::new($false,$true).GetString((Read-CafeManagedBytes $p 4096))|ConvertFrom-Json} $status
            } {
                if($worker.HasExited -or $controllers[0].HasExited -or (Get-Process -Name cs2 -ErrorAction SilentlyContinue)){return $false}
                $same=& $RecheckRoute
                return ($same -is [bool] -and $same)
            }
            if($observed.Reason -cne 'Ready'){
                if($null -ne $ObservationRefusal){$ObservationRefusal.Value='PreSignal.'+$observed.Reason}
                return 'NotIdleOrStale'
            }
            $fresh=$observed.Status
            $readyClock=$observed.WaitClock
            if($readyClock -isnot [Diagnostics.Stopwatch] -or $readyClock.ElapsedMilliseconds -ge 8000){
                if($null -ne $ObservationRefusal){$ObservationRefusal.Value='PreSignal.FreshReadyPollTimeout'}
                return 'NotIdleOrStale'
            }
        }else{
            try{
                $fresh=& $script:Core {param($p) [Text.UTF8Encoding]::new($false,$true).GetString((Read-CafeManagedBytes $p 4096))|ConvertFrom-Json} $status
            }catch{
                if($null -ne $ObservationRefusal){$ObservationRefusal.Value='Final.StatusUnreadable'}
                return 'NotIdleOrStale'
            }
        }
        $reason=Get-CafeExactLocalControlRefreshReason $s $fresh $ExpectedAgentBuild ([DateTime]::UtcNow.Ticks) ([bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue)) $Action
        if($reason -cne 'Ready'){
            if($null -ne $ObservationRefusal){$ObservationRefusal.Value='Final.'+$reason}
            return 'NotIdleOrStale'
        }
        $s=$fresh
        if($Action -ceq 'Pause' -and $s.paused){return 'AgentAlreadyPaused'}
        if($Action -ceq 'Resume' -and -not $s.paused){return 'AgentAlreadyResumed'}
        $prefix=if($Action -ceq 'Quit'){'Local\CafeHomeMaintenanceQuit-'}else{'Local\CafeHomeLocal'+$Action+'-'}
        $name=$prefix+$owner+'-'+[int]$s.pid+'-'+[long]$s.started
        try{$event=[Threading.EventWaitHandle]::OpenExisting($name,[Security.AccessControl.EventWaitHandleRights]::Modify)}
        catch [Threading.WaitHandleCannotBeOpenedException]{if($Action -ceq 'Quit'){return 'LocalQuitNotSupported'};return 'LocalControlNotSupported'}
        # Even opening the native signal may block. No send is attempted if
        # the monotonic pre-signal ready deadline expired in the meantime.
        if($readyClock -and $readyClock.ElapsedMilliseconds -ge 8000){
            if($null -ne $ObservationRefusal){$ObservationRefusal.Value='PreSignal.FreshReadyPollTimeout'}
            return 'NotIdleOrStale'
        }
        $sent=[DateTime]::UtcNow.Ticks
        $sendResult=Send-CafeExactLocalControlSignalOnce $event $readyClock
        if($sendResult -ceq 'DeadlineExpired'){
            if($null -ne $ObservationRefusal){$ObservationRefusal.Value='PreSignal.FreshReadyPollTimeout'}
            return 'NotIdleOrStale'
        }
        if($sendResult -cne 'Sent'){if($Action -ceq 'Quit'){return 'QuitRequestFailed'};return 'LocalControlRequestFailed'}
        if($Action -cne 'Quit'){
            $limit=[DateTime]::UtcNow.AddSeconds(8)
            do{
                if($worker.HasExited -or ($RecheckRoute -and -not (& $RecheckRoute))){return 'LocalControlNotConfirmed'}
                $fresh=& $script:Core {param($p) [Text.UTF8Encoding]::new($false,$true).GetString((Read-CafeManagedBytes $p 4096))|ConvertFrom-Json} $status
                if(Test-CafeLocalPauseResumeAcknowledgement $s $fresh $ExpectedAgentBuild $sent ([DateTime]::UtcNow.Ticks) ([bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue)) $Action){
                    if($Action -ceq 'Pause'){return 'AgentPausedConfirmed'}
                    return 'AgentResumedConfirmed'
                }
                Start-Sleep -Milliseconds 250
            }while([DateTime]::UtcNow -lt $limit)
            return 'LocalControlNotConfirmed'
        }
        # Accepted signal is not proof of an exit. Do not force-stop or start the task.
        $limit=[DateTime]::UtcNow.AddSeconds(20)
        do{
            if((Get-ScheduledTask -TaskName CafeLauncherHomeRemote -TaskPath '\').State -eq 'Ready' -and
               -not (Get-Process -Name CafeManagedUpdateHost -ErrorAction SilentlyContinue)){
                return 'AgentQuitConfirmed'
            }
            Start-Sleep -Milliseconds 300
        }while([DateTime]::UtcNow -lt $limit)
        return 'AgentQuitDeferred'
    }catch{if($Action -ceq 'Quit'){return 'LocalQuitNotConfirmed'};return 'LocalControlNotConfirmed'}
    finally{if($event){$event.Dispose()};if($worker){$worker.Dispose()};foreach($controller in $controllers){$controller.Dispose()}}
}

Export-ModuleMember -Function New-CafeManagedHomeSignInTaskRoute,Request-CafeExactLocalHomeAgentQuit
