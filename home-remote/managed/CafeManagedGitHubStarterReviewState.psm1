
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

function Test-CafeStarterLocalOff([string]$Root,[string]$managedHomePath){
    if(Test-CafeLegacyStarterBlocksNewSetup $managedHomePath){return $true}
    & $script:Core {
        param($r,$h)
        foreach($p in @((Join-Path $r 'StarterOff'),(Join-Path $h 'UnpairPending'))){
            Assert-CafeManagedPath $p -MayBeMissing
            if(Test-CafeManagedExists $p){return $true}
        }
        return $false
    } $Root $managedHomePath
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

function Get-CafeRetiredStarterInventory([string]$Root,[switch]$Released){
    # Only the closed optional component inventory is archivable. Unknown
    # user files, reparse points and any executable/scoped credential stop it.
    $allowed=@('StarterOff','starter-enrollment.v1','starter-update-state.v1','starter-first-pending.v1','starter-heartbeat.v1',
        'starter-quit-lifecycle.v1','starter-activation.lock','starter-dispatch.lock','starter-lifecycle.lock','starter-loop.lock',
        'starter-opt-in.lock','starter-quit-lifecycle.lock','starter-update.lock','starter-retired.v1','starter-retirement-scope.v1','slots','UsedRequests','RunAttempts')
    $proofNames=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','starter-accepted.v1')
    $rows=[Collections.Generic.List[object]]::new()
    & $script:Core {param($r) Assert-CafeManagedPath $r -Directory} $Root
    $top=@([IO.Directory]::EnumerateFileSystemEntries($Root)|Select-Object -First 33)
    if($top.Count -gt 32){throw 'Unexpected Starter retirement inventory.'}
    foreach($path in $top){
        $name=[IO.Path]::GetFileName($path)
        if($name -cnotin $allowed){throw 'Unexpected Starter retirement item.'}
        if($name -cin @('UsedRequests','RunAttempts')){
            & $script:Core {param($r) Assert-CafeManagedPath $r -Directory} $path
            $entries=@([IO.Directory]::EnumerateFileSystemEntries($path)|Select-Object -First 4097)
            if($entries.Count -gt 4096){throw 'Unexpected Starter request ledger size.'}
            foreach($leaf in $entries){
                $n=[IO.Path]::GetFileName($leaf)
                $suffix=if($name -ceq 'UsedRequests'){'used'}else{'attempted'}
                if($n -cnotmatch ('\A[A-Za-z0-9_-]{43}\.'+$suffix+'\z')){throw 'Unexpected request ledger entry.'}
                & $script:Core {param($r) Assert-CafeManagedPath $r} $leaf
                $f=[IO.FileStream]::new($leaf,'Open','Read','Read')
                try{
                    if(-not [CafeBootstrapIdentity]::SingleRegular($f.SafeFileHandle) -or $f.Length -gt 8){throw 'Unexpected request record.'}
                    $contents=[byte[]]::new([int]$f.Length)
                    if($f.Length -gt 0 -and $f.Read($contents,0,$contents.Length) -ne $contents.Length){throw 'Short request record.'}
                    if(($name -ceq 'UsedRequests' -and $contents.Length -ne 0 -and $script:Utf8.GetString($contents) -cne 'consumed') -or
                       ($name -ceq 'RunAttempts' -and $contents.Length -ne 0 -and ($contents.Length -ne 1 -or $contents[0] -ne 1))){throw 'Unexpected request record contents.'}
                    $sha=[Security.Cryptography.SHA256]::Create()
                    try{$hash=[BitConverter]::ToString($sha.ComputeHash($contents)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
                }finally{$f.Dispose()}
                $rows.Add([ordered]@{name=($name+'/'+$n);sha256=$hash})
            }
            continue
        }
        if($name -ceq 'slots'){
            & $script:Core {param($r) Assert-CafeManagedPath $r -Directory} $path
            $dirs=@([IO.Directory]::EnumerateFileSystemEntries($path)|Select-Object -First 65)
            if($dirs.Count -gt 64){throw 'Unexpected Starter slot inventory.'}
            foreach($dir in $dirs){
                & $script:Core {param($r) Assert-CafeManagedPath $r -Directory} $dir
                $version=[IO.Path]::GetFileName($dir)
                $null=& $script:HomeUpdate {param($v) Get-UpdateVersion $v} $version
                $leaves=@([IO.Directory]::EnumerateFileSystemEntries($dir)|Select-Object -First 5)
                if($leaves.Count -ne 4){throw 'Retired Starter still has an executable or missing proof.'}
                foreach($leaf in $leaves){
                    $n=[IO.Path]::GetFileName($leaf)
                    if($n -cnotin $proofNames){throw 'Unexpected retained Starter file.'}
                    $hash=& $script:Provision {param($x) Get-ArtifactHash (Read-Artifact $x 16MB)} $leaf
                    $rows.Add([ordered]@{name=('slots/'+$version+'/'+$n);sha256=$hash})
                }
            }
        }else{
            & $script:Core {param($r) Assert-CafeManagedPath $r} $path
            if($name.EndsWith('.lock',[StringComparison]::Ordinal)){
                # No contents are expected in the native lock files; their
                # access handles may still be held during the first snapshot.
                if((Get-Item -LiteralPath $path).Length -ne 0){throw 'Unexpected Starter lock data.'}
                if($Released){
                    $file=[IO.FileStream]::new($path,'Open','Read','None')
                    try{if(-not [CafeBootstrapIdentity]::SingleRegular($file.SafeFileHandle)){throw 'Linked Starter lock.'}}
                    finally{$file.Dispose()}
                }
                continue
            }
            if($name -ceq 'starter-retired.v1'){continue}
            $hash=& $script:Provision {param($x) Get-ArtifactHash (Read-Artifact $x 16KB)} $path
            $rows.Add([ordered]@{name=$name;sha256=$hash})
        }
    }
    if(-not @($rows|Where-Object {$_.name -cmatch '^slots/.+/starter-accepted\.v1$'}).Count -or
       'StarterOff' -cnotin @($rows|ForEach-Object {$_.name}) -or
       'starter-enrollment.v1' -cnotin @($rows|ForEach-Object {$_.name})){throw 'Missing verified retirement evidence.'}
    return ,@($rows|Sort-Object -Property {$_['name']})
}

function Get-CafeStarterRetirementEntropy([string]$Root,[string]$Owner,[string]$Controller,[string]$PairTag){
    return ,$script:Utf8.GetBytes(('CafeGithubStarterRetirement-v1|{0}|{1}' -f $Root.ToUpperInvariant(),$Owner))
}

function Complete-CafeStarterRetirementArchive($Boot,[IO.FileStream]$Pair,$Enrollment,[scriptblock]$ReleaseOwnedHandles,[scriptblock]$Quiescent){
    # The caller has already performed real complete exact cleanup in the
    # same held activity/handoff scope. We archive proof history atomically.
    try{
        $root=$Enrollment.Root
        $managedHomePath=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        $owner=$Enrollment.Receipt.owner;$controller=$Enrollment.Receipt.controller;$tag=$Enrollment.Receipt.pairTag
        if($root -ine (Join-Path $managedHomePath 'HomeStarter') -or $owner -cne $Boot.Record.owner -or $controller -cne $Boot.Record.controller -or
           $Pair.Name -ine (Join-Path $Enrollment.Home 'Device.json') -or (Get-CafeStarterHeldSHA $Pair) -cne $tag -or
           -not (& $Boot.StillOwnsRoute) -or -not (& $Quiescent)){return 'Incomplete'}
        $off=& $script:Provision {param($p) return ,(Read-Artifact $p 128)} (Join-Path $root 'StarterOff')
        if($script:Utf8.GetString($off) -cne 'Disabled locally.'){return 'Incomplete'}
        $enrollHash=& $script:Provision {param($p) Get-ArtifactHash (Read-Artifact $p 12KB)} (Join-Path $root 'starter-enrollment.v1')
        if((Resolve-CafeStarterRemoteRetirementReceipt $Enrollment $enrollHash '' {throw 'Archive must not contact remote.'}) -cne 'Acknowledged'){return 'Incomplete'}
        $rows=Get-CafeRetiredStarterInventory $root
        if(('slots/'+$Enrollment.Receipt.version+'/starter-accepted.v1') -cnotin @($rows|ForEach-Object {$_.name})){return 'Incomplete'}
        $record=[ordered]@{schema=1;scope='CafeGitHubHomeStarterRetired';owner=$owner;controller=$controller;pairTag=$tag;
            enrollment=($rows|Where-Object {$_.name -ceq 'starter-enrollment.v1'}).sha256;files=$rows}
        $canonical=ConvertTo-Json -InputObject $record -Depth 5 -Compress
        $entropy=Get-CafeStarterRetirementEntropy $root $owner $controller $tag
        $receipt=Join-Path $root 'starter-retired.v1'
        if(-not [IO.File]::Exists($receipt)){
            $plain=$script:Utf8.GetBytes($canonical)
            try{$sealed=[Security.Cryptography.ProtectedData]::Protect($plain,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
            finally{[Array]::Clear($plain,0,$plain.Length)}
            $temp=Join-Path $root ('.starter-retired-'+[guid]::NewGuid().ToString('N'))
            $created=$false
            try{
                $file=[IO.FileStream]::new($temp,'CreateNew','Write','None')
                $created=$true
                try{$file.Write($sealed,0,$sealed.Length);$file.Flush($true)}finally{$file.Dispose()}
                [IO.File]::Move($temp,$receipt)
                $created=$false
            }finally{if($created){[IO.File]::Delete($temp)}}
        }
        # Check existing receipt instead of replacing it after an interruption.
        $sealed=& $script:Provision {param($p) ,$(Read-Artifact $p 2MB)} $receipt
        $plain=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        try{if($script:Utf8.GetString($plain) -cne $canonical){return 'Incomplete'}}
        finally{[Array]::Clear($plain,0,$plain.Length)}
        $released=& $ReleaseOwnedHandles
        if($released -isnot [bool] -or -not $released -or -not (& $Boot.StillOwnsRoute) -or -not (& $Quiescent)){return 'Incomplete'}
        if((Get-CafeStarterHeldSHA $Pair) -cne $tag -or
           (ConvertTo-Json -InputObject (Get-CafeRetiredStarterInventory $root -Released) -Depth 4 -Compress) -cne (ConvertTo-Json -InputObject $rows -Depth 4 -Compress)){
            return 'Incomplete'
        }
        # Off remains in the source until this same-volume atomic rename.
        # The verified paired Home handoff/activity leases remain held.
        $archive=Join-Path $managedHomePath 'HomeStarterRetired'
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $archive
        [void][IO.Directory]::CreateDirectory($archive)
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $archive
        $target=Join-Path $archive ([guid]::NewGuid().ToString('N'))
        [IO.Directory]::Move($root,$target)
        return 'Archived'
    }catch{return 'Incomplete'}
}


function Test-CafeCompletedStarterArchive($Boot,[IO.FileStream]$Pair){
    try{
        $managedHomePath=[IO.Path]::GetDirectoryName($Boot.HandoffLock.Name)
        $root=Join-Path $managedHomePath 'HomeStarter'
        $archive=Join-Path $managedHomePath 'HomeStarterRetired'
        if(-not (& $Boot.StillOwnsRoute) -or [IO.Directory]::Exists($root) -or -not [IO.Directory]::Exists($archive)){return $false}
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $archive
        $remote=Join-Path ([IO.Path]::GetDirectoryName($managedHomePath)) 'HomeRemote'
        if(-not (Test-CafeStarterHeldIdentity $Pair (Join-Path $remote 'Device.json')) -or
           (& $script:Core {param($r) Test-CafeManagedExists (Join-Path $r 'UnpairPending')} $remote)){return $false}
        $tag=Get-CafeStarterHeldSHA $Pair
        $entropy=Get-CafeStarterRetirementEntropy $root $Boot.Record.owner $Boot.Record.controller $tag
        $candidates=@([IO.Directory]::EnumerateFileSystemEntries($archive)|Select-Object -First 65)
        if($candidates.Count -gt 64){return $false}
        foreach($candidate in $candidates){
            try{
                if([IO.Path]::GetFileName($candidate) -cnotmatch '\A[a-f0-9]{32}\z'){continue}
                $rows=Get-CafeRetiredStarterInventory $candidate -Released
                $record=[ordered]@{schema=1;scope='CafeGitHubHomeStarterRetired';owner=$Boot.Record.owner;controller=$Boot.Record.controller;pairTag=$tag;
                    enrollment=($rows|Where-Object {$_.name -ceq 'starter-enrollment.v1'}).sha256;files=$rows}
                $sealed=& $script:Provision {param($p) ,$(Read-Artifact $p 2MB)} (Join-Path $candidate 'starter-retired.v1')
                $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
                try{if($script:Utf8.GetString($clear) -ceq (ConvertTo-Json -InputObject $record -Depth 5 -Compress)){return $true}}
                finally{[Array]::Clear($clear,0,$clear.Length)}
            }catch{}
        }
        return $false
    }catch{return $false}
}

function Test-CafeStarterRetirementHistory([string]$Managed,[string]$Owner){
    # An archived completion remains verifiable under this Windows owner
    # after the controller changes; the receipt still records the exact old
    # pairing and controller and cannot be used for new enrollment.
    try{
        $archive=Join-Path $Managed 'HomeStarterRetired'
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $archive
        if(-not [IO.Directory]::Exists($archive)){return $true}
        if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){return $false}
        $candidates=@([IO.Directory]::EnumerateFileSystemEntries($archive)|Select-Object -First 65)
        if($candidates.Count -gt 64){return $false}
        $entropy=Get-CafeStarterRetirementEntropy (Join-Path $Managed 'HomeStarter') $Owner '' ''
        foreach($dir in $candidates){
            if([IO.Path]::GetFileName($dir) -cnotmatch '\A[a-f0-9]{32}\z'){return $false}
            $rows=Get-CafeRetiredStarterInventory $dir -Released
            $sealed=& $script:Provision {param($p) ,(Read-Artifact $p 2MB)} (Join-Path $dir 'starter-retired.v1')
            $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
            try{
                $raw=$script:Utf8.GetString($clear)
                $r=$raw|ConvertFrom-Json
                if($r.controller -cnotmatch '\A[a-f0-9]{64}\z' -or $r.pairTag -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
                $expected=[ordered]@{schema=1;scope='CafeGitHubHomeStarterRetired';owner=$Owner;controller=$r.controller;pairTag=$r.pairTag;
                    enrollment=($rows|Where-Object {$_.name -ceq 'starter-enrollment.v1'}).sha256;files=$rows}
                if((ConvertTo-Json -InputObject $expected -Depth 5 -Compress) -cne $raw){return $false}
            }finally{[Array]::Clear($clear,0,$clear.Length)}
        }
        return $true
    }catch{return $false}
}

function Resolve-CafeStarterRemoteRetirementReceipt($Enrollment,[string]$EnrollmentHash,[string]$ScopedHash,[scriptblock]$Exchange){
    # Called only after exact local receiver/task/executable removal, with
    # the current full pairing, bound enrollment and durable Off still held.
    try{
        if($EnrollmentHash -cnotmatch '\A[a-f0-9]{64}\z' -or
           ($ScopedHash -and $ScopedHash -cnotmatch '\A[a-f0-9]{64}\z')){return 'Unverified'}
        $root=$Enrollment.Root
        $owner=$Enrollment.Receipt.owner;$controller=$Enrollment.Receipt.controller;$pair=$Enrollment.Receipt.pairTag
        $path=Join-Path $root 'starter-retirement-scope.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
        $off=& $script:Provision {param($p) ,(Read-Artifact $p 128)} (Join-Path $root 'StarterOff')
        if($script:Utf8.GetString($off) -cne 'Disabled locally.'){return 'Unverified'}
        $entropy=$script:Utf8.GetBytes(('CafeGithubStarterRemoteRetirement-v1|{0}|{1}|{2}|{3}' -f $root.ToUpperInvariant(),$owner,$controller,$pair))
        $old=$null
        if([IO.File]::Exists($path)){
            $old=& $script:Provision {param($p) ,(Read-Artifact $p 12KB)} $path
            $plain=[Security.Cryptography.ProtectedData]::Unprotect($old,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
            try{
                $raw=$script:Utf8.GetString($plain)
                $state=$raw|ConvertFrom-Json
                if($state.status -cnotin @('Pending','Acknowledged') -or $state.scoped -cnotmatch '\A[a-f0-9]{64}\z' -or
                   ($ScopedHash -and $state.scoped -cne $ScopedHash)){return 'Unverified'}
                $record=[ordered]@{schema=1;scope='CafeGitHubStarterRemoteRetirement';owner=$owner;controller=$controller;pairTag=$pair;
                    enrollment=$EnrollmentHash;scoped=$state.scoped;status=$state.status}
                if((ConvertTo-Json -InputObject $record -Compress) -cne $raw){return 'Unverified'}
                if($state.status -ceq 'Acknowledged'){return 'Acknowledged'}
            }finally{[Array]::Clear($plain,0,$plain.Length)}
        }else{
            if(-not $ScopedHash){return 'Unverified'}
            $record=[ordered]@{schema=1;scope='CafeGitHubStarterRemoteRetirement';owner=$owner;controller=$controller;pairTag=$pair;
                enrollment=$EnrollmentHash;scoped=$ScopedHash;status='Pending'}
        }
        if(-not $ScopedHash){return 'Unverified'}
        $write={
            param($value,$replace)
            $plain=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $value -Compress))
            try{$sealed=[Security.Cryptography.ProtectedData]::Protect($plain,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
            finally{[Array]::Clear($plain,0,$plain.Length)}
            $temp=Join-Path $root ('.starter-scope-retire-'+[guid]::NewGuid().ToString('N'))
            $created=$false
            try{
                $f=[IO.FileStream]::new($temp,'CreateNew','Write','None');$created=$true
                try{$f.Write($sealed,0,$sealed.Length);$f.Flush($true)}finally{$f.Dispose()}
                if($replace){
                    $now=& $script:Provision {param($p) ,(Read-Artifact $p 12KB)} $path
                    if([Convert]::ToBase64String($now) -cne [Convert]::ToBase64String($replace)){throw 'Retirement receipt changed.'}
                    [IO.File]::Replace($temp,$path,[NullString]::Value)
                }else{[IO.File]::Move($temp,$path)}
                $created=$false
                return ,$sealed
            }finally{if($created){[IO.File]::Delete($temp)}}
        }
        if(-not $old){$old=& $write $record $null}
        # Use stable canonical Pending bytes for the remote correlation
        # digest, not randomized DPAPI ciphertext. It conveys no token.
        $digest=& $script:Core {param($b) Get-CafeManagedSHA $b} ($script:Utf8.GetBytes((ConvertTo-Json -InputObject $record -Compress)))
        if((& $Exchange $digest) -cne 'Acknowledged'){return 'Unconfirmed'}
        $record.status='Acknowledged'
        $null=& $write $record $old
        return 'Acknowledged'
    }catch{return 'Unconfirmed'}
}

# No production export until the authenticated enrollment writer and native
# owner/idle/retirement/health supervisor are implemented and reviewed.
Export-ModuleMember -Function @()
