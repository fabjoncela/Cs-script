#Requires -Version 5.1
# Review-only timing prototype: run the existing actual launcher worker fixture
# unchanged with inert network functions. Never loaded by cafe.bat or the Agent.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$fixture=Join-Path $PSScriptRoot 'Test-CafeStartupProfileRefresh.ps1'
'=== Existing isolated process worker (mock transport) ==='
& $fixture
# The production fixture contains the existing actual Start/Complete worker,
# fixed read/parse helpers, local/cache/revision gates and assertions. These
# narrow adapters substitute transport only inside this test scope.
# They do not accept remote commands or paths; one fixed function block
# originates from the authenticated fixture's extracted production source.
function Start-Job {
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$ScriptBlock,[Parameter(Mandatory)][object[]]$ArgumentList)
    if($ArgumentList.Count -ne 5 -or $ArgumentList[0] -isnot [string] -or
       $ScriptBlock.ToString() -notmatch 'Get-CafeBackendSnapshotData .FabMode.') {throw 'Unexpected fixture job.'}
    $rs=$null;$powershell=$null
    try{
        $rs=[RunspaceFactory]::CreateRunspace()
        $rs.ApartmentState=[Threading.ApartmentState]::MTA
        $rs.ThreadOptions=[Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
        $rs.Open()
        $powershell=[PowerShell]::Create()
        $powershell.Runspace=$rs
        $null=$powershell.AddScript($ScriptBlock.ToString())
        foreach($arg in $ArgumentList){
            if($arg -isnot [string] -and $arg -isnot [int] -and $arg -isnot [long]){throw 'Non scalar fixture argument.'}
            $null=$powershell.AddArgument($arg)
        }
        $handle=$powershell.BeginInvoke()
        $job=[pscustomobject]@{Power=$powershell;Runner=$rs;Handle=$handle;Received=$false}
        $job|Add-Member -MemberType ScriptProperty -Name State -Value {$this.Power.InvocationStateInfo.State.ToString()}
        return $job
    }catch{if($powershell){$powershell.Dispose()};if($rs){$rs.Dispose()};throw}
}
function Receive-Job {
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)]$Job)
    if($Job.Received -or -not $Job.Handle.IsCompleted){throw 'Incomplete or already received fixture job.'}
    $Job.Received=$true
    $result=@($Job.Power.EndInvoke($Job.Handle))
    if($Job.Power.Streams.Error.Count){throw 'Fixture worker failed.'}
    # Keep the process worker's serialized value boundary instead of passing
    # mutable child objects into UI. Only exact single snapshot is accepted by
    # existing Complete-CafeInitialProfileRefresh after its stale-edit checks.
    foreach($item in $result){
        [Management.Automation.PSSerializer]::Deserialize([Management.Automation.PSSerializer]::Serialize($item,12))
    }
}
function Remove-Job {
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)]$Job,[switch]$Force)
    # Fixture-only disposal. Production would require nonblocking bounded
    # cancellation at native UI close; a real synchronous HTTP read may not
    # yield promptly even when BeginStop was requested.
    try{if(-not $Job.Handle.IsCompleted){$null=$Job.Power.BeginStop($null,$null);$Job.Power.Stop()}}
    finally{$Job.Power.Dispose();$Job.Runner.Dispose()}
}
'=== Isolated runspace worker prototype (same mock, same UI gates) ==='
& $fixture
'PASS: comparison ran unchanged real-fixture startup logic under both worker transports. No actual network, app launch, profile apply or production code change.'

# Independent cooperative cancellation witness (mock sleep, not real HTTP).
$rs=[RunspaceFactory]::CreateRunspace();$powershell=$null
try{
    $rs.Open();$powershell=[PowerShell]::Create();$powershell.Runspace=$rs
    $null=$powershell.AddScript('Start-Sleep -Seconds 10; throw "Unexpected late fixture result"')
    $pending=$powershell.BeginInvoke()
    $sw=[Diagnostics.Stopwatch]::StartNew()
    $stop=$powershell.BeginStop($null,$null)
    $dispatchStop=$sw.ElapsedMilliseconds
    $until=[DateTime]::UtcNow.AddSeconds(3)
    while(-not $stop.IsCompleted -and [DateTime]::UtcNow -lt $until){Start-Sleep -Milliseconds 20}
    if(-not $stop.IsCompleted -or -not $pending.IsCompleted){throw 'Mock cancellation was not acknowledged within bound.'}
    $powershell.EndStop($stop)
    if($powershell.InvocationStateInfo.State -ne 'Stopped'){throw 'Expected stopped mock invocation.'}
    Write-Output ('Mock BeginStop returned in '+$dispatchStop+'ms and acknowledged at '+$sw.ElapsedMilliseconds+'ms; no snapshot committed.')
}finally{if($powershell){$powershell.Dispose()};$rs.Dispose()}
