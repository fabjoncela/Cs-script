#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Execute the exact remote discovery worker string from the actual controller
# source under a separate native runspace. Only inert fixture modules supply
# results: no GitHub/network, installed state, selection or application.
$source=Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1'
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
        'Available' {}
        'ContractRejected' {}
        default {throw 'Unexpected fixture case.'}
    }
    $slot=[pscustomobject]@{Version='2026.12.26.99';Marker=$FixtureMarker;Contract=($FixtureCase -ceq 'Available')}
    $slot|Add-Member -MemberType ScriptMethod -Name Dispose -Value {[IO.File]::WriteAllText($this.Marker,'disposed')}
    return $slot
}
Export-ModuleMember -Function Save-CafeGitHubHomeUpdateCandidate
'@,$encoding)
    [IO.File]::WriteAllText($signIn,@'
function Test-CafeVerifiedGitHubHomeRuntimeUpdateContract($Slot){
    return ($Slot.Version -ceq '2026.12.26.99' -and $Slot.Contract -eq $true)
}
'@,$encoding)
    foreach($case in @(
        @{Name='NoCandidate';Status='no_candidate';Disposed=$false},
        @{Name='Unavailable';Status='failed';Disposed=$false},
        @{Name='Available';Status='available';Disposed=$true},
        @{Name='ContractRejected';Status='failed';Disposed=$true}
    )){
        $ps=[PowerShell]::Create()
        try{
            $policy=@{FixtureCase=$case.Name;FixtureMarker=$marker}
            $null=$ps.AddScript($entry).AddArgument($runtime).AddArgument($policy).AddArgument($null).AddArgument($signIn).AddArgument($true)
            $pending=$ps.BeginInvoke()
            $captured=@($ps.EndInvoke($pending))
            # Identical output contract to the controller collector.
            if($ps.HadErrors -or $captured.Count -ne 1 -or $captured[0] -isnot [hashtable]){throw 'Remote discovery did not return one typed status.'}
            $result=$captured[0]
            if($result.Count -ne 2 -or $result.Updates -isnot [hashtable] -or $result.Updates.Count -ne 2 -or
               $result.Updates.cafe -cne $case.Status -or $result.Updates.agent -cne $case.Status -or $null -ne $result.StarterVersion){
                throw 'Remote discovery status mismatch or candidate version escaped as an apply request.'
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
    'PASS: exact remote discovery worker returns typed no-candidate, failed and available statuses without applying a candidate; staged fixture disposed; scheduled offer unchanged.'
}finally{
    foreach($p in @($runtime,$signIn,$marker)){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
    [IO.Directory]::Delete($root,$false)
}
