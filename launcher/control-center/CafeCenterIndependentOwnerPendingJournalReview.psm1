#Requires -Version 5.1
# Private source-only recovery inspection. No exported command, consent,
# activation, lock acquisition, proof admission, write, delete or finalizer.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Get-CafePendingRecoveryDigest([byte[]]$Bytes){
    $h=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
}
function Read-CafePendingRecoveryHeldBytes([IO.FileStream]$Held){
    if(-not $Held -or -not $Held.CanRead -or $Held.CanWrite -or -not $Held.CanSeek -or $Held.Length -lt 1 -or $Held.Length -gt 128KB){throw 'Pending journal held input rejected.'}
    $Held.Position=0;$bytes=[byte[]]::new([int]$Held.Length)
    try{
        for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$Held.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){throw 'Pending journal truncated.'}}
        if($Held.Length -ne $bytes.Length -or $Held.ReadByte() -ne -1){throw 'Pending journal length changed.'}
        return ,$bytes
    }finally{$Held.Position=0}
}
function Read-CafePendingRecoveryExactCodec([byte[]]$SealedJournal,[byte[]]$JournalEntropy,[byte[]]$SelectionEntropy,
    [System.Collections.IDictionary]$ExpectedStable,[System.Collections.IDictionary]$ExpectedSelection,[long]$ObservedUtcTicks){
    # Internal closed codec. The actual caller must independently establish
    # every expected stable identity; they cannot come from this journal.
    # Separate fixture scope/entropy can exercise this codec without minting
    # production owner evidence. This function never grants authority.
    $keys=@('schema','scope','owner','mode','consent','producerSource','binding','pair','controller','capabilityDigest','routeSnapshotSha256','shortcut','companion','priorProof','independentProof')
    if($SealedJournal.Length -lt 1 -or $SealedJournal.Length -gt 128KB -or $JournalEntropy.Length -lt 1 -or $JournalEntropy.Length -gt 4096 -or
       $SelectionEntropy.Length -lt 1 -or $SelectionEntropy.Length -gt 4096 -or $ObservedUtcTicks -le 0 -or
       $ExpectedStable.Count -ne $keys.Count -or @($ExpectedStable.Keys|Where-Object {$_ -cnotin $keys}).Count){throw 'Pending journal codec inputs rejected.'}
    if($ExpectedStable.schema -isnot [int] -or $ExpectedStable.schema -ne 1){throw 'Pending stable schema rejected.'}
    foreach($key in $keys|Where-Object {$_ -cne 'schema'}){if($ExpectedStable[$key] -isnot [string] -or -not $ExpectedStable[$key]){throw 'Pending stable type rejected.'}}
    foreach($key in @('producerSource','binding','pair','controller','capabilityDigest','routeSnapshotSha256','shortcut','companion','priorProof','independentProof')){
        if($ExpectedStable[$key] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Pending stable digest rejected.'}
    }
    if($ExpectedStable.priorProof -ceq $ExpectedStable.independentProof){throw 'Pending proof lineage must be distinct.'}
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $expectedSelectionJson=ConvertTo-Json $ExpectedSelection -Compress -Depth 10
    if($utf.GetByteCount($expectedSelectionJson) -gt 64KB){throw 'Expected selection too large.'}
    Add-Type -AssemblyName System.Security
    $clear=$null;$selectionClear=$null;$sealedSelection=$null
    try{
        $clear=[Security.Cryptography.ProtectedData]::Unprotect($SealedJournal,$JournalEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        if($clear.Length -lt 1 -or $clear.Length -gt 128KB){throw 'Pending journal plaintext rejected.'}
        $raw=$utf.GetString($clear);$j=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        if($j -isnot [pscustomobject] -or @($j.PSObject.Properties).Count -ne 19){throw 'Pending journal schema rejected.'}
        # The time and transaction are historical facts, never fresh consent.
        if($j.transaction -isnot [string] -or $j.transaction -cnotmatch '\A[a-f0-9]{32}\z' -or $j.consentUtcTicks -isnot [long] -or
           $j.consentUtcTicks -le 0 -or $j.consentUtcTicks -gt $ObservedUtcTicks -or
           $j.selectionSha256 -isnot [string] -or $j.selectionSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           $j.sealedSelection -isnot [string] -or $j.sealedSelection.Length -lt 1 -or $j.sealedSelection.Length -gt 87384){throw 'Pending journal historical fields rejected.'}
        $sealedSelection=[Convert]::FromBase64String($j.sealedSelection)
        if($sealedSelection.Length -lt 1 -or $sealedSelection.Length -gt 64KB -or [Convert]::ToBase64String($sealedSelection) -cne $j.sealedSelection -or
           (Get-CafePendingRecoveryDigest $sealedSelection) -cne $j.selectionSha256){throw 'Exact embedded protected selection digest rejected.'}
        # Reconstruct exact canonical order and types; this rejects duplicate,
        # unknown, reordered, case-shifted or caller-unmatched authority fields.
        $canonical=[ordered]@{schema=1;scope=$ExpectedStable.scope;owner=$ExpectedStable.owner;mode=$ExpectedStable.mode
            transaction=$j.transaction;consent=$ExpectedStable.consent;consentUtcTicks=[long]$j.consentUtcTicks
            producerSource=$ExpectedStable.producerSource;binding=$ExpectedStable.binding;pair=$ExpectedStable.pair;controller=$ExpectedStable.controller;capabilityDigest=$ExpectedStable.capabilityDigest
            routeSnapshotSha256=$ExpectedStable.routeSnapshotSha256;shortcut=$ExpectedStable.shortcut;companion=$ExpectedStable.companion
            priorProof=$ExpectedStable.priorProof;independentProof=$ExpectedStable.independentProof;selectionSha256=$j.selectionSha256;sealedSelection=$j.sealedSelection}
        if((ConvertTo-Json $canonical -Compress -Depth 10) -cne $raw){throw 'Pending journal canonical scope rejected.'}
        $selectionClear=[Security.Cryptography.ProtectedData]::Unprotect($sealedSelection,$SelectionEntropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
        if($selectionClear.Length -lt 1 -or $selectionClear.Length -gt 64KB -or $utf.GetString($selectionClear) -cne $expectedSelectionJson){throw 'Exact embedded selection scope rejected.'}
        # Never return raw receipts, ciphertext, consent or a write plan.
        return [pscustomobject]@{Status='PendingJournalExactReviewOnly';SelectionSha256=$j.selectionSha256;JournalSha256=(Get-CafePendingRecoveryDigest $SealedJournal);CanFinalize=$false;ProductionActivation=$false}
    }finally{
        foreach($b in @($clear,$selectionClear,$sealedSelection)){if($b -is [byte[]]){[Array]::Clear($b,0,$b.Length)}}
    }
}
function Read-CafeCenterHistoricalPendingOwnerJournalReview([IO.FileStream]$HeldJournal,[string]$AdmittedProducerSourceSha256,
    [string]$Binding,[string]$Pair,[string]$CapabilityDigest,[string]$RouteSnapshotSha256,[string]$Shortcut){
    # Historical .20 private writer format only; this does NOT admit .26.2,
    # and does not authorize an old host or consume any actual owner record.
    # Future independently attested host must already hold exact no-reparse
    # journal/owned leaves, same owner/pair/binding/controller/route/shortcut
    # and proof evidence under all required locks. These pins are comparison
    # inputs, NOT authority. No invocation is wired to any installed host.
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\ControlCenter'
    $path=Join-Path $root 'independent-enrollment.pending.v1'
    if(-not $HeldJournal -or $HeldJournal.Name -ine $path -or [IO.Path]::GetFullPath($path) -ine $path -or
       [IO.DriveInfo]::new([IO.Path]::GetPathRoot($path)).DriveType -ne 'Fixed'){throw 'Unexpected pending journal path.'}
    for($item=$path;$item;$item=[IO.Path]::GetDirectoryName($item)){
        $attrs=[IO.File]::GetAttributes($item)
        if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or [bool]($attrs -band [IO.FileAttributes]::Directory) -ne ($item -ine $path)){throw 'Unsafe pending journal ancestry.'}
    }
    $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{
        if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -or -not $actor.IsAuthenticated -or $actor.IsSystem -or
           ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Unexpected pending journal owner session.'}
        $owner=$actor.User.Value
    }finally{$actor.Dispose()}
    $utf=[Text.UTF8Encoding]::new($false,$true)
    $capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'
    if((Get-CafePendingRecoveryDigest ($utf.GetBytes($capabilities))) -cne $CapabilityDigest){throw 'Unexpected historical scope.'}
    $old=[ordered]@{family='Home';version='2026.12.24.19';source='a3323f66df81db23c45a3857ba7a2725e009bb72';companion='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db'}
    $next=[ordered]@{family='ControlCenter';version='2026.12.24.20';source='0795b7cd9282787942d2544cf980adb0000d6f00';companion=$old.companion;proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d'}
    $stable=[ordered]@{schema=1;scope='CafeControlCenterIndependentEnrollmentPending';owner=$owner;mode='Home';consent='ExplicitLocalSameByteStagingOnly'
        producerSource=$AdmittedProducerSourceSha256;binding=$Binding;pair=$Pair;controller='22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb';capabilityDigest=$CapabilityDigest
        routeSnapshotSha256=$RouteSnapshotSha256;shortcut=$Shortcut;companion=$next.companion;priorProof=$old.proof;independentProof=$next.proof}
    $selection=[ordered]@{schema=1;scope='CafeControlCenterIndependentSelection';owner=$owner;mode='Home';verifier='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';root='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940';active=$next;previous=$old;previousShortcut=$Shortcut;high=$next.version;binding=$Binding;shortcut=$Shortcut;pending=$null}
    $journalEntropy=$utf.GetBytes('CafeControlCenterIndependentEnrollmentPending-v1|'+$root.ToUpperInvariant()+'|'+$owner)
    $selectionEntropy=$utf.GetBytes('CafeControlCenterIndependentSelection-v1|'+$root.ToUpperInvariant()+'|'+$owner)
    $bytes=Read-CafePendingRecoveryHeldBytes $HeldJournal
    try{
        $result=Read-CafePendingRecoveryExactCodec $bytes $journalEntropy $selectionEntropy $stable $selection ([DateTime]::UtcNow.Ticks)
        $again=Read-CafePendingRecoveryHeldBytes $HeldJournal
        try{if((Get-CafePendingRecoveryDigest $again) -cne $result.JournalSha256){throw 'Pending journal changed during inspection.'}}
        finally{[Array]::Clear($again,0,$again.Length)}
        return $result
    }finally{[Array]::Clear($bytes,0,$bytes.Length)}
}
Export-ModuleMember -Function @()
