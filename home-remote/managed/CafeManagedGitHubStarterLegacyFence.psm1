#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
function Test-CafeLegacyStarterBlocksNewSetup([string]$Remote){
    return (& $script:Core {
        param($Remote)
    # A separate explicit retirement leaves the durable Off marker and
    # authentic historical proofs. Never write/delete in that directory.
    try{
        $root=Join-Path $Remote 'StartBroker'
        if(-not (Test-CafeManagedExists $root)){return $false}
        Assert-CafeManagedPath $root -Directory
        $marker=Join-Path $root 'StarterOff'
        if(-not (Test-CafeManagedExists $marker)){return $true}
        $text=[Text.Encoding]::UTF8.GetString((Read-CafeManagedBytes $marker 128))
        if($text -cne 'Disabled locally.'){return $true}
        foreach($relative in @('AgentLifecycle','AgentLifecycle\broker','AgentLifecycle\managed')){
            $dir=Join-Path $root $relative
            if(Test-CafeManagedExists $dir){Assert-CafeManagedPath $dir -Directory}
        }
        foreach($name in @('CafeHomeStartBroker.exe','starter-scoped.json','starter-consent.bin','starter-lifecycle.bin',
            'AgentLifecycle\broker\CafeHomeStartBrokerApproval.psm1','AgentLifecycle\broker\CafeHomeStarterLifecycle.psm1',
            'AgentLifecycle\broker\CafeHomeStarterNative.psm1','AgentLifecycle\managed\CafeManagedCore.psm1',
            'AgentLifecycle\managed\CafeManagedBootstrapProvision.psm1')){
            if(Test-CafeManagedExists (Join-Path $root $name)){return $true}
        }
        return $false
    }catch{return $true}
    } $Remote)
}
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:MigrationProofs=@('starter-publisher.xml','starter-settings.json','starter-settings.sig','starter-capability.json','starter-capability.sig')

