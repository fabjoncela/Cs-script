#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$producer=Join-Path $PSScriptRoot 'Release-Package.ps1'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1')
$utf8=[Text.UTF8Encoding]::new($false)
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeMigrationFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
[void][IO.Directory]::CreateDirectory($fixture)
function Assert-True([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function HashFile([string]$Path){return (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant()}
$legacy=Join-Path $fixture 'Cafe (4).bat'
$pairing=Join-Path $fixture 'dummy-device.json'
$signIn=Join-Path $fixture 'dummy-signin.json'
[IO.File]::Copy((Join-Path $repo 'cafe.bat'),$legacy)
[IO.File]::WriteAllText($pairing,'{"secret":"fake-not-a-real-secret","allowed":["open-cafe","rdyrepeek"]}',$utf8)
[IO.File]::WriteAllText($signIn,'{"logon":true,"interactive":true}',$utf8)
$original=@((HashFile $legacy),(HashFile $pairing),(HashFile $signIn))
$state=@{Eligible=$true;ActiveJob=$false;ChangeIdle=$false;DenyFence=$false;Wrong=$false;Badsig=$false;Stamp=$false;Timeout=$false;StartFails=$false;PrepareFails=$false;RestoreFails=$false;Prepared=$false;Started=0;Restored=0;Calls=0;Lease=$null}
# Each scriptblock closes over only disposable fixture state; no OS task/process, command or credential use.
$adapter=@{
    IsEligible={param($old) return ($state.Eligible -and $old -ieq $legacy)}.GetNewClosure()
    TryEnterFence={param($root)
        if($state.DenyFence){return $null}
        $state.Lease=[IO.FileStream]::new((Join-Path $root 'test-fence.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        return $state.Lease
    }.GetNewClosure()
    IsIdle={return (-not $state.ActiveJob)}.GetNewClosure()
    StartCandidate={param($candidate)
        $state.Started++
        if(-not $state.Lease.CanWrite){throw 'No fence at candidate startup.'}
        if($state.StartFails){throw 'Simulated failed startup.'}
        return 'fixture-process-42'
    }.GetNewClosure()
    ReadCandidateHealth={param($candidate,$identity)
        $state.Calls++
        if($state.Timeout){return $null}
        if($state.ChangeIdle){$state.ActiveJob=$true}
        return @{
            ProcessIdentity=$identity;Version=$(if($state.Wrong){'2001.01.01.1'}else{$candidate.Version})
            AgentSha256=$(if($state.Badsig){'0'*64}else{$candidate.AgentSha256})
            Nonce=$(if($state.Stamp){'previous-attempt'}else{$candidate.Nonce})
            CheckedIn=$true
        }
    }.GetNewClosure()
    PrepareRoutes={param($old,$candidate)
        $state.Prepared=$true
        $during=Get-CafeManagedLaunchSelection -Root ([IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($candidate.LauncherPath)))) -LegacyLauncherPath $old
        if(-not $state.Lease.CanWrite -or $during.Status -cne 'Legacy'){throw 'Routes changed before marker commit.'}
        return (-not $state.PrepareFails)
    }.GetNewClosure()
    RestoreLegacy={param($old,$candidate)
        if(-not $state.Lease.CanWrite -or $old -ine $legacy){throw 'Rollback must retain original launcher and gate.'}
        $state.Prepared=$false
        $state.Restored++
        return (-not $state.RestoreFails)
    }.GetNewClosure()
}

try{
    $options=New-Object Security.Cryptography.CspParameters(24)
    $options.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$options)
    $secret=Join-Path $fixture 'ephemeral-fixture-private.xml'
    $pub=Join-Path $fixture 'ephemeral-fixture-public.xml'
    try{
        [IO.File]::WriteAllText($secret,$rsa.ToXmlString($true),$utf8)
        [IO.File]::WriteAllText($pub,$rsa.ToXmlString($false),$utf8)
    }finally{$rsa.Dispose()}
    $package=Join-Path $fixture 'release'
    $manifest=& $producer -SourceDirectory $repo -OutputDirectory $package -SigningKeyPath $secret -PublicKeyPath $pub
    $argsBase=@{
        LegacyLauncherPath=$legacy;SourceLauncherPath=$legacy;PublisherKeyPath=$pub;PublisherKeySha256=(HashFile $pub)
        ReleaseDirectory=$package;HostAdapter=$adapter;ExplicitConsent=$true;HealthTimeoutSeconds=2
    }

    $bad=Join-Path $fixture 'denied'
    $argsBase.ExplicitConsent=$false
    Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $bad).Status -ceq 'MigrationNotAllowed') 'Explicit consent is required.'
    $argsBase.ExplicitConsent=$true
    foreach($invalidIntent in @('',('F'*64),('0'*63))){
        $invalid=Invoke-CafeManagedMigration @argsBase -Root $bad -HomeRouteIntentSha256 $invalidIntent
        Assert-True ($invalid.Status -ceq 'InvalidHomeIntent' -and -not [IO.Directory]::Exists($bad)) 'Invalid opt-in commit binding must fail before staging.'
    }
    Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $bad -TestBuild).Status -ceq 'MigrationNotAllowed') 'Test build must never migrate.'
    $save=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $bad).Status -ceq 'MigrationNotAllowed') 'Test wrapper env must never migrate.'
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$save}
    $argsBase.SourceLauncherPath=Join-Path $repo 'cafe.bat'
    Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $bad).Status -ceq 'MigrationNotAllowed') 'A second portable source cannot take over.'
    $argsBase.SourceLauncherPath=$legacy
    $state.Eligible=$false
    Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $bad).Status -ceq 'MigrationNotAllowed') 'Internet Cafe or unpaired PC must not migrate.'
    $state.Eligible=$true
    $argsBase.PublisherKeyPath=$secret
    $argsBase.PublisherKeySha256=HashFile $secret
    Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $bad).Status -ceq 'UntrustedPublisher') 'Even a matching fingerprint cannot provision a private key.'
    $argsBase.PublisherKeyPath=$pub
    $argsBase.PublisherKeySha256='1'*64
    Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $bad).Status -ceq 'UntrustedPublisher') 'Independent key pin must match.'
    Assert-True (-not [IO.Directory]::Exists($bad)) 'Rejected setup must not create the store.'
    $argsBase.PublisherKeySha256=HashFile $pub

    $busy=Join-Path $fixture 'busy'
    $state.DenyFence=$true
    Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $busy).Status -ceq 'DeferredBusy') 'No fence, no activation.'
    Assert-True ((Get-CafeManagedCurrent -Root $busy).Status -ceq 'NoCurrent') 'Staged only when fence was denied.'
    $state.DenyFence=$false
    $state.ActiveJob=$true
    $blocked=Invoke-CafeManagedMigration @argsBase -Root $busy
    Assert-True ($blocked.Status -ceq 'DeferredBusy') ('An active job or CS2 must defer without switching; got '+$blocked.Status)
    $state.ActiveJob=$false
    Assert-True ((Get-CafeManagedLaunchSelection -Root $busy -LegacyLauncherPath $legacy -RequireManaged).Status -ceq 'ManagedUnavailable') 'Established managed bootstrap must not fall back without the marker.'
    Assert-True ($state.Started -eq 0 -and -not $state.Lease.CanWrite) 'Busy case must not start a candidate or leak the fence.'

    foreach($case in @('Wrong','Badsig','Stamp','Timeout','StartFails','PrepareFails','ChangeIdle','RestoreFails')){
        $root=Join-Path $fixture $case
        $state[$case]=$true
        if($case -ceq 'RestoreFails'){$state.StartFails=$true}
        $result=Invoke-CafeManagedMigration @argsBase -Root $root
        $expected=switch -CaseSensitive ($case){
            'PrepareFails' {'RoutePreparationFailed'}
            'ChangeIdle' {'DeferredBusy'}
            'RestoreFails' {'RestoreRequired'}
            default {'CandidateUnhealthy'}
        }
        Assert-True ($result.Status -ceq $expected) ("Expected {0} for {1}, got {2}" -f $expected,$case,$result.Status)
        $previous=Get-CafeManagedLaunchSelection -Root $root -LegacyLauncherPath $legacy
        Assert-True ($previous.Status -ceq 'Legacy' -and $previous.LauncherPath -ceq $legacy) 'Failed candidate must not change the launch route.'
        Assert-True (-not (Test-CafeManagedMigrationEnabled -Root $root)) 'Failed candidate must leave the supervisor disabled.'
        Assert-True (-not $state.Lease.CanWrite) 'Failed attempt must release the fence.'
        $state[$case]=$false
        $state.StartFails=$false
        $state.ActiveJob=$false
        Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $root).Status -ceq 'RecoveryRequired') 'Do not retry failed first switch automatically.'
    }
    Assert-True ($state.Restored -eq 8) 'Failures must restore the old host routes and agent.'

    $beforeDesktop=Get-CafeManagedLaunchSelection -Root $busy -LegacyLauncherPath $legacy
    Assert-True ($beforeDesktop.Status -ceq 'Legacy') 'Until committed, both launch links remain legacy.'
    $result=Invoke-CafeManagedMigration @argsBase -Root $busy
    Assert-True ($result.Status -ceq 'Migrated' -and $result.Version -ceq $manifest.version) ('Verified migration required: '+$result.Status)
    Assert-True (Test-CafeManagedMigrationEnabled -Root $busy) 'After commitment the supervisor is eligible.'
    Assert-True ($state.Prepared -and -not $state.Lease.CanWrite) 'Success must prepare routes and release the fence.'
    $desktop=Get-CafeManagedLaunchSelection -Root $busy -LegacyLauncherPath $legacy
    $remote=Get-CafeManagedLaunchSelection -Root $busy -LegacyLauncherPath $legacy
    Assert-True ($desktop.Status -ceq 'Managed' -and $desktop.LauncherPath -ceq $remote.LauncherPath) 'Desktop and remote resolve the same verified production BAT.'
    Assert-True ((Get-CafeManagedCurrent -Root $busy).Confirmed) 'Exact process/build health confirmed the active pair.'
    Assert-True ((Invoke-CafeManagedMigration @argsBase -Root $busy).Status -ceq 'AlreadyMigrated') 'Do not migrate a second time.'
    foreach($i in 0..2){
        $path=@($legacy,$pairing,$signIn)[$i]
        Assert-True ((HashFile $path) -ceq $original[$i]) 'Migration must preserve portable launcher, pairing, allowed actions, and sign-in preferences.'
    }
    [IO.File]::Move($legacy,($legacy+'.renamed'))
    Assert-True ((Get-CafeManagedLaunchSelection -Root $busy -LegacyLauncherPath $legacy).LauncherPath -ceq $desktop.LauncherPath) 'Renaming portable BAT must not affect the managed launcher.'
    [IO.File]::AppendAllText($desktop.LauncherPath,'# corrupted fixture')
    $damage=Get-CafeManagedLaunchSelection -Root $busy -LegacyLauncherPath $legacy
    Assert-True ($damage.Status -ceq 'ManagedUnavailable' -and -not $damage.LauncherPath) 'Corrupt managed BAT does not fall back silently.'
    [IO.File]::WriteAllText((Join-Path $busy 'publisher-key.xml'),'<not-the-pinned-key/>',$utf8)
    Assert-True (-not (Test-CafeManagedMigrationEnabled -Root $busy)) 'A changed publisher pin must disable the managed adapter.'
    Write-Output 'Managed migration tests passed (offline fixture adapters only).'
}finally{
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
       $item.Name -ceq $ticket -and $item.Parent.FullName.TrimEnd('\','/') -ieq $temp){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
    }
}
