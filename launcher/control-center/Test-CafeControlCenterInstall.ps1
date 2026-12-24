
#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeCenter-InstallerFixture-'+[Guid]::NewGuid().ToString('N')
$root=Join-Path $base $name
$profile=Join-Path $root 'profile'
$programs=Join-Path $root 'Programs'
$mark=Join-Path $root 'opened.txt'
$null=[IO.Directory]::CreateDirectory($profile)
$null=[IO.Directory]::CreateDirectory($programs)
function Check($condition,$message){if(-not $condition){throw $message}}
function Launch-FixtureShortcut([string]$Link){
    $shell=New-Object -ComObject WScript.Shell
    $lnk=$shell.CreateShortcut($Link)
    try{
        $info=[Diagnostics.ProcessStartInfo]::new($lnk.TargetPath,$lnk.Arguments)
        $info.WorkingDirectory=$lnk.WorkingDirectory;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
        $p=[Diagnostics.Process]::Start($info)
        try{if(-not $p.WaitForExit(18000)){throw 'Fixture did not close.'};return $p.ExitCode}
        finally{$p.Dispose()}
    }finally{
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk)
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
}
try{
    $utf=[Text.UTF8Encoding]::new($false)
    [IO.File]::WriteAllText((Join-Path $profile 'DeviceSettings.json'),'{"Environment":"InternetCafe"}',$utf)
    # The real native UI and its normal startup are exercised. Only supply a
    # disposable profile and a Shown-event witness that auto-closes the fixture.
    $source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenter.ps1'))
    $original="    "+'$root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) ''CafeLauncher'''
    Check ($source.Contains($original)) 'Find actual UI startup.'
    $source=$source.Replace($original,('    $root='''+$profile+''''))
    $before='    try{[void]$view.Form.ShowDialog()}finally{$view.Form.Dispose()}'
    Check ($source.Contains($before)) 'Find actual UI modal entry.'
    $shown='    $view.Form.Add_Shown({[IO.File]::WriteAllText('''+$mark+''',($view.Grid.Items.Count.ToString()+''|''+$view.Grid.Items[0].Text));$view.Form.Close()})'
    $source=$source.Replace($before,$shown+[Environment]::NewLine+$before)
    $bytes=$utf.GetBytes($source)
    $pin=& $m {param($b) Get-CenterInstallDigest $b} $bytes
    $target=Join-Path $profile 'ControlCenter\CafeControlCenter.ps1'
    $link=Join-Path $programs 'Cafe Control Center.lnk'
    $bad=& $m {param($r,$p,$b) Install-CenterAt $r $p $b ('0'*64)} $profile $programs $bytes
    Check ($bad -ceq 'CompanionRejected' -and -not [IO.File]::Exists($target)) 'Invalid payload touched profile.'
    [IO.File]::WriteAllText($link,'Unrelated user shortcut')
    $collision=& $m {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $profile $programs $bytes $pin
    Check ($collision -ceq 'ShortcutConflict' -and [IO.File]::ReadAllText($link) -ceq 'Unrelated user shortcut' -and -not [IO.File]::Exists($target)) 'Unrelated Start menu shortcut overwritten.'
    [IO.File]::Delete($link)
    $installed=& $m {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $profile $programs $bytes $pin
    Check ($installed -ceq 'Installed' -and [IO.File]::Exists($link)) ('Native installer did not create shortcut: '+$installed)
    $again=& $m {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $profile $programs $bytes $pin
    Check ($again -ceq 'AlreadyInstalled') 'Retry changed an identical install.'
    [IO.File]::Delete($link)
    $resumed=& $m {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $profile $programs $bytes $pin
    Check ($resumed -ceq 'Installed' -and [IO.File]::Exists($link)) 'Verified first-install recovery did not recreate the absent link.'
    $v2=$utf.GetBytes($source+"# next version")
    $pin2=& $m {param($b) Get-CenterInstallDigest $b} $v2
    $switch=& $m {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $profile $programs $v2 $pin2 $bytes $pin
    Check ($switch -ceq 'Selected') ('Proof-owned version transition failed: '+$switch)
    if([Environment]::UserInteractive -and $env:CAFE_CONTROL_CENTER_HEADLESS_FIXTURE -cne '1' -and [Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0){
        Check ((Launch-FixtureShortcut $link) -eq 0 -and [IO.File]::ReadAllText($mark) -ceq '1|Managed Cafe') 'New version shortcut did not open native offline UI.'
        [IO.File]::Delete($mark)
    }
    $again2=& $m {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $profile $programs $v2 $pin2 $bytes $pin
    Check ($again2 -ceq 'AlreadySelected') 'Repeated verified selection not idempotent.'
    $back=& $m {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $profile $programs $bytes $pin $v2 $pin2
    Check ($back -ceq 'Selected') ('Previous verified version rollback failed: '+$back)
    $target=Join-Path (Join-Path (Join-Path $profile 'ControlCenter\Slots') $pin) 'CafeControlCenter.ps1'
    if([Environment]::UserInteractive -and $env:CAFE_CONTROL_CENTER_HEADLESS_FIXTURE -cne '1' -and [Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0){
        Check ((Launch-FixtureShortcut $link) -eq 0 -and [IO.File]::ReadAllText($mark) -ceq '1|Managed Cafe') 'Actual shortcut did not display the offline regular Cafe UI.'
        [IO.File]::Delete($mark)
        [IO.File]::AppendAllText($target,'# tampered')
        Check ((Launch-FixtureShortcut $link) -eq 3 -and -not [IO.File]::Exists($mark)) 'Shortcut executed a modified installed companion.'
        $repair=& $m {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $profile $programs $bytes $pin
        Check ($repair -ceq 'ShortcutConflict') 'Installer silently replaced modified installed bytes.'
    }
    Check (-not [IO.Directory]::Exists((Join-Path $profile 'HomeRemote')) -and
           -not [IO.Directory]::Exists((Join-Path $profile 'Managed'))) 'Standalone installer wrote a managed or Home component.'
    $sourceSha='a'*40
    $originalPin=& $m {$script:ExpectedCompanion}
    $same=[Text.UTF8Encoding]::new($false).GetBytes(([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenter.ps1'))).Replace(([string][char]13+[char]10),[string][char]10))
    $h=& $m {param($b) Get-CenterInstallDigest $b} $same
    Check ($h -ceq $originalPin) 'Trusted installer pin differs from exact build companion.'
    if([Environment]::UserInteractive -and $env:CAFE_CONTROL_CENTER_HEADLESS_FIXTURE -cne '1' -and [Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0){'PASS: native disposable install, actual offline shortcut and tamper rejection, idempotence, fixed proof pin, no Home components.'}else{'PASS: headless native disposable install, versioned shortcut selection/rollback, idempotence, fixed proof pin, no Home components; actual GUI launch intentionally skipped.'}
}finally{
    $item=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($item -and $item.Name -ceq $name -and $item.Parent.FullName.TrimEnd('\') -ieq $base -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
