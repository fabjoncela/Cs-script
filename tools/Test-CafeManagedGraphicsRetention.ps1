#Requires -Version 5.1
# Native disposable fixture: no graphics action, no network, no user files.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
$area=Join-Path ([IO.Path]::GetTempPath()) ('CafeGraphicsRetentionFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($area)
$jobs=@()
try{
    $raw=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
    $at=$raw.IndexOf("# POWERSHELL_GUI`r`n");if($at -lt 0){throw 'Launcher marker missing.'}
    $ast=[Management.Automation.Language.Parser]::ParseInput($raw.Substring($at+18),[ref]$null,[ref]$null)
    $defs=@{}
    foreach($name in @('Get-GitBlobSha','Assert-CafeSetupAssetPath','Test-CafeGraphicsManaged','Get-CafeVerifiedGraphicsModulePath','Invoke-CafeGraphicsPresetCore')){
        $d=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        if(-not $d){throw ('Missing '+$name)}
        $defs[$name]=$d.Extent.Text
    }
    . ([scriptblock]::Create($defs['Get-GitBlobSha']))
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $currentCommit='b0cc06a2ed4ef7421437b1413bd1a4c414a1a912'
    $currentPin='4119dd3ef19f5964925a7085c4f819ffc105251d'
    $current=$utf8.GetBytes((([IO.File]::ReadAllText((Join-Path $repo 'graphics/ApplyGraphics.ps1'))) -replace "\r\n","`n"))
    if((Get-GitBlobSha $current) -cne $currentPin){throw 'Exact current graphics artifact changed.'}
    if($defs['Get-CafeVerifiedGraphicsModulePath'] -notmatch [regex]::Escape($currentCommit) -or
       $defs['Invoke-CafeGraphicsPresetCore'] -notmatch '\. \(Get-CafeVerifiedGraphicsModulePath -ForExecution\)'){throw 'Immutable acquisition/exact execution route missing.'}
    # Local historical object, if available. No fetching, no code execution.
    $previousCommit='8064cffece4765deaa087ae24f10f4b889cf6ae5'
    $previousPin='2c1839f936ec408ac7cd83246cf5511a472cddd6'
    $previous=$null
    $shallow=& git -C $repo rev-parse --is-shallow-repository
    if($LASTEXITCODE -or $shallow -cnotin @('true','false')){throw 'Repository depth unavailable.'}
    if($shallow -ceq 'false'){
        $archive=Join-Path $area 'prior.zip'
        & git -C $repo archive --format=zip ('--output='+$archive) $previousCommit -- graphics/ApplyGraphics.ps1
        if($LASTEXITCODE){throw 'Historical archive failed.'}
        Expand-Archive -LiteralPath $archive -DestinationPath (Join-Path $area 'prior')
        $previous=$utf8.GetBytes((([IO.File]::ReadAllText((Join-Path $area 'prior\graphics\ApplyGraphics.ps1'))) -replace "\r\n","`n"))
        if((Get-GitBlobSha $previous) -cne $previousPin){throw 'Historical exact helper mismatch.'}
        'Historical exact second helper blob verified from local Git object.'
    }else{
        $previous=$utf8.GetBytes('# inert second generation fixture')
        $previousPin=Get-GitBlobSha $previous;$previousCommit='a'*40
        'Shallow clone: second helper is inert synthetic fixture, not historical proof.'
    }
    $root=Join-Path $area 'profile';$slot=Join-Path $area 'slot'
    $null=[IO.Directory]::CreateDirectory((Join-Path $root 'CafeLauncher'));$null=[IO.Directory]::CreateDirectory($slot)
    $shared=Join-Path $root 'CafeLauncher\graphics-module.ps1'
    [IO.File]::WriteAllBytes($shared,$previous)
    $oldLoader=$defs['Get-CafeVerifiedGraphicsModulePath'].Replace($currentPin,$previousPin).Replace($currentCommit,$previousCommit)
    $worker={
        param($root,$slot,$defs,$loader,$pin,$commit,$asset,$offline,$lane,$heldCache=$null,[switch]$SeedExact)
        $ErrorActionPreference='Stop'
        $env:LOCALAPPDATA=$root;$env:CAFE_SCRIPT=Join-Path $slot 'cafe.bat'
        $env:CAFE_MANAGED_LAUNCH=$null;$env:CAFE_SHARED_VERIFIED_PAYLOAD=$null;$env:CAFE_HOME_MANAGED_VERSION=$null
        if($lane -ceq 'Core'){$env:CAFE_MANAGED_LAUNCH='1'}else{$env:CAFE_HOME_MANAGED_VERSION='2026.12.24.18'}
        foreach($n in @('Get-GitBlobSha','Assert-CafeSetupAssetPath','Test-CafeGraphicsManaged')){. ([scriptblock]::Create([string]$defs[$n]))}
        . ([scriptblock]::Create($loader))
        # Only owner identity seam and network are mocked. Actual path
        # guards, locks, hashes, atomic replacement, AST are unchanged.
        $releaseCache=@{Held=$heldCache;Task=$null}
        function Get-CafeGraphicsOwnerPath {
            if($lane -ceq 'WrongOwner'){return (Join-Path $root 'other')}
            if($releaseCache.Held -and -not $releaseCache.Task){$releaseCache.Task=[CafeGraphicsCacheLockFixture]::Release($releaseCache.Held)}
            return $root
        }
        $script:fetch=0
        function Get-CafeHttpBytes($Uri,$Max){
            if($Uri -cne ('https://raw.githubusercontent.com/fabjoncela/Cs-script/'+$commit+'/graphics/ApplyGraphics.ps1') -or $Max -ne 1MB){throw 'Unexpected fixture request.'}
            $script:fetch++
            if($offline){throw 'Fixture offline.'}
            Start-Sleep -Milliseconds 150
            if($SeedExact){
                $seed=Join-Path $root ('CafeLauncher\graphics-module-'+$pin+'.ps1')
                [IO.File]::WriteAllBytes($seed,[byte[]]$asset)
                [IO.File]::SetLastWriteTimeUtc($seed,[DateTime]::new(2020,1,1,0,0,0,[DateTimeKind]::Utc))
            }
            return @{Bytes=[byte[]]$asset}
        }
        function Invoke-WebRequest {throw 'Managed graphics used mutable public route.'}
        $path=Get-CafeVerifiedGraphicsModulePath
        $initial=$script:fetch
        $code=Get-CafeVerifiedGraphicsModulePath -ForExecution
        if($releaseCache.Task){$null=$releaseCache.Task.GetAwaiter().GetResult()}
        if($path -ine (Join-Path $root ('CafeLauncher\graphics-module-'+$pin+'.ps1')) -or $code -isnot [scriptblock] -or
           (Get-GitBlobSha ([Text.UTF8Encoding]::new($false,$true).GetBytes($code.ToString()))) -cne $pin){throw 'Exact digest slot/held execution mismatch.'}
        [pscustomobject]@{Lane=$lane;Path=$path;InitialFetches=$initial;Fetches=$script:fetch;Code=$code.ToString()}
    }
    # Parallel actual PowerShell workers with different runtime generations.
    $jobs+=Start-Job -ScriptBlock $worker -ArgumentList @($root,$slot,$defs,$oldLoader,$previousPin,$previousCommit,$previous,$true,'Home')
    $jobs+=Start-Job -ScriptBlock $worker -ArgumentList @($root,$slot,$defs,$defs['Get-CafeVerifiedGraphicsModulePath'],$currentPin,$currentCommit,$current,$false,'Core')
    $jobs+=Start-Job -ScriptBlock $worker -ArgumentList @($root,$slot,$defs,$defs['Get-CafeVerifiedGraphicsModulePath'],$currentPin,$currentCommit,$current,$false,'Core')
    if(@(Wait-Job -Job $jobs -Timeout 30|Where-Object State -eq 'Completed').Count -ne 3){throw 'Concurrent fixture worker timeout/failure.'}
    $result=@($jobs|Receive-Job -ErrorAction Stop)
    $sharedExact=(Get-GitBlobSha ([IO.File]::ReadAllBytes($shared))) -ceq $previousPin
    $tooMany=@($result|Where-Object Fetches -gt 1).Count
    if($result.Count -ne 3 -or $tooMany -or -not $sharedExact){
        throw ('Concurrent cache or warm-up changed: Results={0} ExcessFetchWorkers={1} Fetches={2} SharedExact={3}' -f $result.Count,$tooMany,(@($result|ForEach-Object {('{0}:{1}/{2}' -f $_.Lane,[int]$_.InitialFetches,[int]$_.Fetches)}) -join ','),$sharedExact)
    }
    # An exact managed cache can temporarily be unavailable while Windows
    # opens it for an atomic replacement. Exercise actual sharing violation
    # and release, with exact bytes, not a mocked file read or network.
    if(-not ('CafeGraphicsCacheLockFixture' -as [type])){Add-Type -TypeDefinition 'using System.IO; using System.Threading.Tasks; public static class CafeGraphicsCacheLockFixture { public static Task Release(FileStream f) { return Task.Run(async () => { await Task.Delay(100); f.Dispose(); }); } }'}
    $currentPath=Join-Path $root ('CafeLauncher\graphics-module-'+$currentPin+'.ps1')
    $exclusive=[IO.FileStream]::new($currentPath,'Open','Read','None')
    try{
        $during=& $worker $root $slot $defs $defs['Get-CafeVerifiedGraphicsModulePath'] $currentPin $currentCommit $current $false Core $exclusive
        if($during.Fetches -ne 0){throw ('Verified cache temporarily locked triggered redundant fetch: Fetches={0}' -f $during.Fetches)}
    }finally{$exclusive.Dispose()}
    # Another same-pin writer can finish during our cold download. A fresh
    # exact re-read must retain that cache instead of replacing it again.
    [IO.File]::Delete($currentPath)
    $seeded=& $worker $root $slot $defs $defs['Get-CafeVerifiedGraphicsModulePath'] $currentPin $currentCommit $current $false Core -SeedExact
    if($seeded.Fetches -ne 1 -or [IO.File]::GetLastWriteTimeUtc($currentPath) -ne [DateTime]::new(2020,1,1,0,0,0,[DateTimeKind]::Utc)){
        throw 'Concurrent exact same-pin cache was unnecessarily replaced.'
    }
    # Current public warm-up replaces shared filename; retained old runtime
    # still works offline from its independent digest-scoped exact bytes.
    [IO.File]::WriteAllBytes($shared,$current)
    $old=& $worker $root $slot $defs $oldLoader $previousPin $previousCommit $previous $true Home
    if($old.Fetches -ne 0){throw 'Retained old rollback performed network read.'}
    $ownerRefused=$false
    try{$null=& $worker $root $slot $defs $oldLoader $previousPin $previousCommit $previous $true WrongOwner}catch{if($_.Exception.Message -eq 'Graphics owner path changed.'){$ownerRefused=$true}else{throw}}
    if(-not $ownerRefused){throw 'Changed owner cache path accepted.'}
    # A path mutation after return cannot change already parsed exact bytes.
    [IO.File]::WriteAllText($old.Path,'# inert tamper')
    if((Get-GitBlobSha ($utf8.GetBytes($old.Code))) -cne $previousPin){throw 'Held proof mutated with cache.'}
    $refused=$false
    try{$null=& $worker $root $slot $defs $oldLoader $previousPin $previousCommit $previous $true Home}catch{if($_.Exception.Message -eq 'Fixture offline.'){$refused=$true}else{throw}}
    if(-not $refused){throw 'Tampered old cache accepted offline.'}
    $repaired=& $worker $root $slot $defs $oldLoader $previousPin $previousCommit $previous $false Home
    if($repaired.Fetches -ne 1 -or (Get-GitBlobSha ([IO.File]::ReadAllBytes($repaired.Path))) -cne $previousPin){throw 'Exact immutable repair failed.'}
    'PASS: isolated Core/Home parallel current+previous digest cache, shared warm-up preservation, offline rollback, tampered bytes refusal/immutable repair, exact parsed execution bytes. No live graphics or network.'
}finally{
    foreach($j in $jobs){Remove-Job -Job $j -Force -ErrorAction SilentlyContinue}
    $full=[IO.Path]::GetFullPath($area);$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeGraphicsRetentionFixture-[a-f0-9]{32}\z'){[IO.Directory]::Delete($full,$true)}
}
