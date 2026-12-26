#Requires -Version 5.1
[CmdletBinding()]
param([string]$DisposableProofRoot)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
# Inspect the actual first script guard; evaluate only its fixed
# actor/attempt comparisons, never execute the hosted preparation/build.
$expectedGuards=@(
    @{Name='GITHUB_ACTOR';Expected='fabjoncela';Bad=@($null,'foreign','FABJONCELA')},
    @{Name='GITHUB_TRIGGERING_ACTOR';Expected='fabjoncela';Bad=@($null,'foreign','FABJONCELA')},
    @{Name='GITHUB_RUN_ATTEMPT';Expected='1';Bad=@($null,'2','01','0')}
)
foreach($file in 'Prepare-NativeOwner266ProofFixture.ps1','Build-NativeOwner266ReadOnly.ps1'){
    $t=$null;$e=$null;$guardAst=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $file),[ref]$t,[ref]$e)
    $first=@($guardAst.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.IfStatementAst]})[0]
    if($e.Count -or -not $first -or $first.Clauses.Count -ne 1 -or $first.Clauses[0].Item2.Extent.Text -cnotmatch "throw 'Exact reviewed hosted-main owner266 build only.'"){throw 'Hosted guard source changed.'}
    $condition=$first.Clauses[0].Item1
    foreach($g in $expectedGuards){
        $fragment='$env:'+$g.Name+" -cne '"+$g.Expected+"'"
        $matches=@($condition.FindAll({param($n) $n -is [Management.Automation.Language.BinaryExpressionAst] -and $n.Extent.Text -ceq $fragment},$true))
        if($matches.Count -ne 1){throw 'Fixed original/triggering owner and attempt guard missing.'}
        # Every comparison must be an OR conjunct of the refusal guard,
        # not a nested expression which could weaken it.
        $node=$matches[0]
        for($parent=$node.Parent;$parent -and $parent -ne $condition;$parent=$parent.Parent){
            if($parent -is [Management.Automation.Language.BinaryExpressionAst] -and $parent.Operator -ne [Management.Automation.Language.TokenKind]::Or){throw 'Unexpected hosted guard composition.'}
        }
        $saved=[Environment]::GetEnvironmentVariable($g.Name,'Process')
        try{
            $probe=[scriptblock]::Create($fragment)
            [Environment]::SetEnvironmentVariable($g.Name,$g.Expected,'Process')
            if(& $probe){throw 'Exact owner/first attempt refused.'}
            foreach($bad in $g.Bad){[Environment]::SetEnvironmentVariable($g.Name,$bad,'Process');if(-not (& $probe)){throw 'Foreign actor or non-first attempt accepted.'}}
        }finally{[Environment]::SetEnvironmentVariable($g.Name,$saved,'Process')}
    }
}
$workflow=Get-Content -LiteralPath (Join-Path $root '.github/workflows/cafe-control-center-native-owner266-preflight-build.yml') -Raw
if($workflow -cnotmatch "github\.actor == 'fabjoncela' && github\.triggering_actor == 'fabjoncela' && github\.run_attempt == '1' && github\.event_name"){throw 'Exact workflow owner/attempt conjunction missing.'}
$csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','HeldReviewResources.cs','NativeOwner266Preflight.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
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
$tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'NativeOwner266Adapter.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count -or $sourceArgs.Count -ne 11){throw 'Exact source or parser closure rejected.'}
$modeFunction=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Test-Owner266ModeText'},$true))
if($modeFunction.Count -ne 1){throw 'Fixed mode gate definition unavailable.'}
. ([scriptblock]::Create($modeFunction[0].Extent.Text))
if(-not(Test-Owner266ModeText '{"Environment":"HomePC","Other":"value"}')){throw 'Exact Home mode refused.'}
foreach($bad in @('{"Environment":"InternetCafe"}','{"Environment":"HomePC","Environment":"HomePC"}','{"environment":"HomePC"}','{"Environment":"HomePC","\u0045nvironment":"HomePC"}','{"Environment":["HomePC"]}','["HomePC"]','{"Environment":"Home\u00adPC"}','{"Environment":"HomePC","nested":{"Environment":"HomePC"}}')){
    if(Test-Owner266ModeText $bad){throw 'Ambiguous or non-Home mode admitted.'}
}

