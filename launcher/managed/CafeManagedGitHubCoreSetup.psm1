#Requires -Version 5.1
# The verifier is part of the independently delivered bootstrap, not a file
# from the setup archive. The setup artifact and its runtime are verified
# separately. The archive never includes its own trust authority.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Trust=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafeGitHubCoreSetupNames {
    @('core-setup.json',
      'launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1',
      'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1',
      'launcher/managed/CafeManagedGitHubReleaseLocator.psm1',
      'launcher/managed/CafeManagedInstallerAttestation.psm1',
      'launcher/managed/CafeManagedShortcut.psm1',
      'home-remote/managed/CafeManagedCore.psm1')
}
function New-CafeGitHubCoreSetupPolicy([string]$Version,[string]$SourceSha) {
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
    if($SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected independently approved setup source SHA.'}
    [pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';
        sourceRef=('refs/tags/cafe-github-core-v'+$Version);sourceSha=$SourceSha;signerSha=$SourceSha}
}
function Get-CafeGitHubCoreSetupIdentity([string]$Version,[string]$SourceSha) {
    return (ConvertTo-Json -Compress -InputObject ([ordered]@{
        schema=1;scope='CafeInternetCafeCoreSetup';version=$Version;sourceSha=$SourceSha
    }))
}
function Read-CafeGitHubCoreSetupArchive([byte[]]$Bytes,[string]$Version,[string]$SourceSha) {
    $null=New-CafeGitHubCoreSetupPolicy $Version $SourceSha
    if($Bytes.Length -lt 1 -or $Bytes.Length -gt 2MB){throw 'Unexpected Core setup archive length.'}
    $allowed=@(Get-CafeGitHubCoreSetupNames)
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new($Bytes,$false)
    $zip=$null
    try{
        $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$false)
        if($zip.Entries.Count -ne $allowed.Count){throw 'Unexpected Core setup file count.'}
        $files=@{};$total=0L
        foreach($entry in $zip.Entries){
            $name=$entry.FullName
            $attrs=$entry.ExternalAttributes
            $max=if($name -ceq 'core-setup.json'){1KB}else{256KB}
            if($name -cnotin $allowed -or $files.ContainsKey($name) -or
               ($attrs -band 0xf0000000) -notin @(0,(-2147483648)) -or ($attrs -band 0x410) -ne 0 -or
               $entry.Length -lt 1 -or $entry.Length -gt $max){throw 'Invalid or duplicate Core setup member.'}
            $total+=$entry.Length
            if($total -gt 2MB){throw 'Core setup exceeds its extraction budget.'}
            $f=$entry.Open()
            try{$files[$name]=& $script:Core {param($s,$n) ,(Read-CafeManagedExactStream $s $n)} $f ([int]$entry.Length)}
            finally{$f.Dispose()}
        }
        if($script:Utf8.GetString($files['core-setup.json']) -cne (Get-CafeGitHubCoreSetupIdentity $Version $SourceSha)){
            throw 'Core setup family, version or source identity differs.'
        }
        return $files
    }finally{if($zip){$zip.Dispose()};$memory.Dispose()}
}

function Get-CafeVerifiedCoreSetupFiles($Inputs) {
    $policy=New-CafeGitHubCoreSetupPolicy $Inputs.Version $Inputs.ApprovedSourceSha
    $leases=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $archive=& $script:Trust {
            param($i,$p,$handles)
            $null=Hold-CafeAttestedInput $i.VerifierPath 'gh.exe' 128MB $i.IndependentVerifierSha256 $handles
            $null=Hold-CafeAttestedInput $i.TrustedRootPath 'trusted-root.jsonl' 2MB $i.IndependentRootSha256 $handles
            $sig=Get-AuthenticodeSignature -LiteralPath $i.VerifierPath
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){
                throw 'An independently pinned, Windows-signed GitHub CLI is required.'
            }
            $file=[IO.FileStream]::new((Assert-CafeAttestedInput $i.ArchivePath 'cafe-core-setup.zip'),'Open','Read','Read')
            $handles.Add($file)
            $proof=[IO.FileStream]::new((Assert-CafeAttestedInput $i.ProofPath 'core-setup-proof.jsonl'),'Open','Read','Read')
            $handles.Add($proof)
            if($file.Length -lt 1 -or $file.Length -gt 2MB -or $proof.Length -lt 1 -or $proof.Length -gt 4MB){
                throw 'Unexpected Core setup archive or proof length.'
            }
            $args=Get-CafeAttestationArguments $p $i.ArchivePath $i.TrustedRootPath $i.ProofPath
            if(-not (Invoke-CafeAttestationVerifier $i.VerifierPath $args ([IO.Path]::GetDirectoryName($i.VerifierPath)))){
                throw 'The exact Internet Cafe setup build proof did not verify.'
            }
            return $file
        } $Inputs $policy $leases
        $bytes=& $script:Core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $archive
        # Execute/extract only these already verified bytes, never reread the
        # archive path after releasing the held files.
        Read-CafeGitHubCoreSetupArchive $bytes $Inputs.Version $Inputs.ApprovedSourceSha
    }finally{foreach($lease in $leases){$lease.Dispose()}}
}

