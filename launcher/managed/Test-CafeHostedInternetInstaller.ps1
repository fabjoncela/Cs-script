#Requires -Version 5.1
param([Parameter(Mandatory)][string]$ApprovedSource)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_EVENT_NAME -cne 'pull_request' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_HEAD_REF -cne 'dot/review-cafe-hosted-acceptance-14' -or $env:GITHUB_BASE_REF -cne 'main' -or
   $env:GITHUB_WORKFLOW_REF -cnotmatch '\Afabjoncela/Cs-script/\.github/workflows/cafe-managed-setup-acceptance\.yml@refs/pull/[1-9][0-9]*/merge\z' -or
   $env:RUNNER_OS -cne 'Windows' -or $env:TEST_INSTALL_AUTHORIZED -cne 'true'){
    throw 'This script must not run off an approved disposable GitHub-hosted Windows VM.'
}
$public15=$env:CAFE_TEST_CASE -ceq 'public15'
$protected15=$env:CAFE_TEST_CASE -cin @('protected15','public15')
$consent=$env:CAFE_TEST_CASE -cin @('consent','protected15','public15')
$supervisorCase=$env:CAFE_TEST_CASE -ceq 'supervisor'
if($env:CAFE_TEST_CASE -cnotin @('native','consent','supervisor','protected15','public15')){throw 'Unknown hosted acceptance case.'}
$sourceSha='8e21195e472369855fbfda8f3fa45f054fb045f2'
$tag='cafe-managed-setup-v2026.12.19.14'
$installerSha=$env:TEST_INSTALLER_SHA256
$publisherSha=$env:TEST_PUBLISHER_SHA256
if($installerSha -cnotmatch '\A[a-f0-9]{64}\z' -or $publisherSha -cnotmatch '\A[a-f0-9]{64}\z'){
    throw 'Independently approved installer and publisher SHA-256 values are mandatory.'
}
$ApprovedSource=(Resolve-Path -LiteralPath $ApprovedSource).Path
$actualSource=(& git -C $ApprovedSource rev-parse HEAD)
if($LASTEXITCODE -or $actualSource -cne $sourceSha){throw 'Reviewed source checkout is not exact.'}
$rootApi='https://api.github.com/repos/fabjoncela/Cs-script'
if(-not $env:GH_TOKEN){throw 'Hosted read-only metadata token is missing.'}
$headers=@{Accept='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28';Authorization=('Bearer '+$env:GH_TOKEN)}
$r=Invoke-RestMethod -Uri "$rootApi/releases/tags/$tag" -Headers $headers -TimeoutSec 25
if($r.tag_name -cne $tag -or $r.immutable -isnot [bool] -or -not $r.immutable -or $r.draft){
    throw 'The exact immutable published .14 release is not available.'
}
$asset=@($r.assets|Where-Object {$_.name -ceq 'CafeManagedSetup.exe'})
$url='https://github.com/fabjoncela/Cs-script/releases/download/'+$tag+'/CafeManagedSetup.exe'
if($asset.Count -ne 1 -or $asset[0].browser_download_url -cne $url -or
   $asset[0].state -cne 'uploaded' -or $asset[0].digest -cne ('sha256:'+$installerSha) -or
   $asset[0].size -lt 1 -or $asset[0].size -gt 32MB){
    throw 'The published asset does not match the independently approved installer.'
}
$ref=(Invoke-RestMethod -Uri "$rootApi/git/ref/tags/$tag" -Headers $headers -TimeoutSec 25).object
for($i=0;$i -lt 2 -and $ref.type -ceq 'tag';$i++){
    if($ref.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Invalid annotated tag reference.'}
    $ref=(Invoke-RestMethod -Uri "$rootApi/git/tags/$($ref.sha)" -Headers $headers -TimeoutSec 25).object
}
if($ref.type -cne 'commit' -or $ref.sha -cne $sourceSha){throw 'Tag differs from the approved source.'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$supervisor=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $supervisor.SessionId -eq 0 -or $id.IsSystem -or
       -not ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        throw 'No usable interactive hosted supervisor; no installation attempted.'
    }
}finally{$supervisor.Dispose();$id.Dispose()}

