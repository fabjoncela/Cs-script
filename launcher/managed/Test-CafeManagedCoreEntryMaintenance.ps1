#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCoreEntryMaintenance.psm1') -PassThru -DisableNameChecking
$rootBase=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeCoreEntryMaintenanceFixture-'+[Guid]::NewGuid().ToString('N')
$area=Join-Path $rootBase $name
$null=[IO.Directory]::CreateDirectory($area)
function Check($condition,$message){if(-not $condition){throw $message}}
$owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$policy=@{Version='2026.12.22.5';MinimumVersion='2026.12.22.5';ApprovedSourceSha=('a'*40);IndependentVerifierSha256=('b'*64);IndependentRootSha256=('c'*64)}
$utf=[Text.UTF8Encoding]::new($false)
try{
    $oldFiles=@{};$newFiles=@{}
    foreach($leaf in @(& $m {& $script:Setup {Get-CafeGitHubCoreSetupNames}})){
        if($leaf -ceq 'core-setup.json'){$oldFiles[$leaf]=$utf.GetBytes('inert setup fixture identity');$newFiles[$leaf]=$utf.GetBytes('inert new setup fixture identity');continue}
        $oldFiles[$leaf]=[IO.File]::ReadAllBytes((Join-Path $repo $leaf.Replace('/','\')))
        $newFiles[$leaf]=[byte[]]$oldFiles[$leaf].Clone()
    }
    # Change one exact stable-entry closure module as a second setup version
    # would. Both actual reviewed New-CoreEntryPlan implementations run in
    # private staged runspaces; no managed launcher or game is executed.
    $leaf='launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1'
    $newFiles[$leaf]=$utf.GetBytes($utf.GetString($oldFiles[$leaf])+[Environment]::NewLine+'# Disposable second-version source witness.'+[Environment]::NewLine)
    # Reconstruct a prior entry without the new durable maintenance barrier.
    $prior=$utf.GetString($oldFiles[$leaf])
    $prior=[regex]::Replace($prior,'(?ms)^        # CAFE_CORE_ENTRY_MAINTENANCE_V1.*?(?=^        [$]windowLock=)','')
    $oldFiles[$leaf]=$utf.GetBytes($prior)
    $old=& $m {param($a,$o,$p,$f) New-EntryMaintenancePlanFromSetup $a $o $p $f} $area $owner $policy $oldFiles
    $new=& $m {param($a,$o,$p,$f) New-EntryMaintenancePlanFromSetup $a $o $p $f} $area $owner $policy $newFiles
    Check ($old.Digest -cne $new.Digest) 'Real deterministic second entry unchanged.'
    $oldMap=& $m {param($p) Get-EntryMaintenancePlanMap $p} $old
    $newMap=& $m {param($p) Get-EntryMaintenancePlanMap $p} $new
    foreach($plan in @($old,$new)){
        $encoded=[regex]::Match([Text.Encoding]::ASCII.GetString($plan.Entry),'-EncodedCommand ([A-Za-z0-9+/=]+)').Groups[1].Value
        $command=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
        Check ($command.Contains("-Version '"+$policy.Version+"'") -and $command.Contains("-Source '"+$policy.ApprovedSourceSha+"'") -and
            $command.Contains("-GhPin '"+$policy.IndependentVerifierSha256+"'") -and $command.Contains("-RootPin '"+$policy.IndependentRootSha256+"'")) 'New setup silently changed existing runtime enrollment/trust.'
    }
    $oldIdentity='2026.12.22.5|'+('d'*40)+'|'+('e'*64)
    $newIdentity='2026.12.24.20|'+('f'*40)+'|'+('1'*64)
    foreach($case in @('Upgrade','Rollback','Interrupted','Unknown','Busy','WrongReceipt','HeldLock','RestoreInterrupted','StateDrift')){
        $parent=Join-Path $area $case
        $root=Join-Path $parent 'Managed'
        $null=[IO.Directory]::CreateDirectory($root)
        foreach($key in $oldMap.Keys){
            $path=Join-Path $root $key
            $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            [IO.File]::WriteAllBytes($path,[byte[]]$oldMap[$key])
        }
        $ctx=& $m {param($r,$o) Get-EntryMaintenanceContext $r $o} $root $owner
        $oldReceipt=& $m {param($r,$o,$h) Get-EntryMaintenanceReceipt $r $o $h $null} $root $owner $old.Digest
        [IO.File]::WriteAllBytes($ctx.Receipt,$oldReceipt)
        [IO.File]::WriteAllText($ctx.State,'opaque preserved Core state fixture')
        [IO.File]::WriteAllText((Join-Path $parent 'DeviceSettings.json'),'opaque outside-managed preference')
        $before=(Get-FileHash -LiteralPath $ctx.State).Hash
        $gate=@{Busy=$case -ceq 'Busy';Fail=$case -ceq 'Rollback'}
        $idle={-not $gate.Busy}.GetNewClosure()
        $verify={$true}
        $health={param($direction) if($direction -ceq 'Forward' -and $gate.Fail){return $false};return $true}.GetNewClosure()
        if($case -cin @('Interrupted','Unknown','RestoreInterrupted','StateDrift')){
            # Simulate process interruption after exact journal creation and
            # one native closure replacement; the stable entry is still old.
            & $m {
                param($c,$a,$b,$or,$oi,$ni)
                $nr=Get-EntryMaintenanceReceipt $c.Root $c.Owner (Get-EntryMaintenanceHash $b['entry\cafe.bat']) $null
                $hash=Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $c.State 16KB)
                $row=Get-EntryMaintenanceRow $c $a $b $oi $ni $hash $or $nr
                Add-Type -AssemblyName System.Security
                $sealed=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $row -Depth 5 -Compress)),$c.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
                Write-EntryMaintenanceBytes $c.Journal $sealed ''
                $leaf='github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1'
                Write-EntryMaintenanceBytes (Join-Path $c.Root $leaf) $b[$leaf] (Get-EntryMaintenanceHash $a[$leaf])
            } $ctx $oldMap $newMap $oldReceipt $oldIdentity $newIdentity
            if($case -ceq 'Unknown'){[IO.File]::AppendAllText((Join-Path $root 'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1'),'unknown bytes')}
        }
        if($case -ceq 'WrongReceipt'){
            $different=& $m {param($r,$o,$h) Get-EntryMaintenanceReceipt $r $o $h $null} $root 'S-1-5-21-1-2-3-9999' $old.Digest
            [IO.File]::WriteAllBytes($ctx.Receipt,$different)
        }
        if($case -ceq 'StateDrift'){
            [IO.File]::AppendAllText($ctx.State,'changed fixture')
            $before=(Get-FileHash -LiteralPath $ctx.State).Hash
        }
        $heldLock=$null
        if($case -ceq 'HeldLock'){$heldLock=[IO.FileStream]::new((Join-Path $root 'github-core-live-window.lock'),'OpenOrCreate','ReadWrite','None')}
        try{
            $op=if($case -ceq 'RestoreInterrupted'){'Restore'}else{'Upgrade'}
            $result=& $m {
                param($c,$a,$b,$oi,$ni,$i,$v,$h,$op)
                Invoke-EntryMaintenanceTransaction $c $a $b $oi $ni $op $i $v $h
            } $ctx $old $new $oldIdentity $newIdentity $idle $verify $health $op
        }finally{if($heldLock){$heldLock.Dispose()}}

        $expected=switch($case){'Upgrade'{'CoreEntryUpgraded'};'Interrupted'{'CoreEntryUpgraded'};'Rollback'{'PreviousEntryRestored'};'Unknown'{'RecoveryRequired'};'Busy'{'DeferredBusy'};'HeldLock'{'DeferredBusy'};'WrongReceipt'{'RecoveryRequired'};'RestoreInterrupted'{'PreviousEntryRestored'};'StateDrift'{'RecoveryRequired'}}
        Check ($result -ceq $expected) ($case+' expected '+$expected+', got '+$result)
        Check ((Get-FileHash -LiteralPath $ctx.State).Hash -ceq $before) 'Active selection/high-water bytes changed.'
        Check ([IO.File]::ReadAllText((Join-Path $parent 'DeviceSettings.json')) -ceq 'opaque outside-managed preference') 'External preference changed.'
        if($case -cin @('Upgrade','Interrupted')){
            Check ((Get-FileHash -LiteralPath (Join-Path $root 'entry\cafe.bat')).Hash.ToLowerInvariant() -ceq $new.Digest) 'New actual stable entry not selected.'
            $null=& $m {param($r,$o,$h,$p) Get-EntryMaintenanceReceipt $r $o $h (Read-EntryMaintenanceBytes $p 16KB)} $root $owner $new.Digest $ctx.Receipt
            Check (-not [IO.File]::Exists($ctx.Journal)) 'Finished transaction left unresolved journal.'
            $again=& $m {param($c,$a,$b,$oi,$ni,$i,$v,$h) Invoke-EntryMaintenanceTransaction $c $a $b $oi $ni Upgrade $i $v $h} $ctx $old $new $oldIdentity $newIdentity $idle $verify $health
            Check ($again -ceq 'AlreadyCoreEntryUpgraded') 'Exact repeated upgrade not idempotent.'
            if($case -ceq 'Upgrade'){
                [IO.File]::AppendAllText($ctx.State,'advanced runtime selection fixture')
                $nowState=(Get-FileHash -LiteralPath $ctx.State).Hash
                $restore=& $m {param($c,$a,$b,$oi,$ni,$i,$v,$h) Invoke-EntryMaintenanceTransaction $c $a $b $oi $ni Restore $i $v $h} $ctx $old $new $oldIdentity $newIdentity $idle $verify $health
                Check ($restore -ceq 'PreviousEntryRestored' -and (Get-FileHash -LiteralPath $ctx.State).Hash -ceq $nowState) 'Explicit stable-entry rollback changed current runtime selection.'
                $null=& $m {param($r,$o,$h,$p) Get-EntryMaintenanceReceipt $r $o $h (Read-EntryMaintenanceBytes $p 16KB)} $root $owner $old.Digest $ctx.Receipt
            }
        }elseif($case -cin @('Rollback','RestoreInterrupted')){
            Check ((Get-FileHash -LiteralPath (Join-Path $root 'entry\cafe.bat')).Hash.ToLowerInvariant() -ceq $old.Digest) 'Failed health did not restore actual old entry.'
            Check ([Convert]::ToBase64String([IO.File]::ReadAllBytes($ctx.Receipt)) -ceq [Convert]::ToBase64String($oldReceipt)) 'Original redirect receipt bytes changed after rollback.'
        }elseif($case -ceq 'Unknown'){
            Check ([IO.File]::Exists($ctx.Journal)) 'Uncertain transaction lost recovery journal.'
            Check ([IO.File]::ReadAllText((Join-Path $root 'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1')).EndsWith('unknown bytes')) 'Unknown closure bytes overwritten.'
        }
    }

    $parent=Join-Path $area 'Barrier'
    $root=Join-Path $parent 'Managed'
    $null=[IO.Directory]::CreateDirectory($root)
    [IO.File]::WriteAllText((Join-Path $root 'github-core-entry-maintenance.v1'),'interrupted fixture')
    $installer=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -Force -DisableNameChecking
    $blocked=& $installer {
        param($p,$o)
        $script:FixtureParent=$p;$script:FixtureOwner=$o
        function script:Get-CoreProfile {[pscustomobject]@{Parent=$script:FixtureParent;Owner=$script:FixtureOwner}}
        function script:Assert-CoreMode($p){}
        function script:Get-Process {param($Name,$ErrorAction) return}
        function script:Invoke-CoreManualRecheckLoop {throw 'Unexpected discovery or launch.'}
        try{Start-CafeGitHubCoreDesktop -Owner $o -Version '2026.12.22.5' -MinimumVersion '2026.12.22.5' -Source ('a'*40) -GhPin ('b'*64) -RootPin ('c'*64);return $false}
        catch{return ($_.Exception.Message -ceq 'Managed Cafe entry maintenance requires recovery.')}
    } $parent $owner
    Check ($blocked -and -not [IO.File]::Exists((Join-Path $root 'github-core-live-window.lock'))) 'New stable entry did not block pending maintenance before launch/discovery.'
    'PASS: native two-version deterministic Core stable entry/closure/DPAPI receipt selection, exact rollback, interrupted recovery, unknown/busy refusal, unchanged runtime selection/settings. No live setup, GitHub proof or game launch.'
}finally{
    $item=Get-Item -LiteralPath $area -ErrorAction SilentlyContinue
    if($item -and $item.Name -ceq $name -and $item.Parent.FullName.TrimEnd('\') -ieq $rootBase -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $item.FullName -Recurse -Force}
}
