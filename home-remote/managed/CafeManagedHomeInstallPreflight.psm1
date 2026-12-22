#Requires -Version 5.1
# Home artifact gates and private clean-install staging/first-launch coordination.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Publisher='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Resolve-HomeOfflineInput([string]$Path,[bool]$IsDirectory){
    $candidate=[IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)).TrimEnd('\')
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local){throw 'Cannot establish the installed Cafe boundary.'}
    # This verifier is deliberately not a receiving installer or production-controller code.
    $live=[IO.Path]::GetFullPath((Join-Path $local 'CafeLauncher')).TrimEnd('\')
    if($candidate -ieq $live -or $candidate.StartsWith(($live+'\'),[StringComparison]::OrdinalIgnoreCase)){
        throw 'Use independently reviewed offline inputs, not an installed Cafe directory.'
    }
    return (& $script:Provision {param($p,$d) Resolve-Artifact $p $d} $candidate $IsDirectory)
}
function Assert-HomeOfflineFiles([string]$Directory,[string[]]$Exact){
    $actual=@([IO.Directory]::EnumerateFileSystemEntries($Directory)|Select-Object -First ($Exact.Count+1)|ForEach-Object {[IO.Path]::GetFileName($_)})
    if($actual.Count -ne $Exact.Count){throw 'Unexpected signed Home artifact inventory.'}
    foreach($name in $Exact){if($name -cnotin $actual){throw 'Missing exact signed Home artifact.'}}
}
function Read-HomeOfflineFile([string]$Path,[int]$Limit){
    return ,(& $script:Provision {param($p,$n) Read-Artifact $p $n} $Path $Limit)
}
function Get-HomeOfflineHash([byte[]]$Bytes){
    return (& $script:Provision {param([byte[]]$b) Get-ArtifactHash $b} $Bytes)
}

function Read-HomeOfflineController([string]$Directory,[byte[]]$Public,$Key,$Plan){
    Assert-HomeOfflineFiles $Directory @('CafeManagedUpdateHost.exe','home-setup-publisher.xml','home-setup-controller.json','home-setup-controller.sig')
    $contained=Read-HomeOfflineFile (Join-Path $Directory 'home-setup-publisher.xml') 8192
    if((Get-HomeOfflineHash $contained) -cne $Plan.PublisherPin -or (Get-HomeOfflineHash $contained) -cne (Get-HomeOfflineHash $Public)){
        throw 'The controller does not use the independently pinned publisher.'
    }
    $manifest=Read-HomeOfflineFile (Join-Path $Directory 'home-setup-controller.json') 4096
    $sig=Read-HomeOfflineFile (Join-Path $Directory 'home-setup-controller.sig') 512
    $manifestPin=Get-HomeOfflineHash $manifest
    if($manifestPin -cne $Plan.ControllerManifestPin -or
       $sig.Length -ne ($Key.KeySize / 8) -or -not $Key.VerifyData($manifest,$sig,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){
        throw 'Controller manifest does not match independent approval and signature.'
    }
    $envelope=& $script:Core {
        param($raw,$version)
        $keys=@{schema=1;scope=1;version=1;sha256=1;bytes=1}
        Assert-CafeManagedJsonKeys $raw $keys
        $meta=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        if(-not (Test-CafeManagedFields $meta @('schema','scope','version','sha256','bytes')) -or
           -not (Test-CafeManagedInteger $meta.schema 1 1) -or $meta.scope -isnot [string] -or $meta.scope -cne 'CafeHomeMigrationController' -or
           $meta.version -isnot [string] -or $meta.version -cne $version -or
           $meta.sha256 -isnot [string] -or $meta.sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not (Test-CafeManagedInteger $meta.bytes 128 32MB)){throw 'Invalid exact Home controller manifest.'}
        $null=Get-CafeManagedVersion $meta.version
        return $meta
    } ($script:Utf8.GetString($manifest)) $Plan.ControllerVersion
    $exe=Read-HomeOfflineFile (Join-Path $Directory 'CafeManagedUpdateHost.exe') 32MB
    if($exe.Length -ne $envelope.bytes -or (Get-HomeOfflineHash $exe) -cne $envelope.sha256 -or
       $exe[0] -ne 0x4d -or $exe[1] -ne 0x5a){throw 'Approved Home controller bytes do not match.'}
    $pe=[BitConverter]::ToInt32($exe,0x3c)
    if($pe -lt 64 -or $pe -gt ($exe.Length-6) -or [BitConverter]::ToUInt32($exe,$pe) -ne 0x00004550 -or
       [BitConverter]::ToUInt16($exe,$pe+4) -ne 0x8664){throw 'Expected the signed Windows x64 Home controller PE.'}
    return $envelope.sha256
}

function Test-HomeOfflineInputTuple($Plan){
    $controller=Resolve-HomeOfflineInput $Plan.ControllerDirectory $true
    $runtime=Resolve-HomeOfflineInput $Plan.RuntimeDirectory $true
    $bootstrap=Resolve-HomeOfflineInput $Plan.BootstrapDirectory $true
    $public=Read-HomeOfflineFile (Resolve-HomeOfflineInput $Plan.PublicKey $false) 8192
    if((Get-HomeOfflineHash $public) -cne $Plan.PublisherPin){throw 'Exact independent Home publisher did not match.'}
    $key=& $script:Provision {param([byte[]]$b) Read-PublisherKey $b $false} $public
    try{
        if($key.KeySize -lt 3072){throw 'Home controller requires the independently pinned 3072-bit or stronger publisher.'}
        $controllerHash=Read-HomeOfflineController $controller $public $key $Plan
        Assert-HomeOfflineFiles $runtime @('cafe-home-runtime.zip','cafe-home-runtime.manifest.json','cafe-home-runtime.manifest.sig')
        $manifest=Read-HomeOfflineFile (Join-Path $runtime 'cafe-home-runtime.manifest.json') 8192
        if((Get-HomeOfflineHash $manifest) -cne $Plan.RuntimeManifestPin){throw 'Unexpected independent Home runtime manifest.'}
        $signature=Read-HomeOfflineFile (Join-Path $runtime 'cafe-home-runtime.manifest.sig') 512
        $package=Read-HomeOfflineFile (Join-Path $runtime 'cafe-home-runtime.zip') 16MB
        $pair=& $script:Core {
            param($m,$s,$zip,$issuer,$v)
            $metadata=Read-CafeManagedManifest $m $s $issuer
            if($metadata.Version -cne $v){throw 'Unexpected approved Home runtime version.'}
            return @{Meta=$metadata;Payload=(Read-CafeManagedPackage $zip $metadata)}
        } $manifest $signature $package $key $Plan.RuntimeVersion
        $bundle=& $script:Provision {
            param($dir,$public,$pin,$expected,$pair)
            $bundle=Read-BootstrapBundle $dir $public $pin
            if($bundle.Digest -cne $expected -or $bundle.Metadata.profile -cnotin @('base','open-cafe')){
                throw 'Unexpected independent Home bootstrap; Internet Cafe and shared-entry are not accepted.'
            }
            $files=@{}
            foreach($f in $bundle.Metadata.files){$files.Add($f.name,$f.sha256)}
            Assert-SourcePins $pair.Payload['cafe.bat'] $pair.Payload['HomeRemote.ps1'] $files $bundle.Metadata.profile
            return $bundle
        } $bootstrap $public $Plan.PublisherPin $Plan.BootstrapManifestPin $pair
        $agent=$script:Utf8.GetString($pair.Payload['HomeRemote.ps1'])
        if($agent -cnotmatch '(?m)^# CAFE_MANAGED_STOP_ACK_V1\r?$'){throw 'Signed Home agent cannot acknowledge a verified maintenance stop.'}
        if($agent -cnotmatch '(?m)^# CAFE_HOME_OWNER_WORKER_GATE_V1\r?$'){throw 'Signed Home agent does not support the per-owner worker lock.'}
        return [pscustomobject]@{
            Status='ArtifactsVerifiedNotInstalled';ActivationAuthorized=$false;PublisherSha256=$Plan.PublisherPin
            ControllerVersion=$Plan.ControllerVersion;ControllerSha256=$controllerHash;ControllerManifestSha256=$Plan.ControllerManifestPin
            RuntimeVersion=$pair.Meta.Version;RuntimeManifestSha256=$Plan.RuntimeManifestPin;RuntimeZipSha256=$pair.Meta.PackageSHA
            AgentSha256=$pair.Meta.Files['HomeRemote.ps1'].sha256;BootstrapManifestSha256=$bundle.Digest;BootstrapProfile=$bundle.Metadata.profile
        }
    }finally{$key.Dispose()}
}

function Test-CafeManagedHomeInstallInputs {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ControllerDirectory,
        [Parameter(Mandatory)][string]$RuntimeDirectory,
        [Parameter(Mandatory)][string]$BootstrapDirectory,
        [Parameter(Mandatory)][string]$IndependentlyVerifiedPublicXml,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ControllerVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$RuntimeVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentControllerManifestSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRuntimeManifestSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentBootstrapManifestSha256
    )
    return (Test-HomeOfflineInputTuple @{
        ControllerDirectory=$ControllerDirectory;RuntimeDirectory=$RuntimeDirectory;BootstrapDirectory=$BootstrapDirectory
        PublicKey=$IndependentlyVerifiedPublicXml;PublisherPin=$script:Publisher;ControllerVersion=$ControllerVersion;RuntimeVersion=$RuntimeVersion
        ControllerManifestPin=$IndependentControllerManifestSha256;RuntimeManifestPin=$IndependentRuntimeManifestSha256;BootstrapManifestPin=$IndependentBootstrapManifestSha256
    })
}
function Get-CafeManagedInstalledControllerEvidence {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedUserSid,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ControllerVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentControllerManifestSha256
    )
    # The pinned manifest digest and expected version must already come
    # from independent installation approval, never from the entry folder.
    $notVerified=[pscustomobject]@{Status='Unverified';ActivationAuthorized=$false}
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return $notVerified}
    try{
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        $process=[Diagnostics.Process]::GetCurrentProcess()
        try{
            if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $process.SessionId -eq 0 -or
                $identity.User.Value -cne $PairedUserSid -or
                [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return $notVerified}
        }finally{$process.Dispose();$identity.Dispose()}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){return $notVerified}
        $dir=& $script:Provision {param($p) Resolve-Artifact $p $true} (Join-Path $local 'CafeLauncher\Managed\entry')
        $plan=@{PublisherPin=$script:Publisher;ControllerManifestPin=$IndependentControllerManifestSha256;ControllerVersion=$ControllerVersion}
        $digest=Read-HomeInstalledControllerRelease $dir $plan
        return [pscustomobject]@{Status='VerifiedInstalledBytes';ActivationAuthorized=$false;ControllerSha256=$digest;PublisherSha256=$plan.PublisherPin}
    }catch{return $notVerified}
}

