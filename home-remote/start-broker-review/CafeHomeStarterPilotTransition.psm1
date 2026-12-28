#Requires -Version 5.1
# Offline verification and exact owned sign-in action transaction contract.
# It contains no live Scheduler adapter, task registration or process start.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:PilotPin='15da56539c9d655946ed15b59358b16017a1b7678c3ae91330e3122a84594a9f'
$script:LegacyPin='ff7955a2e2564c3410a7734835abb4183b65dded5108cafd93675e7391012c24'
$script:Boot=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -PassThru -DisableNameChecking
$script:Routes=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedHomeSignInTaskRoute.psm1') -PassThru -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterPilotPackage.psm1') -DisableNameChecking -ErrorAction Stop

function Get-CafePilotTransitionHash([byte[]]$Bytes){
    return (& $script:Boot {param($b) Get-ArtifactHash $b} $Bytes)
}
function Assert-CafePilotTransitionOffline([string]$Path,[bool]$Dir){
    $p=& $script:Boot {param($p,$d) Resolve-Artifact $p $d} $Path $Dir
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local){throw 'Expected an offline Windows profile boundary.'}
    $live=[IO.Path]::GetFullPath((Join-Path $local 'CafeLauncher')).TrimEnd('\')
    if($p -ieq $live -or $p.StartsWith(($live+'\'),[StringComparison]::OrdinalIgnoreCase)){
        throw 'Pilot planning cannot open the live Cafe profile.'
    }
    return $p
}
function New-CafePilotExactSignInPlan([byte[]]$AgentBytes,[string]$Owner,[string]$PairTag,
    [string]$OldXml,[string]$TaskDacl,[string]$ApprovedOldActionDigest,[string]$Legacy,[string]$Pilot){
    if($Legacy -cne $script:LegacyPin -or $Pilot -cne $script:PilotPin -or
       (Get-CafePilotTransitionHash $AgentBytes) -cne $Pilot){throw 'Unknown exact pilot or legacy Home package.'}
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($script:Utf8.GetString($AgentBytes),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'The exact pilot package must parse.'}
    foreach($name in @('Get-HomeStagedAgentArguments','Get-HomeAgentArguments','Get-HomeAgentTaskIdentity')){
        $match=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$false))
        if($match.Count -ne 1){throw 'Missing fixed legacy sign-in code.'}
        # This source is the independently frozen pilot hash above. Import
        # only these three pure argument/recognition functions, never bootstrap.
        . ([scriptblock]::Create($match[0].Extent.Text))
    }
    $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $p=@{OwnerSid=$Owner;PowerShellPath=$exe;LegacyArgumentsSha256=$ApprovedOldActionDigest;ControllerPath=''}
    $before=& $script:Routes {param($xml,$acl) ConvertTo-CafeRouteSnapshot $xml $acl} $OldXml $TaskDacl
    $old=& $script:Routes {param($x,$p) Read-CafeRouteSnapshot $x $p} $before $p
    $identity=Get-HomeAgentTaskIdentity $old.Arguments.InnerText
    if(-not $identity -or $identity.Digest -cne $Legacy){throw 'The current task does not use the independently approved prior legacy Home add-on.'}
    # A published previous fallback in the old XML is never modified on
    # rollback. The pilot proposal's primary fallback is the exact prior
    # active legacy bytes, staged under the old hash (not a mutable file).
    $next=Get-HomeStagedAgentArguments $Pilot $Legacy
    $old.Arguments.InnerText=$next
    $after=& $script:Routes {param($xml,$acl) ConvertTo-CafeRouteSnapshot $xml $acl} $old.Document.DocumentElement.OuterXml $old.Security
    $candidatePolicy=@{OwnerSid=$Owner;PowerShellPath=$exe;LegacyArgumentsSha256=(Get-CafePilotTransitionHash ($script:Utf8.GetBytes($next)));ControllerPath=''}
    $new=& $script:Routes {param($x,$p) Read-CafeRouteSnapshot $x $p} $after $candidatePolicy
    $newIdentity=Get-HomeAgentTaskIdentity $new.Arguments.InnerText
    if(-not $newIdentity -or -not $newIdentity.Staged -or $newIdentity.Digest -cne $Pilot -or $newIdentity.Previous -cne $Legacy){
        throw 'The frozen pilot could not describe the exact old fallback.'
    }
    return [pscustomobject]@{Status='PlannedNotInstalled';Owner=$Owner;PairTag=$PairTag;Before=$before;After=$after
        LegacySha256=$Legacy;PilotSha256=$Pilot;OldActionDigest=$ApprovedOldActionDigest;RequiresOldVersionedFallback=$true}
}