$cli=(Get-Command gh.exe -CommandType Application).Source
$sig=Get-AuthenticodeSignature -LiteralPath $cli
if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate -or
   $sig.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -ne 'GitHub, Inc.'){
    throw 'Hosted GitHub verifier is not authenticated; no installation attempted.'
}
$folder=Join-Path ([Environment]::GetFolderPath('CommonDocuments')) ('CafeInstallerAcceptance-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($folder)
for($p=$folder;$p;$p=[IO.Path]::GetDirectoryName($p)){
    if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Fixture path is redirected.'}
}
$artifact=Join-Path $folder 'CafeManagedSetup.exe'
& (Join-Path ([Environment]::SystemDirectory) 'curl.exe') --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --max-time 90 --max-filesize ([int]$asset[0].size) --output $artifact $url
if($LASTEXITCODE -or (Get-Item -LiteralPath $artifact).Length -ne $asset[0].size -or
   ((Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant() -cne $installerSha)){
    throw 'Downloaded fixture does not match the reviewed installer.'
}
& $cli attestation verify $artifact --repo fabjoncela/Cs-script --signer-workflow fabjoncela/Cs-script/.github/workflows/cafe-managed-setup-release.yml --signer-digest $sourceSha --source-ref ('refs/tags/'+$tag) --source-digest $sourceSha --deny-self-hosted-runners --cert-oidc-issuer https://token.actions.githubusercontent.com --predicate-type https://slsa.dev/provenance/v1 --hostname github.com
if($LASTEXITCODE){throw 'GitHub build proof failed; no installation attempted.'}

if($protected15){
    & (Join-Path $PSScriptRoot 'New-CafeHostedProtected15Fixture.ps1') -StageRoot $folder
    if($public15){
        $transition='cafe-portable-transition-v2026.12.19.14-to-v2026.12.19.15'
        $setup='cafe-managed-setup-v2026.12.19.15'
        $pair=Invoke-RestMethod -Uri "$rootApi/releases/tags/$transition" -Headers $headers -TimeoutSec 25
        $installer=Invoke-RestMethod -Uri "$rootApi/releases/tags/$setup" -Headers $headers -TimeoutSec 25
        if(!$pair.immutable -or $pair.draft -or $pair.tag_name -cne $transition -or
           !$installer.immutable -or $installer.draft -or $installer.tag_name -cne $setup -or
           $installer.assets.Count -ne 8){throw 'Immutable public release set is incomplete.'}
        $seedPin='e43981deae810c6eb9cffed3bcf15e6ed9cc3c0f15385a542a98024d3bea0d63'
        $targetPin='9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5'
        $seedAsset=@($pair.assets|Where-Object {$_.digest -ceq ('sha256:'+$seedPin) -and $_.state -ceq 'uploaded'})
        if($seedAsset.Count -ne 1 -or $seedAsset[0].name -cnotmatch '\A[A-Za-z0-9.-]+\.bat\z' -or
           @($pair.assets|Where-Object {$_.digest -ceq ('sha256:'+$targetPin) -and $_.state -ceq 'uploaded'}).Count -ne 1){
            throw 'Public pair differs from the independent pins.'
        }
        $publicSeed=Join-Path $folder 'public-seed.bat'
        $seedUrl='https://github.com/fabjoncela/Cs-script/releases/download/'+$transition+'/'+$seedAsset[0].name
        & (Join-Path ([Environment]::SystemDirectory) 'curl.exe') --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --max-time 45 --max-filesize 989166 --output $publicSeed $seedUrl
        if($LASTEXITCODE -or (Get-FileHash -LiteralPath $publicSeed).Hash.ToLowerInvariant() -cne $seedPin){
            throw 'Public enrollment seed failed independent verification.'
        }
        'PASS: immutable setup and portable transition tags, exact public seed and approved target.'
        $latest=Invoke-RestMethod -Uri "$rootApi/releases/latest" -Headers $headers -TimeoutSec 25
        Write-Host ('Latest tag: '+$latest.tag_name)
        $homeCount=0
        for($page=1;$page -le 10;$page++){
            $releases=Invoke-RestMethod -Uri "$rootApi/releases?per_page=100&page=$page" -Headers $headers -TimeoutSec 25
            foreach($item in $releases){
                if($item.draft){continue}
                if($item.tag_name -match '^cafe-home-' -or @($item.assets|Where-Object {$_.name -like 'cafe-home-runtime.*'}).Count){
                    $homeCount++
                    Write-Host ('Home candidate tag: '+$item.tag_name)
                }
            }
            if($releases.Count -lt 100){break}
        }
        if($page -le 10){Write-Host ('Published Home candidate count: '+$homeCount)}
    }
}elseif($consent){
    $seedSource=Join-Path $env:GITHUB_WORKSPACE 'seed-source'
    $transitionSource=Join-Path $env:GITHUB_WORKSPACE 'transition-source'
    if((& git -C $seedSource rev-parse HEAD) -cne '7491b441577ac0395b30704578d91131e9194ace' -or $LASTEXITCODE){throw 'Seed source not exact.'}
    if((& git -C $transitionSource rev-parse HEAD) -cne '4bdb5da15201e7e3a27bd43baaa8dbb148b0e2e2' -or $LASTEXITCODE){throw 'Transition generator not exact.'}
    & (Join-Path $PSScriptRoot 'New-CafeHostedTransitionFixture.ps1') -SeedTemplate (Join-Path $seedSource 'cafe.bat') -TargetTemplate (Join-Path $ApprovedSource 'cafe.bat') -TransitionModule (Join-Path $transitionSource 'launcher\managed\CafeManagedTransitionRelease.psm1') -StageRoot $folder
    'Consent fixture: pristine inputs and setup proof verified, disposable fix pins verified.'
}

$names=@('CafeLauncherHomeRemote','CafeLauncherHomeManagedUpdate')
if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $names}).Count){throw 'Preexisting Cafe task on clean hosted VM.'}
$childName='CafeTest'+[Guid]::NewGuid().ToString('N').Substring(0,10)
$secret=ConvertTo-SecureString ('Cfe!'+[Guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force
$child=$null
try{
    $child=New-LocalUser -Name $childName -Password $secret -Description 'Disposable Cafe installer acceptance'
    $sid=$child.SID.Value
    $admins=@(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})
    if($sid -cin $admins){throw 'Fixture account unexpectedly has administrator membership.'}
    $users=@(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})
    if($sid -cnotin $users){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $child}
    # Do not grant the fixture user write access to proof, installer or scripts.
    $acl=Get-Acl -LiteralPath $folder
    $acl.SetAccessRuleProtection($true,$false)
    foreach($who in @('S-1-5-18','S-1-5-32-544')){
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($who),'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    }
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($child.SID,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow'))
    Set-Acl -LiteralPath $folder -AclObject $acl
    if($consent){
        $scriptName=if($public15){'Test-CafePublicLauncher.ps1'}else{'Test-CafeHostedTransitionDialog.ps1'}
        $runner=Join-Path $folder $scriptName
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $scriptName) -Destination $runner
        $portables=if($protected15){Join-Path $folder 'approved-portables15'}else{Join-Path $folder 'fixed-consent-test-only'}
        $seedBat=Join-Path $portables 'seed\cafe.bat'
        if($public15){$seedBat=$publicSeed}
        $targetBat=Join-Path $portables 'target\cafe.bat'
        $argline='-NoLogo -NoProfile -NonInteractive -Sta -File "'+$runner+'" -ExpectedUserSid '+$sid+' -Seed "'+$seedBat+'" -Target "'+$targetBat+'"'
        if($protected15){
            $argline+=' -Protected15 -ApprovedCore "'+(Join-Path $folder 'immutable14-shared\CafeManagedCore.psm1')+'"'
            if($public15){$argline+=' -Public15Network'}
            else{$argline+=' -ApprovedSetup "'+(Join-Path $folder 'approved-setup15')+'"'}
        }
        $expected=@(
           'PASS: exact GUI consent and No leaves portable seed/receipt unchanged.'
           'PASS: exact GUI Yes verified the target, replaced the BAT, recorded one-use consent and requested restart.'
           'PASS: exact startup handoff consumed the receipt and produced managed activation marker and Desktop shortcut.'
           'PASS: repeated startup did not start setup again.'
        )
        if($protected15){$expected+=@('PASS: protected .15 setup installed the independently pinned verified .14 core release and correct per-user shortcut.')}
        if($public15){
            $expected=@('PASS: public .14 seed to .15 via live GitHub, GUI Yes, backup, CMD restart and one verified setup start.',
                        'PASS: protected .15 setup installed the independently pinned verified .14 core release and correct per-user shortcut.')
        }
        $timeout=300000
    }elseif($supervisorCase){
        $runner=Join-Path $folder 'Test-CafeHostedSupervisorFixture.ps1'
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Test-CafeHostedSupervisorFixture.ps1') -Destination $runner
        $template=Join-Path $folder 'approved-template.bat'
        Copy-Item -LiteralPath (Join-Path $ApprovedSource 'cafe.bat') -Destination $template
        $permit=Join-Path $folder 'supervisor-approval.json'
        if($env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z'){throw 'Unexpected hosted run identity.'}
        $approval=@{schema=1;scope='DisposeAfterCafeCmdFixture';workflow=$env:GITHUB_WORKFLOW_REF;run=$env:GITHUB_RUN_ID;sid=$sid}
        [IO.File]::WriteAllText($permit,($approval|ConvertTo-Json -Compress),[Text.UTF8Encoding]::new($false))
        $argline='-NoLogo -NoProfile -NonInteractive -File "'+$runner+'" -ExpectedUserSid '+$sid+' -ApprovedTemplate "'+$template+'" -SupervisorPermit "'+$permit+'"'
        $expected=@('PASS: real CMD supervisor deleted its restart flag, ran the replacement once, and exited; inert receipt was consumed once.')
        $timeout=55000
    }else{
        $runner=Join-Path $folder 'Invoke-CafeHostedInternetInstallerChild.ps1'
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-CafeHostedInternetInstallerChild.ps1') -Destination $runner
        Copy-Item -LiteralPath (Join-Path $ApprovedSource 'home-remote\managed\CafeManagedCore.psm1') -Destination (Join-Path $folder 'CafeManagedCore.psm1')
        $argline='-NoLogo -NoProfile -NonInteractive -File "'+$runner+'" -ExpectedUserSid '+$sid+
                 ' -InstallerSha '+$installerSha+' -PublisherSha '+$publisherSha
        $expected=@('PASS: native .14 installer, independently verified core store and per-user Cafe.lnk.')
        $timeout=145000
    }
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $start=[Diagnostics.ProcessStartInfo]::new($ps,$argline)
    $start.UserName=$childName
    $start.Domain=$env:COMPUTERNAME
    $start.Password=$secret
    $start.LoadUserProfile=$true
    $start.WorkingDirectory=$folder
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    # No inherited GitHub token is necessary within the non-admin child.
    $env:GH_TOKEN=$null
    $env:GITHUB_TOKEN=$null
    $p=[Diagnostics.Process]::new()
    $p.StartInfo=$start
    try{
        if(-not $p.Start()){throw 'Disposable installer worker did not start.'}
        # Own the original process object/handle across the alternate logon.
        $handle=$p.Handle
        if($handle -eq [IntPtr]::Zero){throw 'No reliable worker process handle.'}
        $err=$p.StandardError.ReadToEndAsync()
        $summary=[Collections.Generic.List[string]]::new()
        $elapsed=[Diagnostics.Stopwatch]::StartNew()
        $lineTask=$p.StandardOutput.ReadLineAsync()
        while($elapsed.ElapsedMilliseconds -lt $timeout){
            if(-not $lineTask.Wait(250)){continue}
            $line=$lineTask.Result
            if($null -eq $line){break}
            if($summary.Count -ge 100 -or $line.Length -gt 4096){throw 'Acceptance worker output exceeded the fixture limit.'}
            $summary.Add($line)
            if($consent -and $line -match '^PHASE: [A-Za-z .:0-9-]{1,150}$'){Write-Host $line}
            $lineTask=$p.StandardOutput.ReadLineAsync()
        }
        $remain=[Math]::Max(0,$timeout-[int]$elapsed.ElapsedMilliseconds)
        if(-not $p.WaitForExit($remain) -or -not $err.Wait(5000)){
            throw 'Acceptance worker timed out; disposable VM cleanup only, no retry.'
        }
        $exit=$p.ExitCode
        if($exit -isnot [int] -or $exit -ne 0 -or
           @($expected|Where-Object {$_ -cnotin $summary}).Count){
            $summary|Select-Object -Last 20
            $err.Result -split '\r?\n'|Select-Object -Last 20
            throw ('Acceptance worker did not prove the result; exit '+$exit)
        }
        $expected
    }finally{$p.Dispose()}
    if(@(Get-ScheduledTask|Where-Object {$_.TaskName -cin $names}).Count){throw 'Core-only installer unexpectedly created a Cafe task.'}
    if($public15){
        'PASS: real public launcher Update Yes, native restart, signed .14 runtime, Cafe.lnk and no Home task.'
    }elseif($protected15){
        'PASS: exact .14 to .15 portable consent and setup handoff with staged protected assets, embedded .14 signed core and no Home task.'
    }elseif($consent){
        'PASS: isolated exact portable consent, startup handoff and no Home task. Full launcher supervisor was not exercised.'
    }elseif($supervisorCase){
        'PASS: isolated production CMD control flow with exactly one relaunch, no Home task or full app startup.'
    }else{
        'PASS: exact immutable installer, fresh standard-user core and shortcut, no Home task. GUI Update -> Yes was not exercised.'
    }
}finally{
    if($child){Remove-LocalUser -SID $child.SID}
    if($secret){$secret.Dispose()}
    # Hosted VM is discarded. Do not recursively remove profile files or retry.
}
