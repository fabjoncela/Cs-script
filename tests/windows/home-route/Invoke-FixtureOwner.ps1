#Requires -Version 5.1
param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$FixtureUser,[Parameter(Mandatory)][string]$FixtureSid)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert([bool]$Okay,[string]$Message){if(-not $Okay){throw $Message}}
$public=[IO.Path]::GetFullPath($env:PUBLIC).TrimEnd('\')
$Root=[IO.Path]::GetFullPath($Root)
$taskName=[IO.Path]::GetFileName($Root)
$family=[regex]::Match($taskName,'\ACafeNativeRouteFixture-([a-f0-9]{32})\z')
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$self=[Diagnostics.Process]::GetCurrentProcess()
try{
    if(-not $family.Success -or $Root -cne ($public+'\'+$taskName) -or
       $FixtureUser -cne ('CafeNt'+$family.Groups[1].Value.Substring(0,12)) -or
       $id.User.Value -cne $FixtureSid -or ($id.Name -split '\\')[-1] -ine $FixtureUser -or $id.IsSystem -or
       ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        throw 'Not the synthetic non-admin fixture owner.'
    }
    $processSession=$self.SessionId
}finally{$self.Dispose();$id.Dispose()}
$data=Join-Path $Root 'data'
$report=[ordered]@{ Stage='Profile'; Reason=''; HResult=0; SignInSetupHResult=0; SignInSetupReason=''; SignInShape=$null; OriginalTaskExactWhenRejected=$false; SignInTaskCreated=$false; SignInTaskEligible=$false; DesktopRebound=$false; SignInRebound=$false
    NativeOwnerNonAdmin=$true; NonzeroSession=($processSession -ne 0); InteractiveWindowStation=[Environment]::UserInteractive
    OptionsUnchanged=$false; PairingPlaceholderUnchanged=$false; AmbiguousOwnerWritesNothing=$false; Idempotent=$false }
$rsa=$null
$utf8=[Text.UTF8Encoding]::new($false)
function Pin([string]$Path){return (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant()}
function Save-Exact([string]$Path,[byte[]]$Bytes){
    $out=[IO.FileStream]::new($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
    try{$out.Write($Bytes,0,$Bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
}
try{
    if(-not [Environment]::UserInteractive -or $processSession -eq 0){
        $report.Reason='Hosted alternate-credential fixture did not have an interactive window station.'
        exit 0
    }
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    Assert ($profile -and [IO.Path]::GetFileName($profile) -ieq $FixtureUser -and
        $local -and $local.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase) -and
        $desktop -and $desktop.StartsWith($profile+'\',[StringComparison]::OrdinalIgnoreCase)) 'Windows did not load the exact disposable local profile.'
    # Some hosted runners pass their original environment block to a
    # secondary process. Use only the already verified fixture known folder.
    $env:LOCALAPPDATA=$local
    $managed=Join-Path $local 'CafeLauncher\Managed'
    $entry=Join-Path $managed 'entry'
    $link=Join-Path $desktop 'Cafe.lnk'
    $oldLink=Join-Path $desktop 'Original Cafe.lnk'
    Assert (-not (Test-Path -LiteralPath $managed) -and -not (Test-Path -LiteralPath $link) -and -not (Test-Path -LiteralPath $oldLink)) 'Synthetic profile is not pristine.'
    $null=New-Item -ItemType Directory -Path $desktop,$entry -Force
    Save-Exact $oldLink ($utf8.GetBytes('inert original shortcut placeholder'))
    $oldLinkHash=Pin $oldLink
    $pair=Join-Path (Split-Path -Parent $managed) 'FixturePairingOnly.json'
    Save-Exact $pair ($utf8.GetBytes('{"onlyFixture":true,"allowed":["open-cafe"]}'))
    $pairHash=Pin $pair
    $target=Join-Path $entry 'CafeManagedUpdateHost.exe'
    $inertSource=Join-Path $managed 'Inert.cs'
    Save-Exact $inertSource ($utf8.GetBytes('internal static class Inert { static int Main() { return 89; } }'))
    $csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /warnaserror /target:winexe "/out:$target" $inertSource
    Assert ($LASTEXITCODE -eq 0) 'Could not build inert controller bytes (never invoked).'
    $controller=Pin $target

    $source=Split-Path -Parent $PSCommandPath
    $modules=Join-Path $source 'home-remote\managed'
    $final=Import-Module (Join-Path $modules 'CafeManagedHomeRouteFinalization.psm1') -DisableNameChecking -PassThru
    $sign=Import-Module (Join-Path $modules 'CafeManagedHomeSignInTaskRoute.psm1') -DisableNameChecking -PassThru
    $boot=Import-Module (Join-Path $modules 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
    Import-Module (Join-Path $modules 'CafeManagedCore.psm1') -DisableNameChecking
    Import-Module (Join-Path $modules 'CafeManagedHomeDesktopShortcutRoute.psm1') -DisableNameChecking

    $report.Stage='TaskPreflight'
    # No change to production code: this test's isolated module instance
    # can only use its exact generated fixture task name.
    & $sign {param($n) $script:TaskName=$n; $script:Path='\'+$n} $taskName
    $legacyArgs='-NoProfile -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('exit 89'))
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$oldArgumentPin=[BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($legacyArgs))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    $signin=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $FixtureSid -ApprovedLegacyArgumentsSha256 $oldArgumentPin -AuthenticatedControllerSha256 $controller -ExplicitConsent
    $desk=New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid $FixtureSid -AuthenticatedControllerSha256 $controller -ExplicitConsent
    $signBefore=$null
    $signAfter=$null
    $oldNativeXml=$null
    $oldNativeSecurity=$null
    try{
        $service=New-Object -ComObject 'Schedule.Service'
        $service.Connect()
        $folder=$service.GetFolder('\')
        $def=$service.NewTask(0)
        $def.RegistrationInfo.Description='Disposable owned fixture. Inert interactive logon action.'
        $idName=$env:COMPUTERNAME+'\'+$FixtureUser
        $def.Principal.UserId=$idName
        $def.Principal.LogonType=3
        $def.Principal.RunLevel=0
        $def.Principal.Id='FixtureOwner'
        $def.Actions.Context='FixtureOwner'
        $def.Settings.Enabled=$true
        $def.Settings.AllowDemandStart=$false
        $def.Settings.Hidden=$true
        $def.Settings.ExecutionTimeLimit='PT5M'
        $def.Settings.DisallowStartIfOnBatteries=$false
        $def.Settings.StopIfGoingOnBatteries=$false
        $def.Settings.MultipleInstances=2
        $trigger=$def.Triggers.Create(9)
        $trigger.UserId=$idName
        $action=$def.Actions.Create(0)
        $action.Path=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $action.Arguments=$legacyArgs
        $registered=$folder.RegisterTaskDefinition($taskName,$def,2,$idName,$null,3,$null)
        $report.SignInTaskCreated=$true
        Assert ($registered.Path -ceq ('\'+$taskName) -and $registered.Enabled -and [int]$registered.State -eq 3) 'Synthetic task is not exact and ready.'
        $oldNativeXml=[string]$registered.Xml
        $oldNativeSecurity=[string]$registered.GetSecurityDescriptor(7)
        $doc=[xml]$oldNativeXml
        $ns=[Xml.XmlNamespaceManager]::new($doc.NameTable)
        $ns.AddNamespace('t','http://schemas.microsoft.com/windows/2004/02/mit/task')
        $p=$doc.SelectSingleNode('/t:Task/t:Principals/t:Principal',$ns)
        $t=$doc.SelectSingleNode('/t:Task/t:Triggers/t:LogonTrigger',$ns)
        $a=$doc.SelectSingleNode('/t:Task/t:Actions/t:Exec',$ns)
        $pUser=$p.SelectNodes('t:UserId',$ns)
        $tUser=$t.SelectNodes('t:UserId',$ns)
        $logon=$p.SelectNodes('t:LogonType',$ns)
        $level=$p.SelectNodes('t:RunLevel',$ns)
        $cmd=$a.SelectNodes('t:Command',$ns)
        $args=$a.SelectNodes('t:Arguments',$ns)
        $cwd=$a.SelectNodes('t:WorkingDirectory',$ns)
        $sameOwner={
            param($nodes)
            if($nodes.Count -ne 1){return $false}
            $value=$nodes[0].InnerText
            if($value -ceq $FixtureSid){return $true}
            try{return ([Security.Principal.NTAccount]::new($value).Translate([Security.Principal.SecurityIdentifier]).Value -ceq $FixtureSid)}
            catch{return $false}
        }
        $definition=$registered.Definition
        $declared=[xml]$definition.XmlText
        $registeredRoot=$doc.DocumentElement
        $definitionRoot=$declared.DocumentElement
        function Safe-FieldNames([Xml.XmlElement]$a,[Xml.XmlElement]$b){
            $first=@{}
            $second=@{}
            foreach($n in $a.SelectNodes('*')){$first[$n.LocalName]=$n}
            foreach($n in $b.SelectNodes('*')){$second[$n.LocalName]=$n}
            return [ordered]@{
                OmittedByRegistration=@($second.Keys | Where-Object {$_ -cnotin $first.Keys} | Sort-Object)
                NotInDefinition=@($first.Keys | Where-Object {$_ -cnotin $second.Keys} | Sort-Object)
                DifferentCommonValues=@($first.Keys | Where-Object {$_ -cin $second.Keys -and $first[$_].InnerText -cne $second[$_].InnerText} | Sort-Object)
                DifferentElementAttributes=($a.Attributes.Count -ne $b.Attributes.Count)
            }
        }
        $report.SignInShape=[ordered]@{
            DefinitionSameCanonical=($registeredRoot.OuterXml -ceq $definitionRoot.OuterXml)
            DefinitionRunLevelType=$definition.Principal.RunLevel.GetType().Name
            DefinitionVersionEqual=($registeredRoot.GetAttribute('version') -ceq $definitionRoot.GetAttribute('version'))
            DefinitionPrincipalEqual=($registeredRoot.Principals.OuterXml -ceq $definitionRoot.Principals.OuterXml)
            DefinitionTriggersEqual=($registeredRoot.Triggers.OuterXml -ceq $definitionRoot.Triggers.OuterXml)
            DefinitionSettingsEqual=($registeredRoot.Settings.OuterXml -ceq $definitionRoot.Settings.OuterXml)
            DefinitionActionsEqual=($registeredRoot.Actions.OuterXml -ceq $definitionRoot.Actions.OuterXml)
            DefinitionRegistrationEqual=($registeredRoot.RegistrationInfo.OuterXml -ceq $definitionRoot.RegistrationInfo.OuterXml)
            PrincipalFields=Safe-FieldNames $registeredRoot.Principals.Principal $definitionRoot.Principals.Principal
            TriggerFields=Safe-FieldNames $registeredRoot.Triggers.LogonTrigger $definitionRoot.Triggers.LogonTrigger
            SettingsFields=Safe-FieldNames $registeredRoot.Settings $definitionRoot.Settings
            PrincipalOwner=(& $sameOwner $pUser);TriggerOwner=(& $sameOwner $tUser)
            InteractiveToken=($logon.Count -eq 1 -and $logon[0].InnerText -ceq 'InteractiveToken')
            LeastPrivilege=($level.Count -eq 1 -and $level[0].InnerText -ceq 'LeastPrivilege')
            RunLevelNodeCount=$level.Count
            ComRunLevel=[int]$registered.Definition.Principal.RunLevel
            ExactCommands=($cmd.Count -eq 1 -and $args.Count -eq 1 -and $args[0].InnerText -ceq $legacyArgs)
            ActionChildCount=$a.SelectNodes('*').Count; ActionAttributes=$a.Attributes.Count
            WorkingDirectoryEmpty=($cwd.Count -eq 0 -or ($cwd.Count -eq 1 -and -not $cwd[0].InnerText))
            PrincipalHasGroup=($p.SelectNodes('t:GroupId',$ns).Count -gt 0)
            OwnerActionContext=((-not $a.ParentNode.GetAttribute('Context')) -or ($a.ParentNode.GetAttribute('Context') -ceq $p.GetAttribute('id')))
            TriggerHasForbiddenTiming=($t.SelectNodes('t:Repetition | t:StartBoundary | t:EndBoundary | t:Delay',$ns).Count -gt 0)
        }
        $signBefore=& $signin.ReadRoute 'SignIn'
        Assert ([bool]$signBefore) 'The non-elevated account could not obtain its exact owned ready task snapshot.'
        $signAfter=& $signin.PlanRoute 'SignIn' $signBefore
        Assert ($signAfter -cne $signBefore) 'Could not plan the exact inert sign-in action.'
        $report.SignInTaskEligible=$true
    }catch{
        $report.SignInSetupHResult=$_.Exception.HResult
        $known=@('The sign-in task is not owned by the paired Windows account.',
            'Unknown Home sign-in task shape.','Unrecognized or differently owned Home sign-in route.',
            'Unexpected task value.','The action is not the exact approved legacy or managed entry.',
            'Unknown task security.','Synthetic task is not exact and ready.',
            'Could not bind native least privilege to the exact registered definition.',
            'The registered task changed during native privilege verification.',
            'The registered task privilege evidence changed during verification.',
            'The sign-in task does not have verified least privilege.',
            'Native privilege evidence does not match this exact task.',
            'The non-elevated account could not obtain its exact owned ready task snapshot.')
        $report.SignInSetupReason=if($_.Exception.Message -cin $known){$_.Exception.Message}else{$_.Exception.GetType().Name}
        $signBefore=$null
        $signAfter=$null
    }
    $report.Stage='DesktopPlan'
    $deskBefore=& $desk.ReadRoute 'Desktop'
    Assert ($null -eq $deskBefore) 'Synthetic reserved link is not absent.'
    $deskAfter=& $desk.PlanRoute 'Desktop' $deskBefore
    Assert ([bool]$deskAfter -and -not (Test-Path -LiteralPath $link)) 'Planning must generate the real Shell Link proof without publishing the Desktop link.'
    $public=Join-Path $managed 'publisher-key.xml'
    $signingScratch=Join-Path $managed 'ephemeral-fixture-key.xml'
    $release=Join-Path $managed 'fixture-release'
    $bootstrap=Join-Path $managed 'fixture-bootstrap'
    $rsaOptions=New-Object Security.Cryptography.CspParameters(24)
    $rsaOptions.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$rsaOptions)
    $report.Stage='FixtureArtifacts'
    Save-Exact $public ($utf8.GetBytes($rsa.ToXmlString($false)))
    Save-Exact $signingScratch ($utf8.GetBytes($rsa.ToXmlString($true)))
    try{
        $null=& (Join-Path $modules 'Release-Package.ps1') -SourceDirectory $source -OutputDirectory $release -SigningKeyPath $signingScratch -PublicKeyPath $public
        $null=& $boot {
            param($s,$p,$key,$pub)
            New-CafeManagedBootstrapBundle -SourceDirectory $s -OutputDirectory $p -SigningKeyPath $key -PublicKeyPath $pub
        } $source $bootstrap $signingScratch $public
    }finally{[IO.File]::Delete($signingScratch)}
    Assert $report.SignInTaskEligible 'A native sign-in task is required for this recovery test.'
    $legacy=Join-Path $source 'cafe.bat'
    $agentPath=Join-Path $source 'home-remote\HomeRemote.ps1'
    $manifest=Get-Content -LiteralPath (Join-Path $release 'cafe-home-runtime.manifest.json') -Raw | ConvertFrom-Json
    $publisher=Pin $public
    $tx=Import-Module (Join-Path $modules 'CafeManagedHomeSetupTransaction.psm1') -DisableNameChecking -PassThru
    $intentData=[ordered]@{schema=1;scope='CafeHomePostCommitRoutes';ownerSid=$FixtureSid;version=$manifest.version
        publisherSha256=$publisher;controllerSha256=$controller;bootstrapManifestSha256=(Pin (Join-Path $bootstrap 'cafe-bootstrap.manifest.json'))
        launcherSha256=(Pin $legacy);agentSha256=(Pin $agentPath)
        routes=@([ordered]@{Name='Desktop';Before=$null;After=$deskAfter},[ordered]@{Name='SignIn';Before=$signBefore;After=$signAfter})}
    $intentBytes=$utf8.GetBytes(($intentData|ConvertTo-Json -Depth 4 -Compress))
    $signature=$rsa.SignData($intentBytes,[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256'))
    $intentPath=Join-Path $managed 'fixture-intent.json'
    Save-Exact $intentPath $intentBytes
    Save-Exact (Join-Path $managed 'fixture-intent.sig') $signature
    $intentHash=Pin $intentPath
    $state=@{Ambiguous=$false;Writes=0}
    $routes=@{
        ReadRoute={param($name)
            if($name -ceq 'Desktop'){return (& $desk.ReadRoute $name)}
            if($report.SignInTaskEligible){return (& $signin.ReadRoute $name)}
            return $null
        }.GetNewClosure()
        CompareAndSetRoute={param($name,$before,$after)
            if(-not [IO.File]::Exists((Join-Path $managed 'migration.json'))){throw 'Native write before commit.'}
            ++$state.Writes
            if($name -ceq 'Desktop'){
                if(-not (& $desk.CompareAndSetRoute $name $before $after)){return $false}
                throw 'Injected loss of acknowledgement after native Desktop creation.'
            }
            if(-not $report.SignInTaskEligible){throw 'Synthetic sign-in route unavailable.'}
            if(-not (& $signin.CompareAndSetRoute $name $before $after)){return $false}
            throw 'Injected loss of acknowledgement after native task write.'
        }.GetNewClosure()
    }
    $witness=Join-Path $managed 'fixture-witness.json'
    $guards=@{
        ConfirmCommittedIntent={param($r,$s,$h) [IO.File]::Exists($witness) -and [IO.File]::ReadAllText($witness) -ceq $intentHash -and $intentHash -ceq $h}.GetNewClosure()
        IsIdle={$true}
        ProveExclusiveOwner={-not $state.Ambiguous}.GetNewClosure()
        ProveManagedSignInAuthority={$true}
    }
    $policy=@{Root=$managed;OwnerSid=$FixtureSid;Pin=$publisher;Controller=$controller;Version=$manifest.version}
    function Attempt {
        # Use the actual verification/sequencing implementation without
        # production UI confirmation or any native ownership assertion.
        return (& $final {param($p,$b,$s,$r,$g) Invoke-HomeFinalizationAtRoot $p $b $s $r $g} $policy $intentBytes $signature $routes $guards)
    }
    $report.Stage='Precommit'
    Assert ((Attempt) -ceq 'NotCommitted' -and $state.Writes -eq 0 -and (& $routes.ReadRoute 'SignIn') -ceq $signBefore -and
        -not (Test-Path -LiteralPath $link)) 'Precommit changed an existing owned route.'
    # Native task and shortcut, real release and bootstrap, simulated process
    # health and consent only. No network credentials or real pairing exist.
    $report.Stage='Transaction'
    $txRoutes=$routes.Clone()
    $txRoutes.PlanRoute={
        param($name,$before)
        if($name -ceq 'Desktop'){return (& $desk.PlanRoute $name $before)}
        return (& $signin.PlanRoute $name $before)
    }.GetNewClosure()
    $policy.Legacy=$legacy
    $policy.LegacyPin=Pin $legacy
    $policy.Key=$public
    $policy.Release=$release
    $policy.Bootstrap=$bootstrap
    $policy.BootstrapManifestPin=$intentData.bootstrapManifestSha256
    $policy.HealthTimeout=30
    $policy.ApprovedIntent=$intentBytes
    $policy.ApprovalSignature=$signature
    $policy.Safety=$guards.Clone()
    $policy.Safety.Remove('IsIdle')
    $localAdapter=@{
        IsEligible={$true};IsIdle={$true};CaptureLegacy={@{Running=$false}}
        ParkLegacy={$true};RestoreLegacy={$true}
    }
    $factory={
        @{
            StartCandidate={'fixture-worker'}
            ReadCandidateHealth={
                param($candidate,$identity)
                @{ProcessIdentity=$identity;Version=$candidate.Version;AgentSha256=$candidate.AgentSha256;
                  Nonce=$candidate.Nonce;CheckedIn=$true}
            }
            StopCandidate={$true}
        }
    }
    $result=& $tx {
        param($p,$a,$r,$f) Invoke-CafeHomeSetupAtRoot $p $a $r $f $true
    } $policy $localAdapter $txRoutes $factory
    $report.Stage='Transaction-'+$result.Status
    Assert ($result.Committed -and $result.Status -ceq 'MigratedNeedsRouteReview' -and
        $state.Writes -eq 0 -and (& $routes.ReadRoute 'SignIn') -ceq $signBefore -and
        -not (Test-Path -LiteralPath $link)) 'Missing independent witness should defer both native writes.'
    Save-Exact $witness ($utf8.GetBytes($intentHash))

    $report.Stage='AmbiguousOwner'
    $state.Ambiguous=$true
    $report.AmbiguousOwnerWritesNothing=(Attempt) -ceq 'Deferred' -and $state.Writes -eq 0 -and
        (& $routes.ReadRoute 'SignIn') -ceq $signBefore -and -not (Test-Path -LiteralPath $link)
    Assert $report.AmbiguousOwnerWritesNothing 'Mock ambiguous owner must stop both native route writes.'
    $state.Ambiguous=$false

    $report.Stage='NativeReadback'
    Assert ((Attempt) -ceq 'NeedsReview' -and $state.Writes -eq 1 -and
        (& $desk.ReadRoute 'Desktop') -ceq $deskAfter -and (& $signin.ReadRoute 'SignIn') -ceq $signBefore) 'Expected interruption after Desktop.'
    Assert ((Attempt) -ceq 'NeedsReview' -and $state.Writes -eq 2 -and
        (& $signin.ReadRoute 'SignIn') -ceq $signAfter) 'Expected interruption after sign-in.'
    $actual=Attempt
    $observedSignIn=& $routes.ReadRoute 'SignIn'
    $report.DesktopRebound=((& $desk.ReadRoute 'Desktop') -ceq $deskAfter) -and (Pin $oldLink) -ceq $oldLinkHash
    $report.SignInRebound=$report.SignInTaskEligible -and $observedSignIn -ceq $signAfter
    $report.OptionsUnchanged=$report.SignInTaskEligible -and ($report.SignInRebound -or ($observedSignIn -ceq $signBefore))
    $report.PairingPlaceholderUnchanged=(Pin $pair) -ceq $pairHash
    Assert ($report.DesktopRebound -and $report.PairingPlaceholderUnchanged) 'Native fixture did not preserve the original link and pairing placeholder.'
    Assert ($actual -ceq 'RoutesVerified') 'Retry must recognize both completed writes.'
    Assert ($report.SignInRebound -and $report.OptionsUnchanged -and $state.Writes -eq 2) 'Native signed finalizer did not rebind exactly the two allowed routes.'
    $report.Idempotent=(Attempt) -ceq 'RoutesVerified' -and $state.Writes -eq 2
    Assert $report.Idempotent 'Retry repeated a verified native route write.'
    $report.Stage='Complete'
    $report.Reason='Enabled inert task and Desktop recovered after both lost acknowledgements. No fresh sign-in or real agent.'
    exit 0
}catch{
    $report.HResult=$_.Exception.HResult
    $report.Reason=$_.Exception.GetType().Name
    $report|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $data 'result.json') -Encoding UTF8
    exit 1
}finally{
    if($rsa){$rsa.Dispose()}
    $report|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $data 'result.json') -Encoding UTF8
}