$scratch=Join-Path ([IO.Path]::GetTempPath()) ('CafeOwner266Fixture-'+[guid]::NewGuid().ToString('N'))
$owned=$false;$compiledSha=$null
$out=Join-Path $scratch 'Owner266Fixture.exe'
try{
    $null=New-Item -Path $scratch -ItemType Directory -ErrorAction Stop
    $owned=$true
    if([IO.File]::GetAttributes($scratch) -band [IO.FileAttributes]::ReparsePoint){throw 'Fixture scratch redirected.'}
    & $csc /nologo /target:exe /platform:x64 "/out:$out" @sources @sourceArgs
    if($LASTEXITCODE){throw 'Missing-proof host compilation failed.'}
    $compiledSha=(Get-FileHash -LiteralPath $out).Hash
    if((& $out '--verify-owner') -cne 'NativeOwner266RefusedNotActivated' -or $LASTEXITCODE -ne 72){throw 'Missing proofs reached owner state.'}
    $null=& $out '--verify-fixed-bundle';if($LASTEXITCODE -ne 66){throw 'Missing bundle accepted.'}
    foreach($op in @('--activate','--consent','--publish','--review','--fixture-journal-only','--start','--repair')){$null=& $out $op;if($LASTEXITCODE -ne 64){throw 'Unexpected authority route.'}}
    $null=& $out '--verify-owner' 'foreign-path';if($LASTEXITCODE -ne 64){throw 'Caller path accepted.'}
    if($DisposableProofRoot){
        if($proofArgs.Count -ne 7){throw 'Exact proof inventory missing.'}
        # Nonexecuting bundle validation only. Never run --verify-owner in a build fixture.
        & $csc /nologo /target:exe /platform:x64 "/out:$out" @sources @sourceArgs @proofArgs
        if($LASTEXITCODE){throw 'Full exact bundle compilation failed.'}
        $compiledSha=(Get-FileHash -LiteralPath $out).Hash
        if((& $out '--verify-fixed-bundle') -cne 'NativeOwner266BundleVerifiedNotActivated' -or $LASTEXITCODE){throw 'Full exact bundle rejected.'}
        $wrong=@($proofArgs);$wrong[-1]=$wrong[-2].Split(',')[0]+','+$wrong[-1].Split(',')[1]
        & $csc /nologo /target:exe /platform:x64 "/out:$out" @sources @sourceArgs @wrong
        if($LASTEXITCODE){throw 'Wrong-proof fixture compilation failed.'};$compiledSha=(Get-FileHash -LiteralPath $out).Hash;$null=& $out '--verify-fixed-bundle';if($LASTEXITCODE -ne 66){throw 'Wrong proof bytes reached native host.'}
    }
}finally{
    if($owned -and [IO.Directory]::Exists($scratch) -and -not ([IO.File]::GetAttributes($scratch) -band [IO.FileAttributes]::ReparsePoint)){
        $children=@(Get-ChildItem -LiteralPath $scratch -Force)
        if($children.Count -eq 1 -and $children[0].FullName -ceq $out -and -not $children[0].PSIsContainer -and
           -not ($children[0].Attributes -band [IO.FileAttributes]::ReparsePoint) -and $compiledSha -and
           (Get-FileHash -LiteralPath $out).Hash -ceq $compiledSha){[IO.File]::Delete($out)}
        if(@(Get-ChildItem -LiteralPath $scratch -Force).Count -eq 0){[IO.Directory]::Delete($scratch,$false)}
    }
}
& (Join-Path $root 'launcher/control-center/Test-CafeCenterOwner26_6NativeObservationReview.ps1')
'PASS: fixed native .26.6 source, no operational route, closed proof resources and inert observation refusal.'
# Expected negative native exits above are already asserted. Report success only after all tests pass.
exit 0
