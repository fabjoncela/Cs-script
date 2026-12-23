
#Requires -Version 5.1
# Local-only fixed task adapter for the future independently authenticated
# listener. Nothing is run on import; no arbitrary command reaches MS Task Scheduler.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -DisableNameChecking
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$script:SignIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
$script:Route=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSignInTaskRoute.psm1') -PassThru -DisableNameChecking
$script:Sessions=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru -DisableNameChecking

function Test-CafeStarterFixedTaskObservation($Observation,[string]$ExpectedSnapshot){
    return ($Observation -and $ExpectedSnapshot -and $Observation.Snapshot -ceq $ExpectedSnapshot -and
        $Observation.State -is [int] -and $Observation.State -eq 3 -and
        $Observation.RunLevel -is [int] -and $Observation.RunLevel -eq 0 -and
        $Observation.MultipleInstances -is [int] -and $Observation.MultipleInstances -eq 2 -and
        $Observation.Enabled -is [bool] -and $Observation.Enabled -and
        $Observation.AllowDemandStart -is [bool] -and $Observation.AllowDemandStart)
}

function Invoke-CafeStarterFixedTaskOnceCore([string]$ExpectedSnapshot,[scriptblock]$Fresh,[scriptblock]$Observe,
    [scriptblock]$ConsumeLocalRun,[scriptblock]$RunExact){
    # No arbitrary process argument is accepted by this operation. Adapters
    # come only from the independently verified local native host.
    try{
        if(-not (& $Fresh) -or -not (Test-CafeStarterFixedTaskObservation (& $Observe) $ExpectedSnapshot)){return 'NotReady'}
        if((& $ConsumeLocalRun) -cne 'ConsumedNew'){return 'AlreadyConsumedOrUnavailable'}
        if(-not (& $Fresh) -or -not (Test-CafeStarterFixedTaskObservation (& $Observe) $ExpectedSnapshot)){
            return 'ConsumedNotStarted'
        }
        try{
            if((& $RunExact) -ceq 'Requested'){return 'LaunchRequestedAwaitAgent'}
        }catch{}
        # The Task Scheduler may have accepted a request before losing its
        # response. An uncertain dispatch is never executed again.
        return 'ConsumedOutcomeUnknown'
    }catch{return 'NotReady'}
}

function Read-CafeStarterFixedActiveReceipt([string]$Root,[string]$Owner,[string]$Controller,[string]$PairTag){
    # Separate, protected active enrollment. A prepared/legacy record does
    # not grant a start or replace independent initial local consent.
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $source=Join-Path $Root 'starter-enrollment.v1'
    $sealed=& $script:Provision {param($p) return ,(Read-Artifact $p 12KB)} $source
    $entropy=$utf.GetBytes(('CafeGitHubStarterEnrollment-v1|{0}|{1}|{2}|{3}' -f $Root.ToUpperInvariant(),$Owner,$Controller,$PairTag))
    Add-Type -AssemblyName System.Security
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $raw=$utf.GetString($clear)
        $r=ConvertFrom-Json -InputObject $raw
        $canonical=[ordered]@{schema=1;scope='CafeGitHubHomeStarterEnrollment';owner=$Owner;controller=$Controller;pairTag=$PairTag;
            protocol='VerifiedHomeStarterHostV1';version=[string]$r.version;source=[string]$r.source;seedSha=[string]$r.seedSha}
        if((ConvertTo-Json -Compress -InputObject $canonical) -cne $raw -or
           $canonical.source -cnotmatch '\A[a-f0-9]{40}\z' -or $canonical.seedSha -cnotmatch '\A[a-f0-9]{64}\z'){return}
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $canonical.version
        return $canonical
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}