function Write-CafeVerifiedCoreRedirectReceipt([string]$Root,[string]$Owner,$Plan,[scriptblock]$BeforeCommit) {
    # Invoked only by the authenticated setup wrapper. Its exact original
    # verified archive reconstructs the enrollment's stable entry and pins.
    # Do not accept an arbitrary installed entry as a trusted bootstrap.
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Plan.Digest -cnotmatch '\A[a-f0-9]{64}\z'){
        throw 'Invalid existing Core route identity.'
    }
    $receipt=Join-Path $Root 'github-core-portable-redirect.v1'
    $bindings=[ordered]@{'entry\cafe.bat'=$Plan.Digest}
    foreach($leaf in $Plan.Pins.Keys){$bindings['github-core\'+$leaf]=$Plan.Pins[$leaf]}
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    $scratch=$null
    try{
        foreach($name in $bindings.Keys){
            $path=Join-Path $Root $name
            & $script:Core {param($p) Assert-CafeManagedPath $p} $path
            $file=[IO.FileStream]::new($path,'Open','Read','Read');$held.Add($file)
            if($file.Length -lt 1 -or $file.Length -gt 256KB){throw 'Unexpected existing Core entry size.'}
            $bytes=& $script:Core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $file
            if((& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes) -cne $bindings[$name]){
                throw 'The existing Core desktop was not assembled from the independently verified setup.'
            }
        }
        $ready=& $BeforeCommit
        if($ready -isnot [bool] -or -not $ready){throw 'Missing proof of active Core runtime.'}
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $receipt
        Add-Type -AssemblyName System.Security
        $entropy=$script:Utf8.GetBytes('CafeGitHubCorePortableRedirect-v1|'+$Root.ToUpperInvariant())
        $raw=$script:Utf8.GetBytes((ConvertTo-Json -InputObject ([ordered]@{schema=1;owner=$Owner;family='Core';entrySha256=$Plan.Digest}) -Compress))
        if([IO.File]::Exists($receipt)){
            $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 16KB)} $receipt
            $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
            if([Convert]::ToBase64String($clear) -cne [Convert]::ToBase64String($raw)){throw 'An existing redirect binding differs.'}
            return 'CorePortableRedirectAlreadyEnabled'
        }
        $sealed=[Security.Cryptography.ProtectedData]::Protect($raw,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $scratch=Join-Path $Root ('.github-core-redirect-'+[guid]::NewGuid().ToString('N'))
        $file=[IO.FileStream]::new($scratch,'CreateNew','Write','None')
        try{$file.Write($sealed,0,$sealed.Length);$file.Flush($true)}finally{$file.Dispose()}
        # Atomic create-only: do not overwrite a concurrent receipt.
        [IO.File]::Move($scratch,$receipt)
        return 'CorePortableRedirectEnabled'
    }finally{
        if($scratch){[IO.File]::Delete($scratch)}
        foreach($file in $held){$file.Dispose()}
    }
}
function Publish-CafeVerifiedCoreRepairShortcut($Installer,[string]$Root,[string]$Desktop,$Plan,[string]$ReceiptStatus) {
    if($ReceiptStatus -cnotin @('CorePortableRedirectEnabled','CorePortableRedirectAlreadyEnabled')){throw 'Verified Core redirect receipt is required.'}
    $shortcut=Import-Module (Join-Path ([IO.Path]::GetDirectoryName($Installer.Path)) 'CafeManagedShortcut.psm1') -PassThru -DisableNameChecking
    $result=& $shortcut {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $Root $Desktop $Plan.Digest
    [pscustomobject]@{Status=$ReceiptStatus;Shortcut=$result.Status}
}
function Enable-CafeExistingCoreRedirect($Installer,$Inputs) {
    $account=& $Installer {Get-CoreProfile}
    $parent=$account.Parent
    & $Installer {param($p) Assert-CoreMode $p} $parent
    $root=Join-Path $parent 'Managed'
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $root
    $trust=Join-Path $root 'github-core\trust'
    # An independently upgraded entry preserves the original enrollment
    # identity even though the current setup archive has a newer source.
    $version=if($Inputs.ContainsKey('EnrollmentVersion')){$Inputs.EnrollmentVersion}else{$Inputs.Version}
    $source=if($Inputs.ContainsKey('EnrollmentSourceSha')){$Inputs.EnrollmentSourceSha}else{$Inputs.ApprovedSourceSha}
    if((& $script:Core {param($v) Get-CafeManagedVersion $v} $version) -gt (& $script:Core {param($v) Get-CafeManagedVersion $v} $Inputs.Version)){throw 'Enrollment cannot be newer than the verified stable setup.'}
    $policy=@{Family='Core';Version=$version;MinimumVersion=$Inputs.MinimumVersion;ApprovedSourceSha=$source;
        VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');
        IndependentVerifierSha256=$Inputs.IndependentVerifierSha256;IndependentRootSha256=$Inputs.IndependentRootSha256}
    $plan=& $Installer {param($o,$p) New-CoreEntryPlan $o $p} $account.Owner $policy
    $lockPath=Join-Path $root 'github-core-desktop.lock'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $lockPath
    $lock=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
    $windowLease=$null;$slot=$null
    try{
        $window=Join-Path $root 'github-core-live-window.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $window
        $windowLease=[IO.FileStream]::new($window,'OpenOrCreate','ReadWrite','None')
        $maintenance=Join-Path $root 'github-core-entry-maintenance.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $maintenance
        if(& $script:Core {param($p) Test-CafeManagedExists $p} $maintenance){return 'CoreEntryRecoveryRequired'}
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        $state=& $Installer {param($r,$p,$o) Read-CoreState (New-CoreStateContext $r $p $o)} $root $policy $account.Owner
        $slot=& $Installer {param($p,$v,$s) Open-CoreDesktopSlot $p $v $s} $policy $state.Active $state.Source
        $null=& $Installer {param($s) Get-CoreLauncherScript $s} $slot
        $receiptStatus=Write-CafeVerifiedCoreRedirectReceipt $root $account.Owner $plan {
            & $Installer {param($p) Assert-CoreMode $p} $parent
            if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){throw 'Cafe became busy.'}
            return $true
        }
        if($Inputs.ContainsKey('RepairDesktopShortcut') -and $Inputs.RepairDesktopShortcut){
            return (Publish-CafeVerifiedCoreRepairShortcut $Installer $root ([Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)) $plan $receiptStatus)
        }
        return $receiptStatus
    }finally{if($slot){$slot.Dispose()};if($windowLease){$windowLease.Dispose()};$lock.Dispose()}
}

