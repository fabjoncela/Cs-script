#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OldSource,[Parameter(Mandatory)][string]$NewSource,
      [Parameter(Mandatory)][string]$OldAssets,[Parameter(Mandatory)][string]$NewAssets)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-control-center-switch-acceptance.yml@refs/heads/main' -or
   $env:CAFE_HOSTED_TEST_INSTALL_APPROVED -cne 'true'){
    throw 'This test is restricted to an explicitly dispatched disposable GitHub-hosted Windows job.'
}
$id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or
       -not ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        throw 'Hosted supervisor lacks an interactive standard-user test host.'
    }
}finally{$self.Dispose();$id.Dispose()}
$folder=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)) ('CafeCenterHostedSwitch-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $folder){throw 'Unexpected existing fixture folder.'}
$null=[IO.Directory]::CreateDirectory($folder)
$utf=[Text.UTF8Encoding]::new($false,$true)
function DigestBytes([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Copy-Source([string]$Checkout,[string]$Expected,[string]$Destination,[string]$InstallerDigest){
    $src=(Resolve-Path -LiteralPath $Checkout).ProviderPath
    if((git -C $src rev-parse HEAD) -cne $Expected -or @(git -C $src status --porcelain).Count -ne 0){throw 'Wrong independently reviewed source checkout.'}
    $pins=@{
        'launcher\control-center\CafeControlCenterInstall.psm1'=$InstallerDigest
        'launcher\managed\CafeManagedInstallerAttestation.psm1'='b23fc6b24f8ba09b7ea4bc27f3f09e281ffd4a4216803d3d54c7135df096417c'
    }
    foreach($leaf in $pins.Keys){
        $item=Get-Item -LiteralPath (Join-Path $src $leaf) -ErrorAction Stop
        if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -lt 1 -or $item.Length -gt 128KB){throw 'Unexpected source item.'}
        # Exact git-blob LF bytes, independent of checkout CRLF convention.
        $bytes=$utf.GetBytes($utf.GetString([IO.File]::ReadAllBytes($item.FullName)).Replace("`r`n","`n"))
        if((DigestBytes $bytes) -cne $pins[$leaf]){throw 'Reviewed source digest mismatch.'}
        $to=Join-Path $Destination $leaf
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
        [IO.File]::WriteAllBytes($to,$bytes)
    }
}
function Copy-Assets([string]$From,[string]$To,[string]$Companion,[string]$Proof,[int]$CompanionSize,[int]$ProofSize){
    $inputDir=(Resolve-Path -LiteralPath $From).ProviderPath
    $null=[IO.Directory]::CreateDirectory($To)
    $pins=@{'CafeControlCenter.ps1'=@($Companion,$CompanionSize);'control-center-proof.jsonl'=@($Proof,$ProofSize)}
    $entries=@(Get-ChildItem -LiteralPath $inputDir -Force)
    if($entries.Count -ne 2){throw 'Unexpected companion artifact inventory.'}
    foreach($item in $entries){
        if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Name -cnotin $pins.Keys -or $item.Length -ne $pins[$item.Name][1] -or
           (Get-FileHash -LiteralPath $item.FullName).Hash.ToLowerInvariant() -cne $pins[$item.Name][0]){throw 'Exact companion input mismatch.'}
        [IO.File]::Copy($item.FullName,(Join-Path $To $item.Name),$false)
    }
}
Copy-Source $OldSource 'e1b31205b7c4f3648d8d0b21d524a42f2368a692' (Join-Path $folder 'old-source') '1ac6b80300f0a9be09b3642574825cb93cd1cf80a04ef3ace3cefc3e119bbf35'
Copy-Source $NewSource 'a3323f66df81db23c45a3857ba7a2725e009bb72' (Join-Path $folder 'new-source') '2a42b464443b023c7bb4538aa1df81c2c175856d1019774d898dc60bb670e389'
Copy-Assets $OldAssets (Join-Path $folder 'old-assets') 'c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103' 'f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa' 35872 11989
Copy-Assets $NewAssets (Join-Path $folder 'new-assets') '362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be' '0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db' 89357 11828
$trust=Join-Path $folder 'trust';$null=[IO.Directory]::CreateDirectory($trust)
$known=@{'gh.exe'=@('0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab',42445624);
 'trusted-root.jsonl'=@('5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940',39441)}
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($file in $known.Keys){
    $dst=Join-Path $trust $file
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $known[$file][1] --output $dst "https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/$file"
    if($LASTEXITCODE -or ([IO.FileInfo]::new($dst)).Length -ne $known[$file][1] -or (Get-FileHash -LiteralPath $dst).Hash.ToLowerInvariant() -cne $known[$file][0]){throw 'Independent verifier/root pin mismatch.'}
}
$script=Join-Path $folder 'Invoke-HostedCenterSwitchChild.ps1'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-HostedCenterSwitchChild.ps1') -Destination $script
$protected=@('CafeLauncherHomeRemote','CafeLauncherHomeManagedUpdate','CafeLauncherManagedHomeStarter')
if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protected}).Count){throw 'Unexpected Home task in disposable VM.'}
$name='CafeCCTest'+[guid]::NewGuid().ToString('N').Substring(0,8)
$secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
$child=$null;$worker=$null
try{
    Write-Host 'PHASE: disposable local account creation'
    $child=New-LocalUser -Name $name -Password $secret -Description 'Disposable hosted Cafe Switch test'
    Write-Host 'PHASE: disposable standard-user group check'
    $sid=$child.SID.Value
    if($sid -cin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})){throw 'Unexpected administrator test user.'}
    if($sid -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $child}
    Write-Host 'PHASE: seal exact fixture inputs'
    $acl=Get-Acl -LiteralPath $folder
    $acl.SetAccessRuleProtection($true,$false)
    foreach($adminSid in @('S-1-5-18','S-1-5-32-544')){
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(([Security.Principal.SecurityIdentifier]::new($adminSid)),
            [Security.AccessControl.FileSystemRights]::FullControl,'ContainerInherit,ObjectInherit','None','Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($child.SID,[Security.AccessControl.FileSystemRights]::ReadAndExecute,'ContainerInherit,ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $folder -AclObject $acl
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $arg='-NoLogo -NoProfile -NonInteractive -STA -File "'+$script+'" -ExpectedSid '+$sid
    $info=[Diagnostics.ProcessStartInfo]::new($ps,$arg)
    $info.UserName=$name;$info.Domain=$env:COMPUTERNAME;$info.Password=$secret;$info.LoadUserProfile=$true
    $info.WorkingDirectory=$folder;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    Write-Host 'PHASE: start disposable standard-user profile'
    $worker=[Diagnostics.Process]::Start($info)
    if(-not $worker){throw 'Disposable child did not start.'}
    $worker.BeginErrorReadLine()
    $safe=[Collections.Generic.List[string]]::new();$clock=[Diagnostics.Stopwatch]::StartNew();$line=$worker.StandardOutput.ReadLineAsync()
    while($clock.Elapsed.TotalSeconds -lt 360){
        if(-not $line.Wait(250)){if($worker.HasExited){break};continue}
        if($null -eq $line.Result){break}
        if($line.Result -cmatch '^(?:PHASE|PASS|FAIL): [A-Za-z0-9 .,:()_-]{1,140}$'){
            if($safe.Count -ge 15){throw 'Unexpected excess fixture output.'}
            $safe.Add($line.Result);Write-Host $line.Result
        }
        $line=$worker.StandardOutput.ReadLineAsync()
    }
    if(-not $worker.HasExited -and -not $worker.WaitForExit(1000)){throw 'Hosted standard-user acceptance timed out.'}
    if($worker.ExitCode -ne 0 -or $safe -cnotcontains 'PASS: genuine Home companion switch and rollback opened actual native windows, preserved old base and foreign link.'){throw 'Missing genuine same-family native Switch acceptance.'}
    if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protected}).Count){throw 'Standalone companion fixture created a Home task.'}
}finally{
    if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(3000)};$worker.Dispose()}
    if($child){Remove-LocalUser -SID $child.SID}
    $secret.Dispose()
    # The hosted VM owns this sealed disposable profile and scratch.
}