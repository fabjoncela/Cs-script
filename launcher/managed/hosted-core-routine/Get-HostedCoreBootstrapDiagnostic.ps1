
function Write-HostedCoreFailureMarker($Record,[string]$Layer) {
    $reason=$Record.Exception.Message
    $type=$Record.Exception.GetType().Name
    $line=[int]$Record.InvocationInfo.ScriptLineNumber
    $known=@(
      'The previous verified Cafe could not start.','A normal local Cafe session is required.',
      'This managed Cafe desktop belongs to a different Windows account.','Close CS2 before opening managed Cafe.',
      'No usable verified Cafe runtime.','The runtime attestation was not valid.','Invalid protected Cafe Core state.'
    )
    if($reason -cin $known){Write-Host ('FAIL: '+$Layer+' '+$reason)}
    elseif($type -cmatch '\A[A-Za-z0-9]+\z'){Write-Host ('FAIL: '+$Layer+' '+$type+' line '+$line)}
}
function Test-HostedCoreBootstrapFailure([string]$Managed,[string]$ExpectedBat,[string]$Owner,[string]$Version,[string]$Source,[hashtable]$Pins) {
    $desk=Import-Module -Name (Join-Path $Managed 'github-core\launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1') -DisableNameChecking -PassThru
    $watch=Start-HostedCoreWindowObserver $ExpectedBat $Owner
    try{
        & $desk {
            param($sid,$v,$s,$p)
            Start-CafeGitHubCoreDesktop -Owner $sid -Version $v -MinimumVersion '2026.12.19.14' -Source $s -GhPin $p.IndependentVerifierSha256 -RootPin $p.IndependentRootSha256
        } $Owner $Version $Source $Pins
        if((Receive-Job -Job $watch -Wait) -ceq 'ObservedVerifiedCafeWindow'){Write-Host 'PHASE: direct verified controller opened its actual window'}
    }catch{Write-HostedCoreFailureMarker $_ 'controller'}
    finally{Remove-Job -Job $watch -Force}

    try{
        & $desk {
            param($root,$ver,$sha,$pins,$ownerSid)
            $trust=Join-Path $root 'github-core\trust'
            $p=@{Family='Core';Version=$ver;MinimumVersion='2026.12.19.14';ApprovedSourceSha=$sha;
                VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');
                IndependentVerifierSha256=$pins.IndependentVerifierSha256;IndependentRootSha256=$pins.IndependentRootSha256}
            $slot=Open-CafePublishedGitHubRuntimeSlot @p
            $watch=$null
            try{
                $window=Join-Path $root 'hosted-diagnostic-window.lock'
                $runner=(Get-Command Invoke-CoreLauncherChild -CommandType Function).Definition
                $evidence=@'
catch{
    $t=$_.Exception.GetType().Name
    $n=[int]$_.InvocationInfo.ScriptLineNumber
    if($t -cmatch '\A[A-Za-z0-9]+\z'){[Console]::WriteLine('FAIL: real payload '+$t+' line '+$n)}
    exit 31
}
'@
                $guard='}catch{exit 31}finally{if($lease){$lease.Dispose()}}'
                if(-not $runner.Contains($guard)){throw 'Missing isolated diagnostic boundary.'}
                $runner=$runner.Replace($guard,('}'+$evidence.TrimEnd()+'finally{if($lease){$lease.Dispose()}}'))
                $runner=$runner.Replace('$info.CreateNoWindow=$true','$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true')
                $runner=$runner.Replace('try{$child.WaitForExit();return ($child.ExitCode -eq 0)}',@'
try{
    if(-not $child.WaitForExit(40000)){$child.Kill();throw 'Diagnostic child did not exit.'}
    $line=$child.StandardOutput.ReadLine()
    if($line -cmatch '\AFAIL: real payload [A-Za-z0-9]+ line [0-9]+\z'){Write-Host $line}
    return ($child.ExitCode -eq 0)
}
'@)
                $null=& ([scriptblock]::Create($runner)) $slot $window
            }finally{$slot.Dispose()}
        } $Managed $Version $Source $Pins $Owner
    }catch{Write-HostedCoreFailureMarker $_ 'child diagnostic'}
}
