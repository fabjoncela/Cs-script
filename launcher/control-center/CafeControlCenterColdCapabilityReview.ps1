# Fixed source-only review for closed, fresh capability discovery.
# This is not an authority grant. Every existing action still verifies on click.
function Test-CafeCenterColdOrdinalList($Observed,[string[]]$Expected){
    if($Observed -isnot [array] -or $Observed.Count -ne $Expected.Count){return $false}
    for($i=0;$i -lt $Expected.Count;$i++){
        if($Observed[$i] -isnot [string] -or -not [string]::Equals($Observed[$i],$Expected[$i],[StringComparison]::Ordinal)){return $false}
    }
    return $true
}
function Test-CafeCenterColdRowList($Rows,[string[]]$Expected){
    if($Rows -isnot [array] -or $Rows.Count -ne $Expected.Count){return $false}
    for($i=0;$i -lt $Expected.Count;$i++){
        if(-not $Rows[$i] -or -not $Rows[$i].PSObject.Properties['Id'] -or $Rows[$i].Id -isnot [string] -or
            -not [string]::Equals($Rows[$i].Id,$Expected[$i],[StringComparison]::Ordinal)){return $false}
    }
    return $true
}
function Test-CafeCenterColdHomeCapabilityList($Caps,[switch]$Prefix){
    foreach($allowed in @('Open,Start','Open,Start,Quit,MaintenanceEnable,MaintenanceDisable',
        'Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume',
        'Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume,StartupEnable,StartupDisable',
        'Open,Start,Quit,MaintenanceEnable,MaintenanceDisable,Pause,Resume,StartupEnable,StartupDisable,CheckUpdate')){
        $expected=$allowed.Split(',')
        if($Prefix){$expected=@('Home')+$expected}
        if(Test-CafeCenterColdOrdinalList $Caps $expected){return $true}
    }
    return $false
}
function Get-CafeCenterColdCapabilityReview([string]$Root,$Rows){
    $mode=Get-CafeCenterField (Read-CafeCenterJson (Join-Path $Root 'DeviceSettings.json') 1MB) 'Environment'
    if($mode -ceq 'HomePC'){
        if(-not (Test-CafeCenterColdRowList $Rows @('cafe','agent','controller','starter')) -or $Rows[0].ReasonCode -cnotin @('HomeRuntimeUnverified','HomeRuntimeVerified')){return}
        $trust=Get-CafeCenterBoundHomeTrust $Root
        if(-not $trust){return}
        try{if(Test-CafeCenterColdHomeCapabilityList $trust.Capabilities){
            'Home';$trust.Capabilities
        }}finally{$trust.Held.Dispose()}
    }elseif((Test-CafeCenterColdRowList $Rows @('cafe')) -and $Rows[0].ReasonCode -cin @('CoreEntryVerified','CoreRuntimeVerified')){
        $core=Get-CafeCenterCoreEntryTrust $Root
        if($core){try{'Core'}finally{$core.EntryLease.Dispose();$core.ReceiptLease.Dispose()}}
    }
}
function Test-CafeCenterColdCapabilityReview($Caps,$Rows,[long]$Now){
    if($Caps -isnot [array] -or (-not(Test-CafeCenterColdRowList $Rows @('cafe')) -and -not(Test-CafeCenterColdRowList $Rows @('cafe','agent','controller','starter')))){return $false}
    foreach($row in $Rows){if(-not (Get-CafeCenterStatusFreshness $row $Now)){return $false}}
    if(@($Caps).Count -eq 0){return $true}
    foreach($cap in $Caps){if($cap -isnot [string]){return $false}}
    if(Test-CafeCenterColdOrdinalList $Caps @('Core')){return ((Test-CafeCenterColdRowList $Rows @('cafe')) -and $Rows[0].ReasonCode -cin @('CoreEntryVerified','CoreRuntimeVerified'))}
    return ((Test-CafeCenterColdRowList $Rows @('cafe','agent','controller','starter')) -and $Rows[0].ReasonCode -cin @('HomeRuntimeUnverified','HomeRuntimeVerified') -and (Test-CafeCenterColdHomeCapabilityList $Caps -Prefix))
}
