#Requires -Version 5.1
# Only the already-verified Configure host may import this pinned closure.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Boot=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Core=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedCore.psm1') -DisableNameChecking -PassThru
$script:Runtime=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerIteration.psm1') -DisableNameChecking -PassThru
foreach($name in @('CafeHomeStarterNative','CafeHomeStartBrokerApproval','CafeHomeStartBrokerLocalConsent',
    'CafeHomeStartBrokerEnrollment','CafeHomeStarterSettingsSequence')){
    Import-Module (Join-Path $PSScriptRoot ($name+'.psm1')) -DisableNameChecking -ErrorAction Stop
}
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Read-CafeStarterSettingsPolicy([string]$Root,[string]$PublisherPin,[string]$Owner,[string]$AgentHash) {
    $bytes=& $script:Boot {
        param($r,$pin)
        $keyBytes=Read-Artifact (Join-Path $r 'starter-publisher.xml') 8192
        if((Get-ArtifactHash $keyBytes) -cne $pin){throw 'Unapproved Home Starter Settings publisher.'}
        $policy=Read-Artifact (Join-Path $r 'starter-settings.json') 4096
        $sig=Read-Artifact (Join-Path $r 'starter-settings.sig') 512
        $key=Read-PublisherKey $keyBytes $false
        try{
            if($key.KeySize -lt 3072 -or $sig.Length -ne ($key.KeySize / 8) -or
               -not $key.VerifyData($policy,$sig,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){
                throw 'Home Starter Settings policy signature did not verify.'
            }
            return ,$policy
        }finally{$key.Dispose()}
    } $Root $PublisherPin
    $raw=$script:Utf8.GetString($bytes)
    $fields=@('schema','scope','ownerSid','pairTag','origin','version','agentSha256','starterSha256')
    $p=ConvertFrom-CafeStarterLocalRecord $raw $fields
    if($p.schema -isnot [int] -or $p.schema -ne 1 -or $p.scope -isnot [string] -or $p.scope -cne 'CafeHomeStarterSettings' -or
       $p.ownerSid -isnot [string] -or $p.ownerSid -cne $Owner -or $p.agentSha256 -isnot [string] -or $p.agentSha256 -cne $AgentHash -or
       $p.pairTag -isnot [string] -or $p.pairTag -cnotmatch '\A[a-f0-9]{64}\z' -or
       $p.starterSha256 -isnot [string] -or $p.starterSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
       $p.version -isnot [string] -or $p.version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $p.origin -isnot [string]){throw 'Home Starter Settings policy is not for this owner and installed agent.'}
    & $script:Core {param($v) $null=Get-CafeManagedVersion $v} $p.version
    & $script:Runtime {param($o) $null=ConvertTo-CafeStarterOrigin $o} $p.origin
    return $p
}

function Get-CafeStarterSettingsPairConfig([IO.FileStream]$File,[string]$PairTag,[string]$Origin) {
    if($File.Length -lt 1 -or $File.Length -gt 16384){throw 'Unexpected Home pairing file size.'}
    $File.Position=0
    $reader=[IO.BinaryReader]::new($File,$script:Utf8,$true)
    try{$bytes=$reader.ReadBytes([int]$File.Length)}finally{$reader.Dispose();$File.Position=0}
    try{
        $digest=& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes
        if($digest -cne $PairTag){throw 'Home pairing changed.'}
        $p=ConvertFrom-CafeStarterLocalRecord ($script:Utf8.GetString($bytes)) @('origin','secret','launcher','allowed')
        if($p.origin -isnot [string] -or $p.origin -cne $Origin -or $p.secret -isnot [string] -or
           $p.secret -cnotmatch '\A(?:[a-fA-F0-9]{2}){1,4096}\z'){throw 'Home pairing does not match this approved private origin.'}
        return $p
    }finally{[Array]::Clear($bytes,0,$bytes.Length)}
}
function Open-CafeStarterSettingsPairSecret([IO.FileStream]$File,[string]$PairTag,[string]$Origin) {
    # Open the paired DPAPI value directly. Never call the legacy plaintext accessor.
    $p=Get-CafeStarterSettingsPairConfig $File $PairTag $Origin
    $credential=ConvertTo-SecureString -String $p.secret -ErrorAction Stop
    try{
        if($credential.Length -ne 43){throw 'Paired credential was not recognized.'}
        $credential.MakeReadOnly()
        $result=$credential;$credential=$null
        return $result
    }finally{if($credential){$credential.Dispose()}}
}
function Enter-CafeStarterSettingsFence([string]$Root){
    $path=& $script:Boot {param($r) Resolve-Artifact (Join-Path $r 'starter-settings.lock') $false $true} $Root
    $file=$null
    try{
        $file=[IO.FileStream]::new($path,'OpenOrCreate','ReadWrite','None')
        if(-not [CafeBootstrapIdentity]::SingleRegular($file.SafeFileHandle)){throw 'Invalid Starter Settings fence.'}
        $result=$file;$file=$null
        return $result
    }catch{return $null}
    finally{if($file){$file.Dispose()}}
}
function Get-CafeStarterSettingsPaths {
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){throw 'Unexpected Home Starter profile.'}
    $homeRoot=Join-Path $local 'CafeLauncher\HomeRemote'
    $root=Join-Path $homeRoot 'StartBroker'
    $null=& $script:Boot {param($r) Resolve-Artifact $r $true} $root
    return @{Root=$root;Home=$homeRoot}
}
function Test-CafeStarterSettingsRecordPresence([string]$Root,[string]$Name){
    return (& $script:Boot {param($r,$n) Test-ArtifactExists (Join-Path $r $n)} $Root $Name)
}
function Get-CafeStarterVerifiedSettingsBinding($Paths,$Identity,[string]$PublisherPin,[string]$AgentHash,[switch]$AllowOff,$Retain) {
    $now=Get-CafeStarterCurrentIdentity
    if($now.Owner -cne $Identity.Owner -or $now.Logon -cne $Identity.Logon -or $now.Session -ne $Identity.Session){
        throw 'Home Starter Settings Windows session changed.'
    }
    if(-not (Test-CafeStarterDesktop $now.Session)){throw 'An unlocked ordinary Windows desktop is required.'}
    $r=$Paths.Root
    $p=Read-CafeStarterSettingsPolicy $r $PublisherPin $now.Owner $AgentHash
    $file=$null;$approval=$null;$agent=$null
    try{
        $off=Test-CafeStarterSettingsRecordPresence $r 'StarterOff'
        if(-not $off -or -not $AllowOff){
            if(-not (Test-CafeStarterLocalSwitch @{Root=$r;Home=$Paths.Home})){throw 'Home Starter is not eligible here.'}
            $approval=Open-CafeHomeStartBroker -AuthorizedWindowsOwnerSid $now.Owner -IndependentPublisherPin $PublisherPin `
                -ExpectedInstalledVersion $p.version -ExplicitLocalOptIn
            $approval.Lease.Position=0
            $sha=[Security.Cryptography.SHA256]::Create()
            try{$actual=[BitConverter]::ToString($sha.ComputeHash($approval.Lease)).Replace('-','').ToLowerInvariant()}
            finally{$sha.Dispose()}
            if($actual -cne $p.starterSha256){throw 'The fixed signed Home Starter differs from this Settings policy.'}
            $agentPath=& $script:Boot {param($h,$v) Resolve-Artifact (Join-Path $h ('HomeRemote-'+$v+'.ps1')) $false} $Paths.Home $AgentHash
            $agent=[IO.FileStream]::new($agentPath,'Open','Read','Read')
            if(-not [CafeBootstrapIdentity]::SingleRegular($agent.SafeFileHandle) -or $agent.Length -lt 1 -or $agent.Length -gt 1MB){throw 'The exact Home Agent is unavailable.'}
            $sha=[Security.Cryptography.SHA256]::Create()
            try{$actual=[BitConverter]::ToString($sha.ComputeHash($agent)).Replace('-','').ToLowerInvariant()}
            finally{$sha.Dispose()}
            if($actual -cne $AgentHash){throw 'The paired Home Agent differs from the approved stage.'}
            $null=& $script:Boot {param($r) Resolve-Artifact (Join-Path $r 'UsedRequests') $true} $r
        }
        $pairFile=& $script:Boot {param($h) Resolve-Artifact (Join-Path $h 'Device.json') $false} $Paths.Home
        $file=[IO.FileStream]::new($pairFile,'Open','Read','Read')
        if(-not [CafeBootstrapIdentity]::SingleRegular($file.SafeFileHandle) -or
           (Get-CafeStarterPairTag $Paths.Home) -cne $p.pairTag){throw 'Home pairing has changed.'}
        $null=Get-CafeStarterSettingsPairConfig $file $p.pairTag $p.origin
        $phase=if($off){'Off'}elseif(Test-CafeStarterSettingsRecordPresence $r 'starter-consent.bin'){'Enabled'}
            elseif((Test-CafeStarterSettingsRecordPresence $r 'starter-scoped.json') -or
                   (Test-CafeStarterSettingsRecordPresence $r 'starter-lifecycle.bin')){'Prepared'}else{'Empty'}
        if($null -ne $Retain){
            if($off -or -not $approval -or -not $agent){throw 'Cannot authorize this enrollment.'}
            $Retain.Pair=$file;$Retain.Broker=$approval.Lease;$Retain.Agent=$agent
            $file=$null;$approval=$null;$agent=$null
        }
        return [pscustomobject]@{OwnerSid=$now.Owner;PairTag=$p.pairTag;Origin=$p.origin;StarterVersion=$p.version
            AgentSha256=$AgentHash;ContextVerified=$true;PrivateServeVerified=$true;LocalPhase=$phase}
    }finally{if($file){$file.Dispose()};if($approval){$approval.Lease.Dispose()};if($agent){$agent.Dispose()}}
}

function Get-CafeHomeStarterSettingsAvailability {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$IndependentPublisherPin,[Parameter(Mandatory)][string]$VerifiedAgentDigest)
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'Unavailable'}
    try{
        $paths=Get-CafeStarterSettingsPaths
        $identity=Get-CafeStarterCurrentIdentity
        if((Test-CafeStarterSettingsRecordPresence $paths.Root 'starter-consent.bin') -or
           (Test-CafeStarterSettingsRecordPresence $paths.Root 'starter-scoped.json') -or
           (Test-CafeStarterSettingsRecordPresence $paths.Root 'starter-lifecycle.bin')){return 'CanDisableLocally'}
        $facts=Get-CafeStarterVerifiedSettingsBinding $paths $identity $IndependentPublisherPin $VerifiedAgentDigest
        if($facts.LocalPhase -ceq 'Empty'){return 'CanRequestOptIn'}
    }catch{}
    return 'Unavailable'
}

function Invoke-CafeHomeStarterInstalledSettings {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Enable','Disable')][string]$Choice,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$VerifiedAgentDigest,
          [Parameter(Mandatory)]$OwnerWindow)
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotEligible'}
    $held=@{Pair=$null;Broker=$null;Agent=$null}
    try{
        $paths=Get-CafeStarterSettingsPaths
        $identity=Get-CafeStarterCurrentIdentity
        if(-not (Test-CafeStarterDesktop $identity.Session)){return 'NotEligible'}
        $boot=$script:Boot;$runtime=$script:Runtime
        $invoke=$ExecutionContext.InvokeCommand
        $binding=$invoke.GetCommand('Get-CafeStarterVerifiedSettingsBinding','Function')
        $gate=$invoke.GetCommand('Enter-CafeStarterSettingsFence','Function')
        $open=$invoke.GetCommand('Open-CafeStarterSettingsPairSecret','Function')
        $enroll=$invoke.GetCommand('Request-CafeHomeStarterEnrollment','Function')
        $store=$invoke.GetCommand('Initialize-CafeHomeStarterLocalOptIn','Function')
        $off=$invoke.GetCommand('Disable-CafeHomeStarterLocal','Function')
        $revoke=$invoke.GetCommand('Request-CafeHomeStarterRevocation','Function')
        # Bind CommandInfo before closing; no script resolution from dynamic
        # module scope or callbacks supplied by UI input.
        $confirm={
            param($choice)
            $message=if($choice -ceq 'Enable'){
                'Allow the separately verified Home Starter to receive phone start requests after a deliberate armed Quit? This will not install a task or start the helper.'
            }else{'Turn off remote Start Agent on this PC? The existing Home pairing and ordinary tray agent stay unchanged.'}
            return ([Windows.Forms.MessageBox]::Show($OwnerWindow,$message,'Cafe Home Starter','YesNo','Question','Button2') -eq [Windows.Forms.DialogResult]::Yes)
        }.GetNewClosure()
        $adapter=@{
            ConfirmLocal=$confirm
            TryEnterOwnedFence={& $gate $paths.Root}.GetNewClosure()
            ProbeVerifiedBinding={& $binding $paths $identity $IndependentPublisherPin $VerifiedAgentDigest -AllowOff}.GetNewClosure()
            OpenFullPairSecret={
                param($f)
                $now=& $binding $paths $identity $IndependentPublisherPin $VerifiedAgentDigest -Retain $held
                if($now.LocalPhase -cne 'Empty' -or $now.OwnerSid -cne $f.OwnerSid -or $now.PairTag -cne $f.PairTag -or
                   $now.Origin -cne $f.Origin -or $now.StarterVersion -cne $f.StarterVersion){throw 'Home Starter binding changed after approval.'}
                & $open $held.Pair $f.PairTag $f.Origin
            }.GetNewClosure()
            EnrollOnce={
                param($f,$token)
                & $enroll -ApprovedPrivateServeOrigin $f.Origin -PairedWindowsOwnerSid $f.OwnerSid `
                    -FullPairedToken $token -PrivateServeVerified -VerifiedLocalOptIn
            }.GetNewClosure()
            PublishProtectedConsent={
                param($f,$token)
                & $store -AuthorizedWindowsOwnerSid $f.OwnerSid -IndependentPublisherPin $IndependentPublisherPin `
                    -ExpectedStarterVersion $f.StarterVersion -ApprovedPrivateOrigin $f.Origin -ExpectedCurrentPairTag $f.PairTag `
                    -ApprovedAgentSha256 $f.AgentSha256 -EnrolledScopedStarterBearer $token -ExplicitLocalOptIn
            }.GetNewClosure()
            RecordLocalOff={& $off -AuthorizedWindowsOwnerSid $identity.Owner -ExplicitLocalOptOut}.GetNewClosure()
            OpenScopedSecret={
                param($f)
                & $runtime {param($r,$o,$tag,$s) Open-CafeStarterScopedCredential $r $o $tag $s} $paths.Root $f.Origin $f.PairTag $f.OwnerSid
            }.GetNewClosure()
            RevokeOnce={
                param($f,$token)
                & $revoke -ApprovedPrivateServeOrigin $f.Origin -PairedWindowsOwnerSid $f.OwnerSid `
                    -ScopedStarterToken $token -PrivateServeVerified -VerifiedLocalOff
            }.GetNewClosure()
        }
        return Invoke-CafeHomeStarterSettingsChoice -Choice $Choice -HostAdapter $adapter
    }catch{return 'UnavailableOrRecoveryRequired'}
    finally{foreach($file in $held.Values){if($file){$file.Dispose()}}}
}

Export-ModuleMember -Function Get-CafeHomeStarterSettingsAvailability,Invoke-CafeHomeStarterInstalledSettings
