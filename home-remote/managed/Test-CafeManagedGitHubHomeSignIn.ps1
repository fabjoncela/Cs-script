#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1') -PassThru -Force -DisableNameChecking
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$tmp=Join-Path $base ('CafeSignInJournal-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($tmp)
$file=Join-Path $tmp 'github-home-signin-recovery.v1'
try{
    & $m {
        param($folder,$file)
        $context=@{Root=$folder;File=$file;Entropy=$script:Utf8.GetBytes('CafeGitHubHomeSignIn-v1|'+$folder)}
        $policy=@{Owner='S-1-5-21-111-222-333-1001';Version='2026.12.22.2';Controller=('1'*64);Legacy=('2'*64)}
        $journal=[ordered]@{schema=1;owner=$policy.Owner;version=$policy.Version;controller=$policy.Controller;
            legacy=$policy.Legacy;before='exact original task';after='exact replacement task'}
        Write-CafeHomeSignInJournal $context $journal
        if([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($file)).Contains($journal.before)){throw 'Task XML stored without protection.'}
        $actual=Read-CafeHomeSignInJournal $context $policy
        if($actual.before -cne $journal.before -or $actual.after -cne $journal.after){throw 'Protected recovery data changed.'}
        if((Get-CafeHomeSignInPosition @{ReadRoute={'exact original task'}} $actual) -cne 'Legacy' -or
           (Get-CafeHomeSignInPosition @{ReadRoute={'exact replacement task'}} $actual) -cne 'Managed' -or
           (Get-CafeHomeSignInPosition @{ReadRoute={'unrelated task change'}} $actual) -cne 'Unknown'){throw 'Wrong sign-in recovery position.'}
        function script:Test-CafeManagedCS2Idle { $true }
        $db=@{Current=$actual.after;Writes=0}
        $routeMock=@{
            ReadRoute={param($name) $db.Current}.GetNewClosure()
            CompareAndSetRoute={
                param($name,$expected,$replacement)
                if($name -cne 'SignIn' -or $db.Current -cne $expected){return $false}
                $db.Current=$replacement
                $db.Writes++
                return $true
            }.GetNewClosure()
        }
        if((Restore-CafeGitHubHomeSignInAfterFailedHealth $routeMock $actual {$false}) -cne 'RouteNeedsRecovery' -or $db.Writes){throw 'Busy restore touched a task.'}
        if((Restore-CafeGitHubHomeSignInAfterFailedHealth $routeMock $actual {$true}) -cne 'LegacyRouteRestoredAfterFailedHealth' -or $db.Current -cne $actual.before -or $db.Writes -ne 1){throw 'Failed health did not restore the original action.'}
        $db.Current='third party change'
        if((Restore-CafeGitHubHomeSignInAfterFailedHealth $routeMock $actual {$true}) -cne 'RouteNeedsRecovery' -or $db.Writes -ne 1){throw 'Restore overwrote an unrelated task change.'}
        $caught=$false
        try{Write-CafeHomeSignInJournal $context $journal}catch{$caught=$true}
        if(-not $caught){throw 'Existing recovery record was overwritten.'}
        $caught=$false
        $policy.Version='2026.12.22.3'
        try{$null=Read-CafeHomeSignInJournal $context $policy}catch{$caught=$true}
        if(-not $caught){throw 'Wrong version accepted a recovery record.'}
        $policy.Version=$journal.version
        $bytes=[IO.File]::ReadAllBytes($file)
        $bytes[$bytes.Length-1]=$bytes[$bytes.Length-1] -bxor 1
        [IO.File]::WriteAllBytes($file,$bytes)
        $caught=$false
        try{$null=Read-CafeHomeSignInJournal $context $policy}catch{$caught=$true}
        if(-not $caught){throw 'Altered recovery record was accepted.'}
    } $tmp $file
    'PASS: protected Windows sign-in recovery record and exact-route conflict detection; no task changed.'
}finally{
    [IO.File]::Delete($file)
    [IO.Directory]::Delete($tmp,$false)
}