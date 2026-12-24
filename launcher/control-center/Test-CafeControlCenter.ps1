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
        Confirm-Case ($view.Grid.Items.Count -eq 4) 'Missing WinForms component rows.'
        Confirm-Case ($view.Grid.Items[1].SubItems[1].Text -ceq 'Build abcd1234abcd' -and
            $view.Grid.Items[1].SubItems[2].Text -ceq 'Dashboard not confirmed') 'Offline agent status was confused with not installed.'
        if([Environment]::UserInteractive -and $env:CAFE_CONTROL_CENTER_HEADLESS_FIXTURE -cne '1'){
            $view.Form.Show();[Windows.Forms.Application]::DoEvents()
            $view.Refresh.PerformClick()
            $view.Actions.Controls[1].PerformClick()
        }else{
            $onClick=[Windows.Forms.Control].GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic')
            $null=$onClick.Invoke($view.Refresh,@([EventArgs]::Empty))
            $null=$onClick.Invoke($view.Actions.Controls[1],@([EventArgs]::Empty))
        }
        Confirm-Case ($state.Probes -ge 3 -and $state.Clicks -eq 1) 'Actual WinForms buttons did not use the refresh / existing-action adapter.'
        Confirm-Case ($view.Actions.Controls.Count -eq 2) 'Unsupported action appeared in offline UI.'
    }finally{$view.Form.Dispose()}
    $stale=@(Get-CafeCenterInventory -Root $root -Now ([DateTime]::UtcNow.AddMinutes(2).Ticks) -AgentProbe {$true} -TaskProbe {'Not detected'})
    Confirm-Case ($stale[1].Running -ceq 'Not confirmed' -and $stale[1].Version -ceq 'Unknown') 'Stale snapshot was reported as live.'
    'PASS: real WinForms inventory, refresh and callback; Internet Cafe isolation; installed-vs-unknown status and stopped/offline behavior.'
}finally{
    $folder=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($folder -and $folder.Name -ceq $name -and $folder.Parent.FullName.TrimEnd('\') -ieq $temp -and ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $folder.FullName -Recurse -Force
    }
}
