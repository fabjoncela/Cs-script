#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-control-center-durable-status-build.yml@refs/heads/main' -or
   $env:CAFE_CENTER_NATIVE_PREFLIGHT_BUILD -cne 'BUILD-DURABLE-INSTALLED-STATUS-NO-INSTALL' -or
   $env:APPROVED_SOURCE -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:APPROVED_SOURCE -or (git rev-parse HEAD) -cne $env:APPROVED_SOURCE -or
   @(git status --porcelain).Count){throw 'Exact reviewed hosted-main durable installed-status build only.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$generated=Join-Path $env:RUNNER_TEMP 'CafeCenterDurableInstalledGenerated'
$regenerated=Join-Path $env:RUNNER_TEMP 'CafeCenterDurableInstalledRegenerated'
# Independently regenerate exact reviewed closure.
& python -B (Join-Path $PSScriptRoot 'durable_installed_plan.py') --repo $repo --output $regenerated
if($LASTEXITCODE){throw 'Durable source regeneration rejected.'}
$generatedNames=@('launcher/control-center/native/NativeDurableInstalledCapture.cs','launcher/control-center/native/durable-installed.review.json')
foreach($name in $generatedNames){
    $a=Join-Path $generated $name;$b=Join-Path $regenerated $name
    if((Get-Item -LiteralPath $a).Length -ne (Get-Item -LiteralPath $b).Length -or (Get-FileHash -LiteralPath $a).Hash -cne (Get-FileHash -LiteralPath $b).Hash){throw 'Prepared and independently regenerated durable source differs.'}
}
$plan=Get-Content -LiteralPath (Join-Path $regenerated 'launcher/control-center/native/durable-installed.review.json') -Raw|ConvertFrom-Json
$inputs=Join-Path $env:RUNNER_TEMP 'CafeCenterExactHostedInputs'
$trust=Join-Path $inputs 'trust';$verifier=Join-Path $trust 'gh.exe';$root=Join-Path $trust 'trusted-root.jsonl'
$verifierPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';$rootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$leases=[Collections.Generic.List[IO.FileStream]]::new()
function Hold-Exact([string]$Path,[long]$Length,[string]$Hash){
    if([IO.Path]::GetFullPath($Path) -ine $Path -or [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -ne 'Fixed'){throw 'Unsafe exact build input path.'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $attrs=[IO.File]::GetAttributes($p)
        if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or [bool]($attrs -band [IO.FileAttributes]::Directory) -ne ($p -ine $Path)){throw 'Redirected build input.'}
    }
    $f=[IO.FileStream]::new($Path,'Open','Read','Read');$leases.Add($f)
    if($f.Length -ne $Length){throw 'Exact build input length differs.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($sha.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose();$f.Position=0}
    if($digest -cne $Hash){throw 'Exact build input digest differs.'}
}
function Verify-Subject([string]$Asset,[string]$Proof,[string]$Workflow,[string]$Tag,[string]$Source){
    & $verifier attestation verify $Asset --bundle $Proof --custom-trusted-root $root --repo 'fabjoncela/Cs-script' --signer-workflow ('fabjoncela/Cs-script/'+$Workflow) --signer-digest $Source --source-ref ('refs/tags/'+$Tag) --source-digest $Source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com
    if($LASTEXITCODE -ne 0){throw 'Exact offline build proof rejected.'}
}
try{
    Hold-Exact $verifier 42445624 $verifierPin;Hold-Exact $root 39441 $rootPin
    $sig=Get-AuthenticodeSignature -LiteralPath $verifier
    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent verifier Windows signature rejected.'}
    # Original selected same-byte proof lineage is unchanged.
    $specs=@(
        @{dir='home17';dest='Home17';payload='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103';payloadBytes=35872;proof='f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa';proofBytes=11989;workflow='.github/workflows/cafe-managed-github-release.yml';tag='cafe-github-home-v2026.12.24.17';source='e1b31205b7c4f3648d8d0b21d524a42f2368a692'},
        @{dir='home19';dest='Home19';payload='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';payloadBytes=89357;proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db';proofBytes=11828;workflow='.github/workflows/cafe-managed-github-release.yml';tag='cafe-github-home-v2026.12.24.19';source='a3323f66df81db23c45a3857ba7a2725e009bb72'},
        @{dir='independent20';dest='Independent20';payload='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';payloadBytes=89357;proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d';proofBytes=12402;workflow='.github/workflows/cafe-control-center-github-release-review.yml';tag='cafe-github-control-center-v2026.12.24.20';source='0795b7cd9282787942d2544cf980adb0000d6f00'}
    )
    $proofRoot=Join-Path $inputs 'proof'
    if(Test-Path -LiteralPath $proofRoot){throw 'Proof resource staging already exists.'}
    $null=[IO.Directory]::CreateDirectory($proofRoot)
    foreach($s in $specs){
        $dir=Join-Path $inputs $s.dir;$asset=Join-Path $dir 'CafeControlCenter.ps1';$proof=Join-Path $dir 'control-center-proof.jsonl'
        Hold-Exact $asset $s.payloadBytes $s.payload;Hold-Exact $proof $s.proofBytes $s.proof
        Verify-Subject $asset $proof $s.workflow $s.tag $s.source
        $dest=Join-Path $proofRoot $s.dest;$null=[IO.Directory]::CreateDirectory($dest)
        [IO.File]::Copy($proof,(Join-Path $dest 'control-center-proof.jsonl'),$false)
    }
    if($plan.capability -ceq 'DurableInstalledActiveSelectionProofOnlyV1'){
        $pin=$plan.selectedCompanion
        $dir=Join-Path $inputs 'selected-status-only';$asset=Join-Path $dir 'CafeControlCenter.ps1';$proof=Join-Path $dir 'control-center-proof.jsonl'
        Hold-Exact $asset $pin.companionBytes $pin.companionSha256;Hold-Exact $proof $pin.proofBytes $pin.proofSha256
        Verify-Subject $asset $proof '.github/workflows/cafe-managed-github-release.yml' ('cafe-github-home-v'+$pin.version) $pin.sourceSha
        $dest=Join-Path $proofRoot 'SelectedStatusOnly';$null=[IO.Directory]::CreateDirectory($dest)
        [IO.File]::Copy($proof,(Join-Path $dest 'control-center-proof.jsonl'),$false)
    }
    $controller=Join-Path $inputs 'controller266\CafeManagedUpdateHost.exe';$controllerProof=Join-Path $inputs 'controller266\controller-proof.jsonl'
    Hold-Exact $controller 1005568 '93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894'
    Hold-Exact $controllerProof 11683 '2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1'
    Verify-Subject $controller $controllerProof '.github/workflows/cafe-managed-github-release.yml' 'cafe-github-home-v2026.12.26.6' '555e0cb0227683f16892f19279eb5c94f964e2f0'
    # Reflection-only metadata, never load controller for execution.
    $assembly=[Reflection.Assembly]::ReflectionOnlyLoad([IO.File]::ReadAllBytes($controller))
    $names=[string[]]$assembly.GetManifestResourceNames();[Array]::Sort($names,[StringComparer]::Ordinal)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$inventory=[BitConverter]::ToString($sha.ComputeHash([Text.UTF8Encoding]::new($false).GetBytes(($names -join [char]10)+[char]10))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($names.Count -ne 41 -or $inventory -cne '782ff8488096a288de4ccdaf4135ab2a235254200120ef72e842793e6e8cfd25' -or $names -cnotcontains 'CafeHomeController.Maintenance.v2'){throw 'Exact Legacy41 inventory rejected.'}
    $tree=$assembly.GetType('CafeLauncher.HomeController.HomeStatusProcessTree',$true);$flags=[Reflection.BindingFlags]'Static,Public,NonPublic'
    foreach($name in 'TryEnter','CreateJobObject','SetInformationJobObject','AssignProcessToJobObject','GetCurrentProcess'){if(-not $tree.GetMethod($name,$flags)){throw 'Native containment metadata missing.'}}
    if([int]$tree.GetField('KillOnClose',$flags).GetRawConstantValue() -ne 0x2000){throw 'Native containment limit differs.'}
    $dest=Join-Path $proofRoot 'HomeController266';$null=[IO.Directory]::CreateDirectory($dest);[IO.File]::Copy($controllerProof,(Join-Path $dest 'controller-proof.jsonl'),$false)

    $hostRel='launcher/control-center/native/NativeDurableInstalledCapture.cs'
    $hostSource=Join-Path $regenerated $hostRel
    $sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','HeldReviewResources.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
    $sources+=@($hostSource)
    $sources+=@((Join-Path $PSScriptRoot 'InstalledSelectionPathFence.cs'),(Join-Path $PSScriptRoot 'DurableInstalledSelectionBundleFence.cs'))
    $native=[IO.File]::ReadAllText($hostSource);$rows=[regex]::Matches($native,'new \[\] \{"([a-zA-Z0-9._/-]+)", "([0-9]+)", "([a-f0-9]{64})"\}')
    $expectedRows=19
    if($rows.Count -ne $expectedRows){throw 'Generated fixed source closure differs.'}
    $resourceArgs=@();$seen=@{}
    foreach($row in $rows){
        $rel=$row.Groups[1].Value;if($seen.ContainsKey($rel) -or $rel -match '(?:^|/)\.\.?(/|$)'){throw 'Invalid exact resource identity.'};$seen[$rel]=$true
        $base=if($rel.StartsWith('proof/',[StringComparison]::Ordinal)){$inputs}elseif($rel -cin $generatedNames){$regenerated}else{$repo}
        $p=Join-Path $base $rel;Hold-Exact $p ([long]$row.Groups[2].Value) $row.Groups[3].Value
        $resourceArgs+=@('/resource:'+$p+',CafeCenterOwnerReview.'+$rel.Replace('/','.'))
    }
    foreach($p in $sources){$leases.Add([IO.FileStream]::new($p,'Open','Read','Read'))}
    $out=Join-Path $env:RUNNER_TEMP 'CafeCenterDurableInstalledBuild'
    if(Test-Path -LiteralPath $out){throw 'Build output exists.'};$null=[IO.Directory]::CreateDirectory($out)
    $exe=Join-Path $out 'CafeControlCenterDurableInstalledProof.exe'
    $csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:exe /platform:x64 "/out:$exe" @sources @resourceArgs
    if($LASTEXITCODE -or (& $exe '--verify-fixed-bundle') -cne 'DurableInstalledProofBundleVerifiedReviewOnly' -or $LASTEXITCODE){throw 'Final exact installed-proof bundle rejected.'}
    # Do not invoke complete --verify-installed on a hosted or actual user.
    if((Get-Item -LiteralPath $exe).Length -lt 1 -or (Get-Item -LiteralPath $exe).Length -gt 4MB -or @(Get-ChildItem -LiteralPath $out -Force).Count -ne 1){throw 'Unexpected build-only output.'}
    $manifestPath=Join-Path $out 'durable-installed.review.json'
    [IO.File]::Copy((Join-Path $regenerated 'launcher/control-center/native/durable-installed.review.json'),$manifestPath,$false)
    $manifestHash=(Get-FileHash -LiteralPath $manifestPath).Hash.ToLowerInvariant()
    [IO.File]::AppendAllText($env:GITHUB_OUTPUT,('sha256='+(Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant()+[char]10+'manifest_sha256='+$manifestHash+[char]10),[Text.UTF8Encoding]::new($false))
    'PASS: exact historical and selected Center proofs, retained Controller proof/closure verified; durable host build only; no runtime pin or owner execution.'
}finally{foreach($f in $leases){$f.Dispose()}}
