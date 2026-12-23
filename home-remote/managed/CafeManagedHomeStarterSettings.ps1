function Open-HomeStarterSettingsClosure {
    # The original pilot's Configure entry deliberately rejects every
    # managed launch. This is a different entry: fixed to the verified
    # GitHub Home desktop and the same independently pinned module inventory.
    if(-not (Test-CafeGitHubHomeSettingsLaunch) -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
       $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return}
    $leases=[Collections.Generic.List[IO.FileStream]]::new()
    $accepted=$false
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return}
        $base=Join-Path $local 'CafeLauncher\HomeRemote\StartBroker\Settings'
        $pins=Get-HomeStarterSettingsClosurePins
        if($pins.Count -ne 10){return}
        foreach($name in $pins.Keys){
            $path=Join-Path $base $name
            if(-not (Test-HomeManagedSafeItem $path)){return}
            $file=[IO.FileStream]::new($path,'Open','Read','Read')
            $leases.Add($file)
            if($file.Length -lt 1 -or $file.Length -gt 256KB -or
               (Get-HomeManagedFileDigest $path -CanonicalBootstrap) -cne $pins[$name]){return}
        }
        if(-not (Test-CafeGitHubHomeSettingsLaunch)){return}
        $module=Microsoft.PowerShell.Core\Import-Module (Join-Path $base 'broker\CafeHomeStarterSettingsNative.psm1') -DisableNameChecking -PassThru -Force -ErrorAction Stop
        $accepted=$true
        return @{Module=$module;Leases=$leases}
    }catch{return}
    finally{if(-not $accepted){foreach($hold in $leases){$hold.Dispose()}}}
}

function Enter-CafeManagedStarterMaintenanceAuthority {
    param([string]$PublisherPin,[string]$AgentPin)
    $settings=Open-HomeStarterSettingsClosure
    if(-not $settings){return}
    $leases=$null
    try{
        $leases=& $settings.Module {
            param($publisher,$agent)
            $held=[Collections.Generic.List[IO.FileStream]]::new()
            $keep=$false
            try{
                $paths=Get-CafeStarterSettingsPaths
                $actor=Get-CafeStarterCurrentIdentity
                if(-not (Test-CafeStarterDesktop $actor.Session) -or
                   (& $script:Boot {param($h) Test-ArtifactExists (Join-Path $h 'UnpairPending')} $paths.Home)){return}
                foreach($name in @('starter-publisher.xml','starter-settings.json','starter-settings.sig')){
                    $p=& $script:Boot {param($root,$file) Resolve-Artifact (Join-Path $root $file) $false} $paths.Root $name
                    $proof=[IO.FileStream]::new($p,'Open','Read','Read')
                    $held.Add($proof)
                    if(-not [CafeBootstrapIdentity]::SingleRegular($proof.SafeFileHandle)){return}
                }
                $policy=Read-CafeStarterSettingsPolicy $paths.Root $publisher $actor.Owner $agent
                $p=& $script:Boot {param($h) Resolve-Artifact (Join-Path $h 'Device.json') $false} $paths.Home
                $pair=[IO.FileStream]::new($p,'Open','Read','Read')
                $held.Add($pair)
                if(-not [CafeBootstrapIdentity]::SingleRegular($pair.SafeFileHandle) -or
                   (Get-CafeStarterPairTag $paths.Home) -cne $policy.pairTag){return}
                $null=Get-CafeStarterSettingsPairConfig $pair $policy.pairTag $policy.origin
                # The managed release and legacy starter proof have different
                # trust purposes. Neither may be repinned from the other.
                $binding=Get-CafeStarterVerifiedSettingsBinding $paths $actor $publisher $agent -AllowOff
                if(-not $binding.ContextVerified -or -not $binding.PrivateServeVerified -or
                   $binding.OwnerSid -cne $actor.Owner -or $binding.PairTag -cne $policy.pairTag){return}
                $keep=$true
                return ,$held.ToArray()
            }finally{if(-not $keep){foreach($file in $held){$file.Dispose()}}}
        } $PublisherPin $AgentPin
        if(@($leases).Count -ne 4){return}
        $keep=@{Files=$leases;Closure=$settings}
        $settings=$null
        $leases=$null
        return $keep
    }catch{return}
    finally{
        if($leases){foreach($file in $leases){$file.Dispose()}}
        if($settings){foreach($file in $settings.Leases){$file.Dispose()}}
    }
}

