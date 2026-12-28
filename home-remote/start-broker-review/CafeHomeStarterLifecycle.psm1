#Requires -Version 5.1
# Review producer for a future independently verified, compatible Home Agent.
# Not imported by HomeRemote.ps1, installer, Settings, or a task.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Native=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterNative.psm1') -DisableNameChecking -PassThru
$script:Artifact=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:RecordFields=@('schema','scope','ownerSid','pairTag','logonSid','sessionId','epoch','status')
$script:DrainFields=@('ownerSid','logonSid','sessionId','processId','processStartUtcTicks','epoch',
    'normalQuit','workerDrained','noActiveJob','sessionGateHeld','currentPairing')
Add-Type -AssemblyName System.Security

function Initialize-CafeLifecycleNativeMove {
    if('CafeStarterLifecycleNativeMove' -as [type]){return}
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
public static class CafeStarterLifecycleNativeMove {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool MoveFileExW(string source, string dest, uint flags);

    public static void Publish(string source, string dest, bool replace) {
        const uint WriteThrough = 8, ReplaceExisting = 1;
        if (!MoveFileExW(source, dest, WriteThrough | (replace ? ReplaceExisting : 0)))
            throw new Win32Exception(Marshal.GetLastWin32Error());
    }
}
'@ -ErrorAction Stop
}

function Enter-CafeStarterLifecycleWriteLock($Context){
    $path=& $script:Artifact {
        param($root)
        $fixed=Resolve-Artifact $root $true
        if([IO.Path]::GetFileName($fixed) -cne 'StartBroker'){throw 'Unrecognized lifecycle folder.'}
        return (Resolve-Artifact (Join-Path $fixed 'starter-lifecycle.lock') $false $true)
    } $Context.Root
    $h=[IO.FileStream]::new($path,'OpenOrCreate','ReadWrite','None')
    try{
        # Trigger the single-link Windows identity helper using this exact
        # ordinary file if not loaded yet. Never lock outside StartBroker.
        if(-not ('CafeBootstrapIdentity' -as [type])){
            # Initialize on an already required, nonempty protected consent.
            # The contents are not parsed or used as authority here.
            $null=& $script:Artifact {param($root) Read-Artifact (Join-Path $root 'starter-consent.bin') 4096} $Context.Root
        }
        if(-not [CafeBootstrapIdentity]::SingleRegular($h.SafeFileHandle)){throw 'Unsafe lifecycle writer lock.'}
        $result=$h
        $h=$null
        return $result
    }finally{if($h){$h.Dispose()}}
}

function Read-CafeStarterLifecycleRecord($Context){
    $raw=Read-CafeStarterLocalEnvelope $Context.Root 'lifecycle' $Context.Owner $Context.Version
    return (ConvertFrom-CafeStarterLocalRecord $raw $script:RecordFields)
}

