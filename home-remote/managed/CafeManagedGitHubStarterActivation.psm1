#Requires -Version 5.1
# Authoritative writer for independently verified, Windows-local enrollment.
# It accepts only a freshly scoped Start capability, not the full pairing token.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -DisableNameChecking
$script:Utf=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security

function Write-CafeManagedStarterProtectedNew([string]$Root,[string]$Leaf,[byte[]]$Body,[byte[]]$Entropy){
    if([IO.Path]::GetFileName($Root) -cne 'HomeStarter' -or $Leaf -cnotin @('starter-scoped.v1','starter-enrollment.v1')){throw 'Invalid fixed Starter enrollment output.'}
    $target=Join-Path $Root $Leaf
    & $script:Core {param($p,$f) Assert-CafeManagedPath $p -Directory; Assert-CafeManagedPath $f -MayBeMissing} $Root $target
    $data=[Security.Cryptography.ProtectedData]::Protect($Body,$Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $tmp=Join-Path $Root ('.starter-enroll-'+[guid]::NewGuid().ToString('N'))
    $hold=[IO.FileStream]::new($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
    try{
        try{$hold.Write($data,0,$data.Length);$hold.Flush($true)}finally{$hold.Dispose()}
        [IO.File]::Move($tmp,$target)
    }finally{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}
}

function Initialize-CafeManagedStarterProofEnrollment($Authority,$Slot,
    [Security.SecureString]$NewScopedToken,[scriptblock]$HasCurrentLocalConsent,[scriptblock]$ObserveExactNativeHealth){
    $lease=$null;$scopedWritten=$false
    try{
        if(-not $Authority -or $Authority.Status -cne 'VerifiedLocalStarterEnrollmentAuthorized' -or
           $Authority.Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $Authority.Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Authority.PairTag -cnotmatch '\A[a-f0-9]{64}\z' -or
           $Authority.Origin -cnotmatch '\Ahttps://[a-z0-9-]+\.[a-z0-9-]+\.ts\.net(?::[1-9][0-9]{0,4})?\z' -or
           $NewScopedToken -isnot [Security.SecureString] -or -not $NewScopedToken.IsReadOnly() -or $NewScopedToken.Length -ne 43 -or
           -not $Slot -or $Slot.Status -cne 'DormantSeedProofVerifiedHeld' -or $Slot.Family -cne 'Starter' -or
           $Slot.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or $Slot.ExeSha -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not (& $HasCurrentLocalConsent)){return 'NotAuthorized'}
        $root=$Authority.Root
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Slot.Version
        $exe=Join-Path $root ('slots\'+$Slot.Version+'\CafeHomeStartBroker.exe')
        if($Slot.Exe -isnot [IO.FileStream] -or $Slot.Exe.Name -ine $exe -or
           -not $Slot.Exe.CanRead -or $Slot.Exe.CanWrite){return 'NotAuthorized'}
        $guard=Join-Path $root 'starter-activation.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $guard
        $lease=[IO.FileStream]::new($guard,'OpenOrCreate','ReadWrite','None')
        foreach($name in @('starter-scoped.v1','starter-enrollment.v1','StarterOff')){
            if(& $script:Core {param($p) Test-CafeManagedExists $p} (Join-Path $root $name)){return 'AlreadyExistsOrOff'}
        }
        if(-not (& $HasCurrentLocalConsent)){return 'NotAuthorized'}
        $literal=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($NewScopedToken)
        try{
            $value=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($literal)
            if($value -cnotmatch '\A[A-Za-z0-9_-]{43}\z'){return 'NotAuthorized'}
            $row=[ordered]@{schema=1;scope='CafeGitHubHomeStarterScoped';owner=$Authority.Owner;controller=$Authority.Controller;
                pairTag=$Authority.PairTag;origin=$Authority.Origin;token=$value}
            $tokenBytes=$script:Utf.GetBytes((ConvertTo-Json -InputObject $row -Compress))
        }finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($literal);$value=$null;$row=$null}
        $bind=('{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$Authority.Owner,$Authority.Controller,$Authority.PairTag)
        try{Write-CafeManagedStarterProtectedNew $root 'starter-scoped.v1' $tokenBytes ($script:Utf.GetBytes('CafeGitHubStarterScoped-v1|'+$bind))}
        finally{[Array]::Clear($tokenBytes,0,$tokenBytes.Length)}
        $scopedWritten=$true
        if(-not (& $HasCurrentLocalConsent) -or [IO.File]::Exists((Join-Path $root 'StarterOff'))){return 'ScopedReceiptInert'}
        $nonce=[guid]::NewGuid().ToString('N')+[guid]::NewGuid().ToString('N')
        # The scoped receipt alone is inert. Only a current, exact native
        # false-ready poll may promote the protected enrollment.
        $w=& $ObserveExactNativeHealth $Slot $nonce
        if(-not $w -or $w.Status -cne 'ObservedExactStarterReceiverReady' -or $w.Version -cne $Slot.Version -or
           $w.SourceSha -cne $Slot.SourceSha -or $w.ExeSha -cne $Slot.ExeSha -or $w.PairTag -cne $Authority.PairTag -or
           $w.Nonce -cne $nonce -or $w.ReadyWithoutStart -isnot [bool] -or -not $w.ReadyWithoutStart -or
           -not (& $HasCurrentLocalConsent) -or [IO.File]::Exists((Join-Path $root 'StarterOff'))){return 'LiveReceiverNotVerified'}
        foreach($name in @('UsedRequests','RunAttempts')){
            $ledger=Join-Path $root $name
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $ledger
            if([IO.Directory]::Exists($ledger) -or [IO.File]::Exists($ledger)){return 'ScopedReceiptInert'}
            $null=[IO.Directory]::CreateDirectory($ledger)
        }
        if(-not (& $HasCurrentLocalConsent) -or [IO.File]::Exists((Join-Path $root 'StarterOff'))){return 'ScopedReceiptInert'}
        $enroll=[ordered]@{schema=1;scope='CafeGitHubHomeStarterEnrollment';owner=$Authority.Owner;controller=$Authority.Controller;pairTag=$Authority.PairTag;
            protocol='VerifiedHomeStarterHostV1';version=$Slot.Version;source=$Slot.SourceSha;seedSha=$Slot.ExeSha}
        Write-CafeManagedStarterProtectedNew $root 'starter-enrollment.v1' ($script:Utf.GetBytes((ConvertTo-Json -InputObject $enroll -Compress))) ($script:Utf.GetBytes('CafeGitHubStarterEnrollment-v1|'+$bind))
        return 'ProtectedStarterEnrollmentCommitted'
    }catch{
        if($scopedWritten){return 'ScopedReceiptInert'}
        return 'EnrollmentUnconfirmed'
    }finally{if($lease){$lease.Dispose()}}
}
function Invoke-CafeManagedStarterActivationFromVerifiedLocalConsent($Authority,$Seed,[Security.SecureString]$NewScopedToken,
    [scriptblock]$StillOwnsVerifiedLocalConsent){
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
    $probe=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterNativeProbe.psm1') -PassThru -DisableNameChecking
    $op=& $probe {Get-Command Invoke-CafeHeldStarterNativeTrial}
    $native={param($slot,$nonce) & $op $slot $nonce $StillOwnsVerifiedLocalConsent}.GetNewClosure()
    return Initialize-CafeManagedStarterProofEnrollment $Authority $Seed $NewScopedToken $StillOwnsVerifiedLocalConsent $native
}
function Invoke-CafeManagedStarterLocalSetup($Authority,$Seed,[IO.FileStream]$VerifiedController,
    [scriptblock]$ConfirmLocal,[scriptblock]$VerifyCurrentPair,[scriptblock]$OpenCurrentPairSecret,[scriptblock]$ConfirmRetireUnused,[hashtable]$Trace){
    # Invoked by the verified local Home settings coordinator only. This is
    # never part of auto-update, basic controller startup, or an HTTP action.
    if($null -eq $Trace){$Trace=@{}}
    $Trace.Phase='LocalGate';$Trace.Reason='LocalAuthorityRejected';$Trace.Transport='NotStarted';$Trace.HttpClass='NotObserved'
    $full=$null;$scoped=$null;$setupLock=$null;$serverMayHaveEnrolled=$false
    try{
        if(-not $Authority -or $Authority.Status -cne 'VerifiedLocalStarterEnrollmentAuthorized' -or
           -not $Seed -or $Seed.Status -cne 'DormantSeedProofVerifiedHeld' -or
           $Seed.Receipt.pairTag -cne $Authority.PairTag -or -not [Environment]::UserInteractive -or
           $Authority.StartupEntryVerified -isnot [bool] -or -not $Authority.StartupEntryVerified -or
           $env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return 'NotAuthorized'}
        $verified= & $VerifyCurrentPair
        if($verified -isnot [bool] -or -not $verified){return 'PrivateServeProofRequired'}
        $yes=& $ConfirmLocal
        if($yes -isnot [bool] -or -not $yes){return 'Declined'}
        $gate=Join-Path $Authority.Root 'starter-opt-in.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $gate
        try{$setupLock=[IO.FileStream]::new($gate,'OpenOrCreate','ReadWrite','None')}catch [IO.IOException]{return 'DeferredBusy'}
        if(-not [CafeBootstrapIdentity]::SingleRegular($setupLock.SafeFileHandle)){return 'NotAuthorized'}
        $fresh={
            $proof=& $VerifyCurrentPair
            if($proof -isnot [bool] -or -not $proof){return $false}
            $remote=Join-Path ([IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($Authority.Root))) 'HomeRemote'
            if(Test-CafeLegacyStarterBlocksNewSetup $remote){return $false}
            foreach($p in @((Join-Path $Authority.Root 'StarterOff'),(Join-Path $remote 'UnpairPending'))){
                if(& $script:Core {param($x) Test-CafeManagedExists $x} $p){return $false}
            }
            return $true
        }
        $vacant={
            if(-not (& $fresh)){return $false}
            foreach($name in @('starter-scoped.v1','starter-enrollment.v1')){
                if(& $script:Core {param($p) Test-CafeManagedExists $p} (Join-Path $Authority.Root $name)){return $false}
            }
            return $true
        }
        if(-not (& $vacant)){return 'AlreadyExistsOrOff'}
        $full=& $OpenCurrentPairSecret
        if($full -isnot [Security.SecureString] -or -not $full.IsReadOnly() -or -not (& $vacant)){return 'NotAuthorized'}
        $Trace.Phase='TransportModule';$Trace.Reason='TransportUnavailable'
        $transport=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterServeEnrollment.psm1') -PassThru -DisableNameChecking
        $serverMayHaveEnrolled=$true
        try{
            $reply=& $transport {
                param($a,$t,$f,$trace)
                Request-CafeManagedStarterEnrollmentByServe $a $t $f -Trace $trace
            } $Authority $full $vacant $Trace
            if(-not $reply -or $reply.Status -cne 'Enrolled' -or $reply.ScopedToken -isnot [Security.SecureString]){
                if($ConfirmRetireUnused -and (& $vacant)){
                    $confirmed=& $ConfirmRetireUnused
                    if($confirmed -is [bool] -and $confirmed -and (& $vacant)){
                        $recovered=& $transport {
                            param($a,$t,$f)
                            Request-CafeManagedStarterEnrollmentByServe $a $t $f -RetireUnclaimed
                        } $Authority $full $vacant
                        if($recovered -and $recovered.Status -ceq 'UnusedRegistrationRetired'){return 'UnusedRegistrationRetired'}
                    }
                }
                return 'EnrollmentUnknownReviewRequired'
            }
        }finally{$full.Dispose();$full=$null}
        $Trace.Phase='NativeActivation';$Trace.Reason='ActivationUnconfirmed'
        $scoped=$reply.ScopedToken
        $active=Invoke-CafeManagedStarterActivationFromVerifiedLocalConsent $Authority $Seed $scoped $fresh
        if($active -cne 'ProtectedStarterEnrollmentCommitted'){return $active}
        $Trace.Phase='TaskRegistration';$Trace.Reason='RegistrationUnconfirmed'
        $task=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterSignInTask.psm1') -PassThru -DisableNameChecking
        $slot=$Seed.PSObject.Copy()
        $slot.Status='RetainedStarterProofVerifiedHeld'
        $registration=@{Status=$active;Owner=$Authority.Owner;PairTag=$Authority.PairTag;StartupEntryVerified=$Authority.StartupEntryVerified}
        return (& $task {
            param($r,$s,$c,$f)
            Register-CafeManagedStarterSignIn $r $s $c $f
        } $registration $slot $VerifiedController $fresh)
    }catch{
        if($serverMayHaveEnrolled){return 'EnrollmentUnknownReviewRequired'}
        return 'Unavailable'
    }finally{
        if($full -is [Security.SecureString]){$full.Dispose()}
        if($scoped -is [Security.SecureString]){$scoped.Dispose()}
        if($setupLock){$setupLock.Dispose()}
    }
}

Export-ModuleMember -Function @()
