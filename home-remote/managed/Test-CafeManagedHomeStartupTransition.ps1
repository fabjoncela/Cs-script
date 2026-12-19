#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeStartupTransition.psm1') -Force -PassThru
$signModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInTaskRoute.psm1') -Force -PassThru
$supervisor=Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -Force -PassThru
$parent=Join-Path ([IO.Path]::GetTempPath()) ('CafeStartupTransition-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $parent 'Managed'
$stateDir=Join-Path $root 'home-setup-input'
$homeRemote=Join-Path $parent 'HomeRemote'
foreach($p in @($stateDir,$homeRemote)){$null=[IO.Directory]::CreateDirectory($p)}
$bat=Join-Path $parent 'cafe (4).bat'
$payload=Join-Path $homeRemote 'HomeRemote.ps1'
$marker=Join-Path $root 'migration.json'
$journalFile=Join-Path $root 'setup-routes.json'
$utf=[Text.UTF8Encoding]::new($false)
$owner='S-1-5-21-1-2-3-1001'
$sddl='O:'+$owner+'G:SYD:P(A;;FA;;;SY)(A;;FA;;;'+$owner+')'
$systemPs=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::System)) 'WindowsPowerShell\v1.0\powershell.exe'
$controller=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
$boot=[datetime]::UtcNow.AddSeconds(-10).Ticks
$originalLogin=[pscustomobject]@{OwnerSid=$owner;LogonSid='S-1-5-5-17-19';BootUtcTicks=$boot;LogonStartedUtcTicks=($boot+1)}
$afterBoot=[pscustomobject]@{OwnerSid=$owner;LogonSid='S-1-5-5-17-19';BootUtcTicks=($boot+1);LogonStartedUtcTicks=($boot+2)}
$laterInBoot=[pscustomobject]@{OwnerSid=$owner;LogonSid='S-1-5-5-18-20';BootUtcTicks=($boot+1);LogonStartedUtcTicks=($boot+2)}
$otherLogin=[pscustomobject]@{OwnerSid='S-1-5-21-1-2-3-1002';LogonSid='S-1-5-5-18-20';BootUtcTicks=($boot+1);LogonStartedUtcTicks=($boot+2)}
function Assert-CafeStatus($Actual,[string]$Expected){
    if($Actual -cne $Expected){throw "Expected $Expected; got $Actual."}
}
try{
    # Inert bytes only. These fixtures are never passed to Process.Start.
    [IO.File]::WriteAllText($bat,'@echo fixture',$utf)
    [IO.File]::WriteAllText($payload,'# inert fixture',$utf)
    $pin=(Get-FileHash -LiteralPath $payload -Algorithm SHA256).Hash.ToLowerInvariant()
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes(("'"+$pin+"';'"+$pin+"' # inert approved fixture")))
    $arguments='-NoProfile -STA -WindowStyle Hidden -EncodedCommand '+$encoded
    $argsHash=& $signModule {param($arg) Get-CafeRouteDigest ($script:Utf8.GetBytes($arg))} $arguments
    $policy=[pscustomobject]@{OwnerSid=$owner;Version='2026.12.19.13';Pin=('1'*64);ControllerSha256=('2'*64);SignInPin=$argsHash
        Root=$root;Legacy=$bat;LegacyPin=(Get-FileHash -LiteralPath $bat -Algorithm SHA256).Hash.ToLowerInvariant()}
    $sign=@{OwnerSid=$owner;LegacyArgumentsSha256=$argsHash;ControllerSha256=$policy.ControllerSha256;ControllerPath=$controller;PowerShellPath=$systemPs}
    $xml=@"
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><URI>\CafeLauncherHomeRemote</URI></RegistrationInfo>
  <Triggers><LogonTrigger><Enabled>true</Enabled><UserId>$owner</UserId></LogonTrigger></Triggers>
  <Principals><Principal id="Author"><UserId>$owner</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings><Enabled>true</Enabled></Settings>
  <Actions Context="Author"><Exec><Command>$systemPs</Command><Arguments>$arguments</Arguments></Exec></Actions>
