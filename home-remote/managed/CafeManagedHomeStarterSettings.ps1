function Open-HomeStarterSettingsClosure {
    param([scriptblock]$VerifiedBootGate)
    # The original pilot's Configure entry deliberately rejects every
    # managed launch. This is a different entry: fixed to the verified
    # GitHub Home desktop and the same independently pinned module inventory.
    $verified=if($VerifiedBootGate){& $VerifiedBootGate}else{Test-CafeGitHubHomeSettingsLaunch}
    if($verified -isnot [bool] -or -not $verified -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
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
        $verified=if($VerifiedBootGate){& $VerifiedBootGate}else{Test-CafeGitHubHomeSettingsLaunch}
        if($verified -isnot [bool] -or -not $verified){return}
        $module=Microsoft.PowerShell.Core\Import-Module (Join-Path $base 'broker\CafeHomeStarterSettingsNative.psm1') -DisableNameChecking -PassThru -Force -ErrorAction Stop
        $accepted=$true
        return @{Module=$module;Leases=$leases}
    }catch{return}
    finally{if(-not $accepted){foreach($hold in $leases){$hold.Dispose()}}}
}

function Enter-CafeManagedStarterMaintenanceAuthority {
    param([string]$PublisherPin,[string]$AgentPin,[hashtable]$ManagedPair,$VerifiedClosure)
    $settings=if($VerifiedClosure){$VerifiedClosure}else{Open-HomeStarterSettingsClosure}
    if(-not $settings){return}
    $leases=$null
    try{
        $claims=& $settings.Module {
            param($publisher,$agent,$managed)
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
                }
                # The pinned provision module initializes CafeBootstrapIdentity
                # on its first Read-Artifact. Keep the proofs held before that
                # verified read, then check every retained handle before use.
                $policy=Read-CafeStarterSettingsPolicy $paths.Root $publisher $actor.Owner $agent
                foreach($proof in $held){
                    if(-not [CafeBootstrapIdentity]::SingleRegular($proof.SafeFileHandle)){return}
                }
                $p=& $script:Boot {param($h) Resolve-Artifact (Join-Path $h 'Device.json') $false} $paths.Home
                $pair=[IO.FileStream]::new($p,'Open','Read','Read')
                $held.Add($pair)
                if(-not [CafeBootstrapIdentity]::SingleRegular($pair.SafeFileHandle)){return}
                $pairTag=if($managed){$managed.PairTag}else{$policy.pairTag}
                if($pairTag -cnotmatch '\A[a-f0-9]{64}\z' -or
                   ($managed -and $managed.Origin -cne $policy.origin) -or
                   (Get-CafeStarterPairTag $paths.Home) -cne $pairTag){return}
                $null=Get-CafeStarterSettingsPairConfig $pair $pairTag $policy.origin
                $stale=$policy.pairTag -cne $pairTag
                if($stale){
                    # Authentic historic owner policy proves *only* which
                    # exact local artifact this owner may retire. It says
                    # nothing about the present pair or remote capability.
                    foreach($name in @('starter-capability.json','starter-capability.sig')){
                        $p=& $script:Boot {param($root,$file) Resolve-Artifact (Join-Path $root $file) $false} $paths.Root $name
                        $proof=[IO.FileStream]::new($p,'Open','Read','Read')
                        $held.Add($proof)
                        if(-not [CafeBootstrapIdentity]::SingleRegular($proof.SafeFileHandle)){return}
                    }
                    $hasExe=Test-CafeStarterSettingsRecordPresence $paths.Root 'CafeHomeStartBroker.exe'
                    if($hasExe){
                        $approvalEntry=Microsoft.PowerShell.Core\Get-Command Open-CafeHomeStartBroker -CommandType Function -ErrorAction Stop
                        $verified=& $approvalEntry.Module {
                            param($r,$pin,$ver)
                            Open-CafeHomeStartBrokerApproval $r $pin $ver
                        } $paths.Root $publisher $policy.version
                        if(-not $verified){return}
                        try{
                            $verified.Lease.Position=0
                            $sha=[Security.Cryptography.SHA256]::Create()
                            try{$digest=[BitConverter]::ToString($sha.ComputeHash($verified.Lease)).Replace('-','').ToLowerInvariant()}
                            finally{$sha.Dispose()}
                            if($digest -cne $policy.starterSha256){return}
                        }finally{$verified.Lease.Dispose()}
                    }else{
                        # An interrupted prior Remove can resume only with a
                        # real durable Off marker and the historic proof.
                        $barrier=& $script:Boot {param($r) return ,(Read-Artifact (Join-Path $r 'StarterOff') 128)} $paths.Root
                        if([Text.Encoding]::UTF8.GetString($barrier) -cne 'Disabled locally.'){return}
                    }
                }else{
                    $binding=Get-CafeStarterVerifiedSettingsBinding $paths $actor $publisher $agent -AllowOff
                    if(-not $binding.ContextVerified -or -not $binding.PrivateServeVerified -or
                       $binding.OwnerSid -cne $actor.Owner -or $binding.PairTag -cne $policy.pairTag){return}
                }
                $keep=$true
                return @{Files=$held.ToArray();Root=$paths.Root;Home=$paths.Home;Boot=$script:Boot;
                    Owner=$actor.Owner;Logon=$actor.Logon;Session=$actor.Session;PairTag=$pairTag;
                    ExePin=$policy.starterSha256;Historical=$stale}
            }finally{if(-not $keep){foreach($file in $held){$file.Dispose()}}}
        } $PublisherPin $AgentPin $ManagedPair
        if($claims -isnot [hashtable]){return}
        $leases=$claims.Files
        if(@($leases).Count -notin @(4,6)){return}
        $keep=$claims
        $keep.Closure=$settings
        $settings=$null
        $leases=$null
        return $keep
    }catch{return}
    finally{
        if($leases){foreach($file in $leases){$file.Dispose()}}
        if($settings){foreach($file in $settings.Leases){$file.Dispose()}}
    }
}

