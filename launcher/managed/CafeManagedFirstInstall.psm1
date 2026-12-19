#Requires -Version 5.1
# Run only inside an independently authenticated installer. A legacy BAT
# hash, runtime manifest, or downloaded key cannot authorize this entry point.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$utf8=[Text.UTF8Encoding]::new($false,$true)
$corePath=Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1'
$provisionPath=Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedBootstrapProvision.psm1'
$routerText="@echo off`r`n@if not exist ""%~dp0..\shared-launch.json"" exit /b 31`r`n@""%~dp0verified-cafe.bat""`r`n"

function Assert-CafeFirstPath([string]$Path,[bool]$Directory,[switch]$Missing) {
    if($Path -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$'){throw 'Expected a local drive path.'}
    $path=[IO.Path]::GetFullPath($Path)
    if(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($path))).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Managed Cafe requires a fixed local drive.'
    }
    for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        try{$a=[IO.File]::GetAttributes($p)}
        catch [IO.FileNotFoundException] {if($Missing){continue};throw}
        catch [IO.DirectoryNotFoundException] {if($Missing){continue};throw}
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $path)){
            throw 'Managed Cafe setup does not use redirected paths.'
        }
    }
    return $path
}

function Test-CafeFirstExists([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException] {return $false}
    catch [IO.DirectoryNotFoundException] {return $false}
}

function Read-CafeFirstBytes([string]$Path,[int]$Max) {
    $path=Assert-CafeFirstPath $Path $false
    $stream=[IO.FileStream]::new($path,'Open','Read','Read')
    try{
        if($stream.Length -lt 1 -or $stream.Length -gt $Max){throw 'Unexpected input size.'}
        $bytes=[byte[]]::new([int]$stream.Length)
        for($at=0;$at -lt $bytes.Length;$at+=$n){
            $n=$stream.Read($bytes,$at,$bytes.Length-$at)
            if($n -le 0){throw 'Input unavailable.'}
        }
        return ,$bytes
    }finally{$stream.Dispose()}
}

function Get-CafeFirstHash([byte[]]$Bytes) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}

function Assert-CafeFirstEligible([string]$Parent) {
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
       $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){throw 'This launcher session cannot enroll the managed copy.'}
    if(Test-CafeFirstExists (Join-Path $Parent 'HomeRemote\Device.json')){
        throw 'Use the separate Home migration. No pairing was changed.'
    }
    $settings=Join-Path $Parent 'DeviceSettings.json'
    if(Test-CafeFirstExists $settings){
        $device=$utf8.GetString((Read-CafeFirstBytes $settings 1MB)) | ConvertFrom-Json
        $mode=$device.PSObject.Properties['Environment']
        if(-not $mode -or $mode.Value -cne 'InternetCafe'){throw 'Only Internet Cafe mode is eligible for core setup.'}
    }
}

