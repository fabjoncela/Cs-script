#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$finish=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeRouteFinalization.psm1') -DisableNameChecking -PassThru
$boot=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeOwnerExclusion.psm1') -DisableNameChecking
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafePostCommitFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $ticket
[void][IO.Directory]::CreateDirectory($fixture)
$utf8=[Text.UTF8Encoding]::new($false)
function Assert([bool]$Pass,[string]$Message){if(-not $Pass){throw $Message}}
function Pin([string]$Path){return (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant()}
function Route([string]$Value){return [Convert]::ToBase64String($utf8.GetBytes($Value))}
function Make-Approval($Data){
    $bytes=$utf8.GetBytes(($Data|ConvertTo-Json -Depth 4 -Compress))
    $signature=$rsa.SignData($bytes,[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256'))
    return @{Bytes=$bytes;Signature=$signature}
}
function Run-Fixture($Approval){
    return (& $finish {
        param($policy,$bytes,$sig,$routes,$guards)
        Invoke-HomeFinalizationAtRoot $policy $bytes $sig $routes $guards
    } $policy $Approval.Bytes $Approval.Signature $routes $guards)
}
$options=New-Object Security.Cryptography.CspParameters(24)
$options.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
$rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$options)
try{
    $public=Join-Path $fixture 'fixture-public.xml'
    $private=Join-Path $fixture 'ephemeral-fixture-private.xml'
    $release=Join-Path $fixture 'release'
    $bootstrap=Join-Path $fixture 'bootstrap'
    $root=Join-Path $fixture 'Managed'
    $null=New-Item -ItemType Directory -Path $root
    [IO.File]::WriteAllText($public,$rsa.ToXmlString($false),$utf8)
    [IO.File]::WriteAllText($private,$rsa.ToXmlString($true),$utf8)
    try{
        $out=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $repo -OutputDirectory $release -SigningKeyPath $private -PublicKeyPath $public
        $null=& $boot {
            param($r,$b,$private,$public)
            New-CafeManagedBootstrapBundle -SourceDirectory $r -OutputDirectory $b -SigningKeyPath $private -PublicKeyPath $public
        } $repo $bootstrap $private $public
    }finally{[IO.File]::Delete($private)}
    Copy-Item -LiteralPath $public -Destination (Join-Path $root 'publisher-key.xml')
    $releasePrefix=Join-Path $release 'cafe-home-runtime'
    $staged=Stage-CafeManagedRelease -Root $root -ManifestPath ($releasePrefix+'.manifest.json') -SignaturePath ($releasePrefix+'.manifest.sig') -PackagePath ($releasePrefix+'.zip')
    Assert ($staged.Status -ceq 'Staged') 'Fixture stage failed.'
    $pending=Switch-CafeManagedRelease -Root $root -Version $staged.Version -IdleCheck {$true}
    Assert ($pending.Status -ceq 'Activated') 'Fixture activate failed.'
    $publisher=Pin $public
    $provisioned=& $boot {
        param($r,$b,$p)
        Install-CafeBootstrapAtRoot $r $b $p
    } $root $bootstrap $publisher
    Assert ($provisioned.Status -ceq 'Provisioned') 'Fixture bootstrap installation failed.'
    $policy=@{Root=$root;OwnerSid='S-1-5-21-111-222-333-1001';Pin=$publisher;Controller=('2'*64);Version=$staged.Version}
    $oldSignIn=Route 'exact original sign-in fixture'
    $newSignIn=Route 'fixed managed sign-in fixture'
    $desktop=Route 'fixed reserved desktop fixture'
    $approvalData=[ordered]@{
        schema=1;scope='CafeHomePostCommitRoutes';ownerSid=$policy.OwnerSid;version=$staged.Version
        publisherSha256=$publisher;controllerSha256=$policy.Controller
        bootstrapManifestSha256=(Pin (Join-Path $bootstrap 'cafe-bootstrap.manifest.json'))
        launcherSha256=(Pin $pending.LauncherPath);agentSha256=(Pin $pending.AgentPath)
        routes=@([ordered]@{Name='Desktop';Before=$null;After=$desktop},[ordered]@{Name='SignIn';Before=$oldSignIn;After=$newSignIn})
    }
    $valid=Make-Approval $approvalData
    $state=@{Desktop=$null;SignIn=$oldSignIn;Writes=[Collections.Generic.List[string]]::new();Reads=0;Idle=$true
        Authority=$true;Exclusive=$true;Authentic=$true;ExpectedIntent=$null;ThrowAfter=$null}
    $guards=@{
        ConfirmCommittedIntent={param($r,$s,$h) $state.Authentic -and $state.ExpectedIntent -ceq $h -and $s -ceq $policy.OwnerSid}.GetNewClosure()
        IsIdle={param($r,$s,$h) $state.Idle}.GetNewClosure()
        ProveExclusiveOwner={param($r,$s,$h) $state.Exclusive}.GetNewClosure()
        ProveManagedSignInAuthority={param($r,$s,$h) $state.Authority}.GetNewClosure()
    }
    $state.ExpectedIntent=& $finish {param($b) & $script:Core {param($b) Get-CafeManagedSHA $b} $b} $valid.Bytes
    $routes=@{
        ReadRoute={param($name) ++$state.Reads;return $state[$name]}.GetNewClosure()
        CompareAndSetRoute={
            param($name,$before,$after)
            if($state[$name] -cne $before){return $false}
            $state[$name]=$after
            $state.Writes.Add($name)
            if($name -ceq $state.ThrowAfter){throw 'Fixture fault after CAS'}
            return $true
        }.GetNewClosure()
    }
    $marker=Join-Path $root 'migration.json'
    $witness=Join-Path $root 'home-prepared-routes.bin'
    function New-FixturePreparedWitness([string]$Hash) {
        & $finish {
            param($p,$h)
            $locked=Enter-CafeManagedActivityFence -Root $p.Root
            if(!$locked){throw 'Fixture witness needs the real activity fence.'}
            try{Write-HomePreparedRouteWitness $p $h $locked}finally{$locked.Dispose()}
        } $policy $Hash
    }
    Assert ((Run-Fixture $valid) -ceq 'NotCommitted' -and $state.Reads -eq 0 -and $state.Writes.Count -eq 0) 'Precommit may not inspect or change any route.'
    [IO.File]::WriteAllText($marker,('{"schema":1,"publisherKeySha256":"'+$publisher+'"}'),$utf8)
    Assert ((Run-Fixture $valid) -ne 'RoutesVerified' -and $state.Writes.Count -eq 0) 'Pending signed candidate is not confirmed.'
    [IO.File]::Delete($marker)
    New-FixturePreparedWitness $state.ExpectedIntent
    [IO.File]::WriteAllText($marker,('{"schema":1,"publisherKeySha256":"'+$publisher+'"}'),$utf8)
    $confirmed=Confirm-CafeManagedRelease -Root $root -Version $staged.Version
    Assert ($confirmed.Status -ceq 'Confirmed') 'Fixture confirmation failed.'
    Assert ((Run-Fixture $valid) -ceq 'NotAuthorized' -and $state.Reads -eq 0 -and $state.Writes.Count -eq 0) 'A legacy publisher-only marker must never authorize recovery.'
    $markerPrefix='{"schema":2,"publisherKeySha256":"'+$publisher+'","homeRouteIntentSha256":"'
    [IO.File]::WriteAllText($marker,($markerPrefix+('0'*64)+'"}'),$utf8)
    Assert ((Run-Fixture $valid) -ceq 'NotAuthorized' -and $state.Reads -eq 0 -and $state.Writes.Count -eq 0) 'A different committed intent must be rejected even if the other local proofs accept.'
    [IO.File]::WriteAllText($marker,($markerPrefix+$state.ExpectedIntent+'"}'),$utf8)
    $state.Authentic=$false
    $witnessBytes=[IO.File]::ReadAllBytes($witness)
    [IO.File]::Delete($witness)
    Assert ((Run-Fixture $valid) -ceq 'NotAuthorized' -and $state.Reads -eq 0 -and $state.Writes.Count -eq 0) 'A marker and acceptance callbacks alone cannot replace the durable prepared witness.'
    $altered=$witnessBytes.Clone()
    $altered[($altered.Length-1)]=$altered[($altered.Length-1)] -bxor 1
    [IO.File]::WriteAllBytes($witness,$altered)
    Assert ((Run-Fixture $valid) -ceq 'NotAuthorized' -and $state.Writes.Count -eq 0) 'Altered local receipt authorized route recovery.'
    [IO.File]::WriteAllBytes($witness,$witnessBytes)
    $result=Run-Fixture $valid
    Assert ($result -ceq 'NotAuthorized' -and $state.Writes.Count -eq 0) ("A marker and signed release are not proof of this exact committed intent: "+$result)
    $state.Authentic=$true
    $state.Authority=$false
    Assert ((Run-Fixture $valid) -ceq 'SignInNotProven' -and $state.Writes.Count -eq 0) 'Do not prepare a partial route before managed sign-in is proven.'
    $state.Authority=$true
    $state.Exclusive=$false
    Assert ((Run-Fixture $valid) -ceq 'Deferred' -and $state.Writes.Count -eq 0) 'Ambiguous worker origin must defer.'
    $state.Exclusive=$true
    $state.Idle=$false
    Assert ((Run-Fixture $valid) -ceq 'Deferred' -and $state.Writes.Count -eq 0) 'Busy job/session must defer.'
    $state.Idle=$true
    $state.SignIn=Route 'unrelated task modified concurrently'
    Assert ((Run-Fixture $valid) -ceq 'RouteConflict' -and $state.Writes.Count -eq 0 -and $null -eq $state.Desktop) 'Foreign route must not cause another route write.'
    $state.SignIn=$oldSignIn
    $state.ThrowAfter='Desktop'
    Assert ((Run-Fixture $valid) -ceq 'NeedsReview' -and $state.Writes.Count -eq 1 -and $state.Desktop -ceq $desktop -and $state.SignIn -ceq $oldSignIn) 'Uncertain Desktop result must stop before SignIn, not undo exact new route.'
    $state.ThrowAfter='SignIn'
    Assert ((Run-Fixture $valid) -ceq 'NeedsReview' -and $state.Writes.Count -eq 2 -and $state.SignIn -ceq $newSignIn) 'Uncertain sign-in result must not rerun CAS in same attempt.'
    $state.ThrowAfter=$null
    Assert ((Run-Fixture $valid) -ceq 'RoutesVerified' -and ($state.Writes -join ',') -ceq 'Desktop,SignIn') 'Exact readback after interruption should not repeat route writes.'

    $state.Desktop=$null;$state.SignIn=$null;$state.Authority=$false;$state.Writes.Clear()
    $approvalData.routes[1].Before=$null;$approvalData.routes[1].After=$null
    $noSignIn=Make-Approval $approvalData
    $state.ExpectedIntent=& $finish {param($b) & $script:Core {param($b) Get-CafeManagedSHA $b} $b} $noSignIn.Bytes
    Assert ((Run-Fixture $noSignIn) -ceq 'NotAuthorized' -and $state.Writes.Count -eq 0) 'A second validly signed intent for the same owner and release must not borrow the first commit.'
    # A second disposable commit fixture for the task-absent scenarios.
    [IO.File]::Delete($marker)
    [IO.File]::Delete($witness)
    New-FixturePreparedWitness $state.ExpectedIntent
    [IO.File]::WriteAllText($marker,($markerPrefix+$state.ExpectedIntent+'"}'),$utf8)
    Assert ((Run-Fixture $noSignIn) -ceq 'RoutesVerified' -and ($state.Writes -join ',') -ceq 'Desktop' -and $null -eq $state.SignIn) 'Absent sign-in consent must remain absent.'
    $state.Writes.Clear()
    $state.Desktop=$null
    # Exercise the actual finalizer's gate callback contract; OS identities
    # remain simulated and the authenticated intent is the fixture's signature.
    $now=[DateTime]::UtcNow
    $fakeLogon='S-1-5-5-110-220'
    $fakeBoot=$now.AddMinutes(-2).Ticks
    $old=[pscustomobject]@{ownerSid=$policy.OwnerSid;sessionId=3;logonSid=$fakeLogon;bootUtcTicks=$fakeBoot;pid=765;startUtcTicks=$now.AddSeconds(-90).Ticks}
    $current=[pscustomobject]@{ownerSid=$policy.OwnerSid;sessionId=3;logonSid=$fakeLogon;bootUtcTicks=$fakeBoot;pid=876;startUtcTicks=$now.AddSeconds(-5).Ticks}
    $exclusivePolicy=[pscustomobject]@{root=$root;ownerSid=$policy.OwnerSid;intentSha256=$state.ExpectedIntent
        intentIssuedUtcTicks=$now.AddSeconds(-15).Ticks;intentExpiresUtcTicks=$now.AddMinutes(1).Ticks
        sessionId=3;logonSid=$fakeLogon;bootUtcTicks=$fakeBoot;legacyWorker=$old;managedWorker=$current}
    $mockCensus={
        param($r,$s,$digest,$challenge)
        $ownerLogons=@([pscustomobject]@{ownerSid=$s;sessionId=3;logonSid=$fakeLogon;bootUtcTicks=$fakeBoot})
        if(-not $state.Exclusive){$ownerLogons+=@([pscustomobject]@{ownerSid=$s;sessionId=4;logonSid='S-1-5-5-11-22';bootUtcTicks=$fakeBoot})}
        return [pscustomobject]@{schema=1;scope='CafeHomeOwnerExclusion';nonce=$challenge;intentSha256=$digest;ownerSid=$s
            observedUtcTicks=[DateTime]::UtcNow.Ticks;sessionCensusComplete=$true;workerCensusComplete=$true
            ownerLogons=$ownerLogons;managedWorkers=@($current);managedWorkerHoldsSessionGate=$true
            legacyExit=[pscustomobject]@{worker=$old;exitObservedUtcTicks=$now.AddSeconds(-8).Ticks
                graceful=$true;exactProcessHandleExited=$true;canReenterOtherSession=$false}}
    }.GetNewClosure()
    $guards.ProveExclusiveOwner=New-CafeManagedHomeOwnerExclusionGate -AuthenticatedPolicy $exclusivePolicy -ObserveNativeEvidence $mockCensus
    $state.Exclusive=$false
    Assert ((Run-Fixture $noSignIn) -ceq 'Deferred' -and $state.Writes.Count -eq 0) 'Live sequencer must not mutate for modeled competing owner sessions.'
    $state.Exclusive=$true
    Assert ((Run-Fixture $noSignIn) -ceq 'RoutesVerified' -and ($state.Writes -join ',') -ceq 'Desktop') 'Sequencer accepts an independently authorized single-owner fixture inside its own file fence.'
    $state.Writes.Clear();$state.Desktop=$null
    $changedSignature=$noSignIn.Signature.Clone()
    $changedSignature[0]=$changedSignature[0] -bxor 1
    Assert ((Run-Fixture @{Bytes=$noSignIn.Bytes;Signature=$changedSignature}) -ne 'RoutesVerified' -and $state.Writes.Count -eq 0) 'Invalid detached approval cannot reach route writes.'
    $approvalData.ownerSid='S-1-5-21-111-222-333-1000'
    $wrongOwner=Make-Approval $approvalData
    Assert ((Run-Fixture $wrongOwner) -ne 'RoutesVerified' -and $state.Writes.Count -eq 0) 'Authenticated intent for another owner still cannot write.'
    $approvalData.ownerSid=$policy.OwnerSid
    $approvalData.bootstrapManifestSha256='9'*64
    $wrongBootstrap=Make-Approval $approvalData
    $state.ExpectedIntent=& $finish {param($b) & $script:Core {param($b) Get-CafeManagedSHA $b} $b} $wrongBootstrap.Bytes
    Assert ((Run-Fixture $wrongBootstrap) -ceq 'NotAuthorized' -and $state.Writes.Count -eq 0) 'The commit receipt cannot authorize a different bootstrap identity.'
    Write-Host 'Gated postcommit sequencing passed using real signed artifacts and disposable mock routes; no Windows tasks or shortcuts used.'
}finally{
    $rsa.Dispose()
    if([IO.Path]::GetFullPath($fixture) -ceq (Join-Path $temp $ticket) -and [IO.Directory]::Exists($fixture)){
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
}
