#Requires -Version 5.1
# Trusted local operator only; never execute this module from a setup archive.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Setup=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreSetup.psm1') -PassThru -DisableNameChecking
$script:Installer=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreFirstInstall.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Leaves=@(
    'entry\cafe.bat',
    'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1',
    'github-core\launcher\managed\CafeManagedGitHubRuntimeAttestation.psm1',
    'github-core\launcher\managed\CafeManagedGitHubReleaseLocator.psm1',
    'github-core\launcher\managed\CafeManagedInstallerAttestation.psm1',
    'github-core\home-remote\managed\CafeManagedCore.psm1'
)
function Get-EntryMaintenanceHash([byte[]]$Bytes){& $script:Core {param($b) Get-CafeManagedSHA $b} $Bytes}
function Read-EntryMaintenanceBytes([string]$Path,[int]$Max=262144){return ,(& $script:Core {param($p,$n) ,(Read-CafeManagedBytes $p $n)} $Path $Max)}
function Assert-EntryMaintenancePath([string]$Path,[switch]$Missing){
    & $script:Core {param($p,$m) Assert-CafeManagedPath $p -MayBeMissing:$m} $Path ([bool]$Missing)
}
function Get-EntryMaintenancePlanMap($Plan){
    $map=[ordered]@{'entry\cafe.bat'=[byte[]]$Plan.Entry}
    foreach($leaf in $Plan.Files.Keys){$map.Add(('github-core\'+$leaf),[byte[]]$Plan.Files[$leaf])}
    if($map.Count -ne $script:Leaves.Count -or (Get-EntryMaintenanceHash $map['entry\cafe.bat']) -cne $Plan.Digest){throw 'Unexpected exact entry plan.'}
    foreach($leaf in $script:Leaves){
        if(-not $map.Contains($leaf) -or $map[$leaf].Length -lt 1 -or $map[$leaf].Length -gt 256KB){throw 'Unexpected entry plan member.'}
        if($leaf -cne 'entry\cafe.bat'){
            $relative=$leaf.Substring('github-core\'.Length)
            if((Get-EntryMaintenanceHash $map[$leaf]) -cne $Plan.Pins[$relative]){throw 'Entry closure hash differs.'}
        }
    }
    return $map
}
function Get-EntryMaintenanceReceipt([string]$Root,[string]$Owner,[string]$Digest,[byte[]]$Bytes){
    Add-Type -AssemblyName System.Security
    $entropy=$script:Utf8.GetBytes('CafeGitHubCorePortableRedirect-v1|'+$Root.ToUpperInvariant())
    $expected=$script:Utf8.GetBytes((ConvertTo-Json -Compress -InputObject ([ordered]@{schema=1;owner=$Owner;family='Core';entrySha256=$Digest})))
    if($Bytes){
        $clear=[Security.Cryptography.ProtectedData]::Unprotect($Bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        if([Convert]::ToBase64String($clear) -cne [Convert]::ToBase64String($expected)){throw 'Core entry receipt does not match exact old owner and digest.'}
        return ,$Bytes
    }
    return ,([Security.Cryptography.ProtectedData]::Protect($expected,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
function Write-EntryMaintenanceBytes([string]$Path,[byte[]]$Bytes,[string]$Expected){
    Assert-EntryMaintenancePath $Path -Missing
    $tmp=$Path+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
    $owned=$false;$file=$null
    try{
        $file=[IO.FileStream]::new($tmp,'CreateNew','Write','None');$owned=$true
        $file.Write($Bytes,0,$Bytes.Length);$file.Flush($true);$file.Dispose();$file=$null
        if($Expected){
            if((Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $Path 256KB)) -cne $Expected){throw 'Entry maintenance compare-and-swap failed.'}
            [IO.File]::Replace($tmp,$Path,[NullString]::Value)
        }else{[IO.File]::Move($tmp,$Path)}
        $owned=$false
        if((Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $Path 256KB)) -cne (Get-EntryMaintenanceHash $Bytes)){throw 'Entry maintenance read-back mismatch.'}
    }finally{if($file){$file.Dispose()};if($owned){[IO.File]::Delete($tmp)}}
}
function Get-EntryMaintenanceRow($Context,$Old,$New,[string]$OldSetup,[string]$NewSetup,[string]$StateHash,[byte[]]$OldReceipt,[byte[]]$NewReceipt){
    $oldMap=[ordered]@{};$newMap=[ordered]@{}
    foreach($leaf in $script:Leaves){$oldMap[$leaf]=Get-EntryMaintenanceHash $Old[$leaf];$newMap[$leaf]=Get-EntryMaintenanceHash $New[$leaf]}
    return [ordered]@{schema=1;owner=$Context.Owner;family='Core';oldSetup=$OldSetup;newSetup=$NewSetup;state=$StateHash;
        old=$oldMap;new=$newMap;oldReceipt=[Convert]::ToBase64String($OldReceipt);newReceipt=[Convert]::ToBase64String($NewReceipt)}
}
function Get-EntryMaintenanceContext([string]$Root,[string]$Owner){
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){throw 'Expected current registered Core owner.'}
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $Root
    return @{Root=$Root;Owner=$Owner;Receipt=(Join-Path $Root 'github-core-portable-redirect.v1');State=(Join-Path $Root 'github-core-state.v1');
        Journal=(Join-Path $Root 'github-core-entry-maintenance.v1');Entropy=$script:Utf8.GetBytes('CafeGitHubCoreEntryMaintenance-v1|'+$Root.ToUpperInvariant())}
}
function Read-EntryMaintenanceJournal($Context,$Old,$New,[string]$OldSetup,[string]$NewSetup,[string]$StateHash){
    $sealed=Read-EntryMaintenanceBytes $Context.Journal 256KB
    Add-Type -AssemblyName System.Security
    $raw=$script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($sealed,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
    $r=ConvertFrom-Json $raw
    $oldReceipt=[Convert]::FromBase64String($r.oldReceipt);$newReceipt=[Convert]::FromBase64String($r.newReceipt)
    if($oldReceipt.Length -lt 1 -or $oldReceipt.Length -gt 16KB -or $newReceipt.Length -lt 1 -or $newReceipt.Length -gt 16KB){throw 'Invalid protected redirect journal length.'}
    $null=Get-EntryMaintenanceReceipt $Context.Root $Context.Owner (Get-EntryMaintenanceHash $Old['entry\cafe.bat']) $oldReceipt
    $null=Get-EntryMaintenanceReceipt $Context.Root $Context.Owner (Get-EntryMaintenanceHash $New['entry\cafe.bat']) $newReceipt
    $expected=Get-EntryMaintenanceRow $Context $Old $New $OldSetup $NewSetup $StateHash $oldReceipt $newReceipt
    if((ConvertTo-Json -InputObject $expected -Depth 5 -Compress) -cne $raw){throw 'Entry maintenance journal differs from independently approved inputs.'}
    return @{OldReceipt=$oldReceipt;NewReceipt=$newReceipt;Digest=(Get-EntryMaintenanceHash $sealed)}
}
function Set-EntryMaintenanceSelection($Context,$Old,$New,$Journal,[ValidateSet('Forward','Restore')][string]$Direction,[scriptblock]$Idle){
    # Existing entry closure checks every file before import. During a partial
    # install neither mixed route can run. All writes are old/new exact CAS;
    # third-party content is preserved and requires explicit recovery.
    $from=if($Direction -ceq 'Forward'){$Old}else{$New}
    $to=if($Direction -ceq 'Forward'){$New}else{$Old}
    $fromReceipt=if($Direction -ceq 'Forward'){$Journal.OldReceipt}else{$Journal.NewReceipt}
    $toReceipt=if($Direction -ceq 'Forward'){$Journal.NewReceipt}else{$Journal.OldReceipt}
    # Before any mutation verify all leaves and the receipt against both
    # independently approved images. Unknown bytes never trigger partial writes.
    foreach($leaf in $script:Leaves){
        $actual=Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes (Join-Path $Context.Root $leaf))
        if($actual -cne (Get-EntryMaintenanceHash $from[$leaf]) -and $actual -cne (Get-EntryMaintenanceHash $to[$leaf])){throw 'Unknown entry closure bytes.'}
    }
    $actual=Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $Context.Receipt 16KB)
    if($actual -cne (Get-EntryMaintenanceHash $fromReceipt) -and $actual -cne (Get-EntryMaintenanceHash $toReceipt)){throw 'Unknown redirect receipt bytes.'}
    foreach($leaf in @($script:Leaves|Where-Object {$_ -cne 'entry\cafe.bat'})){
        $ready=& $Idle;if($ready -isnot [bool] -or -not $ready){throw 'DeferredBusy'}
        $path=Join-Path $Context.Root $leaf
        $actual=Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $path)
        $a=Get-EntryMaintenanceHash $from[$leaf];$b=Get-EntryMaintenanceHash $to[$leaf]
        if($actual -ceq $b){continue}
        if($actual -cne $a){throw 'Unknown entry closure bytes.'}
        Write-EntryMaintenanceBytes $path $to[$leaf] $a
    }
    $ready=& $Idle;if($ready -isnot [bool] -or -not $ready){throw 'DeferredBusy'}
    foreach($record in @(@{Path=(Join-Path $Context.Root 'entry\cafe.bat');A=$from['entry\cafe.bat'];B=$to['entry\cafe.bat']},
        @{Path=$Context.Receipt;A=$fromReceipt;B=$toReceipt})){
        $actual=Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $record.Path)
        $a=Get-EntryMaintenanceHash $record.A;$b=Get-EntryMaintenanceHash $record.B
        if($actual -ceq $b){continue}
        if($actual -cne $a){throw 'Unknown stable entry or receipt bytes.'}
        Write-EntryMaintenanceBytes $record.Path $record.B $a
    }
    foreach($leaf in $script:Leaves){if((Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes (Join-Path $Context.Root $leaf))) -cne (Get-EntryMaintenanceHash $to[$leaf])){throw 'Incomplete exact entry selection.'}}
    if((Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $Context.Receipt 16KB)) -cne (Get-EntryMaintenanceHash $toReceipt)){throw 'Incomplete exact receipt selection.'}
}
# Optional diagnostics are a closed, in-memory observation only. They never
# add a receipt, authorize recovery, emit exception text or affect the result.
function Get-EntryMaintenanceFailureCategory($Record){
    try{
        $e=$Record.Exception
        for($i=0;$i -lt 4 -and $e;$i++){
            if($e -is [UnauthorizedAccessException]){return 'AccessDenied'}
            if($e -is [Security.Cryptography.CryptographicException]){return 'CryptographicFailure'}
            if($e -is [IO.IOException]){return 'IoFailure'}
            $e=$e.InnerException
        }
    }catch{}
    return 'GuardOrScriptFailure'
}
function Get-EntryMaintenanceFailureShape($Context,$Old,$New,[bool]$Held){
    $shape=[ordered]@{Journal='Unknown';EntryClosure='Unknown'}
    if(-not $Held){return $shape}
    try{
        Assert-EntryMaintenancePath $Context.Journal -Missing
        $attr=[IO.File]::GetAttributes($Context.Journal)
        if(-not ($attr -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint))){
            Assert-EntryMaintenancePath $Context.Journal
            $shape.Journal='Present'
        }
    }catch [IO.FileNotFoundException] {$shape.Journal='Absent'}catch{}
    if($null -eq $Old -or $null -eq $New){return $shape}
    try{
        $oldOnly=$false;$newOnly=$false
        foreach($leaf in $script:Leaves){
            $actual=Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes (Join-Path $Context.Root $leaf))
            $a=Get-EntryMaintenanceHash $Old[$leaf];$b=Get-EntryMaintenanceHash $New[$leaf]
            if($actual -cne $a -and $actual -cne $b){return $shape}
            if($actual -ceq $a -and $actual -cne $b){$oldOnly=$true}
            if($actual -ceq $b -and $actual -cne $a){$newOnly=$true}
        }
        $shape.EntryClosure=if($oldOnly -and $newOnly){'Mixed'}elseif($oldOnly){'Old'}elseif($newOnly){'New'}else{'Unknown'}
    }catch{}
    return $shape
}
function Invoke-EntryMaintenanceTransaction($Context,$OldPlan,$NewPlan,[string]$OldSetup,[string]$NewSetup,
    [ValidateSet('Upgrade','Restore')][string]$Operation,[scriptblock]$Idle,[scriptblock]$VerifyActive,[scriptblock]$VerifyHealth,[ref]$Diagnostic){
    $stage='LockAdmission';$failureStage=$null;$failureCategory=$null;$recoveryStage=$null;$recoveryCategory=$null
    if($Diagnostic){try{$Diagnostic.Value=$null}catch{}}
    $Old=$null;$New=$null
    $locks=[Collections.Generic.List[IO.FileStream]]::new();$journal=$null
    try{
        foreach($leaf in @('github-core-desktop.lock','github-core-live-window.lock','activity.lock')){
            $path=Join-Path $Context.Root $leaf;Assert-EntryMaintenancePath $path -Missing
            try{$locks.Add([IO.FileStream]::new($path,'OpenOrCreate','ReadWrite','None'))}catch{return 'DeferredBusy'}
        }
        $stage='IdleAdmission'
        $ready=& $Idle;if($ready -isnot [bool] -or -not $ready){return 'DeferredBusy'}
        $stage='PlanMap'
        $Old=Get-EntryMaintenancePlanMap $OldPlan;$New=Get-EntryMaintenancePlanMap $NewPlan
        if($OldPlan.Digest -ceq $NewPlan.Digest){return 'SameEntry'}
        $stage='ReadState'
        $state=Read-EntryMaintenanceBytes $Context.State 16KB
        $stateHash=Get-EntryMaintenanceHash $state
        $stage='ActiveProof'
        $proof=& $VerifyActive
        if($proof -isnot [bool] -or -not $proof){return 'ActiveCoreNotVerified'}
        $stage='ReadJournal'
        if([IO.File]::Exists($Context.Journal)){
            $journal=Read-EntryMaintenanceJournal $Context $Old $New $OldSetup $NewSetup $stateHash
        }else{
            $stage='ReadEntryClosure'
            $allOld=$true;$allNew=$true
            foreach($leaf in $script:Leaves){
                $actual=Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes (Join-Path $Context.Root $leaf))
                if($actual -cne (Get-EntryMaintenanceHash $Old[$leaf])){$allOld=$false}
                if($actual -cne (Get-EntryMaintenanceHash $New[$leaf])){$allNew=$false}
            }
            if(-not $allOld -and -not $allNew){return 'ExistingEntryNotVerified'}
            $stage='ReadReceipt'
            $receiptBytes=Read-EntryMaintenanceBytes $Context.Receipt 16KB
            if($allOld){
                $oldReceipt=Get-EntryMaintenanceReceipt $Context.Root $Context.Owner $OldPlan.Digest $receiptBytes
                if($Operation -ceq 'Restore'){return 'AlreadyPreviousEntryRestored'}
                $newReceipt=Get-EntryMaintenanceReceipt $Context.Root $Context.Owner $NewPlan.Digest $null
            }else{
                $newReceipt=Get-EntryMaintenanceReceipt $Context.Root $Context.Owner $NewPlan.Digest $receiptBytes
                if($Operation -ceq 'Upgrade'){return 'AlreadyCoreEntryUpgraded'}
                # Explicit post-commit stable-entry rollback is allowed from
                # the exact independently approved new closure, not from a
                # hash discovered on disk. Re-protect the same prior owner/
                # digest receipt, preserving current active runtime state.
                $oldReceipt=Get-EntryMaintenanceReceipt $Context.Root $Context.Owner $OldPlan.Digest $null
            }
            $stage='WriteJournal'
            $row=Get-EntryMaintenanceRow $Context $Old $New $OldSetup $NewSetup $stateHash $oldReceipt $newReceipt
            Add-Type -AssemblyName System.Security
            $sealed=[byte[]][Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json -InputObject $row -Depth 5 -Compress)),$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
            Write-EntryMaintenanceBytes $Context.Journal $sealed ''
            $stage='ReadJournal'
            $journal=Read-EntryMaintenanceJournal $Context $Old $New $OldSetup $NewSetup $stateHash
        }
        $direction=if($Operation -ceq 'Upgrade'){'Forward'}else{'Restore'}
        try{
            $stage='SelectionCas'
            Set-EntryMaintenanceSelection $Context $Old $New $journal $direction $Idle
            $stage='VerifyState'
            if((Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $Context.State 16KB)) -cne $stateHash){throw 'Core selection changed.'}
            $stage='VerifyIdle'
            $ready=& $Idle;if($ready -isnot [bool] -or -not $ready){throw 'DeferredBusy'}
            $stage='VerifyHealth'
            $health=& $VerifyHealth $direction
            if($health -isnot [bool] -or -not $health){throw 'Entry health failed.'}
            $stage='FinalizeJournal'
            if((Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $Context.Journal 256KB)) -cne $journal.Digest){throw 'Recovery journal changed.'}
            [IO.File]::Delete($Context.Journal)
            if($direction -ceq 'Restore'){return 'PreviousEntryRestored'};return 'CoreEntryUpgraded'
        }catch{
            $failureStage=$stage;$failureCategory=Get-EntryMaintenanceFailureCategory $_
            if($direction -ceq 'Restore'){return 'RecoveryRequired'}
            # Do not overwrite unknown third-party files or continue while
            # the exact idle/owner policy no longer holds. Durable journal
            # permits an explicitly approved retry or restoration.
            try{
                $recoveryStage='VerifyState'
                if((Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $Context.State 16KB)) -cne $stateHash){$recoveryCategory='StateChanged';return 'RecoveryRequired'}
                $recoveryStage='SelectionCas'
                Set-EntryMaintenanceSelection $Context $Old $New $journal Restore $Idle
                $recoveryStage='VerifyHealth'
                $healthy=& $VerifyHealth Restore
                if($healthy -isnot [bool] -or -not $healthy){$recoveryCategory='HealthNotVerified';return 'RecoveryRequired'}
                $recoveryStage='FinalizeJournal'
                if((Get-EntryMaintenanceHash (Read-EntryMaintenanceBytes $Context.Journal 256KB)) -cne $journal.Digest){$recoveryCategory='JournalChanged';return 'RecoveryRequired'}
                [IO.File]::Delete($Context.Journal)
                $failureStage=$null
                return 'PreviousEntryRestored'
            }catch{$recoveryCategory=Get-EntryMaintenanceFailureCategory $_;return 'RecoveryRequired'}
        }
    }catch{$failureStage=$stage;$failureCategory=Get-EntryMaintenanceFailureCategory $_;return 'RecoveryRequired'}
    finally{
        if($Diagnostic -and $failureStage){
            try{
                $shape=Get-EntryMaintenanceFailureShape $Context $Old $New ($locks.Count -eq 3)
                $Diagnostic.Value=[pscustomobject]@{Stage=$failureStage;Category=$failureCategory;
                    RecoveryStage=$recoveryStage;RecoveryCategory=$recoveryCategory;Journal=$shape.Journal;EntryClosure=$shape.EntryClosure}
            }catch{}
        }
        foreach($lock in $locks){$lock.Dispose()}
    }
}

