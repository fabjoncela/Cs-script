#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'pull_request' -or $env:CAFE_CONTROLLER_DUAL_PROOF_REVIEW -cne 'READONLY-NATIVE-266-274' -or -not $env:GH_TOKEN){throw 'Hosted read-only review only.'}
$repo='fabjoncela/Cs-script';$workflow='.github/workflows/cafe-managed-github-release.yml';$artifactName='cafe-github-home-controller-not-activated'
$specs=@(
    @{Which='266';Tag='cafe-github-home-v2026.12.26.6';Source='555e0cb0227683f16892f19279eb5c94f964e2f0';Annotation='';Run=51978252869;Artifact=17924325385;ArchiveLength=228022;ArchiveHash='f51b3e58d755fd68a4bb45d61900f368bfb8fb765dc2afef2ec270661ccf0951';ExeLength=1005568;ExeHash='93de6e284b72ee3408f48f8bd6f4da2307a0202f936b3f3a22d974108238d894';ProofLength=11683;ProofHash='2722d3046e5923d9e67416b72df392c14c9512dea2ea185e6c140a79ca2813c1'},
    @{Which='274';Tag='cafe-github-home-v2026.12.27.4';Source='07d9f528f5ab384edcfeda5dc78a70c07ceaf9f5';Annotation='31983eda157c4c97f4ef44d76cce5e46fd93d8e1';Run=52159865318;Artifact=17996670839;ArchiveLength=230790;ArchiveHash='756d198435760b182f570616b5c2876f6127253d719f3a23e88d136f4f280654';ExeLength=1016832;ExeHash='af1a590c1f7094b3dcc4a88a63548578d91d9f687174d7150c3129a81f745c11';ProofLength=12012;ProofHash='be6a6a833997f604238a7adc09c29828b77d389f2e260d26cb1299a9870afc09'}
)
$root=Join-Path $env:RUNNER_TEMP ('CafeControllerDualProof-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $root){throw 'Unexpected scratch already exists.'}
$null=New-Item -ItemType Directory -Path $root
if([IO.File]::GetAttributes($root) -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected scratch.'}
$gh=(Get-Command gh.exe -CommandType Application | Select-Object -First 1).Source
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
$native=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$held=[Collections.Generic.List[IO.FileStream]]::new()
function Read-Api([string]$Endpoint){
    $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
    if($LASTEXITCODE){throw 'Exact read-only GitHub metadata unavailable.'}
    $json|ConvertFrom-Json
}
function Hold-Exact([string]$Path,[long]$Length,[string]$Digest){
    $item=Get-Item -LiteralPath $Path
    if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unsafe exact proof file.'}
    $stream=[IO.FileStream]::new($Path,'Open','Read','Read');$held.Add($stream)
    if($stream.Length -ne $Length){throw 'Exact proof size differs.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$got=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose();$stream.Position=0}
    if($got -cne $Digest){throw 'Exact proof digest differs.'}
}
try{
    $trust=Join-Path $root 'trust';$null=New-Item -ItemType Directory -Path $trust
    $known=@{'gh.exe'=@('0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab',42445624);'trusted-root.jsonl'=@('5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940',39441)}
    foreach($name in $known.Keys){
        $path=Join-Path $trust $name
        & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $known[$name][1] --output $path "https://github.com/$repo/releases/download/cafe-managed-setup-v2026.12.19.15/$name"
        if($LASTEXITCODE){throw 'Independent public verifier/root download rejected.'}
        Hold-Exact $path $known[$name][1] $known[$name][0]
    }
    $verifier=Join-Path $trust 'gh.exe';$trustedRoot=Join-Path $trust 'trusted-root.jsonl'
    $sig=Get-AuthenticodeSignature -LiteralPath $verifier
    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent Windows verifier signature rejected.'}
    # Exact current and previous immutable runtime artifacts. No Latest,
    # self-report, installed state or synthetic cryptographic proof.
    $runtimeRoot=Join-Path $root 'runtime';$null=[IO.Directory]::CreateDirectory($runtimeRoot)
    foreach($r in @(
        @{Version='2026.12.27.4';Source='07d9f528f5ab384edcfeda5dc78a70c07ceaf9f5';Annotation='31983eda157c4c97f4ef44d76cce5e46fd93d8e1';Release=499954128;Ids=@(954176143,954176141,954176140);Sizes=@(382,316278,11898);Hashes=@('481d8a831af658775eda3694d72323c6b5d59291d0db645f545809579b7b1d74','725ffe82430ff6b19b2f6b6ceabb7eb86dc9fb6e83f06380b49913eacc994398','93e28f71684831e2598d16a03d860ee8382c5b63bb276d789c8c228cf8f63276')},
        @{Version='2026.12.28.2';Source='b32b7c1bc2d9e2c480c648de003afd355829b31d';Annotation='';Release=500954393;Ids=@(958805548,958805551,958805545);Sizes=@(382,317182,12023);Hashes=@('01803221a58110cfb64bdd780ae75d16b8a38ff3ad23c03ba97556eb74d5d481','c0a0c1b468e426d78cf31eefb1e14f50fb549c83199fb0d903e8624f6db9a3f0','208197205c3b3b27b61509ffe6be0a4f47aca8c52ba69143b92f750b5a8eef00')})){
        $name='cafe-github-home-v'+$r.Version
        $release=Read-Api "releases/tags/$name";$ref=Read-Api "git/ref/tags/$name"
        if($release.id -ne $r.Release -or $release.tag_name -cne $name -or $release.immutable -isnot [bool] -or -not $release.immutable -or $release.draft -isnot [bool] -or $release.draft -or $release.prerelease -isnot [bool] -or -not $release.prerelease -or @($release.assets).Count -ne 3 -or
           $ref.ref -cne ('refs/tags/'+$name)){throw 'Exact mixed runtime release metadata unavailable.'}
        if($r.Annotation){
            if($ref.object.type -cne 'tag' -or $ref.object.sha -cne $r.Annotation){throw 'Exact mixed runtime annotation differs.'}
            $tag=Read-Api ('git/tags/'+$r.Annotation)
            if($tag.tag -cne $name -or $tag.sha -cne $r.Annotation -or $tag.object.type -cne 'commit' -or $tag.object.sha -cne $r.Source){throw 'Exact mixed runtime annotated source differs.'}
        }elseif($ref.object.type -cne 'commit' -or $ref.object.sha -cne $r.Source){throw 'Exact mixed runtime direct source differs.'}
        $dir=Join-Path $runtimeRoot $r.Version;$null=[IO.Directory]::CreateDirectory($dir)
        $names=@('cafe-home-runtime.manifest.json','cafe-home-runtime.zip','runtime-proof.jsonl')
        for($i=0;$i -lt $names.Count;$i++){
            $leaf=$names[$i];$matches=@($release.assets|Where-Object {$_.name -ceq $leaf})
            if($matches.Count -ne 1 -or $matches[0].id -ne $r.Ids[$i] -or $matches[0].size -ne $r.Sizes[$i] -or $matches[0].digest -cne ('sha256:'+$r.Hashes[$i]) -or $matches[0].state -cne 'uploaded'){throw 'Exact mixed runtime asset metadata unavailable.'}
            $dest=Join-Path $dir $leaf
            & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 120 --max-filesize $r.Sizes[$i] --output $dest "https://github.com/$repo/releases/download/$name/$leaf"
            if($LASTEXITCODE){throw 'Exact mixed runtime public bytes unavailable.'}
            Hold-Exact $dest $r.Sizes[$i] $r.Hashes[$i]
        }
    }
    foreach($s in $specs){
        $run=Read-Api "actions/runs/$($s.Run)";$a=Read-Api "actions/artifacts/$($s.Artifact)";$ref=Read-Api "git/ref/tags/$($s.Tag)"
        $listed=Read-Api "actions/runs/$($s.Run)/artifacts?name=$artifactName"
        if($run.id -ne $s.Run -or $run.run_attempt -ne 1 -or $run.head_branch -cne $s.Tag -or $run.head_sha -cne $s.Source -or
           $run.event -cne 'workflow_dispatch' -or $run.actor.login -cne 'fabjoncela' -or $run.status -cne 'completed' -or $run.conclusion -cne 'success' -or
           $run.path -cnotin @($workflow,($workflow+'@refs/tags/'+$s.Tag)) -or $run.repository.full_name -cne $repo -or $run.head_repository.full_name -cne $repo -or
           $ref.ref -cne ('refs/tags/'+$s.Tag) -or
           $a.id -ne $s.Artifact -or $a.name -cne $artifactName -or $a.expired -isnot [bool] -or $a.expired -or
           $a.size_in_bytes -ne $s.ArchiveLength -or $a.digest -cne ('sha256:'+$s.ArchiveHash) -or
           $a.workflow_run.id -ne $s.Run -or $a.workflow_run.head_sha -cne $s.Source -or $a.workflow_run.head_branch -cne $s.Tag -or
           $a.workflow_run.repository_id -ne $run.repository.id -or $a.workflow_run.head_repository_id -ne $run.head_repository.id -or
           $listed.total_count -ne 1 -or @($listed.artifacts).Count -ne 1 -or $listed.artifacts[0].id -ne $s.Artifact){throw 'Exact build-only controller metadata mismatch.'}
        if($s.Annotation){
            if($ref.object.type -cne 'tag' -or $ref.object.sha -cne $s.Annotation){throw 'Exact annotation changed.'}
            $tag=Read-Api "git/tags/$($s.Annotation)"
            if($tag.sha -cne $s.Annotation -or $tag.tag -cne $s.Tag -or $tag.object.type -cne 'commit' -or $tag.object.sha -cne $s.Source){throw 'Exact annotated source changed.'}
        }elseif($ref.object.type -cne 'commit' -or $ref.object.sha -cne $s.Source){throw 'Exact historical source changed.'}
        $jobs=Read-Api "actions/runs/$($s.Run)/attempts/1/jobs?per_page=100"
        foreach($name in 'fixtures','candidate','publish-home','continue-routine'){
            $expected=if($name -cin @('fixtures','candidate')){'success'}else{'skipped'}
            $j=@($jobs.jobs|Where-Object name -ceq $name)
            if($j.Count -ne 1 -or $j[0].run_attempt -ne 1 -or $j[0].conclusion -cne $expected){throw 'Controller build-only job evidence differs.'}
        }
        $archive=Join-Path $root ($s.Which+'.zip')
        & $gh api --hostname github.com "repos/$repo/actions/artifacts/$($s.Artifact)/zip" > $archive
        if($LASTEXITCODE){throw 'Controller archive download refused.'}
        Hold-Exact $archive $s.ArchiveLength $s.ArchiveHash
        $dir=Join-Path $root $s.Which;$null=New-Item -ItemType Directory -Path $dir
        $pins=@{'CafeManagedUpdateHost.exe'=@($s.ExeLength,$s.ExeHash);'controller-proof.jsonl'=@($s.ProofLength,$s.ProofHash)}
        $z=[IO.Compression.ZipFile]::OpenRead($archive)
        try{
            if($z.Entries.Count -ne 2){throw 'Unexpected exact archive inventory.'}
            foreach($name in $pins.Keys){
                $entry=@($z.Entries|Where-Object FullName -ceq $name)
                if($entry.Count -ne 1 -or $entry[0].Length -ne $pins[$name][0]){throw 'Unexpected exact archive entry.'}
                $path=Join-Path $dir $name
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry[0],$path,$false)
                Hold-Exact $path $pins[$name][0] $pins[$name][1]
            }
        }finally{$z.Dispose()}
        $exe=Join-Path $dir 'CafeManagedUpdateHost.exe';$proof=Join-Path $dir 'controller-proof.jsonl'
        & $verifier attestation verify $exe --bundle $proof --custom-trusted-root $trustedRoot --repo $repo --signer-workflow "$repo/$workflow" --signer-digest $s.Source --source-ref ('refs/tags/'+$s.Tag) --source-digest $s.Source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com
        if($LASTEXITCODE){throw 'Genuine exact controller proof rejected.'}
        # Separate native process prevents reflection identity-cache aliasing
        # of the two same-name assemblies. Candidate executable is never run.
        & $native -NoLogo -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'Test-ControllerQuotaResource.ps1') -Path $exe -Which $s.Which
        if($LASTEXITCODE){throw 'Native controller proof/ABI fixture rejected.'}
        & $native -NoLogo -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'Test-CenterActiveSelectionCompatibility.ps1') -Path $exe -Which $s.Which -RuntimeRoot $runtimeRoot -Verifier $verifier -TrustedRoot $trustedRoot
        if($LASTEXITCODE){throw 'Exact mixed Controller/runtime installed-selection proof compatibility rejected.'}
    }
    'PASS: dual genuine retained controller proof and native inert compatibility review; no installation, pairing, publication, or automation authority.'
}finally{foreach($stream in $held){$stream.Dispose()}}
