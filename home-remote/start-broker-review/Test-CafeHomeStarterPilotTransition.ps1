#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert-True([bool]$ok,[string]$msg){if(-not $ok){throw $msg}}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$bat=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$marker=[regex]::Match($bat,'(?m)^# POWERSHELL_GUI\r\n')
Assert-True ($marker.Success -and $bat -notmatch '(?<!\r)\n|\r(?!\n)') 'Launcher must retain Windows CRLF.'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($bat.Substring($marker.Index+$marker.Length),[ref]$tokens,[ref]$errors)
Assert-True ($errors.Count -eq 0 -and -not $bat.Contains('Open-CafeHomeStarterPilotControl')) 'Stock BAT must not contain the pilot launch route.'
$stock=$ast
$hostPath=Join-Path $PSScriptRoot 'Open-CafeHomeStarterPilotSettings.ps1'
$hostAst=[Management.Automation.Language.Parser]::ParseFile($hostPath,[ref]$tokens,[ref]$errors)
Assert-True ($errors.Count -eq 0) 'Isolated pilot Settings host does not parse.'
foreach($name in @('Get-CafeHomeRemotePackageHash','Get-CafeHomeStarterPilotPackageHash','Open-CafeHomeStarterPilotControl','Open-CafeHomeRemoteSettings')){
    $source=if($name -in 'Get-CafeHomeRemotePackageHash','Open-CafeHomeRemoteSettings'){$stock}else{$hostAst}
    $found=@($source.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    Assert-True ($found.Count -eq 1) ('Expected entry function missing: '+$name)
    . ([scriptblock]::Create($found[0].Extent.Text))
}
# The signed pilot transition retains its immutable .15 fallback.
# Regular Home Agent releases advance independently of this frozen pilot.
$legacy='ff7955a2e2564c3410a7734835abb4183b65dded5108cafd93675e7391012c24'
$stockPin=Get-CafeHomeRemotePackageHash
$pilot=Get-CafeHomeStarterPilotPackageHash
$agentPath=Join-Path $PSScriptRoot 'pilot-agent\HomeRemote.ps1'
$stockAgentPath=Join-Path $repo 'home-remote\HomeRemote.ps1'
Assert-True ($stockPin -ceq (Get-FileHash -LiteralPath $stockAgentPath -Algorithm SHA256).Hash.ToLowerInvariant() -and
    $pilot -ceq (Get-FileHash -LiteralPath $agentPath -Algorithm SHA256).Hash.ToLowerInvariant() -and
    $legacy -cne $pilot -and $stockPin -cne $pilot) 'Frozen pilot or current ordinary agent pin drift.'
$normal=${function:Open-CafeHomeRemoteSettings}.ToString()
Assert-True ($normal.Contains('Get-CafeHomeRemotePackageHash') -and -not $normal.Contains('StarterPilot')) 'Ordinary Home Settings must remain on its separate stock pin.'
# The verified desktop Configure path reuses a held sibling payload rather
# than downloading a separate add-on. Exercise the actual entry with inert
# bytes and a synthetic controller gate, not a live Home pairing.
$settingsFixture=Join-Path ([IO.Path]::GetTempPath()) ('CafeManagedSettingsRoute-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($settingsFixture)
$oldScript=$env:CAFE_SCRIPT;$oldManaged=$env:CAFE_MANAGED_LAUNCH
try{
    # The actual managed Settings route also requires its local Home mode guard.
    $script:FaceitDeviceSettings=@{Environment='HomePC'}
    & {
        $agentFixture=Join-Path $settingsFixture 'HomeRemote.ps1'
        [IO.File]::WriteAllText($agentFixture,'param($Mode,$PackageHash,$LauncherPath) if($Mode -cne ''Configure''){throw ''Not Configure''}; ''ManagedSettingsOpened''',[Text.UTF8Encoding]::new($false))
        $env:CAFE_SCRIPT=Join-Path $settingsFixture 'cafe.bat'
        $env:CAFE_MANAGED_LAUNCH='1'
        function Get-CafeHomeRemotePackageHash {return (Get-FileHash -LiteralPath $agentFixture).Hash.ToLowerInvariant()}
        function Test-CafeGitHubHomeSettingsLaunch {return $true}
        Assert-True ((Open-CafeHomeRemoteSettings) -ceq 'ManagedSettingsOpened') 'Verified desktop Settings did not reuse the exact sibling payload.'
        $expected=Get-CafeHomeRemotePackageHash
        function Get-CafeHomeRemotePackageHash {return $expected}
        [IO.File]::AppendAllText($agentFixture,'# changed')
        $rejected=$false;try{$null=Open-CafeHomeRemoteSettings}catch{$rejected=$true}
        Assert-True $rejected 'Changed sibling HomeRemote package was executed.'
        function Test-CafeGitHubHomeSettingsLaunch {return $false}
        $rejected=$false;try{$null=Open-CafeHomeRemoteSettings}catch{$rejected=$true}
        Assert-True $rejected 'Unverified desktop Settings route was accepted.'
    }
}finally{
    $env:CAFE_SCRIPT=$oldScript;$env:CAFE_MANAGED_LAUNCH=$oldManaged
    [IO.File]::Delete((Join-Path $settingsFixture 'HomeRemote.ps1'))
    [IO.Directory]::Delete($settingsFixture,$false)
}
$special=${function:Open-CafeHomeStarterPilotControl}.ToString()
Assert-True ($special.Contains('Get-CafeHomeStarterPilotPackageHash') -and $special.Contains('Invoke-HomeStarterSettingsChoiceFromWindow') -and
    -not $special.Contains('Invoke-WebRequest') -and -not $special.Contains('Set-ScheduledTask')) 'Pilot path may not download or change a task.'
Assert-True ((& $hostPath -Choice Enable) -ceq 'NotEligible') 'An unapproved host entered the pilot.'
$savedTest=$env:CAFE_LAUNCHER_TEST_MODE
try{
    $env:CAFE_LAUNCHER_TEST_MODE='1'
    Assert-True ((& $hostPath -Choice Enable -IndependentlyReviewed) -ceq 'NotEligible') 'Test mode entered the pilot.'
}finally{$env:CAFE_LAUNCHER_TEST_MODE=$savedTest}

$agent=[IO.File]::ReadAllBytes($agentPath)
$module=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterPilotTransition.psm1') -PassThru -DisableNameChecking
$root=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeStarterPilotTransition-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $root $name
[void][IO.Directory]::CreateDirectory($fixture)
try{
    & $module {
        param($agent,$legacy,$pilot,$fixture,$assert)
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($script:Utf8.GetString($agent),[ref]$tokens,[ref]$errors)
        $fn=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-HomeStagedAgentArguments'},$false))[0]
        . ([scriptblock]::Create($fn.Extent.Text))
        $owner='S-1-5-21-1-2-3-1001'
        $argsOld=Get-HomeStagedAgentArguments $legacy ''
        $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        $acl='O:'+$owner+'G:SYD:P(A;;FA;;;SY)(A;;FA;;;'+$owner+')'
        $xml=@"
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
    <RegistrationInfo><URI>\CafeLauncherHomeRemote</URI><Description>Keep old task properties</Description></RegistrationInfo>
    <Triggers><LogonTrigger><UserId>$owner</UserId></LogonTrigger></Triggers>
    <Principals><Principal id="Author"><UserId>$owner</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
    <Settings><Enabled>false</Enabled><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><ExecutionTimeLimit>PT0S</ExecutionTimeLimit></Settings>
    <Actions Context="Author"><Exec><Command>$exe</Command><Arguments>$argsOld</Arguments></Exec></Actions>
</Task>
"@
        $pairFile=Join-Path $fixture 'Device.json'
        $data=$script:Utf8.GetBytes('{"fixture":"no credentials"}')
        [IO.File]::WriteAllBytes($pairFile,$data)
        $tag=Get-CafePilotTransitionHash $data
        $argsDigest=Get-CafePilotTransitionHash ($script:Utf8.GetBytes($argsOld))
        $plan=New-CafePilotExactSignInPlan $agent $owner $tag $xml $acl $argsDigest $legacy $pilot
        $after=$script:Utf8.GetString([Convert]::FromBase64String($plan.After))
        $before=$script:Utf8.GetString([Convert]::FromBase64String($plan.Before))
        $argsNew=Get-HomeStagedAgentArguments $pilot $legacy
        & $assert ($after.Replace($argsNew,$argsOld) -ceq $before) 'Only replace the owned task Arguments and keep every setting and ACL.'
        $held=[IO.FileStream]::new($pairFile,'Open','Read','Read')
        try{
            $writerBlocked=$false
            try{[IO.File]::AppendAllText($pairFile,'different')}catch{$writerBlocked=$true}
            & $assert $writerBlocked 'Held pairing is replaceable during commit.'
            foreach($mode in @('success','lost','drift','unpair','bad pair')){
                $s=@{Current=$plan.Before;Writes=0;Journal=$false}
                $journal={
                    param($from,$to)
                    if($from -cne $plan.Before -or $to -cne $plan.After){throw 'Not the exact receipt.'}
                    $s.Journal=$true
                    if($mode -ceq 'unpair'){[IO.File]::WriteAllText((Join-Path $fixture 'UnpairPending'),'fixture')}
                    return 'Durable'
                }
                $read={return $s.Current}
                $change={
                    param($from,$to)
                    if(-not $s.Journal -or $s.Current -cne $from){return $false}
                    $s.Writes++;$s.Current=$to
                    if($s.Writes -eq 1 -and $mode -ceq 'lost'){throw 'Fixture fault after write.'}
                    if($s.Writes -eq 1 -and $mode -ceq 'drift'){$s.Current='other';return $false}
                    return $true
                }
                $approved={$value='Approved';return $value}
                if($mode -ceq 'bad pair'){$plan.PairTag='0'*64}
                $result=Invoke-CafePilotExactTransition $plan $fixture $read $change $journal $approved
                switch -CaseSensitive ($mode){
                    'success' {& $assert ($result -ceq 'TransitionObserved' -and $s.Current -ceq $plan.After -and $s.Writes -eq 1) ('Expected exact observed transition; '+$result+', writes '+$s.Writes+'.')}
                    'lost' {& $assert ($result -ceq 'OriginalRestored' -and $s.Current -ceq $plan.Before -and $s.Writes -eq 2) 'Lost acknowledgement did not restore exact original task.'}
                    'drift' {& $assert ($result -ceq 'RecoveryRequired' -and $s.Current -ceq 'other' -and $s.Writes -eq 1) 'Unknown third state was overwritten.'}
                    'unpair' {
                        & $assert ($result -ceq 'RecoveryRequired' -and $s.Writes -eq 0 -and $s.Current -ceq $plan.Before) 'Unpair after journal did not prevent action.'
                        [IO.File]::Delete((Join-Path $fixture 'UnpairPending'))
                    }
                    'bad pair' {& $assert ($result -ceq 'TransitionRefused' -and -not $s.Journal -and $s.Writes -eq 0) 'Bad pair entered action.'}
                }
            }
        }finally{$held.Dispose()}
        'PASS: actual separate launcher pins and legacy action renderer; exact XML/ACL preservation, prior hash fallback, held pairing commit, and conflict/rollback fixtures. No native task or live profile.'
    } $agent $legacy $pilot $fixture ${function:Assert-True}
}finally{
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $root -and $item.Name -ceq $name -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
