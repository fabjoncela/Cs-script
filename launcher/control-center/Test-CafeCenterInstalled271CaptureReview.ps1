#Requires -Version 5.1
# Inert source/receipt/closure fixture. Never invoke the actual owner capture
# with a complete bundle on a live PC.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$native=Join-Path $PSScriptRoot 'native'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterInstalled271ReceiptReview.psm1') -DisableNameChecking -PassThru
$manifest=Import-Module (Join-Path $PSScriptRoot 'CafeCenterInstalledProofManifestReview.psm1') -DisableNameChecking -PassThru
if($m.ExportedFunctions.Count -or $manifest.ExportedFunctions.Count){throw 'Review export unexpectedly admits a host.'}
try{
    $now=[DateTime]::UtcNow.Ticks
    $scope=[ordered]@{Owner='S-1-5-21-1-2-3-1001';Mode='Home';Controller='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894';Pair=('1'*64);Binding=('2'*64);Route=('3'*64);Shortcut=('4'*64);Capabilities='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate';Pending=$false}
    $wire='{"schema":1,"status":"HomeRuntimeVerified","version":"2026.12.27.1","agentDigest":"ec9f66bda7ac9de315b3d377f35a48973c66b71151fcfe00594ee16c5b043c98","launcherDigest":"67dfefce74b47d5277435ab5bc376ef0bdb1f4c1956006782398dfc0a0938754","controllerDigest":"'+$scope.Controller+'"}'
    function Observe($w,$start,$end,$before,$after){ & $m {param($a,$b,$c,$d,$e) Get-CafeCenterInstalled271ReceiptReview $a $b $c $d $e} $w $start $end $before $after }
    $closed=Observe $wire ($now-20) $now $scope $scope
    if($closed -cnotmatch '"status":"InstalledProofOnlyV1"'){throw 'Inert installed receipt rejected.'}
    function Project($r,$t){ & $m {param($a,$b) Get-CafeCenterInstalled271DisplayReview $a $b} $r $t }
    $p=Project $closed $now
    if($p.InstalledProofState -cne 'InstalledReceiptShapeReviewOnly' -or $p.InstalledCafe -cne '2026.12.27.1' -or $p.InstalledController -cne '2026.12.26.6'){throw 'Distinct review projection mismatch.'}
    foreach($bad in @($closed.Replace('2026.12.27.1','2026.12.26.10'),$closed.Replace('"runtime"','"VerifiedRuntime"'),($closed+' extra'),$closed.Replace('"controller"','"runtime"'),$closed.Replace('"schema":1','"schema":1,"health":"Ready"'),'')){
        if((Project $bad $now).InstalledProofState -cne 'Unknown'){throw 'Malformed installed receipt accepted.'}
    }
    foreach($age in @(-1L,[timespan]::FromSeconds(16).Ticks)){
        if((Project $closed ($now+$age)).InstalledProofState -cne 'Unknown'){throw 'Future/stale receipt accepted.'}
    }
    if($p.ControlsEnabled -or $p.OperationAuthority -cne 'None' -or $p.AgentHealth -cne 'Unknown' -or $p.LiveLease -cne 'Unknown' -or $p.Starter -cne 'Unknown' -or $p.Updates -cne 'Not checked'){throw 'Review claimed live health or operation authority.'}
    foreach($field in @('Pair','Binding','Route','Shortcut','Mode','Owner','Capabilities','Controller','Pending')){
        $changed=[ordered]@{};foreach($key in $scope.Keys){$changed[$key]=$scope[$key]};$changed[$field]=if($field -ceq 'Pending'){$true}else{'changed'}
        if((Observe $wire ($now-20) $now $scope $changed) -cne 'InstalledProofUnavailable'){throw 'Changed/pending scope admitted.'}
    }
    foreach($bad in @($wire.Replace('2026.12.27.1','2026.12.26.10'),$wire.Replace('67dfefce74b47d5277435ab5bc376ef0bdb1f4c1956006782398dfc0a0938754',('f'*64)),'{"schema":1,"status":"HomeRecoveryRequired"}')){
        if((Observe $bad ($now-20) $now $scope $scope) -cne 'InstalledProofUnavailable'){throw 'Wrong native receipt admitted.'}
    }
    if((Observe $wire ($now-[timespan]::FromSeconds(16).Ticks) $now $scope $scope) -cne 'InstalledProofUnavailable' -or (Observe $wire ($now+1) $now $scope $scope) -cne 'InstalledProofUnavailable'){throw 'Stale or rewound scope admitted.'}

    $manifestFile=Join-Path $native 'installed-proof-271.review.json';$manifestText=[IO.File]::ReadAllText($manifestFile)
    $manifestHash=(Get-FileHash -LiteralPath $manifestFile).Hash.ToLowerInvariant()
    if((& $manifest {param($a,$b) Test-CafeCenterInstalledProofManifestReview $a $b} $manifestText $manifestHash) -cne 'InstalledProofManifestShapeAndDigestReviewOnly'){throw 'Exact manifest structural contract rejected.'}

    $adapter=Join-Path $native 'NativeInstalled271Adapter.ps1';$tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($adapter,[ref]$tokens,[ref]$errors)
    if($errors.Count -or $ast.Extent.Text.Contains('github-home-handoff.lock') -or $ast.Extent.Text.Contains('NativeOwner266Eligible') -or $ast.Extent.Text.Contains('Invoke-CafeCenterBoundHomeAction') -or -not $ast.Extent.Text.Contains('Read-CafeCenterFixedHomeStatusProcess')){throw 'Installed-only adapter route invalid.'}
    # Exercise the actual dedicated final fence with a real exclusive
    # disposable desktop lifetime lease. No owner files or live process.
    $fenceDef=@($ast.FindAll({param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -ceq 'Open-Installed271ReadOnlyFences'},$true))
    if($fenceDef.Count -ne 1 -or @($ast.FindAll({param($x) $x -is [Management.Automation.Language.StringConstantExpressionAst] -and $x.Value -ceq 'desktop-session.lock'},$true)).Count){throw 'Installed-only observer still requires desktop lifetime lease.'}
    $install=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
    . ([scriptblock]::Create($fenceDef[0].Extent.Text))
    $lockScratch=Join-Path ([IO.Path]::GetTempPath()) ('CafeInstalledFenceInert-'+[guid]::NewGuid().ToString('N'))
    $managed=Join-Path $lockScratch 'Managed';$center=Join-Path $lockScratch 'ControlCenter'
    $activityPath=Join-Path $managed 'activity.lock';$desktopPath=Join-Path $managed 'desktop-session.lock';$installPath=Join-Path $center 'install.lock'
    $lifetime=$null;$busy=$null;$fences=$null
    try{
        $null=[IO.Directory]::CreateDirectory($managed);$null=[IO.Directory]::CreateDirectory($center)
        foreach($path in @($activityPath,$desktopPath,$installPath)){[IO.File]::WriteAllBytes($path,[byte[]]@())}
        $lifetime=[IO.FileStream]::new($desktopPath,'Open','ReadWrite','None')
        $fences=Open-Installed271ReadOnlyFences $managed $center
        if($fences.Activity.Name -ine $activityPath -or $fences.Center.Name -ine $installPath -or -not $fences.Activity.CanRead -or $fences.Activity.CanWrite -or -not $fences.Center.CanRead -or $fences.Center.CanWrite){throw 'Exact read-only fence did not admit with unrelated desktop lifetime held.'}
        $fences.Center.Dispose();$fences.Activity.Dispose();$fences=$null
        foreach($path in @($activityPath,$installPath)){
            $busy=[IO.FileStream]::new($path,'Open','ReadWrite','None')
            $refused=$false
            try{$fences=Open-Installed271ReadOnlyFences $managed $center}catch [IO.IOException]{$refused=$true}
            if(-not $refused -or $fences){throw 'Busy runtime or installation fence was admitted.'}
            $busy.Dispose();$busy=$null
            # Second-lock refusal must release the already-held activity gate.
            $fences=Open-Installed271ReadOnlyFences $managed $center
            $fences.Center.Dispose();$fences.Activity.Dispose();$fences=$null
        }
    }finally{
        if($fences){$fences.Center.Dispose();$fences.Activity.Dispose()}
        if($busy){$busy.Dispose()};if($lifetime){$lifetime.Dispose()}
        foreach($path in @($activityPath,$desktopPath,$installPath)){if([IO.File]::Exists($path)){[IO.File]::Delete($path)}}
        foreach($path in @($center,$managed,$lockScratch)){if([IO.Directory]::Exists($path) -and @(Get-ChildItem -LiteralPath $path -Force).Count -eq 0){[IO.Directory]::Delete($path,$false)}}
        Remove-Module $install -ErrorAction SilentlyContinue
    }
    $source=Join-Path $native 'NativeInstalled271Capture.cs';$code=[IO.File]::ReadAllText($source)
    if($code.Contains('"--verify-owner"') -or $code.Contains('NativeOwner266Eligible')){throw 'Unexpected operational native route.'}
    $rows=[regex]::Matches($code,'new \[\] \{"([a-zA-Z0-9._/-]+)", "([0-9]+)", "([a-f0-9]{64})"\}')
    if($rows.Count -ne 19){throw 'Exact closed resource row count changed.'}
    $paths=@{};$sourceArgs=@()
    foreach($row in $rows){
        $rel=$row.Groups[1].Value;if($paths.ContainsKey($rel)){throw 'Duplicate exact resource.'};$paths[$rel]=$true
        if($rel.StartsWith('proof/',[StringComparison]::Ordinal)){continue}
        $file=Join-Path $root $rel
        if((Get-Item -LiteralPath $file).Length -ne [int]$row.Groups[2].Value -or (Get-FileHash -LiteralPath $file).Hash.ToLowerInvariant() -cne $row.Groups[3].Value){throw ('Pinned source bytes mismatch: '+$rel)}
        $sourceArgs+=@('/resource:'+$file+',CafeCenterOwnerReview.'+$rel.Replace('/','.'))
    }
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','HeldReviewResources.cs','NativeInstalled271Capture.cs')|ForEach-Object {Join-Path $native $_}
    $scratch=Join-Path ([IO.Path]::GetTempPath()) ('CafeInstalled271Inert-'+[guid]::NewGuid().ToString('N'));$out=Join-Path $scratch 'Fixture.exe';$sha=$null
    try{
        $null=New-Item -Path $scratch -ItemType Directory -ErrorAction Stop
        & $csc /nologo /target:exe /platform:x64 "/out:$out" @sources @sourceArgs
        if($LASTEXITCODE){throw 'Missing-proof host compilation failed.'};$sha=(Get-FileHash -LiteralPath $out).Hash
        $output=& $out '--verify-installed';if($LASTEXITCODE -ne 72 -or $output -cne '{"schema":1,"status":"InstalledProofUnavailable"}'){throw 'Missing embedded proof reached owner capture.'}
        $null=& $out '--verify-fixed-bundle';if($LASTEXITCODE -ne 66){throw 'Missing proof closure accepted.'}
        foreach($op in @('--verify-owner','--activate','--consent','--publish','--start','--repair')){$null=& $out $op;if($LASTEXITCODE -ne 64){throw 'Forbidden operation accepted.'}}
        $null=& $out '--verify-installed' 'extra';if($LASTEXITCODE -ne 64){throw 'Caller input accepted.'}
        $type=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($out)).GetType('CafeLauncher.CenterNative.NativeInstalled271Capture',$true)
        $method=$type.GetMethod('IsFreshInstalledReceipt',[Reflection.BindingFlags]'NonPublic,Static')
        $fresh=$closed.Replace([string]$now,[string][DateTime]::UtcNow.Ticks)+"`r`n"
        if(-not $method.Invoke($null,@($fresh)) -or $method.Invoke($null,@($fresh+'extra')) -or $method.Invoke($null,@(($fresh.Replace('2026.12.27.1','2026.12.26.10'))))){throw 'Native receipt freshness/shape mismatch.'}
        $failedMethod=$type.GetMethod('IsClosedUnavailableReceipt',[Reflection.BindingFlags]'NonPublic,Static')
        $categories=@('OwnerDesktop','Mode','IndependentState','CompanionProofs','ControllerProof','RuntimeProof','RetainedProof','BoundScope','CommitSnapshot','StatusTransport','ScopeFence','ScopeRecheck','Projection')
        foreach($reason in $categories){
            $failed=('{"schema":1,"status":"InstalledProofUnavailable","reason":"'+$reason+'"}')+"`r`n"
            if(-not $failedMethod.Invoke($null,@($failed)) -or $method.Invoke($null,@($failed)) -or (Project ($failed.TrimEnd()) $now).InstalledProofState -cne 'Unknown'){throw 'A closed refusal became installed proof or lost its category.'}
        }
        foreach($bad in @($failed.Replace('Projection','UnexpectedException'),$failed.Replace('Projection','private text'),$failed.Replace('Projection','projection'),($failed+'extra'),$failed.Replace('"reason"','"path"'),$failed.Replace('"schema":1','"schema":1,"details":"raw"'),$fresh)){
            if($failedMethod.Invoke($null,@($bad))){throw 'Unclosed/raw failure response accepted.'}
        }

    }finally{
        if($sha -and [IO.File]::Exists($out) -and (Get-FileHash -LiteralPath $out).Hash -ceq $sha){[IO.File]::Delete($out)}
        if([IO.Directory]::Exists($scratch) -and @(Get-ChildItem -LiteralPath $scratch -Force).Count -eq 0){[IO.Directory]::Delete($scratch,$false)}
    }
}finally{Remove-Module $m -ErrorAction SilentlyContinue;Remove-Module $manifest -ErrorAction SilentlyContinue}
'PASS: isolated installed-only capture source, missing-proof native refusal and inert scope/receipt review.'
exit 0
