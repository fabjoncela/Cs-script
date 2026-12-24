#Requires -Version 5.1
param([Parameter(Mandatory)][string]$CandidateCoordinates,[Parameter(Mandatory)][long]$CandidateRun,
      [Parameter(Mandatory)][long]$CandidateArtifact,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$CandidateArchive)
Set-StrictMode -Version Latest;$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or -not $env:RUNNER_TEMP){throw 'Disposable reviewed GitHub-hosted main workflow only.'}
if(@(Get-ScheduledTask|Where-Object {$_.TaskName -match 'CafeLauncher|CafeHome'}).Count -or (Test-Path -LiteralPath (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'CafeLauncher'))){throw 'Nonempty runner.'}
if(-not ([Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Disposable administrator harness required.'}
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).ProviderPath
$approvalModule=Import-Module (Join-Path $PSScriptRoot 'CafeStarterPromotionApproval.psm1') -PassThru -Force
$gh=(Get-Command gh.exe -CommandType Application).Source
$names=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl')
$limits=@(8192,16MB,4MB)
$baseline=[ordered]@{coordinates='2026.12.23.3|a01fc4b92ea37dda5bf5324fbcc933d8219d64e5|bacec86924eb817aa59fa3a6b73b395c86587c55fc8d70e86928bf6362107e20|f7aaf435c9d9e39900b5da7ada2dbeac5ef038adb646781c9afe1b491ba0612b|0c9f38cb10f9390a211c25b3275116f501063039cf777e3c29e836011ea07d8e'}
$candidate=[ordered]@{coordinates=$CandidateCoordinates;run=$CandidateRun;artifact=$CandidateArtifact;archive=$CandidateArchive}
function Assert([bool]$Ok,[string]$Reason){if(-not $Ok){throw $Reason}}
function Hash([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Read-Api([string]$Endpoint){$j=& $gh api --hostname github.com --method GET ('repos/fabjoncela/Cs-script/'+$Endpoint);if($LASTEXITCODE -ne 0){throw 'Read-only GitHub metadata unavailable.'};$j|ConvertFrom-Json}
function Assert-TagSource($Data){
    $obj=(Read-Api ('git/ref/tags/'+$Data.tag)).object
    if($obj.type -ceq 'tag'){$obj=(Read-Api ('git/tags/'+$obj.sha)).object}
    Assert ($obj.type -ceq 'commit' -and $obj.sha -ceq $Data.source) 'Exact tag source changed.'
}
function Convert-Coordinates([string]$Text){
    Assert ($Text -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\|[a-f0-9]{40}(?:\|[a-f0-9]{64}){3}\z') 'Bad exact coordinates.'
    $b=$Text -split '\|';return @{tag=('cafe-github-starter-v'+$b[0]);source=$b[1];manifestSha256=$b[2];runtimeSha256=$b[3];proofSha256=$b[4]}
}
$old=Convert-Coordinates $baseline.coordinates;$new=Convert-Coordinates $candidate.coordinates
Assert ([version]($CandidateCoordinates -split '\|')[0] -gt [version]'2026.12.23.3' -and $CandidateRun -gt 0 -and $CandidateArtifact -gt 0) 'Not a distinct higher build.'
$new.runId=$CandidateRun;$new.artifactId=$CandidateArtifact;$new.artifactSha256=$CandidateArchive
Assert-TagSource $old;Assert-TagSource $new
$public=Read-Api ('releases/tags/'+$old.tag)
Assert-CafeStarterPromotionAssets $public $old $false $null
$run=Read-Api ('actions/runs/'+$CandidateRun);$artifact=Read-Api ('actions/artifacts/'+$CandidateArtifact);$jobs=@((Read-Api ('actions/runs/'+$CandidateRun+'/jobs')).jobs)
Assert-CafeStarterPromotionRun $new $run $artifact $jobs
$inventory=Read-Api ('actions/runs/'+$CandidateRun+'/artifacts?name=cafe-github-starter-pilot-inputs')
Assert ($inventory.total_count -eq 1 -and @($inventory.artifacts).Count -eq 1 -and $inventory.artifacts[0].id -eq $CandidateArtifact) 'Wrong artifact inventory.'
$root=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) ('CafeStarterExact-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($root)
$baseDir=Join-Path $root 'baseline';$candDir=Join-Path $root 'candidate';$source=Join-Path $root 'source';$control=Join-Path $root 'relay-control';$secretDir=Join-Path $env:RUNNER_TEMP ('CafeStarterTls-'+[guid]::NewGuid().ToString('N'))
foreach($d in @($baseDir,$candDir,$source,$control,$secretDir)){[void][IO.Directory]::CreateDirectory($d)}
$hosts=Join-Path ([Environment]::SystemDirectory) 'drivers\etc\hosts';$hostBytes=[IO.File]::ReadAllBytes($hosts);$hostHash=Hash $hosts;$modified=$null;$relay=$null
function Assert-Files([string]$Dir,$Data){
    $wanted=Get-CafeStarterApprovalFiles $Data
    Assert (@([IO.Directory]::EnumerateFileSystemEntries($Dir)).Count -eq 3) 'Unexpected exact assets.'
    for($i=0;$i -lt $names.Count;$i++){
        $name=$names[$i];$path=Join-Path $Dir $name;$file=Get-Item -LiteralPath $path
        Assert (-not ($file.Attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) -and $file.Length -gt 0 -and $file.Length -le $limits[$i] -and (Hash $path) -ceq $wanted[$name]) 'Exact asset digest mismatch.'
    }
}
try{
    & $gh release download $old.tag --repo fabjoncela/Cs-script --dir $baseDir;Assert ($LASTEXITCODE -eq 0) 'Baseline download failed.';Assert-Files $baseDir $old
    # Download archive by exact retained ID, not mutable artifact name.
    $zip=Join-Path $secretDir 'candidate.zip';$err=Join-Path $secretDir 'download-error.txt'
    $dl=Start-Process -FilePath $gh -ArgumentList @('api','--hostname','github.com','--method','GET',('repos/fabjoncela/Cs-script/actions/artifacts/'+$CandidateArtifact+'/zip')) -WindowStyle Hidden -Wait -PassThru -RedirectStandardOutput $zip -RedirectStandardError $err
    Assert ($dl.ExitCode -eq 0 -and (Hash $zip) -ceq $CandidateArchive) 'Retained archive bytes differ.'
    Add-Type -AssemblyName System.IO.Compression
    $z=[IO.Compression.ZipArchive]::new([IO.File]::OpenRead($zip),[IO.Compression.ZipArchiveMode]::Read,$false)
    try{
        Assert ($z.Entries.Count -eq 3) 'Archive inventory not closed.'
        for($i=0;$i -lt $names.Count;$i++){
            $matches=@($z.Entries|Where-Object {$_.FullName -ceq $names[$i]});Assert ($matches.Count -eq 1 -and $matches[0].Length -gt 0 -and $matches[0].Length -le $limits[$i]) 'Invalid archive member.'
            $from=$matches[0].Open();$to=[IO.FileStream]::new((Join-Path $candDir $names[$i]),'CreateNew','Write','None');try{$from.CopyTo($to)}finally{$to.Dispose();$from.Dispose()}
        }
    }finally{$z.Dispose()}
    Assert-Files $candDir $new
    $meta=[ordered]@{baseline=$baseline;candidate=$candidate;verifier=(Hash $gh);root=''}
    Copy-Item -LiteralPath $gh -Destination (Join-Path $root 'gh.exe')
    $sig=Get-AuthenticodeSignature -LiteralPath (Join-Path $root 'gh.exe');Assert ($sig.Status -ceq 'Valid') 'GitHub CLI signature not verified.'
    $roots=& $gh attestation trusted-root;Assert ($LASTEXITCODE -eq 0 -and $roots) 'Trusted root failed.'
    [IO.File]::WriteAllLines((Join-Path $root 'trusted-root.jsonl'),[string[]]$roots,[Text.UTF8Encoding]::new($false));$meta.root=Hash (Join-Path $root 'trusted-root.jsonl')
    [IO.File]::WriteAllText((Join-Path $root 'inputs.json'),(ConvertTo-Json $meta -Depth 5 -Compress),[Text.UTF8Encoding]::new($false))
    foreach($name in @('home-remote','launcher')){[void][IO.Directory]::CreateDirectory((Join-Path $source $name))}
    foreach($name in @('home-remote/managed','home-remote/start-broker-review','launcher/managed')){Copy-Item -LiteralPath (Join-Path $repo $name) -Destination (Join-Path $source $name) -Recurse}
    $openssl=(Get-Command openssl.exe -CommandType Application -ErrorAction Stop).Source;$py=(Get-Command python.exe -CommandType Application -ErrorAction Stop).Source
    $pem=Join-Path $secretDir 'relay.pem';$key=Join-Path $secretDir 'relay.key';$cer=Join-Path $root 'relay.cer'
    & $openssl req -new -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=starter-fixture.cafe-test.ts.net' -addext 'subjectAltName=DNS:starter-fixture.cafe-test.ts.net' -addext 'basicConstraints=critical,CA:TRUE' -keyout $key -out $pem 2>$null;Assert ($LASTEXITCODE -eq 0) 'Fixture certificate generation failed.'
    & $openssl x509 -in $pem -outform DER -out $cer;Assert ($LASTEXITCODE -eq 0) 'Fixture certificate export failed.'
    Assert ((Hash $hosts) -ceq $hostHash -and [Text.Encoding]::ASCII.GetString($hostBytes) -notmatch 'starter-fixture\.cafe-test\.ts\.net') 'Unexpected host mapping.'
    [IO.File]::AppendAllText($hosts,"`r`n127.0.0.1 starter-fixture.cafe-test.ts.net`r`n",[Text.Encoding]::ASCII);$modified=Hash $hosts
    $relayScript=Join-Path $PSScriptRoot 'cafe_starter_fixture_relay.py'
    $args=('"'+$relayScript+'" "'+$pem+'" "'+$key+'" "'+$control+'"')
    $relay=Start-Process -FilePath $py -ArgumentList $args -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 2;Assert (-not $relay.HasExited) 'Loopback fixture relay unavailable.'
    $rootAcl=Get-Acl -LiteralPath $root;$rootAcl.SetAccessRuleProtection($true,$false)
    foreach($sid in @('S-1-5-18','S-1-5-32-544')){$rootAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($sid),'FullControl','ContainerInherit,ObjectInherit','None','Allow'))}
    Set-Acl -LiteralPath $root -AclObject $rootAcl
    foreach($scenario in @('Success','RejectedTrial')){
        $passwd=ConvertTo-SecureString ('Cfe!'+[guid]::NewGuid().ToString('N')+'6Z') -AsPlainText -Force;$child=$null;$proc=$null
        try{
            $child=New-LocalUser -Name ('CafeStTest'+[guid]::NewGuid().ToString('N').Substring(0,8)) -Password $passwd -Description 'Disposable exact Starter native fixture'
            Assert ($child.SID.Value -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-544'|ForEach-Object {$_.SID.Value})) 'Unexpected fixture administrator.'
            if($child.SID.Value -cnotin @(Get-LocalGroupMember -SID 'S-1-5-32-545'|ForEach-Object {$_.SID.Value})){Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $child}
            $acl=Get-Acl -LiteralPath $root;$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($child.SID,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow'));Set-Acl -LiteralPath $root $acl
            $acl=Get-Acl -LiteralPath $control;$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($child.SID,'Modify','ContainerInherit,ObjectInherit','None','Allow'));Set-Acl -LiteralPath $control $acl
            $script=Join-Path $source 'launcher\managed\Test-CafeHostedStarterExactChild.ps1';$exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
            $info=[Diagnostics.ProcessStartInfo]::new($exe,('-NoLogo -NoProfile -STA -File "'+$script+'" -FixtureRoot "'+$root+'" -OwnerSid '+$child.SID.Value+' -Scenario '+$scenario))
            $info.UserName=$child.Name;$info.Domain=$env:COMPUTERNAME;$info.Password=$passwd;$info.LoadUserProfile=$true;$info.WorkingDirectory=$root;$info.UseShellExecute=$false;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
            $info.EnvironmentVariables.Clear();foreach($keyName in @('SystemRoot','WINDIR','PATH','ComSpec','PATHEXT','ProgramFiles','ProgramFiles(x86)','ProgramData','GITHUB_ACTIONS','RUNNER_ENVIRONMENT','GITHUB_EVENT_NAME','GITHUB_REPOSITORY')){$v=[Environment]::GetEnvironmentVariable($keyName);if($v){$info.EnvironmentVariables[$keyName]=$v}}
            $proc=[Diagnostics.Process]::Start($info);$out=$proc.StandardOutput.ReadToEndAsync();$errors=$proc.StandardError.ReadToEndAsync()
            Assert ($proc.WaitForExit(420000)) 'Disposable native scenario timed out.'
            $lines=$out.Result -split '\r?\n';foreach($line in $lines){if($line -cmatch '^(?:PHASE|PASS|FAIL): [A-Za-z0-9 .:_-]{1,140}$'){Write-Host $line}}
            Assert ($proc.ExitCode -eq 0 -and $lines -ccontains ('PASS: exact native Starter '+$scenario+' fixture.')) ('Disposable native scenario failed: '+$scenario)
        }finally{
            if($proc){if(-not $proc.HasExited){$proc.Kill();$null=$proc.WaitForExit(3000)};$proc.Dispose()}
            if($child){Remove-LocalUser -SID $child.SID};$passwd.Dispose()
            foreach($marker in @('reject','rejected-once')){if(Test-Path -LiteralPath (Join-Path $control $marker)){[IO.File]::Delete((Join-Path $control $marker))}}
        }
    }
    Assert (@(Get-ScheduledTask|Where-Object {$_.TaskName -match 'CafeLauncher|CafeHome'}).Count -eq 0) 'Fixture unexpectedly installed a task.'
    # This report is test evidence only, not an approval or production receipt.
    $report=[ordered]@{kind='DisposableExactNativeStarterAcceptance';baselineTag=$old.tag;baselineReleaseId=$public.id;baseline=$baseline;candidate=$candidate;scenarios=@('Success','RejectedTrial');actualNativeNonce=$true;actualExclusiveReceiver=$true;actualRollback=$true;syntheticEnrollment=$true;loopbackOnlyRelay=$true;productionPairedTrial=$false;productionControllerHandoff=$false;publication=$false}
    [IO.File]::WriteAllText((Join-Path $env:RUNNER_TEMP 'starter-native-acceptance.json'),(ConvertTo-Json $report -Depth 5 -Compress),[Text.UTF8Encoding]::new($false))
}finally{
    if($relay){if(-not $relay.HasExited){$relay.Kill();$null=$relay.WaitForExit(3000)};$relay.Dispose()}
    if($modified -and (Hash $hosts) -ceq $modified){[IO.File]::WriteAllBytes($hosts,$hostBytes)}
}
