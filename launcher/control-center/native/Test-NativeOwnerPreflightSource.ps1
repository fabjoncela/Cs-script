#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$out=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeCenterOwnerPreflightSource-'+[guid]::NewGuid().ToString('N')+'.exe')
$sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','FixedOwnerReviewHost.cs','HeldReviewResources.cs','NativeOwnerPreflight.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
$adapter=Join-Path $PSScriptRoot 'NativeOwnerPreflightAdapter.ps1'
$tokens=$null;$errors=$null
$null=[Management.Automation.Language.Parser]::ParseFile($adapter,[ref]$tokens,[ref]$errors)
if($errors.Count -or (Get-Item -LiteralPath $adapter).Length -ne 2121 -or (Get-FileHash -LiteralPath $adapter).Hash.ToLowerInvariant() -cne '6f93a438862de927589c4cfd3668b20a5f98f1ef21b2589ca71de837e3967491'){throw 'Exact native adapter pin mismatch.'}
try{
    # No resource proofs supplied: read-only route cannot reach owner state.
    & $csc /nologo /target:exe /platform:x64 /define:CAFE_NATIVE_OWNER_PREFLIGHT "/out:$out" @sources
    if($LASTEXITCODE){throw 'Fixed owner preflight source failed to compile.'}
    if((& $out '--verify-owner') -cne 'NativeOwnerPreflightRefusedNotActivated' -or $LASTEXITCODE -ne 72){throw 'Missing proof reached owner preflight.'}
    if((& $out '--review') -cne 'OwnerReviewDeferredDisarmed' -or $LASTEXITCODE -ne 67){throw 'Review path unexpectedly active.'}
    foreach($op in @('--activate','--fixture-journal-only','--consent','--publish')){$null=& $out $op;if($LASTEXITCODE -ne 64){throw 'Unexpected operation accepted.'}}
    $null=& $out '--verify-owner' 'external-path';if($LASTEXITCODE -ne 64){throw 'Caller path accepted.'}
}finally{if([IO.File]::Exists($out)){[IO.File]::Delete($out)}}
$workflow=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '../../../.github/workflows/cafe-control-center-native-owner-preflight-build.yml'))
if(-not $workflow.Contains("github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main' && github.sha == inputs.approved_source_sha && inputs.confirmation == 'BUILD-OWNER-PREFLIGHT-NO-PUBLISH'") -or
    $workflow -match '(?m)^\s*(contents|actions): write' -or $workflow -match '(?m)^\s*(push|schedule):' -or
    $workflow -notmatch 'cafe-control-center-native-owner-preflight-not-installed-' -or $workflow -match 'cafe-control-center-independent-acceptance-' -or
    $workflow -match '(?m)^\s*environment:'){throw 'Unexpected publication or owner-activation authority.'}
'PASS: exact fixed read-only native source compiles; missing proof, external paths and activation refused; build route is exact main only.'
exit 0
