#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).ProviderPath
$preflight=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeInstallPreflight.psm1') -DisableNameChecking -PassThru
$bootstrapTool=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$controllerTool=Import-Module (Join-Path $PSScriptRoot 'CafeHomeSetupControllerPackage.psm1') -DisableNameChecking -PassThru
$root=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$name='CafeHomeInputPreflightFixture-'+[guid]::NewGuid().ToString('N')
$temp=Join-Path $root $name
[void][IO.Directory]::CreateDirectory($temp)
$opts=New-Object Security.Cryptography.CspParameters(24)
$opts.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
$key=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$opts)
$utf=[Text.UTF8Encoding]::new($false)
function Hash([string]$Path){return (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant()}
function SignFixture([string]$Manifest,[string]$Signature){
    [IO.File]::WriteAllBytes($Signature,$key.SignData([IO.File]::ReadAllBytes($Manifest),[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')))
}
function Assert([bool]$Yes,[string]$Reason){if(-not $Yes){throw $Reason}}
function Deny([scriptblock]$Command,[string]$Pattern){
    try{$null=& $Command}catch{if($_.Exception.Message -like $Pattern){return};throw}
    throw ('Expected verifier refusal: '+$Pattern)
}
function Verify($plan){return (& $preflight {param($p) Test-HomeOfflineInputTuple $p} $plan)}
try{
    $public=Join-Path $temp 'fixture-public.xml'
    [IO.File]::WriteAllText($public,$key.ToXmlString($false),$utf)
    $native=& (Join-Path $PSScriptRoot 'native\Build-CafeManagedUpdateHost.ps1') -OutputDirectory (Join-Path $temp 'inert-native-build') -Fixture
    $exe=Join-Path $temp 'CafeManagedUpdateHost.exe'
    [IO.File]::Copy($native.Executable,$exe)
    $controller=Join-Path $temp 'entry'
    $controllerVersion='2000.01.01.2'
    $null=& $controllerTool {
        param($p,$k,$v,$d,$h) New-HomeSetupControllerPackageInternal -ControllerPath $p -PublisherPath $k -Version $v -OutputDirectory $d -RequiredPublisherFingerprint $h
    } $exe $public $controllerVersion $controller (Hash $public)
    $runtime=Join-Path $temp 'runtime'
    $prep=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $repo -OutputDirectory $runtime -PublicKeyPath $public -PrepareDetached
    $bootstrap=Join-Path $temp 'bootstrap'
    $null=New-CafeManagedBootstrapBundle -SourceDirectory $repo -OutputDirectory $bootstrap -PublicKeyPath $public -PrepareDetached
    $controllerMeta=Join-Path $controller 'home-setup-controller.json'
    $controllerSig=Join-Path $controller 'home-setup-controller.sig'
    $runtimeMeta=Join-Path $runtime 'cafe-home-runtime.manifest.json'
    $runtimeSig=Join-Path $runtime 'cafe-home-runtime.manifest.sig'
    $bootstrapMeta=Join-Path $bootstrap 'cafe-bootstrap.manifest.json'
    $bootstrapSig=Join-Path $bootstrap 'cafe-bootstrap.manifest.sig'
    $plan=@{ControllerDirectory=$controller;RuntimeDirectory=$runtime;BootstrapDirectory=$bootstrap;PublicKey=$public;PublisherPin=(Hash $public)
        ControllerVersion=$controllerVersion;RuntimeVersion=$prep.Version;ControllerManifestPin=(Hash $controllerMeta)
        RuntimeManifestPin=(Hash $runtimeMeta);BootstrapManifestPin=(Hash $bootstrapMeta)}
    Deny {Verify $plan} '*Unexpected signed Home artifact inventory*'
    SignFixture $controllerMeta $controllerSig
    SignFixture $runtimeMeta $runtimeSig
    SignFixture $bootstrapMeta $bootstrapSig
    $verified=Verify $plan
    Assert ($verified.Status -ceq 'ArtifactsVerifiedNotInstalled' -and -not $verified.ActivationAuthorized -and
        $verified.ControllerSha256 -ceq (Hash $exe) -and $verified.RuntimeVersion -ceq $prep.Version) 'Verified tuple lost exact component identity or asserted activation.'
    $installedHash=& $preflight {param($d,$p) Read-HomeInstalledControllerRelease $d $p} $controller $plan
    Assert ($installedHash -ceq (Hash $exe)) 'Installed read path did not bind the approved exact controller.'
    $wrong=$plan.Clone();$wrong.ControllerManifestPin='0'*64
    Deny {& $preflight {param($d,$p) Read-HomeInstalledControllerRelease $d $p} $controller $wrong} '*independent approval and signature*'
    $clean=Join-Path $temp 'clean-baseline'
    $built=& $preflight {param($d,$p) New-HomeCleanBaselineAtNewRoot $d $p} $clean $plan
    Assert ($built.Status -ceq 'CleanBaselineStaged' -and $built.Version -ceq $prep.Version -and -not $built.ActivationAuthorized) 'A fresh baseline needs a verified staged runtime, not activation.'
    foreach($p in @('current.json','migration.json','runtime','Device.json','.baseline-input')){
        Assert (-not (Test-Path -LiteralPath (Join-Path $clean $p))) ('Unexpected enrollment or transient data: '+$p)
    }
    Assert ((Hash (Join-Path $clean 'entry\CafeManagedUpdateHost.exe')) -ceq (Hash $exe)) 'Clean baseline did not carry the approved controller.'
    $versionInfo=& $preflight {param($d,$v) & $script:Core {param($r,$ver) $k=Get-CafeManagedPublicKey $r; try{ Get-CafeManagedVerifiedRelease $r $ver $k }finally{ $k.Dispose() }} $d $v} $clean $prep.Version
    Assert ($versionInfo.Version -ceq $prep.Version -and (Hash $versionInfo.AgentPath) -ceq $verified.AgentSha256) 'Clean baseline did not store the verified agent.'
    Deny {& $preflight {param($d,$p) New-HomeCleanBaselineAtNewRoot $d $p} $clean $plan} '*requires a new directory*'
    $rejected=Join-Path $temp 'rejected-clean-baseline'
    $badClean=$plan.Clone();$badClean.BootstrapManifestPin='0'*64
    Deny {& $preflight {param($d,$p) New-HomeCleanBaselineAtNewRoot $d $p} $rejected $badClean} '*Unexpected independent Home bootstrap*'
    Assert (-not (Test-Path -LiteralPath $rejected)) 'Rejected inputs published a baseline.'
    $trial=@{Root=$clean;Version=$built.Version;PublisherPin=$plan.PublisherPin;ControllerVersion=$plan.ControllerVersion;ControllerManifestPin=$plan.ControllerManifestPin;ControllerSha256=$verified.ControllerSha256;BootstrapManifestPin=$plan.BootstrapManifestPin;AgentSha256=$verified.AgentSha256;RuntimeManifestSha256=$verified.RuntimeManifestSha256}
    $homeFirstCheckInFixture=@{Launches=0;Stops=0;WrongNonce=$false}
    # Bind callbacks in the fixture scope, before crossing a module boundary.
    # A nested GetNewClosure inside the already-closed factory can capture a
    # different test's variables in a shared Windows PowerShell 5.1 runspace.
    $firstCallbacks=@{
        StartCandidate={param($c) $homeFirstCheckInFixture.Launches++;return '110-440'}.GetNewClosure()
        ReadCandidateHealth={
            param($c,$proc)
            $nonce=if($homeFirstCheckInFixture.WrongNonce){'incorrect'}else{$c.Nonce}
            return @{ProcessIdentity=$proc;Version=$c.Version;AgentSha256=$c.AgentSha256;Nonce=$nonce;CheckedIn=$true}
        }.GetNewClosure()
        StopCandidate={$homeFirstCheckInFixture.Stops++;return $true}.GetNewClosure()
    }
    $factory={
        param($r,$lease,$pin,$idle)
        if($lease.Name -ine (Join-Path $r 'activity.lock') -or -not (& $idle)){throw 'Expected exclusive clean first-launch fence.'}
        return $firstCallbacks
    }.GetNewClosure()
    $wrongController=$trial.Clone();$wrongController.ControllerManifestPin='0'*64
    $blocked=& $preflight {param($p,$f) Invoke-HomeCleanFirstLaunchAtRoot $p {return $true} $f} $wrongController $factory
    Assert ($blocked -ceq 'NeedsReview' -and $homeFirstCheckInFixture.Launches -eq 0) 'The wrong independent controller pin must block launch.'
    $notIdle=& $preflight {param($p,$f) Invoke-HomeCleanFirstLaunchAtRoot $p {return $false} $f} $trial $factory
    Assert ($notIdle -ceq 'DeferredBusy' -and $homeFirstCheckInFixture.Launches -eq 0) 'An ineligible clean seat must not start a candidate.'
    $started=& $preflight {param($p,$f) Invoke-HomeCleanFirstLaunchAtRoot $p {return $true} $f -RecordReceipt} $trial $factory
    Assert ($started -ceq 'VerifiedAwaitingEnrollment' -and $homeFirstCheckInFixture.Launches -eq 1 -and $homeFirstCheckInFixture.Stops -eq 0 -and
        -not (Test-Path -LiteralPath (Join-Path $clean 'migration.json'))) ("A verified first launch must await enrollment (state=$started, starts=$($homeFirstCheckInFixture.Launches), stops=$($homeFirstCheckInFixture.Stops)).")
    $receipt=& $preflight {param($p,$r) Read-HomeCleanLaunchReceipt $p $r} $trial $clean
    Assert ($receipt.processIdentity -ceq '110-440' -and $receipt.agentSha256 -ceq $trial.AgentSha256) 'The check-in receipt lost the exact candidate identity.'
    $wrongReceipt=$trial.Clone();$wrongReceipt.BootstrapManifestPin='0'*64
    Deny {& $preflight {param($p,$r) Read-HomeCleanLaunchReceipt $p $r} $wrongReceipt $clean} '*does not match this install*'
    $otherReceipt=Join-Path $temp 'other-receipt'
    [void][IO.Directory]::CreateDirectory($otherReceipt)
    [IO.File]::Copy((Join-Path $clean 'home-first-checkin.bin'),(Join-Path $otherReceipt 'home-first-checkin.bin'))
    $transplanted=$false
    try{$null=& $preflight {param($p,$r) Read-HomeCleanLaunchReceipt $p $r} $trial $otherReceipt}catch{$transplanted=$true}
    Assert $transplanted 'A receipt copied to a different install must be rejected.'
    $duplicate=& $preflight {param($p,$f) Invoke-HomeCleanFirstLaunchAtRoot $p {return $true} $f} $trial $factory
    Assert ($duplicate -ceq 'NeedsReview' -and $homeFirstCheckInFixture.Launches -eq 1) 'Duplicate attempt started a second process.'
    $trial.Root=Join-Path $temp 'bad-health-baseline'
    $null=& $preflight {param($d,$p) New-HomeCleanBaselineAtNewRoot $d $p} $trial.Root $plan
    $homeFirstCheckInFixture.WrongNonce=$true
    $unsuccessful=& $preflight {param($p,$f) Invoke-HomeCleanFirstLaunchAtRoot $p {return $true} $f} $trial $factory
    $pending=& $preflight {param($r) Get-CafeManagedCurrent -Root $r} $trial.Root
    Assert ($unsuccessful -ceq 'CandidateUnhealthy' -and $homeFirstCheckInFixture.Launches -eq 2 -and $homeFirstCheckInFixture.Stops -eq 1 -and
        -not $pending.Confirmed -and -not (Test-Path -LiteralPath (Join-Path $trial.Root 'migration.json'))) 'Wrong check-in must leave the candidate unenrolled and request a bounded stop.'
    $trial.Root=Join-Path $temp 'changed-after-launch'
    $null=& $preflight {param($d,$p) New-HomeCleanBaselineAtNewRoot $d $p} $trial.Root $plan
    $changedController=Join-Path $trial.Root 'entry\CafeManagedUpdateHost.exe'
    $midrunCallbacks=@{
        StartCandidate={param($c) return '110-440'}
        ReadCandidateHealth={
            param($c,$proc)
            [IO.File]::AppendAllText($changedController,'invalid replacement')
            return @{ProcessIdentity=$proc;Version=$c.Version;AgentSha256=$c.AgentSha256;Nonce=$c.Nonce;CheckedIn=$true}
        }.GetNewClosure()
        StopCandidate=$firstCallbacks.StopCandidate
    }
    $midrun={param($r,$lease,$pin,$idle) return $midrunCallbacks}.GetNewClosure()
    $afterChange=& $preflight {param($p,$f) Invoke-HomeCleanFirstLaunchAtRoot $p {return $true} $f} $trial $midrun
    $stillPending=& $preflight {param($r) Get-CafeManagedCurrent -Root $r} $trial.Root
    Assert ($afterChange -ceq 'CandidateUnhealthy' -and -not $stillPending.Confirmed -and $homeFirstCheckInFixture.Stops -eq 2) 'An otherwise valid check-in must not confirm a substituted controller.'
    $trial.Root=Join-Path $temp 'changed-bootstrap'
    $null=& $preflight {param($d,$p) New-HomeCleanBaselineAtNewRoot $d $p} $trial.Root $plan
    [IO.File]::AppendAllText((Join-Path $trial.Root 'bootstrap\CafeManagedCore.psm1'),'invalid bootstrap replacement')
    $deniedBootstrap=& $preflight {param($p,$f) Invoke-HomeCleanFirstLaunchAtRoot $p {return $true} $f} $trial $factory
    $unselected=& $preflight {param($r) Get-CafeManagedCurrent -Root $r} $trial.Root
    Assert ($deniedBootstrap -ceq 'NeedsReview' -and $unselected.Status -ceq 'NoCurrent' -and $homeFirstCheckInFixture.Launches -eq 2) 'A substituted bootstrap must not select or launch the candidate.'
    # Produce an independently signed pair with the same version and bootstrap
    # but without the new agent capability. Valid signatures are not sufficient.
    $legacySource=Join-Path $temp 'without-owner-lock'
    $null=[IO.Directory]::CreateDirectory((Join-Path $legacySource 'home-remote'))
    $legacyAgent=Join-Path $legacySource 'home-remote\HomeRemote.ps1'
    $plain=[IO.File]::ReadAllText((Join-Path $repo 'home-remote\HomeRemote.ps1'))
    $plain=[regex]::Replace($plain,'(?m)^# CAFE_HOME_OWNER_WORKER_GATE_V1\r?\n','')
    [IO.File]::WriteAllText($legacyAgent,$plain,$utf)
    $launcher=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
    $newHash=Hash $legacyAgent
    $realHash=Hash (Join-Path $repo 'home-remote\HomeRemote.ps1')
    Assert ($launcher.Contains($realHash) -and $realHash -cne $newHash) 'Legacy signed fixture did not change the exact agent bytes.'
    [IO.File]::WriteAllText((Join-Path $legacySource 'cafe.bat'),$launcher.Replace($realHash,$newHash),$utf)
    $oldDir=Join-Path $temp 'older-runtime'
    $null=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $legacySource -OutputDirectory $oldDir -PublicKeyPath $public -PrepareDetached
    $oldMeta=Join-Path $oldDir 'cafe-home-runtime.manifest.json'
    SignFixture $oldMeta (Join-Path $oldDir 'cafe-home-runtime.manifest.sig')
    $wrong=$plan.Clone()
    $wrong.RuntimeDirectory=$oldDir
    $wrong.RuntimeManifestPin=Hash $oldMeta
    Deny {Verify $wrong} '*does not support the per-owner worker lock*'
    $wrong=$plan.Clone();$wrong.RuntimeManifestPin='0'*64
    Deny {Verify $wrong} '*independent Home runtime manifest*'
    $wrong=$plan.Clone();$wrong.ControllerVersion='2000.01.01.3'
    Deny {Verify $wrong} '*exact Home controller manifest*'
    $stageArgs=@{
        ControllerDirectory=$controller;RuntimeDirectory=$runtime;BootstrapDirectory=$bootstrap
        IndependentlyVerifiedPublicXml=$public;ControllerVersion=$controllerVersion;RuntimeVersion=$prep.Version
        IndependentControllerManifestSha256=$plan.ControllerManifestPin
        IndependentRuntimeManifestSha256=$plan.RuntimeManifestPin
        IndependentBootstrapManifestSha256=$plan.BootstrapManifestPin
    }
    $notLaunched=Start-CafeManagedHomeBaseline -IndependentInputs $stageArgs
    Assert ($notLaunched -ceq 'NotApproved') 'First launch without explicit local consent must be inert.'
    $notApproved=Initialize-CafeManagedHomeBaseline @stageArgs
    Assert ($notApproved.Status -ceq 'NotApproved' -and -not $notApproved.ActivationAuthorized) 'A staging call without explicit local consent must not reach Windows profile or artifact checks.'
    Deny {& $preflight {param($d,$p) New-HomeCleanBaselineAtNewRoot $d $p -FixedInstallerRoot} (Join-Path $temp 'wrong-fixed-root') $plan} '*Expected only the fixed per-user Managed path*'
    $signedExe=Join-Path $controller 'CafeManagedUpdateHost.exe'
    [IO.File]::AppendAllText($signedExe,'tamper')
    Deny {Verify $plan} '*Home controller bytes do not match*'
    Deny {& $preflight {param($d,$p) Read-HomeInstalledControllerRelease $d $p} $controller $plan} '*Home controller bytes do not match*'
    [IO.File]::Copy($exe,$signedExe,$true)
    $runtimeZip=Join-Path $runtime 'cafe-home-runtime.zip'
    $zip=[IO.File]::ReadAllBytes($runtimeZip)
    [IO.File]::AppendAllText($runtimeZip,'tamper')
    Deny {Verify $plan} '*Managed package hash mismatch*'
    [IO.File]::WriteAllBytes($runtimeZip,$zip)
    $wrong=$plan.Clone()
    $shared=Join-Path $temp 'shared-bootstrap'
    $null=New-CafeManagedBootstrapBundle -SourceDirectory $repo -OutputDirectory $shared -PublicKeyPath $public -SharedEntry -PrepareDetached
    $sharedMeta=Join-Path $shared 'cafe-bootstrap.manifest.json'
    SignFixture $sharedMeta (Join-Path $shared 'cafe-bootstrap.manifest.sig')
    $wrong.BootstrapDirectory=$shared;$wrong.BootstrapManifestPin=Hash $sharedMeta
    Deny {Verify $wrong} '*shared-entry are not accepted*'
    $moduleFile=Join-Path $bootstrap 'CafeManagedCore.psm1'
    [IO.File]::AppendAllText($moduleFile,'# signed different Core'+[char]10,$utf)
    $value=Get-Content -LiteralPath $bootstrapMeta -Raw -Encoding UTF8|ConvertFrom-Json
    $row=@($value.files|Where-Object {$_.name -ceq 'CafeManagedCore.psm1'})[0]
    $row.sha256=Hash $moduleFile;$row.bytes=(Get-Item -LiteralPath $moduleFile).Length
    [IO.File]::WriteAllText($bootstrapMeta,($value|ConvertTo-Json -Depth 5 -Compress),$utf)
    SignFixture $bootstrapMeta $bootstrapSig
    $wrong=$plan.Clone();$wrong.BootstrapManifestPin=Hash $bootstrapMeta
    Deny {Verify $wrong} '*Shared runtime bootstrap pin mismatch*'
    Deny {Test-CafeManagedHomeInstallInputs -ControllerDirectory $controller -RuntimeDirectory $runtime -BootstrapDirectory $bootstrap -IndependentlyVerifiedPublicXml $public -ControllerVersion $controllerVersion -RuntimeVersion $prep.Version -IndependentControllerManifestSha256 $plan.ControllerManifestPin -IndependentRuntimeManifestSha256 $plan.RuntimeManifestPin -IndependentBootstrapManifestSha256 $plan.BootstrapManifestPin} '*independent Home publisher did not match*'
    'PASS: pinned controller/runtime/bootstrap tuple, scope and versions, unsigned/tampered rejection, mixed signed Home pair rejection. No executable, installer, user state or endpoint used.'
}finally{
    $key.Dispose()
    if([IO.Path]::GetFullPath($temp) -ceq (Join-Path $root $name) -and [IO.Directory]::Exists($temp) -and
        -not ([IO.File]::GetAttributes($temp) -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $temp -Recurse -Force
    }
}
