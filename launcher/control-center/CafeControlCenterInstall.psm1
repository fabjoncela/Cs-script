#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Trust=Import-Module (Join-Path $PSScriptRoot '../managed/CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:ExpectedCompanion='616513e24ec7149e2dcebb7efa60b131769786073025750ad56cfc752acdc8d1'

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
    $policy=[pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';
        sourceRef=('refs/tags/cafe-github-'+$Family.ToLowerInvariant()+'-v'+$Version);sourceSha=$ApprovedSourceSha;signerSha=$ApprovedSourceSha}
    $files=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $proofInputs=@{Companion=$CompanionPath;Proof=$ProofPath;Verifier=$VerifierPath;Root=$TrustedRootPath;
            VerifierPin=$IndependentVerifierSha256;RootPin=$IndependentRootSha256;CompanionPin=$script:ExpectedCompanion}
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
        $bytes=Read-CenterInstallHeld $asset
        if(-not $PSCmdlet.ShouldProcess('Current Windows account','Install verified Cafe Control Center and Start menu shortcut')){return 'NotApproved'}
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
        $programs=[Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)
        return (Install-CenterAt $root $programs $bytes $script:ExpectedCompanion)
    }finally{foreach($file in $files){$file.Dispose()}}
}
Export-ModuleMember -Function Install-CafeVerifiedControlCenter
