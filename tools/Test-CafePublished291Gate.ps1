#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Pure AST gate test: never invokes either supervisor/child, creates an
# account/profile, downloads files or touches installed Cafe. Only evaluate
# the newly named narrow refusal expression with disposable literal inputs.
$root=Join-Path (Split-Path $PSScriptRoot -Parent) 'launcher/managed/hosted-core-routine'
function Get-ExactGate($leaf){
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root $leaf),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Fixture parse failed'}
    $gates=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($Published291Review -and (',[StringComparison]::Ordinal)},$true))
    if($gates.Count -ne 1){throw 'Missing single exact published acceptance gate'}
    return [scriptblock]::Create($gates[0].Extent.Text)
}
$supervisor=Get-ExactGate 'Test-CafeHostedCoreSetup.ps1'
$child=Get-ExactGate 'Invoke-CafeHostedCoreSetupChild.ps1'
$flags=@('Manual282Review','Manual284Review','Entry273Review','Repair273Review','IndependentStartupReview','MatchedStartupReview','DiagnosticStagesReview','CombinedFunctionalReview','Post370ComparisonReview','SplashComparisonReview','ManagedSplashComparisonReview','RequireFreshBackend')
$vars=@{Published291Review=$true;Published=$true;Scenario='Rollback';FirstVersion='2026.12.28.4';FirstSource='b06dada5f4ddfb99d2c0775122f2371801d10ba8';NextVersion='2026.12.29.1';NextSource='1e6552b007500252e623d8bafd2402e7745ea643';PriorRollbackMode='DispatchRetainV1';PriorEntrySha256=('a'*64)}
foreach($f in $flags){$vars[$f]=$false}
$envs=@{GITHUB_ACTOR='fabjoncela';GITHUB_TRIGGERING_ACTOR='fabjoncela';GITHUB_RUN_ATTEMPT='1';CORE_MANUAL_REVIEW='published291'}
$before=@{};foreach($n in $envs.Keys){$before[$n]=[Environment]::GetEnvironmentVariable($n,'Process')}
function Assert-PureGate([scriptblock]$Gate,[hashtable]$Changes,[bool]$Allowed,[string]$Reason){
    foreach($n in $vars.Keys){Set-Variable -Scope Local -Name $n -Value $vars[$n]}
    foreach($n in $Changes.Keys){Set-Variable -Scope Local -Name $n -Value $Changes[$n]}
    $raised=$false
    try{& $Gate}catch{
        if($_.Exception.Message -cnotmatch '\AWrong exact published Core 29\.1 '){throw}
        $raised=$true
    }
    if($raised -eq $Allowed){throw ('Unexpected gate verdict: '+$Reason)}
}
try{
    foreach($n in $envs.Keys){[Environment]::SetEnvironmentVariable($n,$envs[$n],'Process')}
    foreach($gate in $supervisor,$child){
        Assert-PureGate $gate @{} $true 'exact Rollback'
        Assert-PureGate $gate @{Scenario='Update';PriorRollbackMode='';PriorEntrySha256=''} $true 'exact Update'
        foreach($change in @(@{Scenario='Setup'},@{Published=$false},@{FirstVersion='2026.12.28.2'},@{FirstSource=('b'*40)},@{NextVersion='2026.12.29.2'},@{NextSource=('c'*40)})){
            Assert-PureGate $gate $change $false 'wrong mode/proof'
        }
        foreach($f in $flags){if($gate -eq $child -and $f -ceq 'RequireFreshBackend'){continue};Assert-PureGate $gate @{$f=$true} $false 'conflicting review'}
        Assert-PureGate $gate @{Published291Review=$false;Scenario='Setup';FirstVersion='old'} $true 'old route unchanged by new gate'
    }
    Assert-PureGate $child @{PriorRollbackMode=''} $false 'missing verified prior rollback mode'
    Assert-PureGate $child @{PriorEntrySha256=''} $false 'missing verified prior entry hash'
    foreach($n in $envs.Keys){
        [Environment]::SetEnvironmentVariable($n,'wrong','Process')
        Assert-PureGate $supervisor @{} $false 'wrong owner or first-attempt mode'
        [Environment]::SetEnvironmentVariable($n,$envs[$n],'Process')
    }
} finally {foreach($n in $before.Keys){[Environment]::SetEnvironmentVariable($n,$before[$n],'Process')}}
Write-Host 'PASS: exact published Core 29.1 parent and child refusal expressions; no installer invocation.'

# Synthetic held-byte inputs exercise only the comparison helper; no fake
# attestation or installer is invoked, and no acceptance claim is produced.
. (Join-Path $root 'Invoke-HostedCoreUpgradeTrial.ps1')
$scratch=Join-Path ([IO.Path]::GetTempPath()) ('CafeHostedHeldCompare-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($scratch)
$leaves=@('cafe-core-runtime.manifest.json','cafe-core-runtime.zip','runtime-proof.jsonl','cafe.bat')
$files=@{}
$handles=[Collections.Generic.List[IO.FileStream]]::new()
try{
    foreach($leaf in $leaves){
        $files[$leaf]=[Text.Encoding]::UTF8.GetBytes('comparison-only fixture: '+$leaf)
        $p=Join-Path $scratch $leaf
        [IO.File]::WriteAllBytes($p,$files[$leaf])
        $h=[IO.FileStream]::new($p,'Open','Read','Read')
        $h.Position=1;$handles.Add($h)
    }
    $approved=@{Family='Core';Version='2026.12.29.1';SourceSha=('a'*40);
        ManifestBytes=$files[$leaves[0]];PackageBytes=$files[$leaves[1]];ProofBytes=$files[$leaves[2]];
        Payload=@{'cafe.bat'=$files[$leaves[3]]}}
    $retained=@{Status='RetainedProofVerifiedHeld';Family='Core';Version=$approved.Version;SourceSha=$approved.SourceSha;
        AgentPath=$null;LauncherPath=(Join-Path $scratch 'cafe.bat');Handles=$handles.AsReadOnly()}
    function Assert-CompareDenied([hashtable]$Changes,[hashtable]$ApprovedChanges=@{}){
        $r=$retained.Clone();foreach($n in $Changes.Keys){$r[$n]=$Changes[$n]}
        $a=$approved.Clone();foreach($n in $ApprovedChanges.Keys){$a[$n]=$ApprovedChanges[$n]}
        $failed=$false
        try{Assert-HostedCoreCandidateHeld $r $a $scratch}catch{
            if($_.Exception.Message -cnotmatch '\AExact published retained candidate '){throw}
            $failed=$true
        }
        if(-not $failed){throw 'Unexpected held-byte comparison acceptance.'}
    }
    Assert-HostedCoreCandidateHeld $retained $approved $scratch
    foreach($h in $handles){if($h.Position -ne 1){throw 'Held byte comparison did not restore handle position.'}}
    Assert-CompareDenied @{Status='Unknown'}
    Assert-CompareDenied @{} @{Family='Home'}
    Assert-CompareDenied @{Version='2026.12.29.2'}
    Assert-CompareDenied @{SourceSha=('b'*40)}
    Assert-CompareDenied @{AgentPath='unexpected'}
    Assert-CompareDenied @{LauncherPath=(Join-Path $scratch 'other.bat')}
    Assert-CompareDenied @{Handles=@($handles[0],$handles[1],$handles[2])}
    Assert-CompareDenied @{Handles=@($handles[0],$handles[0],$handles[2],$handles[3])}
    $wrongPath=Join-Path $scratch 'unexpected.json'
    [IO.File]::WriteAllBytes($wrongPath,$files[$leaves[0]])
    $wrong=[IO.FileStream]::new($wrongPath,'Open','Read','Read')
    try{Assert-CompareDenied @{Handles=@($wrong,$handles[1],$handles[2],$handles[3])}}
    finally{$wrong.Dispose();[IO.File]::Delete($wrongPath)}
    Assert-CompareDenied @{} @{Payload=@{'cafe.bat'=$files[$leaves[3]];'HomeRemote.ps1'=[byte[]]@(1)}}
    foreach($field in @('ManifestBytes','PackageBytes','ProofBytes')){
        $bad=[byte[]]$approved[$field].Clone();$bad[0]=$bad[0] -bxor 1
        Assert-CompareDenied @{} @{$field=$bad}
    }
    $bad=[byte[]]$files[$leaves[3]].Clone();$bad[0]=$bad[0] -bxor 1
    Assert-CompareDenied @{} @{Payload=@{'cafe.bat'=$bad}}
    Assert-CompareDenied @{} @{ManifestBytes=[byte[]]@(1)}
    Write-Host 'PASS: exact four retained comparison digests and refusal variants; synthetic fixture only.'
}finally{
    foreach($h in $handles){$h.Dispose()}
    foreach($leaf in $leaves){[IO.File]::Delete((Join-Path $scratch $leaf))}
    [IO.Directory]::Delete($scratch,$false)
}