function Test-CafeManagedStarterFixedTaskReady($Authority){
    try{
        if(-not $Authority -or $Authority.Status -cne 'ManagedStarterLocalAuthorizationHeld'){return $false}
        $ctx=& $script:SignIn {Get-CafeHomeSignInJournalContext}
        $owner=$Authority.Owner
        $controller=$Authority.Controller
        if(-not (& $script:SignIn {param($o) Test-CafeHomeHandoffOwner $o} $owner)){return $false}
        $boot=& $script:SignIn {param($c,$o,$s) Read-CafeGitHubHomeBootReceipt $c $o $s} $ctx $owner $controller
        $journal=& $script:SignIn {param($c,$p) Read-CafeHomeSignInJournal $c $p} $ctx @{
            Owner=$owner;Controller=$controller;Version=$boot.version;Legacy=$boot.legacy}
        $policy=@{OwnerSid=$owner;LegacyArgumentsSha256=$boot.legacy;ControllerPath=(Join-Path $ctx.Root 'entry\CafeManagedUpdateHost.exe');
            ControllerSha256=$controller;PowerShellPath=(Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe')}
        $scheduler=New-Object -ComObject 'Schedule.Service'
        $scheduler.Connect()
        $folder=$scheduler.GetFolder('\')
        $normalize={
            param($xml)
            $temporary=$scheduler.NewTask(0)
            $temporary.XmlText=$xml
            return ([string]$temporary.XmlText)
        }.GetNewClosure()
        $observation=& $script:Route {
            param($folder,$policy,$normalize)
            $obs=Get-CafeNativeSignInObservation $folder $policy $normalize
            $registered=Get-CafeNativeSignInTask $folder
            if(-not $obs -or -not $registered -or
               (ConvertTo-CafeRouteSnapshot ([string]$registered.Xml) ([string]$registered.GetSecurityDescriptor(7))) -cne $obs.Snapshot){return}
            return @{Snapshot=$obs.Snapshot;State=[int]$registered.State;RunLevel=$obs.RunLevel;
                MultipleInstances=[int]$registered.Definition.Settings.MultipleInstances;Enabled=[bool]$registered.Enabled;
                AllowDemandStart=[bool]$registered.Definition.Settings.AllowDemandStart}
        } $folder $policy $normalize
        return (Test-CafeStarterFixedTaskObservation $observation $journal.after)
    }catch{return $false}
}

function Invoke-CafeManagedStarterFixedSignInTask($Authorization,[string]$RequestId,[scriptblock]$FreshLocalAuthorization){
    # A later managed listener must itself hold a protected, freshly armed
    # local session and the existing consume-once backend request. This adapter
    # cannot enroll, synthesize a quit permit, unpause, or reinterpret legacy.
    $controller=$null;$pair=$null;$enrollment=$null
    try{
        if(-not $Authorization -or $Authorization.Status -cne 'ManagedStarterLocalAuthorizationHeld' -or
           $RequestId -cnotmatch '\A[A-Za-z0-9_-]{43}\z' -or -not (& $FreshLocalAuthorization)){return 'NotReady'}
        $context=& $script:SignIn {Get-CafeHomeSignInJournalContext}
        $owner=$Authorization.Owner
        $controllerSha=$Authorization.Controller
        if(-not (& $script:SignIn {param($o) Test-CafeHomeHandoffOwner $o} $owner) -or
           $controllerSha -cnotmatch '\A[a-f0-9]{64}\z'){return 'NotReady'}
        $protection=& $script:SignIn {param($c,$o,$h) Read-CafeGitHubHomeBootReceipt $c $o $h} $context $owner $controllerSha
        $journalPolicy=@{Owner=$owner;Version=$protection.version;Controller=$controllerSha;Legacy=$protection.legacy}
        $journal=& $script:SignIn {param($c,$p) Read-CafeHomeSignInJournal $c $p} $context $journalPolicy
        $controllerPath=Join-Path $context.Root 'entry\CafeManagedUpdateHost.exe'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $controllerPath
        $controller=[IO.FileStream]::new($controllerPath,'Open','Read','Read')
        $actual=& $script:Provision {param($p) Get-ArtifactHash (Read-Artifact $p 24MB)} $controllerPath
        if($actual -cne $controllerSha -or -not [CafeBootstrapIdentity]::SingleRegular($controller.SafeFileHandle)){return 'NotReady'}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $policy=@{OwnerSid=$owner;LegacyArgumentsSha256=$protection.legacy;ControllerPath=$controllerPath;ControllerSha256=$controllerSha;
            PowerShellPath=(Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe')}
        if($context.Root -ine (Join-Path $local 'CafeLauncher\Managed')){return 'NotReady'}
        $remote=Join-Path ([IO.Path]::GetDirectoryName($context.Root)) 'HomeRemote'
        $starter=Join-Path $context.Root 'HomeStarter'
        $pairPath=Join-Path $remote 'Device.json'
        $enrollmentPath=Join-Path $starter 'starter-enrollment.v1'
        & $script:Core {param($p,$r) Assert-CafeManagedPath $p; Assert-CafeManagedPath $r} $pairPath $enrollmentPath
        $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
        $enrollment=[IO.FileStream]::new($enrollmentPath,'Open','Read','Read')
        $pairTag=& $script:Provision {param($p) Get-ArtifactHash (Read-Artifact $p 16KB)} $pairPath
        if($Authorization.PairTag -cne $pairTag -or -not [CafeBootstrapIdentity]::SingleRegular($pair.SafeFileHandle) -or
           -not [CafeBootstrapIdentity]::SingleRegular($enrollment.SafeFileHandle) -or
           -not (Read-CafeStarterFixedActiveReceipt $starter $owner $controllerSha $pairTag)){return 'NotReady'}
        $ledger=Join-Path $starter 'UsedRequests'
        $arm=Join-Path $starter 'RunAttempts'
        # Future enrollment initializes these fixed folders. This entry
        # cannot create them for an unconfigured or removed Starter.
        & $script:Core {param($p,$q) Assert-CafeManagedPath $p -Directory; Assert-CafeManagedPath $q -Directory} $ledger $arm
        $used=Join-Path $ledger ($RequestId+'.used')
        $prior=& $script:Provision {param($p) return ,(Read-Artifact $p 16)} $used
        if([Text.Encoding]::UTF8.GetString($prior) -cne 'consumed'){return 'NotReady'}
        $fresh={
            if(-not (& $FreshLocalAuthorization) -or
               (& $script:Sessions {Get-CafeObservedInteractiveSession}) -cne 'SingleObservedInteractiveSession'){return $false}
            if(Test-CafeLegacyStarterBlocksNewSetup $remote){return $false}
            foreach($path in @((Join-Path $starter 'StarterOff'),(Join-Path $remote 'UnpairPending'))){
                if(& $script:Core {param($p) Test-CafeManagedExists $p} $path){return $false}
            }
            $self=[Diagnostics.Process]::GetCurrentProcess()
            try{$session=$self.SessionId}finally{$self.Dispose()}
            foreach($p in @(Get-Process cs2 -ErrorAction SilentlyContinue)){
                try{if(-not $p.HasExited -and $p.SessionId -eq $session){return $false}}finally{$p.Dispose()}
            }
            return $true
        }
        $scheduler=New-Object -ComObject 'Schedule.Service'
        $scheduler.Connect()
        $folder=$scheduler.GetFolder('\')
        $normalize={
            param($registeredXml)
            $temporary=$scheduler.NewTask(0) # Parser only; never register.
            $temporary.XmlText=$registeredXml
            return ([string]$temporary.XmlText)
        }.GetNewClosure()
        $observe={
            & $script:Route {
                param($f,$p,$n)
                $obs=Get-CafeNativeSignInObservation $f $p $n
                $entry=Get-CafeNativeSignInTask $f
                if(-not $obs -or -not $entry -or
                   (ConvertTo-CafeRouteSnapshot ([string]$entry.Xml) ([string]$entry.GetSecurityDescriptor(7))) -cne $obs.Snapshot){return}
                return @{Snapshot=$obs.Snapshot;State=[int]$entry.State;RunLevel=$obs.RunLevel;
                         MultipleInstances=[int]$entry.Definition.Settings.MultipleInstances;
                         Enabled=[bool]$entry.Enabled;AllowDemandStart=[bool]$entry.Definition.Settings.AllowDemandStart}
            } $folder $policy $normalize
        }
        $consume={
            $name=Join-Path $arm ($RequestId+'.attempted')
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $name
            try{$mark=[IO.FileStream]::new($name,'CreateNew','Write','None')}catch [IO.IOException]{return 'Unavailable'}
            try{
                $mark.WriteByte(1)
                $mark.Flush($true)
                return 'ConsumedNew'
            }finally{$mark.Dispose()}
        }
        $run={
            & $script:Route {
                param($f,$p,$expected)
                $entry=Get-CafeNativeSignInTask $f
                if(-not $entry -or [int]$entry.State -ne 3 -or -not $entry.Enabled -or
                   (ConvertTo-CafeRouteSnapshot ([string]$entry.Xml) ([string]$entry.GetSecurityDescriptor(7))) -cne $expected){return}
                $definition=$entry.Definition
                if([int]$definition.Principal.RunLevel -ne 0 -or [int]$definition.Settings.MultipleInstances -ne 2 -or
                   -not $definition.Settings.AllowDemandStart){return}
                $running=$entry.Run($null)
                if($running){return 'Requested'}
            } $folder $policy $journal.after
        }
        return (Invoke-CafeStarterFixedTaskOnceCore $journal.after $fresh $observe $consume $run)
    }catch{return 'NotReady'}
    finally{if($enrollment){$enrollment.Dispose()};if($pair){$pair.Dispose()};if($controller){$controller.Dispose()}}
}

Export-ModuleMember -Function @()