function Get-CafeStarterMigrationHistoricalDigest([string]$Remote,$Held){
    # All exact signed historical inputs must be held by the already-proved
    # retirement authority. This function does not confer authenticity.
    $root=Join-Path $Remote 'StartBroker';$rows=[ordered]@{}
    foreach($leaf in $script:MigrationProofs){
        $path=Join-Path $root $leaf
        $found=@($Held|Where-Object {$_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $path})
        if($found.Count -ne 1 -or $found[0].Length -lt 1 -or $found[0].Length -gt 256KB){throw 'Historic proof not held.'}
        & $script:Core {param($p) Assert-CafeManagedPath $p} $path
        $h=$found[0];$sha=[Security.Cryptography.SHA256]::Create()
        try{$h.Position=0;$rows[$leaf]=[BitConverter]::ToString($sha.ComputeHash($h)).Replace('-','').ToLowerInvariant()}finally{$h.Position=0;$sha.Dispose()}
    }
    return (& $script:Core {param($b) Get-CafeManagedSHA $b} $script:Utf8.GetBytes((ConvertTo-Json $rows -Compress)))
}
function Get-CafeStarterMigrationIdentity([string]$Managed,[string]$Remote,[string]$Owner,[string]$Pair,[string]$Controller){
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Pair -cnotmatch '\A[a-f0-9]{64}\z' -or $Controller -cnotmatch '\A[a-f0-9]{64}\z' -or
       [IO.Path]::GetFileName($Managed) -cne 'Managed' -or $Remote -ine (Join-Path ([IO.Path]::GetDirectoryName($Managed)) 'HomeRemote')){throw 'Invalid migration identity.'}
    & $script:Core {param($m,$r) Assert-CafeManagedPath $m -Directory;Assert-CafeManagedPath $r -Directory} $Managed $Remote
    return @{Root=$Managed;Remote=$Remote;Owner=$Owner;Pair=$Pair;Controller=$Controller;File=(Join-Path $Managed 'home-starter-legacy-migration.v1');
        Entropy=$script:Utf8.GetBytes(('CafeStarterLegacyMigration-v1|{0}|{1}|{2}|{3}' -f $Managed.ToUpperInvariant(),$Owner,$Pair,$Controller))}
}
function Get-CafeStarterMigrationCurrentPair($Context){
    return (& $script:Core {param($r) Get-CafeManagedSHA (Read-CafeManagedBytes (Join-Path $r 'Device.json') 16KB)} $Context.Remote)
}
function Test-CafeStarterMigrationRetiredShape($Context){
    try{
        $legacy=Join-Path $Context.Remote 'StartBroker'
        if(-not (& $script:Core {param($p) Test-CafeManagedExists $p} $legacy)){return 'NoLegacy'}
        if(Test-CafeLegacyStarterBlocksNewSetup $Context.Remote){return 'LegacyRemovalRequired'}
        $ledger=Join-Path $legacy 'UsedRequests'
        if(& $script:Core {param($p) Test-CafeManagedExists $p} $ledger){
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $ledger
            $entries=@([IO.Directory]::EnumerateFileSystemEntries($ledger)|Select-Object -First 4097)
            if($entries.Count -gt 4096 -or @($entries|Where-Object {[IO.Path]::GetFileName($_) -cmatch '\A[a-f0-9]{64}\.used\z'}).Count){return 'LegacyRemovalRequired'}
        }
        $pending=Join-Path $Context.Remote 'UnpairPending'
        if((& $script:Core {param($p) Test-CafeManagedExists $p} $pending) -or (Get-CafeStarterMigrationCurrentPair $Context) -cne $Context.Pair){return 'PairChanged'}
        return 'HistoricalRetiredNeedsReview'
    }catch{return 'LegacyRemovalRequired'}
}
function Test-CafeStarterMigrationSealedReceipt($Context,[string]$ProofDigest,[byte[]]$Sealed){
    try{
        if($ProofDigest -cnotmatch '\A[a-f0-9]{64}\z' -or $Sealed.Length -lt 1 -or $Sealed.Length -gt 8KB){return $false}
        Add-Type -AssemblyName System.Security
        $clear=[Security.Cryptography.ProtectedData]::Unprotect($Sealed,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        try{
            $raw=$script:Utf8.GetString($clear)
            $canonical=[ordered]@{schema=1;scope='StarterLegacyRetirementReviewed';owner=$Context.Owner;pair=$Context.Pair;controller=$Context.Controller;proof=$ProofDigest}
            return ((ConvertTo-Json $canonical -Compress) -ceq $raw)
        }finally{[Array]::Clear($clear,0,$clear.Length)}
    }catch{return $false}
}
function Read-CafeStarterMigrationReceipt($Context,[string]$ProofDigest){
    try{
        if((Test-CafeStarterMigrationRetiredShape $Context) -cne 'HistoricalRetiredNeedsReview'){return $false}
        $sealed=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 8KB)} $Context.File
        return (Test-CafeStarterMigrationSealedReceipt $Context $ProofDigest $sealed)
    }catch{return $false}
}
function Test-CafeStarterMigrationPriorReceipt($Context,[string]$ProofDigest,[byte[]]$Sealed,[string[]]$PriorControllers){
    # PriorControllers is supplied only by the current held, verified Home
    # controller's completed rebind history reader, never the UI or dashboard.
    if(@($PriorControllers).Count -gt 8){return $false}
    foreach($controller in $PriorControllers){
        if($controller -cnotmatch '\A[a-f0-9]{64}\z' -or $controller -ceq $Context.Controller){return $false}
    }
    foreach($controller in $PriorControllers){
        $prior=Get-CafeStarterMigrationIdentity $Context.Root $Context.Remote $Context.Owner $Context.Pair $controller
        if(Test-CafeStarterMigrationSealedReceipt $prior $ProofDigest $Sealed){return $true}
    }
    return $false
}
function Write-CafeStarterMigrationReplacementFile([string]$Path,[byte[]]$Bytes){
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Path
    $writer=[IO.FileStream]::new($Path,'CreateNew','Write','None')
    $ok=$false
    try{$writer.Write($Bytes,0,$Bytes.Length);$writer.Flush($true);$ok=$true}
    finally{$writer.Dispose();if(-not $ok){[IO.File]::Delete($Path)}}
}
function Get-CafeStarterMigrationReceiptFileHash([string]$Path){
    return (& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 8KB)} $Path)
}
function Invoke-CafeStarterMigrationReceiptRotation($Context,[byte[]]$Old,[byte[]]$Replacement,[scriptblock]$VerifyNew){
    # Caller already holds the exclusive activity lease and real re-review
    # authority. This fixed filesystem transaction neither issues consent nor
    # decrypts arbitrary old bytes. Preserve exact old evidence atomically.
    $oldHash=& $script:Core {param($b) Get-CafeManagedSHA $b} $Old
    $nextHash=& $script:Core {param($b) Get-CafeManagedSHA $b} $Replacement
    $id=[guid]::NewGuid().ToString('N')
    $scratch=Join-Path $Context.Root ('.starter-legacy-review-'+$id)
    $backup=Join-Path $Context.Root ('home-starter-legacy-migration-backup-'+$id+'.v1')
    $restore=Join-Path $Context.Root ('.starter-legacy-restore-'+$id)
    $failed=Join-Path $Context.Root ('home-starter-legacy-migration-failed-'+$id+'.v1')
    $ownsScratch=$false;$ownsRestore=$false
    try{
        & $script:Core {param($a,$b,$c,$d) foreach($p in @($a,$b,$c,$d)){Assert-CafeManagedPath $p -MayBeMissing;if(Test-CafeManagedExists $p){throw 'Existing migration recovery evidence.'}}} $scratch $backup $restore $failed
        if((Get-CafeStarterMigrationReceiptFileHash $Context.File) -cne $oldHash){return 'ExistingReviewNeedsRecovery'}
        Write-CafeStarterMigrationReplacementFile $scratch $Replacement;$ownsScratch=$true
        if((Get-CafeStarterMigrationReceiptFileHash $Context.File) -cne $oldHash){return 'ExistingReviewNeedsRecovery'}
        [IO.File]::Replace($scratch,$Context.File,$backup);$ownsScratch=$false
        if((Get-CafeStarterMigrationReceiptFileHash $backup) -cne $oldHash -or
           (Get-CafeStarterMigrationReceiptFileHash $Context.File) -cne $nextHash){return 'ExistingReviewNeedsRecovery'}
        $verified=$false
        try{$result=& $VerifyNew;$verified=($result -is [bool] -and $result)}catch{}
        if($verified){return 'ReReviewedNotEnrolled'}
        # Roll back only the exact candidate we wrote, using the authenticated
        # old bytes. Retain both the old backup and failed candidate.
        if((Get-CafeStarterMigrationReceiptFileHash $backup) -cne $oldHash -or
           (Get-CafeStarterMigrationReceiptFileHash $Context.File) -cne $nextHash){return 'ExistingReviewNeedsRecovery'}
        Write-CafeStarterMigrationReplacementFile $restore $Old;$ownsRestore=$true
        if((Get-CafeStarterMigrationReceiptFileHash $backup) -cne $oldHash -or
           (Get-CafeStarterMigrationReceiptFileHash $Context.File) -cne $nextHash){return 'ExistingReviewNeedsRecovery'}
        [IO.File]::Replace($restore,$Context.File,$failed);$ownsRestore=$false
        if((Get-CafeStarterMigrationReceiptFileHash $Context.File) -cne $oldHash -or
           (Get-CafeStarterMigrationReceiptFileHash $failed) -cne $nextHash){return 'ExistingReviewNeedsRecovery'}
        return 'ReviewRolledBack'
    }catch{return 'ExistingReviewNeedsRecovery'}
    finally{
        # Delete only our uniquely created scratch files, not any retained
        # recovery copy (including an unexpected or partially replaced file).
        foreach($p in @(@{Path=$scratch;Owned=$ownsScratch},@{Path=$restore;Owned=$ownsRestore})){
            if($p.Owned -and [IO.File]::Exists($p.Path)){try{& $script:Core {param($x) Assert-CafeManagedPath $x} $p.Path;[IO.File]::Delete($p.Path)}catch{}}
        }
    }
}
function New-CafeStarterMigrationReceipt($Context,$Authority,[bool]$Approved,[scriptblock]$StillOwns,[scriptblock]$VerifyRetired,[IO.FileStream]$HeldActivity,[string[]]$PriorControllers=@()){
    # Trusted local host only: Approved must come from the existing explicit
    # Remove or new Starter Prepare/Setup consent, with migration text shown.
    # VerifyRetired is the existing exact historical proof inspection result,
    # not a boolean from the UI, dashboard, arbitrary task or untrusted input.
    if(-not $Approved -or -not $Authority -or -not $Authority.Historical -or $Authority.Root -ine (Join-Path $Context.Remote 'StartBroker') -or
       $Authority.Home -ine $Context.Remote -or $Authority.Owner -cne $Context.Owner -or $Authority.PairTag -cne $Context.Pair -or
       $StillOwns -isnot [scriptblock] -or $VerifyRetired -isnot [scriptblock]){return 'NotAuthorized'}
    $gate=$null;$ownsGate=$false;$tmp=$null
    try{
        $owns=& $StillOwns
        if($owns -isnot [bool] -or -not $owns -or (Test-CafeStarterMigrationRetiredShape $Context) -cne 'HistoricalRetiredNeedsReview'){return 'ReviewRequired'}
        if((& $VerifyRetired $Authority) -cne 'HistoricRemovedLocalOnly'){return 'ReviewRequired'}
        $proof=Get-CafeStarterMigrationHistoricalDigest $Context.Remote $Authority.Files
        if(Read-CafeStarterMigrationReceipt $Context $proof){return 'AlreadyReviewed'}
        # Exclusive existing activity gate; migration receipt is a local
        # permission record, not a new background process or enrollment.
        $lock=Join-Path $Context.Root 'activity.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $lock
        if($HeldActivity){
            if(-not $HeldActivity.CanRead -or -not $HeldActivity.CanWrite -or $HeldActivity.Name -ine $lock){return 'ReviewRequired'}
            # Confirm the supplied handle is the existing exclusive lease,
            # not merely a writable handle with permissive sharing.
            $other=$null
            try{$other=[IO.FileStream]::new($lock,'Open','Read','ReadWrite');return 'ReviewRequired'}
            catch [IO.IOException]{if(($_.Exception.HResult -band 65535) -ne 32){return 'ReviewRequired'}}
            finally{if($other){$other.Dispose()}}
            $gate=$HeldActivity
        }else{$gate=[IO.FileStream]::new($lock,'Open','ReadWrite','None');$ownsGate=$true}
        $owns=& $StillOwns
        if($owns -isnot [bool] -or -not $owns -or (Test-CafeStarterMigrationRetiredShape $Context) -cne 'HistoricalRetiredNeedsReview' -or
           (& $VerifyRetired $Authority) -cne 'HistoricRemovedLocalOnly' -or (Get-CafeStarterMigrationHistoricalDigest $Context.Remote $Authority.Files) -cne $proof){return 'ReviewRequired'}
        # Require the exact prior receipt to authenticate against this owner,
        # pairing and still-held retired proof, and an authenticated completed
        # controller rebind identity. Arbitrary/tampered receipt bytes remain
        # untouched, including those sealed under a different pairing.
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Context.File
        $old=$null
        if([IO.File]::Exists($Context.File)){
            if(Read-CafeStarterMigrationReceipt $Context $proof){return 'AlreadyReviewed'}
            $old=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 8KB)} $Context.File
            if(-not (Test-CafeStarterMigrationPriorReceipt $Context $proof $old $PriorControllers)){return 'ExistingReviewNeedsRecovery'}
        }elseif(@([IO.Directory]::EnumerateFileSystemEntries($Context.Root,'home-starter-legacy-migration-backup-*.v1')|Select-Object -First 1).Count){
            return 'ExistingReviewNeedsRecovery'
        }
        $row=[ordered]@{schema=1;scope='StarterLegacyRetirementReviewed';owner=$Context.Owner;pair=$Context.Pair;controller=$Context.Controller;proof=$proof}
        Add-Type -AssemblyName System.Security
        $clear=$script:Utf8.GetBytes((ConvertTo-Json $row -Compress))
        try{$sealed=[Security.Cryptography.ProtectedData]::Protect($clear,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}finally{[Array]::Clear($clear,0,$clear.Length)}
        if($old){
            return (Invoke-CafeStarterMigrationReceiptRotation $Context $old $sealed {
                $owns=& $StillOwns
                if($owns -isnot [bool] -or -not $owns -or (& $VerifyRetired $Authority) -cne 'HistoricRemovedLocalOnly' -or
                   (Get-CafeStarterMigrationHistoricalDigest $Context.Remote $Authority.Files) -cne $proof){return $false}
                return (Read-CafeStarterMigrationReceipt $Context $proof)
            })
        }
        $tmp=Join-Path $Context.Root ('.starter-legacy-review-'+[guid]::NewGuid().ToString('N'))
        $writer=[IO.FileStream]::new($tmp,'CreateNew','Write','None')
        try{$writer.Write($sealed,0,$sealed.Length);$writer.Flush($true)}finally{$writer.Dispose()}
        [IO.File]::Move($tmp,$Context.File);$tmp=$null
        if(-not (Read-CafeStarterMigrationReceipt $Context $proof)){return 'ExistingReviewNeedsRecovery'}
        return 'ReviewedNotEnrolled'
    }catch{return 'ReviewRequired'}
    finally{if($tmp -and [IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)};if($gate -and $ownsGate){$gate.Dispose()}}
}
function Get-CafeStarterMigrationEnrollmentGate($Context){
    # Invoke only in first modern enrollment / dormant-pilot preparation; the
    # existing live Starter lifecycle must not depend on a newly introduced receipt.
    $shape=Test-CafeStarterMigrationRetiredShape $Context
    if($shape -cne 'HistoricalRetiredNeedsReview'){return $shape}
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        foreach($leaf in $script:MigrationProofs){
            $p=Join-Path (Join-Path $Context.Remote 'StartBroker') $leaf
            & $script:Core {param($x) Assert-CafeManagedPath $x} $p
            $held.Add([IO.FileStream]::new($p,'Open','Read','Read'))
        }
        $digest=Get-CafeStarterMigrationHistoricalDigest $Context.Remote $held
        if(Read-CafeStarterMigrationReceipt $Context $digest){return 'HistoricalRetiredReviewed'}
        return 'HistoricalRetiredNeedsReview'
    }catch{return 'HistoricalRetiredNeedsReview'}
    finally{foreach($f in $held){$f.Dispose()}}
}

Export-ModuleMember -Function Test-CafeLegacyStarterBlocksNewSetup
