# Runs isolated storage and local-Git tests. It does not launch CafeLauncher,
# open FACEIT, or modify user credentials. -DownloadPortableAutoHotkey optionally
# checks the official AHK archive in a temporary LOCALAPPDATA root.
param([switch]$DownloadPortableAutoHotkey)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repoRoot=Split-Path -Parent $PSScriptRoot
$batPath=Join-Path $repoRoot 'cafe.bat'
$lines=[IO.File]::ReadAllLines($batPath)
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0){throw 'PowerShell section marker was not found.'}
$psSource=[string]::Join([Environment]::NewLine,[string[]]$lines[($marker+1)..($lines.Length-1)])
$tokens=$null;$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($psSource,[ref]$tokens,[ref]$parseErrors)
if(@($parseErrors).Count -gt 0){throw ('CafeLauncher PowerShell has syntax errors: '+$parseErrors[0].Message)}
$functionMap=@{}
foreach($definition in @($ast.FindAll({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst]},$true))){$functionMap[$definition.Name]=$definition.Extent.Text}
$required=@('Protect-FaceitCredentialRecord','Unprotect-FaceitCredentialRecord','Get-FaceitCredentialCacheFile','Get-FaceitCredentialDeleteMarker','Get-FaceitCredentialFileFingerprint','Load-FaceitCredentialSyncState','Save-FaceitCredentialSyncState','Save-FaceitCredentialRecord','Get-FaceitCredentialRecord','Remove-FaceitCredentialRecord','ConvertTo-FaceitGitArgument','Invoke-FaceitGit','Sync-FaceitCredentialRepository','Load-FaceitDeviceSettings','Save-FaceitDeviceSettings','Get-FaceitPortableRuntimePath','Install-FaceitPortableRuntime','Get-FaceitLoginHelperPath','Get-FaceitLoginStartUri')
foreach($name in $required){if(-not $functionMap.ContainsKey($name)){throw ('Missing FACEIT credential function: '+$name)};Invoke-Expression $functionMap[$name]}
function Write-Log {param([string]$Message,[string]$Level='INFO')}

if((Get-FaceitLoginStartUri -Purpose website) -cne 'https://www.faceit.com/en' -or
   $null -ne (Get-FaceitLoginStartUri -Purpose anticheat)){
    throw 'Website assistance must open the current landing page, and Anti-Cheat assistance must preserve its own OAuth page.'
}
$packed=[regex]::Match($functionMap['Get-FaceitLoginHelperPath'],"(?m)^    \`$packed='([A-Za-z0-9+/=]+)' # FACEIT_HELPER_GZIP_V1")
if(-not $packed.Success){throw 'Missing exact packed FACEIT helper.'}
$ms=[IO.MemoryStream]::new([Convert]::FromBase64String($packed.Groups[1].Value))
$gz=[IO.Compression.GZipStream]::new($ms,[IO.Compression.CompressionMode]::Decompress)
$reader=[IO.StreamReader]::new($gz,[Text.Encoding]::UTF8)
try{$helperSource=$reader.ReadToEnd()}finally{$reader.Dispose();$gz.Dispose();$ms.Dispose()}
$canonical=[IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'faceit-helper/FaceitLogin.ahk'))
if($helperSource -cne $canonical){throw 'Packed helper source differs from canonical reviewed bytes.'}
if($helperSource -notmatch 'WinWaitActive\("FACEIT"' -or
   $helperSource -notmatch 'Login with Faceit'){
    throw 'The FACEIT login helper must support the official FACEIT tab in the system browser, not only Chrome.'
}
if($functionMap['Invoke-FaceitCredentialTyping'] -notmatch 'click its Log in button' -or
   $functionMap['Invoke-FaceitCredentialTyping'] -notmatch 'accounts\.faceit\.com' -or
   $functionMap['Invoke-FaceitCredentialTyping'] -match '\.StandardInputEncoding\s*=' -or
   $functionMap['Invoke-FaceitCredentialTyping'] -match 'https://www\.faceit\.com/en/login'){
    throw 'FACEIT assistance must retain the official sign-in flow, manual fallback, and Windows PowerShell 5.1 compatibility.'
}

