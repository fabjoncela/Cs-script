#Requires -Version 5.1
# Review-only handoff seam. A receipt records consent; it is not release trust.
# The future updater must source installer, signer and publisher pins from
# separately authenticated policy and may not infer setup consent from old Yes.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$receiptLifetime=[TimeSpan]::FromMinutes(5).Ticks
$codec=[Text.UTF8Encoding]::new($false,$true)

function New-CafeBridgeResult([string]$Status){[pscustomobject]@{Status=$Status}}
function Get-CafeBridgeClock {[DateTime]::UtcNow.Ticks}
function Get-CafeBridgeProfile {
    if($env:OS -cne 'Windows_NT' -or -not [Environment]::UserInteractive){return $null}
    $identity=$null;$process=$null
    try{
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        $process=[Diagnostics.Process]::GetCurrentProcess()
        $sid=$identity.User.Value
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if($local -and $local -ieq $env:LOCALAPPDATA -and $process.SessionId -ne 0 -and
           $sid -cnotin @('S-1-5-18','S-1-5-19','S-1-5-20') -and
           -not ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            return [pscustomobject]@{Local=$local;Sid=$sid}
        }
    }finally{if($identity){$identity.Dispose()};if($process){$process.Dispose()}}
}
function Test-CafeBridgeExists([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
}
function Assert-CafeBridgePath([string]$Path,[bool]$Directory,[switch]$Missing) {
    if($Path -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$' -or [IO.Path]::GetFullPath($Path) -ine $Path -or
       ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Expected a canonical fixed local path.'
    }
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        try{$a=[IO.File]::GetAttributes($p)}
        catch [IO.FileNotFoundException]{if($Missing){continue};throw}
        catch [IO.DirectoryNotFoundException]{if($Missing){continue};throw}
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $Path)){
            throw 'Cafe update handoff refuses redirected paths.'
        }
    }
    return $Path
}
function Read-CafeBridgeBytes([string]$Path,[int]$Limit) {
    $stream=[IO.FileStream]::new((Assert-CafeBridgePath $Path $false),'Open','Read','Read')
    try{
        if($stream.Length -lt 1 -or $stream.Length -gt $Limit){throw 'Unexpected handoff input size.'}
        $bytes=[byte[]]::new([int]$stream.Length)
        for($i=0;$i -lt $bytes.Length;$i+=$n){
            $n=$stream.Read($bytes,$i,$bytes.Length-$i)
            if($n -le 0){throw 'Handoff input changed.'}
        }
        return ,$bytes
    }finally{$stream.Dispose()}
}
function Get-CafeBridgeHash([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Test-CafeBridgeMode([string]$Parent){
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
       $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return $false}
    $null=Assert-CafeBridgePath $Parent $true -Missing
    if((Test-CafeBridgeExists (Join-Path $Parent 'HomeRemote\Device.json')) -or
       (Test-CafeBridgeExists (Join-Path $Parent 'Managed'))){return $false}
    $settings=Join-Path $Parent 'DeviceSettings.json'
    if(-not (Test-CafeBridgeExists $settings)){return $true}
    $property=($codec.GetString((Read-CafeBridgeBytes $settings 1MB)) | ConvertFrom-Json).PSObject.Properties['Environment']
    return ($property -and $property.Value -ceq 'InternetCafe')
}
function Test-CafeBridgePolicy([string]$Version,[string[]]$Hashes){
    return ($Version -cmatch '^\d{4}\.\d{2}\.\d{2}\.\d{1,9}$' -and $Hashes.Count -eq 4 -and
            -not @($Hashes | Where-Object {$_ -cnotmatch '^[a-f0-9]{64}$'}).Count)
}
function Test-CafeBridgeLauncher([string]$Path,[string]$Version,[string]$Hash){
    if([IO.Path]::GetExtension($Path) -ine '.bat'){return $false}
    $bytes=Read-CafeBridgeBytes $Path 4MB
    if((Get-CafeBridgeHash $bytes) -cne $Hash){return $false}
    $text=$codec.GetString($bytes)
    $header=@(($text -split '\r?\n') | Select-Object -First 32)
    $releases=[regex]::Matches($text,'(?m)^# CAFE_RELEASE=([0-9.]+)\r?$')
    return ($header.Count -gt 0 -and $header[0] -ceq '@echo off' -and
            $header -ccontains '# CAFE_UPDATE_MANAGED_PROMPT_V1' -and
            $header -ccontains '# CAFE_SHARED_MANAGED_V1' -and $releases.Count -eq 1 -and
            $releases[0].Groups[1].Value -ceq $Version)
}
function Open-CafeBridgeLock([string]$State){
    return [IO.FileStream]::new((Assert-CafeBridgePath (Join-Path $State 'receipt.lock') $false -Missing),'OpenOrCreate','ReadWrite','None')
}
function Read-CafeBridgeReceipt([string]$Path){
    $receipt=$codec.GetString((Read-CafeBridgeBytes $Path 4096)) | ConvertFrom-Json
    $members=@('schema','userSid','created','version','launcherPath','launcherSha','installerSha','signerSha','publisherSha','trust')
    $actual=$receipt.PSObject.Properties.Name
    if(@($actual).Count -ne $members.Count -or @($members|Where-Object {$_ -cnotin $actual}).Count -or
       $receipt.schema -isnot [int] -or $receipt.schema -ne 2){throw 'Malformed update receipt.'}
    foreach($field in $members|Where-Object {$_ -cne 'schema'}){
        if($receipt.$field -isnot [string]){throw 'Malformed update receipt.'}
    }
    if($receipt.created -cnotmatch '^\d{1,19}$'){throw 'Malformed update receipt.'}
    return $receipt
}
function Save-CafeManagedUpdateBridgeReceipt {
    [CmdletBinding()]
    param([switch]$ManagedSetupExplicitlyAccepted,[switch]$VerifiedUpdateReplaced,
          [string]$LauncherPath,[string]$ExpectedVersion,[string]$InstalledLauncherSha256,
          [string]$AuthenticatedInstallerSha256,[string]$IndependentSignerSha256,[string]$IndependentPublisherSha256,[switch]$UseGitHubAttestation)
    if(-not $ManagedSetupExplicitlyAccepted -or -not $VerifiedUpdateReplaced){return (New-CafeBridgeResult 'NoEligibleConsent')}
    if(-not (Test-CafeBridgePolicy $ExpectedVersion @($InstalledLauncherSha256,$AuthenticatedInstallerSha256,$IndependentSignerSha256,$IndependentPublisherSha256))){
        return (New-CafeBridgeResult 'UntrustedPolicy')
    }
    $lock=$null;$temp=$null
    try{
        $profile=Get-CafeBridgeProfile
        if(-not $profile){return (New-CafeBridgeResult 'NotEligible')}
        $parent=Join-Path $profile.Local 'CafeLauncher'
        if(-not (Test-CafeBridgeMode $parent)){return (New-CafeBridgeResult 'NotEligible')}
        if(-not (Test-CafeBridgeLauncher $LauncherPath $ExpectedVersion $InstalledLauncherSha256)){return (New-CafeBridgeResult 'LauncherMismatch')}
        $state=Assert-CafeBridgePath (Join-Path $parent 'UpdateBridge') $true -Missing
        [void][IO.Directory]::CreateDirectory($state)
        $null=Assert-CafeBridgePath $state $true
        $lock=Open-CafeBridgeLock $state
        $record=Join-Path $state 'pending.json'
        if(Test-CafeBridgeExists $record){
            # Only a fresh confirmed update may retire a valid expired receipt.
            # Do not overwrite malformed or active state.
            $old=Read-CafeBridgeReceipt $record
            $now=Get-CafeBridgeClock
            $oldTicks=[long]$old.created
            if($old.userSid -cne $profile.Sid -or $oldTicks -ge $now -or $now-$oldTicks -lt $receiptLifetime){
                return (New-CafeBridgeResult 'ReceiptAlreadyPresent')
            }
            [IO.File]::Delete($record)
        }
        $trust=if($UseGitHubAttestation){'GitHubAttestation'}else{'Authenticode'}
        $data=[ordered]@{schema=2;trust=$trust;userSid=$profile.Sid;created=[string](Get-CafeBridgeClock);version=$ExpectedVersion;
                        launcherPath=$LauncherPath;launcherSha=$InstalledLauncherSha256;installerSha=$AuthenticatedInstallerSha256;
                        signerSha=$IndependentSignerSha256;publisherSha=$IndependentPublisherSha256}
        $temp=Join-Path $state ('.receipt-'+[guid]::NewGuid().ToString('N')+'.tmp')
        $dataBytes=$codec.GetBytes(($data|ConvertTo-Json -Compress))
        if($dataBytes.Length -gt 4096){throw 'Receipt too large.'}
        $write=[IO.FileStream]::new($temp,'CreateNew','Write','None')
        try{$write.Write($dataBytes,0,$dataBytes.Length);$write.Flush($true)}finally{$write.Dispose()}
        [IO.File]::Move($temp,$record)
        $temp=$null
        return (New-CafeBridgeResult 'Recorded')
    }catch{return (New-CafeBridgeResult 'ReceiptNotRecorded')}
    finally{if($temp){try{[IO.File]::Delete($temp)}catch{}};if($lock){$lock.Dispose()}}
}
function Invoke-CafeBridgeTrustedInstaller([string]$Path,[string]$Hash,[string]$Signer){
    $trusted=Import-Module -Name (Assert-CafeBridgePath (Join-Path $PSScriptRoot 'CafeManagedInstallerTrust.psm1') $false) -PassThru -Force -DisableNameChecking
    & $trusted {
        param($file,$digest,$pin)
        Invoke-CafeVerifiedInstaller -InstallerPath $file -AuthenticatedArtifactSha256 $digest -IndependentSignerSha256 $pin -Confirm:$false
    } $Path $Hash $Signer
}
function Invoke-CafeBridgeAttestedInstaller([string]$Path,[string]$Version,[string]$Hash,[string]$Policy,[string]$Publisher){
    $trusted=Import-Module -Name (Assert-CafeBridgePath (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') $false) -PassThru -Force -DisableNameChecking
    & $trusted {
        param($file,$release,$digest,$policyPin,$publisherPin)
        Invoke-CafeAttestedInstaller -InstallerPath $file -ExpectedVersion $release -AuthenticatedArtifactSha256 $digest -IndependentPolicySha256 $policyPin -IndependentPublisherSha256 $publisherPin -Confirm:$false
    } $Path $Version $Hash $Policy $Publisher
}
function Invoke-CafeManagedUpdateBridge {
    [CmdletBinding()]
    param([string]$LauncherPath,[string]$ExpectedVersion,[string]$InstalledLauncherSha256,
          [string]$InstallerPath,[string]$AuthenticatedInstallerSha256,[string]$IndependentSignerSha256,
          [string]$PublisherPublicKeyPath,[string]$IndependentPublisherSha256,[switch]$UseGitHubAttestation)
    if(-not (Test-CafeBridgePolicy $ExpectedVersion @($InstalledLauncherSha256,$AuthenticatedInstallerSha256,$IndependentSignerSha256,$IndependentPublisherSha256))){
        return (New-CafeBridgeResult 'UntrustedPolicy')
    }
    $lock=$null
    try{
        $profile=Get-CafeBridgeProfile
        if(-not $profile){return (New-CafeBridgeResult 'NotEligible')}
        $parent=Join-Path $profile.Local 'CafeLauncher'
        if(-not (Test-CafeBridgeMode $parent)){return (New-CafeBridgeResult 'NotEligible')}
        $state=Assert-CafeBridgePath (Join-Path $parent 'UpdateBridge') $true -Missing
        $record=Join-Path $state 'pending.json'
        if(-not (Test-CafeBridgeExists $record)){return (New-CafeBridgeResult 'NoReceipt')}
        $lock=Open-CafeBridgeLock $state
        if(-not (Test-CafeBridgeExists $record)){return (New-CafeBridgeResult 'NoReceipt')}
        $receipt=Read-CafeBridgeReceipt $record
        $elapsed=(Get-CafeBridgeClock)-[long]$receipt.created
        if($elapsed -lt 0 -or $elapsed -ge $receiptLifetime){return (New-CafeBridgeResult 'ReceiptExpired')}
        $trust=if($UseGitHubAttestation){'GitHubAttestation'}else{'Authenticode'}
        if($receipt.trust -cne $trust -or $receipt.userSid -cne $profile.Sid -or $receipt.version -cne $ExpectedVersion -or
           $receipt.launcherPath -ine $LauncherPath -or $receipt.launcherSha -cne $InstalledLauncherSha256 -or
           $receipt.installerSha -cne $AuthenticatedInstallerSha256 -or $receipt.signerSha -cne $IndependentSignerSha256 -or
           $receipt.publisherSha -cne $IndependentPublisherSha256){return (New-CafeBridgeResult 'ReceiptMismatch')}
        if(-not (Test-CafeBridgeLauncher $LauncherPath $ExpectedVersion $InstalledLauncherSha256)){return (New-CafeBridgeResult 'LauncherMismatch')}
        if((Get-CafeBridgeHash (Read-CafeBridgeBytes $PublisherPublicKeyPath 8192)) -cne $IndependentPublisherSha256){
            return (New-CafeBridgeResult 'PublisherMismatch')
        }
        if(@(Get-Process -Name cs2 -ErrorAction SilentlyContinue).Count){return (New-CafeBridgeResult 'DeferredBusy')}
        if(-not (Test-CafeBridgeMode $parent)){return (New-CafeBridgeResult 'NotEligible')}
        # Delete under the exclusive lock BEFORE handing off. A crash, denial,
        # bad signer, or start failure does not permit a silent retry.
        [IO.File]::Delete($record)
        $lock.Dispose();$lock=$null
        $status=if($UseGitHubAttestation){
            # In this branch the receipt's signer binding is the independent
            # SHA-256 of the exact approved GitHub policy, not proof metadata.
            Invoke-CafeBridgeAttestedInstaller $InstallerPath $ExpectedVersion $AuthenticatedInstallerSha256 $IndependentSignerSha256 $IndependentPublisherSha256
        }else{
            Invoke-CafeBridgeTrustedInstaller $InstallerPath $AuthenticatedInstallerSha256 $IndependentSignerSha256
        }
        if($status -ceq 'InstallerStarted'){return (New-CafeBridgeResult 'InstallerStarted')}
        return (New-CafeBridgeResult 'InstallerNotStarted')
    }catch{return (New-CafeBridgeResult 'BridgeRefused')}
    finally{if($lock){$lock.Dispose()}}
}
Export-ModuleMember -Function Save-CafeManagedUpdateBridgeReceipt,Invoke-CafeManagedUpdateBridge
