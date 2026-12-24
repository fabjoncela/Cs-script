#Requires -Version 5.1
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CafeControlCenter.ps1') -NoShow
function Confirm-Case($condition,$text){if(-not $condition){throw $text}}
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeCenterFixture-'+[guid]::NewGuid().ToString('N')
$root=Join-Path $temp $name
$homePath=Join-Path $root 'HomeRemote'
$managed=Join-Path $root 'Managed'
$null=[IO.Directory]::CreateDirectory($homePath)
$null=[IO.Directory]::CreateDirectory($managed)
try{
    $repo=Join-Path $PSScriptRoot '../..'
    $pattern='(?ms)^# BEGIN SHARED CONTROL CENTER HOST.*?^# END SHARED CONTROL CENTER HOST'
    $batBlock=[regex]::Match([IO.File]::ReadAllText((Join-Path $repo 'cafe.bat')),$pattern).Value
    $agentBlock=[regex]::Match([IO.File]::ReadAllText((Join-Path $repo 'home-remote/HomeRemote.ps1')),$pattern).Value
    $batBlock=$batBlock.Replace(([string][char]13+[char]10),[string][char]10)
    $controlBytes=[Text.Encoding]::UTF8.GetBytes(([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenter.ps1'))).Replace(([string][char]13+[char]10),[string][char]10))
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$hash=[BitConverter]::ToString($sha.ComputeHash($controlBytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    Confirm-Case ($batBlock -ceq $agentBlock -and $batBlock.Contains($hash)) 'Settings and tray must use the same exact companion pin.'
    $companion=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenter.ps1')).Replace("`r`n","`n")
    $embedded=[regex]::Match($companion,'(?ms)^# BEGIN SHARED SHORTCUT PUBLISHER\n(.*?)\n# END SHARED SHORTCUT PUBLISHER$')
    $canonical=[IO.File]::ReadAllText((Join-Path $repo 'launcher/managed/CafeManagedShortcut.psm1')).Replace("`r`n","`n").TrimEnd()
    $canonical=$canonical.Substring($canonical.IndexOf('Set-StrictMode'))
    Confirm-Case ($embedded.Success -and $embedded.Groups[1].Value -ceq $canonical) 'Embedded shortcut repair publisher diverged from existing managed installer.'
    foreach($name in @('StatusProvider','CoreProofStatus','StatusWorker')){
        $block=[regex]::Match($companion,('(?ms)^# BEGIN SHARED '+$name.ToUpperInvariant()+'\n(.*?)\n# END SHARED '+$name.ToUpperInvariant()+'$'))
        $source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot ('CafeControlCenter'+$name+'.ps1'))).Replace("`r`n","`n").TrimEnd()
        Confirm-Case ($block.Success -and $block.Groups[1].Value -ceq $source) 'Embedded status source drifted from reviewed source.'
    }
    $repairEntry=Join-Path $managed 'entry'
    $repairDesktop=Join-Path $root 'FixtureDesktop'
    $null=[IO.Directory]::CreateDirectory($repairEntry)
    $null=[IO.Directory]::CreateDirectory($repairDesktop)
    $repairBat=Join-Path $repairEntry 'cafe.bat'
    [IO.File]::WriteAllText($repairBat,'Fixture: never launch',[Text.UTF8Encoding]::new($false))
    $repairPin=(Get-FileHash -LiteralPath $repairBat -Algorithm SHA256).Hash.ToLowerInvariant()
    $repairLink=Join-Path $repairDesktop 'Cafe.lnk'
    $publisher=New-CafeCenterShortcutPublisher
    try{
        [IO.File]::WriteAllText($repairLink,'foreign',[Text.UTF8Encoding]::new($false))
        $result=& $publisher {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $managed $repairDesktop $repairPin
        Confirm-Case ($result.Status -ceq 'ShortcutConflict' -and [IO.File]::ReadAllText($repairLink) -ceq 'foreign') 'Embedded publisher overwrote a foreign shortcut.'
        [IO.File]::Delete($repairLink)
        $result=& $publisher {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $managed $repairDesktop $repairPin
        Confirm-Case ($result.Status -ceq 'Created') 'Missing desktop link could not be created in fixture.'
        $linkHash=(Get-FileHash -LiteralPath $repairLink).Hash
        $result=& $publisher {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $managed $repairDesktop $repairPin
        Confirm-Case ($result.Status -ceq 'AlreadyCurrent' -and (Get-FileHash -LiteralPath $repairLink).Hash -ceq $linkHash) 'Repeat repair was not idempotent.'
        [IO.File]::AppendAllText($repairBat,'changed')
        $result=& $publisher {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $managed $repairDesktop $repairPin
        Confirm-Case ($result.Status -ceq 'InvalidEntry' -and (Get-FileHash -LiteralPath $repairLink).Hash -ceq $linkHash) 'Tampered entry accepted.'
    }finally{Remove-Module -ModuleInfo $publisher}
    $settings=Join-Path $root 'DeviceSettings.json'
    $current=Join-Path $managed 'github-core-state.v1'
    [IO.File]::WriteAllText($settings,'{"Environment":"InternetCafe"}')
    [IO.File]::WriteAllText($current,'opaque protected fixture')
    $homePathTaskProbe={throw 'Regular Cafe consulted the Home task.'}
    $rows=@(Get-CafeCenterInventory -Root $root -TaskProbe $homePathTaskProbe)
    Confirm-Case ($rows.Count -eq 1 -and $rows[0].Health -ceq 'Internet Cafe route recorded') 'Regular Cafe crossed its Home boundary.'
    [IO.File]::WriteAllText($settings,'{"Environment":"HomePC"}')
    [IO.File]::WriteAllText((Join-Path $homePath 'Device.json'),'not valid JSON; must not be read')
    [IO.File]::WriteAllText((Join-Path $homePath 'AgentStatus.json'),('{"version":1,"pid":12,"started":12,"updated":'+[DateTime]::UtcNow.Ticks+',"packageBuild":"abcd1234abcd","paused":false,"connection":"unreachable"}'))
    $state=@{Probes=0;Clicks=0}
    $get=Get-Command Get-CafeCenterInventory -CommandType Function
    $read={
        $state.Probes++
        & $get -Root $root -AgentProbe {$true} -TaskProbe {'Registration enabled'}
    }.GetNewClosure()
    $view=New-CafeCenterForm -Inventory $read -Actions @{Pause={$state.Clicks++}.GetNewClosure()}
    try{
        Confirm-Case ($view.Cards.Count -eq 4) 'Missing WinForms component cards.'
        Confirm-Case ($view.Cards.agent.Details.Text.Contains('Version / build: Build abcd1234abcd') -and
            $view.Cards.agent.Health.Text -ceq 'Status: Dashboard not confirmed') 'Offline agent status was confused with not installed.'
        if([Environment]::UserInteractive -and $env:CAFE_CONTROL_CENTER_HEADLESS_FIXTURE -cne '1'){
            $view.Form.Show();[Windows.Forms.Application]::DoEvents()
            $view.Refresh.PerformClick()
            $view.Buttons.Pause.PerformClick()
        }else{
            $onClick=[Windows.Forms.Control].GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic')
            $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty))
            $null=$onClick.Invoke($view.Buttons.Pause,@([EventArgs]::Empty))
        }
        Confirm-Case ($state.Probes -ge 3 -and $state.Clicks -eq 1) 'Actual WinForms buttons did not use the refresh / existing-action adapter.'
        Confirm-Case ($view.Buttons.Count -eq 1 -and $view.Buttons.ContainsKey('Pause')) 'Unsupported action appeared in offline UI.'
    }finally{$view.Form.Dispose()}
    # Native presentation at ordinary and compact Windows sizes. Mock actions
    # deliberately cannot mutate local Cafe or execute a real command.
    $actionKeys=@('CoreOpen','OpenCafe','UpdateCafe','RepairCoreShortcut','StartAgent','CheckAgentUpdate','PauseAgent','ResumeAgent','Pause','HomeSettings','QuitAgent','Quit','StartupEnable','StartupDisable','MaintenanceEnable','MaintenanceDisable','StarterSettings')
    $invoked=[Collections.Generic.List[string]]::new();$all=@{}
    foreach($key in $actionKeys){$selectedKey=$key;$all[$key]={$invoked.Add($selectedKey);if($selectedKey -ceq 'StartupDisable'){return 'StarterSeparate'};return 'ManualUpdateNotAvailable'}.GetNewClosure()}
    $all.UnimplementedUninstall={throw 'Unsupported action must never be surfaced.'}
    $cards=New-CafeCenterForm -Inventory $read -Actions $all
    $nativeVisible=[Environment]::UserInteractive -and $env:CAFE_CONTROL_CENTER_HEADLESS_FIXTURE -cne '1'
    $onClick=[Windows.Forms.Control].GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic')
    try{
        if($nativeVisible){$cards.Form.Show();[Windows.Forms.Application]::DoEvents()}else{$cards.Form.CreateControl()}
        Confirm-Case ($cards.Cards.Count -eq 4 -and $cards.Buttons.Count -eq $actionKeys.Count -and -not $cards.Buttons.ContainsKey('UnimplementedUninstall')) 'Card UI altered the supported action map.'
        Confirm-Case ($cards.Cards.cafe.Primary.Controls.Contains($cards.Buttons.CoreOpen) -and $cards.Cards.agent.Primary.Controls.Contains($cards.Buttons.StartAgent) -and
            $cards.Cards.controller.Advanced.Controls.Contains($cards.Buttons.MaintenanceDisable) -and $cards.Cards.starter.Primary.Controls.Contains($cards.Buttons.StarterSettings)) 'Actions not grouped in their matching component.'
        Confirm-Case (-not $cards.AdvancedExpanded.agent -and -not $cards.AdvancedExpanded.controller -and $cards.Cards.agent.Advanced.Controls.Contains($cards.Buttons.QuitAgent) -and
            $cards.Cards.agent.Advanced.Controls.Contains($cards.Buttons.StartupDisable)) 'Advanced startup/quit controls were not tucked away.'
        if($nativeVisible){Confirm-Case (-not $cards.Buttons.QuitAgent.Visible -and -not $cards.Buttons.StartupDisable.Visible) 'Collapsed advanced controls remained visible.'}
        foreach($button in $cards.Buttons.Values){Confirm-Case ($button.TabStop -and $button.AccessibleName -and $button.Text -and $button.Name.StartsWith('CafeCenter_')) 'Action is not keyboard/accessibility identifiable.'}
        Confirm-Case ($cards.Refresh.AccessibleName -and $cards.Notice.AccessibleName -and $cards.Body.AccessibleName -and $cards.Refresh.TabStop -and $cards.Form.AcceptButton -eq $cards.Refresh) 'Persistent status/refresh inaccessible or unsafe default button.'
        foreach($size in @(@(850,690),@(640,490))){
            $cards.Form.Size=[Drawing.Size]::new($size[0],$size[1]);$cards.Form.PerformLayout();$cards.Body.PerformLayout();[Windows.Forms.Application]::DoEvents()
            Confirm-Case ($cards.Body.ClientSize.Width -gt 320 -and $cards.Body.AutoScroll) 'No usable scrollable card viewport.'
            foreach($id in @('cafe','agent','controller','starter')){
                $c=$cards.Cards[$id];$c.Panel.PerformLayout()
                Confirm-Case ($c.Panel.Width -gt 0 -and ($c.Panel.Width+$c.Panel.Margin.Horizontal) -le $cards.Body.ClientSize.Width -and $c.Title.Right -le $c.Panel.ClientSize.Width -and $c.Health.Right -le $c.Panel.ClientSize.Width -and $c.Details.Right -le $c.Panel.ClientSize.Width -and $c.Details.Height -ge $c.Details.PreferredHeight) 'Component text/card is horizontally clipped or unreadable.'
                foreach($button in $c.Primary.Controls){Confirm-Case ($button.Right -le $c.Primary.ClientSize.Width -and $button.Bottom -le $c.Primary.ClientSize.Height) 'Primary action clipped rather than wrapping.'}
            }
            if($nativeVisible){$cards.Body.ScrollControlIntoView($cards.Cards.starter.Panel);[Windows.Forms.Application]::DoEvents();Confirm-Case ($cards.Body.AutoScrollPosition.Y -le 0 -and $cards.Refresh.Visible) 'Scrolling lost the persistent Refresh control.'}
        }
        if($nativeVisible){$cards.Cards.agent.AdvancedToggle.PerformClick()}else{$null=$onClick.Invoke($cards.Cards.agent.AdvancedToggle,@([EventArgs]::Empty))}
        Confirm-Case ($cards.AdvancedExpanded.agent -and $cards.Cards.agent.AdvancedToggle.Text -ceq 'Hide advanced options') 'Advanced expansion did not update its accessible control.'
        if($nativeVisible){Confirm-Case ($cards.Buttons.StartupDisable.Visible -and $cards.Buttons.StartupDisable.CanFocus) 'Expanded action remained inaccessible.';$cards.Buttons.StartupDisable.PerformClick()}
        else{$null=$onClick.Invoke($cards.Buttons.StartupDisable,@([EventArgs]::Empty))}
        Confirm-Case ($invoked.Count -eq 1 -and $invoked[0] -ceq 'StartupDisable' -and $cards.Notice.Text -ceq 'Remove Home Starter through its authenticated Settings before disabling Agent startup.' -and $cards.AdvancedExpanded.agent) 'Advanced callback, existing outcome message or preserved expansion changed.'
        if($nativeVisible){$cards.Cards.agent.AdvancedToggle.PerformClick()}else{$null=$onClick.Invoke($cards.Cards.agent.AdvancedToggle,@([EventArgs]::Empty))}
        Confirm-Case (-not $cards.AdvancedExpanded.agent) 'Advanced controls did not collapse again.'
        if($nativeVisible){Confirm-Case (-not $cards.Buttons.StartupDisable.Visible) 'Collapsed action remained visible.'}
    }finally{$cards.Form.Dispose()}
    $stale=@(Get-CafeCenterInventory -Root $root -Now ([DateTime]::UtcNow.AddMinutes(2).Ticks) -AgentProbe {$true} -TaskProbe {'Not detected'})
    Confirm-Case ($stale[1].Running -ceq 'Not confirmed' -and $stale[1].Version -ceq 'Unknown') 'Stale snapshot was reported as live.'
    'PASS: native component cards at compact and normal window sizes, contextual capability map, accessible controls, advanced collapse and refresh/callback; Internet Cafe isolation and unverified status.'
}finally{
    $folder=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($folder -and $folder.Name -ceq $name -and $folder.Parent.FullName.TrimEnd('\') -ieq $temp -and ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $folder.FullName -Recurse -Force
    }
}