function Read-HomeInstalledControllerRelease([string]$Directory,$Plan) {
    $public=Read-HomeOfflineFile (Join-Path $Directory 'home-setup-publisher.xml') 8192
    if((Get-HomeOfflineHash $public) -cne $Plan.PublisherPin){throw 'Installed publisher differs from independent approval.'}
    $key=& $script:Provision {param([byte[]]$b) Read-PublisherKey $b $false} $public
    try{
        if($key.KeySize -lt 3072){throw 'Invalid Home controller publisher size.'}
        return (Read-HomeOfflineController $Directory $public $key $Plan)
    }finally{$key.Dispose()}
}

function New-HomeCleanBaselineAtNewRoot([string]$Destination,$Plan,[switch]$FixedInstallerRoot) {
    # Called from a trusted installer build step. This creates an inert store,
    # not an enrollment; it does not produce a selection or migration marker.
    $approved=Test-HomeOfflineInputTuple $Plan
    $requestedParent=[IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($Destination))
    if($FixedInstallerRoot){
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $Destination -ine (Join-Path $local 'CafeLauncher\Managed')){throw 'Expected only the fixed per-user Managed path.'}
        $parent=& $script:Provision {param($p) Resolve-Artifact $p $true} $requestedParent
    }else{$parent=Resolve-HomeOfflineInput $requestedParent $true}
    $name=[IO.Path]::GetFileName($Destination)
    if($name -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._-]{0,79}\z' -or $name.EndsWith('.')){
        throw 'Invalid clean baseline directory name.'
    }
    $dest=Join-Path $parent $name
    if(& $script:Provision {param($p) Test-ArtifactExists $p} $dest){throw 'Clean Home baseline requires a new directory.'}
    $scratch=Join-Path $parent ('.cafe-clean-home-'+[guid]::NewGuid().ToString('N'))
    $null=[IO.Directory]::CreateDirectory($scratch)
    try{
        $entry=Join-Path $scratch 'entry'
        $null=[IO.Directory]::CreateDirectory($entry)
        $sourceEntry=Resolve-HomeOfflineInput $Plan.ControllerDirectory $true
        foreach($file in @{'CafeManagedUpdateHost.exe'=32MB;'home-setup-publisher.xml'=8192;'home-setup-controller.json'=4096;'home-setup-controller.sig'=512}.GetEnumerator()){
            $bytes=Read-HomeOfflineFile (Join-Path $sourceEntry $file.Key) $file.Value
            & $script:Provision {param($p,[byte[]]$b) Write-Artifact $p $b} (Join-Path $entry $file.Key) $bytes
        }
        if((Read-HomeInstalledControllerRelease $entry $Plan) -cne $approved.ControllerSha256){throw 'Staged Home controller changed.'}
        $public=Read-HomeOfflineFile (Resolve-HomeOfflineInput $Plan.PublicKey $false) 8192
        if((Get-HomeOfflineHash $public) -cne $Plan.PublisherPin){throw 'Staged publisher changed.'}
        & $script:Provision {param($p,[byte[]]$b) Write-Artifact $p $b} (Join-Path $scratch 'publisher-key.xml') $public
        $bootstrap=Resolve-HomeOfflineInput $Plan.BootstrapDirectory $true
        & $script:Provision {
            param($d,$src,$pub,$pin,$expected)
            $bundle=Read-BootstrapBundle $src $pub $pin
            if($bundle.Digest -cne $expected){throw 'Staged Home bootstrap changed.'}
            $null=Publish-BootstrapDirectory (Join-Path $d 'bootstrap') $bundle $pub $pin
        } $scratch $bootstrap $public $Plan.PublisherPin $approved.BootstrapManifestSha256
        $runtime=Resolve-HomeOfflineInput $Plan.RuntimeDirectory $true
        $assets=Join-Path $scratch '.baseline-input'
        $null=[IO.Directory]::CreateDirectory($assets)
        foreach($file in @{'cafe-home-runtime.zip'=16MB;'cafe-home-runtime.manifest.json'=8192;'cafe-home-runtime.manifest.sig'=512}.GetEnumerator()){
            $bytes=Read-HomeOfflineFile (Join-Path $runtime $file.Key) $file.Value
            & $script:Provision {param($p,[byte[]]$b) Write-Artifact $p $b} (Join-Path $assets $file.Key) $bytes
        }
        $manifest=Join-Path $assets 'cafe-home-runtime.manifest.json'
        $package=Join-Path $assets 'cafe-home-runtime.zip'
        $signature=Join-Path $assets 'cafe-home-runtime.manifest.sig'
        if((Get-HomeOfflineHash (Read-HomeOfflineFile $manifest 8192)) -cne $approved.RuntimeManifestSha256 -or
           (Get-HomeOfflineHash (Read-HomeOfflineFile $package 16MB)) -cne $approved.RuntimeZipSha256){throw 'Staged Home runtime changed.'}
        $staged=Stage-CafeManagedRelease -Root $scratch -ManifestPath $manifest -SignaturePath $signature -PackagePath $package
        if($staged.Status -cne 'Staged' -or $staged.Version -cne $approved.RuntimeVersion -or
           (Get-CafeManagedCurrent -Root $scratch).Status -cne 'NoCurrent'){throw 'Expected only a staged clean Home baseline.'}
        [IO.File]::Delete($manifest)
        [IO.File]::Delete($package)
        [IO.File]::Delete($signature)
        [IO.Directory]::Delete($assets)
        # Directory.Move fails if a second installer created the destination.
        [IO.Directory]::Move($scratch,$dest)
        return [pscustomobject]@{Status='CleanBaselineStaged';Version=$staged.Version;ActivationAuthorized=$false}
    }finally{
        if([IO.Directory]::Exists($scratch)){
            $safe=if($FixedInstallerRoot){& $script:Provision {param($p) Resolve-Artifact $p $true} $scratch}else{Resolve-HomeOfflineInput $scratch $true}
            if($safe -cne $scratch -or [IO.Path]::GetDirectoryName($safe) -cne $parent -or
               [IO.Path]::GetFileName($safe) -cnotmatch '\A\.cafe-clean-home-[a-f0-9]{32}\z'){throw 'Unexpected clean Home scratch path.'}
            Remove-Item -LiteralPath $safe -Recurse -Force
        }
    }
}

