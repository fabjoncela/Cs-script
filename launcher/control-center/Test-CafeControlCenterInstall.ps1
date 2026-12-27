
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
function Check-BindingSelection([string]$Expected,[string]$Target,[bool]$Allowed){
    $result=& $m {
        param($r,$p,$h,$wanted,$allowed)
        $previous=$script:ExpectedCompanion;$selection=$null
        try{
            $script:ExpectedCompanion=$h
            try{$selection=Open-CenterBindingSelection $r $p}catch{if(-not $allowed){return $true};throw}
            if(-not $allowed){return $false}
            return ($selection.Path -ieq $wanted -and $selection.Held.CanRead -and -not $selection.Held.CanWrite -and
                $selection.LinkHeld.CanRead -and -not $selection.LinkHeld.CanWrite -and
                (Get-CenterInstallDigest $selection.Bytes) -ceq $h)
        }finally{
            if($selection){$selection.Held.Dispose();$selection.LinkHeld.Dispose()}
            $script:ExpectedCompanion=$previous
        }
    } $profile $programs $Expected $Target $Allowed
    Check ($result -is [bool] -and $result) 'Binding selection did not enforce exact pinned slot/selected shortcut.'
}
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
    $shown='    $view.Form.Add_Shown({[IO.File]::WriteAllText('''+$mark+''',($view.Cards.Count.ToString()+''|''+$view.Cards.cafe.Title.Text));$view.Form.Close()})'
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
    Check-BindingSelection $pin $target $true
    $v2=$utf.GetBytes($source+"# next version")
    $pin2=& $m {param($b) Get-CenterInstallDigest $b} $v2
    $switch=& $m {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $profile $programs $v2 $pin2 $bytes $pin
    Check ($switch -ceq 'Selected') ('Proof-owned version transition failed: '+$switch)
    $slot2=Join-Path (Join-Path (Join-Path $profile 'ControlCenter\Slots') $pin2) 'CafeControlCenter.ps1'
    Check-BindingSelection $pin2 $slot2 $true
    Check-BindingSelection $pin $target $false
    $goodLink=[IO.File]::ReadAllBytes($link)
    [IO.File]::WriteAllText($link,'Foreign binding link')
    Check-BindingSelection $pin2 $slot2 $false
    Check ([IO.File]::ReadAllText($link) -ceq 'Foreign binding link') 'Binding resolver altered a foreign shortcut.'
    [IO.File]::WriteAllBytes($link,$goodLink)
    [IO.File]::AppendAllText($slot2,'# tamper slot')
    Check-BindingSelection $pin2 $slot2 $false
    [IO.File]::WriteAllBytes($slot2,$v2)
    Check-BindingSelection $pin2 $slot2 $true
    if([Environment]::UserInteractive -and $env:CAFE_CONTROL_CENTER_HEADLESS_FIXTURE -cne '1' -and [Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0){
        Check ((Launch-FixtureShortcut $link) -eq 0 -and [IO.File]::ReadAllText($mark) -ceq '1|Managed Cafe') 'New version shortcut did not open native offline UI.'
        [IO.File]::Delete($mark)
    }
    $again2=& $m {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $profile $programs $v2 $pin2 $bytes $pin
    Check ($again2 -ceq 'AlreadySelected') 'Repeated verified selection not idempotent.'
    $back=& $m {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $profile $programs $bytes $pin $v2 $pin2
    Check ($back -ceq 'Selected') ('Previous verified version rollback failed: '+$back)
    $target=Join-Path (Join-Path (Join-Path $profile 'ControlCenter\Slots') $pin) 'CafeControlCenter.ps1'
    Check-BindingSelection $pin $target $true
    Check-BindingSelection $pin2 $slot2 $false
    $canonical=Join-Path $profile 'ControlCenter\CafeControlCenter.ps1'
    Check ((Get-FileHash -LiteralPath $canonical).Hash.ToLowerInvariant() -ceq $pin) 'Rollback altered original base.'
    [IO.File]::AppendAllText($target,'# corrupt slot with valid base')
    Check-BindingSelection $pin $target $false
    [IO.File]::WriteAllBytes($target,$bytes)
    Check-BindingSelection $pin $target $true
    # Reparse parent must be denied, including when the leaf is missing.
    $slotParent=[IO.Path]::GetDirectoryName($target)
    $inert=Join-Path $root 'EmptyBindingSlot'
    $null=[IO.Directory]::CreateDirectory($inert)
    [IO.File]::Delete($target);[IO.Directory]::Delete($slotParent,$false)
    $junction=$null
    try{
        $junction=New-Item -ItemType Junction -Path $slotParent -Target $inert -ErrorAction Stop
        Check-BindingSelection $pin $target $false
    }finally{
        if($junction){[IO.Directory]::Delete($slotParent,$false)}
        $null=[IO.Directory]::CreateDirectory($slotParent)
        [IO.File]::WriteAllBytes($target,$bytes)
    }
    Check-BindingSelection $pin $target $true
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
    # Real file leases plus a synthetic route string (no scheduled-task
    # registration). Capture owner/pair/entry/receipts/binding before Inspect,
    # then check the exact state under canonical Home-before-Center ordering.
    $bindingRoot=Join-Path $root 'binding-snapshot'
    foreach($d in @('Managed\entry','HomeRemote','ControlCenter')){$null=[IO.Directory]::CreateDirectory((Join-Path $bindingRoot $d))}
    $fixed=@('DeviceSettings.json','HomeRemote\Device.json','Managed\entry\CafeManagedUpdateHost.exe',
        'Managed\github-home-active.v1','Managed\github-home-signin-recovery.v1','Managed\github-home-handoff.lock','ControlCenter\install.lock')
    foreach($leaf in $fixed){[IO.File]::WriteAllText((Join-Path $bindingRoot $leaf),'fixture-only')}
    & $m {
        param($r)
        $route=@{Value='synthetic XML and SDDL'}
        $read={$route.Value}.GetNewClosure()
        $baseline=Get-CafeCenterBindingCommitSnapshot $r $read
        if(-not $baseline){throw 'Synthetic binding commit snapshot missing.'}
        $homeHandoff=Open-CafeCenterBindingCommitHandoff $r
        $center=$null
        try{
            $contended=$false
            try{$second=Open-CafeCenterBindingCommitHandoff $r;$second.Dispose()}catch{$contended=$true}
            if(-not $contended){throw 'Home handoff lock did not fail closed.'}
            $center=[IO.FileStream]::new((Join-Path $r 'ControlCenter\install.lock'),'Open','ReadWrite','None')
            if((Get-CafeCenterBindingCommitSnapshot $r $read) -cne $baseline){throw 'Unchanged protected snapshot mismatched.'}
            foreach($leaf in @('DeviceSettings.json','HomeRemote\Device.json','Managed\entry\CafeManagedUpdateHost.exe','Managed\github-home-active.v1','Managed\github-home-signin-recovery.v1')){
                $p=Join-Path $r $leaf;[IO.File]::WriteAllText($p,'changed')
                if((Get-CafeCenterBindingCommitSnapshot $r $read) -ceq $baseline){throw 'Changed protected state accepted.'}
                [IO.File]::WriteAllText($p,'fixture-only')
            }
            $route.Value='changed synthetic SDDL or XML'
            if((Get-CafeCenterBindingCommitSnapshot $r $read) -ceq $baseline){throw 'Changed native route accepted.'}
            $route.Value='synthetic XML and SDDL'
            foreach($leaf in @('Managed\github-home-update-state.v1','ControlCenter\home-control.v1')){
                $p=Join-Path $r $leaf;[IO.File]::WriteAllText($p,'new protected receipt')
                if((Get-CafeCenterBindingCommitSnapshot $r $read) -ceq $baseline){throw 'Changed optional receipt accepted.'}
                [IO.File]::Delete($p)
            }
            foreach($leaf in @('Managed\github-home-handoff.pending','Managed\github-home-controller-rebind.v2','Managed\github-home-controller-rebind.v3','Managed\github-home-controller-rebind.v4','Managed\github-home-controller-intent.v1','Managed\github-home-controller-claim.v1','Managed\github-home-controller-helper-migration.v1','Managed\desktop-handoff-in-doubt.json','Managed\desktop-local-in-doubt.lock','HomeRemote\UnpairPending')){
                $p=Join-Path $r $leaf;[IO.File]::WriteAllText($p,'pending')
                if(Get-CafeCenterBindingCommitSnapshot $r $read){throw 'Pending Home recovery accepted.'}
                [IO.File]::Delete($p)
            }
            if((Get-CafeCenterBindingCommitSnapshot $r $read) -cne $baseline){throw 'Restored protected snapshot mismatched.'}
        }finally{if($center){$center.Dispose()};$homeHandoff.Dispose()}
    } $bindingRoot
    $bindingSource=(Get-Command -Name Set-CafeVerifiedControlCenterHomeBinding -Module CafeControlCenterInstall).Definition
    $inspectAt=$bindingSource.IndexOf('Invoke-CafeCenterControllerModules ')
    $handoffAt=$bindingSource.IndexOf('Open-CafeCenterBindingCommitHandoff ')
    $centerAt=$bindingSource.IndexOf('$lock=[IO.FileStream]::new')
    $recheckAt=$bindingSource.LastIndexOf('Get-CafeCenterBindingCommitSnapshot ')
    $selectionAt=$bindingSource.LastIndexOf('Open-CenterBindingSelection ')
    $writeAt=$bindingSource.IndexOf('[IO.File]::Replace')
    Check ($inspectAt -ge 0 -and $inspectAt -lt $handoffAt -and $handoffAt -lt $centerAt -and $centerAt -lt $recheckAt -and
        $recheckAt -lt $selectionAt -and $selectionAt -lt $writeAt -and $bindingSource -notmatch 'AllowExactAutomaticRebind') 'Binding commit lock order or capability boundary changed.'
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
