#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskApply.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -ErrorAction Stop

function Invoke-CafeManagedHomeScheduledRoute {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$AuthenticatedControllerSha256,
        [Parameter(Mandatory)][scriptblock]$InteractiveIdleCheck
    )
    # The checked controller supplies the owner and independent pins from
    # installed authority, never from the command line or a dashboard job.
    $argsVerified=@{
        PairedUserSid=$PairedUserSid;IndependentPublisherPin=$IndependentPublisherPin
        AuthenticatedControllerSha256=$AuthenticatedControllerSha256
    }
    try{
        $first=Get-CafeManagedHomeUpdateTaskStatus @argsVerified
        if($first -cne 'Configured'){return [pscustomobject]@{Status=$first}}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local){return [pscustomobject]@{Status='InvalidLocalProfile'}}
        $root=Join-Path $local 'CafeLauncher\Managed'
        $readConsent=Get-Command Get-CafeManagedHomeUpdateTaskStatus -CommandType Function -ErrorAction Stop
        $idle={
            param($store)
            if($store -ine $root -or (& $readConsent @argsVerified) -cne 'Configured'){return $false}
            $result=& $InteractiveIdleCheck $store
            return ($result -is [bool] -and $result)
        }.GetNewClosure()
        # No cold start: a missing or manually-quit agent is not restarted.
        $lifecycle=New-CafeManagedWindowsLifecycle -Root $root -InteractiveIdleCheck $idle
        return (Invoke-CafeManagedSupervisor -Root $root -Lifecycle $lifecycle -RunTrigger Scheduled)
    }catch{return [pscustomobject]@{Status='TaskNeedsReview'}}
}
Export-ModuleMember -Function Invoke-CafeManagedHomeScheduledRoute
