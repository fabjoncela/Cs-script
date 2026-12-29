#Requires -Version 5.1
param([Parameter(Mandatory)][string]$ControllerProof,[switch]$RetainHostedBuild)
# Source/bundle fixture only. Never run the actual owner operation.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$native=Join-Path $PSScriptRoot 'NativeStarterPreservationObserver.cs'
$rows=[regex]::Matches([IO.File]::ReadAllText($native),'new \[\] \{"([a-zA-Z0-9._/-]+)", "([0-9]+)", "([a-f0-9]{64})"\}')
if($rows.Count -ne 21){throw 'Closed observer resource set missing.'}
if($RetainHostedBuild){
    if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
       $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
       $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-starter-preservation-native-observer-build.yml@refs/heads/main' -or
       $env:CAFE_STARTER_OBSERVER_BUILD -cne 'BUILD-STARTER-PREFLIGHT-NO-PUBLISH' -or $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE -or
       (git -C $repo rev-parse HEAD) -cne $env:APPROVED_SOURCE -or @(git -C $repo status --porcelain).Count -or $ControllerProof -ine (Join-Path $env:RUNNER_TEMP 'CafeStarterObserverExactInputs\controller266\controller-proof.jsonl')){throw 'Exact reviewed hosted-main Starter observer build only.'}
}
# Execute the exact adapter's pure control sequence only, never its script
# top-level operation or actual owner UI/network. Check owner prompt ordering.
$adapter=Join-Path $PSScriptRoot 'NativeStarterPreservationAdapter.ps1';$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($adapter,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Adapter parse failed.'}
$fn=@($ast.FindAll({param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -ceq 'Invoke-StarterPreservationObservationSequence'},$false))
if($fn.Count -ne 1){throw 'Exact adapter control sequence missing.'}
. ([scriptblock]::Create($fn[0].Extent.Text))
function Assert-Sequence($First,$Final,$Approve,[string]$Status,[string]$Order){
    $seen=[Collections.Generic.List[string]]::new()
    $observe={param($b,$read) if($read){$seen.Add('final');return $Final};$seen.Add('local');return $First}.GetNewClosure()
    $confirm={$seen.Add('consent');return $Approve}.GetNewClosure()
    $actual=Invoke-StarterPreservationObservationSequence 'disposable fixture' $observe $confirm
    if($actual -cne $Status -or ($seen -join ',') -cne $Order){throw 'Adapter consent/order category mismatch.'}
}
Assert-Sequence 'LocalNativeEvidenceVerifiedNoAuthority' 'StarterPreservationPreflightOnly' $true 'StarterPreservationPreflightOnly' 'local,consent,final'
Assert-Sequence 'LocalNativeEvidenceVerifiedNoAuthority' 'StarterPreservationPreflightOnly' $false 'StarterPreservationDeferredNoAuthority' 'local,consent'
Assert-Sequence 'NativeEvidenceUnavailableNoAuthority' 'StarterPreservationPreflightOnly' $true 'StarterPreservationDeferredNoAuthority' 'local'
Assert-Sequence 'LocalNativeEvidenceVerifiedNoAuthority' 'NativeEvidenceUnavailableNoAuthority' $true 'StarterPreservationDeferredNoAuthority' 'local,consent,final'
Assert-Sequence 'LocalNativeEvidenceVerifiedNoAuthority' 'StarterPreservationPreflightOnly' 'yes' 'StarterPreservationDeferredNoAuthority' 'local,consent'
$resources=@();$leases=[Collections.Generic.List[IO.FileStream]]::new();$temp=Join-Path ([IO.Path]::GetTempPath()) ('CafeStarterNativeObserverFixture-'+[guid]::NewGuid().ToString('N'));$cleanup=$false
try{
    [void][IO.Directory]::CreateDirectory($temp)
    foreach($row in $rows){
        $rel=$row.Groups[1].Value
        $p=if($rel -ceq 'proof/HomeController266/controller-proof.jsonl'){$ControllerProof}else{Join-Path $repo $rel}
        $f=[IO.FileStream]::new($p,'Open','Read','Read');$leases.Add($f)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose();$f.Position=0}
        if($f.Length -ne [long]$row.Groups[2].Value -or $digest -cne $row.Groups[3].Value){throw "Exact resource mismatch: $rel"}
        $resources+=@('/resource:'+$p+',CafeCenterOwnerReview.'+$rel.Replace('/','.'))
    }
    $shared=Join-Path $repo 'launcher/control-center/native'
    $sources=@((Join-Path $shared 'FirstAdoptionPlan.cs'),(Join-Path $shared 'ReviewResourceClosure.cs'),(Join-Path $shared 'HeldReviewResources.cs'),$native)
    foreach($p in $sources){$leases.Add([IO.FileStream]::new($p,'Open','Read','Read'))}
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $exe=Join-Path $temp 'ExactFixture.exe';$bad=Join-Path $temp 'MissingFixture.exe'
    & $csc /nologo /target:exe /platform:x64 "/out:$exe" @sources @resources
    if($LASTEXITCODE){throw 'Native exact source compile failed.'}
    if((& $exe '--verify-fixed-bundle') -cne 'StarterPreservationBundleVerifiedNoAuthority' -or $LASTEXITCODE){throw 'Exact bundle read failed.'}
    foreach($arg in @('--stage','--activate','--restore','--install','--verify-owner')){& $exe $arg;if($LASTEXITCODE -ne 64){throw 'Non-observer command admitted.'}}
    & $exe '--verify-fixed-bundle' 'extra';if($LASTEXITCODE -ne 64){throw 'Extra args admitted.'}
    $short=@($resources|Select-Object -First 20)
    & $csc /nologo /target:exe /platform:x64 "/out:$bad" @sources @short
    if($LASTEXITCODE){throw 'Missing-proof fixture compilation failed.'}
    & $bad '--verify-fixed-bundle';if($LASTEXITCODE -ne 66){throw 'Missing proof resource admitted.'}
    # The intentional refusal above leaves its nonzero native exit status.
    # Recheck the actual complete candidate after negatives, never reset or
    # mask that status; a successful native check must genuinely return zero.
    if((& $exe '--verify-fixed-bundle') -cne 'StarterPreservationBundleVerifiedNoAuthority' -or $LASTEXITCODE){throw 'Final exact bundle read failed.'}
    # The exact source fixture compile is the sole retained host build. It
    # remains inert; no second compilation of unreviewed bytes.
    if($RetainHostedBuild){
        $out=Join-Path $env:RUNNER_TEMP 'CafeStarterPreservationNativeObserver';if(Test-Path -LiteralPath $out){throw 'Build output already exists.'}
        [void][IO.Directory]::CreateDirectory($out);$hostExe=Join-Path $out 'CafeStarterPreservationNativeObserver.exe'
        $sourceHash=(Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant();[IO.File]::Copy($exe,$hostExe,$false)
        if((Get-Item -LiteralPath $hostExe).Length -lt 1 -or (Get-Item -LiteralPath $hostExe).Length -gt 4MB -or (Get-FileHash -LiteralPath $hostExe).Hash.ToLowerInvariant() -cne $sourceHash -or @(Get-ChildItem -LiteralPath $out -Force).Count -ne 1){throw 'Retained host differs from exact fixture build.'}
        [IO.File]::AppendAllText($env:GITHUB_OUTPUT,('sha256='+$sourceHash+[char]10),[Text.UTF8Encoding]::new($false))
    }
    # Never invoke --verify-starter-preservation on either fixture.
    $cleanup=$true
    'PASS: exact native observer closed bundle, historical proof input, forbidden commands/extra args/missing-proof refusal; no actual owner operation.'
}finally{
    foreach($f in $leases){$f.Dispose()}
    if($cleanup){[IO.File]::Delete($exe);[IO.File]::Delete($bad);[IO.Directory]::Delete($temp,$false)}
}