function Invoke-CafeManagedHomeStarterMaintenance($OwnerWindow,[ValidateSet('Probe','Off','Remove')][string]$Choice) {
    $legacy=$null
    $authority=$null
    try{
        if(-not (Test-CafeGitHubHomeSettingsLaunch)){return 'Unavailable'}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'Unavailable'}
        $hash=Get-CafeHomeStarterPilotPackageHash
        $path=Join-Path $local ('CafeLauncher\HomeRemote\HomeRemote-'+$hash+'.ps1')
        if(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($path))).DriveType -ne [IO.DriveType]::Fixed){return 'ApprovalUnavailable'}
        for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){return 'ApprovalUnavailable'}
        }
        $legacy=[IO.FileStream]::new($path,'Open','Read','Read')
        if($legacy.Length -lt 1 -or $legacy.Length -gt 1MB){return 'ApprovalUnavailable'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($legacy)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($actual -cne $hash){return 'ApprovalUnavailable'}
        $PackageHash=$hash
        $legacy.Position=0
        $reader=[IO.StreamReader]::new($legacy,[Text.UTF8Encoding]::new($false,$true),$false,4096,$true)
        try{$source=$reader.ReadToEnd()}finally{$reader.Dispose()}
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
        if($errors.Count){return 'ApprovalUnavailable'}
        foreach($name in @('Test-HomeManagedSafeItem','Get-HomeManagedFileDigest','Get-HomeManagedSetupPublisherPin',
                           'Get-HomeStarterPinnedModuleSet','Get-HomeStarterSettingsClosurePins',
                           'Invoke-HomeStarterSettingsChoiceFromWindow')){
            $match=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name},$false))
            if($match.Count -ne 1){return 'ApprovalUnavailable'}
            . ([scriptblock]::Create($match[0].Extent.Text))
        }
        if(-not (Initialize-CafeHomeStarterPilotWindowsSecurity)){return 'ApprovalUnavailable'}
        $publisher=Get-HomeManagedSetupPublisherPin
        $authority=Enter-CafeManagedStarterMaintenanceAuthority $publisher $hash
        if(-not $authority){return 'ApprovalUnavailable'}
        if($Choice -ceq 'Probe'){return 'Ready'}
        if(-not (Test-CafeGitHubHomeSettingsLaunch)){return 'Unavailable'}
        if($Choice -ceq 'Off'){
            return (Invoke-HomeStarterSettingsChoiceFromWindow 'Disable' $OwnerWindow)
        }
        if($Choice -ceq 'Remove'){
            return (Invoke-CafePilotStarterRemoval $OwnerWindow $publisher $hash (Get-HomeStarterPinnedModuleSet))
        }
        return 'Unavailable'
    }catch{return 'ApprovalUnavailable'}
    finally{
        if($authority){
            try{foreach($file in $authority.Files){$file.Dispose()}}finally{foreach($lease in $authority.Closure.Leases){$lease.Dispose()}}
        }
        if($legacy){$legacy.Dispose()}
    }
}

function Show-CafeManagedHomeStarterSettings($Parent) {
    if(-not (Test-CafeGitHubHomeSettingsLaunch)){return}
    $form=[Windows.Forms.Form]::new()
    try{
        $form.Text='Home Starter Settings'
        $form.StartPosition='CenterParent'
        $form.ClientSize=[Drawing.Size]::new(540,166)
        $note=[Windows.Forms.Label]::new()
        $note.SetBounds(16,66,508,84)
        $off=[Windows.Forms.Button]::new()
        $off.Text='Turn off phone Start Agent'
        $off.SetBounds(16,16,244,36)
        $remove=[Windows.Forms.Button]::new()
        $remove.Text='Remove Home Starter'
        $remove.SetBounds(264,16,260,36)
        $form.Controls.AddRange(@($off,$remove,$note))
        $ready=(Invoke-CafeManagedHomeStarterMaintenance $form Probe) -ceq 'Ready'
        $off.Enabled=$ready
        $remove.Enabled=$ready
        $note.Text=if($ready){'These controls affect only the optional Home Starter. Cafe, your Home Agent, pairing, and Windows sign-in stay unchanged.'}
            else{'The installed Starter could not be verified for this Windows account and current pairing. No changes were made.'}
        $onAction={
            param($choice)
            $result=Invoke-CafeManagedHomeStarterMaintenance $form $choice
            if($result -ceq 'ApprovalUnavailable'){
                $note.Text='No changes made. This Starter approval is unavailable or no longer matches the current pairing.'
                $off.Enabled=$false
                $remove.Enabled=$false
            }else{
                $note.Text=Get-CafePilotRemovalStatusText $result
                if($result -clike 'LocalOff*'){$off.Enabled=$false}
                if($result -cmatch '\ALocalOff(?:Removed|AlreadyRemoved)'){$remove.Enabled=$false}
            }
        }
        $off.Add_Click({ & $onAction Off })
        $remove.Add_Click({ & $onAction Remove })
        $null=$form.ShowDialog($Parent)
    }finally{$form.Dispose()}
}
