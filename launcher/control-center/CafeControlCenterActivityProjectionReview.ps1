function Test-CafeCenterActivityProjection([string]$Action,[string]$Outcome,[string]$Stage){
    # The on-disk record is diagnostic, never authority. Recheck its closed
    # writer projection rather than allowing arbitrary valid column values
    # to combine into a misleading confirmed result.
    switch -CaseSensitive ($Outcome){
        'Confirmed' {return ($Stage -ceq 'Local result' -and $Action -cin @('CoreOpen','OpenCafe','MaintenanceEnable','MaintenanceDisable','PauseAgent','ResumeAgent','StartupEnable','StartupDisable','QuitAgent','RepairCoreShortcut'))}
        'Requested' {return ($Stage -ceq 'Awaiting verification' -and $Action -cin @('CheckAgentUpdate','StartAgent'))}
        'Deferred' {return ($Stage -ceq 'Local safeguard')}
        'Blocked' {return ($Stage -ceq 'Verification or permission')}
        'Failed' {return ($Stage -cin @('Local request','Local result'))}
        'Unconfirmed' {return ($Stage -cin @('Local request','Awaiting verification'))}
        default {return $false}
    }
}
