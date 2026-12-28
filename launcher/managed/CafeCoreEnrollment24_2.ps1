# Fixed owner-authenticated enrollment companion payload; not a portable-update entry.
# This is packaged, not downloaded at runtime. No caller-supplied source, URLs or pins.
function Show-CafeEnrollmentMessage([string]$Text){
    [void][Windows.Forms.MessageBox]::Show($Text,'Managed Cafe setup')
}
Add-Type -AssemblyName System.Windows.Forms
if(-not [Environment]::UserInteractive -or $env:CAFE_LAUNCHER_TEST_MODE -or
   $env:CAFE_MANAGED_LAUNCH -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -or
   $env:CAFE_WEB_ACTION -or $env:CAFE_HOME_ACTION -or $env:CAFE_HOME_PLAY_V2_ACTION){
    Show-CafeEnrollmentMessage 'Open this approved setup directly in your regular Cafe Windows account.'
    return
}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{
    $principal=[Security.Principal.WindowsPrincipal]::new($identity)
    $local=[Environment]::GetFolderPath('LocalApplicationData')
    if(-not $identity.IsAuthenticated -or $identity.IsSystem -or -not $identity.User -or
       $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
       -not $local -or $local -ine $env:LOCALAPPDATA){throw 'Run this in your normal Windows account, not as administrator.'}
    $managedRoot=Join-Path $local 'CafeLauncher\Managed'
    if([IO.File]::Exists((Join-Path $managedRoot 'github-home-active.v1')) -or
       [IO.File]::Exists((Join-Path $local 'CafeLauncher\HomeRemote\Device.json')) -or
       [IO.File]::Exists((Join-Path $local 'CafeLauncher\HomeRemote\UnpairPending'))){
        throw 'Home PC accounts use their separate Managed Home setup.'
    }
    if([IO.Directory]::Exists($managedRoot)){
        throw 'Managed Cafe setup found an existing managed folder. Keep using your current Cafe shortcut or the approved repair.'
    }
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){throw 'Close CS2 before installing Managed Cafe.'}
    $choice=[Windows.Forms.MessageBox]::Show(
        'Set up verified Managed Cafe 2026.12.24.2 and create its Desktop shortcut for this Windows account? Close the old Cafe window first. Your old BAT and Home settings will not be changed.',
        'Switch to Managed Cafe',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
    if($choice -ne [Windows.Forms.DialogResult]::Yes){return}
    $ErrorActionPreference='Stop'
    $src='4a1bd5d290b027e107a1f94c715a93c908ee933c'
    $v='2026.12.24.2'
    $repo='fabjoncela/Cs-script'
    $download="https://github.com/$repo/releases/download"
    $raw="https://raw.githubusercontent.com/$repo/$src"
    $trust="$download/cafe-managed-setup-v2026.12.19.15"
    $setup="$download/cafe-github-core-setup-v$v"
    $runtime="$download/cafe-github-core-v$v"
    $work=Join-Path ([IO.Path]::GetTempPath()) ('CafeCoreFirst-'+[guid]::NewGuid().ToString('N'))
    Assert-CafeRedirectPath ([IO.Path]::GetDirectoryName($work)) $true
    if([IO.Directory]::Exists($work)){throw 'Cafe setup staging path already exists.'}
    $null=[IO.Directory]::CreateDirectory($work)
    Assert-CafeRedirectPath $work $true
    $script:setupFiles=[Collections.Generic.List[string]]::new()
    $script:setupDirectories=[Collections.Generic.List[string]]::new()
    $script:setupHandles=[Collections.Generic.List[IO.FileStream]]::new()
    $curl=Join-Path $env:WINDIR 'System32\curl.exe'

    function Get-KnownCafeFile($url,$relative,$expected,[long]$limit){
        $path=Join-Path $work $relative
        $parent=[IO.Path]::GetDirectoryName($path)
        $new=[Collections.Generic.List[string]]::new()
        for($dir=$parent; -not [IO.Directory]::Exists($dir); $dir=[IO.Path]::GetDirectoryName($dir)){$new.Add($dir)}
        for($i=$new.Count-1;$i -ge 0;$i--){
            $null=[IO.Directory]::CreateDirectory($new[$i])
            $script:setupDirectories.Add($new[$i])
        }
        Assert-CafeRedirectPath $parent $true
        if([IO.File]::Exists($path)){throw 'Cafe setup staging file already exists.'}
        $script:setupFiles.Add($path)
        & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $limit --output $path $url
        if($LASTEXITCODE -ne 0){throw "Download failed: $relative"}
        Assert-CafeRedirectPath $path $false
        $held=[IO.FileStream]::new($path,'Open','Read','Read')
        $script:setupHandles.Add($held)
        if($held.Length -lt 1 -or $held.Length -gt $limit -or (Get-FileHash -InputStream $held).Hash.ToLowerInvariant() -cne $expected){
            throw "Download or approved hash check failed: $relative"
        }
        return $path
    }

    $modules=@{
        'launcher/managed/CafeManagedGitHubCoreSetup.psm1'='c72075f1fe3b53b2f991c46631ecfbfc323837eb5238aa290d26fdf1659d1b40'
        'launcher/managed/CafeManagedInstallerAttestation.psm1'='95518958eed8b9d9503d7b1227b0dc137ed2ab17a8fa7789e4b1ec557c26ca73'
        'home-remote/managed/CafeManagedCore.psm1'='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
    }
    foreach($name in $modules.Keys){$null=Get-KnownCafeFile "$raw/$name" $name $modules[$name] 256KB}
    $ghHash='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
    $rootHash='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
    $gh=Get-KnownCafeFile "$trust/gh.exe" 'trust/gh.exe' $ghHash 42445624
    $root=Get-KnownCafeFile "$trust/trusted-root.jsonl" 'trust/trusted-root.jsonl' $rootHash 39441
    if((Get-AuthenticodeSignature -LiteralPath $gh).Status -ne 'Valid'){throw 'GitHub CLI Windows signature did not verify.'}
    $archive=Get-KnownCafeFile "$setup/cafe-core-setup.zip" 'setup/cafe-core-setup.zip' 'bf564cec35f1d28fc17e654b3489922aa1e9d8b33156533a2f5887861b23dc9f' 2MB
    $proof=Get-KnownCafeFile "$setup/core-setup-proof.jsonl" 'setup/core-setup-proof.jsonl' '6f99a9be20d9791a4ea07dc5853e34f8196b50779905f177690e2ebe94548d1c' 4MB
    $null=Get-KnownCafeFile "$runtime/cafe-core-runtime.manifest.json" 'runtime/cafe-core-runtime.manifest.json' '382680feb4548215ac6ada2e10a21f4046feb7bfbdf68cc0ee087ad73387d0db' 8KB
    $null=Get-KnownCafeFile "$runtime/cafe-core-runtime.zip" 'runtime/cafe-core-runtime.zip' '85060fc8ccb87352f50df9d36ab0762ba9cc6844b07cfb5f99a22d199735c2c9' 16MB
    $null=Get-KnownCafeFile "$runtime/runtime-proof.jsonl" 'runtime/runtime-proof.jsonl' 'f1c90db473e15f486ce429e3612edace3a0621bb93e020c57565565a887e7f69' 4MB
    $setupModule=Import-Module -Name (Join-Path $work 'launcher/managed/CafeManagedGitHubCoreSetup.psm1') -PassThru -ErrorAction Stop
    $result=Invoke-CafeTrustedCoreSetupUpdate -ArchivePath $archive -ProofPath $proof -Version $v -ApprovedSourceSha $src `
        -VerifierPath $gh -TrustedRootPath $root -IndependentVerifierSha256 $ghHash -IndependentRootSha256 $rootHash `
        -ReleaseDirectory (Join-Path $work 'runtime') -MinimumVersion '2026.12.19.14' -Install -Confirm:$false
    if($result -is [string] -or $result.Status -cne 'Installed'){throw ('Setup did not install: '+$result)}
    $installed=$true
    $route=Get-CafeInstalledRedirect $managedRoot $identity.User.Value
    if(-not $route -or $route.Family -cne 'Core'){throw 'No verified regular Cafe entry was found.'}
    if($result.Shortcut -notin 'Created','AlreadyCurrent'){
        Show-CafeEnrollmentMessage ('Managed Cafe was installed. No Desktop shortcut was replaced: '+$result.Shortcut+'. The verified managed copy will open now.')
    }
    Start-CafeInstalledRedirectRoute $route
}catch{
    $status=if(Get-Variable installed -ValueOnly -ErrorAction SilentlyContinue){'Managed Cafe was installed but could not be opened. '}else{'Managed Cafe setup did not finish. '}
    Show-CafeEnrollmentMessage ($status+$_.Exception.Message)
}finally{
    if(Get-Variable route -ValueOnly -ErrorAction SilentlyContinue){$route.EntryLease.Dispose();$route.ReceiptLease.Dispose()}
    if(Get-Variable setupModule -ValueOnly -ErrorAction SilentlyContinue){Remove-Module $setupModule -ErrorAction SilentlyContinue}
    if(Get-Variable setupHandles -Scope Script -ValueOnly -ErrorAction SilentlyContinue){foreach($handle in $script:setupHandles){$handle.Dispose()}}
    if(Get-Variable setupFiles -Scope Script -ValueOnly -ErrorAction SilentlyContinue){
        foreach($file in $script:setupFiles){try{Assert-CafeRedirectPath $file $false;[IO.File]::Delete($file)}catch{}}
        for($i=$script:setupDirectories.Count-1;$i -ge 0;$i--){
            $dir=$script:setupDirectories[$i];try{Assert-CafeRedirectPath $dir $true;[IO.Directory]::Delete($dir,$false)}catch{}
        }
        try{Assert-CafeRedirectPath $work $true;[IO.Directory]::Delete($work,$false)}catch{}
    }
    $identity.Dispose()
}