</Task>
"@
    $before=& $signModule {param($x,$d) ConvertTo-CafeRouteSnapshot $x $d} $xml $sddl
    $after=& $signModule {param($p,$x) Get-CafePlannedSignInRoute $p $x} $sign $before
    $activity=Enter-CafeManagedActivityFence -Root $root
    try{
        $state=@{Journal=$null;Snapshot=$before;NativeState=3;Idle=$true;Dispatches=0;Unconfirmed=$false;ChangeOnSecondRead=$false;Reads=0}
        $readJournal={param($p,$f) $state.Journal}.GetNewClosure()
        $readTask={
            param($p)
            $state.Reads++
            if($state.ChangeOnSecondRead -and $state.Reads % 2 -eq 0){return @{Snapshot=$before;State=3}}
            return @{Snapshot=$state.Snapshot;State=$state.NativeState}
        }.GetNewClosure()
        $idle={param($r) $state.Idle}.GetNewClosure()
        $launch={
            param($selection)
            if($selection.FileName -cne $systemPs -or $selection.Arguments -cne $arguments){throw 'Wrong legacy action escaped.'}
            foreach($f in @($bat,$payload)){
                try{$invalid=[IO.FileStream]::new($f,'Open','Write','ReadWrite');$invalid.Dispose();throw 'Verified source was writable at handoff.'}
                catch [IO.IOException]{}
            }
            $state.Dispatches++
            return (-not $state.Unconfirmed)
        }.GetNewClosure()
        function Invoke-FixtureLogin($login){
            return (& $module {
                param($p,$s,$l,$f,$j,$t,$i,$start)
                Invoke-CafeProvisionalStartupOnceAtRoot $p $s $l $f $j $t $i $start
            } $policy $sign $login $activity $readJournal $readTask $idle $launch)
        }
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'RecoveryRequired'
        Assert-CafeStatus (& $module {param($p,$s,$l,$b,$f) Save-CafeProvisionalStartupOriginAtRoot $p $s $l $b $f $false} $policy $sign $originalLogin $before $activity) 'NotApproved'
        Assert-CafeStatus (& $module {param($p,$s,$l,$b,$f) Save-CafeProvisionalStartupOriginAtRoot $p $s $l $b $f $true} $policy $sign $originalLogin $before $activity) 'Recorded'
        Assert-CafeStatus (& $module {param($p,$s,$l,$b,$f) Save-CafeProvisionalStartupOriginAtRoot $p $s $l $b $f $true} $policy $sign $originalLogin $before $activity) 'AlreadyRecorded'
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'NotFreshLogin' # Earlier token cannot be mistaken for a new sign-in.
        Start-Sleep -Milliseconds 20
        $afterBoot.LogonStartedUtcTicks=[datetime]::UtcNow.Ticks
        $laterInBoot.LogonStartedUtcTicks=[datetime]::UtcNow.Ticks
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'RecoveryRequired' # Journal never published, safe untouched old task.
        if($state.Snapshot -cne $before -or $state.Dispatches){throw 'Before-journal state unexpectedly dispatched or changed.'}

        $state.Journal=[pscustomobject]@{Before=$before;After=$after}
        [IO.File]::WriteAllText($journalFile,'inert fixture stand-in for a verified journal',$utf)
        Assert-CafeStatus (& $module {param($p,$s,$l,$b,$f) Save-CafeProvisionalStartupOriginAtRoot $p $s $l $b $f $true} $policy $sign $afterBoot $before $activity) 'RecoveryRequired'
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'LegacyRouteChanged' # Journal durable, original task still present.
        $state.Snapshot=$after;$state.NativeState=4
        Assert-CafeStatus (Invoke-FixtureLogin $originalLogin) 'SetupLogin'
        Assert-CafeStatus (Invoke-FixtureLogin $otherLogin) 'NotEligible'
        $state.NativeState=3
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'LegacyRouteChanged'
        $state.NativeState=4
        [IO.File]::WriteAllText($payload,'changed fixture',$utf)
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'LegacyRouteChanged'
        [IO.File]::WriteAllText($payload,'# inert fixture',$utf)
        $state.Idle=$false
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'DeferredBusy'
        $state.Idle=$true
        $state.ChangeOnSecondRead=$true;$state.Reads=0
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'LegacyRouteChanged'
        $state.ChangeOnSecondRead=$false
        if($state.Dispatches){throw 'Failed evidence consumed a launch.'}
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'LegacyLaunchRequested'
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'AlreadyConsumed'
        $state.Unconfirmed=$true
        Assert-CafeStatus (Invoke-FixtureLogin $laterInBoot) 'LegacyLaunchUnconfirmed'
        Assert-CafeStatus (Invoke-FixtureLogin $laterInBoot) 'AlreadyConsumed'
        if($state.Dispatches -ne 2){throw 'A provisional action was replayed or lost.'}
        [IO.File]::WriteAllText($marker,'even an unreadable/invalid marker denies legacy',$utf)
        Assert-CafeStatus (Invoke-FixtureLogin $afterBoot) 'NeverLegacyAfterCommit'
        Assert-CafeStatus (& $module {param($p,$s,$f) Retire-CafeProvisionalStartupAtRoot $p $s $f {$false}} $policy $sign $activity) 'CommitNotVerified'
        Assert-CafeStatus (& $module {param($p,$s,$f) Retire-CafeProvisionalStartupAtRoot $p $s $f {$true}} $policy $sign $activity) 'Retired'
        [IO.File]::Delete($marker)
        Assert-CafeStatus (Invoke-FixtureLogin $laterInBoot) 'NeverLegacyAfterCommit'
        if($state.Snapshot -cne $after -or $state.Dispatches -ne 2){throw 'Fixture mutated the task or replayed a worker.'}
        Write-Output 'PASS: exact precommit legacy command, durable login baseline, once per distinct login, no replay after uncertain start or commit.'
    }finally{$activity.Dispose()}
}finally{
    foreach($name in @($bat,$payload,$marker,$journalFile,(Join-Path $root 'activity.lock'))){[IO.File]::Delete($name)}
    foreach($item in Get-ChildItem -LiteralPath $stateDir -File){
        if($item.Name -cnotmatch '\A(?:home-startup-origin\.bin|home-startup-retired\.bin|home-startup-consumed\.[a-f0-9]{64}\.bin)\z'){throw 'Unexpected fixture residue.'}
        [IO.File]::Delete($item.FullName)
    }
    foreach($p in @($stateDir,$root,$homeRemote,$parent)){[IO.Directory]::Delete($p,$false)}
    Remove-Module $module
}
