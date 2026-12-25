#Requires -Version 7.4
# Hosted PR read-only exact historical artifact reflection. Never run the image.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'pull_request' -or
   -not $env:GH_TOKEN){throw 'Hosted PR review only.'}
$repo='fabjoncela/Cs-script';$run=51674327369;$artifact=17804750647
$tag='cafe-github-home-v2026.12.24.20';$source='d908da6dbeb9c962c2d1527775086029d020bd01'
$archiveHash='71c03ec84d9656a28a49136f4578d6bcc6940a1a240fb577072d961a7a1a94bd';$archiveSize=217733
$folder=Join-Path $env:RUNNER_TEMP ('CafeV4Legacy41-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($folder)
$gh=(Get-Command gh.exe -CommandType Application|Select-Object -First 1).Source
function Api([string]$path){
    $value=& $gh api --hostname github.com "repos/$repo/$path"
    if($LASTEXITCODE){throw 'Historical exact artifact metadata unavailable.'}
    $value|ConvertFrom-Json
}
$r=Api "actions/runs/$run";$a=Api "actions/artifacts/$artifact";$ref=Api "git/ref/tags/$tag"
if($r.id -ne $run -or $r.head_sha -cne $source -or $r.head_branch -cne $tag -or $r.run_attempt -ne 1 -or
   $r.event -cne 'workflow_dispatch' -or $r.status -cne 'completed' -or $r.conclusion -cne 'success' -or
   $r.repository.full_name -cne $repo -or $r.head_repository.full_name -cne $repo -or
   $r.path -cnotin @('.github/workflows/cafe-managed-github-release.yml',('.github/workflows/cafe-managed-github-release.yml@refs/tags/'+$tag)) -or
   $ref.object.type -cne 'commit' -or $ref.object.sha -cne $source -or
   $a.id -ne $artifact -or $a.name -cne 'cafe-github-home-controller-not-activated' -or
   $a.expired -isnot [bool] -or $a.expired -or $a.size_in_bytes -ne $archiveSize -or $a.digest -cne ('sha256:'+$archiveHash) -or
   $a.workflow_run.id -ne $run -or $a.workflow_run.head_sha -cne $source -or $a.workflow_run.head_branch -cne $tag){throw 'Historical exact artifact metadata mismatch.'}
$archive=Join-Path $folder 'exact.zip'
& $gh api --hostname github.com "repos/$repo/actions/artifacts/$artifact/zip" > $archive
if($LASTEXITCODE -or (Get-Item -LiteralPath $archive).Length -ne $archiveSize -or (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne $archiveHash){throw 'Historical exact archive mismatch.'}
$known=@{'CafeManagedUpdateHost.exe'=@(962048,'22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb');
    'controller-proof.jsonl'=@(11805,'ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc')}
$zip=[IO.Compression.ZipFile]::OpenRead($archive)
try{
    if($zip.Entries.Count -ne 2){throw 'Unexpected historical archive inventory.'}
    foreach($name in $known.Keys){
        $entry=@($zip.Entries|Where-Object FullName -CEQ $name)
        if($entry.Count -ne 1 -or $entry[0].Length -ne $known[$name][0]){throw 'Unexpected historical archive entry.'}
        $path=Join-Path $folder $name
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry[0],$path,$false)
        if((Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $known[$name][1]){throw 'Historical entry hash mismatch.'}
    }
}finally{$zip.Dispose()}
$trust=@{'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab');
    'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($name in $trust.Keys){
    $url='https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/'+$name
    $path=Join-Path $folder $name
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $trust[$name][0] --output $path $url
    if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $trust[$name][0] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $trust[$name][1]){throw 'Historical verifier/root mismatch.'}
}
$verifier=Join-Path $folder 'gh.exe';$sig=Get-AuthenticodeSignature -LiteralPath $verifier
if($sig.Status -cne 'Valid' -or $sig.SignatureType -cne 'Authenticode'){throw 'Historical independently pinned CLI signature missing.'}
$exe=Join-Path $folder 'CafeManagedUpdateHost.exe';$proof=Join-Path $folder 'controller-proof.jsonl'
& $verifier attestation verify $exe --bundle $proof --custom-trusted-root (Join-Path $folder 'trusted-root.jsonl') --repo $repo --signer-workflow 'fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml' --signer-digest $source --source-ref "refs/tags/$tag" --source-digest $source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com
if($LASTEXITCODE){throw 'Historical Legacy41 GitHub proof refused.'}
& (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'Test-CafeCenterResourceContractReview.ps1') -ImagePath $exe -Contract Legacy41 -ExpectedSha256 $known['CafeManagedUpdateHost.exe'][1] -ExpectedSource $source -Version '2026.12.24.20'
if($LASTEXITCODE){throw 'Historical Legacy41 review rejected.'}
'PASS: exact prior build-only Legacy41 controller provenance and reflection. No activation or execution.'
