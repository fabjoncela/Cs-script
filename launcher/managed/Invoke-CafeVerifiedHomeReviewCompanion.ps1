#Requires -Version 5.1
# Independently authenticated outer reviewer. This must NOT be obtained from
# or authenticated by the companion it verifies.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CompanionPath,
      [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentCompanionSha256)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$attestation=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$handles=[Collections.Generic.List[IO.FileStream]]::new()
$work=$null;$target=$null;$expectedPayload=$null;$worker=$null;$workOwned=$false;$targetOwned=$false;$stage='CompanionProof'
try{
    $held=& $attestation {param($p,$sha,$h) Hold-CafeAttestedInput $p 'Review-Managed-Home.cmd' 8MB $sha $h} $CompanionPath $IndependentCompanionSha256 $handles
    $bytes=& $core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $held
    $text=[Text.Encoding]::GetEncoding('us-ascii',[Text.EncoderFallback]::ExceptionFallback,[Text.DecoderFallback]::ExceptionFallback).GetString($bytes)
    $marker=[Environment]::NewLine+'# CAFE_HOME_REVIEW_PAYLOAD'+[Environment]::NewLine
    $offset=$text.IndexOf($marker,[StringComparison]::Ordinal)
    if($offset -lt 1 -or $offset -ne $text.LastIndexOf($marker,[StringComparison]::Ordinal)){throw 'Closed Home review payload marker missing.'}
    # Direct CMD execution is deliberately inert; only this independently
    # authenticated outer reviewer can invoke the held companion payload.
    $header=$text.Substring(0,$offset)
    if($header -notmatch '(?m)^exit /b 1\r?$' -or $header -match '(?i)powershell(?:\.exe)?\s+-'){throw 'Unexpected executable companion header.'}
    $payload=$text.Substring($offset+$marker.Length)
    $tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Invalid authenticated review payload.'}
    $stage='Materialize'
    $base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    & $core {param($p) $null=Get-CafeManagedRoot $p} $base
    $work=Join-Path $base ('CafeHomeReviewOuter-'+[Guid]::NewGuid().ToString('N'))
    if([IO.Directory]::Exists($work)){throw 'Unexpected review scratch collision.'}
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl=[Security.AccessControl.DirectorySecurity]::new();$acl.SetOwner($sid);$acl.SetAccessRuleProtection($true,$false)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    # Reserve by create-only operation before assigning ownership. It
    # contains no files until the private owner ACL is installed.
    $null=New-Item -ItemType Directory -Path $work -ErrorAction Stop
    $workOwned=$true
    Set-Acl -LiteralPath $work -AclObject $acl -ErrorAction Stop
    & $core {param($p) Assert-CafeManagedPath $p -Directory} $work
    $target=Join-Path $work 'Review-Exact.ps1'
    $payloadBytes=[Text.Encoding]::ASCII.GetBytes($payload)
    $expectedPayload=& $core {param($b) Get-CafeManagedSHA $b} $payloadBytes
    $f=[IO.FileStream]::new($target,'CreateNew','Write','None')
    $targetOwned=$true
    try{$f.Write($payloadBytes,0,$payloadBytes.Length);$f.Flush($true)}finally{$f.Dispose()}
    $copy=[IO.FileStream]::new($target,'Open','Read','Read');$handles.Add($copy)
    $actual=& $core {param($h) Get-CafeManagedSHA (Read-CafeManagedExactStream $h ([int]$h.Length))} $copy
    if($actual -cne $expectedPayload){throw 'Held review payload differs.'}
    $copy.Position=0
    $system=[Environment]::SystemDirectory
    $windows=[IO.Path]::GetDirectoryName($system)
    $native=Join-Path $system 'WindowsPowerShell\v1.0\powershell.exe'
    & $core {param($p) Assert-CafeManagedPath $p} $native
    $info=[Diagnostics.ProcessStartInfo]::new($native,('-NoLogo -NoProfile -NonInteractive -STA -File "'+$target+'"'))
    $info.WorkingDirectory=$work;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardInput=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $envs=$info.EnvironmentVariables;$envs.Clear()
    $envs['SystemRoot']=$windows;$envs['WINDIR']=$windows
    $envs['PATH']=$system+';'+[IO.Path]::GetDirectoryName($native)
    $envs['PSModulePath']=(Join-Path ([IO.Path]::GetDirectoryName($native)) 'Modules')
    $envs['USERPROFILE']=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    $envs['LOCALAPPDATA']=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $envs['TEMP']=$work;$envs['TMP']=$work;$envs['CAFE_HOME_ENROLLMENT_REVIEW']=$held.Name
    $stage='NativeReview'
    $worker=[Diagnostics.Process]::Start($info)
    if(-not $worker){throw 'Native review process unavailable.'}
    $worker.StandardInput.Close()
    $out=$worker.StandardOutput.ReadToEndAsync();$err=$worker.StandardError.ReadToEndAsync()
    if(-not $worker.WaitForExit(240000) -or -not $out.Wait(1000) -or -not $err.Wait(1000)){throw 'Native review timed out.'}
    if($worker.ExitCode -ne 0 -or $out.Result -notmatch 'Home delivery proof verified\. This is a review copy only; nothing was installed or changed\.'){throw 'Exact Home delivery could not be verified.'}
    [pscustomobject]@{Status='HomeIndependentDeliveryReviewVerifiedNotAuthorized';ActivationAuthorized=$false}
}catch{
    [pscustomobject]@{Status='HomeIndependentDeliveryReviewFailed';ActivationAuthorized=$false;Reason=$stage}
}finally{
    if($worker){if(-not $worker.HasExited){$worker.Kill();$null=$worker.WaitForExit(3000)};$worker.Dispose()}
    foreach($h in $handles){$h.Dispose()}
    if($targetOwned -and $target -and $expectedPayload){
        try{
            & $core {param($p,$hash) Assert-CafeManagedPath $p;if((Get-CafeManagedSHA (Read-CafeManagedBytes $p 8MB)) -ceq $hash){[IO.File]::Delete($p)}} $target $expectedPayload
        }catch{}
    }
    if($workOwned -and $work){try{& $core {param($p) Assert-CafeManagedPath $p -Directory;[IO.Directory]::Delete($p,$false)} $work}catch{}}
}
