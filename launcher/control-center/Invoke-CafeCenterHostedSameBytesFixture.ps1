#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# This supervisor is deliberately not runnable on the paired/user PC.
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:CAFE_CENTER_HOSTED_ACCEPTANCE -cne 'DISPOSABLE-ONLY-NO-ACTIVATION'){
    throw 'Hosted disposable standard-user enrollment review only.'
}
$source=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if((& git -C $source rev-parse HEAD) -cne $env:GITHUB_SHA -or @(git -C $source status --porcelain).Count){throw 'Exact approved review checkout missing.'}
$inputs=Join-Path $env:RUNNER_TEMP 'CafeCenterExactHostedInputs'
$folder=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)) ('CafeCenterHostedReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($folder)
$account='CafeCCReview'+[guid]::NewGuid().ToString('N').Substring(0,8)
$secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
$child=$null;$worker=$null
try{
    foreach($file in @('launcher/control-center/Invoke-CafeCenterSameBytesNativeAcceptanceReview.ps1','launcher/control-center/CafeControlCenterInstall.psm1','launcher/control-center/CafeControlCenterIndependentProof.psm1','launcher/control-center/CafeControlCenterEnrollmentReview.psm1','launcher/control-center/CafeControlCenterSelectionReview.psm1','launcher/managed/CafeManagedInstallerAttestation.psm1','home-remote/managed/CafeManagedCore.psm1')){
        $dest=Join-Path $folder $file
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        Copy-Item -LiteralPath (Join-Path $source $file) -Destination $dest
    }
    foreach($leaf in @('home17','home19','independent20','trust')){
        $dest=Join-Path $folder $leaf;$null=[IO.Directory]::CreateDirectory($dest)
        $names=if($leaf -ceq 'trust'){@('gh.exe','trusted-root.jsonl')}else{@('CafeControlCenter.ps1','control-center-proof.jsonl')}
        foreach($name in $names){Copy-Item -LiteralPath (Join-Path (Join-Path $inputs $leaf) $name) -Destination (Join-Path $dest $name)}
    }
    $child=New-LocalUser -Name $account -Password $secret -Description 'Disposable GitHub-hosted Control Center proof review'
    $sid=$child.SID.Value
    if($sid -cin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})){throw 'Fixture account unexpectedly elevated.'}
    if($sid -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $child}
    $acl=Get-Acl -LiteralPath $folder
    $acl.SetAccessRuleProtection($true,$false)
    foreach($adminSid in @('S-1-5-18','S-1-5-32-544')){
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(([Security.Principal.SecurityIdentifier]::new($adminSid)),[Security.AccessControl.FileSystemRights]::FullControl,'ContainerInherit,ObjectInherit','None','Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($child.SID,[Security.AccessControl.FileSystemRights]::ReadAndExecute,'ContainerInherit,ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $folder -AclObject $acl
    $script=Join-Path $folder 'launcher/control-center/Invoke-CafeCenterSameBytesNativeAcceptanceReview.ps1'
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $arg='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -File "'+$script+'" -Scope DisposableOnly -ExpectedOwnerSid '+$sid+' -ResultJson'
    $arg+=' -Home17ArtifactDirectory "'+(Join-Path $folder 'home17')+'" -Home19ArtifactDirectory "'+(Join-Path $folder 'home19')+'" -Independent20ArtifactDirectory "'+(Join-Path $folder 'independent20')+'"'
    $arg+=' -VerifierPath "'+(Join-Path $folder 'trust\gh.exe')+'" -TrustedRootPath "'+(Join-Path $folder 'trust\trusted-root.jsonl')+'"'
    $info=[Diagnostics.ProcessStartInfo]::new($ps,$arg)
    $info.UserName=$account;$info.Domain=$env:COMPUTERNAME;$info.Password=$secret;$info.LoadUserProfile=$true
    $info.WorkingDirectory=$folder;$info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    # Do not access EnvironmentVariables: Windows constructs the new user's
    # profile environment. Child independently refuses inherited GH tokens.
    $worker=[Diagnostics.Process]::Start($info)
    $out=$worker.StandardOutput.ReadToEndAsync();$err=$worker.StandardError.ReadToEndAsync()
    if(-not $worker.WaitForExit(180000)){throw 'Disposable standard-user proof fixture timed out.'}
    if($worker.ExitCode -ne 0 -or -not $out.Wait(10000) -or -not $err.Wait(10000) -or $out.Result.Length -gt 4096 -or $err.Result.Length){throw 'Disposable standard-user proof fixture failed.'}
    $receipt=$out.Result|ConvertFrom-Json -ErrorAction Stop
    # Exact closed review receipt; no synthetic paired/owner elevation.
    if($receipt.Status -cne 'NativeSameBytesDisposableReviewVerified' -or $receipt.OriginalHomeSource -cne 'a3323f66df81db23c45a3857ba7a2725e009bb72' -or
       $receipt.IndependentSource -cne '0795b7cd9282787942d2544cf980adb0000d6f00' -or $receipt.CompanionSha256 -cne '362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be' -or
       $receipt.OriginalProofSha256 -cne '0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db' -or
       $receipt.IndependentProofSha256 -cne 'de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d' -or
       $receipt.NativeDefaultNoVerified -isnot [bool] -or -not $receipt.NativeDefaultNoVerified -or
       $receipt.ProtectedFixtureReceiptVerified -isnot [bool] -or -not $receipt.ProtectedFixtureReceiptVerified -or
       $receipt.HostedStandardUserVerified -isnot [bool] -or -not $receipt.HostedStandardUserVerified -or
       $receipt.ActualPairedAcceptance -isnot [bool] -or $receipt.ActualPairedAcceptance -or $receipt.ActualOwnerConsent -isnot [bool] -or $receipt.ActualOwnerConsent -or
       $receipt.ProductionActivation -isnot [bool] -or $receipt.ProductionActivation -or @($receipt.PSObject.Properties.Name).Count -ne 12){throw 'Unexpected disposable acceptance receipt.'}
    $result=Join-Path $env:RUNNER_TEMP 'native-disposable-review.json'
    if(Test-Path -LiteralPath $result){throw 'Existing unexpected disposable result.'}
    [IO.File]::WriteAllText($result,(ConvertTo-Json $receipt -Compress),[Text.UTF8Encoding]::new($false))
    'PASS: genuine exact selected Home and independent proof, native default-No and protected same-byte enrollment under isolated standard user; no real owner consent or activation.'
}finally{
    if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(5000)};$worker.Dispose()}
    if($child){Remove-LocalUser -SID $child.SID -ErrorAction Stop}
    $physical=(Resolve-Path -LiteralPath $folder).ProviderPath
    if([IO.Path]::GetDirectoryName($physical) -ine [IO.Path]::GetFullPath([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)).TrimEnd('\') -or
        [IO.Path]::GetFileName($physical) -cnotmatch '\ACafeCenterHostedReview-[a-f0-9]{32}\z'){throw 'Refuse unrelated fixture cleanup.'}
    Remove-Item -LiteralPath $physical -Recurse -Force
}
