#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
function Test-CafeLegacyStarterBlocksNewSetup([string]$Remote){
    return (& $script:Core {
        param($Remote)
    # A separate explicit retirement leaves the durable Off marker and
    # authentic historical proofs. Never write/delete in that directory.
    try{
        $root=Join-Path $Remote 'StartBroker'
        if(-not (Test-CafeManagedExists $root)){return $false}
        Assert-CafeManagedPath $root -Directory
        $marker=Join-Path $root 'StarterOff'
        if(-not (Test-CafeManagedExists $marker)){return $true}
        $text=[Text.Encoding]::UTF8.GetString((Read-CafeManagedBytes $marker 128))
        if($text -cne 'Disabled locally.'){return $true}
        foreach($relative in @('AgentLifecycle','AgentLifecycle\broker','AgentLifecycle\managed')){
            $dir=Join-Path $root $relative
            if(Test-CafeManagedExists $dir){Assert-CafeManagedPath $dir -Directory}
        }
        foreach($name in @('CafeHomeStartBroker.exe','starter-scoped.json','starter-consent.bin','starter-lifecycle.bin',
            'AgentLifecycle\broker\CafeHomeStartBrokerApproval.psm1','AgentLifecycle\broker\CafeHomeStarterLifecycle.psm1',
            'AgentLifecycle\broker\CafeHomeStarterNative.psm1','AgentLifecycle\managed\CafeManagedCore.psm1',
            'AgentLifecycle\managed\CafeManagedBootstrapProvision.psm1')){
            if(Test-CafeManagedExists (Join-Path $root $name)){return $true}
        }
        return $false
    }catch{return $true}
    } $Remote)
}
Export-ModuleMember -Function Test-CafeLegacyStarterBlocksNewSetup
