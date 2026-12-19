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
$report=[ordered]@{ Stage='Profile'; Reason=''; HResult=0; SignInSetupHResult=0; SignInTaskCreated=$false; SignInTaskEligible=$false; DesktopRebound=$false; SignInRebound=$false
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
        return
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
    # can only use its never-enabled exact generated fixture task name.
    & $sign {param($n) $script:TaskName=$n; $script:Path='\'+$n} $taskName
    $legacyArgs='-NoProfile -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('exit 89'))
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$oldArgumentPin=[BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($legacyArgs))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    $signin=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $FixtureSid -ApprovedLegacyArgumentsSha256 $oldArgumentPin -AuthenticatedControllerSha256 $controller -ExplicitConsent
    $desk=New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid $FixtureSid -AuthenticatedControllerSha256 $controller -ExplicitConsent
    $signBefore=$null
    $signAfter=$null
    try{
        $service=New-Object -ComObject 'Schedule.Service'
        $service.Connect()
        $folder=$service.GetFolder('\')
        $def=$service.NewTask(0)
        $def.RegistrationInfo.Description='Disposable owned fixture. This disabled task is never run.'
        $def.Principal.UserId=$idName=[Security.Principal.WindowsIdentity]::GetCurrent().Name
        $def.Principal.LogonType=3
        $def.Principal.RunLevel=0
        $def.Settings.Enabled=$false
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
        Assert ($registered.Path -ceq ('\'+$taskName) -and -not $registered.Enabled -and [int]$registered.State -eq 1) 'Synthetic task is not exact and disabled.'
        $signBefore=& $signin.ReadRoute 'SignIn'
        Assert ([bool]$signBefore) 'The non-elevated account could not obtain its exact owned disabled task snapshot.'
        $signAfter=& $signin.PlanRoute 'SignIn' $signBefore
        Assert ($signAfter -cne $signBefore) 'Could not plan the exact inert sign-in action.'
        $report.SignInTaskEligible=$true
    }catch{
        $report.SignInSetupHResult=#Requires -Version 5.1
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
$report=[ordered]@{ Stage='Profile'; Reason=''; HResult=0; SignInSetupHResult=0; SignInTaskCreated=$false; SignInTaskEligible=$false; DesktopRebound=$false; SignInRebound=$false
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
        return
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
    # can only use its never-enabled exact generated fixture task name.
    & $sign {param($n) $script:TaskName=$n; $script:Path='\'+$n} $taskName
    $legacyArgs='-NoProfile -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('exit 89'))
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$oldArgumentPin=[BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($legacyArgs))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    $signin=New-CafeManagedHomeSignInTaskRoute -PairedUserSid $FixtureSid -ApprovedLegacyArgumentsSha256 $oldArgumentPin -AuthenticatedControllerSha256 $controller -ExplicitConsent
    $desk=New-CafeManagedHomeDesktopShortcutRoute -PairedUserSid $FixtureSid -AuthenticatedControllerSha256 $controller -ExplicitConsent
    $signBefore=& $signin.ReadRoute 'SignIn'
    Assert ([bool]$signBefore) 'Non-elevated account could not obtain its exact owned disabled task snapshot.'
    $signAfter=& $signin.PlanRoute 'SignIn' $signBefore
    Assert ($signAfter -cne $signBefore) 'Could not plan the exact inert sign-in action.'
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
    $prefix=Join-Path $release 'cafe-home-runtime'
    $staged=Stage-CafeManagedRelease -Root $managed -ManifestPath ($prefix+'.manifest.json') -SignaturePath ($prefix+'.manifest.sig') -PackagePath ($prefix+'.zip')
    Assert ($staged.Status -ceq 'Staged') 'Ephemeral managed fixture release could not stage.'
    $pending=Switch-CafeManagedRelease -Root $managed -Version $staged.Version -IdleCheck {$true}
    Assert ($pending.Status -ceq 'Activated') 'Ephemeral managed fixture release could not select.'
    $publisher=Pin $public
    $proof=& $boot {param($r,$b,$p) Install-CafeBootstrapAtRoot $r $b $p} $managed $bootstrap $publisher
    Assert ($proof.Status -ceq 'Provisioned') 'Ephemeral profile bootstrap proof did not install.'
    $intentData=[ordered]@{schema=1;scope='CafeHomePostCommitRoutes';ownerSid=$FixtureSid;version=$staged.Version
        publisherSha256=$publisher;controllerSha256=$controller;bootstrapManifestSha256=(Pin (Join-Path $bootstrap 'cafe-bootstrap.manifest.json'))
        launcherSha256=(Pin $pending.LauncherPath);agentSha256=(Pin $pending.AgentPath)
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
            ++$state.Writes
            if($name -ceq 'Desktop'){return (& $desk.CompareAndSetRoute $name $before $after)}
            if(-not $report.SignInTaskEligible){throw 'Synthetic sign-in route unavailable.'}
            return (& $signin.CompareAndSetRoute $name $before $after)
        }.GetNewClosure()
    }
    $witness=Join-Path $managed 'fixture-witness.json'
    $guards=@{
        ConfirmCommittedIntent={param($r,$s,$h) [IO.File]::Exists($witness) -and [IO.File]::ReadAllText($witness) -ceq $intentHash -and $intentHash -ceq $h}.GetNewClosure()
        IsIdle={$true}
        ProveExclusiveOwner={-not $state.Ambiguous}.GetNewClosure()
        ProveManagedSignInAuthority={$true}
    }
    $policy=@{Root=$managed;OwnerSid=$FixtureSid;Pin=$publisher;Controller=$controller;Version=$staged.Version}
    function Attempt {
        # Use the actual verification/sequencing implementation without
        # production UI confirmation or any native ownership assertion.
        return (& $final {param($p,$b,$s,$r,$g) Invoke-HomeFinalizationAtRoot $p $b $s $r $g} $policy $intentBytes $signature $routes $guards)
    }
    $report.Stage='Precommit'
    Assert ((Attempt) -ceq 'NotCommitted' -and $state.Writes -eq 0 -and (& $routes.ReadRoute 'SignIn') -ceq $signBefore -and
        -not (Test-Path -LiteralPath $link)) 'Precommit changed an existing owned route.'
    $confirm=Confirm-CafeManagedRelease -Root $managed -Version $staged.Version
    Assert ($confirm.Status -ceq 'Confirmed') 'Ephemeral release did not confirm.'
    Save-Exact (Join-Path $managed 'migration.json') ($utf8.GetBytes(('{"schema":1,"publisherKeySha256":"'+$publisher+'"}')))
    Save-Exact $witness ($utf8.GetBytes($intentHash))

    $report.Stage='AmbiguousOwner'
    $state.Ambiguous=$true
    $report.AmbiguousOwnerWritesNothing=(Attempt) -ceq 'Deferred' -and $state.Writes -eq 0 -and
        (& $routes.ReadRoute 'SignIn') -ceq $signBefore -and -not (Test-Path -LiteralPath $link)
    Assert $report.AmbiguousOwnerWritesNothing 'Mock ambiguous owner must stop both native route writes.'
    $state.Ambiguous=$false

    $report.Stage='NativeReadback'
    $actual=Attempt
    $observedSignIn=& $routes.ReadRoute 'SignIn'
    $report.DesktopRebound=((& $desk.ReadRoute 'Desktop') -ceq $deskAfter) -and (Pin $oldLink) -ceq $oldLinkHash
    $report.SignInRebound=$report.SignInTaskEligible -and $observedSignIn -ceq $signAfter
    $report.OptionsUnchanged=$report.SignInRebound -or ($observedSignIn -ceq $signBefore)
    $report.PairingPlaceholderUnchanged=(Pin $pair) -ceq $pairHash
    Assert ($report.DesktopRebound -and $report.PairingPlaceholderUnchanged) 'Native fixture did not preserve the original link and pairing placeholder.'
    if(-not $report.SignInTaskEligible){
        Assert ($actual -ceq 'RoutesVerified' -and $state.Writes -eq 1) 'Desktop-only fixture must never attempt an unverified task route.'
        $report.Idempotent=(Attempt) -ceq 'RoutesVerified' -and $state.Writes -eq 1
        $report.Reason='Native Desktop verified; synthetic Windows account could not establish an eligible native disabled task. No task action attempted.'
        return
    }
    if($actual -cne 'RoutesVerified'){
        Assert ($actual -ceq 'NeedsReview' -and $observedSignIn -ceq $signBefore) 'Unexpected or partially changed native task state.'
        $report.Reason='Ordinary owner could read permitted disabled task but action update did not complete; exact original task remained.'
        return
    }
    Assert ($report.SignInRebound -and $report.OptionsUnchanged -and $state.Writes -eq 2) 'Native signed finalizer did not rebind exactly the two allowed routes.'
    $report.Idempotent=(Attempt) -ceq 'RoutesVerified' -and $state.Writes -eq 2
    Assert $report.Idempotent 'Retry repeated a verified native route write.'
    $report.Stage='Complete'
    $report.Reason='Native disabled action and reserved create-only link verified; no real sign-in or startup origin observed.'
}catch{
    $report.HResult=$_.Exception.HResult
    $report.Reason=$_.Exception.GetType().Name
    $report|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $data 'result.json') -Encoding UTF8
    exit 1
}finally{
    if($rsa){$rsa.Dispose()}
    $report|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $data 'result.json') -Encoding UTF8
}
.Exception.HResult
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
    $prefix=Join-Path $release 'cafe-home-runtime'
    $staged=Stage-CafeManagedRelease -Root $managed -ManifestPath ($prefix+'.manifest.json') -SignaturePath ($prefix+'.manifest.sig') -PackagePath ($prefix+'.zip')
    Assert ($staged.Status -ceq 'Staged') 'Ephemeral managed fixture release could not stage.'
    $pending=Switch-CafeManagedRelease -Root $managed -Version $staged.Version -IdleCheck {$true}
    Assert ($pending.Status -ceq 'Activated') 'Ephemeral managed fixture release could not select.'
    $publisher=Pin $public
    $proof=& $boot {param($r,$b,$p) Install-CafeBootstrapAtRoot $r $b $p} $managed $bootstrap $publisher
    Assert ($proof.Status -ceq 'Provisioned') 'Ephemeral profile bootstrap proof did not install.'
    $intentData=[ordered]@{schema=1;scope='CafeHomePostCommitRoutes';ownerSid=$FixtureSid;version=$staged.Version
        publisherSha256=$publisher;controllerSha256=$controller;bootstrapManifestSha256=(Pin (Join-Path $bootstrap 'cafe-bootstrap.manifest.json'))
        launcherSha256=(Pin $pending.LauncherPath);agentSha256=(Pin $pending.AgentPath)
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
            ++$state.Writes
            if($name -ceq 'Desktop'){return (& $desk.CompareAndSetRoute $name $before $after)}
            if(-not $report.SignInTaskEligible){throw 'Synthetic sign-in route unavailable.'}
            return (& $signin.CompareAndSetRoute $name $before $after)
        }.GetNewClosure()
    }
    $witness=Join-Path $managed 'fixture-witness.json'
    $guards=@{
        ConfirmCommittedIntent={param($r,$s,$h) [IO.File]::Exists($witness) -and [IO.File]::ReadAllText($witness) -ceq $intentHash -and $intentHash -ceq $h}.GetNewClosure()
        IsIdle={$true}
        ProveExclusiveOwner={-not $state.Ambiguous}.GetNewClosure()
        ProveManagedSignInAuthority={$true}
    }
    $policy=@{Root=$managed;OwnerSid=$FixtureSid;Pin=$publisher;Controller=$controller;Version=$staged.Version}
    function Attempt {
        # Use the actual verification/sequencing implementation without
        # production UI confirmation or any native ownership assertion.
        return (& $final {param($p,$b,$s,$r,$g) Invoke-HomeFinalizationAtRoot $p $b $s $r $g} $policy $intentBytes $signature $routes $guards)
    }
    $report.Stage='Precommit'
    Assert ((Attempt) -ceq 'NotCommitted' -and $state.Writes -eq 0 -and (& $routes.ReadRoute 'SignIn') -ceq $signBefore -and
        -not (Test-Path -LiteralPath $link)) 'Precommit changed an existing owned route.'
    $confirm=Confirm-CafeManagedRelease -Root $managed -Version $staged.Version
    Assert ($confirm.Status -ceq 'Confirmed') 'Ephemeral release did not confirm.'
    Save-Exact (Join-Path $managed 'migration.json') ($utf8.GetBytes(('{"schema":1,"publisherKeySha256":"'+$publisher+'"}')))
    Save-Exact $witness ($utf8.GetBytes($intentHash))

    $report.Stage='AmbiguousOwner'
    $state.Ambiguous=$true
    $report.AmbiguousOwnerWritesNothing=(Attempt) -ceq 'Deferred' -and $state.Writes -eq 0 -and
        (& $routes.ReadRoute 'SignIn') -ceq $signBefore -and -not (Test-Path -LiteralPath $link)
    Assert $report.AmbiguousOwnerWritesNothing 'Mock ambiguous owner must stop both native route writes.'
    $state.Ambiguous=$false

    $report.Stage='NativeReadback'
    $actual=Attempt
    $observedSignIn=& $routes.ReadRoute 'SignIn'
    $report.DesktopRebound=((& $desk.ReadRoute 'Desktop') -ceq $deskAfter) -and (Pin $oldLink) -ceq $oldLinkHash
    $report.SignInRebound=$report.SignInTaskEligible -and $observedSignIn -ceq $signAfter
    $report.OptionsUnchanged=$report.SignInRebound -or ($observedSignIn -ceq $signBefore)
    $report.PairingPlaceholderUnchanged=(Pin $pair) -ceq $pairHash
    Assert ($report.DesktopRebound -and $report.PairingPlaceholderUnchanged) 'Native fixture did not preserve the original link and pairing placeholder.'
    if(-not $report.SignInTaskEligible){
        Assert ($actual -ceq 'RoutesVerified' -and $state.Writes -eq 1) 'Desktop-only fixture must never attempt an unverified task route.'
        $report.Idempotent=(Attempt) -ceq 'RoutesVerified' -and $state.Writes -eq 1
        $report.Reason='Native Desktop verified; synthetic Windows account could not establish an eligible native disabled task. No task action attempted.'
        return
    }
    if($actual -cne 'RoutesVerified'){
        Assert ($actual -ceq 'NeedsReview' -and $observedSignIn -ceq $signBefore) 'Unexpected or partially changed native task state.'
        $report.Reason='Ordinary owner could read permitted disabled task but action update did not complete; exact original task remained.'
        return
    }
    Assert ($report.SignInRebound -and $report.OptionsUnchanged -and $state.Writes -eq 2) 'Native signed finalizer did not rebind exactly the two allowed routes.'
    $report.Idempotent=(Attempt) -ceq 'RoutesVerified' -and $state.Writes -eq 2
    Assert $report.Idempotent 'Retry repeated a verified native route write.'
    $report.Stage='Complete'
    $report.Reason='Native disabled action and reserved create-only link verified; no real sign-in or startup origin observed.'
}catch{
    $report.HResult=$_.Exception.HResult
    $report.Reason=$_.Exception.GetType().Name
    $report|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $data 'result.json') -Encoding UTF8
    exit 1
}finally{
    if($rsa){$rsa.Dispose()}
    $report|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $data 'result.json') -Encoding UTF8
}