function Test-HomeCleanBootstrapAtRoot([string]$Root,$Plan){
    try{
        if($Plan.BootstrapManifestPin -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
        $public=Read-HomeOfflineFile (Join-Path $Root 'publisher-key.xml') 8192
        return (& $script:Provision {
            param($directory,[byte[]]$public,$pin,$expected)
            $bundle=Read-BootstrapBundle $directory $public $pin
            return ($bundle.Digest -ceq $expected -and $bundle.Metadata.profile -cin @('base','open-cafe'))
        } (Join-Path $Root 'bootstrap') $public $Plan.PublisherPin $Plan.BootstrapManifestPin)
    }catch{return $false}
}

function Get-HomeCleanLaunchReceiptBody($Plan,[string]$OwnerSid,[string]$ProcessIdentity,[string]$Nonce,[long]$ObservedTicks){
    if($OwnerSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $ProcessIdentity -cnotmatch '\A[1-9][0-9]{0,9}-[1-9][0-9]{0,18}\z' -or $Nonce -cnotmatch '\A[a-f0-9]{32}\z'){
        throw 'Invalid first-launch receipt identity.'
    }
    if($Plan.Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){throw 'Invalid receipt version.'}
    foreach($name in @('PublisherPin','ControllerSha256','RuntimeManifestSha256','BootstrapManifestPin','AgentSha256')){
        if($Plan[$name] -isnot [string] -or $Plan[$name] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid receipt pin.'}
    }
    return [ordered]@{
        schema=1;scope='CafeHomeCleanFirstCheckIn';ownerSid=$OwnerSid;version=$Plan.Version
        publisherSha256=$Plan.PublisherPin;controllerSha256=$Plan.ControllerSha256
        runtimeManifestSha256=$Plan.RuntimeManifestSha256;bootstrapManifestSha256=$Plan.BootstrapManifestPin
        agentSha256=$Plan.AgentSha256;processIdentity=$ProcessIdentity;nonce=$Nonce;observedUtcTicks=$ObservedTicks
    }
}

function Get-HomeCleanLaunchReceiptOwner {
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{if(-not $id.IsAuthenticated -or $id.IsSystem){throw 'No eligible local receipt owner.'};return $id.User.Value}
    finally{$id.Dispose()}
}

function Write-HomeCleanLaunchReceipt($Plan,[string]$Root,[string]$Identity,[string]$Nonce){
    $body=Get-HomeCleanLaunchReceiptBody $Plan (Get-HomeCleanLaunchReceiptOwner) $Identity $Nonce ([DateTime]::UtcNow.Ticks)
    $bytes=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $body -Compress))
    $entropy=$script:Utf8.GetBytes('Cafe.Home.Clean.FirstCheckIn.1|'+$Root.ToUpperInvariant())
    Add-Type -AssemblyName System.Security
    $protected=[Security.Cryptography.ProtectedData]::Protect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $migration=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -PassThru
    & $migration {
        param($r,[byte[]]$data)
        $file=Get-MigrationPath (Join-Path $r 'home-first-checkin.bin') -MayBeMissing
        Write-MigrationNewFile $file $data
    } $Root $protected
}

