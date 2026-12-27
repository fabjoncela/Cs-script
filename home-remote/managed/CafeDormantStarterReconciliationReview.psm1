#Requires -Version 5.1
# Disconnected disposable review only. No production consumer or writer.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:First=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterFirstEnrollment.psm1') -PassThru -DisableNameChecking
$script:SignIn=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -DisableNameChecking
$script:History=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterReviewState.psm1') -PassThru -DisableNameChecking
$script:Runtime=Import-Module (Join-Path $PSScriptRoot '../../launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking

function New-CafeDormantReviewResult([string]$Status){
    [pscustomobject]@{Status=$Status;ReviewOnly=$true;ReconciliationAuthorized=$false;ActivationAuthorized=$false}
}
function Test-CafeDormantReviewInventory([string]$Target,[string]$Version){
    try{
        $slots=Join-Path $Target 'slots';$slot=Join-Path $slots $Version
        foreach($dir in @($Target,$slots,$slot)){
            & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $dir
        }
        $top=@([IO.Directory]::EnumerateFileSystemEntries($Target)|Select-Object -First 3|ForEach-Object{[IO.Path]::GetFileName($_)})
        $versions=@([IO.Directory]::EnumerateFileSystemEntries($slots)|Select-Object -First 2|ForEach-Object{[IO.Path]::GetFileName($_)})
        $files=@([IO.Directory]::EnumerateFileSystemEntries($slot)|Select-Object -First 6|ForEach-Object{[IO.Path]::GetFileName($_)})
        $expected=@('cafe-starter-runtime.manifest.json','cafe-starter-runtime.zip','runtime-proof.jsonl','CafeHomeStartBroker.exe','starter-accepted.v1')
        if($top.Count -ne 2 -or 'slots' -cnotin $top -or 'starter-first-pending.v1' -cnotin $top -or
           $versions.Count -ne 1 -or $versions[0] -cne $Version -or
           $files.Count -ne 5 -or @($files|Where-Object {$_ -cnotin $expected}).Count){return $false}
        foreach($leaf in $expected){& $script:Core {param($p) Assert-CafeManagedPath $p} (Join-Path $slot $leaf)}
        return $true
    }catch{return $false}
}
function Get-CafeDormantReviewObservation($Observed,$Record,[string]$PairSha){
    # Detached review fixture input. A future native producer must independently
    # obtain these exact observations rather than accepting a supplied map.
    try{
        $fields=@('owner','controller','pairSha','registration','receiverAbsent','optionalTaskAbsent','routeVerified','fencesHeld','observedUtc')
        if($Observed -isnot [Collections.IDictionary] -or $Observed.Count -ne $fields.Count -or
           @($Observed.Keys|Where-Object {$_ -cnotin $fields}).Count -or
           $Observed.owner -cne $Record.owner -or $Observed.controller -cne $Record.controller -or $Observed.pairSha -cne $PairSha){return 'Unknown'}
        foreach($field in @('owner','controller','pairSha','registration')){
            if($Observed[$field] -isnot [string]){return 'Unknown'}
        }
        foreach($flag in @('receiverAbsent','optionalTaskAbsent','routeVerified','fencesHeld')){
            if($Observed[$flag] -isnot [bool] -or -not $Observed[$flag]){return 'Unknown'}
        }
        if($Observed.observedUtc -isnot [DateTimeOffset]){return 'Unknown'}
        $age=([DateTimeOffset]::UtcNow-$Observed.observedUtc).TotalSeconds
        if($age -lt 0 -or $age -gt 5){return 'Unknown'}
        switch -CaseSensitive ($Observed.registration){
            'Absent' {return 'Absent'}
            'Legacy' {return 'Partial'}
            'Managed' {return 'Partial'}
            default {return 'Unknown'}
        }
    }catch{return 'Unknown'}
}
function Test-CafeDormantReviewEnvelopePins($Pins){
    try{
        $keys=@('pendingSha256','acceptedSha256')
        if($Pins -isnot [Collections.IDictionary] -or $Pins.Count -ne $keys.Count -or
           @($Pins.Keys|Where-Object {$_ -cnotin $keys}).Count){return $false}
        foreach($key in $keys){
            if($Pins[$key] -isnot [string] -or $Pins[$key] -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
        }
        return $true
    }catch{return $false}
}
function Test-CafeDormantReviewHeldEnvelope([IO.FileStream]$File,[string]$Path,[string]$Digest){
    try{
        if(-not $File -or -not $File.CanRead -or $File.CanWrite -or $File.Name -ine $Path -or
           -not [CafeBootstrapIdentity]::SingleRegular($File.SafeFileHandle) -or
           $File.Length -lt 1 -or $File.Length -gt 12KB){return $false}
        $position=$File.Position
        try{
            $File.Position=0
            $actual=& $script:Core {param($f) Get-CafeManagedSHA (Read-CafeManagedExactStream $f ([int]$f.Length))} $File
            return ($actual -ceq $Digest)
        }finally{$File.Position=$position}
    }catch{return $false}
}
function Get-CafeDormantStarterReconciliationReview {
    param([string]$Managed,[string]$Remote,$Record,[IO.FileStream]$Pair,[IO.FileStream]$OldController,
        [scriptblock]$Verify,[scriptblock]$Recheck,[scriptblock]$Observe,$PriorEnvelopePins,[switch]$DisposableReview)
    # Never callable against an installed root. The future verified native
    # route must supply actual held old-controller and independently obtained
    # remote/session/task observations, not this fixture seam.
    $seed=$null;$accept=$null
    try{
        $base=[IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($Managed))
        $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
        # DPAPI authenticates its protected payload, but native Unprotect can
        # accept appended envelope bytes. The fixture must have independently
        # retained exact preexisting envelope pins. Never derive them here.
        if(-not $DisposableReview -or -not (Test-CafeDormantReviewEnvelopePins $PriorEnvelopePins)){return (New-CafeDormantReviewResult 'Unknown')}
        $pendingPin=$PriorEnvelopePins.pendingSha256;$acceptedPin=$PriorEnvelopePins.acceptedSha256
        if([IO.Path]::GetDirectoryName($base).TrimEnd('\') -ine $temp -or
           [IO.Path]::GetFileName($base) -cnotmatch '\ACafeDormantReconciliationFixture-[a-f0-9]{32}\z' -or
           $Managed -ine (Join-Path $base 'Managed') -or $Remote -ine (Join-Path $base 'HomeRemote') -or
           -not $Pair -or -not $Pair.CanRead -or $Pair.CanWrite -or $Pair.Name -ine (Join-Path $Remote 'Device.json') -or
           -not $OldController -or -not $OldController.CanRead -or $OldController.CanWrite -or
           $OldController.Name -ine (Join-Path $Managed 'entry\CafeManagedUpdateHost.exe') -or
           $Record.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
           $Record.controller -cnotmatch '\A[a-f0-9]{64}\z' -or -not (& $Recheck)){return (New-CafeDormantReviewResult 'Unknown')}
        foreach($dir in @($base,$Managed,$Remote)){& $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $dir}
        foreach($f in @($Pair,$OldController)){
            & $script:Core {param($p) Assert-CafeManagedPath $p} $f.Name
            if(-not [CafeBootstrapIdentity]::SingleRegular($f.SafeFileHandle)){return (New-CafeDormantReviewResult 'Unknown')}
        }
        if((Get-FileHash -LiteralPath $OldController.Name -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Record.controller){return (New-CafeDormantReviewResult 'Unknown')}
        $pairSha=(Get-FileHash -LiteralPath $Pair.Name -Algorithm SHA256).Hash.ToLowerInvariant()
        $target=Join-Path $Managed 'HomeStarter'
        # An interrupted staging sibling or unverified retired ledger is not
        # dormant-only evidence, even when the canonical seed is intact.
        if(@([IO.Directory]::EnumerateFileSystemEntries($Managed,'.starter-first-*')|Select-Object -First 1).Count -or
           -not (& $script:History {param($m,$o) Test-CafeStarterRetirementHistory $m $o} $Managed $Record.owner)){
            return (New-CafeDormantReviewResult 'Unknown')
        }
        $local=& $script:SignIn {param($r) Get-CafeStarterPartialScopedClassification $r} $target
        if($local -ceq 'PartialStarterRecoveryRequired'){return (New-CafeDormantReviewResult 'Partial')}
        if($local -cne 'NoPartialScopedMarker'){return (New-CafeDormantReviewResult 'Unknown')}
        # Reuse old-controller private held pending receipt + asset proof
        # gate. Never create/modify enrollment or a scoped receipt here.
        $seed=& $script:First {param($m,$r,$b,$p,$v,$g) Open-CafeStarterRetainedDormantAtRoot $m $r $b $p $v $g} $Managed $Remote $Record $Pair $Verify $Recheck
        if(-not $seed -or $seed.Status -cne 'DormantSeedProofVerifiedHeld' -or
           -not (Test-CafeDormantReviewInventory $target $seed.Version)){return (New-CafeDormantReviewResult 'Unknown')}
        $slot=Join-Path (Join-Path $target 'slots') $seed.Version
        $pending=Join-Path $target 'starter-first-pending.v1'
        $accepted=Join-Path $slot 'starter-accepted.v1'
        $accept=[IO.FileStream]::new($accepted,'Open','Read','Read')
        if(-not (Test-CafeDormantReviewHeldEnvelope $seed.Handles[0] $pending $pendingPin) -or
           -not (Test-CafeDormantReviewHeldEnvelope $accept $accepted $acceptedPin)){return (New-CafeDormantReviewResult 'Unknown')}
        $offline=& $script:Runtime {param($r,$v,$s,$d,$b) Open-CafePreviouslyAcceptedStarterInputs $r $v $s $d $b} $target $seed.Version $seed.SourceSha $slot $Record
        if(-not $offline -or $offline.Family -cne 'Starter' -or
           $offline.Version -cne $seed.Version -or $offline.SourceSha -cne $seed.SourceSha){return (New-CafeDormantReviewResult 'Unknown')}
        $ob1=Get-CafeDormantReviewObservation (& $Observe) $Record $pairSha
        if($ob1 -ne 'Absent'){return (New-CafeDormantReviewResult $ob1)}
        if(-not (& $Recheck) -or -not (Test-CafeDormantReviewInventory $target $seed.Version) -or
           (Get-FileHash -LiteralPath $Pair.Name -Algorithm SHA256).Hash.ToLowerInvariant() -cne $pairSha -or
           (Get-FileHash -LiteralPath $OldController.Name -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Record.controller){
            return (New-CafeDormantReviewResult 'Unknown')
        }
        $ob2=Get-CafeDormantReviewObservation (& $Observe) $Record $pairSha
        if($ob2 -ne 'Absent'){return (New-CafeDormantReviewResult $ob2)}
        if(-not (& $Recheck) -or -not (Test-CafeDormantReviewInventory $target $seed.Version) -or
           -not (Test-CafeDormantReviewEnvelopePins $PriorEnvelopePins) -or
           $PriorEnvelopePins.pendingSha256 -cne $pendingPin -or $PriorEnvelopePins.acceptedSha256 -cne $acceptedPin -or
           -not (Test-CafeDormantReviewHeldEnvelope $seed.Handles[0] $pending $pendingPin) -or
           -not (Test-CafeDormantReviewHeldEnvelope $accept $accepted $acceptedPin) -or
           @([IO.Directory]::EnumerateFileSystemEntries($Managed,'.starter-first-*')|Select-Object -First 1).Count -or
           -not (& $script:History {param($m,$o) Test-CafeStarterRetirementHistory $m $o} $Managed $Record.owner)){
            return (New-CafeDormantReviewResult 'Unknown')
        }
        # Positive only for disposable fixture evidence; old replacement
        # guard still refuses this nonempty root and is not changed.
        return (New-CafeDormantReviewResult 'DormantOnlyProven')
    }catch{return (New-CafeDormantReviewResult 'Unknown')}
    finally{if($accept){$accept.Dispose()};if($seed){$seed.Dispose()}}
}
Export-ModuleMember -Function @()
