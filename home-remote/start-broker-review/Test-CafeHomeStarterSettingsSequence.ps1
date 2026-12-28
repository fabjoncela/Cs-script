#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterSettingsSequence.psm1') -Force
function Assert-True([bool]$Condition,[string]$Label){if(-not $Condition){throw $Label}}

# Inspect the real entry without running its GUI, loading installed settings,
# or evaluating any inline bootstraps.
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$bat=[IO.File]::ReadAllText((Join-Path $root 'cafe.bat'))
$start=[regex]::Match($bat,'(?m)^# POWERSHELL_GUI\r?\n')
Assert-True $start.Success 'Existing BAT entry point not found.'
$tokens=$null;$errors=$null
$gui=[Management.Automation.Language.Parser]::ParseInput($bat.Substring($start.Index+$start.Length),[ref]$tokens,[ref]$errors)
Assert-True ($errors.Count -eq 0) 'Existing embedded Settings did not parse.'
$current=@($gui.FindAll({
    param($x)
    $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -ceq 'Open-CafeHomeRemoteSettings'
},$true))
Assert-True ($current.Count -eq 1 -and $current[0].Extent.Text.Contains('Get-CafeHomeRemotePackageHash') -and
    $current[0].Extent.Text.Contains('PACKAGE_DIGEST') -and $current[0].Extent.Text.Contains("'Configure'") -and
    -not $current[0].Extent.Text.Contains('Invoke-CafeHomeStarterSettingsChoice')) 'Existing BAT Settings gate changed: reconcile this integration review explicitly.'
$tokens=$null;$errors=$null
$homeAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'home-remote\HomeRemote.ps1'),[ref]$tokens,[ref]$errors)
Assert-True ($errors.Count -eq 0 -and $homeAst.ParamBlock.Extent.Text.Contains("'Configure','Agent','Disable'")) 'Existing Home add-on entry gate changed.'
$read=@($homeAst.FindAll({
    param($x)
    $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -ceq 'Read-HomeConfig'
},$true))
Assert-True ($read.Count -eq 1 -and $read[0].Extent.Text.Contains('.GetNetworkCredential().Password')) 'Existing legacy credential access changed: re-audit direct SecureString handoff.'

function New-Fixture {
    $facts=[pscustomobject]@{OwnerSid='S-1-5-21-1-2-3-1001';PairTag=('1'*64);Origin='https://fixture.fixture-tailnet.ts.net:9443'
        StarterVersion='2026.12.19.15';AgentSha256=('2'*64);ContextVerified=$true;PrivateServeVerified=$true;LocalPhase='Empty'}
    $s=@{Facts=$facts;Order=[Collections.Generic.List[string]]::new();Consent=$true;Busy=$false;ModeDrift=$false;RemoteFail=$false;
        LocalOffFails=$false;ChangeAfterEnroll=$false;RejectStore=$false;Full=$null;Scoped=$null;LastLease=$null;FailClosed=$false}
    $callbacks=@{
        ConfirmLocal={param($choice) $s.Order.Add('consent:'+ $choice);return $s.Consent}.GetNewClosure()
        TryEnterOwnedFence={$s.Order.Add('fence');if($s.Busy){return $null};$s.LastLease=[IO.MemoryStream]::new();return $s.LastLease}.GetNewClosure()
        ProbeVerifiedBinding={
            $s.Order.Add('probe')
            if($s.ModeDrift -and $s.LastLease){$s.Facts.PairTag='3'*64}
            return $s.Facts
        }.GetNewClosure()
        OpenFullPairSecret={param($f) $s.Order.Add('full');$s.Full=ConvertTo-SecureString ('F'*43) -AsPlainText -Force;return $s.Full}.GetNewClosure()
        EnrollOnce={
            param($f,$token) $s.Order.Add('enroll')
            if(-not [object]::ReferenceEquals($s.Full,$token)){throw 'Enrollment missing exact fixture full token.'}
            if($s.RemoteFail){return [pscustomobject]@{Status='Unavailable';ScopedToken=$null}}
            $s.Scoped=ConvertTo-SecureString ('S'*43) -AsPlainText -Force
            $s.Scoped.MakeReadOnly()
            if($s.ChangeAfterEnroll){$s.Facts.PairTag='4'*64}
            return [pscustomobject]@{Status='Enrolled';ScopedToken=$s.Scoped}
        }.GetNewClosure()
        PublishProtectedConsent={
            param($f,$token) $s.Order.Add('protected records')
            if($s.RejectStore -or -not [object]::ReferenceEquals($s.Scoped,$token)){throw 'Fixture local producer refused.'}
            $s.Facts.LocalPhase='Prepared'
            return 'RecordsPreparedNotStarted'
        }.GetNewClosure()
        RecordLocalOff={
            $s.Order.Add('local off')
            if($s.LocalOffFails){return 'Failed'}
            $s.Facts.LocalPhase='Off'
            return 'LocalOptOutRecorded'
        }.GetNewClosure()
        OpenScopedSecret={
            param($f) $s.Order.Add('scoped')
            if($s.Facts.LocalPhase -cne 'Off'){throw 'Local Off barrier was not committed.'}
            $s.Scoped=ConvertTo-SecureString ('S'*43) -AsPlainText -Force
            $s.Scoped.MakeReadOnly()
            return $s.Scoped
        }.GetNewClosure()
        RevokeOnce={
            param($f,$token) $s.Order.Add('revoke')
            if(-not [object]::ReferenceEquals($s.Scoped,$token) -or $s.Facts.LocalPhase -cne 'Off'){throw 'Revoke lacked local Off or scoped credential.'}
            if($s.RemoteFail){return [pscustomobject]@{Status='Unavailable';ScopedToken=$null}}
            return [pscustomobject]@{Status='Revoked';ScopedToken=$null}
        }.GetNewClosure()
    }
    return @{State=$s;Adapter=$callbacks}
}
function Assert-Disposed([Security.SecureString]$Value){
    $disposed=$false;$ptr=[IntPtr]::Zero
    try{$ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($Value)}catch{$disposed=$true}
    finally{if($ptr -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)}}
    Assert-True $disposed 'A fixture secret was not disposed.'
}