function Read-HomeCleanLaunchReceipt($Plan,[string]$Root){
    # A receipt is reusable evidence only after a fresh independent live
    # health check. It is not proof of current pairing or task permission.
    $root=& $script:Core {param($r) Get-CafeManagedRoot $r} $Root
    $cipher=Read-HomeOfflineFile (Join-Path $root 'home-first-checkin.bin') 4096
    $entropy=$script:Utf8.GetBytes('Cafe.Home.Clean.FirstCheckIn.1|'+$root.ToUpperInvariant())
    Add-Type -AssemblyName System.Security
    $plain=[Security.Cryptography.ProtectedData]::Unprotect($cipher,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $body=$script:Utf8.GetString($plain)|ConvertFrom-Json
    if($body.observedUtcTicks -isnot [long] -or $body.observedUtcTicks -lt ([DateTime]::UtcNow.AddMinutes(-5).Ticks) -or
       $body.observedUtcTicks -gt [DateTime]::UtcNow.Ticks){throw 'First check-in receipt is stale or invalid.'}
    $expected=Get-HomeCleanLaunchReceiptBody $Plan (Get-HomeCleanLaunchReceiptOwner) $body.processIdentity $body.nonce $body.observedUtcTicks
    $canonical=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $expected -Compress))
    if([Convert]::ToBase64String($plain) -cne [Convert]::ToBase64String($canonical)){throw 'First check-in receipt does not match this install.'}
    return $body
}

