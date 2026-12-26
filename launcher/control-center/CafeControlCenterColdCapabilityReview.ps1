# Fixed source-only review for closed, fresh capability discovery.
# This is not an authority grant. Every existing action still verifies on click.
function Get-CafeCenterColdCapabilityReview([string]$Root,$Rows){
    $mode=Get-CafeCenterField (Read-CafeCenterJson (Join-Path $Root 'DeviceSettings.json') 1MB) 'Environment'
    if($mode -ceq 'HomePC'){
        if(@($Rows).Count -ne 4 -or ($Rows.Id -join ',') -cne 'cafe,agent,controller,starter' -or $Rows[0].ReasonCode -cnotin @('HomeRuntimeUnverified','HomeRuntimeVerified')){return}
        $trust=Get-CafeCenterBoundHomeTrust $Root
        if(-not $trust){return}
        try{if($trust.Capabilities -and ($trust.Capabilities -join ',') -cin @(
            'Open,Start','Open,Start,Quit,MaintenanceEnable,MaintenanceDisable',
            'Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume',
            'Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume,StartupEnable,StartupDisable',
            'Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume,StartupEnable,StartupDisable,CheckUpdate')){
            'Home';$trust.Capabilities
        }}finally{$trust.Held.Dispose()}
    }elseif(@($Rows).Count -eq 1 -and $Rows[0].Id -ceq 'cafe' -and $Rows[0].ReasonCode -cin @('CoreEntryVerified','CoreRuntimeVerified')){
        $core=Get-CafeCenterCoreEntryTrust $Root
        if($core){try{'Core'}finally{$core.EntryLease.Dispose();$core.ReceiptLease.Dispose()}}
    }
}
function Test-CafeCenterColdCapabilityReview($Caps,$Rows,[long]$Now){
    if(@($Rows).Count -notin @(1,4)){return $false}
    foreach($row in $Rows){if(-not (Get-CafeCenterStatusFreshness $row $Now)){return $false}}
    if(@($Caps).Count -eq 0){return $true}
    foreach($cap in $Caps){if($cap -isnot [string]){return $false}}
    if($Caps[0] -ceq 'Core'){return (@($Caps).Count -eq 1 -and @($Rows).Count -eq 1 -and $Rows[0].Id -ceq 'cafe' -and $Rows[0].ReasonCode -cin @('CoreEntryVerified','CoreRuntimeVerified'))}
    return (@($Rows).Count -eq 4 -and ($Rows.Id -join ',') -ceq 'cafe,agent,controller,starter' -and $Rows[0].ReasonCode -cin @('HomeRuntimeUnverified','HomeRuntimeVerified') -and
        ($Caps -join ',') -cin @(
        'Home,Open,Start','Home,Open,Start,Quit,MaintenanceEnable,MaintenanceDisable',
        'Home,Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume',
        'Home,Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume,StartupEnable,StartupDisable',
        'Home,Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume,StartupEnable,StartupDisable,CheckUpdate'))
}
