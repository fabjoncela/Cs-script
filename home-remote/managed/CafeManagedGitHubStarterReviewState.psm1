
#Requires -Version 5.1
# Review-only transaction. Never creates enrollment, launches, prompts,
# downloads, replaces or deletes an executable, task, pairing or consent.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterLegacyFence.psm1') -DisableNameChecking
$script:Provision=Import-Module (Join-Path $PSScriptRoot 'CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$script:HomeUpdate=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeUpdateState.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafeStarterHeldSHA([IO.FileStream]$File){
    if(-not $File -or -not $File.CanRead -or $File.CanWrite -or $File.Length -lt 1 -or $File.Length -gt 12MB){return}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
        $File.Position=0
        return [BitConverter]::ToString($sha.ComputeHash($File)).Replace('-','').ToLowerInvariant()
    }finally{$File.Position=0;$sha.Dispose()}
}

function Test-CafeStarterHeldIdentity([IO.FileStream]$File,[string]$Path){
    return ($File -is [IO.FileStream] -and $File.CanRead -and -not $File.CanWrite -and $File.Name -ieq $Path -and [CafeBootstrapIdentity]::SingleRegular($File.SafeFileHandle))
}

function Get-CafeStarterEnrollmentEntropy([string]$Root,[string]$Owner,[string]$Controller,[string]$PairTag){
    return ,$script:Utf8.GetBytes(('CafeGitHubStarterEnrollment-v1|{0}|{1}|{2}|{3}' -f $Root.ToUpperInvariant(),$Owner,$Controller,$PairTag))
}

function Test-CafeStarterLocalOff([string]$Root,[string]$Home){
    if(Test-CafeLegacyStarterBlocksNewSetup $Home){return $true}
    & $script:Core {
        param($r,$h)
        foreach($p in @((Join-Path $r 'StarterOff'),(Join-Path $h 'UnpairPending'))){
            Assert-CafeManagedPath $p -MayBeMissing
            if(Test-CafeManagedExists $p){return $true}
        }
        return $false
    } $Root $Home
}

