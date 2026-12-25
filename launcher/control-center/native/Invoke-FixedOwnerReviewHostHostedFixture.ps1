#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:CAFE_CENTER_HOSTED_ACCEPTANCE -cne 'DISPOSABLE-ONLY-NO-ACTIVATION' -or $env:CAFE_CENTER_NATIVE_FIXED_HOST_TEST -cne 'FIXED-HOST-JOURNAL-ONLY'){throw 'Hosted fixed native producer fixture only.'}
$source=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
if((& git -C $source rev-parse HEAD) -cne $env:GITHUB_SHA -or @(git -C $source status --porcelain).Count){throw 'Exact approved fixture checkout required.'}
$inputs=Join-Path $env:RUNNER_TEMP 'CafeCenterExactHostedInputs'
$base=[IO.Path]::GetFullPath([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)).TrimEnd('\')
$folder=Join-Path $base ('CafeCenterFixedHosted-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $folder){throw 'Unexpected native fixture directory collision.'}
$null=[IO.Directory]::CreateDirectory($folder)
$account='CafeCCFixed'+[guid]::NewGuid().ToString('N').Substring(0,8)
$secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
$child=$null;$worker=$null
try{
    foreach($file in @(
        'launcher/control-center/Invoke-CafeCenterIndependentOwnerEnrollmentReview.ps1',
        'launcher/control-center/CafeControlCenterInstall.psm1','launcher/control-center/CafeControlCenterIndependentProof.psm1',
        'launcher/managed/CafeManagedInstallerAttestation.psm1','home-remote/managed/CafeManagedCore.psm1',
        'launcher/control-center/native/Test-FixedOwnerReviewHost.ps1','launcher/control-center/native/FirstAdoptionPlan.cs',
        'launcher/control-center/native/ReviewResourceClosure.cs','launcher/control-center/native/FixedOwnerReviewHost.cs',
        'launcher/control-center/native/FirstAdoptionJournalPlan.cs','launcher/control-center/native/DisposableProofJournal.cs')){
        $dest=Join-Path $folder $file
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        Copy-Item -LiteralPath (Join-Path $source $file) -Destination $dest
    }
    foreach($leaf in @('home17','home19','independent20','controller20','trust')){
        $dest=Join-Path $folder $leaf;$null=[IO.Directory]::CreateDirectory($dest)
        $names=switch($leaf){
            'trust'{@('gh.exe','trusted-root.jsonl')}
            'controller20'{@('CafeManagedUpdateHost.exe','controller-proof.jsonl')}
            default{@('CafeControlCenter.ps1','control-center-proof.jsonl')}
        }
        foreach($name in $names){Copy-Item -LiteralPath (Join-Path (Join-Path $inputs $leaf) $name) -Destination (Join-Path $dest $name)}
    }
    $child=New-LocalUser -Name $account -Password $secret -Description 'Disposable Cafe fixed host journal fixture'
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
    $script=Join-Path $folder 'launcher/control-center/native/Test-FixedOwnerReviewHost.ps1'
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $arg='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -File "'+$script+'" -Scope DisposableOnly -HostedResult -ExpectedOwnerSid '+$sid
    $arg+=' -LegacyHome17Artifact "'+(Join-Path $folder 'home17')+'" -Home19Artifact "'+(Join-Path $folder 'home19')+'" -Independent20Artifact "'+(Join-Path $folder 'independent20')+'" -Home20ControllerArtifact "'+(Join-Path $folder 'controller20')+'"'
    $arg+=' -VerifierPath "'+(Join-Path $folder 'trust\gh.exe')+'" -TrustedRootPath "'+(Join-Path $folder 'trust\trusted-root.jsonl')+'"'
    $info=[Diagnostics.ProcessStartInfo]::new($ps,$arg)
    $info.UserName=$account;$info.Domain=$env:COMPUTERNAME;$info.Password=$secret;$info.LoadUserProfile=$true
    $info.WorkingDirectory=$folder;$info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    # Same guarded host-account pattern: no inherited token environment
    # manipulation; child refuses GH_TOKEN and GITHUB_TOKEN itself.
    $worker=[Diagnostics.Process]::Start($info)
    $out=$worker.StandardOutput.ReadToEndAsync();$err=$worker.StandardError.ReadToEndAsync()
    if(-not $worker.WaitForExit(180000)){throw 'Fixed native standard-user fixture timed out.'}
    if($worker.ExitCode -ne 0 -or -not $out.Wait(10000) -or -not $err.Wait(10000) -or $out.Result.Length -gt 2048 -or $err.Result.Length){throw 'Fixed native standard-user fixture failed.'}
    $receipt=$out.Result|ConvertFrom-Json -ErrorAction Stop
    $expected=@{
        Status='FixedNativeHostDisposableProofJournalVerified'
        HostedStandardUserVerified=$true
        Home19ProofSha256='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'
        Independent20ProofSha256='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'
        Controller20ProofSha256='ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc'
        FixedBundleVerified=$true;DisarmedHostVerified=$true;DisposableJournalRecoveryVerified=$true
        ActualPairedAcceptance=$false;ActualOwnerConsent=$false;ProductionActivation=$false
    }
    if(@($receipt.PSObject.Properties.Name).Count -ne $expected.Count){throw 'Unexpected fixed native fixture receipt fields.'}
    foreach($key in $expected.Keys){
        $actual=$receipt.PSObject.Properties[$key].Value
        if($actual.GetType() -ne $expected[$key].GetType() -or $actual -cne $expected[$key]){throw 'Unexpected fixed native fixture receipt value.'}
    }
    $result=Join-Path $env:RUNNER_TEMP 'fixed-native-host-disposable-review.json'
    if(Test-Path -LiteralPath $result){throw 'Unexpected existing fixture result.'}
    [IO.File]::WriteAllText($result,(ConvertTo-Json $receipt -Compress),[Text.UTF8Encoding]::new($false))
    'PASS: fixed native proof resources, disarmed host and actual disposable journal under isolated standard user; no actual owner consent or activation.'
}finally{
    if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(5000)};$worker.Dispose()}
    if($child){Remove-LocalUser -SID $child.SID -ErrorAction Stop}
    $physical=(Resolve-Path -LiteralPath $folder).ProviderPath
    if([IO.Path]::GetDirectoryName($physical) -ine $base -or [IO.Path]::GetFileName($physical) -cnotmatch '\ACafeCenterFixedHosted-[a-f0-9]{32}\z'){throw 'Refuse unrelated native fixture cleanup.'}
    if([IO.File]::GetAttributes($physical) -band [IO.FileAttributes]::ReparsePoint){throw 'Refuse redirected fixture cleanup.'}
    Remove-Item -LiteralPath $physical -Recurse -Force
}
