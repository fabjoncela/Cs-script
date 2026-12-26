#Requires -Version 5.1
[CmdletBinding()]
param([string]$DisposableProofRoot)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','HeldReviewResources.cs','NativeOwner265Preflight.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
$native=[IO.File]::ReadAllText($sources[-1]);$matches=[regex]::Matches($native,'new \[\] \{"([a-zA-Z0-9._/-]+)", "([0-9]+)", "([a-f0-9]{64})"\}')
if($matches.Count -ne 18){throw 'Exact resource closure count changed.'}
$paths=@{};$sourceArgs=@();$proofArgs=@();$rows=@()
foreach($m in $matches){
    $rel=$m.Groups[1].Value;$len=[int]$m.Groups[2].Value;$sha=$m.Groups[3].Value
    if($paths.ContainsKey($rel) -or $rel -match '(?:^|/)\.\.?(/|$)'){throw 'Duplicate or invalid exact resource identity.'};$paths[$rel]=$true
    $isProof=$rel.StartsWith('proof/',[StringComparison]::Ordinal)
    $base=if($isProof){$DisposableProofRoot}else{$root}
    if(-not $base){continue}
    $path=Join-Path $base $rel
    if((Get-Item -LiteralPath $path).Length -ne $len -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $sha){throw 'Exact build fixture bytes mismatch.'}
    $arg='/resource:'+$path+',CafeCenterOwnerReview.'+$rel.Replace('/','.')
    if($isProof){$proofArgs+=@($arg);$rows+=@($path)}else{$sourceArgs+=@($arg)}
}
$tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'NativeOwner265Adapter.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count -or $sourceArgs.Count -ne 11){throw 'Exact source or parser closure rejected.'}
$out=Join-Path ([IO.Path]::GetTempPath()) ('CafeOwner265Fixture-'+[guid]::NewGuid().ToString('N')+'.exe')
try{
    & $csc /nologo /target:exe /platform:x64 "/out:$out" @sources @sourceArgs
    if($LASTEXITCODE){throw 'Missing-proof host compilation failed.'}
    if((& $out '--verify-owner') -cne 'NativeOwner265RefusedNotActivated' -or $LASTEXITCODE -ne 72){throw 'Missing proofs reached owner state.'}
    $null=& $out '--verify-fixed-bundle';if($LASTEXITCODE -ne 66){throw 'Missing bundle accepted.'}
    foreach($op in @('--activate','--consent','--publish','--review','--fixture-journal-only','--start','--repair')){$null=& $out $op;if($LASTEXITCODE -ne 64){throw 'Unexpected authority route.'}}
    $null=& $out '--verify-owner' 'foreign-path';if($LASTEXITCODE -ne 64){throw 'Caller path accepted.'}
    if($DisposableProofRoot){
        if($proofArgs.Count -ne 7){throw 'Exact proof inventory missing.'}
        # Nonexecuting bundle validation only. Never run --verify-owner in a build fixture.
        & $csc /nologo /target:exe /platform:x64 "/out:$out" @sources @sourceArgs @proofArgs
        if($LASTEXITCODE -or (& $out '--verify-fixed-bundle') -cne 'NativeOwner265BundleVerifiedNotActivated' -or $LASTEXITCODE){throw 'Full exact bundle rejected.'}
        $wrong=@($proofArgs);$wrong[-1]=$wrong[-2].Split(',')[0]+','+$wrong[-1].Split(',')[1]
        & $csc /nologo /target:exe /platform:x64 "/out:$out" @sources @sourceArgs @wrong
        if($LASTEXITCODE){throw 'Wrong-proof fixture compilation failed.'};$null=& $out '--verify-fixed-bundle';if($LASTEXITCODE -ne 66){throw 'Wrong proof bytes reached native host.'}
    }
}finally{if([IO.File]::Exists($out)){[IO.File]::Delete($out)}}
& (Join-Path $root 'launcher/control-center/Test-CafeCenterOwner26_5NativeObservationReview.ps1')
'PASS: fixed native .26.5 source, no operational route, closed proof resources and inert observation refusal.'
# Expected negative native exits above are already asserted. Report success only after all tests pass.
exit 0
