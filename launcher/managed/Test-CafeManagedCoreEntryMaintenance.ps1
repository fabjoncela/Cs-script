#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCoreEntryMaintenance.psm1') -PassThru -DisableNameChecking
$rootBase=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeCoreEntryMaintenanceFixture-'+[Guid]::NewGuid().ToString('N')
$area=Join-Path $rootBase $name
$null=[IO.Directory]::CreateDirectory($area)
function Check($condition,$message){if(-not $condition){throw $message}}
$owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$policy=@{Version='2026.12.22.5';MinimumVersion='2026.12.22.5';ApprovedSourceSha=('a'*40);IndependentVerifierSha256=('b'*64);IndependentRootSha256=('c'*64)}
$utf=[Text.UTF8Encoding]::new($false)
try{
    $oldFiles=@{};$newFiles=@{}
    foreach($leaf in @(& $m {& $script:Setup {Get-CafeGitHubCoreSetupNames}})){
        if($leaf -ceq 'core-setup.json'){$oldFiles[$leaf]=$utf.GetBytes('inert setup fixture identity');$newFiles[$leaf]=$utf.GetBytes('inert new setup fixture identity');continue}
        $oldFiles[$leaf]=[IO.File]::ReadAllBytes((Join-Path $repo $leaf.Replace('/','\')))
        $newFiles[$leaf]=[byte[]]$oldFiles[$leaf].Clone()
    }
    # Change one exact stable-entry closure module as a second setup version
    # would. Both actual reviewed New-CoreEntryPlan implementations run in
    # private staged runspaces; no managed launcher or game is executed.
    $leaf='launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1'
    $newFiles[$leaf]=$utf.GetBytes($utf.GetString($oldFiles[$leaf])+[Environment]::NewLine+'# Disposable second-version source witness.'+[Environment]::NewLine)
    # Reconstruct a prior entry without the new durable maintenance barrier.
    $prior=$utf.GetString($oldFiles[$leaf])
    $prior=[regex]::Replace($prior,'(?ms)^        # CAFE_CORE_ENTRY_MAINTENANCE_V1.*?(?=^        [$]windowLock=)','')
    $oldFiles[$leaf]=$utf.GetBytes($prior)
    $old=& $m {param($a,$o,$p,$f) New-EntryMaintenancePlanFromSetup $a $o $p $f} $area $owner $policy $oldFiles
    $new=& $m {param($a,$o,$p,$f) New-EntryMaintenancePlanFromSetup $a $o $p $f} $area $owner $policy $newFiles
    Check ($old.Digest -cne $new.Digest) 'Real deterministic second entry unchanged.'
    $oldMap=& $m {param($p) Get-EntryMaintenancePlanMap $p} $old
    $newMap=& $m {param($p) Get-EntryMaintenancePlanMap $p} $new
    foreach($plan in @($old,$new)){
        $encoded=[regex]::Match([Text.Encoding]::ASCII.GetString($plan.Entry),'-EncodedCommand ([A-Za-z0-9+/=]+)').Groups[1].Value
        $command=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
        Check ($command.Contains("-Version '"+$policy.Version+"'") -and $command.Contains("-Source '"+$policy.ApprovedSourceSha+"'") -and
            $command.Contains("-GhPin '"+$policy.IndependentVerifierSha256+"'") -and $command.Contains("-RootPin '"+$policy.IndependentRootSha256+"'")) 'New setup silently changed existing runtime enrollment/trust.'
    }
    $oldIdentity='2026.12.22.5|'+('d'*40)+'|'+('e'*64)
    $newIdentity='2026.12.24.20|'+('f'*40)+'|'+('1'*64)
    foreach($case in @('Upgrade','Rollback','Interrupted','Unknown','Busy','WrongReceipt','HeldLock','RestoreInterrupted','StateDrift','ActiveProofException','NewClosureRecovery')){
        $parent=Join-Path $area $case
        $root=Join-Path $parent 'Managed'
        $null=[IO.Directory]::CreateDirectory($root)
        foreach($key in $oldMap.Keys){
            $path=Join-Path $root $key
            $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            [IO.File]::WriteAllBytes($path,[byte[]]$oldMap[$key])
        }
        $ctx=& $m {param($r,$o) Get-EntryMaintenanceContext $r $o} $root $owner
        $oldReceipt=& $m {param($r,$o,$h) Get-EntryMaintenanceReceipt $r $o $h $null} $root $owner $old.Digest
        [IO.File]::WriteAllBytes($ctx.Receipt,$oldReceipt)
        [IO.File]::WriteAllText($ctx.State,'opaque preserved Core state fixture')
        [IO.File]::WriteAllText((Join-Path $parent 'DeviceSettings.json'),'opaque outside-managed preference')
        $before=(Get-FileHash -LiteralPath $ctx.State).Hash
        $gate=@{Busy=$case -ceq 'Busy';Fail=$case -ceq 'Rollback'}
        $idle={-not $gate.Busy}.GetNewClosure()
        $verify=if($case -ceq 'ActiveProofException'){{throw [IO.IOException]::new('private path must not appear')}}else{{$true}}
        $health={param($direction) if($direction -ceq 'Forward' -and $gate.Fail){return $false};return $true}.GetNewClosure()
        if($case -cin @('Interrupted','Unknown','RestoreInterrupted','StateDrift')){
            # Simulate process interruption after exact journal creation and
            # one native closure replacement; the stable entry is still old.
            & $m {
                param($c,$a,$b,$or,$oi,$ni)
                $nr=Get-EntryMaintenanceReceipt $c.Root $c.Owner (Get-EntryMaintenanceHash $b['entry\cafe.bat']) $null
                $hash=Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $c.State 16KB)
                $row=Get-EntryMaintenanceRow $c $a $b $oi $ni $hash $or $nr
                Add-Type -AssemblyName System.Security
                $sealed=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $row -Depth 5 -Compress)),$c.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
                Write-EntryMaintenanceBytes $c.Journal $sealed ''
                $leaf='github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1'
                Write-EntryMaintenanceBytes (Join-Path $c.Root $leaf) $b[$leaf] (Get-EntryMaintenanceHash $a[$leaf])
            } $ctx $oldMap $newMap $oldReceipt $oldIdentity $newIdentity
            if($case -ceq 'Unknown'){[IO.File]::AppendAllText((Join-Path $root 'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1'),'unknown bytes')}
        }
        if($case -ceq 'WrongReceipt'){
            $different=& $m {param($r,$o,$h) Get-EntryMaintenanceReceipt $r $o $h $null} $root 'S-1-5-21-1-2-3-9999' $old.Digest
            [IO.File]::WriteAllBytes($ctx.Receipt,$different)
        }
        if($case -ceq 'StateDrift'){
            [IO.File]::AppendAllText($ctx.State,'changed fixture')
            $before=(Get-FileHash -LiteralPath $ctx.State).Hash
        }
        if($case -ceq 'NewClosureRecovery'){
            # Exact new closure, but an unverified journal. A failure must
            # retain it and report the closure without claiming recovery.
            foreach($key in $newMap.Keys){[IO.File]::WriteAllBytes((Join-Path $root $key),[byte[]]$newMap[$key])}
            [IO.File]::WriteAllText($ctx.Journal,'invalid protected journal fixture')
        }
        $heldLock=$null
        if($case -ceq 'HeldLock'){$heldLock=[IO.FileStream]::new((Join-Path $root 'github-core-live-window.lock'),'OpenOrCreate','ReadWrite','None')}
        try{
            $op=if($case -ceq 'RestoreInterrupted'){'Restore'}else{'Upgrade'}
            $diagnostic=$null
            $result=& $m {
                param($c,$a,$b,$oi,$ni,$i,$v,$h,$op,$d)
                Invoke-EntryMaintenanceTransaction $c $a $b $oi $ni $op $i $v $h $d
            } $ctx $old $new $oldIdentity $newIdentity $idle $verify $health $op ([ref]$diagnostic)
        }finally{if($heldLock){$heldLock.Dispose()}}

        $expected=switch($case){'Upgrade'{'CoreEntryUpgraded'};'Interrupted'{'CoreEntryUpgraded'};'Rollback'{'PreviousEntryRestored'};'Unknown'{'RecoveryRequired'};'Busy'{'DeferredBusy'};'HeldLock'{'DeferredBusy'};'WrongReceipt'{'RecoveryRequired'};'RestoreInterrupted'{'PreviousEntryRestored'};'StateDrift'{'RecoveryRequired'};'ActiveProofException'{'RecoveryRequired'};'NewClosureRecovery'{'RecoveryRequired'}}
        Check ($result -ceq $expected) ($case+' expected '+$expected+', got '+$result)
        if($expected -ceq 'RecoveryRequired'){
            Check ($null -ne $diagnostic -and ($diagnostic.PSObject.Properties.Name -join ',') -ceq 'Stage,Category,RecoveryStage,RecoveryCategory,Journal,EntryClosure') 'Closed recovery diagnostic missing.'
            Check (($diagnostic|ConvertTo-Json -Compress) -notmatch '[\\\\/]|private path|unknown bytes') 'Diagnostic included raw exception or path.'
            switch($case){
                'Unknown'{Check ($diagnostic.Stage -ceq 'SelectionCas' -and $diagnostic.RecoveryStage -ceq 'SelectionCas' -and $diagnostic.Journal -ceq 'Present' -and $diagnostic.EntryClosure -ceq 'Unknown') 'Unknown closure diagnostic incorrect.'}
                'WrongReceipt'{Check ($diagnostic.Stage -ceq 'ReadReceipt' -and $diagnostic.Journal -ceq 'Absent' -and $diagnostic.EntryClosure -ceq 'Old') 'Wrong receipt diagnostic incorrect.'}
                'NewClosureRecovery'{Check ($diagnostic.Stage -ceq 'ReadJournal' -and $diagnostic.Category -ceq 'CryptographicFailure' -and $diagnostic.Journal -ceq 'Present' -and $diagnostic.EntryClosure -ceq 'New') 'New closure diagnostic incorrect.'}
                'StateDrift'{Check ($diagnostic.Stage -ceq 'ReadJournal' -and $diagnostic.Journal -ceq 'Present' -and $diagnostic.EntryClosure -ceq 'Mixed') 'Mixed entry diagnostic incorrect.'}
                'ActiveProofException'{Check ($diagnostic.Stage -ceq 'ActiveProof' -and $diagnostic.Category -ceq 'IoFailure' -and $diagnostic.Journal -ceq 'Absent' -and $diagnostic.EntryClosure -ceq 'Old') 'Closed IO category incorrect.'}
            }
        }else{Check ($null -eq $diagnostic) 'Unexpected recovery diagnostic for a different outcome.'}
        Check ((Get-FileHash -LiteralPath $ctx.State).Hash -ceq $before) 'Active selection/high-water bytes changed.'
        Check ([IO.File]::ReadAllText((Join-Path $parent 'DeviceSettings.json')) -ceq 'opaque outside-managed preference') 'External preference changed.'
        if($case -cin @('Upgrade','Interrupted')){
            Check ((Get-FileHash -LiteralPath (Join-Path $root 'entry\cafe.bat')).Hash.ToLowerInvariant() -ceq $new.Digest) 'New actual stable entry not selected.'
            $null=& $m {param($r,$o,$h,$p) Get-EntryMaintenanceReceipt $r $o $h (Read-EntryMaintenanceBytes $p 16KB)} $root $owner $new.Digest $ctx.Receipt
            Check (-not [IO.File]::Exists($ctx.Journal)) 'Finished transaction left unresolved journal.'
            $again=& $m {param($c,$a,$b,$oi,$ni,$i,$v,$h) Invoke-EntryMaintenanceTransaction $c $a $b $oi $ni Upgrade $i $v $h} $ctx $old $new $oldIdentity $newIdentity $idle $verify $health
            Check ($again -ceq 'AlreadyCoreEntryUpgraded') 'Exact repeated upgrade not idempotent.'
            if($case -ceq 'Upgrade'){
                [IO.File]::AppendAllText($ctx.State,'advanced runtime selection fixture')
                $nowState=(Get-FileHash -LiteralPath $ctx.State).Hash
                $restore=& $m {param($c,$a,$b,$oi,$ni,$i,$v,$h) Invoke-EntryMaintenanceTransaction $c $a $b $oi $ni Restore $i $v $h} $ctx $old $new $oldIdentity $newIdentity $idle $verify $health
                Check ($restore -ceq 'PreviousEntryRestored' -and (Get-FileHash -LiteralPath $ctx.State).Hash -ceq $nowState) 'Explicit stable-entry rollback changed current runtime selection.'
                $null=& $m {param($r,$o,$h,$p) Get-EntryMaintenanceReceipt $r $o $h (Read-EntryMaintenanceBytes $p 16KB)} $root $owner $old.Digest $ctx.Receipt
            }
        }elseif($case -cin @('Rollback','RestoreInterrupted')){
            Check ((Get-FileHash -LiteralPath (Join-Path $root 'entry\cafe.bat')).Hash.ToLowerInvariant() -ceq $old.Digest) 'Failed health did not restore actual old entry.'
            Check ([Convert]::ToBase64String([IO.File]::ReadAllBytes($ctx.Receipt)) -ceq [Convert]::ToBase64String($oldReceipt)) 'Original redirect receipt bytes changed after rollback.'
        }elseif($case -ceq 'Unknown'){
            Check ([IO.File]::Exists($ctx.Journal)) 'Uncertain transaction lost recovery journal.'
            Check ([IO.File]::ReadAllText((Join-Path $root 'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1')).EndsWith('unknown bytes')) 'Unknown closure bytes overwritten.'
        }
    }


    # Exercise the exported trusted operator with exact setup archives and a
    # mocked attestation verifier/active runtime only. Native route replacement
    # is real in the disposable current-user root; no real network or launch.
    $approvedParent=Join-Path $area 'ApprovedOperator'
    $root=Join-Path $approvedParent 'Managed'
    $null=[IO.Directory]::CreateDirectory($root)
    foreach($key in $oldMap.Keys){
        $path=Join-Path $root $key
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        [IO.File]::WriteAllBytes($path,[byte[]]$oldMap[$key])
    }
    [IO.File]::WriteAllText((Join-Path $approvedParent 'DeviceSettings.json'),'{"Environment":"InternetCafe"}')
    $ctx=& $m {param($r,$o) Get-EntryMaintenanceContext $r $o} $root $owner
    $receipt=& $m {param($r,$o,$h) Get-EntryMaintenanceReceipt $r $o $h $null} $root $owner $old.Digest
    [IO.File]::WriteAllBytes($ctx.Receipt,$receipt)
    $installer=& $m {$script:Installer}
    $trust=& $m {& $script:Setup {$script:Trust}}
    $oldSetupVersion='2026.12.22.5';$newSetupVersion='2026.12.24.20'
    $oldSource='d'*40;$newSource='f'*40
    $verifyDir=Join-Path $area 'Verifier';$null=[IO.Directory]::CreateDirectory($verifyDir)
    $gh=Join-Path $verifyDir 'gh.exe';$trustRoot=Join-Path $verifyDir 'trusted-root.jsonl'
    [IO.File]::WriteAllText($gh,'inert approved verifier fixture')
    [IO.File]::WriteAllText($trustRoot,'inert approved trust fixture')
    $ghPin=(Get-FileHash -LiteralPath $gh).Hash.ToLowerInvariant()
    $rootPin=(Get-FileHash -LiteralPath $trustRoot).Hash.ToLowerInvariant()
    # Reconstruct using the exact pins of this approved fixture (production
    # pin inputs are the independently approved signed verifier and root).
    $operatorPolicy=$policy.Clone();$operatorPolicy.IndependentVerifierSha256=$ghPin;$operatorPolicy.IndependentRootSha256=$rootPin
    $oldOp=& $m {param($a,$o,$p,$f) New-EntryMaintenancePlanFromSetup $a $o $p $f} $area $owner $operatorPolicy $oldFiles
    $oldOpMap=& $m {param($p) Get-EntryMaintenancePlanMap $p} $oldOp
    foreach($key in $oldOpMap.Keys){[IO.File]::WriteAllBytes((Join-Path $root $key),[byte[]]$oldOpMap[$key])}
    $receipt=& $m {param($r,$o,$h) Get-EntryMaintenanceReceipt $r $o $h $null} $root $owner $oldOp.Digest
    [IO.File]::WriteAllBytes($ctx.Receipt,$receipt)
    $stateBytes=& $installer {param($r,$p,$o) $c=New-CoreStateContext $r $p $o; Get-CoreStateBytes $c (New-CoreInitialState $c)} $root $operatorPolicy $owner
    [IO.File]::WriteAllBytes($ctx.State,[byte[]]$stateBytes)
    $before=(Get-FileHash -LiteralPath $ctx.State).Hash
    Add-Type -AssemblyName System.IO.Compression
    function Write-SetupArchive($Directory,$Files,$Version,$Source){
        $null=[IO.Directory]::CreateDirectory($Directory)
        $archive=Join-Path $Directory 'cafe-core-setup.zip'
        $proof=Join-Path $Directory 'core-setup-proof.jsonl'
        $copy=$Files.Clone()
        $copy['core-setup.json']=$utf.GetBytes((& $m {param($v,$s) & $script:Setup {param($v,$s) Get-CafeGitHubCoreSetupIdentity $v $s} $v $s} $Version $Source))
        $f=[IO.FileStream]::new($archive,'CreateNew','Write','None')
        try{
            $zip=[IO.Compression.ZipArchive]::new($f,[IO.Compression.ZipArchiveMode]::Create,$true)
            try{foreach($leaf in $copy.Keys){$item=$zip.CreateEntry($leaf);$item.ExternalAttributes=0;$w=$item.Open();try{$b=[byte[]]$copy[$leaf];$w.Write($b,0,$b.Length)}finally{$w.Dispose()}}}
            finally{$zip.Dispose()}
        }finally{$f.Dispose()}
        [IO.File]::WriteAllText($proof,'inert matching proof fixture')
        return @{Archive=$archive;Proof=$proof;Sha=(Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant()}
    }
    $a=Write-SetupArchive (Join-Path $area 'OldSetup') $oldFiles $oldSetupVersion $oldSource
    $b=Write-SetupArchive (Join-Path $area 'NewSetup') $newFiles $newSetupVersion $newSource
    & $trust {
        param($v1,$v2,$s1,$s2)
        $script:FixtureProofs=@{$v1=$s1;$v2=$s2}
        function script:Get-AuthenticodeSignature($LiteralPath){return [pscustomobject]@{Status='Valid';SignatureType='Authenticode';SignerCertificate=$true}}
        function script:Invoke-CafeAttestationVerifier([string]$Verifier,[string[]]$Arguments,[string]$Folder){
            $line=$Arguments -join ' '
            foreach($version in $script:FixtureProofs.Keys){
                if($line -clike ('* --source-ref refs/tags/cafe-github-core-v'+$version+' *') -and $line -clike ('* --source-digest '+$script:FixtureProofs[$version]+' *') -and
                    $line -clike '* --signer-workflow fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml *'){return $true}
            }
            return $false
        }
    } $oldSetupVersion $newSetupVersion $oldSource $newSource
    & $installer {
        param($p,$o)
        $script:FixtureProfile=$p;$script:FixtureOwner=$o
        function script:Get-CoreProfile {[pscustomobject]@{Parent=$script:FixtureProfile;Owner=$script:FixtureOwner}}
        function script:Open-CoreDesktopSlot($Policy,$Version,$Source){
            if($Version -cne $Policy.Version -or $Source -cne $Policy.ApprovedSourceSha){throw 'Operator changed enrollment.'}
            $s=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Core';Version=$Version;SourceSha=$Source}
            $s|Add-Member ScriptMethod Dispose {}
            return $s
        }
        function script:Get-CoreLauncherScript($Slot){if($Slot.Status -cne 'RetainedProofVerifiedHeld'){throw 'Unverified slot.'};return 'inert'}
    } $approvedParent $owner
    & $m {function script:Get-Process {param($Name,$ErrorAction) return}}
    $options=@{Operation='Upgrade';OldSetupArchivePath=$a.Archive;OldSetupProofPath=$a.Proof;OldSetupVersion=$oldSetupVersion;OldSetupSourceSha=$oldSource;
        IndependentOldSetupSha256=$a.Sha;NewSetupArchivePath=$b.Archive;NewSetupProofPath=$b.Proof;NewSetupVersion=$newSetupVersion;NewSetupSourceSha=$newSource;IndependentNewSetupSha256=$b.Sha;
        EnrollmentVersion=$operatorPolicy.Version;MinimumVersion=$operatorPolicy.MinimumVersion;EnrollmentSourceSha=$operatorPolicy.ApprovedSourceSha;VerifierPath=$gh;TrustedRootPath=$trustRoot;
        IndependentVerifierSha256=$ghPin;IndependentRootSha256=$rootPin;ExplicitConsent=$true;Confirm=$false}
    $bad=$options.Clone();$bad.IndependentNewSetupSha256='0'*64
    Check ((Invoke-CafeVerifiedCoreEntryMaintenance @bad) -ceq 'EntryMaintenanceNotVerified') 'Wrong independent setup digest accepted.'
    $bad=$options.Clone();$bad.NewSetupSourceSha='2'*40
    Check ((Invoke-CafeVerifiedCoreEntryMaintenance @bad) -ceq 'EntryMaintenanceNotVerified') 'Wrong independently approved setup source accepted.'
    $approvedResult=Invoke-CafeVerifiedCoreEntryMaintenance @options
    Check ($approvedResult -ceq 'CoreEntryUpgraded') ('Exact approved operator integration failed: '+$approvedResult)
    Check ((Get-FileHash -LiteralPath $ctx.State).Hash -ceq $before) 'Exported operator altered runtime state.'
    $options.Operation='Restore'
    Check ((Invoke-CafeVerifiedCoreEntryMaintenance @options) -ceq 'PreviousEntryRestored') 'Exact explicit operator rollback failed.'
    Check ((Get-FileHash -LiteralPath (Join-Path $root 'entry\cafe.bat')).Hash.ToLowerInvariant() -ceq $oldOp.Digest) 'Exported operator failed to restore prior entry.'
    $options.Operation='Upgrade'
    $badReceipt=& $m {param($r,$o,$h) Get-EntryMaintenanceReceipt $r $o $h $null} $root 'S-1-5-21-1-2-3-9999' $oldOp.Digest
    [IO.File]::WriteAllBytes($ctx.Receipt,$badReceipt)
    $detail='stale'
    Check ((Invoke-CafeVerifiedCoreEntryMaintenance @options -RecoveryDiagnostic ([ref]$detail)) -ceq 'RecoveryRequired') 'Exported operator changed failure outcome.'
    Check ($detail.Stage -ceq 'ReadReceipt' -and $detail.EntryClosure -ceq 'Old' -and $detail.Journal -ceq 'Absent') 'Exported closed diagnostic missing.'
    Check ((Get-FileHash -LiteralPath $ctx.State).Hash -ceq $before) 'Failed exported diagnostic changed runtime state.'
    $parent=Join-Path $area 'Barrier'
    $root=Join-Path $parent 'Managed'
    $null=[IO.Directory]::CreateDirectory($root)
    [IO.File]::WriteAllText((Join-Path $root 'github-core-entry-maintenance.v1'),'interrupted fixture')
    $installer=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -Force -DisableNameChecking
    $blocked=& $installer {
        param($p,$o)
        $script:FixtureParent=$p;$script:FixtureOwner=$o
        function script:Get-CoreProfile {[pscustomobject]@{Parent=$script:FixtureParent;Owner=$script:FixtureOwner}}
        function script:Assert-CoreMode($p){}
        function script:Get-Process {param($Name,$ErrorAction) return}
        function script:Invoke-CoreManualRecheckLoop {throw 'Unexpected discovery or launch.'}
        try{Start-CafeGitHubCoreDesktop -Owner $o -Version '2026.12.22.5' -MinimumVersion '2026.12.22.5' -Source ('a'*40) -GhPin ('b'*64) -RootPin ('c'*64);return $false}
        catch{return ($_.Exception.Message -ceq 'Managed Cafe entry maintenance requires recovery.')}
    } $parent $owner
    Check ($blocked -and -not [IO.File]::Exists((Join-Path $root 'github-core-live-window.lock'))) 'New stable entry did not block pending maintenance before launch/discovery.'
    'PASS: native two-version deterministic Core stable entry/closure/DPAPI receipt selection, exact rollback, interrupted recovery, unknown/busy refusal, unchanged runtime selection/settings. No live setup, GitHub proof or game launch.'
}finally{
    $item=Get-Item -LiteralPath $area -ErrorAction SilentlyContinue
    if($item -and $item.Name -ceq $name -and $item.Parent.FullName.TrimEnd('\') -ieq $rootBase -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $item.FullName -Recurse -Force}
}
