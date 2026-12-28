#Requires -Version 5.1
# Disposable Windows fixture only: no installed profile, live task, process,
# pairing, dashboard request or UI is opened. The real removal file transaction
# and native handle-based deletion are extracted, never the host entry point.
# Optional Linux-only sequence mode uses a disposable byte-compare adapter;
# it does not certify Windows file identities, sharing, or reparse handling.
param([switch]$PortableSequenceOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert-True([bool]$Value,[string]$Message){if(-not $Value){throw $Message}}
function Assert-Rejected([scriptblock]$Call,[string]$Message){
    $rejected=$false
    try{$null=& $Call}catch{$rejected=$true}
    Assert-True $rejected $Message
}
$hostPath=Join-Path $PSScriptRoot 'Open-CafeHomeStarterPilotSettings.ps1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($hostPath,[ref]$tokens,[ref]$errors)
Assert-True ($errors.Count -eq 0) 'Actual pilot Settings host must parse.'
foreach($name in @('Initialize-CafePilotRemovalNative','Read-CafePilotRemovalFile','Invoke-CafePilotRemovalFiles','Get-CafePilotRemovalStatusText')){
    $fn=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    Assert-True ($fn.Count -eq 1) ('Missing actual removal function: '+$name)
    . ([scriptblock]::Create($fn[0].Extent.Text))
}
$ui=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Open-CafeHomeStarterPilotControl'},$true))[0].Extent.Text
$coordinator=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-CafePilotStarterRemoval'},$true))[0].Extent.Text
$authority=$coordinator.IndexOf('Test-CafePilotRemovalAuthority')
$confirm=$coordinator.IndexOf("'YesNo','Question','Button2'")
$off=$coordinator.IndexOf("Invoke-HomeStarterSettingsChoiceFromWindow 'Disable'")
$gate=$coordinator.IndexOf('Enter-CafeStarterSettingsFence')
$erase=$coordinator.IndexOf('$result=Invoke-CafePilotRemovalFiles')
Assert-True ($authority -ge 0 -and $confirm -gt $authority -and $off -gt $confirm -and $gate -gt $off -and $erase -gt $gate) 'Signed authority, local confirmation and Off must precede deletion.'
Assert-True ($ui.Contains("Text='Remove Home Starter'") -and $ui.Contains('Turn off phone Start Agent') -and
    $ui.Contains('Test-CafePilotRemovalAuthority')) 'The pilot UI must place Remove beside the existing local Off choice.'
Assert-True ($coordinator.Contains('starter-loop.lock') -and $coordinator.Contains('starter-lifecycle.lock') -and
    $coordinator.Contains('Get-CafeStarterSettingsPairConfig') -and $coordinator.Contains('Read-CafeStarterSettingsPolicy')) 'The production path must hold the existing locks and signed pair authority.'
Assert-True (-not ($coordinator -match 'Stop-Process|Unregister-ScheduledTask|Remove-Item|Disable-HomeRemote|OpenFullPairSecret')) 'The removal coordinator must not kill, unpair, delete recursively or touch startup.'
Assert-True ((Get-CafePilotRemovalStatusText 'LocalOffRemovalBusyRevoked') -match 'incomplete') 'A busy removal must not claim complete success.'
Assert-True ((Get-CafePilotRemovalStatusText 'LocalOffRemovedRemoteUnconfirmed') -match 'not confirmed') 'Remote uncertainty must remain visible.'

# The unchanged signed pilot agent must interpret the retained Off barrier
# as no Starter lifecycle, allowing the normal tray startup path to continue.
$pilotPath=Join-Path $PSScriptRoot 'pilot-agent\HomeRemote.ps1'
$pilotAst=[Management.Automation.Language.Parser]::ParseFile($pilotPath,[ref]$tokens,[ref]$errors)
Assert-True ($errors.Count -eq 0) 'Frozen pilot agent must parse.'
$lifecycle=@($pilotAst.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Open-HomeStarterLifecycleBinding'},$true))
Assert-True ($lifecycle.Count -eq 1) 'Frozen agent lifecycle opener missing.'
. ([scriptblock]::Create($lifecycle[0].Extent.Text))

if($PortableSequenceOnly){
    if($PSVersionTable.PSEdition -cne 'Core' -or $env:OS -ceq 'Windows_NT'){throw 'Portable mode is only for a non-Windows PowerShell Core fixture.'}
    # The checked production C# is compiled, but not invoked on Linux.
    Add-Type -TypeDefinition @'
using Microsoft.Win32.SafeHandles;
public static class CafeBootstrapIdentity {
    public static bool SingleRegular(SafeFileHandle handle) { return !handle.IsInvalid && !handle.IsClosed; }
}
'@
    $boot=New-Module -ScriptBlock {
        function Test-ArtifactExists([string]$Path){return (Test-Path -LiteralPath $Path)}
        function Resolve-Artifact([string]$Path,[bool]$Directory){
            $resolved=[IO.Path]::GetFullPath($Path)
            $attr=[IO.File]::GetAttributes($resolved)
            if(($attr -band [IO.FileAttributes]::ReparsePoint) -or
                [bool]($attr -band [IO.FileAttributes]::Directory) -ne $Directory){throw 'Unexpected portable fixture item.'}
            return $resolved
        }
        function Get-ArtifactHash([byte[]]$Bytes){
            $sha=[Security.Cryptography.SHA256]::Create()
            try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
            finally{$sha.Dispose()}
        }
        function Read-Artifact([string]$Path,[int]$Limit){
            $bytes=[IO.File]::ReadAllBytes($Path)
            if($bytes.Length -gt $Limit){throw 'Fixture limit.'}
            return ,$bytes
        }
    }
    $delete={
        param([string]$p,[byte[]]$b)
        if([Convert]::ToBase64String([IO.File]::ReadAllBytes($p)) -cne [Convert]::ToBase64String($b)){return $false}
        [IO.File]::Delete($p)
        return $true
    }
}else{
    $boot=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
    $delete={param($p,$b) [CafeStarterPilotRemoval]::DeleteExact($p,$b)}
}
Initialize-CafePilotRemovalNative
$utf8=[Text.UTF8Encoding]::new($false)
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([char[]]@('/','\'))
$name='CafeStarterRemoveFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $parent $name
$null=[IO.Directory]::CreateDirectory($fixture)
$exePin=& $boot {param($b) Get-ArtifactHash $b} ($utf8.GetBytes('inert executable fixture'))
$paths=@('broker\CafeHomeStartBrokerApproval.psm1','broker\CafeHomeStarterLifecycle.psm1','broker\CafeHomeStarterNative.psm1',
    'managed\CafeManagedCore.psm1','managed\CafeManagedBootstrapProvision.psm1')
$modulePin=& $boot {param($b) Get-ArtifactHash $b} ($utf8.GetBytes('inert module fixture'))
$pins=@(foreach($path in $paths){@{Path=$path;Sha256=$modulePin}})
$used=('a'*64)+'.used'
$emptyUsed=('b'*64)+'.used'
$removeNames=@('CafeHomeStartBroker.exe','starter-consent.bin','starter-scoped.json','starter-lifecycle.bin',
    ('UsedRequests\'+$used),('UsedRequests\'+$emptyUsed))+@($paths|ForEach-Object {'AgentLifecycle\'+$_})
$keepNames=@('StarterOff','starter-settings.lock','starter-loop.lock','starter-lifecycle.lock','starter-publisher.xml',
    'starter-settings.json','starter-settings.sig','starter-capability.json','starter-capability.sig',
    'Settings\broker\retained.psm1','UsedRequests\foreign.txt','foreign.txt')
function Write-Fixture([string]$Relative,[string]$Text){
    $file=Join-Path $fixture $Relative
    $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
    [IO.File]::WriteAllText($file,$Text,$utf8)
}
function New-RemovalFixture([int]$Id){
    $prefix="case-$Id"
    $broker=Join-Path $fixture ($prefix+'\HomeRemote\StartBroker')
    foreach($item in $removeNames){
        $text=if($item -ceq 'CafeHomeStartBroker.exe'){'inert executable fixture'}
           elseif($item.StartsWith('AgentLifecycle\')){'inert module fixture'}
           elseif($item -ceq ('UsedRequests\'+$used)){'consumed'}
           elseif($item -ceq ('UsedRequests\'+$emptyUsed)){''}else{'inert protected state'}
        Write-Fixture ($prefix+'\HomeRemote\StartBroker\'+$item) $text
    }
    foreach($item in $keepNames){
        $text=if($item -ceq 'StarterOff'){'Disabled locally.'}else{'untouched control or foreign file'}
        Write-Fixture ($prefix+'\HomeRemote\StartBroker\'+$item) $text
    }
    foreach($item in @('cafe.bat','normal-sign-in-task.xml','HomeRemote\Device.json','HomeRemote\HomeRemote.ps1',
        'HomeRemote\HomeRemote-legacy.ps1','HomeRemote\HomeRemote-pilot.ps1','HomeRemote\starter-pilot-provision.json')){
        Write-Fixture ($prefix+'\'+$item) ('preserve '+$item)
    }
    # Initializes the existing bootstrap's native identity helper from a
    # disposable ordinary file; no live Windows paths are involved.
    $null=& $boot {param($p) Read-Artifact $p 128} (Join-Path $broker 'StarterOff')
    return $broker
}
function Assert-Preserved([string]$Broker){
    foreach($item in $keepNames){
        $text=if($item -ceq 'StarterOff'){'Disabled locally.'}else{'untouched control or foreign file'}
        Assert-True ([IO.File]::ReadAllText((Join-Path $Broker $item)) -ceq $text) ('Changed retained file: '+$item)
    }
    $base=[IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($Broker))
    foreach($item in @('cafe.bat','normal-sign-in-task.xml','HomeRemote\Device.json','HomeRemote\HomeRemote.ps1',
        'HomeRemote\HomeRemote-legacy.ps1','HomeRemote\HomeRemote-pilot.ps1','HomeRemote\starter-pilot-provision.json')){
        Assert-True ([IO.File]::ReadAllText((Join-Path $base $item)) -ceq ('preserve '+$item)) ('Changed non-Starter file: '+$item)
    }
}
try{
    # The reopened Settings probe shares the exact inventory but must be a
    # read-only operation, never a hidden removal callback.
    $inspection=New-RemovalFixture 99
    Assert-True ((Invoke-CafePilotRemovalFiles $boot $inspection $exePin $pins -InspectOnly) -ceq 'RemovalIncomplete') 'Read-only probe missed owned residue.'
    Assert-Rejected {Invoke-CafePilotRemovalFiles $boot $inspection $exePin $pins $delete -InspectOnly} 'Read-only probe accepted a deletion callback.'
    foreach($item in $removeNames){Assert-True ([IO.File]::Exists((Join-Path $inspection $item))) 'Read-only probe deleted a file.'}
    Assert-Preserved $inspection
    Assert-True ((Invoke-CafePilotRemovalFiles $boot $inspection $exePin $pins $delete) -ceq 'Removed') 'Fixture retirement failed.'
    Assert-True ((Invoke-CafePilotRemovalFiles $boot $inspection $exePin $pins -InspectOnly) -ceq 'AlreadyRemoved') 'Read-only probe failed to recognize completed retirement.'
    Assert-Preserved $inspection
    # Lose the acknowledgment after each possible successful native deletion.
    # Each retry must reconcile absence, remove only the remainder and become
    # idempotent. Include an already-empty consumed request receipt.
    for($cut=1;$cut -le $removeNames.Count;$cut++){
        $broker=New-RemovalFixture $cut
        $state=@{Count=0;Cut=$cut}
        $interrupt={
            param($p,$b)
            if(-not (& $delete $p $b)){throw 'Fixture delete failed.'}
            $state.Count++
            if($state.Count -eq $state.Cut){throw 'Simulated interrupted operation after deletion.'}
            return $true
        }.GetNewClosure()
        Assert-Rejected {Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $interrupt} 'Expected lost acknowledgement.'
        Assert-True ($state.Count -eq $cut) 'The interruption must occur at the chosen deletion.'
        Assert-Preserved $broker
        $remaining=Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete
        Assert-True ($remaining -cin @('Removed','AlreadyRemoved')) 'Interrupted deletion did not converge.'
        foreach($item in $removeNames){Assert-True (-not [IO.File]::Exists((Join-Path $broker $item))) ('Owned file remains: '+$item)}
        Assert-True ((Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete) -ceq 'AlreadyRemoved') 'Repeated removal must be a no-op.'
        $root=[IO.Path]::GetDirectoryName($broker)
        Assert-True ((Open-HomeStarterLifecycleBinding).Status -ceq 'Absent') 'Unchanged agent must continue without Starter lifecycle after removal.'
        Assert-Preserved $broker
    }
    $broker=New-RemovalFixture 100
    [IO.File]::Delete((Join-Path $broker 'StarterOff'))
    Assert-Rejected {Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete} 'No deletion is allowed before Off.'
    foreach($item in $removeNames){Assert-True ([IO.File]::Exists((Join-Path $broker $item))) 'Missing Off changed an owned file.'}

    $broker=New-RemovalFixture 101
    [IO.File]::WriteAllText((Join-Path $broker 'CafeHomeStartBroker.exe'),'changed bytes')
    Assert-Rejected {Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete} 'A changed executable must not be erased.'
    foreach($item in $removeNames){Assert-True ([IO.File]::Exists((Join-Path $broker $item))) 'Tamper must be rejected before deletion.'}

    # A callback reporting failure without deleting the file must not
    # advance cleanup; retry uses the original exact byte inventory.
    $broker=New-RemovalFixture 105
    Assert-True ((Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins {param($p,$b) return $false}) -ceq 'RemovalIncomplete') 'Unacknowledged, still-present file must stop cleanup.'
    foreach($item in $removeNames){Assert-True ([IO.File]::Exists((Join-Path $broker $item))) 'Unsuccessful first delete changed other files.'}
    Assert-Preserved $broker
    Assert-True ((Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete) -ceq 'Removed') 'Failed deletion did not converge on retry.'

    if($PortableSequenceOnly){
        'PASS (portable sequence only): actual removal inventory/sequence; all 11 interruption points, repeated removal, missing Off, modified pinned bytes, failed delete and normal-component preservation. Native Windows tests not run.'
        return
    }

    $broker=New-RemovalFixture 102
    $hold=[IO.FileStream]::new((Join-Path $broker 'CafeHomeStartBroker.exe'),'Open','Read','Read')
    try{
        Assert-True ((Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete) -ceq 'RemovalIncomplete') 'A held file must defer rather than force deletion.'
        Assert-Preserved $broker
    }finally{$hold.Dispose()}
    Assert-True ((Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete) -ceq 'Removed') 'Released file was not removable on retry.'

    $broker=New-RemovalFixture 103
    $statePath=Join-Path $broker 'starter-consent.bin'
    [IO.File]::Delete($statePath)
    $outside=Join-Path $fixture 'foreign-hardlink-target'
    [IO.File]::WriteAllText($outside,'foreign hardlink target')
    $null=New-Item -ItemType HardLink -Path $statePath -Target $outside
    Assert-Rejected {Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete} 'A hard-linked candidate must be refused before any deletion.'
    Assert-True ([IO.File]::ReadAllText($outside) -ceq 'foreign hardlink target') 'Hard-link target was changed.'
    Assert-Preserved $broker
    [IO.File]::Delete($statePath)

    $broker=New-RemovalFixture 104
    $ledger=Join-Path $broker 'UsedRequests'
    $moved=Join-Path $fixture 'foreign-ledger'
    [IO.Directory]::Move($ledger,$moved)
    $null=New-Item -ItemType Junction -Path $ledger -Target $moved
    try{
        Assert-Rejected {Invoke-CafePilotRemovalFiles $boot $broker $exePin $pins $delete} 'Redirected ledger must not be traversed.'
        Assert-True ([IO.File]::Exists((Join-Path $moved $used))) 'Redirected ledger target was changed.'
        Assert-True ([IO.File]::Exists((Join-Path $broker 'CafeHomeStartBroker.exe'))) 'Redirected ledger must fail before deleting files.'
    }finally{[IO.Directory]::Delete($ledger,$false)}
    'PASS: native Starter file deletion, every interrupted deletion and repeat, missing Off, pinned bytes, busy file, hard link, redirected ledger and preserved normal components. No live Cafe or task touched.'
}finally{
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd([char[]]@('/','\')) -ieq $parent -and $item.Name -ceq $name -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
