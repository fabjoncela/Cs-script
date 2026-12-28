#Requires -Version 7.4
# Hosted-only preparation; downloads exact retained archives and independently
# pinned public CLI/root. No publication, tags, install or user state.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:CAFE_CENTER_HOSTED_ACCEPTANCE -cne 'DISPOSABLE-ONLY-NO-ACTIVATION' -or -not $env:GH_TOKEN){throw 'Hosted exact disposable acceptance preparation only.'}
$folder=Join-Path $env:RUNNER_TEMP 'CafeCenterExactHostedInputs'
if(Test-Path -LiteralPath $folder){throw 'Hosted exact fixture input directory already exists.'}
$null=[IO.Directory]::CreateDirectory($folder)
$gh=(Get-Command gh.exe -CommandType Application | Select-Object -First 1).Source
$repo='fabjoncela/Cs-script'
$specs=@(
    @{dir='home17';tag='cafe-github-home-v2026.12.24.17';source='e1b31205b7c4f3648d8d0b21d524a42f2368a692';run=51657264287;artifact=17796883122;size=16846;archive='92b35100458403be2f1e9c2cd111b7b364fe38d954190f0a91a5c35ca88f56cc';name='cafe-control-center-review-not-installed';workflow='.github/workflows/cafe-managed-github-release.yml';payload='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103';payloadSize=35872;proof='f1bebd44053290b04f3b2938d6ea9f2c643cb0eceeb50973064f6759e07d90fa';proofSize=11989},
    @{dir='home19';tag='cafe-github-home-v2026.12.24.19';source='a3323f66df81db23c45a3857ba7a2725e009bb72';run=51666517423;artifact=17801700544;size=29305;archive='f5ac972b430c398c91c34cdfa9f3b2cee36e57980a8fd446e3b7197c25771de3';name='cafe-control-center-review-not-installed';workflow='.github/workflows/cafe-managed-github-release.yml';payload='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';payloadSize=89357;proof='0c022f57c7598df5461c7511c9d73e7341ff5330e5c76398214609085d1bb3db';proofSize=11828},
    @{dir='independent20';tag='cafe-github-control-center-v2026.12.24.20';source='0795b7cd9282787942d2544cf980adb0000d6f00';run=51668786514;artifact=17800768833;size=29636;archive='f70b87fdd800f06275ea5f5cf768bbb17e5e4122ea1be12242d2ce161ba8151f';name='cafe-control-center-independent-review-not-installed-51668786514';workflow='.github/workflows/cafe-control-center-github-release-review.yml';payload='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be';payloadSize=89357;proof='de2f417b89e373a6c4546c36b9f431b210edfd5351caa1ea30379d87a5eb1c3d';proofSize=12402}
)
# The three pinned history archives have disjoint exact paths. Acquire only
# these read-only inputs concurrently. No child has any attestation, publish,
# installation or enrollment authority, and all children must succeed before
# the independent trust download and all existing proof checks.
Import-Module (Join-Path $PSScriptRoot 'CafeCenterHostedArchiveJoin.psm1') -Force
$archiveJobs=$specs | ForEach-Object -Parallel {
    Set-StrictMode -Version Latest
    $ErrorActionPreference='Stop'
    $gh=$using:gh
    $repo=$using:repo
    $folder=$using:folder
    function Read-Api([string]$Endpoint){
        $json=& $gh api --hostname github.com "repos/$repo/$Endpoint"
        if($LASTEXITCODE -ne 0){throw 'Exact hosted fixture metadata unavailable.'}
        $json|ConvertFrom-Json
    }
    $s=$_
    $run=Read-Api "actions/runs/$($s.run)"
    $a=Read-Api "actions/artifacts/$($s.artifact)"
    $ref=Read-Api "git/ref/tags/$($s.tag)"
    $listed=Read-Api "actions/runs/$($s.run)/artifacts"
    $match=@($listed.artifacts|Where-Object {$_.name -ceq $s.name})
    if($run.id -ne $s.run -or $run.run_attempt -ne 1 -or $run.head_branch -cne $s.tag -or $run.head_sha -cne $s.source -or
       $run.event -cne 'workflow_dispatch' -or $run.status -cne 'completed' -or $run.conclusion -cne 'success' -or $run.path -cnotin @($s.workflow,($s.workflow+'@refs/tags/'+$s.tag)) -or
       $run.repository.full_name -cne $repo -or $run.head_repository.full_name -cne $repo -or $ref.ref -cne ('refs/tags/'+$s.tag) -or
       $ref.object.type -cne 'commit' -or $ref.object.sha -cne $s.source -or $a.id -ne $s.artifact -or $a.name -cne $s.name -or
       $a.expired -isnot [bool] -or $a.expired -or $a.size_in_bytes -ne $s.size -or $a.digest -cne ('sha256:'+$s.archive) -or
       $a.workflow_run.id -ne $s.run -or $a.workflow_run.head_sha -cne $s.source -or $a.workflow_run.head_branch -cne $s.tag -or
       $a.workflow_run.repository_id -ne $run.repository.id -or $a.workflow_run.head_repository_id -ne $run.head_repository.id -or
       $match.Count -ne 1 -or $match[0].id -ne $s.artifact){throw 'Exact hosted build/tag/artifact metadata mismatch.'}
    $archive=Join-Path $folder ($s.dir+'.zip')
    # PowerShell 7.4+ native stdout byte-preserving redirect.
    & $gh api --hostname github.com "repos/$repo/actions/artifacts/$($s.artifact)/zip" > $archive
    if($LASTEXITCODE -or (Get-Item -LiteralPath $archive).Length -ne $s.size -or (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne $s.archive){throw 'Exact hosted archive mismatch.'}
    $out=Join-Path $folder $s.dir;$null=[IO.Directory]::CreateDirectory($out)
    $z=[IO.Compression.ZipFile]::OpenRead($archive)
    try{
        $names=@('CafeControlCenter.ps1','control-center-proof.jsonl')
        if($z.Entries.Count -ne 2 -or @($z.Entries|Where-Object FullName -ceq $names[0]).Count -ne 1 -or @($z.Entries|Where-Object FullName -ceq $names[1]).Count -ne 1){throw 'Unexpected exact hosted archive inventory.'}
        foreach($e in $z.Entries){
            $size=if($e.FullName -ceq $names[0]){$s.payloadSize}else{$s.proofSize}
            $hash=if($e.FullName -ceq $names[0]){$s.payload}else{$s.proof}
            if($e.Length -ne $size){throw 'Unexpected exact hosted entry size.'}
            $path=Join-Path $out $e.FullName
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e,$path,$false)
            if((Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $hash){throw 'Exact hosted entry hash mismatch.'}
        }
    }finally{$z.Dispose()}
    # One exact completion receipt per archive only after the closed ZIP
    # inventory and each pinned member digest have passed.
    $s.dir
} -ThrottleLimit 3 -AsJob
try {
    Wait-CafeCenterHostedArchiveJoin -Job $archiveJobs
} finally {
    Remove-Job -Job $archiveJobs -Force
}
$trust=Join-Path $folder 'trust';$null=[IO.Directory]::CreateDirectory($trust)
$known=@{'gh.exe'=@('0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab',42445624);'trusted-root.jsonl'=@('5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940',39441)}
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($name in $known.Keys){
    $url='https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/'+$name
    $path=Join-Path $trust $name
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $known[$name][1] --output $path $url
    if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $known[$name][1] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $known[$name][0]){throw 'Independent public verifier/root input mismatch.'}
}
$sig=Get-AuthenticodeSignature -LiteralPath (Join-Path $trust 'gh.exe')
if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent hosted verifier signature missing.'}
'PASS: exact three retained build archives and separately pinned public verifier/root prepared, no production writes.'
