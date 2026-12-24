#Requires -Version 5.1
# New six-target transaction, review-only. Do not call it from the existing
# v2 controller or change its auto guard until complete independent review.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security
function Get-CafeCenterRebindV3Targets([string]$Root){
    $area=[IO.Path]::GetDirectoryName($Root)
    return @((Join-Path $Root 'entry\CafeManagedUpdateHost.exe'),(Join-Path $Root 'github-home-active.v1'),
        (Join-Path $Root 'github-home-signin-recovery.v1'),(Join-Path $Root 'github-home-update-state.v1'),
        (Join-Path $area 'ControlCenter\home-control.v1'),(Join-Path $area 'ControlCenter\home-auto-rebind-consent.v1'))
}
function Assert-CafeCenterRebindV3Locks([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center){
    $expected=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'ControlCenter\install.lock'
    if(-not $Handoff -or -not $Handoff.CanWrite -or $Handoff.Name -ine (Join-Path $Root 'github-home-handoff.lock') -or
       -not $Center -or -not $Center.CanWrite -or $Center.Name -ine $expected){throw 'Exact ordered Home and Center locks required.'}
}
function Get-CafeCenterV3Digest([byte[]]$Bytes){return (& $script:Core {param($b) Get-CafeManagedSHA $b} $Bytes)}
function Read-CafeCenterV3Bytes([string]$Path,[int]$Limit){return ,(& $script:Core {param($p,$n) ,(Read-CafeManagedBytes $p $n)} $Path $Limit)}
function Protect-CafeCenterV3Record([string]$Root,$Record){
    $entropy=$script:Utf8.GetBytes('CafeHomeControllerRebind-v3|'+$Root.ToUpperInvariant())
    return ,([Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $Record -Depth 5 -Compress)),
        $entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
function Read-CafeCenterV3Record([string]$Root,[string]$Path){
    $entropy=$script:Utf8.GetBytes('CafeHomeControllerRebind-v3|'+$Root.ToUpperInvariant())
    $raw=[Security.Cryptography.ProtectedData]::Unprotect((Read-CafeCenterV3Bytes $Path 14MB),$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $r=ConvertFrom-Json -InputObject ($script:Utf8.GetString($raw))
    if($r.schema -ne 3 -or @($r.PSObject.Properties).Count -ne 8 -or $r.id -cnotmatch '\A[a-f0-9]{32}\z' -or
       $r.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $r.pair -cnotmatch '\A[a-f0-9]{64}\z' -or $r.companion -cnotmatch '\A[a-f0-9]{64}\z' -or
       -not $r.route -or $r.route.Length -gt 128KB -or $r.capabilities -cne 'Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate' -or
       @($r.items).Count -ne 6){throw 'Unexpected six-file review schema.'}
    for($i=0;$i -lt 6;$i++){
        $item=$r.items[$i]
        if(@($item.PSObject.Properties).Count -ne 3 -or $item.before -cnotmatch '\A[a-f0-9]{64}\z' -or $item.after -cnotmatch '\A[a-f0-9]{64}\z'){
            throw 'Unexpected reviewed target identity.'
        }
        $old=[Convert]::FromBase64String($item.old);$limit=if($i -eq 0){8MB}elseif($i -ge 4){8KB}else{1MB}
        if($old.Length -lt 1 -or $old.Length -gt $limit -or (Get-CafeCenterV3Digest $old) -cne $item.before){throw 'Reviewed rollback bytes changed.'}
    }
    return $r
}
function Write-CafeCenterV3File([string]$Path,[byte[]]$Bytes,[string]$Expected=''){
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Path
    $temp=Join-Path ([IO.Path]::GetDirectoryName($Path)) ('.rebind-v3-'+[guid]::NewGuid().ToString('N'))
    $owned=$false
    try{
        $f=[IO.FileStream]::new($temp,'CreateNew','Write','None');$owned=$true
        try{$f.Write($Bytes,0,$Bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
        if($Expected){
            if((Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $Path 8MB)) -cne $Expected){throw 'Reviewed target changed at replace.'}
            [IO.File]::Replace($temp,$Path,[NullString]::Value)
        }else{[IO.File]::Move($temp,$Path)}
        $owned=$false
    }finally{if($owned){[IO.File]::Delete($temp)}}
}
function Get-CafeCenterV3Position([string]$Root,$Review){
    $targets=Get-CafeCenterRebindV3Targets $Root
    $positions=@()
    for($i=0;$i -lt 6;$i++){
        $actual=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $targets[$i] 8MB)
        if($actual -ceq $Review.items[$i].before){$positions+='Old'}
        elseif($actual -ceq $Review.items[$i].after){$positions+='New'}
        else{return 'Unknown'}
    }
    if(@($positions|Where-Object {$_ -ceq 'New'}).Count -eq 6){return 'AllNew'}
    if(@($positions|Where-Object {$_ -ceq 'Old'}).Count -eq 6){return 'AllOld'}
    return 'MixedKnown'
}
function Test-CafeCenterV3ReviewGate([string]$Root,$Review,[string]$Owner,[string]$Pair,[string]$Route,[scriptblock]$Gate){
    try{
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or $Review.owner -cne $Owner -or $Review.pair -cne $Pair -or $Review.route -cne $Route){return $false}
        $area=[IO.Path]::GetDirectoryName($Root)
        $p=Join-Path $area 'HomeRemote\Device.json'
        $revoke=Join-Path $area 'HomeRemote\UnpairPending'
        & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $revoke
        return (-not [IO.File]::Exists($revoke) -and (Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $p 64KB)) -ceq $Pair -and
            (Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes (Join-Path $area 'ControlCenter\CafeControlCenter.ps1') 128KB)) -ceq $Review.companion)
    }catch{return $false}
}
# A v3 plan is created only by the independently verified candidate/consent
# adapter. Exact six before/after digests are checked again here; the file
# transaction receives no path input and cannot affect extra local records.
function Stage-CafeCenterRebindV3([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,$Plan,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        if($Plan.Status -cne 'ExactSameCapabilityRebindPlan' -or @($Plan.Before).Count -ne 6 -or @($Plan.Replacement).Count -ne 6){return 'V3PlanNotVerified'}
        $targets=Get-CafeCenterRebindV3Targets $Root
        $journal=Join-Path $Root 'github-home-controller-rebind.v3'
        $marker=Join-Path $Root 'github-home-handoff.pending'
        foreach($path in @($journal,$marker,(Join-Path $Root 'github-home-controller-rebind.v2'))){
            & $script:Core {param($f) Assert-CafeManagedPath $f -MayBeMissing} $path
            if([IO.File]::Exists($path)){return 'V3RecoveryRequired'}
        }
        $items=@()
        for($i=0;$i -lt 6;$i++){
            $limit=if($i -eq 0){8MB}elseif($i -ge 4){8KB}else{1MB}
            $old=Read-CafeCenterV3Bytes $targets[$i] $limit
            $new=[byte[]]$Plan.Replacement[$i]
            $oldHash=Get-CafeCenterV3Digest $old;$newHash=Get-CafeCenterV3Digest $new
            if($new.Length -lt 1 -or $new.Length -gt $limit -or $oldHash -cne $Plan.Before[$i] -or $oldHash -ceq $newHash){return 'V3PlanNotVerified'}
            $items+=,@{old=[Convert]::ToBase64String($old);before=$oldHash;after=$newHash}
        }
        $review=[ordered]@{schema=3;id=[guid]::NewGuid().ToString('N');owner=$Plan.Owner;pair=$Plan.Pair;route=$Plan.Route;
            capabilities=$Plan.Capabilities;companion=$Plan.CompanionDigest;items=$items}
        if(-not(Test-CafeCenterV3ReviewGate $Root $review $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V3Deferred'}
        Write-CafeCenterV3File $journal (Protect-CafeCenterV3Record $Root $review)
        $verified=Read-CafeCenterV3Record $Root $journal
        if($verified.id -cne $review.id){return 'V3RecoveryRequired'}
        Write-CafeCenterV3File $marker ($script:Utf8.GetBytes('controller-rebind-v3:'+ $review.id))
        for($i=0;$i -lt 6;$i++){
            if(-not(Test-CafeCenterV3ReviewGate $Root $review $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V3RecoveryRequired'}
            Write-CafeCenterV3File $targets[$i] ([byte[]]$Plan.Replacement[$i]) $review.items[$i].before
        }
        if((Get-CafeCenterV3Position $Root $review) -cne 'AllNew' -or
           -not(Test-CafeCenterV3ReviewGate $Root $review $Plan.Owner $Plan.Pair $Plan.Route $Gate)){return 'V3RecoveryRequired'}
        if($script:Utf8.GetString((Read-CafeCenterV3Bytes $marker 128)) -cne ('controller-rebind-v3:'+$review.id)){return 'V3RecoveryRequired'}
        [IO.File]::Delete($marker)
        return 'V3ControllerStagedForHealthCheck'
    }catch{return 'V3RecoveryRequired'}
}
function Restore-CafeCenterRebindV3([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,
    [string]$Owner,[string]$Pair,[string]$Route,[string]$Previous,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        $journal=Join-Path $Root 'github-home-controller-rebind.v3'
        $marker=Join-Path $Root 'github-home-handoff.pending'
        $review=Read-CafeCenterV3Record $Root $journal
        if($review.items[0].before -cne $Previous -or -not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $Gate)){return 'V3RecoveryRequired'}
        if((Get-CafeCenterV3Position $Root $review) -ceq 'Unknown'){return 'V3RecoveryRequired'}
        $expectedMarker='controller-rebind-v3:'+$review.id
        if([IO.File]::Exists($marker)){
            if($script:Utf8.GetString((Read-CafeCenterV3Bytes $marker 128)) -cne $expectedMarker){return 'V3RecoveryRequired'}
        }else{Write-CafeCenterV3File $marker ($script:Utf8.GetBytes($expectedMarker))}
        $targets=Get-CafeCenterRebindV3Targets $Root
        # Restore in reverse order so the old binding and old consent are in
        # place before the previous executable can become usable again.
        for($i=5;$i -ge 0;$i--){
            if(-not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $Gate)){return 'V3RecoveryRequired'}
            $actual=Get-CafeCenterV3Digest (Read-CafeCenterV3Bytes $targets[$i] 8MB)
            if($actual -ceq $review.items[$i].before){continue}
            if($actual -cne $review.items[$i].after){return 'V3RecoveryRequired'}
            Write-CafeCenterV3File $targets[$i] ([Convert]::FromBase64String($review.items[$i].old)) $actual
        }
        if((Get-CafeCenterV3Position $Root $review) -cne 'AllOld' -or -not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $Gate)){
            return 'V3RecoveryRequired'
        }
        # Keep journal until the marker is deleted. Interrupted archive can
        # repeat exact AllOld restore; old boot is separately health-tested.
        if($script:Utf8.GetString((Read-CafeCenterV3Bytes $marker 128)) -cne $expectedMarker){return 'V3RecoveryRequired'}
        [IO.File]::Delete($marker)
        $archive=Join-Path $Root ('github-home-controller-restored-'+$review.items[0].after+'.v3')
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $archive
        [IO.File]::Move($journal,$archive)
        return 'V3PreviousControllerRestored'
    }catch{return 'V3RecoveryRequired'}
}
function Confirm-CafeCenterRebindV3([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,
    [string]$Owner,[string]$Pair,[string]$Route,[string]$Controller,[scriptblock]$FreshHealthGate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        $journal=Join-Path $Root 'github-home-controller-rebind.v3'
        $marker=Join-Path $Root 'github-home-handoff.pending'
        $review=Read-CafeCenterV3Record $Root $journal
        if([IO.File]::Exists($marker) -or $review.items[0].after -cne $Controller -or
           (Get-CafeCenterV3Position $Root $review) -cne 'AllNew' -or
           -not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $FreshHealthGate)){return 'V3RecoveryRequired'}
        $archive=Join-Path $Root ('github-home-controller-rebind-history-'+$Controller+'.v3')
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $archive
        [IO.File]::Move($journal,$archive)
        return 'V3ControllerConfirmed'
    }catch{return 'V3RecoveryRequired'}
}
# Prepare only exact same-capability records from protected schema5 binding
# and the separate owner opt-in. This primitive requires independent proof
# review of the companion and candidate before a plan can be constructed.
function Open-CafeCenterV3Binding([string]$Root,[string]$Owner,[string]$Pair,[string]$Controller){
    try{
        $area=[IO.Path]::GetDirectoryName($Root)
        $paths=Get-CafeCenterRebindV3Targets $Root
        $binding=Read-CafeCenterV3Bytes $paths[4] 8KB
        $consent=Read-CafeCenterV3Bytes $paths[5] 8KB
        $bindingEntropy=$script:Utf8.GetBytes('CafeControlCenterHomeBinding-v1|'+$area.ToUpperInvariant())
        $consentEntropy=$script:Utf8.GetBytes('CafeControlCenterAutoRebindConsent-v1|'+$area.ToUpperInvariant())
        $b=ConvertFrom-Json -InputObject ($script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($binding,$bindingEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)))
        $c=ConvertFrom-Json -InputObject ($script:Utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect($consent,$consentEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)))
        $caps='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'
        if($b.schema -ne 5 -or @($b.PSObject.Properties).Count -ne 6 -or $b.owner -cne $Owner -or $b.pair -cne $Pair -or
           $b.controller -cne $Controller -or $b.scope -cne 'verified-local-home-controls' -or $b.capabilities -cne $caps -or
           $c.schema -ne 1 -or @($c.PSObject.Properties).Count -ne 7 -or $c.owner -cne $Owner -or $c.pair -cne $Pair -or
           $c.controller -cne $Controller -or $c.binding -cne (Get-CafeCenterV3Digest $binding) -or
           $c.scope -cne 'same-capability-verified-controller-rebind' -or $c.capabilities -cne $caps){return}
        return @{Binding=$b;Consent=$c;Before=@((Get-CafeCenterV3Digest $binding),(Get-CafeCenterV3Digest $consent));
            BindingEntropy=$bindingEntropy;ConsentEntropy=$consentEntropy;Capabilities=$caps}
    }catch{return}
}
# Check the actual independently held resource inventory and exact local
# companion bytes. Do not invoke the candidate controller or arbitrary code.
function Test-CafeCenterV3CandidateContract([IO.FileStream]$Candidate,[string]$ExpectedController,[IO.FileStream]$Companion,[string]$ExpectedCompanion){
    try{
        if(-not $Candidate.CanRead -or $Candidate.CanWrite -or $Candidate.Length -gt 8MB -or
           -not $Companion.CanRead -or $Companion.CanWrite -or $Companion.Length -gt 128KB -or
           $ExpectedController -cnotmatch '\A[a-f0-9]{64}\z' -or $ExpectedCompanion -cnotmatch '\A[a-f0-9]{64}\z'){return $false}
        $Candidate.Position=0;$Companion.Position=0
        $image=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $Candidate
        $textBytes=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $Companion
        $Candidate.Position=0;$Companion.Position=0
        if((Get-CafeCenterV3Digest $image) -cne $ExpectedController -or (Get-CafeCenterV3Digest $textBytes) -cne $ExpectedCompanion){return $false}
        $text=$script:Utf8.GetString($textBytes)
        # Until the independently reviewed companion ships a new exact
        # inventory compatibility contract, retain its known old bound.
        # Never treat arbitrary source text or release metadata as consent.
        $bound=[regex]::Matches($text,'\$names\.Count -gt ([0-9]{1,2})')
        if($bound.Count -ne 1){return $false}
        $limit=[int]$bound[0].Groups[1].Value
        if($limit -lt 2 -or $limit -gt 64){return $false}
        $asm=[Reflection.Assembly]::ReflectionOnlyLoad($image)
        $names=@($asm.GetManifestResourceNames())
        if($names.Count -lt 2 -or $names.Count -gt $limit -or
           'CafeHomeController.Maintenance.v2' -cnotin $names -or
           'CafeHomeController.CafeManagedGitHubHomeSignIn.psm1' -cnotin $names){return $false}
        foreach($name in $names){
            if($name -cin @('CafeHomeController.Invoke-CafeManagedHomeController.ps1','CafeHomeController.Maintenance.v2')){continue}
            if($name -cnotmatch '\ACafeHomeController\.(Cafe[A-Za-z0-9]+\.psm1)\z'){return $false}
        }
        $stream=$asm.GetManifestResourceStream('CafeHomeController.CafeManagedGitHubHomeSignIn.psm1')
        try{
            if($stream.Length -lt 1 -or $stream.Length -gt 2MB){return $false}
            $reader=[IO.StreamReader]::new($stream,$script:Utf8,$false)
            try{$source=$reader.ReadToEnd()}finally{$reader.Dispose()}
        }finally{if($stream){$stream.Dispose()}}
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
        if($errors){return $false}
        $required=@('Open-CafeCommittedGitHubHomeAtSignIn','Invoke-CafeCommittedGitHubHomeDesktop','Request-CafeCommittedGitHubHomeLocalStart',
            'Request-CafeCommittedGitHubHomeLocalQuit','Request-CafeCommittedGitHubHomeLocalControl','Set-CafeLocalControllerMaintenanceConsent',
            'Set-CafeCommittedGitHubHomeStartupPreference','Read-CafeVerifiedGitHubHomeTray')
        foreach($name in $required){
            $fn=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
            if($fn.Count -ne 1){return $false}
        }
        # Require review of actual API export/ValidateSet contract and
        # fixture execution before production use. This is a static guard.
        $localControl=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Request-CafeCommittedGitHubHomeLocalControl'},$true)
        foreach($action in @('Pause','Resume','CheckUpdate')){if($localControl.Extent.Text -notmatch ("'"+$action+"'")){return $false}}
        return $true
    }catch{return $false}
}
function New-CafeCenterV3Plan([string]$Root,[IO.FileStream]$Handoff,[IO.FileStream]$Center,
    [string]$Owner,[string]$Pair,[string]$Route,[string]$Previous,$FourTargetPlan,$VerifiedCandidate,$VerifiedCompanion,[scriptblock]$Gate){
    try{
        Assert-CafeCenterRebindV3Locks $Root $Handoff $Center
        $ok=& $Gate
        if($ok -isnot [bool] -or -not $ok -or $VerifiedCandidate.Status -cne 'ControllerMaintenanceInputsVerifiedHeld' -or
           $VerifiedCompanion.Status -cne 'IndependentCompanionProofVerifiedHeld' -or
           @($FourTargetPlan.Before).Count -ne 4 -or @($FourTargetPlan.Replacement).Count -ne 4){return}
        $candidate=$VerifiedCandidate.ControllerSha
        if($candidate -ceq $Previous -or $candidate -cnotmatch '\A[a-f0-9]{64}\z' -or
           $FourTargetPlan.Before[0] -cne $Previous -or (Get-CafeCenterV3Digest ([byte[]]$FourTargetPlan.Replacement[0])) -cne $candidate){return}
        $candidateLease=@($VerifiedCandidate.Handles|Where-Object {$_.Name -ieq (Join-Path $VerifiedCandidate.Directory 'CafeManagedUpdateHost.exe')})
        $companionPath=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'ControlCenter\CafeControlCenter.ps1'
        if($candidateLease.Count -ne 1 -or $VerifiedCompanion.Lease.Name -ine $companionPath -or
           -not(Test-CafeCenterV3CandidateContract $candidateLease[0] $candidate $VerifiedCompanion.Lease $VerifiedCompanion.Digest)){return}
        $current=Open-CafeCenterV3Binding $Root $Owner $Pair $Previous
        if(-not $current){return}
        $binding=[ordered]@{schema=5;owner=$Owner;scope='verified-local-home-controls';controller=$candidate;pair=$Pair;capabilities=$current.Capabilities}
        $bindingBytes=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $binding -Compress)),$current.BindingEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $consent=[ordered]@{schema=1;owner=$Owner;pair=$Pair;controller=$candidate;binding=(Get-CafeCenterV3Digest $bindingBytes);
            scope='same-capability-verified-controller-rebind';capabilities=$current.Capabilities}
        $consentBytes=[Security.Cryptography.ProtectedData]::Protect($script:Utf8.GetBytes((ConvertTo-Json $consent -Compress)),$current.ConsentEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        $before=@($FourTargetPlan.Before)+@($current.Before)
        $replacement=@($FourTargetPlan.Replacement);$replacement+=,([byte[]]$bindingBytes);$replacement+=,([byte[]]$consentBytes)
        return @{Status='ExactSameCapabilityRebindPlan';Owner=$Owner;Pair=$Pair;Route=$Route;Capabilities=$current.Capabilities;CompanionDigest=$VerifiedCompanion.Digest;Before=$before;Replacement=$replacement}
    }catch{return}
}
# Review-only candidate boot routing: exact six verified bytes and the same
# installed compatible companion must still match. No fallback if the
# journal exists but is malformed/partial, and no dispatch until health.
function Open-CafeCenterV3BootReview([string]$Root,[IO.FileStream]$Handoff,[string]$Owner,[string]$Pair,[string]$Route,[string]$Controller,[scriptblock]$Gate){
    $center=$null;$keep=$false
    try{
        $path=Join-Path ([IO.Path]::GetDirectoryName($Root)) 'ControlCenter\install.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p} $path
        $center=[IO.FileStream]::new($path,'Open','ReadWrite','None')
        Assert-CafeCenterRebindV3Locks $Root $Handoff $center
        $file=Join-Path $Root 'github-home-controller-rebind.v3'
        $review=Read-CafeCenterV3Record $Root $file
        if($review.items[0].after -cne $Controller -or (Get-CafeCenterV3Position $Root $review) -cne 'AllNew' -or
           -not(Test-CafeCenterV3ReviewGate $Root $review $Owner $Pair $Route $Gate)){return}
        $keep=$true
        return @{Review=$review;CenterLock=$center;Owner=$Owner;Pair=$Pair;Route=$Route;Controller=$Controller}
    }catch{return}
    finally{if(-not $keep -and $center){$center.Dispose()}}
}
Export-ModuleMember -Function @()