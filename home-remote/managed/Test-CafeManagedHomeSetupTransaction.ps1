#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSetupTransaction.psm1') -PassThru -Force
$boot=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru
$commander=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -PassThru
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$fixture=Join-Path $base ('CafeHomeComposition-'+[guid]::NewGuid().ToString('N'))
$utf8=[Text.UTF8Encoding]::new($false)
function Assert-Fixture([bool]$Condition,[string]$Detail){if(-not $Condition){throw $Detail}}
function Get-Hash([string]$Path){return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function To-Route([string]$Value){return [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Value))}
$rsa=$null
try{
    [void][IO.Directory]::CreateDirectory($fixture)
    $release=Join-Path $fixture 'release'
    $bootstrap=Join-Path $fixture 'bootstrap-source'
    $keyFile=Join-Path $fixture 'publisher.xml'
    $secretFile=Join-Path $fixture 'disposable-private.xml'
    $legacy=Join-Path $fixture 'Cafe (4).bat'
    $pairing=Join-Path $fixture 'fake-pairing.json'
    [IO.File]::Copy((Join-Path $repo 'cafe.bat'),$legacy)
    [IO.File]::WriteAllText($pairing,'{"fixture":"not-real","actions":["open-cafe"]}',$utf8)
    $legacyPin=Get-Hash $legacy
    $pairingPin=Get-Hash $pairing
    $options=New-Object Security.Cryptography.CspParameters(24)
    $options.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$options)
    try{
        [IO.File]::WriteAllText($keyFile,$rsa.ToXmlString($false),$utf8)
        [IO.File]::WriteAllText($secretFile,$rsa.ToXmlString($true),$utf8)
    }catch{$rsa.Dispose();throw}
    try{
        $manifest=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $repo -OutputDirectory $release -SigningKeyPath $secretFile -PublicKeyPath $keyFile
        $null=& $boot {
            param($r,$b,$secret,$key)
            New-CafeManagedBootstrapBundle -SourceDirectory $r -OutputDirectory $b -SigningKeyPath $secret -PublicKeyPath $key
        } $repo $bootstrap $secretFile $keyFile
    }finally{[IO.File]::Delete($secretFile)}
    $publisher=Get-Hash $keyFile
    $bootstrapPin=Get-Hash (Join-Path $bootstrap 'cafe-bootstrap.manifest.json')
    $oldDesktop=$null
    $oldSignIn=To-Route 'owned legacy task action'
    $newDesktop=To-Route 'verified local Desktop route'
    $newSignIn=To-Route 'verified local SignIn route'
    foreach($case in @('NoConsent','BadLegacy','WrongBootstrap','WrongVersion','ParkFault','HealthFault','WriteFault','UnknownStop','BadApproval','PlanDrift','NoWitness','NoExclusion','DesktopFault','Success','AbsentSignIn')){
        $root=Join-Path $fixture $case
        $policy=[pscustomobject]@{Root=$root;Legacy=$legacy;LegacyPin=$legacyPin;Key=$keyFile;Pin=$publisher;
            Release=$release;Bootstrap=$bootstrap;BootstrapManifestPin=$bootstrapPin;Version=$manifest.version;HealthTimeout=8}
        if($case -ceq 'BadLegacy'){$policy.LegacyPin='0'*64}
        if($case -ceq 'WrongBootstrap'){$policy.BootstrapManifestPin='0'*64}
        if($case -ceq 'WrongVersion'){$policy.Version='2099.01.01.1'}
        $beforeSignIn=if($case -ceq 'AbsentSignIn'){$null}else{$oldSignIn}
        $context=@{Events=[Collections.Generic.List[string]]::new();Desktop=$oldDesktop;SignIn=$beforeSignIn;FailAfterWrite=$false}
        $routeAfter=if($null -ne $beforeSignIn){$newSignIn}else{$null}
        $intent=[ordered]@{
            schema=1;scope='CafeHomePostCommitRoutes';ownerSid='S-1-5-21-111-222-333-1001';version=$manifest.version
            publisherSha256=$publisher;controllerSha256=('2'*64);bootstrapManifestSha256=$bootstrapPin
            launcherSha256=$legacyPin;agentSha256=(Get-Hash (Join-Path $repo 'home-remote\HomeRemote.ps1'))
            routes=@([ordered]@{Name='Desktop';Before=$null;After=$newDesktop},[ordered]@{Name='SignIn';Before=$beforeSignIn;After=$routeAfter})
        }
        $approved=$utf8.GetBytes(($intent|ConvertTo-Json -Depth 4 -Compress))
        $sig=$rsa.SignData($approved,[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256'))
        if($case -ceq 'BadApproval'){$sig[0]=$sig[0] -bxor 1}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$intentHash=[BitConverter]::ToString($sha.ComputeHash($approved)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        $checks=@{
            ConfirmCommittedIntent={
                param($r,$s,$hash)
                $case -cne 'NoWitness' -and $hash -ceq $intentHash -and [IO.File]::Exists((Join-Path $r 'migration.json'))
            }.GetNewClosure()
            ProveExclusiveOwner={param($r,$s,$h,$f) $case -cne 'NoExclusion' -and $f.CanWrite}.GetNewClosure()
            ProveManagedSignInAuthority={$true}
        }
        $policy|Add-Member -NotePropertyMembers @{
            OwnerSid=$intent.ownerSid;Controller=$intent.controllerSha256;ApprovedIntent=$approved;ApprovalSignature=$sig;Safety=$checks
        }
        $adapter=@{
            IsEligible={param($r,$old) ($r -ieq $root -and $old -ieq $legacy)}.GetNewClosure()
            IsIdle={param($r) ($r -ieq $root)}.GetNewClosure()
            CaptureLegacy={
                param($r,$old)
                if(-not [IO.File]::Exists((Join-Path $r 'bootstrap\cafe-bootstrap.manifest.json'))){throw 'Legacy touched before bootstrap verified.'}
                $write=$null
                try{$write=[IO.FileStream]::new($old,'Open','Write','ReadWrite');throw 'Legacy launcher was not locked.'}
                catch [IO.IOException]{if(($_.Exception.HResult -band 65535) -ne 32){throw}}
                finally{if($write){$write.Dispose()}}
                $context.Events.Add('capture')
                return @{Active=$true}
            }.GetNewClosure()
            ParkLegacy={
                param($snapshot)
                $context.Events.Add('park')
                if($case -ceq 'ParkFault'){throw 'Fixture failure after parking.'}
                return $snapshot.Active
            }.GetNewClosure()
            RestoreLegacy={
                param($snapshot)
                $context.Events.Add('restore')
                return ($snapshot.Active -and $context.Desktop -ceq $oldDesktop -and $context.SignIn -ceq $beforeSignIn)
            }.GetNewClosure()
        }
        $routes=@{
            ReadRoute={param($name) $context[$name]}.GetNewClosure()
            PlanRoute={
                param($name,$before)
                if([IO.File]::Exists((Join-Path $root 'migration.json'))){throw 'A route was planned after commit.'}
                if($context.Events -cnotcontains 'health'){throw 'Route planned before check-in.'}
                if($case -ceq 'PlanDrift'){return 'ZGlmZg=='}
                return $(if($name -ceq 'Desktop'){$newDesktop}else{$newSignIn})
            }.GetNewClosure()
            CompareAndSetRoute={
                param($name,$expected,$after)
                if(-not [IO.File]::Exists((Join-Path $root 'migration.json'))){throw 'Route write before commit.'}
                if($context[$name] -cne $expected){return $false}
                $context[$name]=$after
                $context.Events.Add($name)
                $fault=($case -ceq 'WriteFault' -and $name -ceq 'SignIn') -or ($case -ceq 'DesktopFault' -and $name -ceq 'Desktop')
                if($fault -and -not $context.FailAfterWrite){
                    $context.FailAfterWrite=$true;throw 'Fixture failure after writing the startup route.'
                }
                return $true
            }.GetNewClosure()
        }
        $factory={
            param($p,$f,$check)
            if(-not $f.CanWrite -or $f.Name -ine (Join-Path $p.Root 'activity.lock')){throw 'No held real lock.'}
            # Rebind outer fixture values before creating the inner closures.
            $stubState=$context
            $stubCase=$case
            return @{
                StartCandidate={param($x) $stubState.Events.Add('start');'fixture-candidate'}.GetNewClosure()
                ReadCandidateHealth={
                    param($x,$i)
                    $stubState.Events.Add('health')
                    return @{ProcessIdentity=$i;Version=$x.Version;AgentSha256=$x.AgentSha256;Nonce=$x.Nonce;
                        CheckedIn=$stubCase -cnotin @('HealthFault','UnknownStop')}
                }.GetNewClosure()
                StopCandidate={ $stubState.Events.Add('stop');return ($stubCase -cne 'UnknownStop') }.GetNewClosure()
            }
        }.GetNewClosure()
        $r=& $mod {
            param($p,$a,$routes,$factory,$accept)
            Invoke-CafeHomeSetupAtRoot $p $a $routes $factory $accept
        } $policy $adapter $routes $factory ($case -cne 'NoConsent')
        $expected=switch -CaseSensitive($case){
            'NoConsent'{'NotApproved'} 'BadLegacy'{'VerificationFailed'} 'WrongBootstrap'{'VerificationFailed'}
            'WrongVersion'{'VerificationFailed'} 'PlanDrift'{'RoutePreparationFailed'} 'BadApproval'{'VerificationFailed'}
            {$_ -cin @('WriteFault','DesktopFault','NoWitness','NoExclusion')}{'MigratedNeedsRouteReview'} 'UnknownStop'{'RestoreRequired'}
            'Success'{'Migrated'} 'AbsentSignIn'{'Migrated'} default{'CandidateUnhealthy'}
        }
        Assert-Fixture ($r.Status -ceq $expected) ("Expected $expected in $case, got $($r.Status); events: "+($context.Events -join ','))
        if($r.Committed){
            $retained=& $mod {param($p) & $script:Finalizer {param($r) Read-HomeCommittedRouteApproval $r} $p} $root
            Assert-Fixture ($retained.Digest -ceq $intentHash -and
                [Convert]::ToBase64String($retained.Intent) -ceq [Convert]::ToBase64String($approved) -and
                [Convert]::ToBase64String($retained.Signature) -ceq [Convert]::ToBase64String($sig)) 'Controller did not recover the exact committed signed approval.'
            if($case -ceq 'Success'){
                $receipt=Join-Path $root 'home-route-approval.json'
                $original=[IO.File]::ReadAllBytes($receipt)
                $altered=$utf8.GetString($original)|ConvertFrom-Json
                $different=$approved.Clone();$different[0]=$different[0] -bxor 1
                $altered.intent=[Convert]::ToBase64String($different)
                [IO.File]::WriteAllText($receipt,($altered|ConvertTo-Json -Compress),$utf8)
                $denied=$false
                try{$null=& $mod {param($p) & $script:Finalizer {param($r) Read-HomeCommittedRouteApproval $r} $p} $root}
                catch{$denied=$_.Exception.Message -like '*differs from the committed intent*'}
                finally{[IO.File]::WriteAllBytes($receipt,$original)}
                Assert-Fixture $denied 'A modified retained approval must not authorize restart.'
            }
            $boundMarker='{"schema":2,"publisherKeySha256":"'+$publisher+'","homeRouteIntentSha256":"'+$intentHash+'"}'
            Assert-Fixture ([IO.File]::ReadAllText((Join-Path $root 'migration.json')) -ceq $boundMarker) 'Atomic Home commit did not bind the exact signed intent.'
        }
        Assert-Fixture ((Get-Hash $legacy) -ceq $legacyPin -and (Get-Hash $pairing) -ceq $pairingPin) 'Original launcher or pairing changed.'
        if($expected -ceq 'MigratedNeedsRouteReview'){
            Assert-Fixture ($r.Committed -and $context.Events -cnotcontains 'restore') 'A committed migration restarted legacy.'
            if($case -cin @('NoWitness','NoExclusion')){
                Assert-Fixture ($null -eq $context.Desktop -and $context.SignIn -ceq $beforeSignIn) 'Missing proof changed a route.'
                continue
            }
            Assert-Fixture ($context.FailAfterWrite -and $context.Desktop -ceq $newDesktop) 'Interrupted route fault was skipped.'
            if($case -ceq 'DesktopFault'){Assert-Fixture ($context.SignIn -ceq $beforeSignIn) 'Task changed after uncertain Desktop write.'}
            $retry=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeRouteFinalization.psm1') -DisableNameChecking -PassThru
            $checks.IsIdle={$true}
            $writers=@{ReadRoute=$routes.ReadRoute;CompareAndSetRoute=$routes.CompareAndSetRoute}
            foreach($attempt in 1..2){
                $done=& $retry {
                    param($p,$b,$s,$w,$g) Invoke-HomeFinalizationAtRoot $p $b $s $w $g
                } $policy $approved $sig $writers $checks
                Assert-Fixture ($done -ceq 'RoutesVerified') 'Interrupted finalization could not resume.'
            }
            Assert-Fixture (($context.Events -join ',') -ceq 'capture,park,start,health,Desktop,SignIn') 'Recovery repeated a route write.'
            continue
        }
        if($case -cin @('Success','AbsentSignIn')){
            Assert-Fixture ($r.Committed -and $context.Desktop -ceq $newDesktop -and -not [IO.File]::Exists((Join-Path $root 'setup-routes.json'))) 'Commit did not retire the verified route journal.'
            $wanted=if($case -ceq 'Success'){'capture,park,start,health,Desktop,SignIn'}else{'capture,park,start,health,Desktop'}
            Assert-Fixture (($context.Events -join ',') -ceq $wanted) 'Unexpected commit order.'
            Assert-Fixture ($context.SignIn -ceq $(if($case -ceq 'Success'){$newSignIn}else{$null})) 'Existing sign-in preference changed.'
            $pick=& $commander {param($r) Get-CafeManagedLaunchSelection -Root $r -RequireManaged} $root
            Assert-Fixture ($pick.Status -ceq 'Managed' -and $pick.Version -ceq $manifest.version) 'Managed selection is not the signed candidate.'
        }else{
            Assert-Fixture (-not $r.Committed -and $context.Desktop -ceq $oldDesktop -and $context.SignIn -ceq $beforeSignIn -and
                -not [IO.File]::Exists((Join-Path $root 'migration.json'))) 'Failed installation changed route or enabled marker.'
        }
        if($case -cin @('NoConsent','BadLegacy','WrongBootstrap','WrongVersion','BadApproval')){
            Assert-Fixture ($context.Events.Count -eq 0) 'A denied or unvalidated path touched the old worker.'
        }
        if($case -ceq 'UnknownStop'){Assert-Fixture ($context.Events -cnotcontains 'restore') 'Restarted legacy while candidate could still run.'}
        if($case -cin @('ParkFault','HealthFault','PlanDrift')){
            Assert-Fixture ($context.Events[-1] -ceq 'restore') 'Failed attempt did not restore old startup/process state.'
        }
    }
    'PASS: signed Home migration, precommit rollback, postcommit route recovery and worker exclusion gates.'
}finally{
    if($rsa){$rsa.Dispose()}
    if([IO.Directory]::Exists($fixture)){
        $item=Get-Item -LiteralPath $fixture -Force
        if($item.Parent.FullName -ine $base -or $item.Name -cnotmatch '^CafeHomeComposition-[a-f0-9]{32}$' -or
           ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing cleanup outside fixture.'}
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}

& (Join-Path $PSScriptRoot 'Test-CafeManagedHomeOwnerExclusion.ps1')
& (Join-Path $PSScriptRoot 'Test-CafeManagedHomeRouteFinalization.ps1')
