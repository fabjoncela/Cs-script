#Requires -Version 5.1
param([string]$Source = (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1'))

Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1) {
    throw 'Run this fixture in Windows PowerShell 5.1.'
}
# Execute the exact remote discovery worker string from the actual controller
# source under a separate native runspace. Only inert fixture modules supply
# results: no GitHub/network, installed state, selection or application.
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Controller source does not parse.'}
$monitor=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'New-CafeGitHubHomeIdleMonitor'},$true)
if(-not $monitor){throw 'Monitor source missing.'}
$workers=@($monitor.FindAll({param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value -cmatch '\Aparam\(\$module,\$policy,\$starter,\$signInPath,\$remoteCheck\)'},$true))
if($workers.Count -ne 1){throw 'Exact monitor worker string missing or ambiguous.'}
$entry=$workers[0].Value
$root=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeHomeDiscoveryFixture-'+[Guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$runtime=Join-Path $root 'FixtureRuntime.psm1'
$signIn=Join-Path $root 'FixtureSignIn.psm1'
$marker=Join-Path $root 'disposed.marker'
$encoding=[Text.UTF8Encoding]::new($false)
try{
    [IO.File]::WriteAllText($runtime,@'
function Save-CafeGitHubHomeUpdateCandidate {
    param([string]$FixtureCase,[string]$FixtureMarker)
    switch -CaseSensitive ($FixtureCase){
        'NoCandidate' {return 'UpToDate'}
        'Unavailable' {return 'FixtureUnavailable'}
        'NetworkFailure' {throw [Net.WebException]::new('Fixture discovery network failure.')}
        'Available' {}
        'ContractRejected' {}
        'ProofFailure' {}
        default {throw 'Unexpected fixture case.'}
    }
    $slot=[pscustomobject]@{Version='2026.12.26.99';Marker=$FixtureMarker;Case=$FixtureCase}
    $slot|Add-Member -MemberType ScriptMethod -Name Dispose -Value {[IO.File]::WriteAllText($this.Marker,'disposed')}
    return $slot
}
Export-ModuleMember -Function Save-CafeGitHubHomeUpdateCandidate
'@,$encoding)
    [IO.File]::WriteAllText($signIn,@'
function Test-CafeVerifiedGitHubHomeRuntimeUpdateContract($Slot){
    if($Slot.Case -ceq 'ProofFailure'){throw [IO.InvalidDataException]::new('Fixture proof evaluation failure.')}
    return ($Slot.Version -ceq '2026.12.26.99' -and $Slot.Case -ceq 'Available')
}
'@,$encoding)
    foreach($case in @(
        @{Name='NoCandidate';Status='no_candidate';Disposed=$false;Exception=$null},
        @{Name='Unavailable';Status='failed';Disposed=$false;Exception=$null},
        @{Name='Available';Status='available';Disposed=$true;Exception=$null},
        @{Name='ContractRejected';Status='failed';Disposed=$true;Exception=$null},
        @{Name='NetworkFailure';Status=$null;Disposed=$false;Exception=[Net.WebException]},
        @{Name='ProofFailure';Status=$null;Disposed=$true;Exception=[IO.InvalidDataException]}
    )){
        $ps=[PowerShell]::Create()
        try{
            $policy=@{FixtureCase=$case.Name;FixtureMarker=$marker}
            $null=$ps.AddScript($entry).AddArgument($runtime).AddArgument($policy).AddArgument($null).AddArgument($signIn).AddArgument($true)
            $pending=$ps.BeginInvoke()
            $output=@()
            $failure=$null
            try {
                $output=@($ps.EndInvoke($pending))
            } catch {
                $failure=$_.Exception.GetBaseException()
                if($null -eq $case.Exception -or -not $case.Exception.IsInstanceOfType($failure)){throw}
            }
            if($null -ne $case.Exception){
                if($null -eq $failure -or -not $ps.HadErrors){throw "Missing terminating error for $($case.Name)."}
            }else{
                if($ps.HadErrors -or $output.Count -ne 1 -or $output[0] -isnot [hashtable]){
                    throw "Remote discovery did not return one typed status for $($case.Name)."
                }
                $result=$output[0]
                if($result.Count -ne 2 -or $result.Updates -isnot [hashtable] -or $result.Updates.Count -ne 2 -or
                   $result.Updates.cafe -cne $case.Status -or $result.Updates.agent -cne $case.Status -or $null -ne $result.StarterVersion){
                    throw "Remote discovery status mismatch for $($case.Name)."
                }
            }
            if([IO.File]::Exists($marker) -ne $case.Disposed){throw 'Unexpected fixture candidate lifetime.'}
            if($case.Disposed -and [IO.File]::ReadAllText($marker) -cne 'disposed'){throw 'Candidate was not disposed.'}
        }finally{$ps.Dispose();if([IO.File]::Exists($marker)){[IO.File]::Delete($marker)}}
    }
    # Ordinary scheduled discovery retains its existing plain version offer
    # contract. The fixture has no actual selection or application function.
    $ps=[PowerShell]::Create()
    try{
        $policy=@{FixtureCase='Available';FixtureMarker=$marker}
        $null=$ps.AddScript($entry).AddArgument($runtime).AddArgument($policy).AddArgument($null).AddArgument($signIn).AddArgument($false)
        $pending=$ps.BeginInvoke();$captured=@($ps.EndInvoke($pending))
        if($ps.HadErrors -or $captured.Count -ne 1 -or $captured[0] -isnot [string] -or
           $captured[0] -cne '2026.12.26.99' -or [IO.File]::ReadAllText($marker) -cne 'disposed'){
            throw 'Existing scheduled discovery offer contract changed.'
        }
    }finally{$ps.Dispose();if([IO.File]::Exists($marker)){[IO.File]::Delete($marker)}}
    'PASS: exact remote discovery worker handles no candidate, verified and rejected candidates, malformed results, and network and proof exceptions. Staged fixtures are disposed and the scheduled offer still works.'
}finally{
    foreach($p in @($runtime,$signIn,$marker)){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
    [IO.Directory]::Delete($root,$false)
}


# Exercise the exact asynchronous monitor closure using inert modules. Only
# fixture root and test budget are substituted; production deadline classifier
# is independently checked at its exact 75-second boundary.
$deadline=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-CafeRemoteDiscoveryDeadlineDisposition'},$true)
if(-not $deadline){throw 'Missing production deadline classifier.'}
. ([scriptblock]::Create($deadline.Extent.Text))
if((Get-CafeRemoteDiscoveryDeadlineDisposition $true $false 75000 74999) -cne 'RemotePending' -or
   (Get-CafeRemoteDiscoveryDeadlineDisposition $true $false 75000 75000) -cne 'Expire' -or
   (Get-CafeRemoteDiscoveryDeadlineDisposition $true $true 75000 76000) -cne 'DiscardLate' -or
   (Get-CafeRemoteDiscoveryDeadlineDisposition $false $false 0 90000) -cne 'Ordinary'){throw 'Remote deadline boundary or scheduled isolation changed.'}
$expiry=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Set-CafeRemoteDiscoveryExpired'},$true)
if(-not $expiry){throw 'Missing actual idempotent expiry helper.'}
. ([scriptblock]::Create($expiry.Extent.Text))
# Simulate elapsed time advancing across IsCompleted/EndInvoke collection.
$boundaryMonitor=@{Remote=$true;RemoteExpired=$false;RemoteDeadline=[long]75000};$boundaryBoot=@{RemoteCenter=@{Outcome=$null}}
if((Set-CafeRemoteDiscoveryExpired $boundaryMonitor $boundaryBoot 74999) -or $boundaryBoot.RemoteCenter.Outcome){throw 'Pre-collection gate expired too early.'}
if(-not (Set-CafeRemoteDiscoveryExpired $boundaryMonitor $boundaryBoot 75000) -or $boundaryBoot.RemoteCenter.Outcome.Updates.cafe -cne 'failed'){throw 'Post-collection boundary failed to expire.'}
$boundaryBoot.RemoteCenter.Outcome=$null
if((Set-CafeRemoteDiscoveryExpired $boundaryMonitor $boundaryBoot 75001) -or $boundaryBoot.RemoteCenter.Outcome){throw 'Expiry republished the consumed receipt.'}
$bridgeRoot=Join-Path ([IO.Path]::GetTempPath()) ('CafeHomeBridgeFixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($bridgeRoot)
$bridgeSource=$monitor.Extent.Text
if(([regex]::Matches($bridgeSource,'\$requestStarted\+75000')).Count -ne 1){throw 'Exact production deadline missing.'}
$bridgeSource=$bridgeSource.Replace('$PSScriptRoot',([string][char]39+$bridgeRoot+[char]39))
$script:HomeGitHubQuotaBackoffUtcTicks=[long]0
$script:fixtureDisposition='Wait'
$script:fixtureDiagnostics=[Collections.Generic.List[string]]::new()
function Get-CafeHomeRemainingQuotaMilliseconds($a,$b){return [long]0}
function New-CafeGitHubHomeManualUpdateSignal($a,$b,$c){return}
function Get-CafeControllerPairDigest($x){return 'a'*64}
function Get-CafeGitHubHomeUpdateCheckDisposition($a,$b,$c){return $script:fixtureDisposition}
function Write-CafeHomeControllerMaintenanceDiagnostic($a,$b,$c,$d){$script:fixtureDiagnostics.Add($b+' '+$c+' '+$d)}
function Get-CafeHomeUpdateFailureCode($a){return 'FixtureFailure'}
function Set-CafeHomeUpdateQuotaBackoff($a){return 0}
function Get-CafeStarterIdleMonitorPolicy($a){return}
$select=Join-Path $bridgeRoot 'CafeManagedGitHubHomeUpdateState.psm1';$bridgeRuntime=Join-Path $bridgeRoot 'FixtureRuntime.psm1';$bridgeSignIn=Join-Path $bridgeRoot 'CafeManagedGitHubHomeSignIn.psm1';$lockPath=Join-Path $bridgeRoot 'fixture.lock'
try{
    [IO.File]::WriteAllText($select,@'
function Update-CafeGitHubHomeSelection{param($Root,$Lock,$Enrollment,$Operation);@{High='2026.12.26.2';Pending=''}}
'@,$encoding)
    [IO.File]::WriteAllText($bridgeSignIn,@'
function Test-CafeVerifiedGitHubHomeRuntimeUpdateContract($slot){return $true}
'@,$encoding)
    [IO.File]::WriteAllText($bridgeRuntime,@'
function Save-CafeGitHubHomeUpdateCandidate{
    param($CurrentVersion,$VerifierPath,$TrustedRootPath,$IndependentVerifierSha256,$IndependentRootSha256)
    if($VerifierPath -cin @('slow','slowfail')){Start-Sleep -Milliseconds 350}
    if($VerifierPath -cin @('fail','slowfail')){throw 'fixture failure'}
    if($VerifierPath -ceq 'ok'){return 'UpToDate'}
    $slot=[pscustomobject]@{Version='2026.12.26.99'};$slot|Add-Member ScriptMethod Dispose {};return $slot
}
'@,$encoding)
    Import-Module $bridgeRuntime -Force
    foreach($case in 'ok','fail','slow','slowfail','scheduled'){
        # Timely success and failure retain production budget, so their actual
        # outcomes cannot be silently accepted as timeouts on a busy runner.
        $caseSource=if($case -cin @('slow','slowfail')){$bridgeSource.Replace('$requestStarted+75000','$requestStarted+100')}else{$bridgeSource}
        . ([scriptblock]::Create($caseSource))
        $script:fixtureDiagnostics.Clear();$script:fixtureDisposition=if($case -ceq 'scheduled'){'Scheduled'}else{'Wait'}
        $lock=[IO.FileStream]::new($lockPath,'CreateNew','ReadWrite','None');$boot=[pscustomobject]@{HandoffLock=$lock;Record=@{owner='fixture';verifierPath=$case;rootPath='fixture';verifier='a'*64;root='b'*64};Slot=@{};RemoteCenter=@{Outcome=$null};StillOwnsRoute={$true}};$m=$null
        try{
            $m=New-CafeGitHubHomeIdleMonitor $boot
            if($case -ceq 'scheduled'){
                $null=& $m.Poll;$script:fixtureDisposition='Wait';$sw=[Diagnostics.Stopwatch]::StartNew();$offered=$false
                while(-not $offered -and $sw.ElapsedMilliseconds -lt 5000){$offered=& $m.Poll;Start-Sleep -Milliseconds 10}
                if(-not $offered -or $boot.RemoteCenter.Outcome -or @($script:fixtureDiagnostics|Where-Object {$_ -match 'HomeRemoteUpdate'}).Count){throw 'Ordinary scheduled offer changed.'}
                continue
            }
            if((& $m.Poll -RemoteRequest) -ne $true){throw 'Remote start not accepted.'}
            $sw=[Diagnostics.Stopwatch]::StartNew()
            while(-not $boot.RemoteCenter.Outcome -and $sw.ElapsedMilliseconds -lt 5000){$null=& $m.Poll -CollectRemote;Start-Sleep -Milliseconds 10}
            if(-not $boot.RemoteCenter.Outcome){throw 'No terminal outcome.'}
            $wanted=if($case -ceq 'ok'){'no_candidate'}else{'failed'}
            if($case -cin @('ok','fail') -and $script:fixtureDiagnostics.Contains('HomeRemoteUpdate Discovery DeadlineExpired')){throw 'Timely fixture unexpectedly expired.'}
            if($boot.RemoteCenter.Outcome.Updates.cafe -cne $wanted -or $boot.RemoteCenter.Outcome.Updates.agent -cne $wanted){throw 'Wrong terminal status.'}
            if($case -cin @('slow','slowfail')){
                $lateCode=if($case -ceq 'slow'){'HomeRemoteUpdate Discovery LateResultDiscarded'}else{'HomeRemoteUpdate Discovery LateFailureDiscarded'}
                if(-not $script:fixtureDiagnostics.Contains('HomeRemoteUpdate Discovery DeadlineExpired')){throw 'Slow remote discovery did not expire.'}
                $boot.RemoteCenter.Outcome=$null
                if((& $m.Poll -RemoteRequest) -ne $false){throw 'Expired in-flight remote job replayed.'}
                $sw.Restart()
                while(-not $script:fixtureDiagnostics.Contains($lateCode) -and $sw.ElapsedMilliseconds -lt 5000){$offered=& $m.Poll; if($offered -or $boot.RemoteCenter.Outcome){throw 'Late result escaped as offer or receipt.'};Start-Sleep -Milliseconds 10}
                if(-not $script:fixtureDiagnostics.Contains($lateCode) -or @($script:fixtureDiagnostics|Where-Object {$_ -ceq 'HomeRemoteUpdate Discovery DeadlineExpired'}).Count -ne 1){throw 'Late worker did not drain exactly once.'}
            }
        }finally{if($m){& $m.Close};$lock.Dispose();[IO.File]::Delete($lockPath)}
    }
    'PASS: native asynchronous discovery deadline, single timeout, late result discarded, no overlap/replay or scheduled offer change.'
}finally{
    Remove-Module FixtureRuntime,CafeManagedGitHubHomeUpdateState -ErrorAction SilentlyContinue
    foreach($leaf in @($select,$bridgeSignIn,$bridgeRuntime,$lockPath)){if([IO.File]::Exists($leaf)){[IO.File]::Delete($leaf)}}
    [IO.Directory]::Delete($bridgeRoot,$false)
}