function Install-CafeFirstCoreAtRoot {
    param([string]$Root,[string]$RuntimeDirectory,[string]$GenerationDirectory,[byte[]]$PublisherBytes,
          [string]$PublisherPin,[string]$Version,[scriptblock]$CanActivate,
          [string]$ForegroundSource,[string]$ForegroundOwnerSid,[ref]$PublishedRouteDigest)
    $root=Assert-CafeFirstPath $Root $true -Missing
    $parent=Split-Path -Parent $root
    Assert-CafeFirstEligible $parent
    # Check key bytes before creating the user's managed store.
    if((Get-CafeFirstHash $PublisherBytes) -cne $PublisherPin){throw 'Publisher did not match the independently approved pin.'}
    [void][IO.Directory]::CreateDirectory($parent)
    $lockPath=Assert-CafeFirstPath (Join-Path $parent 'managed-first-install.lock') $false -Missing
    $lock=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
    $stage=$null
    try{
        # Existing, partial, or previously enrolled roots belong to separate repair.
        # Never silently change the publisher or replace a cached launcher.
        if(Test-CafeFirstExists $root){return 'AlreadyProvisioned'}
        if((& $CanActivate) -ne $true){return 'DeferredBusy'}
        $stageProfile=Assert-CafeFirstPath (Join-Path $parent ('.managed-stage-'+[guid]::NewGuid().ToString('N'))) $true -Missing
        if(Test-CafeFirstExists $stageProfile){throw 'Staging directory already exists.'}
        $stage=Join-Path $stageProfile 'CafeLauncher\Managed'
        [void][IO.Directory]::CreateDirectory($stage)
        [IO.File]::WriteAllBytes((Join-Path $stage 'publisher-key.xml'),$PublisherBytes)
        $bootstrap=Import-Module -Name $provisionPath -DisableNameChecking -PassThru -Force
        $generation=& $bootstrap {
            param($store,$bundle,$pin)
            Install-CafeSharedEntryAtRoot $store $bundle $pin
        } $stage $GenerationDirectory $PublisherPin
        if($generation.Status -cne 'GenerationReady'){throw 'Signed shared launcher generation could not be staged.'}
        $coreText=$utf8.GetString((Read-CafeFirstBytes $corePath 256KB)).Replace("`r`n","`n")
        $digest=Get-CafeFirstHash ($utf8.GetBytes($coreText))
        if($digest -cne $generation.CoreSha256){throw 'Signed generation does not match this reviewed installer.'}
        $core=New-Module -Name CafeFirstInstallCore -ScriptBlock ([scriptblock]::Create($coreText))
        $runtime=Assert-CafeFirstPath $RuntimeDirectory $true
        $staged=& $core {
            param($root,$runtime)
            Stage-CafeManagedRelease -Root $root -CoreOnly `
                -ManifestPath (Join-Path $runtime 'cafe-core-runtime.manifest.json') `
                -SignaturePath (Join-Path $runtime 'cafe-core-runtime.manifest.sig') `
                -PackagePath (Join-Path $runtime 'cafe-core-runtime.zip')
        } $stage $runtime
        if($staged.Status -cne 'Staged' -or $staged.Version -cne $Version){
            throw 'The signed runtime was invalid or did not match the approved version.'
        }
        $source=Read-CafeFirstBytes $staged.LauncherPath 4MB
        if((Get-CafeFirstHash $source) -cne $staged.LauncherSha256){throw 'Staged Cafe did not match the signed manifest.'}
        $lines=$utf8.GetString($source) -split '\r?\n'
        $header=@($lines | Select-Object -First 32)
        $pinPattern='\x24pin='''+$generation.ResolverSha256+''''
        if($header -cnotcontains '# CAFE_SHARED_MANAGED_V1' -or -not ($header -cmatch $pinPattern)){
            throw 'The signed Cafe launcher and shared bootstrap do not match.'
        }
        $marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
        if($marker -lt 1 -or $marker -ge $lines.Count-1){throw 'Signed launcher is not a valid Cafe BAT.'}
        $errors=$null
        $null=[Management.Automation.Language.Parser]::ParseInput(($lines[($marker+1)..($lines.Count-1)] -join "`r`n"),[ref]$null,[ref]$errors)
        if($errors -and $errors.Count){throw 'Signed launcher did not pass the PowerShell parse check.'}
        $entry=Join-Path $stage 'entry'
        [void][IO.Directory]::CreateDirectory($entry)
        [IO.File]::WriteAllBytes((Join-Path $entry 'verified-cafe.bat'),$source)
        $route=[Text.Encoding]::ASCII.GetBytes($routerText)
        if($ForegroundSource){
            $sourceRoot=Assert-CafeFirstPath $ForegroundSource $true
            $leaf=Assert-CafeFirstPath (Join-Path $sourceRoot 'launcher\managed\CafeManagedCoreLaunchProvision.psm1') $false
            $foreground=Import-Module $leaf -DisableNameChecking -PassThru -Force
            $plan=& $foreground {
                param($r,$owner,$p,$resolver,$launcher)
                New-CafeManagedForegroundPlan -AuthenticatedSourceRoot $r -OwnerSid $owner -PublisherPin $p -ResolverPin $resolver -StableLauncherPin $launcher
            } $sourceRoot $ForegroundOwnerSid $PublisherPin $generation.ResolverSha256 $staged.LauncherSha256
            & $foreground {
                param($r,$plan)
                Copy-CafeManagedForegroundClosure -StagedRoot $r -Plan $plan
                if(-not (Test-CafeManagedForegroundClosure -Root $r -Plan $plan)){throw 'Foreground closure did not verify.'}
            } $stage $plan
            $route=$plan.Router
        }
        [IO.File]::WriteAllBytes((Join-Path $entry 'cafe.bat'),$route)
        $switched=& $core {
            param($root,$version)
            Switch-CafeManagedRelease -Root $root -Version $version -CoreOnly -IdleCheck { $true }
        } $stage $Version
        if($switched.Status -cne 'Activated'){throw 'Signed launcher could not be selected.'}
        $confirmed=& $core {
            param($root,$version)
            Confirm-CafeManagedRelease -Root $root -Version $version -CoreOnly
        } $stage $Version
        if($confirmed.Status -cne 'Confirmed'){throw 'Signed store could not be confirmed.'}
        [IO.File]::WriteAllText((Join-Path $stage 'shared-launch.json'),
            ('{"schema":1,"distribution":"InternetCafe","publisherKeySha256":"'+$PublisherPin+'"}'),$utf8)
        # Exercise the same pinned resolver before the fixed root becomes visible.
        # The resolver returns verified bytes; setup does not execute the GUI.
        $resolver=Read-CafeFirstBytes (Join-Path $stage ("shared-bootstrap\"+$generation.ResolverSha256+'.ps1')) 64KB
        if((Get-CafeFirstHash $resolver) -cne $generation.ResolverSha256){throw 'Resolver changed before the launch check.'}
        $saved=$env:LOCALAPPDATA
        $selection=$null
        try{
            $env:LOCALAPPDATA=$stageProfile
            $selection=& ([scriptblock]::Create($utf8.GetString($resolver))) -Root $stage
            if(-not $selection -or $selection.Session -isnot [IO.FileStream] -or
               $selection.Path -ine $staged.LauncherPath -or -not $selection.Lines.Count){
                throw 'Verified launcher selection failed.'
            }
        }finally{
            if($selection -and $selection.Session -is [IO.FileStream]){$selection.Session.Dispose()}
            $env:LOCALAPPDATA=$saved
        }
        Assert-CafeFirstEligible $parent
        if((& $CanActivate) -ne $true){return 'DeferredBusy'}
        [IO.Directory]::Move($stage,$root)
        $stage=$null
        try{
            [IO.Directory]::Delete((Join-Path $stageProfile 'CafeLauncher'),$false)
            [IO.Directory]::Delete($stageProfile,$false)
        }catch{} # only our empty scratch directories
        if($null -ne $PublishedRouteDigest){$PublishedRouteDigest.Value=Get-CafeFirstHash $route}
        return 'Installed'
    }finally{
        # Scratch is isolated and never consulted by a BAT. Keep it for review
        # after failure instead of recursively deleting an unknown directory tree.
        $lock.Dispose()
    }
}

function Install-CafeManagedFirstCore {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$RuntimeDirectory,
          [Parameter(Mandatory)][string]$GenerationDirectory,
          [Parameter(Mandatory)][string]$PublisherPublicKeyPath,
          [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{64}$')][string]$IndependentPublisherPin,
          [Parameter(Mandatory)][ValidatePattern('^\d{4}\.\d{2}\.\d{2}\.\d+$')][string]$ExpectedVersion,
          [string]$AuthenticatedForegroundSource,[string]$ForegroundOwnerSid)
    if(-not $PSCmdlet.ShouldProcess('The current Windows account','Install the verified Internet Cafe copy')){return 'NotApproved'}
    if($AuthenticatedForegroundSource){
        $id=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{
            if($id.IsSystem -or $id.User.Value -cne $ForegroundOwnerSid -or
               ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Wrong foreground owner.'}
        }finally{$id.Dispose()}
    }
    $root=Join-Path $env:LOCALAPPDATA 'CafeLauncher\Managed'
    $routeDigest=$null
    $foreground=@{ForegroundSource=$AuthenticatedForegroundSource;ForegroundOwnerSid=$ForegroundOwnerSid;PublishedRouteDigest=([ref]$routeDigest)}
    $result=Install-CafeFirstCoreAtRoot @foreground -Root $root -RuntimeDirectory $RuntimeDirectory `
        -GenerationDirectory $GenerationDirectory -PublisherBytes (Read-CafeFirstBytes $PublisherPublicKeyPath 8192) `
        -PublisherPin $IndependentPublisherPin -Version $ExpectedVersion -CanActivate {
            [Environment]::UserInteractive -and -not @(Get-Process -Name cs2 -ErrorAction SilentlyContinue).Count
        }
    if($result -cne 'Installed'){return [pscustomobject]@{Status=$result;Shortcut='NotAttempted'}}
    $shortcut='PublishFailed'
    try{
        $publisher=Import-Module (Join-Path $PSScriptRoot 'CafeManagedShortcut.psm1') -DisableNameChecking -PassThru -Force
        $shortcut=(& $publisher {
            param($root,$digest)
            Publish-CafeManagedDesktopShortcut -Root $root -PinnedEntrySha256 $digest
        } $root $routeDigest).Status
    }catch{} # A shortcut collision or inaccessible Desktop cannot corrupt the signed store.
    return [pscustomobject]@{Status='Installed';Shortcut=$shortcut}
}

Export-ModuleMember -Function Install-CafeManagedFirstCore
