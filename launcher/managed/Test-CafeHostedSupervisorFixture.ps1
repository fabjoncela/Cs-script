#Requires -Version 5.1
# Exercise the real CMD supervisor control flow only. The sole PowerShell
# child invocation is replaced with inert test code and no policy override.
param(
    [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedUserSid,
    [string]$ApprovedTemplate,
    [string]$SupervisorPermit,
    [switch]$Worker
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$self=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not [Environment]::UserInteractive -or $self.SessionId -eq 0 -or $identity.IsSystem -or
       $identity.User.Value -cne $ExpectedUserSid -or $identity.Name -cnotmatch '\\CafeTest[a-f0-9]{10}\z' -or
       ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        throw 'This supervisor fixture may run only in the approved disposable standard-user CI profile.'
    }
}finally{$self.Dispose();$identity.Dispose()}
$profile=[Environment]::GetFolderPath('UserProfile')
$local=[Environment]::GetFolderPath('LocalApplicationData')
if(-not $profile -or -not $local -or $env:LOCALAPPDATA -ine $local -or
   -not $local.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase) -or
   (Test-Path -LiteralPath (Join-Path $local 'CafeLauncher'))){
    throw 'Supervisor fixture requires a fresh Windows profile and never writes Cafe state.'
}
$codec=[Text.UTF8Encoding]::new($false,$true)
if($Worker){$SupervisorPermit=$env:CAFE_SUPERVISOR_FIXTURE_PERMIT}
if(-not $SupervisorPermit -or [IO.Path]::GetFileName($SupervisorPermit) -cne 'supervisor-approval.json'){
    throw 'Missing disposable hosted supervisor approval.'
}
$stage=[IO.Path]::GetDirectoryName($SupervisorPermit)
if($stage -ine [IO.Path]::GetFullPath($PSScriptRoot) -or
   [IO.Path]::GetDirectoryName($stage) -ine [Environment]::GetFolderPath('CommonDocuments') -or
   [IO.Path]::GetFileName($stage) -cnotmatch '\ACafeInstallerAcceptance-[a-f0-9]{32}\z'){
    throw 'Unexpected disposable hosted supervisor approval path.'
}
for($parent=$SupervisorPermit;$parent;$parent=[IO.Path]::GetDirectoryName($parent)){
    if([IO.File]::GetAttributes($parent) -band [IO.FileAttributes]::ReparsePoint){
        throw 'Redirected disposable hosted supervisor approval path.'
    }
}
$stageAcl=Get-Acl -LiteralPath $stage
if(-not $stageAcl.AreAccessRulesProtected){throw 'Expected independently protected fixture staging ACL.'}
$allowed=@('S-1-5-18','S-1-5-32-544',$ExpectedUserSid)
$write=[Security.AccessControl.FileSystemRights]'Write, Delete, DeleteSubdirectoriesAndFiles, ChangePermissions, TakeOwnership'
foreach($entry in $stageAcl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
    if($entry.IdentityReference.Value -cnotin $allowed -or
        ($entry.IdentityReference.Value -ceq $ExpectedUserSid -and
         $entry.AccessControlType -eq [Security.AccessControl.AccessControlType]::Allow -and
         ($entry.FileSystemRights -band $write))){
        throw 'Disposable standard user must not be able to change staging approval.'
    }
}
$fi=[IO.FileInfo]::new($SupervisorPermit)
if($fi.Length -lt 1 -or $fi.Length -gt 4096){throw 'Disposable supervisor approval length is invalid.'}
$approval=[IO.File]::ReadAllText($SupervisorPermit,$codec)|ConvertFrom-Json
if($approval.schema -ne 1 -or $approval.scope -cne 'DisposeAfterCafeCmdFixture' -or $approval.sid -cne $ExpectedUserSid -or
   $approval.run -cnotmatch '\A[1-9][0-9]*\z' -or
   $approval.workflow -cnotmatch '\Afabjoncela/Cs-script/\.github/workflows/cafe-managed-setup-acceptance\.yml@refs/pull/[1-9][0-9]*/merge\z'){
    throw 'Disposable hosted supervisor approval does not match expected scope and identity.'
}
function Get-BytesDigest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Assert-FixturePath([string]$Root){
    if(-not $Root -or [IO.Path]::GetDirectoryName($Root) -ine $local -or
       [IO.Path]::GetFileName($Root) -cnotmatch '\ACafeSupervisorFixture-[a-f0-9]{32}\z'){
        throw 'Unexpected supervisor fixture path.'
    }
    for($parent=$Root;$parent;$parent=[IO.Path]::GetDirectoryName($parent)){
        if([IO.File]::GetAttributes($parent) -band [IO.FileAttributes]::ReparsePoint){
            throw 'Redirected supervisor fixture path.'
        }
    }
}
if($Worker){
    $dir=$env:CAFE_SUPERVISOR_FIXTURE_ROOT
    Assert-FixturePath $dir
    $current=Join-Path $dir 'cafe-supervisor.bat'
    $flag=$env:CAFE_RESTART_SIGNAL
    $receipt=Join-Path $dir 'inert-receipt'
    $ledger=Join-Path $dir 'ledger.txt'
    $used=Join-Path $dir 'inert-setup-used'
    if($env:CAFE_SCRIPT -ine $current -or $env:TEMP -ine $dir -or
       [IO.Path]::GetDirectoryName($flag) -ine $dir -or
       [IO.Path]::GetFileName($flag) -cnotmatch '\ACafeLauncher-restart-[0-9]{1,5}-[0-9]{1,5}\.flag\z'){
        throw 'Inherited supervisor restart path does not match this inert fixture.'
    }
    $currentText=[IO.File]::ReadAllText($current,$codec)
    if($currentText.EndsWith("REM CAFE_SUPERVISOR_FIXTURE_SEED"+[Environment]::NewLine,[StringComparison]::Ordinal)){
        if((Test-Path -LiteralPath $ledger) -or (Test-Path -LiteralPath $flag) -or (Test-Path -LiteralPath $receipt)){
            throw 'First pass did not start clean or tried to run twice.'
        }
        [IO.File]::WriteAllLines($ledger,([string[]]@('seed entered','seed saw no flag')),$codec)
        [IO.File]::WriteAllText($receipt,'inert consent marker',$codec)
        [IO.File]::Move((Join-Path $dir 'candidate.bat'),(Join-Path $dir 'replacement.ready'))
        [IO.File]::Replace((Join-Path $dir 'replacement.ready'),$current,(Join-Path $dir 'seed-before-switch.bat'))
        [IO.File]::WriteAllText($flag,'restart',[Text.Encoding]::ASCII)
        [IO.File]::AppendAllLines($ledger,([string[]]@('seed replaced BAT and signaled restart')),$codec)
        return
    }
    if(-not $currentText.EndsWith("REM CAFE_SUPERVISOR_FIXTURE_TARGET"+[Environment]::NewLine,[StringComparison]::Ordinal)){
        throw 'Unexpected test BAT content.'
    }
    [IO.File]::AppendAllLines($ledger,([string[]]@('target entered')),$codec)
    if((Test-Path -LiteralPath $flag) -or -not (Test-Path -LiteralPath $receipt -PathType Leaf) -or (Test-Path -LiteralPath $used)){
        throw 'Target started before flag deletion or inert setup repeated.'
    }
    [IO.File]::AppendAllLines($ledger,([string[]]@('target saw deleted flag')),$codec)
    [IO.File]::Move($receipt,$used)
    [IO.File]::AppendAllLines($ledger,([string[]]@('target consumed inert receipt once')),$codec)
    return
}
if(-not $ApprovedTemplate){throw 'Required exact production supervisor input missing.'}
$templateBytes=[IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $ApprovedTemplate).Path)
if((Get-BytesDigest $templateBytes) -cne '931a994b0c49f8405cdb9c7e988664ae59581cc482457ec41d02257a6edfd720'){
    throw 'Production template does not match the independently reviewed .14 digest.'
}
$template=$codec.GetString($templateBytes)
$marker='# POWERSHELL_GUI'+[Environment]::NewLine
$index=$template.IndexOf($marker,[StringComparison]::Ordinal)
if($index -lt 1){throw 'Exact CMD boundary not found.'}
$prefix=$template.Substring(0,$index+$marker.Length)
if((Get-BytesDigest $codec.GetBytes($prefix)) -cne '9862152f098868c52bdc2454a4f92da6bc2e91e2e756bcffdc626378f8d8781d'){
    throw 'Whole CMD supervisor prefix does not match reviewed bytes.'
}
$lines=$prefix.Split(@([Environment]::NewLine),[StringSplitOptions]::None)
if($lines.Count -ne 14 -or $lines[4] -cnotmatch '^"%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\powershell\.exe" '){
    throw 'Exact one child line was not identified.'
}
$productionLaunch=$lines[4]
$lines[4]='"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -File "%CAFE_SUPERVISOR_FIXTURE_WORKER%" -ExpectedUserSid "%CAFE_SUPERVISOR_FIXTURE_SID%" -Worker'
$inertPrefix=$lines -join [Environment]::NewLine
$lines[4]=$productionLaunch
if(($lines -join [Environment]::NewLine) -cne $prefix -or $inertPrefix.Contains('-ExecutionPolicy')){
    throw 'Fixture touched production CMD lines or tried a policy override.'
}
$dir=Join-Path $local ('CafeSupervisorFixture-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
Assert-FixturePath $dir
$seed=$inertPrefix+'REM CAFE_SUPERVISOR_FIXTURE_SEED'+[Environment]::NewLine
$target=$inertPrefix+'REM CAFE_SUPERVISOR_FIXTURE_TARGET'+[Environment]::NewLine
$bat=Join-Path $dir 'cafe-supervisor.bat'
[IO.File]::WriteAllText($bat,$seed,$codec)
[IO.File]::WriteAllText((Join-Path $dir 'candidate.bat'),$target,$codec)
$start=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'cmd.exe'),('/d /q /c ""'+$bat+'""'))
$start.WorkingDirectory=$dir
$start.UseShellExecute=$false
$start.CreateNoWindow=$true
$start.RedirectStandardOutput=$true
$start.RedirectStandardError=$true
$start.EnvironmentVariables['TEMP']=$dir
$start.EnvironmentVariables['TMP']=$dir
$start.EnvironmentVariables['CAFE_SUPERVISOR_FIXTURE_ROOT']=$dir
$start.EnvironmentVariables['CAFE_SUPERVISOR_FIXTURE_WORKER']=$PSCommandPath
$start.EnvironmentVariables['CAFE_SUPERVISOR_FIXTURE_SID']=$ExpectedUserSid
$start.EnvironmentVariables['CAFE_SUPERVISOR_FIXTURE_PERMIT']=$SupervisorPermit
$cmd=[Diagnostics.Process]::new()
$cmd.StartInfo=$start
try{
    if(-not $cmd.Start()){throw 'Native CMD fixture did not start.'}
    $handle=$cmd.Handle
    if($handle -eq [IntPtr]::Zero){throw 'No reliable child handle.'}
    $stdout=$cmd.StandardOutput.ReadToEndAsync()
    $stderr=$cmd.StandardError.ReadToEndAsync()
    if(-not $cmd.WaitForExit(25000) -or -not $stdout.Wait(5000) -or -not $stderr.Wait(5000)){
        throw 'Bounded real CMD supervisor did not stop.'
    }
    if($cmd.ExitCode -isnot [int] -or $cmd.ExitCode -ne 0 -or $stderr.Result){
        $stderr.Result -split '\r?\n'|Select-Object -Last 12
        throw 'Native CMD supervisor or inert worker failed.'
    }
}finally{$cmd.Dispose()}
$expected=@('seed entered','seed saw no flag','seed replaced BAT and signaled restart',
            'target entered','target saw deleted flag','target consumed inert receipt once')
$ledger=[IO.File]::ReadAllLines((Join-Path $dir 'ledger.txt'),$codec)
if(($ledger -join '|') -cne ($expected -join '|') -or
   [IO.File]::ReadAllText($bat,$codec) -cne $target -or
   [IO.File]::ReadAllText((Join-Path $dir 'seed-before-switch.bat'),$codec) -cne $seed -or
   @(Get-ChildItem -LiteralPath $dir -Filter '*.flag' -File -Force).Count -or
   (Test-Path -LiteralPath (Join-Path $dir 'inert-receipt')) -or
   -not (Test-Path -LiteralPath (Join-Path $dir 'inert-setup-used') -PathType Leaf) -or
   (Test-Path -LiteralPath (Join-Path $local 'CafeLauncher'))){
    throw 'Native CMD did not demonstrate one bounded restart, flag deletion and one inert consumption.'
}
'PASS: real CMD supervisor deleted its restart flag, ran the replacement once, and exited; inert receipt was consumed once.'