$f=New-Fixture
$f.State.Consent=$false
Assert-True ((Invoke-CafeHomeStarterSettingsChoice Enable $f.Adapter) -ceq 'NotApproved' -and
    ($f.State.Order -join '|') -ceq 'probe|consent:Enable') 'Decline must not unlock or enroll.'
$f=New-Fixture
$f.State.ModeDrift=$true
Assert-True ((Invoke-CafeHomeStarterSettingsChoice Enable $f.Adapter) -ceq 'UnavailableOrRecoveryRequired' -and
    ($f.State.Order -join '|') -ceq 'probe|consent:Enable|fence|probe') 'Changed pairing must not open full credentials.'
$f=New-Fixture
Assert-True ((Invoke-CafeHomeStarterSettingsChoice Enable $f.Adapter) -ceq 'RecordsPreparedNotStarted' -and
    ($f.State.Order -join '|') -ceq 'probe|consent:Enable|fence|probe|full|probe|enroll|probe|protected records' -and
    -not $f.State.LastLease.CanRead -and $f.State.Facts.LocalPhase -ceq 'Prepared') 'Wrong first enrollment sequencing.'
Assert-Disposed $f.State.Full
Assert-Disposed $f.State.Scoped
foreach($case in @('RemoteFail','ChangeAfterEnroll','RejectStore')){
    $f=New-Fixture
    $f.State[$case]=$true
    Assert-True ((Invoke-CafeHomeStarterSettingsChoice Enable $f.Adapter) -ceq 'EnrollmentUnknownReviewRequired' -and
        @($f.State.Order | Where-Object {$_ -ceq 'enroll'}).Count -eq 1 -and $f.State.Facts.LocalPhase -ceq 'Empty') 'Failed enrollment retried or turned On.'
    if($case -cne 'RejectStore'){Assert-True ('protected records' -cnotin $f.State.Order) 'Invalid enrollment wrote records.'}
    Assert-Disposed $f.State.Full
    if($f.State.Scoped){Assert-Disposed $f.State.Scoped}
}
$f=New-Fixture
$f.State.Facts.LocalPhase='Enabled'
Assert-True ((Invoke-CafeHomeStarterSettingsChoice Disable $f.Adapter) -ceq 'LocalOffRevoked' -and
    ($f.State.Order -join '|') -ceq 'consent:Disable|fence|local off|probe|scoped|probe|revoke') 'Local Off must win before scoped revoke.'
Assert-Disposed $f.State.Scoped
foreach($case in @('RemoteFail','Unverified')){
    $f=New-Fixture
    $f.State.Facts.LocalPhase='Enabled'
    if($case -ceq 'Unverified'){$f.State.Facts.ContextVerified=$false}else{$f.State.RemoteFail=$true}
    Assert-True ((Invoke-CafeHomeStarterSettingsChoice Disable $f.Adapter) -ceq 'LocalOffRemoteUnconfirmed' -and
        $f.State.Facts.LocalPhase -ceq 'Off' -and 'full' -cnotin $f.State.Order -and
        @($f.State.Order | Where-Object {$_ -ceq 'revoke'}).Count -le 1) 'Unavailable remote/state must not undo Off, retry, or use full pairing.'
}
$f=New-Fixture
$f.State.LocalOffFails=$true
Assert-True ((Invoke-CafeHomeStarterSettingsChoice Disable $f.Adapter) -ceq 'LocalOffNotConfirmed' -and
    ($f.State.Order -join '|') -ceq 'consent:Disable|fence|local off') 'Failed local Off must block all revoke traffic.'
'PASS: actual Settings entry audit; protected enrollment ordering, pairing drift, failure disposal, sticky Off before scoped revoke; no Settings, process, task or endpoint executed.'
