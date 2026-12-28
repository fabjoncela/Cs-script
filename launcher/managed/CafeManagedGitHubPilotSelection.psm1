#Requires -Version 5.1
# Isolated release selection fixture. No launch, task, shortcut, or live-store operations.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Runtime=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Supervisor=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedSupervisor.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafePilotVersion([string]$Version) {
    return (& $script:Core {param($v) Get-CafeManagedVersion $v} $Version)
}
function Read-CafePilotSelection([string]$File,[string]$Family) {
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $File
    if(-not [IO.File]::Exists($File)){return $null}
    $bytes=& $script:Core {param($p) ,(Read-CafeManagedBytes $p 4096)} $File
    $raw=$script:Utf8.GetString($bytes)
    $state=ConvertFrom-Json -InputObject $raw
    if($null -eq $state -or $state -is [array] -or $state -is [string]){throw 'Invalid pilot selection.'}
    $canonical=[ordered]@{schema=1;family=$Family;confirmed=$state.confirmed;pending=$state.pending;highWater=$state.highWater}
    if((ConvertTo-Json -InputObject $canonical -Compress) -cne $raw -or $state.confirmed -isnot [string] -or
       $state.pending -isnot [string] -or $state.highWater -isnot [string]){throw 'Invalid pilot selection.'}
    $high=Get-CafePilotVersion $state.highWater
    $confirmed=Get-CafePilotVersion $state.confirmed
    if($confirmed -gt $high -or ($state.pending -and
        ((Get-CafePilotVersion $state.pending) -ne $high -or $confirmed -ge $high))){throw 'Inconsistent pilot selection.'}
    return $canonical
}

function Assert-CafePilotSlotApproved([string]$Root,[string]$Family,[string]$Version,[hashtable]$Trust,[hashtable]$ApprovedSources) {
    if(-not $ApprovedSources.ContainsKey($Version) -or $ApprovedSources[$Version] -cnotmatch '\A[a-f0-9]{40}\z'){
        throw 'The pilot version has no independently approved source.'
    }
    $stem='cafe-'+$Family.ToLowerInvariant()+'-runtime-'
    $checked=Test-CafeGitHubRuntimePilotSlot -Family $Family -Version $Version -SourceSha $ApprovedSources[$Version] -SlotDirectory (Join-Path $Root ($stem+$Version)) @Trust
    if($checked.Status -cne 'ProofVerifiedSlotNotActivated'){throw 'Pilot slot verification failed.'}
}

function Update-CafeGitHubPilotSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScratchRoot,
        [Parameter(Mandatory)][ValidateSet('Core','Home')][string]$Family,
        [Parameter(Mandatory)][ValidateSet('Initialize','Begin','ConfirmFixture','Rollback','Read')][string]$Operation,
        [string]$Version,
        [hashtable]$FixtureLifecycle,
        [Parameter(Mandatory)][hashtable]$IndependentSources,
        [Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][string]$IndependentRootSha256
    )
    if($Family -cnotin @('Core','Home')){throw 'Unknown pilot family.'}
    $root=& $script:Runtime {param($p) Get-CafeGitHubPilotPath $p} $ScratchRoot
    $file=Join-Path $root ('pilot-'+$Family.ToLowerInvariant()+'-selection.json')
    $lockFile=$file+'.lock'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $lockFile
    $lock=[IO.FileStream]::new($lockFile,'OpenOrCreate','ReadWrite','None')
    $temp=$null
    try{
        $state=Read-CafePilotSelection $file $Family
        $trust=@{MinimumVersion=$MinimumVersion;VerifierPath=$VerifierPath;TrustedRootPath=$TrustedRootPath;
            IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
        if($Operation -ceq 'Initialize'){
            if($state){throw 'Pilot selection is already initialized.'}
            Assert-CafePilotSlotApproved $root $Family $Version $trust $IndependentSources
            $state=[ordered]@{schema=1;family=$Family;confirmed=$Version;pending='';highWater=$Version}
        }elseif(-not $state){throw 'Pilot selection is not initialized.'}
        else{
            # Every operation checks the retained fallback. Rollback is allowed
            # even when the candidate files or attestation were damaged.
            Assert-CafePilotSlotApproved $root $Family $state.confirmed $trust $IndependentSources
            switch -CaseSensitive ($Operation){
                'Begin' {
                    if($state.pending){throw 'An unfinished pilot attempt must be resolved first.'}
                    if((Get-CafePilotVersion $Version) -le (Get-CafePilotVersion $state.highWater)){throw 'Pilot high-water mark rejected this version.'}
                    Assert-CafePilotSlotApproved $root $Family $Version $trust $IndependentSources
                    $state.pending=$Version
                    $state.highWater=$Version
                }
                'ConfirmFixture' {
                    # Disposable test evidence only. Production confirmation needs
                    # the new process's healthy, paired check-in, not this verb.
                    if(-not $state.pending -or $Version -cne $state.pending){throw 'No matching pending pilot version.'}
                    Assert-CafePilotSlotApproved $root $Family $Version $trust $IndependentSources
                    if($Family -cne 'Home' -or -not $FixtureLifecycle -or $FixtureLifecycle.Count -ne 2 -or
                       $FixtureLifecycle.RestartExpected -isnot [scriptblock] -or $FixtureLifecycle.ReadHealth -isnot [scriptblock]){
                        throw 'A Windows restart and check-in fixture is required to confirm Home.'
                    }
                    $agent=Join-Path $root ('cafe-home-runtime-'+$Version+'\HomeRemote.ps1')
                    $hold=[IO.FileStream]::new($agent,'Open','Read','Read')
                    try{
                        Assert-CafePilotSlotApproved $root $Family $Version $trust $IndependentSources
                        $release=[pscustomobject]@{Version=$Version;AgentPath=$agent}
                        $observed=& $script:Supervisor {
                            param($adapter,$target)
                            Restart-CafeSupervisorExpected $adapter $target 3 75
                        } $FixtureLifecycle $release
                        if(-not $observed){throw 'The fixture agent did not produce a fresh matching check-in.'}
                        Assert-CafePilotSlotApproved $root $Family $Version $trust $IndependentSources
                    }finally{$hold.Dispose()}
                    $state.confirmed=$Version
                    $state.pending=''
                }
                'Rollback' {
                    if(-not $state.pending -or $Version -cne $state.pending){throw 'No matching pending pilot version.'}
                    $state.pending=''
                }
                'Read' {
                    if($state.pending){Assert-CafePilotSlotApproved $root $Family $state.pending $trust $IndependentSources}
                }
                default {throw 'Unknown pilot operation.'}
            }
        }
        if($Operation -cne 'Read'){
            $temp=Join-Path $root ('.pilot-'+[guid]::NewGuid().ToString('N'))
            $bytes=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $state -Compress))
            $out=[IO.FileStream]::new($temp,'CreateNew','Write','None')
            try{$out.Write($bytes,0,$bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
            & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $file
            if([IO.File]::Exists($file)){[IO.File]::Replace($temp,$file,[NullString]::Value)}
            else{[IO.File]::Move($temp,$file)}
            $temp=$null
        }
        [pscustomobject]@{Status='DisposableSelectionOnly';Family=$Family;Confirmed=$state.confirmed;Pending=$state.pending;HighWater=$state.highWater}
    }finally{
        try{if($temp){[IO.File]::Delete($temp)}}finally{$lock.Dispose()}
    }
}
Export-ModuleMember -Function Update-CafeGitHubPilotSelection