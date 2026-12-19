#Requires -Version 5.1
# Fixed entry launched only by the pinned Home Starter executable.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($args.Count -ne 0 -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){exit 64}
$approval=$null
$token=$null
$loopLease=$null
$agentLease=$null
$parent=$null
try{
    $edition=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerApproval.psm1') -DisableNameChecking -PassThru
    $runtime=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerIteration.psm1') -DisableNameChecking -PassThru
    Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterNative.psm1') -DisableNameChecking
    $artifact=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
    $identity=Get-CafeStarterCurrentIdentity
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){exit 65}
    $homeRoot=Join-Path $local 'CafeLauncher\HomeRemote'
    $root=Join-Path $homeRoot 'StartBroker'
    $installed=Join-Path $root 'CafeHomeStartBroker.exe'
    $pin=[string]$env:CAFE_STARTER_PUBLISHER_PIN
    $version=[string]$env:CAFE_STARTER_VERSION
    $knownAgent=[string]$env:CAFE_STARTER_AGENT_DIGEST
    if($pin -cnotmatch '\A[a-f0-9]{64}\z' -or $version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $knownAgent -cnotmatch '\A[a-f0-9]{64}\z'){exit 65}
    $parentId=0
    if(-not [int]::TryParse([string]$env:CAFE_STARTER_PARENT,[ref]$parentId) -or $parentId -le 4){exit 65}
    $own=Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId='+$PID) -ErrorAction Stop
    if([int]$own.ParentProcessId -ne $parentId){exit 65}
    $parent=[Diagnostics.Process]::GetProcessById($parentId)
    $record=Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId='+$parentId) -ErrorAction Stop
    $owner=Invoke-CimMethod -InputObject $record -MethodName GetOwnerSid -ErrorAction Stop
    if($parent.HasExited -or $parent.SessionId -ne $identity.Session -or $parent.MainModule.FileName -ine $installed -or
       $owner.ReturnValue -ne 0 -or $owner.Sid -cne $identity.Owner){exit 65}
    # Independently installed consent is CurrentUser protected and tied to
    # this verified starter build, the exact staged agent and current pairing.
    # This entry cannot write consent, enrollment or lifecycle records.
    $policy=@{Home=$homeRoot;Root=$root;Owner=$identity.Owner;Logon=$identity.Logon;Session=$identity.Session;Version=$version;BootScope=(Get-CafeStarterBootScope $identity)}
    if(-not (Test-CafeStarterLocalSwitch $policy)){exit 67}
    $consentRaw=Read-CafeStarterLocalEnvelope $root 'consent' $identity.Owner $version
    $consent=ConvertFrom-CafeStarterLocalRecord $consentRaw @('schema','scope','ownerSid','pairTag','origin','agentSha256','enabled')
    $policy.PairTag=Get-CafeStarterPairTag $homeRoot
    if($consent.schema -isnot [int] -or $consent.schema -ne 1 -or $consent.scope -cne 'CafeHomeStarterConsent' -or
       $consent.enabled -isnot [bool] -or -not $consent.enabled -or $consent.ownerSid -cne $identity.Owner -or
       $consent.pairTag -cne $policy.PairTag -or $consent.agentSha256 -cne $knownAgent -or $consent.origin -isnot [string]){exit 67}
    $approval=Open-CafeHomeStartBroker -AuthorizedWindowsOwnerSid $identity.Owner -IndependentPublisherPin $pin -ExpectedInstalledVersion $version -ExplicitLocalOptIn
    if($approval.Executable -ine $installed -or $approval.Action -cne 'start-home-agent'){exit 65}

    $origin=$consent.origin
    $token=& $runtime {param($r,$o,$tag,$owner) Open-CafeStarterScopedCredential $r $o $tag $owner} $root $origin $policy.PairTag $policy.Owner
    $lockPath=Join-Path $root 'starter-loop.lock'
    $null=& $artifact {param($path) Resolve-Artifact $path $false $true} $lockPath
    $loopLease=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
    $policy.Path=Join-Path $homeRoot ('HomeRemote-'+$knownAgent+'.ps1')
    $agentPath=& $artifact {param($path) Resolve-Artifact $path $false} $policy.Path
    $agentLease=[IO.FileStream]::new($agentPath,'Open','Read','Read')
    if(-not [CafeBootstrapIdentity]::SingleRegular($agentLease.SafeFileHandle) -or $agentLease.Length -lt 1 -or $agentLease.Length -gt 1MB){exit 67}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$agentDigest=[BitConverter]::ToString($sha.ComputeHash($agentLease)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    if($agentDigest -cne $knownAgent){exit 67}
    $last=@{Probe=$null}
    $readEligibility=$ExecutionContext.InvokeCommand.GetCommand('Get-CafeStarterLocalEligibility','Function')
    $fixedLaunchInfo=$ExecutionContext.InvokeCommand.GetCommand('New-CafeStarterFixedLaunchInfo','Function')
    $probe={
        $current=& $readEligibility $policy
        $last.Probe=$current
        return $current
    }.GetNewClosure()
    $transport={
        param($o,$bearer,$ready)
        return (& $runtime {param($origin,$bearer,$ready) Send-CafeStarterPoll $origin $bearer $ready} $o $bearer $ready)
    }.GetNewClosure()
    $consume={
        param($id)
        return (& $runtime {param($r,$id) Add-CafeStarterConsumeReceipt $r $id} $root $id)
    }.GetNewClosure()
    $launch={
        $applyFence=$null
        try{
            # Serialize final process creation with the authenticated local
            # Settings Off barrier. A busy/untrusted fence consumes no extra
            # action and never retries the already-consumed request.
            $path=& $artifact {param($r) Resolve-Artifact (Join-Path $r 'starter-settings.lock') $false $true} $root
            $applyFence=[IO.FileStream]::new($path,'OpenOrCreate','ReadWrite','None')
            if(-not [CafeBootstrapIdentity]::SingleRegular($applyFence.SafeFileHandle)){return $false}
            $now=& $readEligibility $policy
            if($null -eq $last.Probe -or $now.epoch -cne $last.Probe.epoch -or -not $now.localHomeAllowed -or
               -not $now.eligibleWindowsSession -or $now.workerState -cne 'StoppedVerified' -or -not $now.noCS2OrJob){return $false}
            $seen=& $artifact {
                param($path)
                $b=Read-Artifact $path 1MB
                return (Get-ArtifactHash $b)
            } $policy.Path
            if($seen -cne $knownAgent){return $false}
            $pi=& $fixedLaunchInfo $knownAgent
            $child=[Diagnostics.Process]::Start($pi)
            if(-not $child){return $false}
            $child.Dispose()
            return $true
        }catch{return $false}
        finally{if($applyFence){$applyFence.Dispose()}}
    }.GetNewClosure()
    $state=@{}
    while(-not $parent.HasExited -and (Test-CafeStarterLocalSwitch $policy)){
        if((Get-CafeStarterPairTag $homeRoot) -cne $policy.PairTag){break}
        $params=@{ApprovedPrivateOrigin=$origin;ExpectedPairTag=$policy.PairTag;ScopedToken=$token;LocalState=$state
            Probe=$probe;Transport=$transport;Consume=$consume;StartFixedVerifiedAgent=$launch}
        $outcome=Invoke-CafeStarterIteration @params
        if($outcome -ceq 'DisabledLocally'){break}
        # Periodic fresh polls only. Never retry a dispatched operation.
        $pause=if($outcome -cin @('LaunchRequestedAwaitAgent','ConsumedOutcomeUnknown')){10000}else{3000}
        Start-Sleep -Milliseconds $pause
    }
    exit 0
}catch{exit 70}
finally{
    if($loopLease){$loopLease.Dispose()}
    if($agentLease){$agentLease.Dispose()}
    if($token){$token.Dispose()}
    if($approval){$approval.Lease.Dispose()}
    if($parent){$parent.Dispose()}
}
