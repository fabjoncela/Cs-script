
#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$Nonce)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Assert-OpenCafeShimLocalFile([string]$Path) {
    for($item=$Path;$item;$item=[IO.Path]::GetDirectoryName($item)){
        $flags=[IO.File]::GetAttributes($item)
        if(($flags -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($flags -band [IO.FileAttributes]::Directory) -ne ($item -ine $Path)){throw 'Unsafe managed path.'}
    }
}

try{
    if(-not [Environment]::UserInteractive -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){exit 4}
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\Managed'
    $bootstrap=Join-Path $root 'bootstrap'
    if([IO.Path]::GetFullPath($PSScriptRoot).TrimEnd('\') -ine $bootstrap){exit 4}
    Assert-OpenCafeShimLocalFile $PSCommandPath
    foreach($name in @('CafeManagedOpenCafeHandoff.psm1','CafeManagedDesktop.psm1','CafeManagedMigration.psm1',
                       'CafeManagedCore.psm1','CafeManagedSupervisor.psm1','CafeManagedGitHub.psm1')){
        Assert-OpenCafeShimLocalFile (Join-Path $bootstrap $name)
    }
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$started=$self.StartTime.ToUniversalTime().Ticks;$sessionId=$self.SessionId}finally{$self.Dispose()}
    if($sessionId -eq 0){exit 4}
    Import-Module (Join-Path $bootstrap 'CafeManagedSupervisor.psm1') -DisableNameChecking -ErrorAction Stop
    Import-Module (Join-Path $bootstrap 'CafeManagedOpenCafeHandoff.psm1') -DisableNameChecking -ErrorAction Stop
    $validateFile=${function:Assert-OpenCafeShimLocalFile}
    $isCS2Idle=Get-Command -Name Test-CafeManagedCS2Idle -CommandType Function -ErrorAction Stop
    $result=Invoke-CafeManagedOpenCafeShim -Root $root -Nonce $Nonce -ShimPid $PID -ShimStartedUtcTicks $started -IsParent ({
        param($Offer)
        try{
            $settings=Join-Path ([IO.Path]::GetDirectoryName($root)) 'DeviceSettings.json'
            $pairing=Join-Path ([IO.Path]::GetDirectoryName($root)) 'HomeRemote\Device.json'
            $unpair=Join-Path ([IO.Path]::GetDirectoryName($root)) 'HomeRemote\UnpairPending'
            & $validateFile $settings
            & $validateFile $pairing
            if((Get-Item -LiteralPath $settings).Length -gt 1MB -or (Test-Path -LiteralPath $unpair)){return $false}
            $mode=Get-Content -LiteralPath $settings -Raw | ConvertFrom-Json
            if($mode.Environment -cne 'HomePC' -or -not (& $isCS2Idle)){return $false}
            $row=Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId='+$PID) -OperationTimeoutSec 2 -ErrorAction Stop
            if(-not $row -or $row.ParentProcessId -ne $Offer.agentPid){return $false}
            $parent=[Diagnostics.Process]::GetProcessById([int]$Offer.agentPid)
            try{
                return (-not $parent.HasExited -and $parent.ProcessName -ieq 'powershell' -and
                        $parent.SessionId -eq $sessionId -and $parent.StartTime.ToUniversalTime().Ticks -eq $Offer.agentStarted)
            }finally{$parent.Dispose()}
        }catch{return $false}
    }.GetNewClosure()) -StartVerified {
        param($Command)
        return [Diagnostics.Process]::Start($Command)
    } -WaitForExit {
        param($Process)
        $Process.WaitForExit()
        return $Process.HasExited
    }
    if($result -ceq 'Closed'){exit 0}
    exit 4
}catch{exit 4}