function Invoke-CafeManagedStarterLocalRetirement($OwnerWindow,$Authority,[ValidateSet('Off','Remove')][string]$Choice,$LifecyclePins) {
    $fences=$null
    try{
        if(-not (Test-CafeGitHubHomeSettingsLaunch)){return 'Unavailable'}
        $message=if($Choice -ceq 'Remove'){
            'Remove only the verified Home Starter on this PC? It will be turned off locally first. Cafe, your Home Agent, pairing, and Windows sign-in will stay unchanged.'
        }else{
            'Turn off the verified Home Starter on this PC? Cafe, your Home Agent, pairing, and Windows sign-in will stay unchanged.'
        }
        if($Authority.Historical){$message+=' This Starter belongs to an older pairing. Its old dashboard registration will not be contacted.'}
        if([Windows.Forms.MessageBox]::Show($OwnerWindow,$message,'Home Starter Settings','YesNo','Question','Button2') -ne [Windows.Forms.DialogResult]::Yes){return 'NotApproved'}
        if(-not (Test-CafeGitHubHomeSettingsLaunch)){return 'Unavailable'}
        if($Choice -ceq 'Remove'){Initialize-CafePilotRemovalNative}
        $step=& $Authority.Closure.Module {
            param($scope,$remove)
            $held=[Collections.Generic.List[IO.FileStream]]::new()
            $off=$false;$keep=$false
            try{
                $paths=Get-CafeStarterSettingsPaths
                $actor=Get-CafeStarterCurrentIdentity
                if($paths.Root -ine $scope.Root -or $paths.Home -ine $scope.Home -or $actor.Owner -cne $scope.Owner -or
                   $actor.Logon -cne $scope.Logon -or $actor.Session -ne $scope.Session -or -not (Test-CafeStarterDesktop $actor.Session)){
                    return 'Unavailable'
                }
                $isHome=& $script:Boot {
                    param($h,$encoding)
                    $profile=[IO.Path]::GetDirectoryName($h)
                    $settings=$encoding.GetString((Read-Artifact (Join-Path $profile 'DeviceSettings.json') 1MB))|ConvertFrom-Json
                    return ($settings.Environment -ceq 'HomePC')
                } $paths.Home $script:Utf8
                if(-not $isHome){return 'Unavailable'}
                $gate=Enter-CafeStarterSettingsFence $paths.Root
                if(-not $gate){return 'DeferredBusy'}
                $held.Add($gate)
                if((& $script:Boot {param($h) Test-ArtifactExists (Join-Path $h 'UnpairPending')} $paths.Home) -or
                   (Get-CafeStarterPairTag $paths.Home) -cne $scope.PairTag){return 'Unavailable'}
                $status=Disable-CafeHomeStarterLocal -AuthorizedWindowsOwnerSid $actor.Owner -ExplicitLocalOptOut
                if($status -cne 'LocalOptOutRecorded'){return 'Unavailable'}
                $barrier=& $script:Boot {param($r) return ,(Read-Artifact (Join-Path $r 'StarterOff') 128)} $paths.Root
                if([Text.Encoding]::UTF8.GetString($barrier) -cne 'Disabled locally.'){return 'Unavailable'}
                $off=$true
                if(-not $remove){return 'LocalOffRemoteUnconfirmed'}
                $barrierPath=& $script:Boot {param($r) Resolve-Artifact (Join-Path $r 'StarterOff') $false} $paths.Root
                $held.Add([IO.FileStream]::new($barrierPath,'Open','Read','Read'))
                if(-not [CafeBootstrapIdentity]::SingleRegular($held[$held.Count-1].SafeFileHandle)){return 'LocalOffRemovalIncompleteRemoteUnconfirmed'}
                foreach($leaf in @('starter-loop.lock','starter-lifecycle.lock')){
                    $p=& $script:Boot {param($r,$n) Resolve-Artifact (Join-Path $r $n) $false $true} $paths.Root $leaf
                    try{$f=[IO.FileStream]::new($p,'OpenOrCreate','ReadWrite','None')}
                    catch [IO.IOException]{return 'LocalOffRemovalBusyRemoteUnconfirmed'}
                    $held.Add($f)
                    if(-not [CafeBootstrapIdentity]::SingleRegular($f.SafeFileHandle)){return 'LocalOffRemovalIncompleteRemoteUnconfirmed'}
                }
                $keep=$true
                return @{Fences=$held}
            }catch{if($off){return 'LocalOffRemovalIncompleteRemoteUnconfirmed'};return 'Unavailable'}
            finally{if(-not $keep){for($n=$held.Count-1;$n -ge 0;$n--){$held[$n].Dispose()}}}
        } $Authority ($Choice -ceq 'Remove')
        if($step -is [string]){return $step}
        if($step -isnot [hashtable]){return 'Unavailable'}
        $fences=$step.Fences
        try{
            $delete={param($p,$b) [CafeStarterPilotRemoval]::DeleteExact($p,$b)}
            $result=Invoke-CafePilotRemovalFiles $Authority.Boot $Authority.Root $Authority.ExePin $LifecyclePins $delete
            return ('LocalOff'+$result+'RemoteUnconfirmed')
        }catch{return 'LocalOffRemovalIncompleteRemoteUnconfirmed'}
    }catch{return 'Unavailable'}
    finally{if($fences){for($n=$fences.Count-1;$n -ge 0;$n--){$fences[$n].Dispose()}}}
}

