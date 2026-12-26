#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# This supervisor creates only its own isolated test user on a disposable hosted Windows VM.
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_EVENT_NAME -cne 'pull_request' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_REF -cnotmatch '\Arefs/pull/[1-9][0-9]*/merge\z' -or
   $env:GITHUB_WORKFLOW_REF -cne ('fabjoncela/Cs-script/.github/workflows/cafe-home-desktop-staging-fixture.yml@'+$env:GITHUB_REF) -or
   $env:CAFE_DESKTOP_STAGING_HOSTED_FIXTURE -cne 'INERT-REVIEW-ONLY'){throw 'Expected explicitly scoped disposable hosted staging fixture.'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
try{if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or -not ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Hosted supervisor cannot create a standard test profile.'}}finally{$id.Dispose();$self.Dispose()}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))
$head=& git -C $repo rev-parse HEAD
if($LASTEXITCODE -or $head -cne $env:GITHUB_SHA -or @(git -C $repo status --porcelain).Count){throw 'Exact clean hosted checkout required.'}
$protected=@('CafeLauncherHomeRemote','CafeLauncherHomeManagedUpdate','CafeLauncherManagedHomeStarter')
if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protected}).Count){throw 'Unexpected preexisting Home task in disposable host.'}
$programData=[Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
$root=Join-Path $programData ('CafeDesktopStagingHosted-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$user=$null;$secret=$null;$ready=$null;$worker=$null
function New-StandardFixtureInfo([string]$Script,[string]$Arguments){
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $arg='-NoLogo -NoProfile -NonInteractive -STA -File "'+$Script+'" '+$Arguments
    $info=[Diagnostics.ProcessStartInfo]::new($ps,$arg)
    $info.UserName=$name;$info.Domain=$env:COMPUTERNAME;$info.Password=$secret;$info.LoadUserProfile=$true
    $info.WorkingDirectory=$root;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardInput=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $info.EnvironmentVariables.Clear()
    foreach($key in @('SystemRoot','windir','SystemDrive','ComSpec','OS','ProgramFiles','ProgramFiles(x86)','ProgramW6432','ProgramData','ALLUSERSPROFILE','COMPUTERNAME','PROCESSOR_ARCHITECTURE','NUMBER_OF_PROCESSORS')){
        $value=[Environment]::GetEnvironmentVariable($key,'Process');if($value){$info.EnvironmentVariables[$key]=$value}
    }
    $info.EnvironmentVariables['PATH']=[Environment]::SystemDirectory+';'+[IO.Path]::GetDirectoryName([Environment]::SystemDirectory)
    return $info
}
try{
    # Build only the exact four named inert fixture bundles, never a release or real review entry.
    $fixtureRoot=Join-Path $root 'fixtures';$null=[IO.Directory]::CreateDirectory($fixtureRoot)
    $rows=@()
    foreach($i in 1,2,4,8){
        $path=Join-Path $fixtureRoot ('w'+$i)
        $result=& (Join-Path $PSScriptRoot 'Build-CafeManagedUpdateHost.ps1') -OutputDirectory $path -Fixture -DesktopStagingFixture -DesktopStagingWorkers $i
        $exe=Join-Path $path 'CafeManagedUpdateHost.Fixture.exe'
        if($result.Status -cne 'InertFixture' -or $result.Executable -ine $exe -or (Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant() -cne $result.Sha256 -or @(Get-ChildItem -LiteralPath $path -Force).Count -ne 1){throw 'Inert full-bundle build failed.'}
        $rows+=@{workers=$i;sha256=$result.Sha256}
    }
    $inventory=Join-Path $root 'inventory.json';[IO.File]::WriteAllText($inventory,(ConvertTo-Json -InputObject $rows -Compress),[Text.UTF8Encoding]::new($false))
    foreach($leaf in 'Test-CafeHomeDesktopStagingFixture.ps1','Invoke-CafeDesktopStagingHostedProfileReady.ps1'){
        $from=Join-Path $PSScriptRoot $leaf;$to=Join-Path $root $leaf;[IO.File]::Copy($from,$to,$false)
        if((Get-FileHash -LiteralPath $from).Hash -cne (Get-FileHash -LiteralPath $to).Hash){throw 'Sealed fixture script differs.'}
    }
    $name='CafeHStage'+[guid]::NewGuid().ToString('N').Substring(0,8)
    $secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
    $user=New-LocalUser -Name $name -Password $secret -Description 'Disposable Cafe staging fixture'
    $sid=$user.SID.Value
    if($sid -cin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})){throw 'Unexpected administrator fixture user.'}
    if($sid -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $user}
    $acl=Get-Acl -LiteralPath $root;$acl.SetAccessRuleProtection($true,$false)
    foreach($a in 'S-1-5-18','S-1-5-32-544'){$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(([Security.Principal.SecurityIdentifier]::new($a)),'FullControl','ContainerInherit, ObjectInherit','None','Allow'))}
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($user.SID,'ReadAndExecute','ContainerInherit, ObjectInherit','None','Allow'));Set-Acl -LiteralPath $root -AclObject $acl
    # Independently verified ordinary loaded secondary-logon profile before
    # any native timing launch; not a claim of fresh desktop sign-in or startup speed.
    $ready=[Diagnostics.Process]::Start((New-StandardFixtureInfo (Join-Path $root 'Invoke-CafeDesktopStagingHostedProfileReady.ps1') ('-ExpectedSid '+$sid)))
    $ro=$ready.StandardOutput.ReadLineAsync();$re=$ready.StandardError.ReadLineAsync()
    if(-not $ro.Wait(30000) -or $ro.Result -cne 'DisposableProfileReady' -or $ready.HasExited){throw 'Ordinary loaded profile readiness unavailable.'}
    $profiles=@(Get-CimInstance -ClassName Win32_UserProfile -Filter ("SID='"+$sid+"'"))
    if($profiles.Count -ne 1 -or -not $profiles[0].Loaded -or $profiles[0].Special -or $profiles[0].SID -cne $sid -or $profiles[0].LocalPath -cnotmatch '(?i)\\CafeHStage[a-f0-9]{8}\z'){throw 'Independent ordinary profile readiness unavailable.'}
    $worker=[Diagnostics.Process]::Start((New-StandardFixtureInfo (Join-Path $root 'Test-CafeHomeDesktopStagingFixture.ps1') ('-FixtureRoot "'+$fixtureRoot+'" -FixtureInventory "'+$inventory+'" -ExpectedSid '+$sid)))
    $worker.StandardInput.Close();$worker.BeginErrorReadLine()
    $clock=[Diagnostics.Stopwatch]::StartNew();$line=$worker.StandardOutput.ReadLineAsync();$safe=[Collections.Generic.List[string]]::new()
    while($clock.Elapsed.TotalSeconds -lt 220){
        if(-not $line.Wait(250)){if($worker.HasExited){break};continue}
        if($null -eq $line.Result){break}
        if($line.Result -cmatch '\A(?:PASS|FAIL): [A-Za-z0-9 .,:_-]{1,180}\z'){
            if($safe.Count -ge 12){throw 'Unexpected excess inert fixture receipts.'}
            $safe.Add($line.Result);Write-Host $line.Result
        }
        $line=$worker.StandardOutput.ReadLineAsync()
    }
    if(-not $worker.HasExited -and -not $worker.WaitForExit(1000)){throw 'Inert staging worker timed out.'}
    if($worker.ExitCode -ne 0 -or $safe -cnotcontains 'PASS: exact 1 2 4 8 inert full bundle staging review only.'){throw 'Inert staging review did not qualify.'}
    foreach($i in 1,2,4,8){if(@($safe|Where-Object {$_ -cmatch ('\APASS: worker '+$i+' ')}).Count -ne 2){throw 'Missing exact worker evidence.'}}
    if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protected}).Count){throw 'Unexpected Home task after staging review.'}
    $ready.StandardInput.WriteLine('DisposableProfileDone');$ready.StandardInput.Close()
    if(-not $ready.WaitForExit(5000) -or $ready.ExitCode -ne 0 -or -not $re.Wait(1000) -or $null -ne $re.Result){throw 'Ordinary profile diagnostic closure failed.'}
    'PASS: hosted ordinary standard-user inert staging review, no release or live runtime.'
}finally{
    if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(3000)};$worker.Dispose()}
    if($ready){if(-not $ready.HasExited){try{$ready.StandardInput.WriteLine('DisposableProfileDone');$ready.StandardInput.Close()}catch{};if(-not $ready.WaitForExit(3000)){$ready.Kill();$null=$ready.WaitForExit(3000)}};$ready.Dispose()}
    if($user){Remove-LocalUser -SID $user.SID};if($secret){$secret.Dispose()}
    $own=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($own -and $own.Parent.FullName -ieq $programData -and $own.Name -cmatch '\ACafeDesktopStagingHosted-[a-f0-9]{32}\z' -and -not ($own.Attributes-band [IO.FileAttributes]::ReparsePoint)){Remove-Item -LiteralPath $own.FullName -Recurse -Force}
}