#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$observer=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeNativeRouteEvidence.psm1') -DisableNameChecking -PassThru
$desktopModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeDesktopShortcutRoute.psm1') -DisableNameChecking -PassThru
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$ticket='CafeHomeNativeRouteEvidence-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $base $ticket
[void][IO.Directory]::CreateDirectory($fixture)
$par=New-Object Security.Cryptography.CspParameters(24)
$par.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
$key=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$par)
$utf=[Text.UTF8Encoding]::new($false)
function Assert([bool]$Yes,[string]$Reason){if(-not $Yes){throw $Reason}}
function Assert-Denied([scriptblock]$Call){try{$null=& $Call}catch{return};throw 'Invalid route approval was accepted.'}
try{
    $pub=Join-Path $fixture 'publisher-key.xml'
    [IO.File]::WriteAllText($pub,$key.ToXmlString($false),$utf)
    $scope='CafeHomePostCommitRoutes'
    $policy=@{Root=$fixture;OwnerSid='S-1-5-21-1-2-3-1001';Pin=(Get-FileHash -LiteralPath $pub).Hash.ToLowerInvariant();Controller=('f'*64);Version='2000.01.01.2'}
    $target=Join-Path $fixture 'Cafe.lnk'
    # Real Windows Shell link bytes in disposable scratch; never placed on a user's Desktop or opened.
    $shell=New-Object -ComObject 'WScript.Shell'
    try{
        $link=$shell.CreateShortcut($target)
        try{$link.TargetPath=(Join-Path $env:SystemRoot 'System32\notepad.exe');$link.Save()}
        finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($link)}
    }finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
    $fileBytes=[IO.File]::ReadAllBytes($target)
    $desktopAfter=[Convert]::ToBase64String($fileBytes)
    [IO.File]::Delete($target)
    $taskBefore=[Convert]::ToBase64String($utf.GetBytes('old inert signed task snapshot'))
    $taskAfter=[Convert]::ToBase64String($utf.GetBytes('new inert signed task snapshot'))
    $source=[ordered]@{schema=1;scope=$scope;ownerSid=$policy.OwnerSid;version=$policy.Version;publisherSha256=$policy.Pin;controllerSha256=$policy.Controller
        bootstrapManifestSha256=('1'*64);launcherSha256=('2'*64);agentSha256=('3'*64)
        routes=@([ordered]@{Name='Desktop';Before=$null;After=$desktopAfter},[ordered]@{Name='SignIn';Before=$taskBefore;After=$taskAfter})}
    $bytes=$utf.GetBytes(($source|ConvertTo-Json -Depth 5 -Compress))
    $sig=$key.SignData($bytes,[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256'))
    $counter=@{TaskValue=$taskBefore;NextTaskValue=$null;TaskReads=0;DesktopReads=0}
    $readDesktop={
        param($n)
        if($n -cne 'Desktop'){throw 'Reader received wrong route.'}
        $counter.DesktopReads++
        return (& $desktopModule {param($p) Read-CafeHomeDesktopShortcut $p} $target)
    }.GetNewClosure()
    $readTask={
        param($n)
        if($n -cne 'SignIn'){throw 'Reader received wrong route.'}
        $counter.TaskReads++
        if($counter.NextTaskValue -and $counter.TaskReads -eq 2){return $counter.NextTaskValue}
        return $counter.TaskValue
    }.GetNewClosure()
    function Observe([byte[]]$sigToUse){
        $counter.DesktopReads=0;$counter.TaskReads=0
        return (& $observer {param($p,$b,$s,$r,$t) Get-HomeNativeSignedRouteObservations $p $b $s $r $t} $policy $bytes $sigToUse $readDesktop $readTask)
    }
    $r=Observe $sig
    Assert ($r.Status -ceq 'SignedBeforeObserved' -and $r.Desktop -ceq 'Before' -and $r.SignIn -ceq 'Before' -and -not $r.ActivationAuthorized) 'Exact old routes were not restricted to observation.'
    Assert (-not [IO.File]::Exists($target) -and -not [IO.File]::Exists((Join-Path $fixture 'activity.lock'))) 'The observer created a route or lock.'
    [IO.File]::WriteAllBytes($target,$fileBytes)
    Assert ((Observe $sig).Status -ceq 'SignedPartialObserved') 'First postcommit write could not be identified.'
    $counter.TaskValue=$taskAfter
    Assert ((Observe $sig).Status -ceq 'SignedAfterObserved') 'Both signed results were not identified.'
    $counter.NextTaskValue=$taskBefore
    Assert ((Observe $sig).Status -ceq 'RouteChangedDuringRead') 'Round-trip detects an unstable exact action observation.'
    $counter.NextTaskValue=$null
    [IO.File]::AppendAllText($target,'tamper')
    Assert ((Observe $sig).Status -ceq 'RouteConflict') 'Foreign shortcut bytes did not block observation.'
    $damaged=$sig.Clone();$damaged[0]=$damaged[0] -bxor 1
    Assert-Denied {Observe $damaged}
    Assert ($counter.DesktopReads -eq 0 -and $counter.TaskReads -eq 0) 'The native route shape was consulted before authenticating intent.'
    $deny=Get-CafeManagedHomeNativeRouteEvidence -OwnerSid $policy.OwnerSid -AuthenticatedControllerSha256 $policy.Controller -ApprovedLegacyArgumentsSha256 ('a'*64) -ExpectedVersion $policy.Version -ApprovedIntent $bytes -ApprovalSignature $sig -ExplicitLocalConsent:$false
    Assert ($deny.Status -ceq 'Unverified') 'Missing explicit consent cannot access the current profile.'
    'PASS: actual Windows scratch Desktop link bytes and authenticated signed route classifier; conflict, read-race and pre-approval denial. Scheduler was not mutated or invoked.'
}finally{
    $key.Dispose()
    if([IO.Path]::GetFullPath($fixture) -ceq (Join-Path $base $ticket) -and [IO.Directory]::Exists($fixture) -and
        -not ([IO.File]::GetAttributes($fixture) -band [IO.FileAttributes]::ReparsePoint)){Remove-Item -LiteralPath $fixture -Recurse -Force}
}
