#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSetup.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -DisableNameChecking
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$producer=Join-Path $PSScriptRoot 'Release-Package.ps1'
$utf8=[Text.UTF8Encoding]::new($false)
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeManagedSetupFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
[void][IO.Directory]::CreateDirectory($fixture)

function Assert-True([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function As-Bytes([string]$Text){return [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Text))}
function Write-FixtureSource([string]$Source,[bool]$Compatible) {
    $addOnDir=Join-Path $Source 'home-remote'
    [void][IO.Directory]::CreateDirectory($addOnDir)
    $bat=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
    $bat=$bat -creplace '(?m)^# CAFE_MANAGED_LAUNCH_V1\r?\n',''
    $scriptText=[IO.File]::ReadAllText((Join-Path $repo 'home-remote\HomeRemote.ps1'))
    $scriptText=$scriptText -creplace '(?m)^# CAFE_MANAGED_AGENT_V1\r?\n',''
    if($Compatible){
        $bat=$bat.Replace('# POWERSHELL_GUI',("# POWERSHELL_GUI"+[Environment]::NewLine+'# CAFE_MANAGED_LAUNCH_V1'))
        $scriptText='# CAFE_MANAGED_AGENT_V1'+[char]10+$scriptText
    }
    $agent=Join-Path $addOnDir 'HomeRemote.ps1'
    [IO.File]::WriteAllText($agent,$scriptText,$utf8)
    $digest=(Get-FileHash -LiteralPath $agent).Hash.ToLowerInvariant()
    $start=$bat.IndexOf('function Get-CafeHomeRemotePackageHash {',[StringComparison]::Ordinal)
    $pinPattern=[regex]::new("(?m)^    return '[0-9a-f]{64}'")
    $bat=$bat.Substring(0,$start)+$pinPattern.Replace($bat.Substring($start),("    return '{0}'" -f $digest),1)
    [IO.File]::WriteAllText((Join-Path $Source 'cafe.bat'),$bat,$utf8)
}
function Initialize-PendingFixture([string]$Root) {
    [void][IO.Directory]::CreateDirectory($Root)
    [IO.File]::Copy($public,(Join-Path $Root 'publisher-key.xml'))
    $prefix='cafe-home-runtime'
    $stage=@{Root=$Root;ManifestPath=(Join-Path $release ($prefix+'.manifest.json'))
        SignaturePath=(Join-Path $release ($prefix+'.manifest.sig'));PackagePath=(Join-Path $release ($prefix+'.zip'))}
    $staged=Stage-CafeManagedRelease @stage
    Assert-True ($staged.Status -ceq 'Staged') 'Fixture baseline staged.'
    $pending=Switch-CafeManagedRelease -Root $Root -Version $staged.Version -IdleCheck {$true}
    Assert-True ($pending.Status -ceq 'Activated' -and -not $pending.Confirmed) 'Fixture baseline candidate selected.'
    return $pending
}

$legacy=Join-Path $fixture 'Cafe (2).bat'
[IO.File]::Copy((Join-Path $repo 'cafe.bat'),$legacy)
$config=Join-Path $fixture 'pairing-fixture.json'
[IO.File]::WriteAllText($config,'{"launcher":"portable-fixture","allowed":["open-cafe"],"not-a-real-token":"opaque"}',$utf8)
$configHash=(Get-FileHash -LiteralPath $config).Hash
$desktop=As-Bytes 'exact previous shortcut bytes'
$signIn=As-Bytes 'exact previous sign-in task action'
$plannedDesktop=As-Bytes 'trusted local transitional desktop shim fixture'
$plannedSignin=As-Bytes 'trusted local transitional sign-in shim fixture'
$changedElsewhere=As-Bytes 'edited by owner during recovery fixture'
$values=@{Desktop=$desktop;SignIn=$signIn}
$plan=@{Desktop=$plannedDesktop;SignIn=$plannedSignin}
$control=@{Writes=0;FailSignIn=$false;CommitThenThrow=$false;Drift=$false}
$adapter=@{
    ReadRoute={param($name) return $values[$name]}.GetNewClosure()
    PlanRoute={param($name,$prior) return $plan[$name]}.GetNewClosure()
    CompareAndSetRoute={param($name,$before,$after)
        $control.Writes++
        if($values[$name] -cne $before){return $false}
        if($name -ceq 'SignIn' -and $after -ceq $plan.SignIn -and $control.FailSignIn){return $false}
        $values[$name]=$after
        if($name -ceq 'SignIn' -and $after -ceq $plan.SignIn -and $control.CommitThenThrow){throw 'Partial write fixture'}
        if($name -ceq 'SignIn' -and $after -ceq $plan.SignIn -and $control.Drift){$values.Desktop=$changedElsewhere;return $false}
        return $true
    }.GetNewClosure()
}
try{
    $options=New-Object Security.Cryptography.CspParameters(24)
    $options.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $key=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$options)
    $public=Join-Path $fixture 'fixture-pub.xml'
    $private=Join-Path $fixture 'fixture-private.xml'
    try{
        [IO.File]::WriteAllText($public,$key.ToXmlString($false),$utf8)
        [IO.File]::WriteAllText($private,$key.ToXmlString($true),$utf8)
    }finally{$key.Dispose()}
    $pin=(Get-FileHash -LiteralPath $public).Hash.ToLowerInvariant()
    $source=Join-Path $fixture 'candidate'
    Write-FixtureSource $source $true
    $release=Join-Path $fixture 'release'
    $manifest=& $producer -SourceDirectory $source -OutputDirectory $release -SigningKeyPath $private -PublicKeyPath $public
    $old=Join-Path $fixture 'source-old'
    Write-FixtureSource $old $false
    $oldRelease=Join-Path $fixture 'release-old'
    $null=& $producer -SourceDirectory $old -OutputDirectory $oldRelease -SigningKeyPath $private -PublicKeyPath $public
    $preflight=@{SourceLauncherPath=$legacy;LegacyLauncherPath=$legacy;PublisherKeyPath=$public;PublisherKeySha256=$pin
        ReleaseDirectory=$release;IsEligible={$true};ExplicitConsent=$true}
    $report=Test-CafeManagedSetupReadiness @preflight
    Assert-True ($report.Status -ceq 'ReadyToPrepare' -and $report.Version -ceq $manifest.version -and -not $report.Installed) 'Compatible signed pair passes only local preview.'
    $preflight.ReleaseDirectory=$oldRelease
    Assert-True ((Test-CafeManagedSetupReadiness @preflight).Status -ceq 'IncompatibleBaseline') 'Existing signed build without markers cannot be migrated.'
    $preflight.ReleaseDirectory=$release
    $preflight.PublisherKeySha256='0'*64
    Assert-True ((Test-CafeManagedSetupReadiness @preflight).Status -ceq 'UntrustedPublisher') 'Independent publisher key pin is mandatory.'
    $preflight.PublisherKeySha256=$pin
    $preflight.ExplicitConsent=$false
    Assert-True ((Test-CafeManagedSetupReadiness @preflight).Status -ceq 'MigrationNotAllowed') 'No consent, no setup.'
    $preflight.ExplicitConsent=$true
    Assert-True ((Test-CafeManagedSetupReadiness @preflight -TestBuild).Status -ceq 'MigrationNotAllowed') 'Test launcher cannot migrate.'
    $preflight.IsEligible={$false}
    Assert-True ((Test-CafeManagedSetupReadiness @preflight).Status -ceq 'MigrationNotAllowed') 'Internet Cafe or unpaired source cannot migrate.'
    Assert-True ($control.Writes -eq 0) 'Dry run must not write routes.'

    foreach($scenario in @('recovered','partial','midwrite','no-signin','conflict','committed')){
        $root=Join-Path $fixture $scenario
        $candidate=Initialize-PendingFixture $root
        $values.Desktop=$desktop
        $values.SignIn=$signIn
        if($scenario -ceq 'no-signin'){$values.SignIn=$null}
        $control.FailSignIn=($scenario -ceq 'partial')
        $control.CommitThenThrow=($scenario -ceq 'midwrite')
        $control.Drift=($scenario -ceq 'conflict')
        $lease=Enter-CafeManagedActivityFence -Root $root
        $journal=Join-Path $root 'setup-routes.json'
        try{
            $other=[IO.FileStream]::new((Join-Path $root 'other.lock'),[IO.FileMode]::OpenOrCreate)
            try{
                Assert-True ((Publish-CafeManagedSetupRoutes -Root $root -Candidate $candidate -Adapter $adapter -ActivityFence $other -ExplicitConsent).Equals('FenceRequired')) 'Unrelated handle must not authorize changes.'
            }finally{$other.Dispose()}
            $prepared=Publish-CafeManagedSetupRoutes -Root $root -Candidate $candidate -Adapter $adapter -ActivityFence $lease -ExplicitConsent
            if($scenario -in @('partial','midwrite')){
                Assert-True ($prepared -ceq 'Restored' -and $values.Desktop -ceq $desktop -and $values.SignIn -ceq $signIn -and -not (Test-Path -LiteralPath $journal)) 'Restore exact previous bytes even if task writer changed state before throwing.'
            }elseif($scenario -ceq 'conflict'){
                Assert-True ($prepared -ceq 'RecoveryRequired' -and $values.Desktop -ceq $changedElsewhere -and (Test-Path -LiteralPath $journal)) 'Preserve concurrent owner edit; retain recovery record.'
                Assert-True ((Repair-CafeManagedSetupRoutes -Root $root -Adapter $adapter -ActivityFence $lease) -ceq 'RecoveryRequired') 'Recovery cannot overwrite drift.'
            }else{
                Assert-True ($prepared -ceq 'Prepared' -and (Test-Path -LiteralPath $journal) -and $values.Desktop -ceq $plannedDesktop) ('Prepared transaction must retain recovery journal: '+$prepared)
                if($scenario -ceq 'no-signin'){Assert-True ($null -eq $values.SignIn) 'No existing startup consent means no sign-in route.'}
                if($scenario -ceq 'committed'){
                    $null=Confirm-CafeManagedRelease -Root $root -Version $manifest.version
                    [IO.File]::WriteAllText((Join-Path $root 'migration.json'),('{"schema":1,"publisherKeySha256":"'+$pin+'"}'),$utf8)
                    Assert-True ((Repair-CafeManagedSetupRoutes -Root $root -Adapter $adapter -ActivityFence $lease) -ceq 'Committed') 'After marker commit, cleanup retires the journal without rolling back.'
                    Assert-True ($values.Desktop -ceq $plannedDesktop -and $values.SignIn -ceq $plannedSignin) 'Committed routes retained.'
                }else{
                    Assert-True ((Repair-CafeManagedSetupRoutes -Root $root -Adapter $adapter -ActivityFence $lease) -ceq 'Restored') 'An interrupted precommit transaction restores after re-opening from disk.'
                    Assert-True ($values.Desktop -ceq $desktop -and ($values.SignIn -ceq $signIn -or ($scenario -ceq 'no-signin' -and $null -eq $values.SignIn))) 'Original routes retained.'
                }
                Assert-True (-not (Test-Path -LiteralPath $journal)) 'Successful recovery removes only the owned journal.'
            }
        }finally{$lease.Dispose()}
    }

    # Exercise the transitional decision after the transaction has prepared
    # real journal bytes. Retain the old file and activity lease, never launch it.
    $root=Join-Path $fixture 'transition'
    $pending=Initialize-PendingFixture $root
    $values.Desktop=$desktop;$values.SignIn=$signIn
    $control.FailSignIn=$false;$control.CommitThenThrow=$false;$control.Drift=$false
    $routeParams=@{Root=$root;LegacyLauncherPath=$legacy;LegacyLauncherSha256=(Get-FileHash -LiteralPath $legacy).Hash.ToLowerInvariant();
        PublisherKeySha256=$pin;IsEligible={param($store) $true}}
    Assert-True ((Get-CafeManagedHomeDesktopTransition @routeParams).Status -ceq 'RecoveryRequired') 'Without a valid journal, no legacy fallback.'
    $lease=Enter-CafeManagedActivityFence -Root $root
    try{
        Assert-True ((Publish-CafeManagedSetupRoutes -Root $root -Candidate $pending -Adapter $adapter -ActivityFence $lease -ExplicitConsent) -ceq 'Prepared') 'Transition journal not prepared.'
        $snapshots=Get-CafeManagedProvisionalSignInSnapshots -Root $root -PublisherKeySha256 $pin -ExpectedVersion $pending.Version -ActivityFence $lease
        Assert-True ($snapshots.Before -ceq $signIn -and $snapshots.After -ceq $plannedSignin) 'Prepared precommit journal does not expose its exact sign-in pair for verification.'
        Assert-True ($null -eq (Get-CafeManagedProvisionalSignInSnapshots -Root $root -PublisherKeySha256 $pin -ExpectedVersion '2099.01.01.1' -ActivityFence $lease)) 'Unapproved candidate version selected a legacy route.'
        Assert-True ((Get-CafeManagedHomeDesktopTransition @routeParams).Status -ceq 'Busy') 'Transition can race the migration fence.'
    }finally{$lease.Dispose()}
    $route=Get-CafeManagedHomeDesktopTransition @routeParams
    Assert-True ($route.Status -ceq 'LegacyReady') ('Prepared transition denied the old launcher: '+$route.Status)
    try{
        Assert-True ($route.LauncherPath -ieq $legacy -and $route.LauncherHandle.CanRead) 'Wrong legacy route.'
        Assert-True ($null -eq (Enter-CafeManagedActivityFence -Root $root)) 'A verified legacy launch lost the activity fence.'
        $writeDenied=$false
        try{$write=[IO.FileStream]::new($legacy,'Open','Write','None');$write.Dispose()}
        catch [IO.IOException]{$writeDenied=$true}
        Assert-True $writeDenied 'Legacy bytes were writable after verification.'
    }finally{$route.LauncherHandle.Dispose();$route.ActivityFence.Dispose()}
    $oldDigest=$routeParams.LegacyLauncherSha256
    $routeParams.LegacyLauncherSha256='0'*64
    Assert-True ((Get-CafeManagedHomeDesktopTransition @routeParams).Status -ceq 'RecoveryRequired') 'Unapproved legacy bytes were selected.'
    $routeParams.LegacyLauncherSha256=$oldDigest
    $marker=Join-Path $root 'migration.json'
    [IO.File]::WriteAllText($marker,'{"invalid":true}',$utf8)
    Assert-True ((Get-CafeManagedHomeDesktopTransition @routeParams).Status -ceq 'RecoveryRequired') 'Corrupt commit marker fell back to legacy.'
    [IO.File]::Delete($marker)
    $null=Confirm-CafeManagedRelease -Root $root -Version $pending.Version
    Assert-True ((Get-CafeManagedHomeDesktopTransition @routeParams).Status -ceq 'RecoveryRequired') 'Confirmed candidate without commit marker fell back to legacy.'
    [IO.File]::WriteAllText($marker,('{"schema":1,"publisherKeySha256":"'+$pin+'"}'),$utf8)
    Assert-True ((Get-CafeManagedHomeDesktopTransition @routeParams).Status -ceq 'ManagedReady') 'Committed route did not choose the managed shim.'
    $lease=Enter-CafeManagedActivityFence -Root $root
    try{
        Assert-True ((Repair-CafeManagedSetupRoutes -Root $root -Adapter $adapter -ActivityFence $lease) -ceq 'Committed') 'Committed transition did not retire the journal.'
    }finally{$lease.Dispose()}
    [IO.File]::Delete($marker)
    Assert-True ((Get-CafeManagedHomeDesktopTransition @routeParams).Status -ceq 'RecoveryRequired') 'Marker deletion after commit reopened the legacy BAT.'
    Assert-True ((Get-FileHash -LiteralPath $config).Hash -ceq $configHash) 'Pairing and action permissions fixture untouched.'
    Write-Output 'Managed Settings preflight and route recovery fixtures passed; no Windows task or shortcut changed.'
}finally{
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and $item.Name -ceq $ticket -and $item.Parent.FullName.TrimEnd('\','/') -ieq $temp -and
       ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
