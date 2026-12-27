#Requires -Version 5.1
param([switch]$FreshProcess)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# CI invokes many fixtures in one PowerShell process. The cold-open regression
# must run before the native identity type exists, even in the combined suite.
if('CafeBootstrapIdentity' -as [type]){
    if($FreshProcess){throw 'Fresh native Settings fixture is not cold.'}
    & (Join-Path $PSHOME 'powershell.exe') -NoProfile -NonInteractive -STA -File $PSCommandPath -FreshProcess
    if($LASTEXITCODE -ne 0){throw 'Cold native Settings fixture failed in the isolated host.'}
    return
}
function Assert-True([bool]$ok,[string]$label){if(-not $ok){throw $label}}
function Assert-Rejected([scriptblock]$call,[string]$label){$denied=$false;try{$null=& $call}catch{$denied=$true};Assert-True $denied $label}
# Replicate the actual isolated STA desktop host, not just the default
# process runspace. The genuine Security cmdlet may have no Module.Path.
$pilotAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Open-CafeHomeStarterPilotSettings.ps1'),[ref]$null,[ref]$null)
$initializer=$pilotAst.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Initialize-CafeHomeStarterPilotWindowsSecurity'},$true)
if(-not $initializer){throw 'Missing actual Windows security initializer.'}
$runspace=[RunspaceFactory]::CreateRunspace()
$runspace.ApartmentState=[Threading.ApartmentState]::STA
$runspace.ThreadOptions=[Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
$power=$null
try{
    $runspace.Open()
    $power=[PowerShell]::Create();$power.Runspace=$runspace
    $null=$power.AddScript($initializer.Extent.Text,$false)
    $null=$power.Invoke()
    if($power.HadErrors){throw 'Could not import exact security initializer into isolated desktop runspace.'}
    $power.Commands.Clear()
    $null=$power.AddScript(@'
Add-Type -AssemblyName System.Windows.Forms
$b=[Windows.Forms.Button]::new()
try{
    $answer=@{Ready=$false;ShadowRejected=$false}
    $b.Add_Click({
        $answer.Ready=Initialize-CafeHomeStarterPilotWindowsSecurity
        if($answer.Ready){
            $secret=ConvertTo-SecureString 'fixture-only' -AsPlainText -Force
            try{$answer.Ready=($secret -is [Security.SecureString])}finally{$secret.Dispose()}
        }
    })
    $b.PerformClick()
    function ConvertTo-SecureString {throw 'Shadow command must never run'}
    $answer.ShadowRejected=(-not (Initialize-CafeHomeStarterPilotWindowsSecurity))
    $answer.Ready -and $answer.ShadowRejected
}finally{$b.Dispose()}
'@,$false)
    $result=@($power.Invoke())
    Assert-True (-not $power.HadErrors -and $result.Count -eq 1 -and $result[0] -is [bool] -and $result[0] -eq $true) 'Actual isolated WinForms security callback failed or accepted a shadow cmdlet.'
}finally{if($power){$power.Dispose()};$runspace.Dispose()}

$homeSource=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$h=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'pilot-agent\HomeRemote.ps1'))
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($h,[ref]$tokens,[ref]$errors)
Assert-True ($errors.Count -eq 0) 'Actual Configure entry must parse.'
$functions=@('Test-HomeManagedSafeItem','Get-HomeManagedFileDigest','Get-HomeStarterSettingsClosurePins','Open-HomeStarterSettingsClosure','Get-HomeStarterSettingsOffer')
foreach($name in $functions){
    $found=@($ast.FindAll({param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -ceq $name},$true))
    Assert-True ($found.Count -eq 1) ('Missing actual Configure helper: '+$name)
    . ([scriptblock]::Create($found[0].Extent.Text))
}
$ui=@($ast.FindAll({param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -ceq 'Show-HomeRemoteSettings'},$true))[0].Extent.Text
Assert-True ($ui.Contains('Get-HomeStarterSettingsOffer') -and $ui.Contains('Invoke-HomeStarterSettingsChoiceFromWindow') -and
    $ui.Contains('RecordsPreparedNotStarted')) 'Real Configure UI must use the verified local bridge and not claim the helper started.'