$testRoot=Join-Path $env:TEMP ('CafeLauncher Faceit Test-'+[guid]::NewGuid().ToString('N'))
$remotePath=Join-Path $testRoot 'remote.git'
try{
    New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
    & git.exe init --bare $remotePath 2>&1 | Out-Null
    if($LASTEXITCODE -ne 0){throw 'Could not create the temporary bare repository.'}
    $script:GamingProfiles=[ordered]@{FabMode=@{};ArliMode=@{};BrileMode=@{};ArmlMode=@{};OliMode=@{};Provmode=@{}}
    $script:FaceitCredentialRepositoryUrl=$remotePath
    $script:FaceitCredentialRoot=Join-Path $testRoot 'local-store'
    $script:FaceitCredentialCachePath=Join-Path $script:FaceitCredentialRoot 'cache'
    $script:FaceitCredentialRepoPath=Join-Path $script:FaceitCredentialRoot 'repository'
    $script:FaceitCredentialSyncStatePath=Join-Path $script:FaceitCredentialRoot 'sync-status.json'
    $script:FaceitCredentialSyncState=@{}
    Load-FaceitCredentialSyncState
    $script:FaceitDeviceSettingsPath=Join-Path $script:FaceitCredentialRoot 'DeviceSettings.json'
    $script:FaceitRuntimeVersion='2.0.31'
    $script:FaceitRuntimeBaseUrl='https://www.autohotkey.com/download/2.0'
    $testLogin='faceit-test-user@example.invalid'
    $testPassword='Faceit-Test-Only-Passphrase-91!'

    Save-FaceitCredentialRecord -ProfileName 'FabMode' -Login $testLogin -Password $testPassword
    $cachePath=Get-FaceitCredentialCacheFile -ProfileName 'FabMode'
    $encrypted=[IO.File]::ReadAllText($cachePath)
    if($encrypted.Contains($testLogin) -or $encrypted.Contains($testPassword)){throw 'Plaintext FACEIT test values appeared in the encrypted cache.'}
    $credential=Get-FaceitCredentialRecord -ProfileName 'FabMode'
    if($credential.Login -cne $testLogin -or $credential.Password -cne $testPassword){throw 'DPAPI credential round-trip did not preserve the test values.'}
    if($null -ne (Get-FaceitCredentialRecord -ProfileName 'BrileMode')){throw 'A different profile unexpectedly reused FabMode credentials.'}
    $credential.Login='';$credential.Password=''

    $sync=Sync-FaceitCredentialRepository
    if(-not $sync.Success){throw 'Encrypted credentials did not sync to the local bare Git repository.'}
    $syncedState=$script:FaceitCredentialSyncState['FabMode']
    $expectedFingerprint=Get-FaceitCredentialFileFingerprint -Path (Get-FaceitCredentialCacheFile -ProfileName 'FabMode')
    if(-not $syncedState -or $syncedState.Status -cne 'Synced' -or $syncedState.Fingerprint -cne $expectedFingerprint){throw 'Successful sync did not record the FabMode encrypted-record status.'}
    $script:FaceitCredentialSyncState=@{}
    Load-FaceitCredentialSyncState
    if(-not $script:FaceitCredentialSyncState['FabMode'] -or $script:FaceitCredentialSyncState['FabMode'].Fingerprint -cne $expectedFingerprint){throw 'Per-profile sync status did not persist across reload.'}
    $remoteContent=& git.exe --git-dir=$remotePath show 'main:credentials/FabMode.json' 2>&1
    if($LASTEXITCODE -ne 0){throw 'The encrypted profile file was not pushed to the test repository.'}
    $remoteText=[string]::Join([Environment]::NewLine,[string[]]@($remoteContent | ForEach-Object {[string]$_}))
    if($remoteText.Contains($testLogin) -or $remoteText.Contains($testPassword)){throw 'Plaintext FACEIT test values appeared in the Git repository.'}

    Remove-Item -LiteralPath $cachePath -Force
    $pull=Sync-FaceitCredentialRepository -ImportRemote
    if(-not $pull.Success){throw 'Encrypted remote credentials could not be imported locally.'}
    $credential=Get-FaceitCredentialRecord -ProfileName 'FabMode'
    if($credential.Login -cne $testLogin -or $credential.Password -cne $testPassword){throw 'Credential import did not decrypt for the current Windows user.'}
    $credential.Login='';$credential.Password=''

    Remove-FaceitCredentialRecord -ProfileName 'FabMode'
    $deleteSync=Sync-FaceitCredentialRepository
    if(-not $deleteSync.Success){throw 'Encrypted credential deletion did not sync.'}
    if(-not $script:FaceitCredentialSyncState['FabMode'] -or $script:FaceitCredentialSyncState['FabMode'].Status -cne 'Deleted'){throw 'Successful deletion sync did not record the FabMode status.'}
    $previousErrorActionPreference=$ErrorActionPreference
    try{$ErrorActionPreference='Continue';& git.exe --git-dir=$remotePath cat-file -e 'refs/heads/main:credentials/FabMode.json' 2>$null;$remoteCredentialExists=($LASTEXITCODE -eq 0)}finally{$ErrorActionPreference=$previousErrorActionPreference}
    if($remoteCredentialExists){throw 'Deleted encrypted credential file remains in the latest remote tree.'}
    if($null -ne (Get-FaceitCredentialRecord -ProfileName 'FabMode')){throw 'Deleted credentials remained locally readable.'}

    $script:FaceitDeviceSettings=[ordered]@{Environment='HomePC';HomeFeatures=[ordered]@{FaceitAutomation=[ordered]@{Enabled=$true;WebsiteAutoLogin=$true;AntiCheatAutoLogin=$false}}}
    Save-FaceitDeviceSettings
    $script:FaceitDeviceSettings=[ordered]@{Environment='InternetCafe';HomeFeatures=[ordered]@{FaceitAutomation=[ordered]@{Enabled=$false;WebsiteAutoLogin=$false;AntiCheatAutoLogin=$false}}}
    Load-FaceitDeviceSettings
    if($script:FaceitDeviceSettings.Environment -cne 'HomePC' -or -not [bool]$script:FaceitDeviceSettings.HomeFeatures.FaceitAutomation.WebsiteAutoLogin){throw 'Validated Home PC settings did not round-trip.'}
    [IO.File]::WriteAllText($script:FaceitDeviceSettingsPath,'{"Environment":"Unknown","HomeFeatures":{"FaceitAutomation":{"Enabled":true,"WebsiteAutoLogin":true,"AntiCheatAutoLogin":true}}}')
    Load-FaceitDeviceSettings
    if($script:FaceitDeviceSettings.Environment -cne 'InternetCafe' -or [bool]$script:FaceitDeviceSettings.HomeFeatures.FaceitAutomation.Enabled){throw 'Invalid device settings did not fail closed to Internet Cafe mode.'}

    if($DownloadPortableAutoHotkey){
        $originalLocalAppData=$env:LOCALAPPDATA
        $env:LOCALAPPDATA=Join-Path $testRoot 'test-profile'
        try{
            $runtime=Install-FaceitPortableRuntime
            if(-not(Test-Path -LiteralPath $runtime -PathType Leaf)){throw 'The verified portable AutoHotkey runtime was not installed in the test profile.'}
            $runtimeVersion=[Diagnostics.FileVersionInfo]::GetVersionInfo($runtime).ProductVersion
            if($runtimeVersion -notmatch '^2\.0\.31(?:\.|$)'){throw 'Portable AutoHotkey runtime version did not match the pinned release.'}
            $helper=Get-FaceitLoginHelperPath
            $start=New-Object Diagnostics.ProcessStartInfo
            $start.FileName=$runtime
            $start.Arguments='"'+$helper+'"'
            $start.UseShellExecute=$false;$start.CreateNoWindow=$true
            $start.RedirectStandardInput=$true;$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
            $process=New-Object Diagnostics.Process;$process.StartInfo=$start
            try{
                if(-not $process.Start()){throw 'Could not launch the portable AutoHotkey syntax check.'}
                $process.StandardInput.Close()
                if(-not $process.WaitForExit(10000)){$process.Kill();throw 'Portable AutoHotkey helper syntax check timed out.'}
                if($process.ExitCode -ne 11){throw ('Portable AutoHotkey helper did not stop at the expected empty-input guard: '+$process.ExitCode)}
            }finally{$process.Dispose()}
        }finally{$env:LOCALAPPDATA=$originalLocalAppData}
    }

    Write-Host 'PASS: DPAPI per-profile storage, local Git sync/import/delete, plaintext exclusion, and fail-closed settings.'
}finally{
    if(Test-Path -LiteralPath $testRoot){
        $resolved=[IO.Path]::GetFullPath($testRoot)
        $tempRoot=[IO.Path]::GetFullPath($env:TEMP).TrimEnd('\')+'\'
        if(-not $resolved.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase)){throw 'Test cleanup path escaped the temporary directory.'}
        Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction SilentlyContinue
    }
}