function Get-VerifiedEntryMaintenanceSetup($Inputs,[string]$IndependentArchiveSha){
    Assert-EntryMaintenancePath $Inputs.ArchivePath
    $held=[IO.FileStream]::new($Inputs.ArchivePath,'Open','Read','Read')
    try{
        if($held.Length -lt 1 -or $held.Length -gt 2MB){throw 'Unexpected setup archive size.'}
        $hash=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($hash.ComputeHash($held)).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
        if($actual -cne $IndependentArchiveSha){throw 'Independently approved setup archive differs.'}
        return (& $script:Setup {param($i) Get-CafeVerifiedCoreSetupFiles $i} $Inputs)
    }finally{$held.Dispose()}
}
function New-EntryMaintenancePlanFromSetup([string]$Parent,[string]$Owner,$Policy,$Files){
    # The only code imported here is the exact already-verified archive
    # closure, staged into a unique private directory and read-held.
    $root=Join-Path $Parent ('.core-entry-plan-'+[Guid]::NewGuid().ToString('N'))
    $paths=[Collections.Generic.List[string]]::new();$dirs=[Collections.Generic.List[string]]::new()
    $held=[Collections.Generic.List[IO.FileStream]]::new();$ps=$null;$rs=$null
    try{
        & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $root
        if([IO.Directory]::Exists($root)){throw 'Unexpected plan scratch collision.'}
        $identity=[Security.Principal.SecurityIdentifier]::new($Owner)
        $acl=[Security.AccessControl.DirectorySecurity]::new()
        $acl.SetAccessRuleProtection($true,$false)
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($identity,'FullControl','ContainerInherit, ObjectInherit','None','Allow'))
        $null=[IO.Directory]::CreateDirectory($root,$acl);$dirs.Add($root)
        $names=@(& $script:Setup {Get-CafeGitHubCoreSetupNames})
        if($Files.Count -ne $names.Count){throw 'Unexpected setup closure inventory.'}
        foreach($name in $names){
            if($name -ceq 'core-setup.json'){continue}
            $path=Join-Path $root $name.Replace('/','\')
            $parentPath=[IO.Path]::GetDirectoryName($path)
            $create=[Collections.Generic.List[string]]::new()
            for($d=$parentPath;-not [IO.Directory]::Exists($d);$d=[IO.Path]::GetDirectoryName($d)){$create.Add($d)}
            for($i=$create.Count-1;$i -ge 0;$i--){$null=[IO.Directory]::CreateDirectory($create[$i]);$dirs.Add($create[$i])}
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $parentPath
            $bytes=[byte[]]$Files[$name]
            if($bytes.Length -lt 1 -or $bytes.Length -gt 256KB){throw 'Invalid exact setup leaf.'}
            $writer=[IO.FileStream]::new($path,'CreateNew','Write','None');$paths.Add($path)
            try{$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
            $file=[IO.FileStream]::new($path,'Open','Read','Read');$held.Add($file)
            $check=& $script:Core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $file
            if((Get-EntryMaintenanceHash $check) -cne (Get-EntryMaintenanceHash $bytes)){throw 'Verified setup staging changed.'}
        }
        $rs=[RunspaceFactory]::CreateRunspace();$rs.Open()
        $ps=[PowerShell]::Create();$ps.Runspace=$rs
        $module=Join-Path $root 'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1'
        $null=$ps.AddScript({
            param($Path,$Owner,$Enrollment)
            $ErrorActionPreference='Stop'
            $m=Import-Module -Name $Path -PassThru -DisableNameChecking
            return & $m {param($o,$p) New-CoreEntryPlan $o $p} $Owner $Enrollment
        }.ToString()).AddArgument($module).AddArgument($Owner).AddArgument($Policy)
        $rows=@($ps.Invoke())
        if($ps.HadErrors -or $rows.Count -ne 1){throw 'Exact setup failed to reconstruct the stable route.'}
        $plan=$rows[0]
        $null=Get-EntryMaintenancePlanMap $plan
        return $plan
    }finally{
        if($ps){$ps.Dispose()};if($rs){$rs.Dispose()}
        foreach($file in $held){$file.Dispose()}
        for($i=$paths.Count-1;$i -ge 0;$i--){[IO.File]::Delete($paths[$i])}
        for($i=$dirs.Count-1;$i -ge 0;$i--){[IO.Directory]::Delete($dirs[$i],$false)}
    }
}
function Invoke-CafeVerifiedCoreEntryMaintenance {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][ValidateSet('Upgrade','Restore')][string]$Operation,
        [Parameter(Mandatory)][string]$OldSetupArchivePath,[Parameter(Mandatory)][string]$OldSetupProofPath,
        [Parameter(Mandatory)][string]$OldSetupVersion,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$OldSetupSourceSha,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentOldSetupSha256,
        [Parameter(Mandatory)][string]$NewSetupArchivePath,[Parameter(Mandatory)][string]$NewSetupProofPath,
        [Parameter(Mandatory)][string]$NewSetupVersion,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$NewSetupSourceSha,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentNewSetupSha256,
        [Parameter(Mandatory)][string]$EnrollmentVersion,[Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$EnrollmentSourceSha,
        [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
        [Parameter(Mandatory)][switch]$ExplicitConsent,[ref]$RecoveryDiagnostic)
    if($RecoveryDiagnostic){try{$RecoveryDiagnostic.Value=$null}catch{}}
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $WhatIfPreference){return 'NotAuthorized'}
    $slot=$null
    try{
        if((& $script:Core {param($v) Get-CafeManagedVersion $v} $NewSetupVersion) -le (& $script:Core {param($v) Get-CafeManagedVersion $v} $OldSetupVersion)){return 'SetupVersionNotNewer'}
        $account=& $script:Installer {Get-CoreProfile}
        $parent=$account.Parent;$owner=$account.Owner
        & $script:Installer {param($p) Assert-CoreMode $p} $parent
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        $root=Join-Path $parent 'Managed'
        $context=Get-EntryMaintenanceContext $root $owner
        if(-not $PSCmdlet.ShouldProcess('Existing verified current-user Core desktop',('Maintain exact stable entry: '+$Operation))){return 'NotAuthorized'}
        $trust=@{VerifierPath=$VerifierPath;TrustedRootPath=$TrustedRootPath;IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
        $oldInputs=$trust.Clone();$oldInputs.ArchivePath=$OldSetupArchivePath;$oldInputs.ProofPath=$OldSetupProofPath;$oldInputs.Version=$OldSetupVersion;$oldInputs.ApprovedSourceSha=$OldSetupSourceSha
        $newInputs=$trust.Clone();$newInputs.ArchivePath=$NewSetupArchivePath;$newInputs.ProofPath=$NewSetupProofPath;$newInputs.Version=$NewSetupVersion;$newInputs.ApprovedSourceSha=$NewSetupSourceSha
        $oldFiles=Get-VerifiedEntryMaintenanceSetup $oldInputs $IndependentOldSetupSha256
        $newFiles=Get-VerifiedEntryMaintenanceSetup $newInputs $IndependentNewSetupSha256
        $candidateText=$script:Utf8.GetString([byte[]]$newFiles['launcher/managed/CafeManagedGitHubCoreFirstInstall.psm1'])
        if($candidateText -cnotmatch '(?m)^[ \t]*# CAFE_CORE_ENTRY_MAINTENANCE_V1\r?$'){return 'NewEntryMaintenanceCapabilityMissing'}
        # Stable source version is distinct from existing runtime enrollment.
        # Both reconstructed entries retain exactly the original baseline
        # and trust pins; active selection/high-water/previous are never changed.
        $policy=@{Family='Core';Version=$EnrollmentVersion;MinimumVersion=$MinimumVersion;ApprovedSourceSha=$EnrollmentSourceSha;
            VerifierPath=(Join-Path $root 'github-core\trust\gh.exe');TrustedRootPath=(Join-Path $root 'github-core\trust\trusted-root.jsonl');
            IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
        $old=New-EntryMaintenancePlanFromSetup $parent $owner $policy $oldFiles
        $new=New-EntryMaintenancePlanFromSetup $parent $owner $policy $newFiles
        $installer=$script:Installer
        $proofState=@{Slot=$null;State=$null}
        $idle={
            try{& $installer {param($p) Assert-CoreMode $p} $parent;return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))}
            catch{return $false}
        }.GetNewClosure()
        $verify={
            try{
                $proofState.State=& $installer {param($r,$p,$o) Read-CoreState (New-CoreStateContext $r $p $o)} $root $policy $owner
                $proofState.Slot=& $installer {param($p,$v,$s) Open-CoreDesktopSlot $p $v $s} $policy $proofState.State.Active $proofState.State.Source
                $null=& $installer {param($s) Get-CoreLauncherScript $s} $proofState.Slot
                return ($proofState.Slot.Status -ceq 'RetainedProofVerifiedHeld' -and $proofState.Slot.Family -ceq 'Core')
            }catch{return $false}
        }.GetNewClosure()
        $health={
            param($direction)
            try{
                $current=& $installer {param($r,$p,$o) Read-CoreState (New-CoreStateContext $r $p $o)} $root $policy $owner
                $null=& $installer {param($s) Get-CoreLauncherScript $s} $proofState.Slot
                return ((ConvertTo-Json $current -Compress) -ceq (ConvertTo-Json $proofState.State -Compress) -and
                    $proofState.Slot.Status -ceq 'RetainedProofVerifiedHeld')
            }catch{return $false}
        }.GetNewClosure()
        try{
            return Invoke-EntryMaintenanceTransaction $context $old $new ($OldSetupVersion+'|'+$OldSetupSourceSha+'|'+$IndependentOldSetupSha256) ($NewSetupVersion+'|'+$NewSetupSourceSha+'|'+$IndependentNewSetupSha256) $Operation $idle $verify $health $RecoveryDiagnostic
        }finally{if($proofState.Slot -and $proofState.Slot -isnot [string]){$proofState.Slot.Dispose()}}
    }catch{return 'EntryMaintenanceNotVerified'}
}
Export-ModuleMember -Function Invoke-CafeVerifiedCoreEntryMaintenance