function Invoke-HomeCleanFirstLaunchAtRoot($Plan,[scriptblock]$CheckCleanIdle,[scriptblock]$CandidateFactory,[int]$TimeoutSeconds=15,[switch]$RecordReceipt){
    # Private coordinator for a reviewed fixed local installer. The policy
    # must prove other agent routes are retired, not merely find no PowerShell.
    $fence=$null
    $starter=$null
    $attempt=$false
    $confirmed=$false
    $state='FirstLaunchBlocked'
    try{
        if(-not $CheckCleanIdle -or -not $CandidateFactory -or $TimeoutSeconds -lt 1 -or $TimeoutSeconds -gt 30){return $state}
        $root=& $script:Core {param($p) Get-CafeManagedRoot $p} $Plan.Root
        $supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -PassThru
        $fence=& $supervisor {param($r) Enter-CafeManagedActivityFence -Root $r} $root
        if($fence -isnot [IO.FileStream]){return 'DeferredBusy'}
        if((Get-CafeManagedCurrent -Root $root).Status -cne 'NoCurrent' -or
           (& $script:Provision {param($p) Test-ArtifactExists $p} (Join-Path $root 'migration.json')) -or
           (Get-HomeOfflineHash (Read-HomeOfflineFile (Join-Path $root 'publisher-key.xml') 8192)) -cne $Plan.PublisherPin){
            return 'NeedsReview'
        }
        $entry=Join-Path $root 'entry'
        try{$controllerDigest=Read-HomeInstalledControllerRelease $entry $Plan}catch{return 'NeedsReview'}
        if($controllerDigest -cne $Plan.ControllerSha256 -or -not (Test-HomeCleanBootstrapAtRoot $root $Plan)){return 'NeedsReview'}
        $baseline=& $script:Core {
            param($r,$version)
            $key=Get-CafeManagedPublicKey $r
            try{Get-CafeManagedVerifiedRelease $r $version $key}finally{$key.Dispose()}
        } $root $Plan.Version
        $manifest=Join-Path ([IO.Path]::GetDirectoryName($baseline.AgentPath)) 'manifest.json'
        if((Get-HomeOfflineHash (Read-HomeOfflineFile $manifest 8192)) -cne $Plan.RuntimeManifestSha256 -or
           (Get-HomeOfflineHash (Read-HomeOfflineFile $baseline.AgentPath 2MB)) -cne $Plan.AgentSha256){return 'NeedsReview'}
        $idle={
            $v=& $CheckCleanIdle $root
            return ($v -is [bool] -and $v)
        }.GetNewClosure()
        if(-not (& $idle)){return 'DeferredBusy'}
        $starter=& $CandidateFactory $root $fence $Plan.PublisherPin $idle
        if($starter -isnot [hashtable] -or $starter.Count -ne 3){return $state}
        foreach($name in @('StartCandidate','ReadCandidateHealth','StopCandidate')){
            if($starter[$name] -isnot [scriptblock]){return $state}
        }
        $selected=Switch-CafeManagedRelease -Root $root -Version $Plan.Version -IdleCheck $idle
        if($selected.Status -cne 'Activated'){return $selected.Status}
        $candidate=[pscustomobject]@{Version=$selected.Version;LauncherPath=$selected.LauncherPath;AgentPath=$selected.AgentPath
            AgentSha256=$Plan.AgentSha256;Nonce=[guid]::NewGuid().ToString('N')}
        $attempt=$true
        $state='CandidateUnhealthy'
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $identity=& $starter.StartCandidate $candidate
        if($identity -is [string] -and $identity -cmatch '\A[0-9A-Za-z-]{1,80}\z'){
            while($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds){
                $health=& $starter.ReadCandidateHealth $candidate $identity
                if($null -eq $health){Start-Sleep -Milliseconds 100;continue}
                if($health -isnot [hashtable] -or $health.Count -ne 5 -or
                   $health.ProcessIdentity -isnot [string] -or $health.ProcessIdentity -cne $identity -or
                   $health.Version -isnot [string] -or $health.Version -cne $candidate.Version -or
                   $health.AgentSha256 -isnot [string] -or $health.AgentSha256 -cne $candidate.AgentSha256 -or
                   $health.Nonce -isnot [string] -or $health.Nonce -cne $candidate.Nonce -or
                   $health.CheckedIn -isnot [bool] -or -not $health.CheckedIn){break}
                if(-not (& $idle) -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds -or
                   (Get-HomeOfflineHash (Read-HomeOfflineFile $manifest 8192)) -cne $Plan.RuntimeManifestSha256){break}
                try{$freshController=Read-HomeInstalledControllerRelease $entry $Plan}catch{break}
                if($freshController -cne $controllerDigest -or -not (Test-HomeCleanBootstrapAtRoot $root $Plan) -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds){break}
                $state='ConfirmationFailed'
                if((Confirm-CafeManagedRelease -Root $root -Version $candidate.Version).Status -ne 'Confirmed'){break}
                $confirmed=$true
                if($RecordReceipt){
                    $state='FirstCheckInReceiptMissing'
                    Write-HomeCleanLaunchReceipt $Plan $root $identity $candidate.Nonce
                }
                # A confirmed pointer is not enough to claim work: there is
                # still no activation marker, startup task or automatic update.
                $state='VerifiedAwaitingEnrollment'
                break
            }
        }
    }catch{}finally{
        if($attempt -and -not $confirmed){
            try{
                $exited=& $starter.StopCandidate
                if($exited -isnot [bool] -or -not $exited){$state='CandidateExitUnverified'}
            }catch{$state='CandidateExitUnverified'}
        }
        if($fence){$fence.Dispose()}
    }
    return $state
}

