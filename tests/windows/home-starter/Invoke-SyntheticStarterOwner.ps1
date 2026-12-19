#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$User,[Parameter(Mandatory)][string]$Sid)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($Root -cnotmatch '\\CafeStarterNativeFixture-[a-f0-9]{32}\z' -or $User -cnotmatch '\ACafeNs[a-f0-9]{12}\z'){throw 'Not a disposable fixture.'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
try{
    if($id.User.Value -cne $Sid -or ($id.Name -split '\\')[-1] -ine $User -or
       ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Not the exact ordinary fixture user.'}
}finally{$id.Dispose()}
$profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
if([IO.Path]::GetFileName($profile) -ine $User -or -not $local.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Not the exact synthetic profile.'}
$env:LOCALAPPDATA=$local
$report=[ordered]@{Stage='Start';NativeFixtureExit=$null;RefusedArgs=$false;InertAgentStarted=$false;TamperBlocked=$false;NoNetworkOrTask=$true}
function Assert([bool]$Okay,[string]$Message){if(-not $Okay){throw $Message}}
function Read-Exit([Diagnostics.ProcessStartInfo]$Info){
    $p=[Diagnostics.Process]::Start($Info)
    if(-not $p){throw 'Could not create disposable nonproduction process.'}
    try{
        Assert ($p.WaitForExit(20000)) 'The inert child did not finish.'
        return $p.ExitCode
    }finally{$p.Dispose()}
}
try{
    $source=Split-Path -Parent $PSCommandPath
    $build=Join-Path $source 'broker\native\Build-CafeHomeStartBroker.ps1'
    $built=& $build -OutputDirectory (Join-Path $local 'CafeStagedNativeFixture') -Fixture
    Assert ($built.Status -ceq 'InertFixture') 'Expected an inert executable only.'
    $pi=[Diagnostics.ProcessStartInfo]::new($built.Executable)
    $pi.UseShellExecute=$false;$pi.CreateNoWindow=$true
    $report.NativeFixtureExit=Read-Exit $pi
    Assert ($report.NativeFixtureExit -eq 23) 'Pinned native launcher did not run the inert entry.'
    $pi.Arguments='--arbitrary'
    $report.RefusedArgs=(Read-Exit $pi) -eq 64
    Assert $report.RefusedArgs 'Native launcher accepted a caller-supplied argument.'

    $report.Stage='FixedVerifiedAgent'
    Import-Module (Join-Path $source 'broker\CafeHomeStarterNative.psm1') -DisableNameChecking
    $homeRoot=Join-Path $local 'CafeLauncher\HomeRemote'
    Assert (-not (Test-Path -LiteralPath $homeRoot)) 'Disposable fixture profile already had Home Remote files.'
    $null=New-Item -ItemType Directory -Path $homeRoot
    $marker=Join-Path $homeRoot 'fixture-agent-ran.txt'
    $utf8=[Text.UTF8Encoding]::new($false)
    $seed=Join-Path $homeRoot 'inert-source.ps1'
    $text='param([string]$Mode,[string]$PackageHash)
if($Mode -cne "Agent" -or $PackageHash -cnotmatch "\A[a-f0-9]{64}\z"){exit 88}
$local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
[IO.File]::WriteAllText((Join-Path $local "CafeLauncher\HomeRemote\fixture-agent-ran.txt"),$PackageHash)
exit 0'
    [IO.File]::WriteAllText($seed,$text,$utf8)
    $pin=(Get-FileHash -LiteralPath $seed).Hash.ToLowerInvariant()
    $stage=Join-Path $homeRoot ('HomeRemote-'+$pin+'.ps1')
    [IO.File]::Move($seed,$stage)
    $fixed=New-CafeStarterFixedLaunchInfo $pin
    $report.InertAgentStarted=(Read-Exit $fixed) -eq 0 -and (Test-Path -LiteralPath $marker -PathType Leaf) -and
        [IO.File]::ReadAllText($marker) -ceq $pin
    Assert $report.InertAgentStarted 'Verified synthetic Home agent did not run through the fixed bootstrap.'
    [IO.File]::Delete($marker)
    [IO.File]::AppendAllText($stage,[Environment]::NewLine+'# tamper',$utf8)
    $report.TamperBlocked=(Read-Exit $fixed) -eq 65 -and -not (Test-Path -LiteralPath $marker)
    Assert $report.TamperBlocked 'Tampered synthetic Home agent was not refused.'
    $report.Stage='Complete'
    exit 0
}catch{
    $report.ErrorType=$_.Exception.GetType().Name
    exit 1
}finally{
    $report|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $Root 'output\result.json') -Encoding UTF8
}
