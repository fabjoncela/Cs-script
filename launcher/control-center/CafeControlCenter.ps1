#Requires -Version 5.1
[CmdletBinding()]
param([switch]$NoShow,[hashtable]$LocalActions)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Test-CafeCenterFile([string]$Path) {
    try{
        for($current=$Path;$current;$current=[IO.Path]::GetDirectoryName($current)){
            $attrs=[IO.File]::GetAttributes($current)
            if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or
                ([bool]($attrs -band [IO.FileAttributes]::Directory) -ne ($current -ine $Path))){return $false}
        }
        return $true
    }catch{return $false}
}
function Read-CafeCenterJson([string]$Path,[int]$Max) {
    if(-not (Test-CafeCenterFile $Path)){return}
    $stream=$null
    try{
        $stream=[IO.FileStream]::new($Path,'Open','Read',([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
        if($stream.Length -lt 2 -or $stream.Length -gt $Max){return}
        $bytes=[byte[]]::new([int]$stream.Length)
        for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$stream.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){return}}
        if($stream.ReadByte() -ne -1){return}
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes).TrimStart([char]0xfeff)
        return ConvertFrom-Json -InputObject $text
    }catch{return}
    finally{if($stream){$stream.Dispose()}}
}
function Get-CafeCenterField($Row,[string]$Name) {
    if($null -eq $Row){return}
    $prop=$Row.PSObject.Properties[$Name]
    if($prop){return $prop.Value}
}
function Test-CafeCenterLiveAgent($Row) {
    $pidValue=Get-CafeCenterField $Row 'pid'
    $started=Get-CafeCenterField $Row 'started'
    if(($pidValue -isnot [int] -and $pidValue -isnot [long]) -or $pidValue -lt 1 -or $pidValue -gt [int]::MaxValue -or
       ($started -isnot [int] -and $started -isnot [long])){return $false}
    try{
        $self=[Diagnostics.Process]::GetCurrentProcess()
        $process=$null
        try{
            $process=[Diagnostics.Process]::GetProcessById([int]$pidValue)
            return ($self.SessionId -ne 0 -and $process.SessionId -eq $self.SessionId -and -not $process.HasExited -and
                $process.ProcessName -ieq 'powershell' -and $process.StartTime.ToUniversalTime().Ticks -eq $started)
        }finally{if($process){$process.Dispose()};$self.Dispose()}
    }catch{return $false}
}
function Get-CafeCenterTaskState {
    try{
        $service=New-Object -ComObject 'Schedule.Service'
        $service.Connect()
        $task=$service.GetFolder('\').GetTask('CafeLauncherHomeRemote')
        if(-not $task.Enabled){return 'Registration disabled'}
        if($task.State -eq 4){return 'Registration running'}
        return 'Registration enabled'
    }catch{return 'Not detected or unreadable'}
}
function New-CafeCenterRow($Id,$Component,$Version,$Health,$Running,$Startup,$Update='Not checked') {
    [pscustomobject]@{Id=$Id;Component=$Component;Version=$Version;Health=$Health;Running=$Running;Startup=$Startup;Update=$Update}
}
function Get-CafeCenterInventory {
    param([Parameter(Mandatory)][string]$Root,[scriptblock]$AgentProbe={param($row) Test-CafeCenterLiveAgent $row},
        [scriptblock]$TaskProbe={Get-CafeCenterTaskState},[long]$Now=[DateTime]::UtcNow.Ticks)
    # Root describes CafeLauncher, not an input supplied by a dashboard. Nothing is written.
    $managed=Join-Path $Root 'Managed'
    $homePath=Join-Path $Root 'HomeRemote'
    $mode=Get-CafeCenterField (Read-CafeCenterJson (Join-Path $Root 'DeviceSettings.json') 1MB) 'Environment'
    $core=Test-CafeCenterFile (Join-Path $managed 'github-core-state.v1')
    $homePathCurrent=Test-CafeCenterFile (Join-Path $managed 'github-home-active.v1')
    $family=if($core -and $homePathCurrent){'Multiple route records; review'}elseif($homePathCurrent){'Home route recorded'}elseif($core){'Internet Cafe route recorded'}else{'No managed route detected'}
    New-CafeCenterRow 'cafe' 'Managed Cafe' 'Unknown' $family 'Not verified' 'Foreground launch'
    # Regular Cafe does not inspect or load Home components.
    if($mode -cne 'HomePC'){return}
    $paired=Test-CafeCenterFile (Join-Path $homePath 'Device.json')
    $agent=Read-CafeCenterJson (Join-Path $homePath 'AgentStatus.json') 4096
    $updated=Get-CafeCenterField $agent 'updated'
    $validTime=($updated -is [long] -and $updated -gt 0 -and $updated -le $Now -and ($Now-$updated) -le [TimeSpan]::FromSeconds(10).Ticks)
    $live=$false
    if((Get-CafeCenterField $agent 'version') -eq 1 -and $validTime){try{$live=((& $AgentProbe $agent) -eq $true)}catch{}}
    $build=Get-CafeCenterField $agent 'packageBuild'
    $version=if($live -and $build -is [string] -and $build -cmatch '\A[a-f0-9]{12}\z'){'Build '+$build}else{'Unknown'}
    $lastPoll=Get-CafeCenterField $agent 'lastPoll'
    $freshPoll=($lastPoll -is [long] -and $lastPoll -gt 0 -and $lastPoll -le $Now -and ($Now-$lastPoll) -le [TimeSpan]::FromSeconds(12).Ticks)
    $agentHealth=if(-not $paired){'Pairing not detected'}elseif(-not $live){'No fresh local status'}elseif((Get-CafeCenterField $agent 'paused') -eq $true){'Paused'}
        elseif($freshPoll -and (Get-CafeCenterField $agent 'connection') -ceq 'online'){'Dashboard connected'}else{'Dashboard not confirmed'}
    $running=if($live){'Running in this session'}else{'Not confirmed'}
    $startup=& $TaskProbe
    New-CafeCenterRow 'agent' 'Cafe Home Agent' $version $agentHealth $running $startup
    $controller=Test-CafeCenterFile (Join-Path $managed 'entry\CafeManagedUpdateHost.exe')
    $health=if($controller){'Host file detected; proof not checked'}else{'Host not detected'}
    New-CafeCenterRow 'controller' 'Home Controller' 'Unknown' $health 'Not verified' 'Shares Home sign-in route'
    $starter=Test-CafeCenterFile (Join-Path $managed 'HomeStarter\starter-enrollment.v1')
    $legacy=Join-Path $homePath 'StartBroker'
    $old=Test-CafeCenterFile (Join-Path $legacy 'CafeHomeStartBroker.exe')
    $off=Test-CafeCenterFile (Join-Path $legacy 'StarterOff')
    $health=if($starter -and $old){'Managed and legacy records detected'}
        elseif($starter){'Managed enrollment record detected'}
        elseif($off){'Legacy Off marker detected'}
        elseif($old){'Legacy Starter file detected'}
        else{'No Starter record detected'}
    New-CafeCenterRow 'starter' 'Home Starter' 'Unknown' $health 'Not verified' 'Separate phone-start permission'
}
function New-CafeCenterForm {
    param([scriptblock]$Inventory,[hashtable]$Actions=@{})
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form=[Windows.Forms.Form]::new()
    $form.Text='Cafe Control Center';$form.Size=[Drawing.Size]::new(870,410);$form.MinimumSize=[Drawing.Size]::new(690,340)
    $form.StartPosition='CenterScreen'
    $grid=[Windows.Forms.ListView]::new()
    $grid.View='Details';$grid.FullRowSelect=$true;$grid.Dock='Fill';$grid.AccessibleName='Installed Cafe components'
    $columns=@(@('Component',140),@('Version / build',125),@('Health',215),@('Running',120),@('Startup',150),@('Update',96))
    foreach($column in $columns){[void]$grid.Columns.Add([string]$column[0],[int]$column[1])}
    $footer=[Windows.Forms.FlowLayoutPanel]::new();$footer.Dock='Bottom';$footer.Height=42
    $notice=[Windows.Forms.Label]::new();$notice.Dock='Bottom';$notice.Height=46
    $notice.Text='Offline inventory. Unverified records are not proof of installation or startup.'
    $form.Controls.Add($grid);$form.Controls.Add($notice);$form.Controls.Add($footer)
    $refresh=[Windows.Forms.Button]::new();$refresh.Text='Refresh';[void]$footer.Controls.Add($refresh)
    $load={
        try{
            $grid.BeginUpdate();$grid.Items.Clear()
            foreach($row in @(& $Inventory)){
                $item=[Windows.Forms.ListViewItem]::new([string]$row.Component)
                foreach($field in @('Version','Health','Running','Startup','Update')){[void]$item.SubItems.Add([string]$row.$field)}
                [void]$grid.Items.Add($item)
            }
        }catch{$notice.Text='Could not read all local status. No settings were changed.'}
        finally{$grid.EndUpdate()}
    }.GetNewClosure()
    $refresh.Add_Click($load)
    # Only internal callers can provide named UI actions. The standalone host passes none.
    foreach($spec in @(@('HomeSettings','Home Agent Settings'),@('StarterSettings','Home Starter Settings'),@('UpdateCafe','Check for Cafe Update'),@('Pause','Pause / Resume Agent'),@('Quit','Quit Agent'))){
        $key=$spec[0]
        if(-not $Actions.ContainsKey($key) -or $Actions[$key] -isnot [scriptblock]){continue}
        $action=$Actions[$key]
        $closeFirst=$key -ceq 'UpdateCafe'
        $closeAfter=$key -ceq 'Quit'
        $button=[Windows.Forms.Button]::new();$button.AutoSize=$true;$button.Text=$spec[1]
        $button.Add_Click({
            try{
                if($closeFirst){$form.Close()}
                & $action
                if($closeAfter){$form.Close()}
                elseif(-not $closeFirst){$notice.Text='Request handed to Cafe. Check the resulting state.'; & $load}
            }
            catch{$notice.Text='Cafe could not complete the request. No success was assumed.'}
        }.GetNewClosure())
        [void]$footer.Controls.Add($button)
    }
    & $load
    return [pscustomobject]@{Form=$form;Grid=$grid;Refresh=$refresh;Notice=$notice;Actions=$footer}
}
if(-not $NoShow){
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher'
    $reader=Get-Command Get-CafeCenterInventory -CommandType Function
    $read={& $reader -Root $root}.GetNewClosure()
    $view=New-CafeCenterForm -Inventory $read -Actions $(if($LocalActions){$LocalActions}else{@{}})
    try{[void]$view.Form.ShowDialog()}finally{$view.Form.Dispose()}
}
