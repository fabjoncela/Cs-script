#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'CafeManagedDesktop.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$producer=Join-Path $PSScriptRoot 'Release-Package.ps1'
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeManagedDesktopTest-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
[void][IO.Directory]::CreateDirectory($fixture)
$root=Join-Path $fixture 'Managed'
[void][IO.Directory]::CreateDirectory($root)
$utf8=[Text.UTF8Encoding]::new($false)
$public=Join-Path $root 'publisher-key.xml'
$private=Join-Path $fixture 'temp-fixture-key.xml'
$marker=Join-Path $root 'migration.json'
$bat=Join-Path $repo 'cafe.bat'
$launches=@{Starts=0;Waits=0;Path=$null;Checks=0}
function Assert-True([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function Stage-Fixture([string]$Source,[string]$Name) {
    $out=Join-Path $fixture $Name
    $null=& $producer -SourceDirectory $Source -OutputDirectory $out -SigningKeyPath $private -PublicKeyPath $public
    return (Stage-CafeManagedRelease -Root $root -ManifestPath (Join-Path $out 'cafe-home-runtime.manifest.json') -SignaturePath (Join-Path $out 'cafe-home-runtime.manifest.sig') -PackagePath (Join-Path $out 'cafe-home-runtime.zip'))
}
# These callbacks execute outside this script's command lookup scope when
# a workflow calls the test with &. Capture the commands, not their names.
$enterActivity=Get-Command Enter-CafeManagedActivityFence -CommandType Function -ErrorAction Stop
$testDesktopIdle=Get-Command Test-CafeManagedDesktopSessionIdle -CommandType Function -ErrorAction Stop
$start={
    param($selected)
    $existing=& $enterActivity -Root $root
    if($null -ne $existing){$existing.Dispose();throw 'Desktop must hold activity fence at process handoff.'}
    if(& $testDesktopIdle -Root $root){throw 'Desktop must hold the long-lived session lease.'}
    $launches.Starts++
    $launches.Path=$selected.LauncherPath
    return [IO.MemoryStream]::new()
}.GetNewClosure()
$wait={
    param($fake)
    if($fake -isnot [IO.MemoryStream]){throw 'Only fake processes are allowed.'}
    $existing=& $enterActivity -Root $root
    if($null -eq $existing){throw 'Desktop session must not block ready jobs merely because the window is open.'}
    $existing.Dispose()
    if(& $testDesktopIdle -Root $root){throw 'Supervisor must see the desktop session as busy.'}
    $launches.Waits++
    return $true
}.GetNewClosure()
$invoke=@{Root=$root;IsEligible={$true};StartVerified=$start;WaitForExit=$wait}
try{
    $options=New-Object Security.Cryptography.CspParameters(24)
    $options.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $key=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$options)
    try{
        [IO.File]::WriteAllText($public,$key.ToXmlString($false),$utf8)
        [IO.File]::WriteAllText($private,$key.ToXmlString($true),$utf8)
    }finally{$key.Dispose()}
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'ManagedUnavailable') 'A source or portable BAT does not qualify as a managed installation.'

    # The legacy fixture intentionally omits the opt-in marker, even after the repo BAT gains it.
    $source=Join-Path $fixture 'source'
    [void][IO.Directory]::CreateDirectory((Join-Path $source 'home-remote'))
    [IO.File]::Copy((Join-Path $repo 'home-remote\HomeRemote.ps1'),(Join-Path $source 'home-remote\HomeRemote.ps1'))
    $text=([IO.File]::ReadAllText($bat) -creplace '(?m)^# CAFE_(?:MANAGED_LAUNCH|SHARED_MANAGED)_V1\r?\n','')
    $fixtureBat=Join-Path $source 'cafe.bat'
    [IO.File]::WriteAllText($fixtureBat,$text,$utf8)
    $old=Stage-Fixture $source 'old'
    Assert-True ($old.Status -ceq 'Staged') 'Old signed fixture was staged.'
    Assert-True ((Switch-CafeManagedRelease -Root $root -Version $old.Version -IdleCheck {$true}).Status -ceq 'Activated') 'Test fixture switched.'
    $pin=(Get-FileHash -LiteralPath $public).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText($marker,('{"schema":1,"publisherKeySha256":"'+$pin+'"}'),$utf8)
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'ManagedUnavailable') 'Unconfirmed runtime cannot launch.'
    Assert-True ((Confirm-CafeManagedRelease -Root $root -Version $old.Version).Status -ceq 'Confirmed') 'Test fixture confirmed.'
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'UnsupportedBuild') 'Even an older signed build cannot launch if it lacks the managed contract marker.'
    $next=[version]::Parse($old.Version)
    $version='{0:0000}.{1:00}.{2:00}.{3}' -f $next.Major,$next.Minor,$next.Build,($next.Revision+1)
    $newline=[Environment]::NewLine
    $replacement='# CAFE_RELEASE='+$version+$newline+'# CAFE_MANAGED_LAUNCH_V1'
    [IO.File]::WriteAllText($fixtureBat,$text.Replace(('# CAFE_RELEASE='+$old.Version),$replacement),$utf8)
    $stage=Stage-Fixture $source 'new'
    Assert-True ($stage.Status -ceq 'Staged') 'Compatible signed fixture was staged.'
    Assert-True ((Switch-CafeManagedRelease -Root $root -Version $version -IdleCheck {$true}).Status -ceq 'Activated') 'Compatible signed fixture switched.'
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'ManagedUnavailable') 'Desktop never opens a newly staged but unconfirmed version.'
    Assert-True ((Confirm-CafeManagedRelease -Root $root -Version $version).Status -ceq 'Confirmed') 'Compatible fixture confirmed.'
    $lease=Enter-CafeManagedActivityFence -Root $root
    try{
        Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'Busy') 'Desktop defers to an in-flight paired job.'
        $paired=Get-CafeManagedPairedLauncher -Root $root -ActivityFence $lease
        Assert-True ($paired.Status -ceq 'Ready' -and $paired.LauncherPath -ceq $stage.LauncherPath) 'Paired resolver does not reacquire activity fence.'
    }finally{$lease.Dispose()}
    Assert-True ((Get-CafeManagedPairedLauncher -Root $root -ActivityFence $lease).Status -ceq 'FenceRequired') 'Closed lease cannot authorize paired path lookup.'
    $other=[IO.FileStream]::new((Join-Path $root 'other.lock'),[IO.FileMode]::OpenOrCreate)
    try{Assert-True ((Get-CafeManagedPairedLauncher -Root $root -ActivityFence $other).Status -ceq 'FenceRequired') 'An unrelated handle cannot authorize paired path lookup.'}
    finally{$other.Dispose()}
    $invoke.IsEligible={$launches.Checks++;return ($launches.Checks -eq 1)}.GetNewClosure()
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'NotEligible') 'Eligibility must revalidate inside the fence.'
    $invoke.IsEligible={$true}

    $saved=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'TestMode') 'Test mode never starts the managed BAT.'
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$saved}
    Assert-True ($launches.Starts -eq 0) 'Failure cases do not request a process.'
    $fake=[IO.FileStream]::new((Join-Path $root 'desktop-session.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try{Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'DesktopBusy') 'Duplicate desktops are blocked independently.'}
    finally{$fake.Dispose()}
    $result=Invoke-CafeManagedDesktopLaunch @invoke
    Assert-True ($result.Status -ceq 'Closed') ('Compatible confirmed fixture can hand off the verified path: '+$result.Status)
    Assert-True ($launches.Starts -eq 1 -and $launches.Waits -eq 1 -and $launches.Path -ceq $paired.LauncherPath) 'Desktop and paired worker use the same exact file.'
    Assert-True (Test-CafeManagedDesktopSessionIdle -Root $root) 'Desktop releases session lease after closed process.'
    $saved=$env:CAFE_HOME_PLAY_V2_ACTION
    try{
        $env:CAFE_HOME_PLAY_V2_ACTION='apply-profile'
        $info=New-CafeManagedDesktopProcessInfo -LauncherPath $paired.LauncherPath -LauncherSha256 $paired.LauncherSha256
        Assert-True ($info.EnvironmentVariables['CAFE_MANAGED_LAUNCH'] -ceq '1' -and -not $info.EnvironmentVariables.ContainsKey('CAFE_HOME_PLAY_V2_ACTION')) 'Desktop scrubs action/self-update inputs and sets only managed launch hint.'
        Assert-True ($info.FileName -ceq (Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe') -and $info.CreateNoWindow -and -not $info.UseShellExecute) 'Fixed hidden PowerShell payload runner; no file association.'
    }finally{$env:CAFE_HOME_PLAY_V2_ACTION=$saved}
    $guardPath=Join-Path $root 'desktop-local-in-doubt.lock'
    $invoke.WaitForExit={$false}
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'SessionUnknown') 'Unknown child exit is explicit.'
    Assert-True ([IO.File]::Exists($guardPath)) 'Unknown exit retains a durable guard after releasing leases.'
    Assert-True (-not (Test-CafeManagedDesktopSessionIdle -Root $root)) 'Update idleness fails closed after unknown desktop exit.'
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'DesktopBusy') 'A second Desktop launch does not start after uncertainty.'
    [IO.File]::Delete($guardPath) # Test-only recovery: the child is a disposable memory stream.
    $invoke.StartVerified={throw 'Fixture lost process start acknowledgment'}
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'SessionUnknown') 'Uncertain process creation retains its protection.'
    Assert-True (-not (Test-CafeManagedDesktopSessionIdle -Root $root)) 'An exception during creation cannot make the Desktop look idle.'
    [IO.File]::Delete($guardPath)
    $invoke.StartVerified=$start
    $invoke.WaitForExit=$wait
    [IO.File]::AppendAllText($paired.LauncherPath,'# broken fixture')
    Assert-True ((Invoke-CafeManagedDesktopLaunch @invoke).Status -ceq 'ManagedUnavailable') 'A changed BAT fails closed even with a correct selection marker.'
    Assert-True ($launches.Starts -eq 2) 'A corrupt file was not launched.'
    Write-Output 'Managed Desktop fixture passed; no apps started.'
}finally{
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and $item.Name -ceq $ticket -and $item.Parent.FullName.TrimEnd('\','/') -ieq $temp -and
       ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
