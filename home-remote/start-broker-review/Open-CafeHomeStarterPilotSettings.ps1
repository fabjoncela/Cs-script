#Requires -Version 5.1
# Separately authenticated private-pilot UI source. The stock BAT, ordinary
# update/install paths, and the dashboard cannot invoke this host.
[CmdletBinding()]
param([ValidateSet('Enable','Disable')][string]$Choice,[switch]$IndependentlyReviewed)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Get-CafeHomeStarterPilotPackageHash {
    return '15da56539c9d655946ed15b59358b16017a1b7678c3ae91330e3122a84594a9f'
}

function Initialize-CafeHomeStarterPilotWindowsSecurity {
    # The pinned Settings closure opens the existing DPAPI pairing through
    # ConvertTo-SecureString. A fresh Windows UI host must not depend on
    # module autoloading or a module found on the user's PSModulePath.
    if($PSVersionTable.PSEdition -cne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or
       $PSVersionTable.PSVersion.Minor -ne 1){return $false}
    $systemPs=[IO.Path]::Combine([Environment]::SystemDirectory,'WindowsPowerShell\v1.0')
    if($PSHOME -ine $systemPs){return $false}
    $manifest=[IO.Path]::Combine($systemPs,'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1')
    try{
        # Global within this Windows PowerShell host, reachable by the nested
        # verified modules after this initialization function returns.
        $null=Microsoft.PowerShell.Core\Import-Module -Name $manifest -Global -ErrorAction Stop
        $command=Microsoft.PowerShell.Core\Get-Command -Name 'ConvertTo-SecureString' -ListImported -ErrorAction Stop
        return ($command.CommandType -eq [Management.Automation.CommandTypes]::Cmdlet -and $command.Module.Path -ieq $manifest)
    }catch{return $false}
}

function Open-CafeHomeStarterPilotControl([string]$RequestedChoice,$OwnerWindow) {
    $held=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'NotEligible'}
        $root=Join-Path $local 'CafeLauncher\HomeRemote'
        $PackageHash=Get-CafeHomeStarterPilotPackageHash
        $path=Join-Path $root ('HomeRemote-'+$PackageHash+'.ps1')
        if(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($path))).DriveType -ne [IO.DriveType]::Fixed){return 'Unavailable'}
        for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){return 'Unavailable'}
        }
        $held=[IO.FileStream]::new($path,'Open','Read','Read')
        if($held.Length -lt 1 -or $held.Length -gt 1MB){return 'Unavailable'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($actual -cne $PackageHash){return 'Unavailable'}
        $held.Position=0
        $reader=[IO.StreamReader]::new($held,[Text.UTF8Encoding]::new($false,$true),$false,4096,$true)
        try{$source=$reader.ReadToEnd()}finally{$reader.Dispose()}
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
        if($errors.Count){return 'Unavailable'}
        $names=@('Test-HomeManagedSafeItem','Get-HomeManagedFileDigest','Get-HomeManagedSetupPublisherPin',
                 'Get-HomeStarterSettingsClosurePins','Open-HomeStarterSettingsClosure','Get-HomeStarterSettingsOffer',
                 'Invoke-HomeStarterSettingsChoiceFromWindow')
        foreach($name in $names){
            $match=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name},$false))
            if($match.Count -ne 1){return 'Unavailable'}
            # Only fixed leaf definitions from the independently pinned agent.
            # Never run its Configure body, Start agent handler, or ordinary updater.
            . ([ScriptBlock]::Create($match[0].Extent.Text))
        }
        if(-not (Initialize-CafeHomeStarterPilotWindowsSecurity)){return 'Unavailable'}
        $offer=Get-HomeStarterSettingsOffer
        if(($RequestedChoice -ceq 'Enable' -and $offer -ceq 'CanRequestOptIn') -or
           ($RequestedChoice -ceq 'Disable' -and $offer -ceq 'CanDisableLocally')){
            return (Invoke-HomeStarterSettingsChoiceFromWindow $RequestedChoice $OwnerWindow)
        }
        return 'Unavailable'
    }catch{return 'Unavailable'}
    finally{if($held){$held.Dispose()}}
}

# This switch records that the separate provisioner verified the reviewed host
# and staged bundle. It cannot replace signed local policy, native readiness
# checks, or the default-No consent dialog owned by the pinned Settings closure.
if(-not $IndependentlyReviewed -or $Choice -cnotin @('Enable','Disable') -or
   $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
   $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1' -or -not [Environment]::UserInteractive -or
   [Threading.Thread]::CurrentThread.ApartmentState -ne [Threading.ApartmentState]::STA){return 'NotEligible'}
$ownerWindow=$null
try{
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    $ownerWindow=New-Object Windows.Forms.Form
    $ownerWindow.Text='Cafe Home Starter pilot'
    $ownerWindow.TopMost=$true
    return (Open-CafeHomeStarterPilotControl $Choice $ownerWindow)
}catch{return 'Unavailable'}
finally{if($ownerWindow){$ownerWindow.Dispose()}}
