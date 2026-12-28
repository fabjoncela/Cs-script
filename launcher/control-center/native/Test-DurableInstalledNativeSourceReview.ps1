#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$HistoricalVerifiedHost)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Source/closure fixture only. Exact historical artifact supplies *public proof
# rows*, never owner state or an admission. Never invoke capture or install.
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$oldPin='53d7771edd6f3e8f54d7523de332678002f2399a25c0d2ef3d3a2e52566f9f9d'
if((Get-FileHash -LiteralPath $HistoricalVerifiedHost).Hash.ToLowerInvariant() -cne $oldPin){throw 'Historical fixture identity mismatch.'}
$old=[Reflection.Assembly]::ReflectionOnlyLoad([IO.File]::ReadAllBytes($HistoricalVerifiedHost))
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeDurableNativeSourceReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$files=[Collections.Generic.List[string]]::new();$dirs=[Collections.Generic.List[string]]::new()
try{
    $generate=Join-Path $PSScriptRoot 'durable_installed_plan.py';$a=Join-Path $root 'a';$b=Join-Path $root 'b'
    & python -B $generate --repo $repo --output $a;if($LASTEXITCODE){throw 'Source generation failed.'}
    & python -B $generate --repo $repo --output $b;if($LASTEXITCODE){throw 'Independent regeneration failed.'}
    $hostRel='launcher/control-center/native/NativeDurableInstalledCapture.cs';$manifestRel='launcher/control-center/native/durable-installed.review.json'
    foreach($name in @($hostRel,$manifestRel)){
        if((Get-FileHash -LiteralPath (Join-Path $a $name)).Hash -cne (Get-FileHash -LiteralPath (Join-Path $b $name)).Hash){throw 'Regeneration differs.'}
    }
    $hostSource=Join-Path $a $hostRel;$native=[IO.File]::ReadAllText($hostSource)
    $rows=[regex]::Matches($native,'new \[\] \{"([a-zA-Z0-9._/-]+)", "([0-9]+)", "([a-f0-9]{64})"\}')
    if($rows.Count -ne 19 -or $native -match 'HomeRuntime271|2026\\.12\\.28\\.2|--home-status'){throw 'Closed durable native source inventory differs.'}
    $resourceArgs=@();$seen=@{}
    foreach($row in $rows){
        $name=$row.Groups[1].Value;$len=[long]$row.Groups[2].Value;$sha=$row.Groups[3].Value
        if($seen.ContainsKey($name) -or $name -match '(?:^|/)\.\.?(/|$)'){throw 'Duplicate or unsafe row.'};$seen[$name]=$true
        $resourceName='CafeCenterOwnerReview.'+$name.Replace('/','.')
        if($name.StartsWith('proof/',[StringComparison]::Ordinal)){
            $p=Join-Path $root ($resourceName+'.fixture');$stream=$old.GetManifestResourceStream($resourceName)
            if(-not $stream){throw 'Exact historical public proof row absent.'}
            try{$out=[IO.File]::Open($p,'CreateNew','Write','None');$files.Add($p);try{$stream.CopyTo($out)}finally{$out.Dispose()}}finally{$stream.Dispose()}
        }elseif($name -ceq $manifestRel){$p=Join-Path $a $name}else{$p=Join-Path $repo $name}
        if((Get-Item -LiteralPath $p).Length -ne $len -or (Get-FileHash -LiteralPath $p).Hash.ToLowerInvariant() -cne $sha){throw 'Resource row bytes mismatch.'}
        $resourceArgs+=@('/resource:'+$p+','+$resourceName)
    }
    $sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','HeldReviewResources.cs','InstalledSelectionPathFence.cs','DurableInstalledSelectionBundleFence.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
    $exe=Join-Path $root 'DurableReviewOnly.exe';$files.Add($exe)
    $csc=Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:exe /platform:x64 "/out:$exe" $hostSource @sources @resourceArgs
    if($LASTEXITCODE){throw 'Native compile failed.'}
    $proof=& $exe --verify-fixed-bundle
    if($LASTEXITCODE -ne 0 -or $proof -cne 'DurableInstalledProofBundleVerifiedReviewOnly'){throw 'Actual native resource validator failed.'}
    $asm=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
    # The actual new exclusive lock fence must accept the already exclusive
    # held leaf, refuse another lock and preserve the canonical leaf ancestry.
    $lockType=$asm.GetType('CafeLauncher.CenterNative.DurableInstalledExclusiveLockIdentity',$true)
    $ap=Join-Path $root 'activity.lock';$other=Join-Path $root 'other.lock'
    foreach($p in $ap,$other){[IO.File]::WriteAllBytes($p,[byte[]]@(1));$files.Add($p)}
    $lf=$lockType::Hold($ap);$la=$null;$lb=$null
    try{
        $la=[IO.FileStream]::new($ap,'Open','ReadWrite','None');$lb=[IO.FileStream]::new($other,'Open','ReadWrite','None')
        if(-not $lf.Matches($la) -or $lf.Matches($lb)){throw 'Actual closed exclusive lock identity rejected or misbound.'}
        $blocked=$false
        try{$swap=[IO.FileStream]::new($ap,'Open','Read','Read');$swap.Dispose()}catch [IO.IOException]{$blocked=$true}
        if(-not $blocked){throw 'Exclusive lock read-sharing unexpectedly allowed.'}
        $la.Dispose();$la=$null
        $lf.Dispose()
        # Path-reuse with a new file identity between captures must refuse.
        $oldPath=Join-Path $root 'old.activity.lock';[IO.File]::Move($ap,$oldPath);$files.Add($oldPath)
        [IO.File]::WriteAllBytes($ap,[byte[]]@(1))
        $replacement=$lockType::Hold($ap)
        try{
            $la=[IO.FileStream]::new($ap,'Open','ReadWrite','None')
            if(-not $replacement.Matches($la) -or $replacement.SameIdentity($lf)){throw 'Replacement existing lock identity accepted.'}
        }finally{$replacement.Dispose()}
    }finally{if($lb){$lb.Dispose()};if($la){$la.Dispose()};$lf.Dispose()}
    $ip=Join-Path $root 'install.lock';[IO.File]::WriteAllBytes($ip,[byte[]]@(1));$files.Add($ip)
    $ifence=$lockType::Hold($ip);$ih=$null
    try{$ih=[IO.FileStream]::new($ip,'Open','Read','None');if(-not $ifence.Matches($ih)){throw 'Read-only existing install lock refused.'}}
    finally{if($ih){$ih.Dispose()};$ifence.Dispose()}
    $hl=Join-Path $root 'linked.lock';$alias=Join-Path $root 'linked.alias'
    [IO.File]::WriteAllBytes($hl,[byte[]]@(1));$files.Add($hl)
    $null=New-Item -ItemType HardLink -Path $alias -Target $hl -ErrorAction Stop;$files.Add($alias)
    $hf=$lockType::Hold($hl);$hh=$null
    try{$hh=[IO.FileStream]::new($hl,'Open','Read','None');if($hf.Matches($hh)){throw 'Aliased lock identity accepted.'}}
    finally{if($hh){$hh.Dispose()};$hf.Dispose()}
    $t=$asm.GetType('CafeLauncher.CenterNative.NativeDurableInstalledCapture',$true)
    $flags=[Reflection.BindingFlags]'Static,NonPublic';$fresh=$t.GetMethod('IsFreshInstalledReceipt',$flags);$failure=$t.GetMethod('IsClosedUnavailableReceipt',$flags)
    $ticks=[DateTime]::UtcNow.Ticks
    function Receipt([string]$Runtime,[string]$Agent,[string]$Controller,[string]$Native,[long]$Observed){
        return ('{"schema":1,"status":"DurableInstalledActiveSelectionProofOnlyV1","runtime":"'+$Runtime+'","agent":"'+$Agent+'","controller":"'+$Controller+'","nativeStatus":"'+$Native+'","observedUtcTicks":'+$Observed+'}')+"`r`n"
    }
    foreach($version in '2026.12.28.4','2026.12.28.5','2027.01.01.1'){
        if(-not $fresh.Invoke($null,@((Receipt $version $version '2026.12.26.6' 'Unknown' $ticks)))){throw 'Actual native dynamic receipt refused.'}
    }
    foreach($bad in @((Receipt '2026.02.30.1' '2026.02.30.1' '2026.12.26.6' 'Unknown' $ticks),(Receipt '2026.12.28.5' '2026.12.28.4' '2026.12.26.6' 'Unknown' $ticks),(Receipt '2026.12.28.5' '2026.12.28.5' '2026.12.26.7' 'Unknown' $ticks),(Receipt '2026.12.28.5' '2026.12.28.5' '2026.12.26.6' 'HomeRuntimeVerified' $ticks),(Receipt '2026.12.28.5' '2026.12.28.5' '2026.12.26.6' 'Unknown' ($ticks-[TimeSpan]::FromSeconds(20).Ticks)))){
        if($fresh.Invoke($null,@($bad))){throw 'Actual native parser accepted false readiness or wrong identity.'}
    }
    $closed='{"schema":1,"status":"DurableInstalledStatusUnavailable","reason":"ActivityBusy"}'+"`r`n"
    if(-not $failure.Invoke($null,@($closed)) -or $failure.Invoke($null,@($closed.Replace('ActivityBusy','RawOpaque'))) -or $failure.Invoke($null,@($closed+'extra'))){throw 'Actual native error parser not closed.'}
    $tok=$null;$err=$null;[void][Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'NativeDurableInstalledAdapter.ps1'),[ref]$tok,[ref]$err)
    if(@($err).Count){throw 'Native adapter parse failed.'}
    'PASS: deterministic durable source, exact 19-file public-proof resource closure, native compile and actual closed dynamic receipt / refusal fixture. No owner capture or admission.'
}finally{
    # Only fresh, explicitly constructed fixture files/directories, no recursive deletion.
    foreach($p in $files){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
    foreach($stem in 'a','b'){
        $base=Join-Path $root $stem
        foreach($rel in @('launcher/control-center/native/NativeDurableInstalledCapture.cs','launcher/control-center/native/durable-installed.review.json')){$p=Join-Path $base $rel;if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
        foreach($rel in 'launcher/control-center/native','launcher/control-center','launcher'){$p=Join-Path $base $rel;if([IO.Directory]::Exists($p)){[IO.Directory]::Delete($p,$false)}}
        if([IO.Directory]::Exists($base)){[IO.Directory]::Delete($base,$false)}
    }
    [IO.Directory]::Delete($root,$false)
}