function Initialize-CafeManagedHomeBaseline {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$ControllerDirectory,
        [Parameter(Mandatory)][string]$RuntimeDirectory,
        [Parameter(Mandatory)][string]$BootstrapDirectory,
        [Parameter(Mandatory)][string]$IndependentlyVerifiedPublicXml,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ControllerVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$RuntimeVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentControllerManifestSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRuntimeManifestSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentBootstrapManifestSha256,
        [switch]$ExplicitLocalConsent
    )
    # Trusted installer stage only. No live service, task, route, selection,
    # or pairing is changed and this never starts the staged agent.
    $unapproved=[pscustomobject]@{Status='NotApproved';ActivationAuthorized=$false}
    if(-not $ExplicitLocalConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return $unapproved}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $proc=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if(-not $identity.IsAuthenticated -or $identity.IsSystem -or $proc.SessionId -eq 0 -or
           ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return $unapproved}
    }finally{$proc.Dispose();$identity.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){return $unapproved}
    $root=Join-Path $local 'CafeLauncher\Managed'
    try{
        $cafe=Join-Path $local 'CafeLauncher'
        $mode=& $script:Provision {
            param($area,$encoding)
            $settings=Read-Artifact (Join-Path $area 'DeviceSettings.json') 1MB
            if(Test-ArtifactExists (Join-Path $area 'HomeRemote\UnpairPending')){return $false}
            return (($encoding.GetString($settings)|ConvertFrom-Json).Environment -ceq 'HomePC')
        } $cafe $script:Utf8
        if($mode -isnot [bool] -or -not $mode){return $unapproved}
    }catch{return $unapproved}
    if(-not $PSCmdlet.ShouldProcess($root,'Stage independently verified Home files without starting Cafe or changing pairing')){return $unapproved}
    $plan=@{
        ControllerDirectory=$ControllerDirectory;RuntimeDirectory=$RuntimeDirectory;BootstrapDirectory=$BootstrapDirectory
        PublicKey=$IndependentlyVerifiedPublicXml;PublisherPin=$script:Publisher;ControllerVersion=$ControllerVersion;RuntimeVersion=$RuntimeVersion
        ControllerManifestPin=$IndependentControllerManifestSha256;RuntimeManifestPin=$IndependentRuntimeManifestSha256;BootstrapManifestPin=$IndependentBootstrapManifestSha256
    }
    return (New-HomeCleanBaselineAtNewRoot $root $plan -FixedInstallerRoot)
}