function Get-CafeManagedStarterMaintenanceProbe($Authority,$LifecyclePins) {
    if(-not $Authority){return 'ApprovalUnavailable'}
    if(-not $Authority.Historical){return 'Ready'}
    try{
        # Historic signed proofs survive successful removal by design. They
        # authorize exact local cleanup, not imply an active helper remains.
        $barrier=Read-CafePilotRemovalFile $Authority.Boot (Join-Path $Authority.Root 'StarterOff') 128
        if($null -eq $barrier){return 'HistoricLocalOnly'}
        if([Text.Encoding]::UTF8.GetString($barrier) -cne 'Disabled locally.'){return 'ApprovalUnavailable'}
        $status=Invoke-CafePilotRemovalFiles $Authority.Boot $Authority.Root $Authority.ExePin $LifecyclePins -InspectOnly
        if($status -ceq 'AlreadyRemoved'){return 'HistoricRemovedLocalOnly'}
        if($status -ceq 'RemovalIncomplete'){return 'HistoricOffRemovalPending'}
        return 'ApprovalUnavailable'
    }catch{return 'ApprovalUnavailable'}
}

function Get-CafeManagedStarterMaintenanceView([string]$Probe) {
    switch -CaseSensitive ($Probe){
        'HistoricRemovedLocalOnly' {return @{Off=$false;Remove=$false;Note='The older Home Starter was removed locally. Phone Start Agent is off on this PC. Historical approval files are retained; the old dashboard registration was not contacted. Cafe and your current pairing are unchanged.'}}
        'HistoricOffRemovalPending' {return @{Off=$false;Remove=$true;Note='The older Home Starter is already off locally. Removal is incomplete; retry Remove Home Starter to finish verified local cleanup. Your current Home Agent and pairing are unchanged.'}}
        'HistoricLocalOnly' {return @{Off=$true;Remove=$true;Note='This verified Starter belongs to an older pairing. You can turn it off or remove it on this PC only. Your current Home Agent and pairing are not changed.'}}
        'Ready' {return @{Off=$true;Remove=$true;Note='These controls affect only the optional Home Starter on this PC. Your current Home Agent, pairing, and Windows sign-in stay unchanged.'}}
        default {return @{Off=$false;Remove=$false;Note='The installed Starter or this Managed Home pairing could not be verified. No changes were made.'}}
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
        $legacy.Position=0
        $reader=[IO.StreamReader]::new($legacy,[Text.UTF8Encoding]::new($false,$true),$false,4096,$true)
        try{$source=$reader.ReadToEnd()}finally{$reader.Dispose()}
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
        if($errors.Count){return 'ApprovalUnavailable'}
        foreach($name in @('Test-HomeManagedSafeItem','Get-HomeManagedFileDigest','Get-HomeManagedSetupPublisherPin',
                           'Get-HomeStarterPinnedModuleSet','Get-HomeStarterSettingsClosurePins')){
            $match=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name},$false))
            if($match.Count -ne 1){return 'ApprovalUnavailable'}
            . ([scriptblock]::Create($match[0].Extent.Text))
        }
        if(-not (Initialize-CafeHomeStarterPilotWindowsSecurity)){return 'ApprovalUnavailable'}
        $publisher=Get-HomeManagedSetupPublisherPin
        $pairContext=Get-CafeGitHubHomeSettingsPair
        if($pairContext -isnot [hashtable]){return 'ApprovalUnavailable'}
        $authority=Enter-CafeManagedStarterMaintenanceAuthority $publisher $hash $pairContext
        if(-not $authority){return 'ApprovalUnavailable'}
        $pins=Get-HomeStarterPinnedModuleSet
        $probe=Get-CafeManagedStarterMaintenanceProbe $authority $pins
        if($Choice -ceq 'Probe'){return $probe}
        if($probe -ceq 'HistoricRemovedLocalOnly'){return 'LocalOffAlreadyRemovedRemoteUnconfirmed'}
        if($probe -ceq 'HistoricOffRemovalPending' -and $Choice -ceq 'Off'){return 'LocalOffRemoteUnconfirmed'}
        if($probe -ceq 'ApprovalUnavailable'){return 'ApprovalUnavailable'}
        return (Invoke-CafeManagedStarterLocalRetirement $OwnerWindow $authority $Choice $pins)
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
        $probe=Invoke-CafeManagedHomeStarterMaintenance $form Probe
        $initial=Get-CafeManagedStarterMaintenanceView $probe
        $off.Enabled=$initial.Off
        $remove.Enabled=$initial.Remove
        $note.Text=$initial.Note
        $onAction={
            param($choice)
            $result=Invoke-CafeManagedHomeStarterMaintenance $form $choice
            if($result -ceq 'ApprovalUnavailable'){
                $note.Text='No changes made. The Starter files or current Managed Home pairing could not be verified.'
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
