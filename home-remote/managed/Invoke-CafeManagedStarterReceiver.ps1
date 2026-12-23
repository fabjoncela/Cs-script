#Requires -Version 5.1
# Fixed worker embedded in CafeHomeStartBroker.exe. Never accepts arbitrary
# commands or a caller-selected origin, account, task, slot or network route.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf=[Text.UTF8Encoding]::new($false,$true)
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$script:SignIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
$script:Fixed=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFixedTask.psm1') -PassThru -DisableNameChecking
$script:Life=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterQuitLifecycle.psm1') -PassThru -DisableNameChecking
$script:Heartbeat=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterHeartbeat.psm1') -PassThru -DisableNameChecking
$script:State=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
$script:HomeState=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -PassThru -DisableNameChecking
$script:Poll=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterPoll.psm1') -PassThru -DisableNameChecking
$script:Local=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStarterNative.psm1') -PassThru -DisableNameChecking
$script:Protocol=Import-Module (Join-Path $PSScriptRoot '../start-broker-review/CafeHomeStartBrokerIteration.psm1') -PassThru -DisableNameChecking
$script:Proof=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
Add-Type -AssemblyName System.Security

function Get-CafeManagedStarterDigest([string]$Path,[int]$Max){
    & $script:Provision {param($p,$m) Get-ArtifactHash (Read-Artifact $p $m)} $Path $Max
}

