#Requires -Version 5.1
param([switch]$InitializedProfileDiagnostic,[ref]$DiagnosticAccountWitness)
# GitHub-hosted, disposable standard-user native containment/grammar fixture.
# No real Home setup, pairing, status proof, production executable launch or publication.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Test-HostedStatusSourcePath([string]$Relative){
    $Relative -ceq 'home-remote/managed/native/CafeManagedUpdateHost.manifest' -or (
        $Relative -cmatch '\A(?:home-remote/(?:managed|start-broker-review)|launcher/(?:managed|control-center))/(?:[A-Za-z0-9_.-]+/)*[A-Za-z0-9_.-]+\.(?:ps1|psm1|cs)\z' -and
        $Relative -notmatch '(?:^|/)\.\.(?:/|$)')
}
function Set-HostedStatusChildEnvironment([Diagnostics.ProcessStartInfo]$Info){
    $Info.EnvironmentVariables.Clear()
    foreach($key in @('SystemRoot','windir','SystemDrive','ComSpec','OS','ProgramFiles','ProgramFiles(x86)','ProgramW6432','ProgramData','ALLUSERSPROFILE','COMPUTERNAME','PROCESSOR_ARCHITECTURE','NUMBER_OF_PROCESSORS')){
        $value=[Environment]::GetEnvironmentVariable($key,'Process')
        if(-not [string]::IsNullOrEmpty($value)){$Info.EnvironmentVariables[$key]=$value}
    }
    # Fixed OS paths only; do not inherit a caller-controlled executable search path.
    $Info.EnvironmentVariables['PATH']=[Environment]::SystemDirectory+';'+[IO.Path]::GetDirectoryName([Environment]::SystemDirectory)
}
$manual=$env:GITHUB_EVENT_NAME -ceq 'workflow_dispatch' -and $env:GITHUB_REF -ceq 'refs/heads/main'
$pr=$env:GITHUB_EVENT_NAME -ceq 'pull_request' -and $env:GITHUB_REF -cmatch '\Arefs/pull/[1-9][0-9]*/merge\z'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or (-not $manual -and -not $pr) -or
   $env:GITHUB_WORKFLOW_REF -cne ('fabjoncela/Cs-script/.github/workflows/cafe-home-native-route-prequal.yml@'+$env:GITHUB_REF) -or
   $env:CAFE_HOSTED_STATUS_FIXTURE -cne 'DISPOSABLE-CONTAINMENT-ONLY'){
    throw 'Expected explicitly scoped hosted containment fixture.'
}
if(($InitializedProfileDiagnostic -or $PSBoundParameters.ContainsKey('DiagnosticAccountWitness')) -and (-not $pr -or $env:CAFE_HOSTED_PROFILE_DIAGNOSTIC -cne 'DISTINCT-ACCOUNT-COMPARISON-ONLY')){throw 'Expected explicitly scoped profile initialization diagnostic.'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or
       -not ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        throw 'Hosted supervisor lacks interactive standard-user test host.'
    }
}finally{$self.Dispose();$id.Dispose()}
$programData=[Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
$folder=Join-Path $programData ('CafeHomeHostedStatus-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $folder){throw 'Unexpected existing hosted fixture folder.'}
$null=[IO.Directory]::CreateDirectory($folder)
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))
$sourceDirs=@('home-remote/managed','home-remote/start-broker-review','launcher/managed','launcher/control-center')
$user=$null;$worker=$null;$secret=$null;$readiness=$null
try{
    # Fixed tracked source closure, never caller paths or an installed profile.
    $head=& git -C $repo rev-parse HEAD
    if($LASTEXITCODE -ne 0 -or $head -cne $env:GITHUB_SHA -or @(git -C $repo status --porcelain).Count){throw 'Exact clean hosted checkout required.'}
    $tracked=@(& git -C $repo ls-files -- $sourceDirs | Where-Object {Test-HostedStatusSourcePath $_})
    if($LASTEXITCODE -ne 0 -or $tracked.Count -lt 50 -or $tracked.Count -gt 600 -or $tracked -cnotcontains 'home-remote/managed/native/CafeManagedUpdateHost.manifest'){throw 'Unexpected fixed source inventory.'}
    $dest=Join-Path $folder 'source'
    $null=[IO.Directory]::CreateDirectory($dest)
    foreach($relative in $tracked){
        if(-not (Test-HostedStatusSourcePath $relative)){throw 'Unexpected source path.'}
        $from=Join-Path $repo $relative;$to=Join-Path $dest $relative
        $file=Get-Item -LiteralPath $from
        if($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -lt 1 -or $file.Length -gt 2MB){throw 'Unsafe source asset.'}
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
        [IO.File]::Copy($from,$to,$false)
        if((Get-FileHash -LiteralPath $from).Hash -cne (Get-FileHash -LiteralPath $to).Hash){throw 'Sealed source mismatch.'}
    }
    # Compile only the exact inert fixture under the trusted disposable
    # supervisor before the standard-user account exists. No release or
    # production candidate, no execution under supervisor privileges.
    $bin=Join-Path $folder 'inert'
    $build=& (Join-Path $dest 'home-remote\managed\native\Build-CafeManagedUpdateHost.ps1') -OutputDirectory $bin -Fixture
    $exe=Join-Path $bin 'CafeManagedUpdateHost.Fixture.exe'
    if($build.Status -cne 'InertFixture' -or $build.Executable -ine $exe -or $build.Sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
       @(Get-ChildItem -LiteralPath $bin -Force).Count -ne 1){throw 'Exact inert supervisor build unavailable.'}
    $asset=Get-Item -LiteralPath $exe
    if($asset.PSIsContainer -or ($asset.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $asset.Length -lt 1 -or $asset.Length -gt 2MB -or
       (Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant() -cne $build.Sha256){throw 'Inert fixture digest or size differs.'}
    $fixtureSha=$build.Sha256
    $entry=Join-Path $folder 'Invoke-HostedHomeStatusContainmentChild.ps1'
    [IO.File]::Copy((Join-Path $PSScriptRoot 'Invoke-HostedHomeStatusContainmentChild.ps1'),$entry,$false)
    if((Get-FileHash -LiteralPath $entry).Hash -cne (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'Invoke-HostedHomeStatusContainmentChild.ps1')).Hash){throw 'Sealed child mismatch.'}
    if($InitializedProfileDiagnostic){
        $profileEntry=Join-Path $folder 'Invoke-HostedHomeStatusProfileReady.ps1'
        $profileSource=Join-Path $PSScriptRoot 'Invoke-HostedHomeStatusProfileReady.ps1'
        [IO.File]::Copy($profileSource,$profileEntry,$false)
        if((Get-FileHash -LiteralPath $profileSource).Hash -cne (Get-FileHash -LiteralPath $profileEntry).Hash){throw 'Sealed profile diagnostic differs.'}
    }
    $protected=@('CafeLauncherHomeRemote','CafeLauncherHomeManagedUpdate','CafeLauncherManagedHomeStarter')
    if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protected}).Count){throw 'Unexpected Home task in disposable VM.'}
    $name='CafeHStatus'+[guid]::NewGuid().ToString('N').Substring(0,8)
    $secret=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
    $user=New-LocalUser -Name $name -Password $secret -Description 'Disposable hosted Cafe status containment test'
    $sid=$user.SID.Value
    if($PSBoundParameters.ContainsKey('DiagnosticAccountWitness')){$DiagnosticAccountWitness.Value=$sid}
    if($sid -cin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})){throw 'Unexpected administrator test user.'}
    if($sid -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $user}
    $acl=Get-Acl -LiteralPath $folder
    $acl.SetAccessRuleProtection($true,$false)
    foreach($adminSid in @('S-1-5-18','S-1-5-32-544')){
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(([Security.Principal.SecurityIdentifier]::new($adminSid)),
            [Security.AccessControl.FileSystemRights]::FullControl,'ContainerInherit, ObjectInherit','None','Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($user.SID,[Security.AccessControl.FileSystemRights]::ReadAndExecute,'ContainerInherit, ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $folder -AclObject $acl
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    if($InitializedProfileDiagnostic){
        # A distinct fresh account from the cold fixture, normal secondary
        # logon with profile loaded. No native status process has run for it.
        $profileArg='-NoLogo -NoProfile -NonInteractive -STA -File "'+$profileEntry+'" -ExpectedSid '+$sid
        $profileInfo=[Diagnostics.ProcessStartInfo]::new($ps,$profileArg)
        $profileInfo.UserName=$name;$profileInfo.Domain=$env:COMPUTERNAME;$profileInfo.Password=$secret;$profileInfo.LoadUserProfile=$true
        $profileInfo.WorkingDirectory=$folder;$profileInfo.UseShellExecute=$false;$profileInfo.CreateNoWindow=$true
        $profileInfo.RedirectStandardInput=$true;$profileInfo.RedirectStandardOutput=$true;$profileInfo.RedirectStandardError=$true
        Set-HostedStatusChildEnvironment $profileInfo
        $readiness=[Diagnostics.Process]::Start($profileInfo)
        if(-not $readiness){throw 'Profile diagnostic logon unavailable.'}
        $profileOut=$readiness.StandardOutput.ReadLineAsync();$profileError=$readiness.StandardError.ReadLineAsync()
        if(-not $profileOut.Wait(30000) -or $profileOut.Result -cne 'DisposableProfileReady' -or $readiness.HasExited){
            $label='NoReadyReceipt'
            if($profileError.IsCompleted -and $profileError.Result -cmatch '\ADisposableProfileRefused (ProfileIdentity|ProfileFolders|ProfileHive|UnexpectedProfileInput|Other)\z'){$label=$Matches[1]}
            Write-Host ('DIAGNOSTIC: ordinary profile readiness refused '+$label+'.')
            throw 'Profile diagnostic readiness unavailable.'
        }
        # Independently verify the actual loaded nonspecial profile from
        # supervisor CIM, not a self-reported status; never print identity.
        $profiles=@(Get-CimInstance -ClassName Win32_UserProfile -Filter ("SID='"+$sid+"'"))
        $profileReason=if($profiles.Count -ne 1){'Missing'}elseif(-not $profiles[0].Loaded){'NotLoaded'}elseif($profiles[0].Special){'Special'}elseif($profiles[0].LocalPath -cnotmatch '(?i)\\CafeHStatus[a-f0-9]{8}\z'){'PathMismatch'}elseif($profiles[0].SID -cne $sid){'SidMismatch'}else{'Ready'}
        if($profileReason -cne 'Ready'){Write-Host ('DIAGNOSTIC: independent profile readiness refused '+$profileReason+'.');throw 'Independent profile readiness unavailable.'}
        Write-Host 'DIAGNOSTIC: actual ordinary secondary logon and loaded profile verified independently; no desktop sign-in claimed.'
    }
    $arg='-NoLogo -NoProfile -NonInteractive -STA -File "'+$entry+'" -ExpectedSid '+$sid+' -FixtureSha256 '+$fixtureSha
    $info=[Diagnostics.ProcessStartInfo]::new($ps,$arg)
    $info.UserName=$name;$info.Domain=$env:COMPUTERNAME;$info.Password=$secret;$info.LoadUserProfile=$true
    $info.WorkingDirectory=$folder;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    Set-HostedStatusChildEnvironment $info
    $worker=[Diagnostics.Process]::Start($info)
    if(-not $worker){throw 'Disposable standard-user status child did not start.'}
    $worker.BeginErrorReadLine()
    $safe=[Collections.Generic.List[string]]::new();$clock=[Diagnostics.Stopwatch]::StartNew();$line=$worker.StandardOutput.ReadLineAsync()
    while($clock.Elapsed.TotalSeconds -lt 150){
        if(-not $line.Wait(250)){if($worker.HasExited){break};continue}
        if($null -eq $line.Result){break}
        if($line.Result -cmatch '^(?:PASS|FAIL): [A-Za-z0-9 .,:()_-]{1,180}$'){
            if($safe.Count -ge 10){throw 'Unexpected excess fixture output.'}
            $safe.Add($line.Result);Write-Host $line.Result
        }
        $line=$worker.StandardOutput.ReadLineAsync()
    }
    if(-not $worker.HasExited -and -not $worker.WaitForExit(1000)){throw 'Hosted standard-user containment fixture timed out.'}
    if($worker.ExitCode -ne 0 -or $safe -cnotcontains 'PASS: native status fixture and descendant containment completed in disposable standard user.'){throw 'Hosted inert status containment not qualified.'}
    if($InitializedProfileDiagnostic){
        Write-Host 'DIAGNOSTIC: initialized distinct profile first native exact status and descendants passed before diagnostic-only closure.'
        $closure='Ready'
        if($readiness.HasExited){$closure='PrematureExit'}else{
            try{$readiness.StandardInput.WriteLine('DisposableProfileDone');$readiness.StandardInput.Close()}catch{$closure='PipeCloseFailed'}
            if($closure -ceq 'Ready'){
                if(-not $readiness.WaitForExit(5000)){$closure='ExitTimeout'}elseif($readiness.ExitCode -ne 0){$closure='NonzeroExit'}
                elseif(-not $profileError.Wait(1000)){$closure='StderrDeadline'}elseif($null -ne $profileError.Result){$closure='StderrUnexpected'}
            }
        }
        if($closure -cne 'Ready'){
            if($profileError.IsCompleted -and $profileError.Result -cmatch '\ADisposableProfileRefused (ProfileIdentity|ProfileFolders|ProfileHive|UnexpectedProfileInput|Other)\z'){$closure+=' '+$Matches[1]}
            Write-Host ('DIAGNOSTIC: profile helper closure refused '+$closure+'.')
            throw 'Profile diagnostic logon closure failed.'
        }
        Write-Host 'DIAGNOSTIC: profile helper closed normally.'
    }
    if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $protected}).Count){throw 'Unexpected Home task after containment fixture.'}
}finally{
    if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(3000)};$worker.Dispose()}
    if($readiness){if(-not $readiness.HasExited){try{$readiness.StandardInput.WriteLine('DisposableProfileDone');$readiness.StandardInput.Close()}catch{};if(-not $readiness.WaitForExit(3000)){$readiness.Kill();$null=$readiness.WaitForExit(3000)}};$readiness.Dispose()}
    if($user){Remove-LocalUser -SID $user.SID}
    if($secret){$secret.Dispose()}
    $owned=Get-Item -LiteralPath $folder -ErrorAction SilentlyContinue
    if($owned -and $owned.Parent.FullName -ieq $programData -and $owned.Name -cmatch '\ACafeHomeHostedStatus-[a-f0-9]{32}\z' -and -not ($owned.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        # Child has read-only source access; this is the exact supervisor-created scratch.
        Remove-Item -LiteralPath $owned.FullName -Recurse -Force
    }
}