function Start-CafeManagedHomeBaseline {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][hashtable]$IndependentInputs,[switch]$ExplicitLocalConsent)
    # Local first launch only. Never installs tasks, changes pairing, or
    # activates updates. Maintenance start cannot claim dashboard jobs.
    if(-not $ExplicitLocalConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotApproved'}
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if(-not $actor.IsAuthenticated -or $actor.IsSystem -or $self.SessionId -eq 0 -or
           ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'NotApproved'}
    }finally{$self.Dispose();$actor.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'NotApproved'}
    $cafe=Join-Path $local 'CafeLauncher'
    $root=Join-Path $cafe 'Managed'
    if(-not $PSCmdlet.ShouldProcess($root,'Start one verified Home Agent in maintenance mode')){return 'NotApproved'}
    try{
        $inputNames=@('ControllerDirectory','RuntimeDirectory','BootstrapDirectory','IndependentlyVerifiedPublicXml','ControllerVersion','RuntimeVersion',
            'IndependentControllerManifestSha256','IndependentRuntimeManifestSha256','IndependentBootstrapManifestSha256')
        if($IndependentInputs.Count -ne $inputNames.Count){return 'NeedsReview'}
        $approved=@{}
        foreach($n in $inputNames){
            if(-not $IndependentInputs.ContainsKey($n) -or $IndependentInputs[$n] -isnot [string]){return 'NeedsReview'}
            $approved.Add($n,$IndependentInputs[$n])
        }
        $verified=Test-CafeManagedHomeInstallInputs @approved
        if($verified.Status -cne 'ArtifactsVerifiedNotInstalled'){return 'NeedsReview'}
        $prov=$script:Provision
        $encoding=$script:Utf8
        $sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
        $win=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
        $clean={
            param($r)
            try{
                if($r -ine $root -or (& $sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return $false}
                $eligible=& $prov {
                    param($area,$utf)
                    $homeRemote=Join-Path $area 'HomeRemote'
                    $null=Resolve-Artifact (Join-Path $homeRemote 'Device.json') $false
                    if(Test-ArtifactExists (Join-Path $homeRemote 'UnpairPending')){return $false}
                    return (($utf.GetString((Read-Artifact (Join-Path $area 'DeviceSettings.json') 1MB))|ConvertFrom-Json).Environment -ceq 'HomePC')
                } $cafe $encoding
                if($eligible -isnot [bool] -or -not $eligible){return $false}
                $service=New-Object -ComObject 'Schedule.Service'
                $service.Connect()
                $folder=$service.GetFolder('\')
                try{$legacy=$folder.GetTask('CafeLauncherHomeRemote')}
                catch{
                    for($errorItem=$_.Exception;$null -ne $errorItem;$errorItem=$errorItem.InnerException){
                        if($errorItem.HResult -eq -2147024894){return $true}
                    }
                    return $false
                }
                return ($null -ne $legacy -and $legacy.Enabled -is [bool] -and -not $legacy.Enabled)
            }catch{return $false}
        }.GetNewClosure()
        $factory={
            param($r,$fence,$pin,$idle)
            & $win {
                param($r,$f,$pin,$idle)
                New-CafeManagedWindowsMigrationCandidate -Root $r -ActivityFence $f -IndependentPublisherPin $pin -InteractiveIdleCheck $idle
            } $r $fence $pin $idle
        }.GetNewClosure()
        $plan=@{
            Root=$root;Version=$verified.RuntimeVersion;PublisherPin=$script:Publisher;ControllerVersion=$approved.ControllerVersion
            ControllerManifestPin=$approved.IndependentControllerManifestSha256;ControllerSha256=$verified.ControllerSha256
            RuntimeManifestSha256=$verified.RuntimeManifestSha256;AgentSha256=$verified.AgentSha256
            BootstrapManifestPin=$approved.IndependentBootstrapManifestSha256
        }
        return (Invoke-HomeCleanFirstLaunchAtRoot $plan $clean $factory -TimeoutSeconds 25 -RecordReceipt)
    }catch{return 'FirstLaunchBlocked'}
}

function Get-CafeManagedHomeCleanEnrollmentEvidence {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$ControllerVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$RuntimeVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentControllerManifestSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRuntimeManifestSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentBootstrapManifestSha256
    )
    $blocked=[pscustomobject]@{Status='Unverified';ActivationAuthorized=$false}
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return $blocked}
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){return $blocked}
        $root=Join-Path $local 'CafeLauncher\Managed'
        $sid=Get-HomeCleanLaunchReceiptOwner
        $installed=Get-CafeManagedInstalledControllerEvidence -PairedUserSid $sid -ControllerVersion $ControllerVersion -IndependentControllerManifestSha256 $IndependentControllerManifestSha256
        if($installed.Status -cne 'VerifiedInstalledBytes'){return $blocked}
        if(& $script:Provision {param($r) Test-ArtifactExists (Join-Path $r 'migration.json')} $root){return $blocked}
        $eligible=& $script:Provision {
            param($c,$encoding)
            $remote=Join-Path $c 'HomeRemote'
            $null=Resolve-Artifact (Join-Path $remote 'Device.json') $false
            if(Test-ArtifactExists (Join-Path $remote 'UnpairPending')){return $false}
            return (($encoding.GetString((Read-Artifact (Join-Path $c 'DeviceSettings.json') 1MB))|ConvertFrom-Json).Environment -ceq 'HomePC')
        } (Join-Path $local 'CafeLauncher') $script:Utf8
        if($eligible -isnot [bool] -or -not $eligible){return $blocked}
        $sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
        if((& $sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return $blocked}
        $current=Get-CafeManagedCurrent -Root $root
        if($current.Status -cne 'Active' -or -not $current.Confirmed -or $current.Version -cne $RuntimeVersion){return $blocked}
        $meta=Join-Path ([IO.Path]::GetDirectoryName($current.AgentPath)) 'manifest.json'
        if((Get-HomeOfflineHash (Read-HomeOfflineFile $meta 8192)) -cne $IndependentRuntimeManifestSha256){return $blocked}
        $plan=@{Version=$RuntimeVersion;PublisherPin=$script:Publisher;ControllerSha256=$installed.ControllerSha256
            RuntimeManifestSha256=$IndependentRuntimeManifestSha256;BootstrapManifestPin=$IndependentBootstrapManifestSha256
            AgentSha256=(Get-HomeOfflineHash (Read-HomeOfflineFile $current.AgentPath 2MB))}
        if(-not (Test-HomeCleanBootstrapAtRoot $root $plan)){return $blocked}
        $receipt=Read-HomeCleanLaunchReceipt $plan $root
        $win=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
        $live=& $win {
            param($r,$proof)
            $context=New-CafeWindowsLifecycleContext -Root $r -InteractiveIdleCheck {$false}
            Test-CafeRetainedFirstCheckIn $context $proof ([DateTime]::UtcNow.Ticks)
        } $root $receipt
        if($live -isnot [bool] -or -not $live){return $blocked}
        return [pscustomobject]@{Status='FreshExactMaintenanceCheckIn';ActivationAuthorized=$false;Version=$RuntimeVersion}
    }catch{return $blocked}
}

