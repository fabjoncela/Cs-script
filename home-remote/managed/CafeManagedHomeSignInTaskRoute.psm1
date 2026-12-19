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

function Read-CafeRouteSnapshot([string]$Snapshot,$Policy) {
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
    if($pu.Count -ne 1 -or $tu.Count -ne 1 -or $logon.Count -ne 1 -or $level.Count -ne 1 -or
       $command.Count -ne 1 -or $args.Count -ne 1 -or $cwd.Count -gt 1 -or
       $action.SelectNodes('*').Count -ne (2+$cwd.Count) -or ($cwd.Count -and $cwd[0].InnerText) -or
       ($action.Attributes.Count -and ($action.Attributes.Count -ne 1 -or -not $action.HasAttribute('id'))) -or
       $logon[0].InnerText -cne 'InteractiveToken' -or $level[0].InnerText -cne 'LeastPrivilege' -or
       $p.SelectNodes('t:GroupId',$ns).Count -or
       ($context -and $context -cne $p.GetAttribute('id')) -or
       $t.SelectNodes('t:Repetition | t:StartBoundary | t:EndBoundary | t:Delay',$ns).Count -or
       -not (Test-CafeRouteSid $pu[0].InnerText $Policy.OwnerSid) -or -not (Test-CafeRouteSid $tu[0].InnerText $Policy.OwnerSid)){
        throw 'Unrecognized or differently owned Home sign-in route.'
    }
    foreach($element in @($command[0],$args[0],$pu[0],$tu[0],$logon[0],$level[0])){
        if($element.Attributes.Count -or $element.SelectNodes('*').Count){throw 'Unexpected task value.'}
    }
    $mode=if($command[0].InnerText -ieq $Policy.PowerShellPath -and
        $args[0].InnerText -cmatch '\A-NoProfile (?:-STA )?-WindowStyle Hidden -EncodedCommand [A-Za-z0-9+/]+={0,2}\z' -and
        (Get-CafeRouteDigest ($script:Utf8.GetBytes($args[0].InnerText))) -ceq $Policy.LegacyArgumentsSha256){'Legacy'}
    elseif($command[0].InnerText -ceq $Policy.ControllerPath -and $args[0].InnerText -ceq '--home-sign-in'){'Managed'}
    else{throw 'The action is not the exact approved legacy or managed entry.'}
    return @{Document=$doc;Security=$security;Command=$command[0];Arguments=$args[0];Mode=$mode}
}

function Get-CafePlannedSignInRoute($Policy,[AllowNull()][string]$Before) {
    if(-not $Before){throw 'An absent sign-in task cannot be planned.'}
    $record=Read-CafeRouteSnapshot $Before $Policy
    if($record.Mode -cne 'Legacy'){throw 'The existing task is not the approved legacy route.'}
    $record.Command.InnerText=$Policy.ControllerPath
    $record.Arguments.InnerText='--home-sign-in'
    return ConvertTo-CafeRouteSnapshot $record.Document.DocumentElement.OuterXml $record.Security
}