function Open-CafeStarterUpdateEnrollment($Boot,[IO.FileStream]$StarterFence,[IO.FileStream]$Pair,[IO.FileStream]$Receipt,[switch]$ForRetirement) {
    # Caller must bring a live authenticated Home boot with its native lease.
    # Nothing here is callable from a browser, CLI or older portable BAT.
    if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or
       $Boot.HandoffLock -isnot [IO.FileStream] -or -not $Boot.HandoffLock.CanWrite -or
       $Boot.StillOwnsRoute -isnot [scriptblock] -or -not (& $Boot.StillOwnsRoute)){return}
    $homeManaged=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
    if($Boot.HandoffLock.Name -ine (Join-Path $homeManaged 'github-home-handoff.lock') -or
       [IO.Path]::GetFileName($homeManaged) -cne 'Managed'){return}
    $root=Join-Path $homeManaged 'HomeStarter'
    $managedHomeRoot=Join-Path ([IO.Path]::GetDirectoryName($homeManaged)) 'HomeRemote'
    if(-not [IO.Directory]::Exists($root)){return}
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $root
    if($Receipt -isnot [IO.FileStream] -or -not $Receipt.CanRead -or $Receipt.CanWrite -or
       $Receipt.Name -ine (Join-Path $root 'starter-enrollment.v1')){return}
    if(-not ('CafeBootstrapIdentity' -as [type])){
        # Load the existing native file identity implementation on the
        # already held fixed receipt; no new private files or claims.
        $null=& $script:Provision {param($p) Read-Artifact $p 12KB} $Receipt.Name
    }
    if($StarterFence -isnot [IO.FileStream] -or -not $StarterFence.CanWrite -or
       $StarterFence.Name -ine (Join-Path $root 'starter-update.lock') -or -not [CafeBootstrapIdentity]::SingleRegular($StarterFence.SafeFileHandle) -or
       -not (Test-CafeStarterHeldIdentity $Pair (Join-Path $managedHomeRoot 'Device.json')) -or
       -not (Test-CafeStarterHeldIdentity $Receipt (Join-Path $root 'starter-enrollment.v1')) -or
       $Receipt.Length -lt 1 -or $Receipt.Length -gt 12KB -or $Pair.Length -gt 16KB -or
       (-not $ForRetirement -and (Test-CafeStarterLocalOff $root $managedHomeRoot))){return}
    if($ForRetirement){
        # Retirement may reopen an already Off receipt but must never trust
        # a changed pairing or a historical/independent legacy helper.
        if(Test-CafeLegacyStarterBlocksNewSetup $managedHomeRoot){return}
        if(& $script:Core {param($h)
            $p=Join-Path $h 'UnpairPending'
            Assert-CafeManagedPath $p -MayBeMissing
            Test-CafeManagedExists $p
        } $managedHomeRoot){return}
    }
    foreach($path in @($StarterFence.Name,$Pair.Name,$Receipt.Name)){
        & $script:Core {param($p) Assert-CafeManagedPath $p} $path
    }
    $owner=$Boot.Record.owner
    $controller=$Boot.Record.controller
    $pairTag=Get-CafeStarterHeldSHA $Pair
    if($owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $controller -cnotmatch '\A[a-f0-9]{64}\z' -or
       $pairTag -cnotmatch '\A[a-f0-9]{64}\z'){return}
    $entropy=Get-CafeStarterEnrollmentEntropy $root $owner $controller $pairTag
    Add-Type -AssemblyName System.Security
    $Receipt.Position=0
    $sealed=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $Receipt
    $Receipt.Position=0
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
        $raw=$script:Utf8.GetString($clear)
        $read=ConvertFrom-Json -InputObject $raw
        $r=[ordered]@{schema=1;scope='CafeGitHubHomeStarterEnrollment';owner=$owner;controller=$controller;pairTag=$pairTag;
                      protocol='VerifiedHomeStarterHostV1';version=[string]$read.version;source=[string]$read.source;
                      seedSha=[string]$read.seedSha}
        if((ConvertTo-Json -InputObject $r -Compress) -cne $raw -or
           $r.source -cnotmatch '\A[a-f0-9]{40}\z' -or $r.seedSha -cnotmatch '\A[a-f0-9]{64}\z'){return}
        $null=& $script:HomeUpdate {param($v) Get-UpdateVersion $v} $r.version
        $statePath=Join-Path $root 'starter-update-state.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $statePath
        # Reuse Home's exact atomic journal and high-water transitions, but
        # keep the component entropy, receipt and files wholly separate.
        $stateEntropy=$script:Utf8.GetBytes(('CafeGitHubStarterUpdate-v1|{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$controller,$pairTag,$r.seedSha))
        return @{Root=$root;Home=$managedHomeRoot;Receipt=$r;State=@{Root=$root;File=$statePath;Entropy=$stateEntropy;BaseVersion=$r.version;BaseSource=$r.source}}
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}

function Test-CafeHeldStarterSlot($Slot,[string]$Root){
    if(-not $Slot -or $Slot.Status -cne 'RetainedStarterProofVerifiedHeld' -or $Slot.Family -cne 'Starter' -or
       $Slot.Protocol -cne 'VerifiedHomeStarterHostV1' -or $Slot.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or
       $Slot.ExeSha -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
    $null=& $script:HomeUpdate {param($v) Get-UpdateVersion $v} $Slot.Version
    $expected=Join-Path $Root ('slots\'+$Slot.Version+'\CafeHomeStartBroker.exe')
    if(-not (Test-CafeStarterHeldIdentity $Slot.Exe $expected)){return $false}
    & $script:Core {param($p) Assert-CafeManagedPath $p} $expected
    return ((Get-CafeStarterHeldSHA $Slot.Exe) -ceq $Slot.ExeSha)
}

function Invoke-CafeGitHubStarterSelectionReview($Boot,[IO.FileStream]$StarterFence,[IO.FileStream]$Pair,[IO.FileStream]$Receipt,
    $Retained,[ValidateSet('Inspect','Begin','Confirm','Recover','RestoreAfterConfirmedStartFailure')][string]$Operation,$Candidate,[string]$Nonce,$Health){
    # Review state transitions only. The eventual native supervisor must
    # supply real separately verified live component slots, idle checks and
    # health itself. The still-running Starter is never stopped here.
    try{
        $ent=Open-CafeStarterUpdateEnrollment $Boot $StarterFence $Pair $Receipt
        if(-not $ent){return 'NotEnrolledOrOff'}
        $s=& $script:HomeUpdate {param($c) Invoke-UpdateTransition $c Read '' '' ''} $ent.State
        if($Operation -ceq 'RestoreAfterConfirmedStartFailure'){
            if(-not (Test-CafeHeldStarterSlot $Retained $ent.Root) -or -not (Test-CafeHeldStarterSlot $Candidate $ent.Root) -or
               $s.Pending -or $s.Active -cne $Candidate.Version -or $s.Source -cne $Candidate.SourceSha -or $s.High -cne $Candidate.Version -or
               [version]$Retained.Version -ge [version]$Candidate.Version -or
               -not $Health -or $Health.Status -cne 'ConfirmedExactReceiverAbsent' -or $Health.Version -cne $Candidate.Version -or
               $Health.ExeSha -cne $Candidate.ExeSha -or $Health.PairTag -cne $ent.Receipt.pairTag -or
               $Boot.StarterCanChange -isnot [scriptblock] -or -not (& $Boot.StillOwnsRoute) -or -not (& $Boot.StarterCanChange)){
                return 'Unconfirmed'
            }
            if($Retained.Version -ceq $ent.Receipt.version -and $Retained.ExeSha -cne $ent.Receipt.seedSha){return 'Unconfirmed'}
            # The owner can turn Starter off during the final native liveness
            # probe. Never rewrite the retained pointer after an Off/unpair barrier.
            if((Test-CafeStarterLocalOff $ent.Root $ent.Home)){return 'Deferred'}
            $s.Active=$Retained.Version
            $s.Source=$Retained.SourceSha
            & $script:HomeUpdate {param($c,$v) Write-UpdateState $c $v} $ent.State $s
            return 'RolledBackToRetained'
        }
        if(-not (Test-CafeHeldStarterSlot $Retained $ent.Root) -or $Retained.Version -cne $s.Active -or $Retained.SourceSha -cne $s.Source -or
           ($s.Active -ceq $ent.Receipt.version -and $Retained.ExeSha -cne $ent.Receipt.seedSha)){
            return 'RetainedStarterMissingOrChanged'
        }
        if($Operation -ceq 'Inspect'){return [pscustomobject]@{Status='EligibleReviewOnly';Active=$s.Active;High=$s.High;Pending=$s.Pending}}
        if($Boot.StarterCanChange -isnot [scriptblock] -or -not (& $Boot.StillOwnsRoute) -or -not (& $Boot.StarterCanChange) -or
           (Test-CafeStarterLocalOff $ent.Root $ent.Home)){return 'Deferred'}
        if($Operation -ceq 'Recover'){
            $hadPending=[bool]$s.Pending
            $null=& $script:HomeUpdate {param($c,$n) Invoke-UpdateTransition $c Rollback '' '' $n} $ent.State $Nonce
            if($hadPending){return 'RolledBackToRetained'}
            return 'NoPendingTrial'
        }
        if(-not (Test-CafeHeldStarterSlot $Candidate $ent.Root) -or $Nonce -cnotmatch '\A[a-f0-9]{64}\z'){return 'CandidateNotVerified'}
        if($Operation -ceq 'Begin'){
            $null=& $script:HomeUpdate {
                param($c,$v,$sha,$n)
                Invoke-UpdateTransition $c Begin $v $sha $n
            } $ent.State $Candidate.Version $Candidate.SourceSha $Nonce
            return 'PendingHealthReview'
        }
        if($Operation -ceq 'Confirm'){
            if(-not $Health -or $Health.Status -cne 'ObservedExactStarterReady' -or $Health.Nonce -cne $Nonce -or
               $Health.Version -cne $Candidate.Version -or $Health.SourceSha -cne $Candidate.SourceSha -or
               $Health.ExeSha -cne $Candidate.ExeSha -or $Health.PairTag -cne $ent.Receipt.pairTag -or
               $Health.PreviousReleased -isnot [bool] -or -not $Health.PreviousReleased){return 'TrialHealthNotVerified'}
            $null=& $script:HomeUpdate {
                param($c,$v,$sha,$n)
                Invoke-UpdateTransition $c Confirm $v $sha $n
            } $ent.State $Candidate.Version $Candidate.SourceSha $Nonce
            return 'ConfirmedReview'
        }
        return 'Unavailable'
    }catch{return 'Unavailable'}
}


function Invoke-CafeStarterRetirementReview($Boot,[IO.FileStream]$StarterFence,[IO.FileStream]$Pair,[IO.FileStream]$Receipt,
    [ValidateSet('Off','Remove')][string]$Choice,[scriptblock]$ConfirmLocal,[scriptblock]$QuiesceOwned,[scriptblock]$RemoveOwned){
    # Only a trusted local Settings coordinator may supply these callbacks.
    # Never call this with command text, paths, receipts or consent from a job.
    $off=$false
    $barrier=$null
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not $ConfirmLocal -or -not $QuiesceOwned -or -not $RemoveOwned){return 'NotAuthorized'}
        $en=Open-CafeStarterUpdateEnrollment $Boot $StarterFence $Pair $Receipt -ForRetirement
        if(-not $en){return 'NotAuthorized'}
        $confirmed=& $ConfirmLocal $Choice
        if($confirmed -isnot [bool] -or -not $confirmed){return 'NotApproved'}
        $en=Open-CafeStarterUpdateEnrollment $Boot $StarterFence $Pair $Receipt -ForRetirement
        if(-not $en){return 'NotAuthorized'}
        $path=Join-Path $en.Root 'StarterOff'
        $bytes=$script:Utf8.GetBytes('Disabled locally.')
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        if(-not [IO.File]::Exists($path)){
            $temp=Join-Path $en.Root ('.starter-off-'+[guid]::NewGuid().ToString('N'))
            $created=$false
            try{
                $file=[IO.FileStream]::new($temp,'CreateNew','Write','None')
                $created=$true
                try{$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
                [IO.File]::Move($temp,$path)
                $created=$false
            }finally{if($created){[IO.File]::Delete($temp)}}
        }
        $barrier=[IO.FileStream]::new($path,'Open','Read','Read')
        if(-not (Test-CafeStarterHeldIdentity $barrier $path) -or $barrier.Length -ne $bytes.Length){return 'NotAuthorized'}
        $read=& $script:Core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $barrier
        if($script:Utf8.GetString($read) -cne 'Disabled locally.'){return 'NotAuthorized'}
        $off=$true
        $result=& $QuiesceOwned $en $Choice
        if($result -isnot [bool] -or -not $result){return 'LocalOffRemovalBusyRemoteUnconfirmed'}
        if($Choice -ceq 'Off'){return 'LocalOffRemoteUnconfirmed'}
        # Reauthenticate after the bounded native stop. The signed receipt
        # remains held; even after cleanup, keep it and Off as retry authority.
        $en=Open-CafeStarterUpdateEnrollment $Boot $StarterFence $Pair $Receipt -ForRetirement
        if(-not $en){return 'LocalOffRemovalIncompleteRemoteUnconfirmed'}
        $result=& $RemoveOwned $en
        if($result -isnot [string] -or $result -cnotin @('Removed','AlreadyRemoved')){return 'LocalOffRemovalIncompleteRemoteUnconfirmed'}
        return ('LocalOff'+$result+'RemoteUnconfirmed')
    }catch{if($off){return 'LocalOffRemovalIncompleteRemoteUnconfirmed'};return 'NotAuthorized'}
    finally{if($barrier){$barrier.Dispose()}}
}
# No production export until the authenticated enrollment writer and native
# owner/idle/retirement/health supervisor are implemented and reviewed.
Export-ModuleMember -Function @()