function Invoke-CafeCleanEnrollmentForCurrentUser([hashtable]$Pins){
    # Private wiring for the fixed installer. Do not export until the
    # controller consumes the separate protected clean enrollment record.
    $fence=$null
    $controllerLease=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'EnrollmentBlocked'}
        $r=Join-Path $local 'CafeLauncher\Managed'
        $owner=Get-HomeCleanLaunchReceiptOwner
        $observed=Get-CafeManagedHomeCleanEnrollmentEvidence @Pins
        if($observed.Status -cne 'FreshExactMaintenanceCheckIn'){return 'CheckInRequired'}
        $installed=Get-CafeManagedInstalledControllerEvidence -PairedUserSid $owner -ControllerVersion $Pins.ControllerVersion -IndependentControllerManifestSha256 $Pins.IndependentControllerManifestSha256
        if($installed.Status -cne 'VerifiedInstalledBytes'){return 'EnrollmentBlocked'}

        $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{$logons=@($actor.Groups | ForEach-Object {$_.Value} | Where-Object {$_ -cmatch '\AS-1-5-5-[0-9]+-[0-9]+\z'})}
        finally{$actor.Dispose()}
        $os=Get-CimInstance -ClassName Win32_OperatingSystem -Property LastBootUpTime -OperationTimeoutSec 2 -ErrorAction Stop
        if($logons.Count -ne 1 -or $os.LastBootUpTime -isnot [datetime]){return 'EnrollmentBlocked'}
        $logon=$logons[0];$boot=$os.LastBootUpTime.ToUniversalTime().Ticks
        $win=Import-Module (Join-Path $PSScriptRoot 'CafeManagedWindowsLifecycle.psm1') -DisableNameChecking -PassThru
        $publisherPin=$script:Publisher
        $taskPlan=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskPlan.psm1') -DisableNameChecking -PassThru
        $apply=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskApply.psm1') -DisableNameChecking -PassThru
        $transaction=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeCleanEnrollment.psm1') -DisableNameChecking -PassThru
        $supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking -PassThru
        $fence=& $supervisor {param($root) Enter-CafeManagedActivityFence -Root $root} $r
        if($fence -isnot [IO.FileStream]){return 'DeferredBusy'}
        $path=Join-Path $r 'entry\CafeManagedUpdateHost.exe'
        $null=& $script:Provision {param($f) Resolve-Artifact $f $false} $path
        $controllerLease=[IO.FileStream]::new($path,'Open','Read','Read')
        if(-not [CafeBootstrapIdentity]::SingleRegular($controllerLease.SafeFileHandle) -or
           $controllerLease.Length -lt 128 -or $controllerLease.Length -gt 32MB){return 'EnrollmentBlocked'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($controllerLease)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($digest -cne $installed.ControllerSha256){return 'EnrollmentBlocked'}

        $plans=& $taskPlan {
            param($o,$local)
            $a=New-CafeManagedCleanSignInTaskPlan -OwnerSid $o -InteractiveSid $o -LocalAppData $local -Mode HomePC -FreshCheckInVerified -ControllerVerified -LocalOptIn
            $b=New-CafeManagedHomeTaskPlan -PairOwnerSid $o -InteractiveUserSid $o -LocalAppData $local -Mode HomePC -SignedPairVerified -TrustedControllerVerified -MigrationVerified -HomeUpdateOptIn
            if($a.Status -cne 'CreateOnlyPending' -or $b.Status -cne 'CreateOnlyPending'){throw 'Unexpected clean Home task plans.'}
            return @($a.Task,$b.Task)
        } $owner $local
        $proof=@{
            OwnerSid=$owner;Nonce=[guid]::NewGuid().ToString('N');PublisherSha256=$script:Publisher
            ControllerSha256=$digest;ControllerManifestSha256=$Pins.IndependentControllerManifestSha256;ControllerVersion=$Pins.ControllerVersion
            TaskPairSha256=(Get-HomeOfflineHash ($script:Utf8.GetBytes((ConvertTo-Json -InputObject $plans -Depth 5 -Compress))))
        }
        $check=Get-Command Get-CafeManagedHomeCleanEnrollmentEvidence -CommandType Function -ErrorAction Stop
        $fresh={
            if($fence.SafeFileHandle.IsClosed -or $controllerLease.SafeFileHandle.IsClosed){return $false}
            $evidence=& $check @Pins
            return ($evidence.Status -ceq 'FreshExactMaintenanceCheckIn')
        }.GetNewClosure()
        $state=@{Approved=$false}
        $authority=@{
            CheckFresh=$fresh
            CaptureConsent={
                $yes=& $apply {Confirm-CafeManagedTaskConsent}
                $state.Approved=($yes -is [bool] -and $yes)
                return $state.Approved
            }.GetNewClosure()
            WritePrepared={
                param($taskPair)
                & $transaction {param($r,$p) Write-CafeCleanEnrollmentRecord $r $p 'Prepared'} $r $proof
                return $true
            }.GetNewClosure()
            Commit={
                param($taskPair)
                $origin=& $win {
                    param($root,$lock,$publisher,$sid,$boot)
                    $context=New-CafeWindowsLifecycleContext -Root $root -InteractiveIdleCheck {$true}
                    Write-CafeCleanSignInOrigin $context $lock $publisher $sid $boot
                } $r $fence $publisherPin $logon $boot
                if($origin -isnot [bool] -or -not $origin -or -not (& $fresh)){return $false}
                & $transaction {param($r,$p) Write-CafeCleanEnrollmentRecord $r $p 'Committed'} $r $proof
                return $true
            }.GetNewClosure()
        }
        $guard={return ($state.Approved -and (& $fresh))}.GetNewClosure()
        $adapters=& $apply {param($a,$b,$c) New-CafeNativeCleanTaskAdapters $a $b $c} $plans[0] $plans[1] $guard
        $result=& $transaction {param($p,$a,$t) Invoke-CafeCleanEnrollmentAtRoot $p $a $t} $plans $authority $adapters
        if($result -cne 'Enrolled'){return $result}
        $shortcut='ShortcutNeedsReview'
        try{
            $canLink={
                try{
                    if($fence.SafeFileHandle.IsClosed -or $controllerLease.SafeFileHandle.IsClosed){return $false}
                    $current=& $transaction {param($r) Read-CafeCleanEnrollmentRecord $r 'Committed'} $r
                    return ($current.Nonce -ceq $proof.Nonce -and $current.TaskPairSha256 -ceq $proof.TaskPairSha256 -and
                        $current.ControllerSha256 -ceq $proof.ControllerSha256)
                }catch{return $false}
            }.GetNewClosure()
            $desktop=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopShortcutRoute.psm1') -DisableNameChecking -PassThru
            $route=& $desktop {param($sid,$digest) New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid $sid -AuthenticatedControllerSha256 $digest -ExplicitConsent} $owner $digest
            $shortcut=& $transaction {param($route,$check) Publish-CafeCleanDesktopAfterEnrollment $route $check} $route $canLink
        }catch{}
        return [pscustomobject]@{Status='Enrolled';DesktopShortcut=$shortcut}
    }catch{return 'EnrollmentNeedsReview'}
    finally{if($controllerLease){$controllerLease.Dispose()};if($fence){$fence.Dispose()}}
}

Export-ModuleMember -Function Test-CafeManagedHomeInstallInputs,Get-CafeManagedInstalledControllerEvidence,Initialize-CafeManagedHomeBaseline,Start-CafeManagedHomeBaseline,Get-CafeManagedHomeCleanEnrollmentEvidence