function New-CafeHomeStarterPilotTransitionReview {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SignedOfflinePackage,[Parameter(Mandatory)][string]$NewOfflineStagingDirectory,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentExecutableSha256,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedInteractiveOwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedPairTag,
        [Parameter(Mandatory)][string]$IndependentlyVerifiedPrivateServeOrigin,
        [Parameter(Mandatory)][string]$OfflinePriorLegacyAgent,
        [Parameter(Mandatory)][string]$ExistingTaskXml,[Parameter(Mandatory)][string]$ExistingTaskOwnerAndDacl,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ApprovedExistingActionSha256,
        [Parameter(Mandatory)][switch]$IndependentlyReviewed
    )
    # This does not read a live pairing or Scheduler. The separately approved
    # broker capability and pair-specific Settings attestation are verified by
    # the actual exported first-install package receipt function, not a hash
    # supplied by the candidate itself.
    if(-not $IndependentlyReviewed){throw 'Exact pilot and local authority approval required.'}
    $legacy=Assert-CafePilotTransitionOffline $OfflinePriorLegacyAgent $false
    $legacyBytes=& $script:Boot {param($f) return ,(Read-Artifact $f 1MB)} $legacy
    if((Get-CafePilotTransitionHash $legacyBytes) -cne $script:LegacyPin){throw 'Cannot preserve the exact prior legacy Home add-on.'}
    $inputRoot=Assert-CafePilotTransitionOffline $SignedOfflinePackage $true
    $inputAgent=Assert-CafePilotTransitionOffline (Join-Path $inputRoot ('HomeRemote-'+$script:PilotPin+'.ps1')) $false
    $agent=& $script:Boot {param($p) return ,(Read-Artifact $p 1MB)} $inputAgent
    $plan=New-CafePilotExactSignInPlan $agent $ExpectedInteractiveOwnerSid $ExpectedPairTag $ExistingTaskXml $ExistingTaskOwnerAndDacl `
        $ApprovedExistingActionSha256 $script:LegacyPin $script:PilotPin
    $receipt=Confirm-CafeHomeStarterPilotPackage -SignedOfflinePackage $SignedOfflinePackage -IndependentAgentSha256 $script:PilotPin `
        -IndependentExecutableSha256 $IndependentExecutableSha256 -Version $Version -ExpectedInteractiveOwnerSid $ExpectedInteractiveOwnerSid `
        -ExpectedPairTag $ExpectedPairTag -IndependentlyVerifiedPrivateServeOrigin $IndependentlyVerifiedPrivateServeOrigin `
        -OutputDirectory $NewOfflineStagingDirectory -IndependentlyReviewed
    if($receipt.Status -cne 'VerifiedStagedNotInstalled'){throw 'Exact signed pilot staging was not confirmed.'}
    return $plan
}

function Test-CafePilotBoundPairLease([IO.FileStream]$HeldPair,[string]$Expected,[string]$HomeRoot){
    try{
        if(-not $HeldPair.CanRead -or $HeldPair.Name -ine (Join-Path $HomeRoot 'Device.json') -or
           $HeldPair.Length -lt 1 -or $HeldPair.Length -gt 16384){return $false}
        $path=& $script:Boot {param($p) Resolve-Artifact $p $false} $HeldPair.Name
        $pending=& $script:Boot {param($r) Test-ArtifactExists (Join-Path $r 'UnpairPending')} $HomeRoot
        if($pending){return $false}
        # Verify both the held object and the currently named file. The
        # authenticated caller must have opened this with FileShare.Read,
        # denying any concurrent Device.json write/replacement through commit.
        $named=& $script:Boot {param($p) return ,(Read-Artifact $p 16384)} $path
        try{
            if(-not [CafeBootstrapIdentity]::SingleRegular($HeldPair.SafeFileHandle) -or
               (Get-CafePilotTransitionHash $named) -cne $Expected){return $false}
            $HeldPair.Position=0
            $reader=[IO.BinaryReader]::new($HeldPair,$script:Utf8,$true)
            try{$held=$reader.ReadBytes([int]$HeldPair.Length)}finally{$reader.Dispose();$HeldPair.Position=0}
            try{return ((Get-CafePilotTransitionHash $held) -ceq $Expected)}
            finally{[Array]::Clear($held,0,$held.Length)}
        }finally{[Array]::Clear($named,0,$named.Length)}
    }catch{return $false}
}

function Invoke-CafePilotExactTransition($Plan,[string]$HomeRoot,[scriptblock]$Read,[scriptblock]$Apply,[scriptblock]$Journal,[scriptblock]$RecheckApproval){
    # No default/native adapter. The future authenticated installer supplies
    # a same-logon idle fence, signed artifact and pair proof, and task-only
    # compare-and-set/readback. Rollback never writes an unknown third state.
    $heldPair=$null
    try{
        Assert-CafePilotTransitionOffline $HomeRoot $true | Out-Null
        $pair=Assert-CafePilotTransitionOffline (Join-Path $HomeRoot 'Device.json') $false
        $heldPair=[IO.FileStream]::new($pair,'Open','Read','Read')
        if((& $RecheckApproval) -cne 'Approved' -or -not (Test-CafePilotBoundPairLease $HeldPair $Plan.PairTag $HomeRoot) -or (& $Read) -cne $Plan.Before){
            return 'TransitionRefused'
        }
        if((& $Journal $Plan.Before $Plan.After) -cne 'Durable'){return 'TransitionRefused'}
        if((& $RecheckApproval) -cne 'Approved' -or -not (Test-CafePilotBoundPairLease $HeldPair $Plan.PairTag $HomeRoot) -or (& $Read) -cne $Plan.Before){
            return 'RecoveryRequired'
        }
        try{$changed=& $Apply $Plan.Before $Plan.After}catch{$changed=$false}
        $seen=& $Read
        if($changed -is [bool] -and $changed -and $seen -ceq $Plan.After -and
           (Test-CafePilotBoundPairLease $HeldPair $Plan.PairTag $HomeRoot) -and (& $RecheckApproval) -ceq 'Approved'){return 'TransitionObserved'}
        if($seen -ceq $Plan.Before){return 'OriginalPreserved'}
        if($seen -cne $Plan.After){return 'RecoveryRequired'}
        # Lost write acknowledgment: undo only the exact action this
        # transaction prepared, retaining all prior XML/security fields.
        $undid=& $Apply $Plan.After $Plan.Before
        if($undid -is [bool] -and $undid -and (& $Read) -ceq $Plan.Before){return 'OriginalRestored'}
        return 'RecoveryRequired'
    }catch{return 'RecoveryRequired'}
    finally{if($heldPair){$heldPair.Dispose()}}
}

Export-ModuleMember -Function New-CafeHomeStarterPilotTransitionReview
