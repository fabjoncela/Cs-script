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
    $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$options)
    try{
        [IO.File]::WriteAllText($keyFile,$rsa.ToXmlString($false),$utf8)
        [IO.File]::WriteAllText($secretFile,$rsa.ToXmlString($true),$utf8)
    }finally{$rsa.Dispose()}
    try{
        $manifest=& (Join-Path $PSScriptRoot 'Release-Package.ps1') -SourceDirectory $repo -OutputDirectory $release -SigningKeyPath $secretFile -PublicKeyPath $keyFile
        $null=& $boot {
            param($r,$b,$secret,$key)
            New-CafeManagedBootstrapBundle -SourceDirectory $r -OutputDirectory $b -SigningKeyPath $secret -PublicKeyPath $key
        } $repo $bootstrap $secretFile $keyFile
    }finally{[IO.File]::Delete($secretFile)}
    $publisher=Get-Hash $keyFile
    $bootstrapPin=Get-Hash (Join-Path $bootstrap 'cafe-bootstrap.manifest.json')
    $oldDesktop=To-Route 'owned legacy shortcut'
    $oldSignIn=To-Route 'owned legacy task action'
    $newDesktop=To-Route 'verified local Desktop route'
    $newSignIn=To-Route 'verified local SignIn route'
    foreach($case in @('NoConsent','BadLegacy','WrongBootstrap','WrongVersion','ParkFault','HealthFault','WriteFault','UnknownStop','Success','AbsentSignIn')){
        $root=Join-Path $fixture $case
        $policy=[pscustomobject]@{Root=$root;Legacy=$legacy;LegacyPin=$legacyPin;Key=$keyFile;Pin=$publisher;
            Release=$release;Bootstrap=$bootstrap;BootstrapManifestPin=$bootstrapPin;Version=$manifest.version;HealthTimeout=8}
        if($case -ceq 'BadLegacy'){$policy.LegacyPin='0'*64}
        if($case -ceq 'WrongBootstrap'){$policy.BootstrapManifestPin='0'*64}
        if($case -ceq 'WrongVersion'){$policy.Version='2099.01.01.1'}
        $beforeSignIn=if($case -ceq 'AbsentSignIn'){$null}else{$oldSignIn}
        $context=@{Events=[Collections.Generic.List[string]]::new();Desktop=$oldDesktop;SignIn=$beforeSignIn;FailAfterWrite=$false}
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
                return $(if($name -ceq 'Desktop'){$newDesktop}else{$newSignIn})
            }.GetNewClosure()
            CompareAndSetRoute={
                param($name,$expected,$after)
                if($context[$name] -cne $expected){return $false}
                $context[$name]=$after
                $context.Events.Add($name)
                if($case -ceq 'WriteFault' -and $name -ceq 'SignIn' -and -not $context.FailAfterWrite){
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
            'WrongVersion'{'VerificationFailed'} 'WriteFault'{'RoutePreparationFailed'} 'UnknownStop'{'RestoreRequired'}
            'Success'{'Migrated'} 'AbsentSignIn'{'Migrated'} default{'CandidateUnhealthy'}
        }
        Assert-Fixture ($r.Status -ceq $expected) ("Expected $expected in $case, got $($r.Status); events: "+($context.Events -join ','))
        Assert-Fixture ((Get-Hash $legacy) -ceq $legacyPin -and (Get-Hash $pairing) -ceq $pairingPin) 'Original launcher or pairing changed.'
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
        if($case -cin @('NoConsent','BadLegacy','WrongBootstrap','WrongVersion')){
            Assert-Fixture ($context.Events.Count -eq 0) 'A denied or unvalidated path touched the old worker.'
        }
        if($case -ceq 'UnknownStop'){Assert-Fixture ($context.Events -cnotcontains 'restore') 'Restarted legacy while candidate could still run.'}
        if($case -cin @('ParkFault','HealthFault','WriteFault')){
            Assert-Fixture ($context.Events[-1] -ceq 'restore') 'Failed attempt did not restore old startup/process state.'
        }
    }
    'PASS: real signed release and bootstrap plus migration/route journal; consent, tamper, pinned version, launch fence, health, partial writes, safe restoration, and absent sign-in.'
}finally{
    if([IO.Directory]::Exists($fixture)){
        $item=Get-Item -LiteralPath $fixture -Force
        if($item.Parent.FullName -ine $base -or $item.Name -cnotmatch '^CafeHomeComposition-[a-f0-9]{32}$' -or
           ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing cleanup outside fixture.'}
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