$listener=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Invoke-CafeHomeStartBroker.ps1'))
Assert-True ($listener.LastIndexOf('starter-settings.lock') -lt $listener.LastIndexOf('$now=& $readEligibility $policy') -and
    $listener.LastIndexOf('$now=& $readEligibility $policy') -lt $listener.LastIndexOf('Process]::Start($pi)')) 'Listener must hold the same Off fence through final check and fixed launch.'
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeStarterNativeSettings-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $parent $name
$prior=@{Test=$env:CAFE_LAUNCHER_TEST_MODE;Managed=$env:CAFE_MANAGED_LAUNCH;Shared=$env:CAFE_SHARED_VERIFIED_PAYLOAD}
try{
    $env:CAFE_LAUNCHER_TEST_MODE=$null;$env:CAFE_MANAGED_LAUNCH=$null;$env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
    $root=Join-Path $fixture 'HomeRemote'
    $starter=Join-Path $root 'StartBroker'
    # On this intentionally empty fixture, real Configure-side readiness may
    # only return Unavailable; it cannot enter the native profile.
    Assert-True ((Get-HomeStarterSettingsOffer) -ceq 'Unavailable') 'Missing closure must refuse before native profile access.'
    $bundle=Join-Path $starter 'Settings'
    [void][IO.Directory]::CreateDirectory((Join-Path $bundle 'broker'))
    [void][IO.Directory]::CreateDirectory((Join-Path $bundle 'managed'))
    $pins=Get-HomeStarterSettingsClosurePins
    foreach($part in $pins.Keys){
        $base=if($part.StartsWith('broker\')){$PSScriptRoot}else{Join-Path $homeSource 'managed'}
        [IO.File]::Copy((Join-Path $base ([IO.Path]::GetFileName($part))),(Join-Path $bundle $part))
    }
    & {
        $managedSource=[IO.File]::ReadAllText((Join-Path $homeSource 'managed/CafeManagedHomeStarterSettings.ps1'))
        $tokens=$null;$issues=$null
        $managedAst=[Management.Automation.Language.Parser]::ParseInput($managedSource,[ref]$tokens,[ref]$issues)
        $opener=@($managedAst.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Open-HomeStarterSettingsClosure'
        })
        Assert-True ($issues.Count -eq 0 -and $opener.Count -eq 1) 'Expected the managed-only pinned closure opener.'
        $text=$opener[0].Extent.Text.Replace("Join-Path "+'$local'+" 'CafeLauncher\HomeRemote\StartBroker\Settings'",'$bundle')
        . ([scriptblock]::Create($text))
        $fixtureLaunch=@{Verified=$false}
        function Test-CafeGitHubHomeSettingsLaunch {return $fixtureLaunch.Verified}
        $env:CAFE_MANAGED_LAUNCH='1'
        try{
            Assert-True ($null -eq (Open-HomeStarterSettingsClosure)) 'A managed marker opened the Settings closure alone.'
            Assert-True ($null -eq (Open-HomeStarterSettingsClosure -VerifiedBootGate {'true'})) 'A nonboolean Boot gate accepted historical proof.'
            $heldBoot=Open-HomeStarterSettingsClosure -VerifiedBootGate {$true}
            try{Assert-True ($heldBoot -and $heldBoot.Leases.Count -eq 10) 'Exact verified Boot gate did not open pinned historical proof closure.'}
            finally{if($heldBoot){foreach($h in $heldBoot.Leases){$h.Dispose()}}}
            $fixtureLaunch.Verified=$true
            $heldManaged=Open-HomeStarterSettingsClosure
            try{
                Assert-True ($heldManaged -and $heldManaged.Leases.Count -eq 10) 'The verified managed route cannot open the fixed Starter closure.'
                Assert-Rejected {[IO.File]::AppendAllText((Join-Path $bundle 'broker\CafeHomeStarterSettingsNative.psm1'),'tamper')} 'Managed closure did not hold its approved files.'
            }finally{if($heldManaged){foreach($h in $heldManaged.Leases){$h.Dispose()}}}
        }finally{$env:CAFE_MANAGED_LAUNCH=$null}
    }
    $closure=Open-HomeStarterSettingsClosure
    Assert-True ($closure -and $closure.Leases.Count -eq 10) 'Real Configure must open exactly the staged pinned dependencies.'
    try{
        $bad=Join-Path $bundle 'broker\CafeHomeStarterSettingsNative.psm1'
        Assert-Rejected {[IO.File]::AppendAllText($bad,'tamper')} 'Actual Configure must hold the module against replacement.'
        $module=$closure.Module
        $managedPath=Join-Path $homeSource 'managed/CafeManagedHomeStarterSettings.ps1'
        $managedSource=[IO.File]::ReadAllText($managedPath)
        $managedAst=[Management.Automation.Language.Parser]::ParseInput($managedSource,[ref]$tokens,[ref]$errors)
        $managedAuthority=@($managedAst.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Enter-CafeManagedStarterMaintenanceAuthority'
        })
        Assert-True ($errors.Count -eq 0 -and $managedAuthority.Count -eq 1) 'Expected one real Managed Home maintenance authority.'
        $statusFunctions=@()
        foreach($fn in @('Read-CafePilotRemovalFile','Invoke-CafePilotRemovalFiles','Get-CafeManagedStarterMaintenanceProbe','Get-CafeManagedStarterMaintenanceView')){
            $sourceAst=if($fn -clike '*PilotRemoval*'){$pilotAst}else{$managedAst}
            $definition=@($sourceAst.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $fn})
            Assert-True ($definition.Count -eq 1) ('Missing exact Starter status function: '+$fn)
            $statusFunctions+=$definition[0].Extent.Text
        }
        $migrationPath=Join-Path $homeSource 'managed/CafeManagedGitHubStarterLegacyFence.psm1'
        $signInAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $homeSource 'managed/CafeManagedGitHubHomeSignIn.psm1'),[ref]$null,[ref]$null)
        $consentSource=($signInAst.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Complete-CafeHistoricalStarterSetupConsent'},$true)).Extent.Text
        $reviewSource=($signInAst.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'New-CafeHistoricalStarterRetirementReview'},$true)).Extent.Text
        $firstUse=($signInAst.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-CafeManagedStarterFirstUseSettings'},$true)).Extent.Text
        Assert-True ($firstUse.IndexOf('starter-enrollment.v1') -lt $firstUse.IndexOf('Get-CafeStarterMigrationEnrollmentGate') -and $firstUse.IndexOf('Prepare exact Home Starter pilot') -lt $firstUse.IndexOf('Complete-CafeHistoricalStarterSetupConsent') -and $firstUse.IndexOf('Enable Home Starter') -lt $firstUse.LastIndexOf('Complete-CafeHistoricalStarterSetupConsent')) 'Existing active Starter or declined setup must never enter migration review.'
        & $module {
            param($starter,$homeRoot,$assert,$reject,$authoritySource,$disposableModule,$statusSources,$migrationPath,$consentSource,$reviewSource)
            foreach($definition in $statusSources){. ([scriptblock]::Create($definition))}
            $lifecyclePins=@(foreach($name in @('broker\CafeHomeStartBrokerApproval.psm1','broker\CafeHomeStarterLifecycle.psm1',
                  'broker\CafeHomeStarterNative.psm1','managed\CafeManagedCore.psm1','managed\CafeManagedBootstrapProvision.psm1')){
                @{Path=$name;Sha256=('a'*64)}
            })
            $options=New-Object Security.Cryptography.CspParameters(24)
            $options.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
            $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$options)
            $svc=@{Root=$starter;Home=$homeRoot}
            $sid='S-1-5-21-1-2-3-1001'
            $origin='https://fixture.fixture-tailnet.ts.net:9443'
            $route=Join-Path $homeRoot 'Device.json'
            $full=ConvertTo-SecureString ('p'*43) -AsPlainText -Force
            try{$saved=ConvertFrom-SecureString $full}finally{$full.Dispose()}
            $body=(@{origin=$origin;secret=$saved;launcher='C:\fixture\cafe.bat';allowed=@('open-cafe')}|ConvertTo-Json -Compress)
            [IO.File]::WriteAllText($route,$body,$script:Utf8)
            $tag=(Get-FileHash -LiteralPath $route -Algorithm SHA256).Hash.ToLowerInvariant()
            # An inert, minimal signed verifier specimen: never executable.
            $specimen=New-Object byte[] 128
            $specimen[0]=0x4d;$specimen[1]=0x5a;$specimen[0x3c]=0x40;$specimen[0x40]=0x50;$specimen[0x41]=0x45
            $exe=Join-Path $starter 'CafeHomeStartBroker.exe'
            [IO.File]::WriteAllBytes($exe,$specimen)
            $exeDigest=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
            $p=[ordered]@{schema=1;scope='CafeHomeStarterSettings';ownerSid=$sid;pairTag=$tag;origin=$origin
                version='2026.12.19.15';agentSha256=('a'*64);starterSha256=$exeDigest}
            try{
                $key=Join-Path $starter 'starter-publisher.xml'
                [IO.File]::WriteAllText($key,$rsa.ToXmlString($false),$script:Utf8)
                $pin=(Get-FileHash -LiteralPath $key -Algorithm SHA256).Hash.ToLowerInvariant()
                $proofBytes=$script:Utf8.GetBytes(($p|ConvertTo-Json -Compress))
                [IO.File]::WriteAllBytes((Join-Path $starter 'starter-settings.json'),$proofBytes)
                [IO.File]::WriteAllBytes((Join-Path $starter 'starter-settings.sig'),$rsa.SignData($proofBytes,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
                $cap=[ordered]@{schema=1;scope='CafeHomeStartBroker';action='start-home-agent';version=$p.version;sha256=$exeDigest;bytes=$specimen.Length}
                $capBytes=$script:Utf8.GetBytes(($cap|ConvertTo-Json -Compress))
                [IO.File]::WriteAllBytes((Join-Path $starter 'starter-capability.json'),$capBytes)
                [IO.File]::WriteAllBytes((Join-Path $starter 'starter-capability.sig'),$rsa.SignData($capBytes,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1))
            }finally{$rsa.Dispose()}
            # First-open regression: no previous Configure read can initialize
            # the native type for us. Exercise historic local-only authorization
            # before any Read-Artifact call in this fresh PowerShell process.
            & $assert ($null -eq ('CafeBootstrapIdentity' -as [type])) 'Fixture accidentally initialized native file identity before the first read.'
            $script:ManagedSettingsPaths=$svc
            $script:ManagedSettingsActor=@{Owner=$sid;Logon='fixture-logon';Session=7}
            function script:Get-CafeStarterSettingsPaths {return $script:ManagedSettingsPaths}
            function script:Get-CafeStarterCurrentIdentity {return $script:ManagedSettingsActor}
            function script:Test-CafeStarterDesktop([int]$Session){return ($Session -eq 7)}
            function Open-HomeStarterSettingsClosure {return @{Module=$disposableModule;Leases=@()}}
            . ([scriptblock]::Create($authoritySource))
            [IO.File]::AppendAllText($route,' ')
            $current=@{PairTag=(Get-FileHash -LiteralPath $route -Algorithm SHA256).Hash.ToLowerInvariant();Origin=$origin}
            $cold=Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64) $current
            try{
                & $assert ($cold -and $cold.Historical -and $cold.Files.Count -eq 6) 'Cold first-open could not verify historic Starter for local cleanup.'
                $view=Get-CafeManagedStarterMaintenanceView (Get-CafeManagedStarterMaintenanceProbe $cold $lifecyclePins)
                & $assert ($view.Off -and $view.Remove -and $view.Note -match 'older pairing') 'Active historical Starter did not retain its local retirement controls.'
            }
            finally{if($cold){foreach($f in $cold.Files){$f.Dispose()}}}
            [IO.File]::WriteAllText($route,$body,$script:Utf8)
            $record=Read-CafeStarterSettingsPolicy $starter $pin $sid ('a'*64)
            & $assert ($record.origin -ceq $origin -and $record.pairTag -ceq $tag) 'Signed Settings binding must verify.'
            & $reject {Read-CafeStarterSettingsPolicy $starter ('0'*64) $sid ('a'*64)} 'Wrong independent key accepted.'
            & $reject {Read-CafeStarterSettingsPolicy $starter $pin $sid ('c'*64)} 'Wrong agent digest accepted.'
            $stream=[IO.FileStream]::new($route,'Open','Read','Read')
            try{
                $secret=Open-CafeStarterSettingsPairSecret $stream $tag $origin
                try{& $assert ($secret -is [Security.SecureString] -and $secret.IsReadOnly() -and $secret.Length -eq 43) 'Direct DPAPI opener must yield only a read-only SecureString.'}
                finally{$secret.Dispose()}
                & $reject {Open-CafeStarterSettingsPairSecret $stream ('0'*64) $origin} 'Changed pair accepted.'
                & $reject {Open-CafeStarterSettingsPairSecret $stream $tag 'https://elsewhere.fixture-tailnet.ts.net'} 'Wrong approved Serve origin accepted.'
            }finally{$stream.Dispose()}
            $fence=Enter-CafeStarterSettingsFence $starter
            try{
                & $assert ($fence -is [IO.FileStream] -and $null -eq (Enter-CafeStarterSettingsFence $starter)) 'Shared native file fence did not exclude another launch.'
                & $assert ((& $script:Runtime {param($x) $x} 'fixture') -ceq 'fixture') 'Verified scoped credential dependency is loaded.'
                $localModule=Get-Module CafeHomeStartBrokerLocalConsent
                $off=& $localModule {param($r) Set-CafeStarterLocalOffBarrier $r} $starter
                & $assert ($off -ceq 'LocalOptOutRecorded' -and -not (Test-CafeStarterLocalSwitch $svc)) 'Durable Off wins independently of backend.'
            }finally{if($fence){$fence.Dispose()}}
            # Run only in this newly created disposable module/profile. Model
            # the local owner and its desktop; retain the native signed-policy,
            # file-identity, held pair and private-origin checks.
            $script:ManagedSettingsPaths=$svc
            $script:ManagedSettingsActor=@{Owner=$sid;Logon='fixture-logon';Session=7}
            function script:Get-CafeStarterSettingsPaths {return $script:ManagedSettingsPaths}
            function script:Get-CafeStarterCurrentIdentity {return $script:ManagedSettingsActor}
            function script:Test-CafeStarterDesktop([int]$Session){return ($Session -eq 7)}
            function Open-HomeStarterSettingsClosure {return @{Module=$disposableModule;Leases=@()}}
            . ([scriptblock]::Create($authoritySource))
            $authority=Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64)
            try{
                & $assert ($authority -and $authority.Files.Count -eq 4) 'Managed Settings rejected the current approved synthetic owner/pair.'
                & $reject {[IO.File]::AppendAllText($route,' ')} 'Approved pairing can be replaced while Settings acts.'
                & $reject {[IO.File]::AppendAllText((Join-Path $starter 'starter-settings.json'),' ')} 'Settings approval can be replaced while acting.'
            }finally{if($authority){foreach($f in $authority.Files){$f.Dispose()}}}
            & $assert ($null -eq (Enter-CafeManagedStarterMaintenanceAuthority $pin ('c'*64))) 'Managed Settings accepted another approved agent.'
            $script:ManagedSettingsActor.Owner='S-1-5-21-1-2-3-1002'
            & $assert ($null -eq (Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64))) 'Managed Settings accepted another owner.'
            $script:ManagedSettingsActor.Owner=$sid
            [IO.File]::AppendAllText($route,' ')
            & $assert ($null -eq (Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64))) 'Managed Settings accepted a changed pairing under authentic old approval.'
            $live=@{PairTag=(Get-FileHash -LiteralPath $route -Algorithm SHA256).Hash.ToLowerInvariant();Origin=$origin}
            $adopt=Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64) $live
            try{
                & $assert ($adopt -and $adopt.Historical -and $adopt.Files.Count -eq 6 -and $adopt.PairTag -ceq $live.PairTag) 'The genuine older Starter could not be authorized for local cleanup.'
                & $reject {[IO.File]::AppendAllText((Join-Path $starter 'starter-capability.json'),' ')} 'Historical Starter capability is not retained.'
                $probe=Get-CafeManagedStarterMaintenanceProbe $adopt $lifecyclePins
                $view=Get-CafeManagedStarterMaintenanceView $probe
                & $assert ($probe -ceq 'HistoricOffRemovalPending' -and -not $view.Off -and $view.Remove) 'Historical Off with exact helper present did not show retryable removal.'
            }finally{if($adopt){foreach($held in $adopt.Files){$held.Dispose()}}}
            $wrong=$live.Clone();$wrong.PairTag=$tag
            & $assert ($null -eq (Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64) $wrong)) 'A stale managed-launch receipt authorized cleanup.'
            $wrong=$live.Clone();$wrong.Origin='https://wrong.fixture-tailnet.ts.net'
            & $assert ($null -eq (Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64) $wrong)) 'Another managed origin authorized cleanup.'
            [IO.File]::AppendAllText($exe,'tamper')
            & $assert ($null -eq (Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64) $live)) 'Changed historical helper authorized cleanup.'
            [IO.File]::WriteAllBytes($exe,$specimen)
            [IO.File]::Delete($exe)
            $adopt=Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64) $live
            try{
                & $assert ($adopt -and $adopt.Historical) 'Historical proof was not retained after exact helper removal.'
                $kept=@('starter-publisher.xml','starter-settings.json','starter-settings.sig','starter-capability.json','starter-capability.sig','StarterOff')
                $hashes=@{};foreach($name in $kept){$hashes[$name]=(Get-FileHash -LiteralPath (Join-Path $starter $name)).Hash}
                $beforePair=(Get-FileHash -LiteralPath $route).Hash
                $probe=Get-CafeManagedStarterMaintenanceProbe $adopt $lifecyclePins
                $view=Get-CafeManagedStarterMaintenanceView $probe
                & $assert ($probe -ceq 'HistoricRemovedLocalOnly' -and -not $view.Off -and -not $view.Remove -and $view.Note -match 'removed locally' -and $view.Note -match 'not contacted') 'Reopened removed historical Settings falsely offered Off or Remove.'
                $residue=Join-Path $starter 'starter-scoped.json'
                [IO.File]::WriteAllText($residue,'inert')
                try{
                    $view=Get-CafeManagedStarterMaintenanceView (Get-CafeManagedStarterMaintenanceProbe $adopt $lifecyclePins)
                    & $assert (-not $view.Off -and $view.Remove -and [IO.File]::Exists($residue)) 'Pending residue did not retain only Remove, or probe deleted it.'
                }finally{[IO.File]::Delete($residue)}
                $ledger=Join-Path $starter 'UsedRequests';$null=[IO.Directory]::CreateDirectory($ledger)
                $receiptPath=Join-Path $ledger (('a'*64)+'.used');[IO.File]::WriteAllText($receiptPath,'consumed')
                try{
                    & $assert ((Get-CafeManagedStarterMaintenanceProbe $adopt $lifecyclePins) -ceq 'HistoricOffRemovalPending' -and [IO.File]::Exists($receiptPath)) 'Owned ledger receipt was ignored or deleted by probe.'
                }finally{[IO.File]::Delete($receiptPath)}
                $barrierPath=Join-Path $starter 'StarterOff';$savedBarrier=[IO.File]::ReadAllBytes($barrierPath)
                [IO.File]::WriteAllText($barrierPath,'not a completed Off marker')
                try{
                    $badView=Get-CafeManagedStarterMaintenanceView (Get-CafeManagedStarterMaintenanceProbe $adopt $lifecyclePins)
                    & $assert (-not $badView.Off -and -not $badView.Remove -and $badView.Note -match 'could not be verified') 'Malformed Off marker claimed completed retirement.'
                }finally{[IO.File]::WriteAllBytes($barrierPath,$savedBarrier)}
                & $assert ((Get-CafeManagedStarterMaintenanceProbe $adopt $lifecyclePins) -ceq 'HistoricRemovedLocalOnly') 'Repeated completed probe did not converge.'
                # The real signed historical authority with all six held files
                # (including current pair) now supplies the exact existing
                # local inspection to the migration receipt under a held fence.
                $migration=Import-Module $migrationPath -PassThru -DisableNameChecking
                $managed=Join-Path ([IO.Path]::GetDirectoryName($homeRoot)) 'Managed'
                $null=[IO.Directory]::CreateDirectory($managed)
                $lock=Join-Path $managed 'activity.lock';[IO.File]::WriteAllText($lock,'')
                $ctx=& $migration {param($m,$r,$o,$p) Get-CafeStarterMigrationIdentity $m $r $o $p ('b'*64)} $managed $homeRoot $sid $live.PairTag
                # Exercise the actual captured controller review closure, not
                # a separate direct probe. The signed/held borrowed Boot above
                # belongs only to this disposable fixture.
                . ([scriptblock]::Create($reviewSource))
                $read=Get-Command Read-CafePilotRemovalFile -CommandType Function
                $inspect=Get-Command Invoke-CafePilotRemovalFiles -CommandType Function
                $review=New-CafeHistoricalStarterRetirementReview {$true} $read $inspect $lifecyclePins
                & $assert ($review -is [scriptblock] -and (& $review $adopt) -ceq 'HistoricRemovedLocalOnly') 'Actual closed post-consent review did not replay exact held native inspection.'
                $wrongReview=New-CafeHistoricalStarterRetirementReview {$true} $inspect $read $lifecyclePins
                & $assert ($null -eq $wrongReview) 'Historical review accepted the wrong helper declarations.'
                $denied=New-CafeHistoricalStarterRetirementReview {$false} $read $inspect $lifecyclePins
                & $assert ((& $denied $adopt) -ceq 'ApprovalUnavailable') 'Lost held Boot gate admitted retired proof.'
                $notBool=New-CafeHistoricalStarterRetirementReview {'true'} $read $inspect $lifecyclePins
                & $assert ((& $notBool $adopt) -ceq 'ApprovalUnavailable') 'Nonboolean held Boot gate admitted retired proof.'
                $foreign=$adopt.Clone();$foreign.Historical=$false
                & $assert ((& $review $foreign) -ceq 'ApprovalUnavailable') 'Nonhistorical authority admitted retired proof.'
                [IO.File]::WriteAllText($barrierPath,'not a completed Off marker')
                try{& $assert ((& $review $adopt) -ceq 'ApprovalUnavailable') 'Actual closure accepted malformed historical Off proof.'}
                finally{[IO.File]::WriteAllBytes($barrierPath,$savedBarrier)}
                [IO.File]::WriteAllText($residue,'inert')
                try{& $assert ((& $review $adopt) -ceq 'HistoricOffRemovalPending' -and [IO.File]::Exists($residue)) 'Actual closure bypassed pending residue or removed it.'}
                finally{[IO.File]::Delete($residue)}
                $shared=[IO.FileStream]::new($lock,'Open','ReadWrite','ReadWrite')
                try{
                    $rejected=& $migration {param($c,$a,$q,$f) New-CafeStarterMigrationReceipt $c $a $true {$true} $q $f} $ctx $adopt $review $shared
                    & $assert ($rejected -ceq 'ReviewRequired' -and -not [IO.File]::Exists($ctx.File)) 'Nonexclusive fence allowed migration review.'
                }finally{$shared.Dispose()}
                $fence=[IO.FileStream]::new($lock,'Open','ReadWrite','None')
                try{
                    $approved=& $migration {param($c,$a,$q,$f) New-CafeStarterMigrationReceipt $c $a $true {$true} $q $f} $ctx $adopt $review $fence
                    & $assert ($approved -ceq 'ReviewedNotEnrolled' -and $fence.CanWrite) 'Signed historical proof path did not retain borrowed activity fence.'
                    & $assert ((& $migration {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $ctx) -ceq 'HistoricalRetiredReviewed') 'Exact signed historical review receipt did not verify.'
                }finally{$fence.Dispose()}
                # Reset only the known disposable receipt to exercise the exact
                # helper invoked after the existing single Prepare/Setup Yes.
                [IO.File]::Delete($ctx.File)
                . ([scriptblock]::Create($consentSource))
                $badContext=@{Authority=$adopt;Gate={$true};Review=$denied}
                & $assert (-not (Complete-CafeHistoricalStarterSetupConsent $migration $ctx $badContext) -and -not [IO.File]::Exists($ctx.File)) 'Lost actual historical review gate wrote migration receipt.'
                $reviewContext=@{Authority=$adopt;Gate={$true};Review=$review}
                & $assert ((Complete-CafeHistoricalStarterSetupConsent $migration $ctx $reviewContext) -and [IO.File]::Exists($ctx.File)) 'Existing setup consent did not record signed historical retirement.'
                & $assert ((& $migration {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $ctx) -ceq 'HistoricalRetiredReviewed') 'Existing setup consent receipt not usable.'
                Remove-Module $migration -Force

                foreach($name in $kept){& $assert ((Get-FileHash -LiteralPath (Join-Path $starter $name)).Hash -ceq $hashes[$name]) 'Historical proof/tombstone changed during probe.'}
                & $assert ((Get-FileHash -LiteralPath $route).Hash -ceq $beforePair) 'Historical probe changed pairing.'
            }
            finally{if($adopt){foreach($held in $adopt.Files){$held.Dispose()}}}
            [IO.File]::WriteAllText($route,$body,$script:Utf8)
            [IO.File]::WriteAllText((Join-Path $homeRoot 'UnpairPending'),'fixture',$script:Utf8)
            & $assert ($null -eq (Enter-CafeManagedStarterMaintenanceAuthority $pin ('a'*64))) 'Managed Settings acted during pending unpair.'
            [IO.File]::Delete((Join-Path $homeRoot 'UnpairPending'))
            [IO.File]::AppendAllText((Join-Path $starter 'starter-settings.json'),' ')
            & $reject {Read-CafeStarterSettingsPolicy $starter $pin $sid ('a'*64)} 'Changed signed policy byte accepted.'
        } $starter $root ${function:Assert-True} ${function:Assert-Rejected} $managedAuthority[0].Extent.Text $module (, $statusFunctions) $migrationPath $consentSource $reviewSource
    }finally{foreach($handle in $closure.Leases){$handle.Dispose()}}
    [IO.File]::AppendAllText((Join-Path $bundle 'broker\CafeHomeStarterSettingsSequence.psm1'),'# tamper')
    Assert-True ((Get-HomeStarterSettingsOffer) -ceq 'Unavailable') 'Damaged closure must not enter actual installed Settings.'
    'PASS: real Configure closure fail-closed/held bytes, disposable signed policy, DPAPI direct secret, binding drift, native Off fence, Managed Settings authority and tamper refusal. No live endpoint, UI, task or process.'
}finally{
    $env:CAFE_LAUNCHER_TEST_MODE=$prior.Test;$env:CAFE_MANAGED_LAUNCH=$prior.Managed;$env:CAFE_SHARED_VERIFIED_PAYLOAD=$prior.Shared
    $item=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($item -and $item.Parent.FullName.TrimEnd('\') -ieq $parent -and $item.Name -ceq $name -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