function Read-CafeManagedStarterToken($Context) {
    $name=Join-Path $Context.Root 'starter-scoped.v1'
    $blob=& $script:Provision {param($p) return ,(Read-Artifact $p 12KB)} $name
    $entropy=$script:Utf.GetBytes(('CafeGitHubStarterScoped-v1|{0}|{1}|{2}|{3}' -f $Context.Root.ToUpperInvariant(),$Context.Owner,$Context.Controller,$Context.PairTag))
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($blob,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $text=$script:Utf.GetString($clear)
        $r=ConvertFrom-Json -InputObject $text
        $canonical=[ordered]@{schema=1;scope='CafeGitHubHomeStarterScoped';owner=$Context.Owner;controller=$Context.Controller;pairTag=$Context.PairTag;origin=$r.origin;token=$r.token}
        if((ConvertTo-Json -InputObject $canonical -Compress) -cne $text -or $r.origin -isnot [string] -or
           $r.token -isnot [string] -or $r.token -cnotmatch '\A[A-Za-z0-9_-]{43}\z'){return}
        $null=& $script:Protocol {param($o) ConvertTo-CafeStarterOrigin $o} $r.origin
        $secret=[Security.SecureString]::new()
        foreach($c in $r.token.ToCharArray()){$secret.AppendChar($c)}
        $secret.MakeReadOnly()
        return @{Origin=$r.origin;Secret=$secret}
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}

function Get-CafeStarterReceiverCredentialAndSelection($Context,$HomeBoot,[string]$TrialNonce=''){
    $enrollment=& $script:Fixed {param($c) Read-CafeStarterFixedActiveReceipt $c.Root $c.Owner $c.Controller $c.PairTag} $Context
    if(-not $enrollment){return}
    $stateEntropy=$script:Utf.GetBytes(('CafeGitHubStarterUpdate-v1|{0}|{1}|{2}|{3}' -f $Context.Root.ToUpperInvariant(),$Context.Controller,$Context.PairTag,$enrollment.seedSha))
    $selection=@{Root=$Context.Root;File=(Join-Path $Context.Root 'starter-update-state.v1');Entropy=$stateEntropy;BaseVersion=$enrollment.version;BaseSource=$enrollment.source}
    $record=& $script:HomeState {param($c) Invoke-UpdateTransition $c Read '' '' ''} $selection
    if($TrialNonce){
        if($TrialNonce -cnotmatch '\A[a-f0-9]{64}\z' -or $record.Pending -cne $Context.Version -or $record.Nonce -cne $TrialNonce){return}
        $expectedVersion=$record.Pending
        $expectedSource=$record.PendingSource
    }else{
        if($record.Active -cne $Context.Version -or $record.Pending){return}
        $expectedVersion=$record.Active
        $expectedSource=$record.Source
    }
    $proof=& $script:Proof {
        param($c,$sha,$boot)
        Open-CafeVerifiedImmutableStarterInputs -Version $c.Version -MinimumVersion '2026.12.23.1' -ReleaseDirectory $c.Slot -VerifierPath $boot.verifierPath -TrustedRootPath $boot.rootPath -IndependentVerifierSha256 $boot.verifier -IndependentRootSha256 $boot.root
    } $Context $expectedSource $HomeBoot
    if(-not $proof -or $proof.Version -cne $expectedVersion -or $proof.SourceSha -cne $expectedSource){return}
    $proofImage=& $script:Core {param($b) Get-CafeManagedSHA $b} $proof.Payload['CafeHomeStartBroker.exe']
    if($proofImage -cne $Context.ExeSha -or ($expectedVersion -ceq $enrollment.version -and $proofImage -cne $enrollment.seedSha)){return}
    $Context.CredentialSha=Get-CafeManagedStarterDigest (Join-Path $Context.Root 'starter-scoped.v1') 12KB
    $cred=Read-CafeManagedStarterToken $Context
    if(-not $cred){return}
    return @{Credential=$cred;Selection=$selection;Source=$expectedSource}
}

function Invoke-CafeStarterDormantNativeTrial($Context,$HomeBoot,[string]$Managed,[string]$Remote,
    [string]$PairPath,[Diagnostics.Process]$Native,[string]$Nonce){
    $pairFile=$null;$slot=$null;$cred=$null;$trialFence=$null
    try{
        if($Nonce -cnotmatch '\A[a-f0-9]{64}\z' -or $Native.HasExited){return 65}
        $prep=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
        $still={
            try{
                return (-not $Native.HasExited -and
                    (& $prep {param($a,$b) Test-CafeStarterDormantBoundState $a $b} $Context.Root $Remote) -and
                    (Get-CafeManagedStarterDigest $PairPath 16KB) -ceq $Context.PairTag)
            }catch{return $false}
        }
        & $script:Core {param($p) Assert-CafeManagedPath $p} $PairPath
        $pairFile=[IO.FileStream]::new($PairPath,'Open','Read','Read')
        $verify={
            param($v,$folder)
            & $script:Proof {
                param($x,$f,$b)
                Open-CafeVerifiedImmutableStarterInputs -Version $x -MinimumVersion '2026.12.23.1' -ReleaseDirectory $f -VerifierPath $b.verifierPath -TrustedRootPath $b.rootPath -IndependentVerifierSha256 $b.verifier -IndependentRootSha256 $b.root
            } $v $folder $HomeBoot
        }
        $slot=& $prep {param($m,$r,$b,$p,$v,$c) Open-CafeStarterRetainedDormantAtRoot $m $r $b $p $v $c} $Managed $Remote $HomeBoot $pairFile $verify $still
        if(-not $slot -or $slot.Version -cne $Context.Version -or
           $slot.ExeSha -cne $Context.ExeSha -or -not (& $still)){return 65}
        $trialLock=Join-Path $Context.Root 'starter-loop.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $trialLock
        $trialFence=[IO.FileStream]::new($trialLock,'OpenOrCreate','ReadWrite','None')
        if(-not [CafeBootstrapIdentity]::SingleRegular($trialFence.SafeFileHandle)){return 65}
        $cred=Read-CafeManagedStarterToken $Context
        if(-not $cred -or -not (& $still)){return 65}
        # This opcode cannot dispatch, consume a grant, or advertise ready.
        # Success proves the exact inert receiver, current pairing, valid
        # start-only credential, private route and one not-ready response.
        $reply=& $script:Protocol {param($o,$t) Send-CafeStarterPoll $o $t $false} $cred.Origin $cred.Secret
        if(-not $reply -or $null -ne $reply.start -or -not (& $still)){return 66}
        [Console]::WriteLine((@('CafeHomeStarterTrialReady-v1',$Nonce,$slot.Version,
            $Native.Id.ToString([Globalization.CultureInfo]::InvariantCulture),$slot.ExeSha,
            $slot.SourceSha,$Context.PairTag) -join '|'))
        return 0
    }catch{return 66}
    finally{
        if($cred){$cred.Secret.Dispose()}
        if($trialFence){$trialFence.Dispose()}
        if($slot){$slot.Dispose()}
        if($pairFile){$pairFile.Dispose()}
    }
}

function Invoke-CafeStarterUpdateNativeTrial($Context,$HomeBoot,[string]$Remote,[string]$PairPath,[Diagnostics.Process]$Native,[string]$Nonce){
    $selected=$null;$lease=$null
    try{
        $selected=Get-CafeStarterReceiverCredentialAndSelection $Context $HomeBoot $Nonce
        if(-not $selected){return 65}
        $still={
            if($Native.HasExited -or (& $script:State {param($a,$b) Test-CafeStarterLocalOff $a $b} $Context.Root $Remote) -or
                (Get-CafeManagedStarterDigest $PairPath 16KB) -cne $Context.PairTag){return $false}
            $s=& $script:HomeState {param($c) Invoke-UpdateTransition $c Read '' '' ''} $selected.Selection
            return ($s.Pending -ceq $Context.Version -and $s.PendingSource -ceq $selected.Source -and $s.Nonce -ceq $Nonce)
        }
        if(-not (& $still)){return 65}
        $lockPath=Join-Path $Context.Root 'starter-loop.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $lockPath
        $lease=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
        if(-not [CafeBootstrapIdentity]::SingleRegular($lease.SafeFileHandle)){return 65}
        $reply=& $script:Protocol {param($o,$t) Send-CafeStarterPoll $o $t $false} $selected.Credential.Origin $selected.Credential.Secret
        if(-not $reply -or $null -ne $reply.start -or -not (& $still)){return 66}
        [Console]::WriteLine((@('CafeHomeStarterTrialReady-v1',$Nonce,$Context.Version,
            $Native.Id.ToString([Globalization.CultureInfo]::InvariantCulture),$Context.ExeSha,$selected.Source,$Context.PairTag) -join '|'))
        return 0
    }catch{return 66}
    finally{
        if($selected){$selected.Credential.Secret.Dispose()}
        if($lease){$lease.Dispose()}
    }
}

function Invoke-CafeManagedStarterWorker {
    $fence=$null;$hostProcess=$null;$hostImage=$null;$token=$null;$signal=$null
    try{
        if($env:CAFE_STARTER_PARENT -cnotmatch '\A[1-9][0-9]{0,9}\z' -or
           $env:CAFE_STARTER_HOST_VERSION -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){return 65}
        $id=& $script:Local {Get-CafeStarterCurrentIdentity}
        $bootScope=& $script:Local {param($x) Get-CafeStarterBootScope $x} $id
        $managedHomeRoot=& $script:SignIn {Get-CafeHomeSignInJournalContext}
        $root=Join-Path $managedHomeRoot.Root 'HomeStarter'
        $remote=Join-Path ([IO.Path]::GetDirectoryName($managedHomeRoot.Root)) 'HomeRemote'
        if(& $script:State {param($a,$b) Test-CafeStarterLocalOff $a $b} $root $remote){return 65}
        $legacy=Join-Path $remote 'StartBroker'
        if(& $script:Core {param($p) Test-CafeManagedExists $p} $legacy){return 65}
        $slot=Join-Path $root ('slots\'+$env:CAFE_STARTER_HOST_VERSION)
        $exe=Join-Path $slot 'CafeHomeStartBroker.exe'
        $hostProcess=[Diagnostics.Process]::GetProcessById([int]$env:CAFE_STARTER_PARENT)
        $started=$hostProcess.StartTime.ToUniversalTime().Ticks
        if($hostProcess.SessionId -ne $id.Session -or $hostProcess.MainModule.FileName -ine $exe){return 65}
        $hostImage=[IO.FileStream]::new($exe,'Open','Read','Read')
        $imageHash=Get-CafeManagedStarterDigest $exe 12MB
        if(-not [CafeBootstrapIdentity]::SingleRegular($hostImage.SafeFileHandle)){return 65}
        $controller=Join-Path $managedHomeRoot.Root 'entry\CafeManagedUpdateHost.exe'
        $controllerSha=Get-CafeManagedStarterDigest $controller 24MB
        $boot=& $script:SignIn {param($c,$o,$s) Read-CafeGitHubHomeBootReceipt $c $o $s} $managedHomeRoot $id.Owner $controllerSha
        $pairPath=Join-Path $remote 'Device.json'
        $pair=Get-CafeManagedStarterDigest $pairPath 16KB
        $ctx=@{Root=$root;Slot=$slot;Version=$env:CAFE_STARTER_HOST_VERSION;ExeSha=$imageHash;Owner=$id.Owner;Controller=$controllerSha;
            PairTag=$pair;Boot=$bootScope;Logon=$id.Logon;Session=$id.Session}
        if($env:CAFE_STARTER_TRIAL_NONCE){
            if(& $script:Core {param($p) Test-CafeManagedExists $p} (Join-Path $root 'starter-enrollment.v1')){
                return Invoke-CafeStarterUpdateNativeTrial $ctx $boot $remote $pairPath $hostProcess $env:CAFE_STARTER_TRIAL_NONCE
            }
            return Invoke-CafeStarterDormantNativeTrial $ctx $boot $managedHomeRoot.Root $remote $pairPath $hostProcess $env:CAFE_STARTER_TRIAL_NONCE
        }
        $selected=Get-CafeStarterReceiverCredentialAndSelection $ctx $boot
        if(-not $selected){return 65}
        $token=$selected.Credential.Secret
        $loopLock=Join-Path $root 'starter-loop.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $loopLock
        $fence=[IO.FileStream]::new($loopLock,'OpenOrCreate','ReadWrite','None')
        if(-not [CafeBootstrapIdentity]::SingleRegular($fence.SafeFileHandle)){return 65}
        $auth=@{Status='ManagedStarterLocalAuthorizationHeld';PairTag=$pair;Owner=$ctx.Owner;Controller=$controllerSha;
            Origin=$selected.Credential.Origin;LoopFence=$fence}
        $fresh={
            try{
                if($hostProcess.HasExited -or $hostProcess.StartTime.ToUniversalTime().Ticks -ne $started -or
                    (& $script:State {param($a,$b) Test-CafeStarterLocalOff $a $b} $root $remote) -or
                    (& $script:Core {param($p) Test-CafeManagedExists $p} $legacy)){return $false}
                $state=& $script:HomeState {param($c) Invoke-UpdateTransition $c Read '' '' ''} $selected.Selection
                return (-not $state.Pending -and $state.Active -ceq $ctx.Version -and $state.Source -ceq $selected.Source -and
                    (Get-CafeManagedStarterDigest $pairPath 16KB) -ceq $ctx.PairTag -and
                    (Get-CafeManagedStarterDigest $controller 24MB) -ceq $ctx.Controller -and
                    (Get-CafeManagedStarterDigest (Join-Path $root 'starter-scoped.v1') 12KB) -ceq $ctx.CredentialSha -and
                    (& $script:Fixed {param($c) Read-CafeStarterFixedActiveReceipt $c.Root $c.Owner $c.Controller $c.PairTag} $ctx))
            }catch{return $false}
        }
        $exitCheck={
            param($agentId,$agentStarted)
            $controllerGate=$null
            try{
                $p=Get-Process -Id $agentId -ErrorAction SilentlyContinue
                if($p){try{if(-not $p.HasExited -and $p.StartTime.ToUniversalTime().Ticks -eq $agentStarted){return $false}}finally{$p.Dispose()}}
                if(-not (& $script:Local {param($s) Test-CafeStarterDesktop $s} $id.Session)){return $false}
                $cs=@(Get-Process -Name cs2 -ErrorAction SilentlyContinue)
                try{if($cs.Count){return $false}}finally{foreach($item in $cs){$item.Dispose()}}
                $handoff=Join-Path $managedHomeRoot.Root 'github-home-handoff.lock'
                & $script:Core {param($p) Assert-CafeManagedPath $p} $handoff
                $controllerGate=[IO.FileStream]::new($handoff,'Open','ReadWrite','None')
                return [CafeBootstrapIdentity]::SingleRegular($controllerGate.SafeFileHandle)
            }catch{return $false}
            finally{if($controllerGate){$controllerGate.Dispose()}}
        }
        $armedEpoch={& $script:Life {param($c,$a,$e) Get-CafeManagedStarterArmedEpoch $c $a $e} $ctx $fresh $exitCheck}
        $reserve={
            param($request)
            if($request -cnotmatch '\A[A-Za-z0-9_-]{43}\z' -or -not (& $fresh)){return}
            $arm=& $script:Life {param($c) Read-CafeManagedStarterLifecycle $c} $ctx
            if(-not $arm -or $arm.status -cne 'QuitArmed' -or (& $armedEpoch) -cne $arm.epoch){return}
            $mark=Join-Path $root ('UsedRequests\'+$request+'.used')
            $evidence={
                $bytes=& $script:Provision {param($p) return ,(Read-Artifact $p 16)} $mark
                return @{RequestAlreadyRecorded=($script:Utf.GetString($bytes) -ceq 'consumed');
                         PreviousAgentExited=[bool](& $exitCheck $arm.agent $arm.agentStarted)}
            }
            $receipt=& $script:Life {
                param($c,$a,$f,$e)
                Invoke-CafeManagedStarterLifecycleTransition $c ReserveStartAttempt $a.agent $a.agentStarted $a.epoch $f $e
            } $ctx $arm $fresh $evidence
            if(-not $receipt -or $receipt.status -cne 'StartAttempted'){return}
            $read=& $script:Life {Get-Command Read-CafeManagedStarterLifecycle}
            $activeCheck=$fresh
            $stoppedCheck=$exitCheck
            $context=$ctx
            return {
                if(-not (& $activeCheck) -or -not (& $stoppedCheck $receipt.agent $receipt.agentStarted)){return $false}
                $current=& $read $context
                return ($current.status -ceq 'StartAttempted' -and $current.epoch -ceq $receipt.epoch)
            }.GetNewClosure()
        }
        $ready={
            $epoch=& $armedEpoch
            $taskReady=($epoch -and (& $script:Fixed {param($a) Test-CafeManagedStarterFixedTaskReady $a} $auth))
            return [pscustomobject]@{pairTag=$ctx.PairTag;epoch=$(if($epoch){$epoch}else{'0'*32});localHomeAllowed=[bool](& $fresh);
                eligibleWindowsSession=[bool]$epoch;workerState=$(if($epoch){'StoppedVerified'}else{'Unknown'});
                noCS2OrJob=[bool]$epoch;exactSignedLocalStart=[bool]$taskReady}
        }
        # Trial activation is separate. This worker can run an already
        # independently enrolled, protected slot, never a dormant seed.
        $signal=[Threading.ManualResetEvent]::new($false)
        $metrics=@{Last=[DateTime]::MinValue}
        $health={
            if(([DateTime]::UtcNow-$metrics.Last).TotalSeconds -lt 8 -or -not (& $fresh)){return}
            & $script:Heartbeat {param($c,$p,$l) Write-CafeStarterHeartbeat $c $p $l} $ctx $hostProcess $fence
            $metrics.Last=[DateTime]::UtcNow
        }
        $completed={
            if(-not (& $fresh)){return $false}
            $record=& $script:Life {param($c) Read-CafeManagedStarterLifecycle $c} $ctx
            return ($record -and $record.status -ceq 'StartAttempted')
        }
        $null=& $script:Poll {
            param($a,$tok,$s,$p,$f,$armed,$reserve,$beat,$done)
            Invoke-CafeManagedStarterReceiverLoop $a $tok $s $p $f $armed $reserve $done $beat
        } $auth $token $signal $ready $fresh $armedEpoch $reserve $health $completed
        return 0
    }catch{return 66}
    finally{
        if($signal){$signal.Dispose()}
        if($token){$token.Dispose()}
        if($fence){$fence.Dispose()}
        if($hostImage){$hostImage.Dispose()}
        if($hostProcess){$hostProcess.Dispose()}
    }
}
exit (Invoke-CafeManagedStarterWorker)