function Invoke-CafeTrustedCoreSetupUpdate {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$ArchivePath,[Parameter(Mandatory)][string]$ProofPath,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
        [string]$ReleaseDirectory,[string]$MinimumVersion,
        [ValidatePattern('\A[0-9.]+\z')][string]$EnrollmentVersion,[ValidatePattern('\A[a-f0-9]{40}\z')][string]$EnrollmentSourceSha,
        [switch]$Install,[switch]$ApprovedUnpublishedPilot,[switch]$RepairPortableRedirect,[switch]$RepairDesktopShortcut
    )
    # Verify-only is the default. No first-install authority is inferred from a
    # successful legacy BAT update, filenames, mutable metadata or setup proof.
    if($PSBoundParameters.ContainsKey('EnrollmentVersion') -ne $PSBoundParameters.ContainsKey('EnrollmentSourceSha') -or (($PSBoundParameters.ContainsKey('EnrollmentVersion') -or $PSBoundParameters.ContainsKey('EnrollmentSourceSha')) -and -not $RepairPortableRedirect)){throw 'Original enrollment version and source may only be supplied together for verified existing entry repair.'}
    if($RepairDesktopShortcut -and -not $RepairPortableRedirect){throw 'Desktop shortcut repair requires verified existing redirect repair.'}
    if($Install -and $RepairPortableRedirect){throw 'Choose installation or existing redirect repair, not both.'}
    if($ApprovedUnpublishedPilot -and -not $Install){throw 'The pilot flag is for explicit local installation only.'}
    $files=Get-CafeVerifiedCoreSetupFiles $PSBoundParameters
    if(-not $Install -and -not $RepairPortableRedirect){
        return [pscustomobject]@{Status='CoreSetupProofVerifiedNotInstalled';Version=$Version;SourceSha=$ApprovedSourceSha;Files=$files.Count}
    }
    if(-not $MinimumVersion -or ($Install -and -not $ReleaseDirectory)){throw 'An independently approved Core version floor and, for installation, runtime are required.'}
    if(-not [Environment]::UserInteractive -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
       $env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return 'NotAuthorized'}
    $operation=if($RepairDesktopShortcut){'Repair the verified existing Core redirect and Desktop shortcut'}elseif($RepairPortableRedirect){'Enable portable redirects to the existing verified Core entry'}else{'Update Cafe and set up the official copy and Desktop shortcut'}
    if(-not $PSCmdlet.ShouldProcess('This Windows account',$operation)){return 'NotApproved'}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'NotAuthorized'}
    $base=& $script:Core {param($p) Get-CafeManagedRoot $p} $local
    $scratch=Join-Path $base ('.cafe-core-trusted-setup-'+[guid]::NewGuid().ToString('N'))
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $scratch
    if([IO.Directory]::Exists($scratch)){throw 'Core installation scratch already exists.'}
    $null=[IO.Directory]::CreateDirectory($scratch)
    $paths=[Collections.Generic.List[string]]::new()
    $dirs=[Collections.Generic.List[string]]::new();$dirs.Add($scratch)
    $holds=[Collections.Generic.List[IO.FileStream]]::new()
    $m=$null
    try{
        foreach($name in @(Get-CafeGitHubCoreSetupNames)){
            if($name -ceq 'core-setup.json'){continue}
            $path=Join-Path $scratch $name.Replace('/','\')
            $parent=[IO.Path]::GetDirectoryName($path)
            $new=[Collections.Generic.List[string]]::new()
            for($d=$parent;-not [IO.Directory]::Exists($d);$d=[IO.Path]::GetDirectoryName($d)){$new.Add($d)}
            for($i=$new.Count-1;$i -ge 0;$i--){
                $null=[IO.Directory]::CreateDirectory($new[$i]);$dirs.Add($new[$i])
            }
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $parent
            $writer=[IO.FileStream]::new($path,'CreateNew','Write','None')
            $paths.Add($path)
            $bytes=[byte[]]$files[$name]
            try{$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
            $held=[IO.FileStream]::new($path,'Open','Read','Read');$holds.Add($held)
            $readback=& $script:Core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $held
            if((& $script:Core {param($b) Get-CafeManagedSHA $b} $readback) -cne
               (& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes)){throw 'Core setup file changed.'}
        }
        $m=Import-Module (Join-Path $scratch 'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -DisableNameChecking
        if($RepairPortableRedirect){return (Enable-CafeExistingCoreRedirect $m $PSBoundParameters)}
        $options=@{Version=$Version;MinimumVersion=$MinimumVersion;ApprovedSourceSha=$ApprovedSourceSha;ApprovedUnpublishedPilot=[bool]$ApprovedUnpublishedPilot;
            ReleaseDirectory=$ReleaseDirectory;VerifierPath=$VerifierPath;TrustedRootPath=$TrustedRootPath;
            IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
        & $m {param($p) Install-CafeGitHubCoreFirst @p -ExplicitConsent -Confirm:$false} $options
    }finally{
        if($m){Remove-Module $m}
        foreach($held in $holds){$held.Dispose()}
        for($i=$paths.Count-1;$i -ge 0;$i--){
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $paths[$i]
            [IO.File]::Delete($paths[$i])
        }
        for($i=$dirs.Count-1;$i -ge 0;$i--){
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $dirs[$i]
            [IO.Directory]::Delete($dirs[$i],$false)
        }
    }
}
Export-ModuleMember -Function Invoke-CafeTrustedCoreSetupUpdate
