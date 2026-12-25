#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Trust=Import-Module (Join-Path $PSScriptRoot '../managed/CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:ExpectedCompanion='44cea8dada56dcafabb2e2b7fd285b878c1fbd619147ce51f21fc7767c9d48e1'

function Assert-CenterInstallPath([string]$Path,[bool]$Directory,[switch]$AllowMissing){
    if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or [IO.Path]::GetFullPath($Path) -ine $Path -or
       [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -ne [IO.DriveType]::Fixed){throw 'Unsafe Control Center path.'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        try{$a=[IO.File]::GetAttributes($p)}
        catch [IO.FileNotFoundException]{if($AllowMissing){continue};throw}
        catch [IO.DirectoryNotFoundException]{if($AllowMissing){continue};throw}
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $Path)){throw 'Unsafe Control Center item.'}
    }
}
function Test-CenterInstallExists([string]$Path){
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
}
function Get-CenterInstallDigest([byte[]]$Bytes){
    $h=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$h.Dispose()}
}
function Read-CenterInstallHeld([IO.FileStream]$File){
    if($File.Length -lt 1 -or $File.Length -gt 128KB){throw 'Unexpected Control Center length.'}
    $bytes=[byte[]]::new([int]$File.Length)
    for($i=0;$i -lt $bytes.Length;$i+=$n){
        $n=$File.Read($bytes,$i,$bytes.Length-$i)
        if($n -lt 1){throw 'Truncated Control Center.'}
    }
    if($File.ReadByte() -ne -1){throw 'Control Center changed.'}
    return ,$bytes
}
function New-CenterShortcutArguments([string]$Path,[string]$Digest){
    # The shortcut executes only this fixed verifier, never unverified -File.
    # WScript.Shell truncates long shortcut argument strings. A compact
    # native PowerShell command preserves the complete path and digest.
    $body=@'
try{$ErrorActionPreference='Stop';$p='ENTRY_PATH';for($d=$p;$d;$d=[IO.Path]::GetDirectoryName($d)){if([IO.File]::GetAttributes($d)-band 1024){exit 3}};$f=[IO.File]::OpenRead($p);try{if($f.Length -lt 1 -or $f.Length -gt 131072){exit 3};$b=[IO.File]::ReadAllBytes($p)}finally{$f.Dispose()};$s=[Security.Cryptography.SHA256]::Create();try{$h=[BitConverter]::ToString($s.ComputeHash($b)).Replace('-','').ToLowerInvariant()}finally{$s.Dispose()};if($h -cne 'ENTRY_DIGEST'){exit 3};& ([scriptblock]::Create([Text.UTF8Encoding]::new($false,$true).GetString($b)))}catch{exit 3}
'@
    $body=$body.Replace('ENTRY_PATH',$Path.Replace("'","''")).Replace('ENTRY_DIGEST',$Digest)
    return '-NoProfile -STA -WindowStyle Hidden -Command "'+$body.Trim()+'"'

}
function Test-CenterShortcut($Shell,[string]$Link,[string]$Target,[string]$ExpectedArguments,[string]$Working){
    $lnk=$null
    try{
        Assert-CenterInstallPath $Link $false
        if(([IO.FileInfo]::new($Link)).Length -gt 64KB){return $false}
        $lnk=$Shell.CreateShortcut($Link)
        return ($lnk.TargetPath -ieq $Target -and $lnk.Arguments -ceq $ExpectedArguments -and $lnk.WorkingDirectory -ieq $Working -and
            $lnk.Description -ceq 'Cafe Control Center (verified)' -and $lnk.WindowStyle -eq 1 -and -not $lnk.Hotkey)
    }catch{return $false}
    finally{if($lnk -and [Runtime.InteropServices.Marshal]::IsComObject($lnk)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk)}}
}
function Install-CenterAt([string]$Root,[string]$Programs,[byte[]]$Bytes,[string]$Digest){
    # Private adapter; the exported entry obtains bytes only after build proof.
    if($Digest -cnotmatch '\A[a-f0-9]{64}\z' -or $Bytes.Length -lt 1 -or $Bytes.Length -gt 128KB -or
       (Get-CenterInstallDigest $Bytes) -cne $Digest){return 'CompanionRejected'}
    Assert-CenterInstallPath $Root $true -AllowMissing
    Assert-CenterInstallPath $Programs $true
    $directory=Join-Path $Root 'ControlCenter'
    $target=Join-Path $directory 'CafeControlCenter.ps1'
    $link=Join-Path $Programs 'Cafe Control Center.lnk'
    Assert-CenterInstallPath $directory $true -AllowMissing
    Assert-CenterInstallPath $target $false -AllowMissing
    $null=[IO.Directory]::CreateDirectory($directory)
    $shell=$null;$lock=$null;$scratch=$null;$held=$null;$pending=$null
    try{
        $gate=Join-Path $directory 'install.lock'
        Assert-CenterInstallPath $gate $false -AllowMissing
        $lock=[IO.FileStream]::new($gate,'OpenOrCreate','ReadWrite','None')
        $powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        $launchArguments=New-CenterShortcutArguments $target $Digest
        $shell=New-Object -ComObject WScript.Shell
        if((Test-CenterInstallExists $link) -and -not (Test-CenterShortcut $shell $link $powershell $launchArguments $directory)){
            return 'ShortcutConflict'
        }
        if(-not (Test-CenterInstallExists $target)){
            $scratch=Join-Path $directory ('.center-'+[guid]::NewGuid().ToString('N')+'.tmp')
            $writer=[IO.FileStream]::new($scratch,'CreateNew','Write','None')
            try{$writer.Write($Bytes,0,$Bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
            [IO.File]::Move($scratch,$target);$scratch=$null
        }
        Assert-CenterInstallPath $target $false
        $held=[IO.FileStream]::new($target,'Open','Read','Read')
        if((Get-CenterInstallDigest (Read-CenterInstallHeld $held)) -cne $Digest){return 'ExistingCompanionNeedsVerifiedReplacement'}
        if(Test-CenterInstallExists $link){return 'AlreadyInstalled'}
        $scratch=Join-Path $Programs ('.CafeCenter-'+[guid]::NewGuid().ToString('N')+'.lnk')
        $pending=$shell.CreateShortcut($scratch)
        $pending.TargetPath=$powershell;$pending.Arguments=$launchArguments;$pending.WorkingDirectory=$directory
        $pending.Description='Cafe Control Center (verified)';$pending.WindowStyle=1;$pending.Hotkey='';$pending.Save()
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($pending);$pending=$null
        if(-not (Test-CenterShortcut $shell $scratch $powershell $launchArguments $directory)){return 'ShortcutRejected'}
        [IO.File]::Move($scratch,$link);$scratch=$null
        return 'Installed'
    }catch{return 'InstallDeferredOrIncomplete'}
    finally{
        if($held){$held.Dispose()}
        if($pending -and [Runtime.InteropServices.Marshal]::IsComObject($pending)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($pending)}
        if($scratch -and [IO.File]::Exists($scratch)){[IO.File]::Delete($scratch)}
        if($lock){$lock.Dispose()}
        if($shell -and [Runtime.InteropServices.Marshal]::IsComObject($shell)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
    }
}


function Get-CenterVersionTarget([string]$Directory,[string]$Digest) {
    if($Digest -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid companion digest.'}
    return (Join-Path (Join-Path (Join-Path $Directory 'Slots') $Digest) 'CafeControlCenter.ps1')
}
function Assert-CenterCurrentUser {
    if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -or
        $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){throw 'Not eligible.'}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        if($identity.IsSystem -or $identity.IsAnonymous -or -not $identity.IsAuthenticated -or
            ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Use a standard personal Windows session.'}
    }finally{$identity.Dispose()}
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $programs=[Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)
    Assert-CenterInstallPath $profile $true
    foreach($item in @($local,$programs)){
        Assert-CenterInstallPath $item $true
        if(-not $item.StartsWith($profile.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Redirected shared profile paths are unsupported.'}
    }
    return @{Root=Join-Path $local 'CafeLauncher';Programs=$programs}
}
function Switch-CenterAt([string]$Root,[string]$Programs,[byte[]]$Bytes,[string]$Digest,[byte[]]$PreviousBytes,[string]$PreviousDigest){
    if((Get-CenterInstallDigest $Bytes) -cne $Digest -or (Get-CenterInstallDigest $PreviousBytes) -cne $PreviousDigest -or $Digest -ceq $PreviousDigest){return 'CompanionRejected'}
    Assert-CenterInstallPath $Root $true
    Assert-CenterInstallPath $Programs $true
    $directory=Join-Path $Root 'ControlCenter'
    Assert-CenterInstallPath $directory $true
    $target=Get-CenterVersionTarget $directory $Digest
    $previous=Get-CenterVersionTarget $directory $PreviousDigest
    $legacy=Join-Path $directory 'CafeControlCenter.ps1'
    $link=Join-Path $Programs 'Cafe Control Center.lnk'
    $powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $args=New-CenterShortcutArguments $target $Digest
    $gate=Join-Path $directory 'install.lock'
    $lock=$null;$shell=$null;$pending=$null;$old=$null;$new=$null;$tmp=$null;$linkTmp=$null
    try{
        Assert-CenterInstallPath $gate $false -AllowMissing
        $lock=[IO.FileStream]::new($gate,'OpenOrCreate','ReadWrite','None')
        $shell=New-Object -ComObject WScript.Shell
        $matched=$null
        foreach($candidate in @($previous,$legacy)){
            if(Test-CenterShortcut $shell $link $powershell (New-CenterShortcutArguments $candidate $PreviousDigest) $directory){$matched=$candidate;break}
        }
        if(-not $matched){
            if(Test-CenterShortcut $shell $link $powershell $args $directory){
                Assert-CenterInstallPath $target $false
                $new=[IO.FileStream]::new($target,'Open','Read','Read')
                if((Get-CenterInstallDigest (Read-CenterInstallHeld $new)) -ceq $Digest){return 'AlreadySelected'}
            }
            return 'PreviousSelectionRejected'
        }
        Assert-CenterInstallPath $matched $false
        $old=[IO.FileStream]::new($matched,'Open','Read','Read')
        if((Get-CenterInstallDigest (Read-CenterInstallHeld $old)) -cne $PreviousDigest){return 'PreviousSelectionRejected'}
        Assert-CenterInstallPath $target $false -AllowMissing
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        Assert-CenterInstallPath $target $false -AllowMissing
        if(-not (Test-CenterInstallExists $target)){
            $tmp=$target+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
            $stream=[IO.FileStream]::new($tmp,'CreateNew','Write','None')
            try{$stream.Write($Bytes,0,$Bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
            [IO.File]::Move($tmp,$target);$tmp=$null
        }
        $new=[IO.FileStream]::new($target,'Open','Read','Read')
        if((Get-CenterInstallDigest (Read-CenterInstallHeld $new)) -cne $Digest){return 'DestinationRejected'}
        $linkTmp=Join-Path $Programs ('.CafeCenter-'+[guid]::NewGuid().ToString('N')+'.lnk')
        $pending=$shell.CreateShortcut($linkTmp)
        $pending.TargetPath=$powershell;$pending.Arguments=$args;$pending.WorkingDirectory=$directory
        $pending.Description='Cafe Control Center (verified)';$pending.WindowStyle=1;$pending.Hotkey='';$pending.Save()
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($pending);$pending=$null
        if(-not(Test-CenterShortcut $shell $linkTmp $powershell $args $directory) -or
            -not(Test-CenterShortcut $shell $link $powershell (New-CenterShortcutArguments $matched $PreviousDigest) $directory)){return 'ShortcutRejected'}
        [IO.File]::Replace($linkTmp,$link,(Join-Path $directory ('previous-'+[Guid]::NewGuid().ToString('N')+'.lnk.bak')));$linkTmp=$null
        if(-not(Test-CenterShortcut $shell $link $powershell $args $directory)){return 'SelectionUnconfirmed'}
        return 'Selected'
    }catch{return 'SwitchDeferredOrIncomplete'}
    finally{
        foreach($h in @($old,$new,$lock)){if($h){$h.Dispose()}}
        foreach($scratch in @($tmp,$linkTmp)){if($scratch -and [IO.File]::Exists($scratch)){[IO.File]::Delete($scratch)}}
        foreach($com in @($pending,$shell)){if($com -and [Runtime.InteropServices.Marshal]::IsComObject($com)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($com)}}
    }
}

function Install-CafeVerifiedControlCenter {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
          [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$Version,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
          [Parameter(Mandatory)][string]$CompanionPath,[Parameter(Mandatory)][string]$ProofPath,
          [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256)
    if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotEligible'}
    $paths=Assert-CenterCurrentUser
    $bytes=Read-CenterVerifiedAsset $Family $Version $ApprovedSourceSha $CompanionPath $ProofPath $VerifierPath $TrustedRootPath $IndependentVerifierSha256 $IndependentRootSha256 $script:ExpectedCompanion
        if(-not $PSCmdlet.ShouldProcess('Current Windows account','Install verified Cafe Control Center and Start menu shortcut')){return 'NotApproved'}
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        return (Install-CenterAt $paths.Root $paths.Programs $bytes $script:ExpectedCompanion)
}
function Read-CenterVerifiedAsset([string]$Family,[string]$Version,[string]$ApprovedSourceSha,[string]$CompanionPath,[string]$ProofPath,[string]$VerifierPath,[string]$TrustedRootPath,[string]$IndependentVerifierSha256,[string]$IndependentRootSha256,[string]$Digest){
    $policy=[pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';
        sourceRef=('refs/tags/cafe-github-'+$Family.ToLowerInvariant()+'-v'+$Version);sourceSha=$ApprovedSourceSha;signerSha=$ApprovedSourceSha}
    $files=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $proofInputs=@{Companion=$CompanionPath;Proof=$ProofPath;Verifier=$VerifierPath;Root=$TrustedRootPath;
            VerifierPin=$IndependentVerifierSha256;RootPin=$IndependentRootSha256;CompanionPin=$Digest}
        $asset=& $script:Trust {
            param($i,$p,$holds)
            $null=Hold-CafeAttestedInput $i.Verifier 'gh.exe' 128MB $i.VerifierPin $holds
            $null=Hold-CafeAttestedInput $i.Root 'trusted-root.jsonl' 2MB $i.RootPin $holds
            $signature=Get-AuthenticodeSignature -LiteralPath $i.Verifier
            if($signature.Status -ne 'Valid' -or $signature.SignatureType -ne 'Authenticode' -or -not $signature.SignerCertificate){throw 'Untrusted GitHub verifier.'}
            $file=Hold-CafeAttestedInput $i.Companion 'CafeControlCenter.ps1' 128KB $i.CompanionPin $holds
            $proof=[IO.FileStream]::new((Assert-CafeAttestedInput $i.Proof 'control-center-proof.jsonl'),'Open','Read','Read')
            $holds.Add($proof)
            if($proof.Length -lt 1 -or $proof.Length -gt 4MB){throw 'Invalid companion proof length.'}
            if(-not (Invoke-CafeAttestationVerifier $i.Verifier (Get-CafeAttestationArguments $p $i.Companion $i.Root $i.Proof) ([IO.Path]::GetDirectoryName($i.Verifier)))){throw 'Companion proof rejected.'}
            return $file
        } $proofInputs $policy $files
        return ,(Read-CenterInstallHeld $asset)
    }finally{foreach($file in $files){$file.Dispose()}}
}


function Switch-CafeVerifiedControlCenter {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$Version,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$PreviousVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$PreviousApprovedSourceSha,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentCompanionSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPreviousCompanionSha256,
        [Parameter(Mandatory)][string]$CompanionPath,[Parameter(Mandatory)][string]$ProofPath,
        [Parameter(Mandatory)][string]$PreviousCompanionPath,[Parameter(Mandatory)][string]$PreviousProofPath,
        [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,[switch]$Rollback)
    $paths=Assert-CenterCurrentUser
    if(([version]$Version -eq [version]$PreviousVersion) -or (([version]$Version -lt [version]$PreviousVersion) -ne [bool]$Rollback)){return 'VersionRejected'}
    $bytes=Read-CenterVerifiedAsset $Family $Version $ApprovedSourceSha $CompanionPath $ProofPath $VerifierPath $TrustedRootPath $IndependentVerifierSha256 $IndependentRootSha256 $IndependentCompanionSha256
    $oldBytes=Read-CenterVerifiedAsset $Family $PreviousVersion $PreviousApprovedSourceSha $PreviousCompanionPath $PreviousProofPath $VerifierPath $TrustedRootPath $IndependentVerifierSha256 $IndependentRootSha256 $IndependentPreviousCompanionSha256
    if(-not $PSCmdlet.ShouldProcess('Current Windows account',('Select independently verified Control Center '+$Version))){return 'NotApproved'}
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
    return (Switch-CenterAt $paths.Root $paths.Programs $bytes $IndependentCompanionSha256 $oldBytes $IndependentPreviousCompanionSha256)
}

function Open-CenterBindingSelection([string]$Root,[string]$Programs) {
    # Fixed compile-time companion identity only. A present malformed slot,
    # including a reparse ancestor with a missing leaf, never falls back.
    $directory=Join-Path $Root 'ControlCenter'
    Assert-CenterInstallPath $Root $true
    Assert-CenterInstallPath $Programs $true
    Assert-CenterInstallPath $directory $true
    $slot=Get-CenterVersionTarget $directory $script:ExpectedCompanion
    Assert-CenterInstallPath $slot $false -AllowMissing
    $path=if(Test-CenterInstallExists $slot){$slot}else{Join-Path $directory 'CafeControlCenter.ps1'}
    Assert-CenterInstallPath $path $false
    $link=Join-Path $Programs 'Cafe Control Center.lnk'
    Assert-CenterInstallPath $link $false
    $file=$null;$linkFile=$null;$shell=$null;$keep=$false
    try{
        $file=[IO.FileStream]::new($path,'Open','Read','Read')
        $bytes=Read-CenterInstallHeld $file
        if((Get-CenterInstallDigest $bytes) -cne $script:ExpectedCompanion){throw 'Installed companion digest mismatch.'}
        $linkFile=[IO.FileStream]::new($link,'Open','Read','Read')
        $powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        $shell=New-Object -ComObject WScript.Shell
        if(-not (Test-CenterShortcut $shell $link $powershell (New-CenterShortcutArguments $path $script:ExpectedCompanion) $directory)){throw 'Selected companion shortcut mismatch.'}
        $keep=$true
        return @{Path=$path;Bytes=$bytes;Held=$file;LinkHeld=$linkFile}
    }finally{
        if(-not $keep){foreach($h in @($file,$linkFile)){if($h){$h.Dispose()}}}
        if($shell -and [Runtime.InteropServices.Marshal]::IsComObject($shell)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
    }
}

function Get-CafeCenterBindingCommitSnapshot([string]$Root,[scriptblock]$TaskXml){
    try{
        $managed=Join-Path $Root 'Managed'
        foreach($leaf in @('github-home-handoff.pending','github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4','github-home-controller-intent.v1',
            'github-home-controller-claim.v1','github-home-controller-helper-migration.v1','desktop-handoff-in-doubt.json','desktop-local-in-doubt.lock')){
            $p=Join-Path $managed $leaf
            Assert-CenterInstallPath $p $false -AllowMissing
            if(Test-CenterInstallExists $p){return}
        }
        $unpair=Join-Path $Root 'HomeRemote\UnpairPending'
        Assert-CenterInstallPath $unpair $false -AllowMissing
        if(Test-CenterInstallExists $unpair){return}
        $hashes=[ordered]@{}
        foreach($leaf in @('DeviceSettings.json','HomeRemote\Device.json','Managed\entry\CafeManagedUpdateHost.exe',
            'Managed\github-home-active.v1','Managed\github-home-signin-recovery.v1','Managed\github-home-update-state.v1','ControlCenter\home-control.v1')){
            $p=Join-Path $Root $leaf
            Assert-CenterInstallPath $p $false -AllowMissing
            if(-not(Test-CenterInstallExists $p)){
                if($leaf -cin @('Managed\github-home-update-state.v1','ControlCenter\home-control.v1')){$hashes[$leaf]='Absent';continue}
                return
            }
            $file=[IO.FileStream]::new($p,'Open','Read','Read')
            try{
                if($file.Length -lt 1 -or $file.Length -gt 8MB){return}
                $sha=[Security.Cryptography.SHA256]::Create()
                try{$hashes[$leaf]=[BitConverter]::ToString($sha.ComputeHash($file)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
            }finally{$file.Dispose()}
        }
        $xml=& $TaskXml
        if($xml -isnot [string] -or -not $xml -or $xml.Length -gt 140KB){return}
        $hashes.Task=(Get-CenterInstallDigest $script:Utf8.GetBytes($xml))
        return (ConvertTo-Json $hashes -Compress)
    }catch{return}
}
function Open-CafeCenterBindingCommitHandoff([string]$Root){
    # Nonblocking canonical ordering: Home handoff, then Center install
    # lock. If an auto-controller owner holds it, refuse rather than wait.
    $path=Join-Path $Root 'Managed\github-home-handoff.lock'
    Assert-CenterInstallPath $path $false
    return [IO.FileStream]::new($path,'Open','ReadWrite','None')
}
# Intentional separate consent for future exact same-capability rebinds.
# This receipt by itself never authorizes a controller replacement; the
# native controller transaction must also verify and journal both bindings.
function Read-CafeCenterAutoRebindBinding([string]$Root,[string]$Owner,[string]$Pair,[string]$Controller){
    try{
        $path=Join-Path $Root 'ControlCenter\home-control.v1'
        Assert-CenterInstallPath $path $false
        $f=[IO.FileStream]::new($path,'Open','Read','Read')
        try{if($f.Length -lt 1 -or $f.Length -gt 8192){return};$bytes=Read-CenterInstallHeld $f}finally{$f.Dispose()}
        Add-Type -AssemblyName System.Security
        $entropy=$script:Utf8.GetBytes('CafeControlCenterHomeBinding-v1|'+$Root.ToUpperInvariant())
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $row=ConvertFrom-Json -InputObject ($script:Utf8.GetString($plain))
        $fixed='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'
        if($row.schema -ne 5 -or @($row.PSObject.Properties).Count -ne 6 -or $row.owner -cne $Owner -or $row.pair -cne $Pair -or
           $row.controller -cne $Controller -or $row.scope -cne 'verified-local-home-controls' -or $row.capabilities -cne $fixed){return}
        return @{Record=$row;Digest=(Get-CenterInstallDigest $bytes)}
    }catch{return}
}
function Read-CafeCenterAutoRebindConsent([string]$Root,[string]$Owner,[string]$Pair,[string]$Controller){
    try{
        $binding=Read-CafeCenterAutoRebindBinding $Root $Owner $Pair $Controller
        if(-not $binding){return}
        $path=Join-Path $Root 'ControlCenter\home-auto-rebind-consent.v1'
        Assert-CenterInstallPath $path $false
        $file=[IO.FileStream]::new($path,'Open','Read','Read')
        try{if($file.Length -lt 1 -or $file.Length -gt 8192){return};$bytes=Read-CenterInstallHeld $file}finally{$file.Dispose()}
        $entropy=$script:Utf8.GetBytes('CafeControlCenterAutoRebindConsent-v1|'+$Root.ToUpperInvariant())
        $row=ConvertFrom-Json -InputObject ($script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)))
        if($row.schema -ne 1 -or @($row.PSObject.Properties).Count -ne 7 -or $row.owner -cne $Owner -or $row.pair -cne $Pair -or
           $row.controller -cne $Controller -or $row.binding -cne $binding.Digest -or
           $row.scope -cne 'same-capability-verified-controller-rebind' -or $row.capabilities -cne $binding.Record.capabilities){return}
        return @{Status='ExactLocalAutoRebindConsentVerified';Binding=$binding;Consent=$row;ConsentDigest=(Get-CenterInstallDigest $bytes)}
    }catch{return}
}
function Publish-CafeCenterAutoRebindConsent([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$CenterLock,
    [string]$Owner,[string]$Pair,[string]$Controller,[bool]$ExplicitLocalConsent){
    $temp=$null
    try{
        if(-not $ExplicitLocalConsent -or -not $Handoff.CanWrite -or -not $CenterLock.CanWrite -or
           $Handoff.Name -ine (Join-Path $Root 'Managed\github-home-handoff.lock') -or
           $CenterLock.Name -ine (Join-Path $Root 'ControlCenter\install.lock')){return 'AutoRebindNotAuthorized'}
        $binding=Read-CafeCenterAutoRebindBinding $Root $Owner $Pair $Controller
        if(-not $binding){return 'AutoRebindNotAuthorized'}
        if(Read-CafeCenterAutoRebindConsent $Root $Owner $Pair $Controller){return 'AutoRebindConsentRecorded'}
        $path=Join-Path $Root 'ControlCenter\home-auto-rebind-consent.v1'
        Assert-CenterInstallPath $path $false -AllowMissing
        # A changed or stale receipt needs distinct reviewed recovery, not a
        # silent overwrite. Ordinary manual bindings already invalidate it.
        if(Test-CenterInstallExists $path){return 'AutoRebindConsentNeedsReview'}
        $row=[ordered]@{schema=1;owner=$Owner;pair=$Pair;controller=$Controller;binding=$binding.Digest;
            scope='same-capability-verified-controller-rebind';capabilities=$binding.Record.capabilities}
        $entropy=$script:Utf8.GetBytes('CafeControlCenterAutoRebindConsent-v1|'+$Root.ToUpperInvariant())
        $sealed=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $row -Compress)),$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $temp=Join-Path ([IO.Path]::GetDirectoryName($path)) ('.rebind-consent-'+[guid]::NewGuid().ToString('N'))
        $writer=[IO.FileStream]::new($temp,'CreateNew','Write','None')
        try{$writer.Write($sealed,0,$sealed.Length);$writer.Flush($true)}finally{$writer.Dispose()}
        [IO.File]::Move($temp,$path);$temp=$null
        return 'AutoRebindConsentRecorded'
    }catch{return 'AutoRebindNotAuthorized'}
    finally{if($temp -and [IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}


function Read-CafeCenterBindingTaskRoute {
    $service=$null;$folder=$null;$task=$null
    try{
        $service=New-Object -ComObject 'Schedule.Service';$service.Connect()
        $folder=$service.GetFolder('\');$task=$folder.GetTask('CafeLauncherHomeRemote')
        $xml=[string]$task.Xml;$security=[string]$task.GetSecurityDescriptor(7)
        if(-not $xml -or $xml.Length -gt 128KB -or -not $security -or $security.Length -gt 8192 -or $security -match '[\r\n]'){throw 'Native route unavailable.'}
        return ($security+[char]10+$xml)
    }finally{foreach($x in @($task,$folder,$service)){if($x -and [Runtime.InteropServices.Marshal]::IsComObject($x)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($x)}}}
}

function Set-CafeVerifiedControlCenterHomeBinding {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$ControllerPath,[Parameter(Mandatory)][string]$ControllerProofPath,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$Version,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentControllerSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256)
    $paths=Assert-CenterCurrentUser
    if(Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue){return 'DeferredBusy'}
    # Same controller-proof policy as the existing verified installer.
    # Do not reflection-load the input in this verifier: the companion's
    # isolated controller resource reader will do that after exact proof.
    $policy=[pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';
        sourceRef=('refs/tags/cafe-github-home-v'+$Version);sourceSha=$ApprovedSourceSha;signerSha=$ApprovedSourceSha}
    $proofHeld=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $trustDir=Join-Path $paths.Root 'GitHubTrust\Home'
        $approved=& $script:Trust {
            param($folder,$image,$bundle,$pins,$p,$leases)
            $gh=Join-Path $folder 'gh.exe';$root=Join-Path $folder 'trusted-root.jsonl'
            $null=Hold-CafeAttestedInput $gh 'gh.exe' 128MB $pins[0] $leases
            $null=Hold-CafeAttestedInput $root 'trusted-root.jsonl' 2MB $pins[1] $leases
            $null=Hold-CafeAttestedInput $image 'CafeManagedUpdateHost.exe' 8MB $pins[2] $leases
            $proof=[IO.FileStream]::new((Assert-CafeAttestedInput $bundle 'controller-proof.jsonl'),'Open','Read','Read')
            $leases.Add($proof)
            if($proof.Length -lt 1 -or $proof.Length -gt 4MB){return $false}
            $sig=Get-AuthenticodeSignature -LiteralPath $gh
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){return $false}
            return (Invoke-CafeAttestationVerifier $gh (Get-CafeAttestationArguments $p $image $root $bundle) $folder)
        } $trustDir $ControllerPath $ControllerProofPath @($IndependentVerifierSha256,$IndependentRootSha256,$IndependentControllerSha256) $policy $proofHeld
        if($approved -isnot [bool] -or -not $approved){return 'ControllerNotVerified'}
    }catch{return 'ControllerNotVerified'}
    finally{foreach($item in $proofHeld){$item.Dispose()}}
    $directory=Join-Path $paths.Root 'ControlCenter'
    $entry=Join-Path $paths.Root 'Managed\entry\CafeManagedUpdateHost.exe'
    $binding=Join-Path $directory 'home-control.v1'
    $selection=$null;$checkedSelection=$null;$held=$null;$lock=$null;$handoff=$null;$scratch=$null;$owner=$null
    try{
        Assert-CenterInstallPath $directory $true
        try{$selection=Open-CenterBindingSelection $paths.Root $paths.Programs}catch{return 'CompanionRejected'}
        . ([scriptblock]::Create($script:Utf8.GetString($selection.Bytes))) -NoShow
        $pair=Get-CafeCenterPairTag $paths.Root
        Assert-CenterInstallPath $entry $false
        $held=[IO.FileStream]::new($entry,'Open','Read','Read')
        if((Get-CafeCenterExactDigest $held 8MB) -cne $IndependentControllerSha256){return 'ControllerNotVerified'}
        $owner=[Security.Principal.WindowsIdentity]::GetCurrent()
        $trust=@{Owner=$owner.User.Value;Pair=$pair;Controller=$IndependentControllerSha256;Held=$held;Path=$entry}
        $taskRoute={Read-CafeCenterBindingTaskRoute}
        $snapshot=Get-CafeCenterBindingCommitSnapshot $paths.Root $taskRoute
        if(-not $snapshot -or (Invoke-CafeCenterControllerModules $trust $paths.Root Inspect) -cne 'CommittedHomeVerified'){return 'ProtectedHomeNotVerified'}
        if(-not $PSCmdlet.ShouldProcess('Current paired Windows account','Authorize local Control Center Open, Start, Quit, Pause, Resume, startup preference, update discovery and maintenance permission controls for this exact verified controller')){return 'NotApproved'}
        if(Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        # Inspect obtains the Home handoff itself. Only after it returns
        # acquire nonblocking Home then Center locks; do not Inspect again.
        try{
            $handoff=Open-CafeCenterBindingCommitHandoff $paths.Root
            $gate=Join-Path $directory 'install.lock'
            Assert-CenterInstallPath $gate $false -AllowMissing
            $lock=[IO.FileStream]::new($gate,'OpenOrCreate','ReadWrite','None')
        }catch{return 'DeferredBusy'}
        if((Get-CafeCenterPairTag $paths.Root) -cne $pair){return 'PairingChanged'}
        if((Get-CafeCenterBindingCommitSnapshot $paths.Root $taskRoute) -cne $snapshot){return 'ProtectedHomeChanged'}
        try{$checkedSelection=Open-CenterBindingSelection $paths.Root $paths.Programs}catch{return 'CompanionRejected'}
        if($checkedSelection.Path -ine $selection.Path){return 'CompanionRejected'}
        if(Get-Process -Name cs2,CafeManagedUpdateHost -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        $record=[ordered]@{schema=5;owner=$owner.User.Value;scope='verified-local-home-controls';controller=$IndependentControllerSha256;pair=$pair;capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'}
        Add-Type -AssemblyName System.Security
        $sealed=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $record -Compress)),(Get-CafeCenterBindingEntropy $paths.Root),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        Assert-CenterInstallPath $binding $false -AllowMissing
        $scratch=Join-Path $directory ('.home-binding-'+[Guid]::NewGuid().ToString('N')+'.tmp')
        $writer=[IO.FileStream]::new($scratch,'CreateNew','Write','None')
        try{$writer.Write($sealed,0,$sealed.Length);$writer.Flush($true)}finally{$writer.Dispose()}
        if(Test-CenterInstallExists $binding){
            [IO.File]::Replace($scratch,$binding,(Join-Path $directory ('previous-binding-'+[Guid]::NewGuid().ToString('N')+'.bak')))
        }else{[IO.File]::Move($scratch,$binding)}
        $scratch=$null
        return 'HomeControlsBound'
    }catch{return 'HomeControlsNotBound'}
    finally{
        foreach($x in @($checkedSelection,$selection)){if($x){$x.Held.Dispose();$x.LinkHeld.Dispose()}}
        foreach($item in @($held,$lock,$handoff,$owner)){if($item){$item.Dispose()}}
        if($scratch -and [IO.File]::Exists($scratch)){[IO.File]::Delete($scratch)}
    }
}
Export-ModuleMember -Function Install-CafeVerifiedControlCenter,Switch-CafeVerifiedControlCenter,Set-CafeVerifiedControlCenterHomeBinding