function Write-CafeStarterLifecycleRecord($Context,$Record){
    $path=& $script:Artifact {param($r) Resolve-Artifact (Join-Path $r 'starter-lifecycle.bin') $false $true} $Context.Root
    $present=[IO.File]::Exists($path)
    if($present){$null=& $script:Artifact {param($p) Read-Artifact $p 4096} $path}
    $json=$script:Utf8.GetBytes(($Record|ConvertTo-Json -Compress -Depth 3))
    $entropy=$script:Utf8.GetBytes('CafeHomeStarterLocal.1|lifecycle|'+$Context.Owner+'|'+$Context.Version)
    $protected=[Security.Cryptography.ProtectedData]::Protect($json,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $tmp=Join-Path $Context.Root ('lifecycle-'+[guid]::NewGuid().ToString('N')+'.tmp')
    $created=$false
    try{
        Initialize-CafeLifecycleNativeMove
        $file=[IO.FileStream]::new($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
        $created=$true
        try{$file.Write($protected,0,$protected.Length);$file.Flush($true)}finally{$file.Dispose()}
        [CafeStarterLifecycleNativeMove]::Publish($tmp,$path,$present)
        $created=$false
        $read=Read-CafeStarterLifecycleRecord $Context
        foreach($name in $script:RecordFields){
            if($read.$name -cne $Record.$name){throw 'Lifecycle readback did not match the atomic write.'}
        }
    }finally{if($created){[IO.File]::Delete($tmp)}}
}

function New-CafeStarterLifecycleRecord($Context,[string]$Status){
    return [ordered]@{schema=1;scope='CafeHomeStarterLifecycle';ownerSid=$Context.Owner;pairTag=$Context.PairTag;logonSid=$Context.Logon
        sessionId=$Context.Session;epoch=($Context.BootScope+[guid]::NewGuid().ToString('N').Substring(0,16));status=$Status}
}
function Test-CafeStarterLifecycleFresh($Context,[scriptblock]$LocalProbe){
    try{
        # Probe comes only from the reviewed local agent; never an HTTP result.
        $p=& $LocalProbe
        if($p -isnot [pscustomobject]){return $false}
        foreach($name in @('Owner','Logon','Session','ProcessId','ProcessStartUtcTicks','PairTag','BootScope','ConsentCurrent')){
            if($name -cnotin $p.PSObject.Properties.Name){return $false}
        }
        return ($p.Owner -ceq $Context.Owner -and $p.Logon -ceq $Context.Logon -and $p.Session -is [int] -and
            $p.Session -eq $Context.Session -and $p.ProcessId -eq $Context.ProcessId -and
            $p.ProcessStartUtcTicks -eq $Context.ProcessStartUtcTicks -and $p.PairTag -ceq $Context.PairTag -and
            $p.BootScope -ceq $Context.BootScope -and $p.ConsentCurrent -is [bool] -and $p.ConsentCurrent)
    }catch{return $false}
}

function Start-CafeStarterLifecycleAtRoot($Context,[scriptblock]$LocalProbe){
    $lock=$null
    try{
        if(-not (Test-CafeStarterLifecycleFresh $Context $LocalProbe)){return $null}
        $lock=Enter-CafeStarterLifecycleWriteLock $Context
        if(-not (Test-CafeStarterLifecycleFresh $Context $LocalProbe)){return $null}
        $record=New-CafeStarterLifecycleRecord $Context 'Running'
        Write-CafeStarterLifecycleRecord $Context $record
        return [pscustomobject]@{
            Owner=$Context.Owner;Logon=$Context.Logon;Session=$Context.Session;ProcessId=$Context.ProcessId
            ProcessStartUtcTicks=$Context.ProcessStartUtcTicks;PairTag=$Context.PairTag;BootScope=$Context.BootScope
            Version=$Context.Version;Epoch=$record.epoch
        }
    }catch{return $null}
    finally{if($lock){$lock.Dispose()}}
}

function Test-CafeStarterQuitDrainage($Context,$Ticket,[scriptblock]$ReadDrainage){
    try{
        $d=& $ReadDrainage
        if($d -isnot [pscustomobject] -or @($d.PSObject.Properties.Name).Count -ne $script:DrainFields.Count){return $false}
        foreach($name in $script:DrainFields){if($name -cnotin $d.PSObject.Properties.Name){return $false}}
        foreach($flag in @('normalQuit','workerDrained','noActiveJob','sessionGateHeld','currentPairing')){
            if($d.$flag -isnot [bool] -or -not $d.$flag){return $false}
        }
        return ($d.ownerSid -ceq $Context.Owner -and $d.logonSid -ceq $Context.Logon -and $d.sessionId -is [int] -and
            $d.sessionId -eq $Context.Session -and $d.processId -is [int] -and $d.processId -eq $Context.ProcessId -and
            $d.processStartUtcTicks -is [long] -and $d.processStartUtcTicks -eq $Context.ProcessStartUtcTicks -and
            $d.epoch -ceq $Ticket.Epoch)
    }catch{return $false}
}

function Complete-CafeStarterLifecycleAtRoot($Context,$Ticket,[scriptblock]$LocalProbe,[scriptblock]$ReadDrainage,[bool]$ExplicitQuit){
    if(-not $ExplicitQuit){return 'NotRequested'}
    $lock=$null
    try{
        if(-not $Ticket -or $Ticket.Owner -cne $Context.Owner -or $Ticket.Logon -cne $Context.Logon -or
           $Ticket.Session -ne $Context.Session -or $Ticket.ProcessId -ne $Context.ProcessId -or
           $Ticket.ProcessStartUtcTicks -ne $Context.ProcessStartUtcTicks -or $Ticket.PairTag -cne $Context.PairTag -or
           $Ticket.BootScope -cne $Context.BootScope -or $Ticket.Version -cne $Context.Version -or
           $Ticket.Epoch -isnot [string] -or $Ticket.Epoch -cnotmatch '\A[a-f0-9]{32}\z' -or
           -not $Ticket.Epoch.StartsWith($Context.BootScope,[StringComparison]::Ordinal) -or
           -not (Test-CafeStarterLifecycleFresh $Context $LocalProbe)){return 'NotEligible'}
        if(-not (Test-CafeStarterQuitDrainage $Context $Ticket $ReadDrainage)){return 'NotDrained'}
        $lock=Enter-CafeStarterLifecycleWriteLock $Context
        $before=Read-CafeStarterLifecycleRecord $Context
        if($before.schema -isnot [int] -or $before.schema -ne 1 -or $before.scope -cne 'CafeHomeStarterLifecycle' -or
           $before.ownerSid -cne $Context.Owner -or $before.pairTag -cne $Context.PairTag -or
           $before.logonSid -cne $Context.Logon -or $before.sessionId -ne $Context.Session -or
           $before.epoch -cne $Ticket.Epoch -or $before.status -cne 'Running'){return 'StaleRun'}
        if(-not (Test-CafeStarterQuitDrainage $Context $Ticket $ReadDrainage) -or
           -not (Test-CafeStarterLifecycleFresh $Context $LocalProbe)){return 'NotEligible'}
        # Rotate the lifecycle epoch: a broker must report not-ready once and
        # clear any submitted pre-Quit request before a fresh one can be used.
        $armed=New-CafeStarterLifecycleRecord $Context 'QuitArmed'
        Write-CafeStarterLifecycleRecord $Context $armed
        return 'QuitArmed'
    }catch{return 'Unavailable'}
    finally{if($lock){$lock.Dispose()}}
}

function Get-CafeStarterAgentLifecycleContext([string]$Version,[string]$ExpectedAgentDigest){
    $identity=Get-CafeStarterCurrentIdentity
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){throw 'Unknown Home lifecycle profile.'}
    $homeRoot=Join-Path $local 'CafeLauncher\HomeRemote'
    $root=Join-Path $homeRoot 'StartBroker'
    $pairTag=Get-CafeStarterPairTag $homeRoot
    $process=[Diagnostics.Process]::GetCurrentProcess()
    try{$started=$process.StartTime.ToUniversalTime().Ticks}finally{$process.Dispose()}
    return @{Home=$homeRoot;Root=$root;Owner=$identity.Owner;Logon=$identity.Logon;Session=$identity.Session;ProcessId=$identity.ProcessId
        ProcessStartUtcTicks=$started;PairTag=$pairTag;BootScope=(Get-CafeStarterBootScope $identity);Version=$Version;AgentDigest=$ExpectedAgentDigest}
}

function Get-CafeStarterAgentLocalProbe($Context){
    $now=Get-CafeStarterAgentLifecycleContext $Context.Version $Context.AgentDigest
    $okay=Test-CafeStarterLocalSwitch $now
    if($okay){
        $raw=Read-CafeStarterLocalEnvelope $now.Root 'consent' $now.Owner $now.Version
        $consent=ConvertFrom-CafeStarterLocalRecord $raw @('schema','scope','ownerSid','pairTag','origin','agentSha256','enabled')
        $okay=$consent.schema -is [int] -and $consent.schema -eq 1 -and $consent.scope -ceq 'CafeHomeStarterConsent' -and
            $consent.ownerSid -ceq $now.Owner -and $consent.pairTag -ceq $now.PairTag -and
            $consent.agentSha256 -ceq $now.AgentDigest -and $consent.enabled -is [bool] -and $consent.enabled
    }
    return [pscustomobject]@{Owner=$now.Owner;Logon=$now.Logon;Session=$now.Session;ProcessId=$now.ProcessId
        ProcessStartUtcTicks=$now.ProcessStartUtcTicks;PairTag=$now.PairTag;BootScope=$now.BootScope;ConsentCurrent=[bool]$okay}
}

function Start-CafeHomeStarterLifecycle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$StarterVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$VerifiedAgentDigest
    )
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return $null}
    try{
        $context=Get-CafeStarterAgentLifecycleContext $StarterVersion $VerifiedAgentDigest
        $cmd=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeStarterAgentLocalProbe',[Management.Automation.CommandTypes]::Function)
        $probe={& $cmd $context}.GetNewClosure()
        return (Start-CafeStarterLifecycleAtRoot $context $probe)
    }catch{return $null}
}
function Complete-CafeHomeStarterQuit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$StarterVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$VerifiedAgentDigest,
        [Parameter(Mandatory)][pscustomobject]$StartupTicket,
        [Parameter(Mandatory)][scriptblock]$ReadTrustedDrainage,
        [switch]$ExplicitKeepRemoteStartArmed
    )
    if(-not $ExplicitKeepRemoteStartArmed -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotRequested'}
    try{
        # Future caller must be the verified compatible agent while it still
        # owns the normal session mutex, after normal worker drain, never a
        # secondary command launcher or backend-supplied callback.
        $context=Get-CafeStarterAgentLifecycleContext $StarterVersion $VerifiedAgentDigest
        $cmd=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeStarterAgentLocalProbe',[Management.Automation.CommandTypes]::Function)
        $probe={& $cmd $context}.GetNewClosure()
        return (Complete-CafeStarterLifecycleAtRoot $context $StartupTicket $probe $ReadTrustedDrainage $true)
    }catch{return 'NotEligible'}
}

Export-ModuleMember -Function Start-CafeHomeStarterLifecycle,Complete-CafeHomeStarterQuit