function Get-CafeProvisionalLegacySignInCommand($Policy,[string]$Before,[string]$After,[string]$Current,[int]$TaskState) {
    # This concerns the genuinely running existing task, never a new or edited
    # task. Recovery cannot call the task's action writer while it is running.
    if($TaskState -ne 4 -or -not $Before -or -not $After -or $Current -cne $After){return}
    try{
        $record=Read-CafeRouteSnapshot $Before $Policy
        if($record.Mode -cne 'Legacy' -or (Get-CafePlannedSignInRoute $Policy $Before) -cne $After){return}
        $ns=[Xml.XmlNamespaceManager]::new($record.Document.NameTable)
        $ns.AddNamespace('t',$script:XmlNs)
        foreach($path in @('t:Settings/t:Enabled','t:Triggers/t:LogonTrigger/t:Enabled')){
            $enabled=$record.Document.DocumentElement.SelectNodes($path,$ns)
            if($enabled.Count -gt 1 -or ($enabled.Count -eq 1 -and $enabled[0].InnerText -cnotin @('true','1'))){return}
        }
        # Use the independently resolved system path, not Command from XML.
        return [pscustomobject]@{FileName=$Policy.PowerShellPath;Arguments=$record.Arguments.InnerText}
    }catch{return}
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

function Read-CafeNativeSignInTask($Folder,$Policy) {
    $entry=Get-CafeNativeSignInTask $Folder
    if($null -eq $entry){return $null}
    $snapshot=ConvertTo-CafeRouteSnapshot ([string]$entry.Xml) ([string]$entry.GetSecurityDescriptor(7))
    $null=Read-CafeRouteSnapshot $snapshot $Policy
    return $snapshot
}

function Set-CafeNativeSignInTaskAction([hashtable]$Action) {
    # Use the native action-only operation, not re-registration with a partial
    # SDDL. The ordinary user must not replace an audit ACL they cannot read.
    $native=ScheduledTasks\New-ScheduledTaskAction @Action -ErrorAction Stop
    ScheduledTasks\Set-ScheduledTask -TaskName $script:TaskName -TaskPath '\' -Action $native -ErrorAction Stop | Out-Null
}

function Update-CafeNativeSignInTask($Folder,$Policy,[string]$Xml,[string]$Security,[string]$Expected,[scriptblock]$SetAction) {
    $value=Read-CafeRouteSnapshot (ConvertTo-CafeRouteSnapshot $Xml $Security) $Policy
    $action=@{Execute=$value.Command.InnerText;Argument=$value.Arguments.InnerText}
    if($value.Command.ParentNode.HasAttribute('id')){$action.Id=$value.Command.ParentNode.GetAttribute('id')}
    $current=Get-CafeNativeSignInTask $Folder
    if(-not $current -or [int]$current.State -notin @(1,3) -or
       (ConvertTo-CafeRouteSnapshot ([string]$current.Xml) ([string]$current.GetSecurityDescriptor(7))) -cne $Expected){
        throw 'The sign-in task changed, is active, or is not readable.'
    }
    $null=& $SetAction $action
}

function Invoke-CafeNativeSignInRoute($Policy,[string]$Mode,[string]$Expected,[string]$Replacement) {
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
        # A rollback to the exact pinned legacy action must still work if the
        # new controller is missing or damaged. Forward writes always pin it.
        $target=if($Mode -ceq 'Change'){Read-CafeRouteSnapshot $Replacement $Policy}
        if($Mode -ceq 'Plan' -or ($target -and $target.Mode -ceq 'Managed')){
            & $script:Core {param($f) Assert-CafeManagedPath (Get-CafeManagedLocalPath $f)} $Policy.ControllerPath
            $held=[IO.FileStream]::new($Policy.ControllerPath,'Open','Read','Read')
            if($held.Length -lt 1 -or $held.Length -gt 32MB){throw 'Invalid installed Home controller.'}
            $sha=[Security.Cryptography.SHA256]::Create()
            try{$hash=[BitConverter]::ToString($sha.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
            finally{$sha.Dispose()}
            if($hash -cne $Policy.ControllerSha256){throw 'The installed Home controller is not independently authenticated.'}
        }
        if($Mode -ceq 'Plan'){return Get-CafePlannedSignInRoute $Policy $Expected}
        $service=New-Object -ComObject 'Schedule.Service'
        $service.Connect()
        $folder=$service.GetFolder('\')
        if($Mode -ceq 'Read'){return Read-CafeNativeSignInTask $folder $Policy}
        return Invoke-CafeSignInRouteChange $Policy $Expected $Replacement {
            Read-CafeNativeSignInTask $folder $Policy
        } {
            param($xml,$sddl,$expectedState)
            Update-CafeNativeSignInTask $folder $Policy $xml $sddl $expectedState {
                param($action)
                Set-CafeNativeSignInTaskAction $action
            }
        }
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
    }
}

Export-ModuleMember -Function New-CafeManagedHomeSignInTaskRoute
