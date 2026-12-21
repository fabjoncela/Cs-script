#Requires -Version 5.1
param([Parameter(Mandatory)][string]$SeedTemplate,[Parameter(Mandatory)][string]$TargetTemplate,
      [Parameter(Mandatory)][string]$TransitionModule,[Parameter(Mandatory)][string]$StageRoot)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_EVENT_NAME -cne 'pull_request' -or $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or
   $env:GITHUB_HEAD_REF -cne 'dot/review-cafe-hosted-acceptance-14' -or $env:CAFE_TEST_CASE -cne 'consent'){
    throw 'Only the isolated consent CI job may prepare these copies.'
}
# Digests supplied independently by the release review, not from the release response.
$specs=[ordered]@{
    Installer=@('CafeManagedSetup.exe','080fe572b4c677e01bcb5b55ff7d0fc14e7c19fdc37c2fe9b0a7b15678423566',33554432)
    Signer=@('setup-policy.json','eb279d6ec7d5b29b729aac875a63b0870eadf258eb800a9306f578cd59cecda6',8192)
    Publisher=@('publisher-key.xml','150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba',8192)
    Bridge=@('CafeManagedUpdateBridge.psm1','c2b99bb5c31f397dc2af05533d7600a4893bd5b3dd24bf7438380bcbac66ffcd',65536)
    Verifier=@('CafeManagedInstallerAttestation.psm1','95518958eed8b9d9503d7b1227b0dc137ed2ab17a8fa7789e4b1ec557c26ca73',65536)
    Gh=@('gh.exe','0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab',134217728)
    Root=@('trusted-root.jsonl','5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940',2097152)
    Proof=@('setup-proof.jsonl','0486d600e06bd92f7837fb3c9d0a3026c17e77db37d34566d1b5351b9bd864f7',4194304)
}
$tag='cafe-managed-setup-v2026.12.19.14'
if(-not $env:GH_TOKEN){throw 'Hosted read-only metadata token is missing.'}
$release=Invoke-RestMethod -Uri ('https://api.github.com/repos/fabjoncela/Cs-script/releases/tags/'+$tag) -Headers @{'Accept'='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28';Authorization=('Bearer '+$env:GH_TOKEN)} -TimeoutSec 25
if($release.tag_name -cne $tag -or $release.immutable -isnot [bool] -or -not $release.immutable -or $release.draft){
    throw 'The immutable .14 setup is not published.'
}
$StageRoot=(Resolve-Path -LiteralPath $StageRoot).Path
if([IO.Path]::GetFileName($StageRoot) -cnotmatch '\ACafeInstallerAcceptance-[a-f0-9]{32}\z'){throw 'Unexpected consent staging parent.'}
$assets=Join-Path $StageRoot 'consent-input'
$out=Join-Path $StageRoot 'portable-copies'
[void][IO.Directory]::CreateDirectory($assets)
$pins=@{}
foreach($key in $specs.Keys){
    $f,$sha,$max=$specs[$key]
    $url='https://github.com/fabjoncela/Cs-script/releases/download/'+$tag+'/'+$f
    $a=@($release.assets|Where-Object {$_.name -ceq $f})
    if($a.Count -ne 1 -or $a[0].browser_download_url -cne $url -or $a[0].state -cne 'uploaded' -or
       $a[0].digest -cne ('sha256:'+$sha) -or $a[0].size -lt 1 -or $a[0].size -gt $max){
        throw ('Unexpected immutable asset: '+$f)
    }
    $path=Join-Path $assets $f
    & (Join-Path ([Environment]::SystemDirectory) 'curl.exe') --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --max-time 90 --max-filesize ([int]$a[0].size) --output $path $url
    if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $a[0].size -or
       (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sha){
        throw ('Downloaded immutable asset did not match approved bytes: '+$f)
    }
    $pins[$key]=$sha
}
Import-Module (Resolve-Path -LiteralPath $TransitionModule).Path -Force
$source='8e21195e472369855fbfda8f3fa45f054fb045f2'
$args=@{SeedTemplate=(Resolve-Path -LiteralPath $SeedTemplate).Path;SeedVersion='2026.12.19.13';
    IndependentlyApprovedSeedTemplateSha256='f731a30de477b3190b64d9c09d6c31ff8aa06ff5e22dd2d4be2ae421269666bf';
    TargetRuntimeBatTemplate=(Resolve-Path -LiteralPath $TargetTemplate).Path;TargetVersion='2026.12.19.14';
    ApprovedSignedRuntimeBatSha256='931a994b0c49f8405cdb9c7e988664ae59581cc482457ec41d02257a6edfd720';
    SetupAssetDirectory=$assets;IndependentlyApprovedSetupPins=$pins;ApprovedSourceCommit=$source;ApprovedSignerCommit=$source;
    OutputDirectory=$out;ReleaseInputsIndependentlyApproved=$true}
$prepared=New-CafeManagedTransitionRelease @args
if($prepared.Status -cne 'PreparedForReview' -or
   $prepared.PortableSeedSha256 -cne '4c582abd596acb03f807e882c5a4c78fc53a039c16479ea1abda8bfab93217a4' -or
   $prepared.PortableTargetSha256 -cne '8e32c8a4ad8b3b4294fb2b3cc3e79ab1267f6eaac1d507488806c1c0be683412'){
    throw 'Generated consent-test BATs do not match independently reproduced bytes.'
}


# Disposable positive control, not a release generator or signed runtime
# change. Start from both exact review artifacts verified above. The only
# source correction is the read-only $HOME collision inside GetOffer; the
# seed's two pinned checks then bind the resulting disposable target bytes.
$pristine=@{seed=$prepared.PortableSeedSha256;target=$prepared.PortableTargetSha256}
$fixedPin=@{
    seed='f2652bdd115f570a29770b84150c5b78e99b620d57747022942d685cefc7dc70'
    target='eef102b63a504f7f7fa787aefde843d5d981d8fe4beb4af65a2107ef87cb265d'
}
$encoding=[Text.UTF8Encoding]::new($false,$true)
$derived=Join-Path $StageRoot 'fixed-consent-test-only'
if(Test-Path -LiteralPath $derived){throw 'Disposable derivation output must be new.'}
foreach($role in @('target','seed')){
    $existing=Join-Path (Join-Path $out $role) 'cafe.bat'
    if((Get-FileHash -LiteralPath $existing -Algorithm SHA256).Hash.ToLowerInvariant() -cne $pristine[$role]){
        throw 'Exact pristine input changed before disposable derivation.'
    }
    $from=$encoding.GetString([IO.File]::ReadAllBytes($existing))
    $begin=$from.IndexOf('function Get-CafeManagedSetupOffer(',[StringComparison]::Ordinal)
    if($begin -lt 0){throw 'Expected exact candidate function.'}
    $end=$from.IndexOf('function Assert-CafeSetupAssetPath(',$begin,[StringComparison]::Ordinal)
    if($end -le $begin){throw 'Expected exact candidate function boundary.'}
    $block=$from.Substring($begin,$end-$begin)
    if(([regex]::Matches($block,'\$home\b')).Count -ne 5 -or $block.Contains('$cafeProfileRoot')){
        throw 'Unexpected readonly-variable fix count.'
    }
    $fixed=$from.Substring(0,$begin)+$block.Replace('$home','$cafeProfileRoot')+$from.Substring($end)
    if($role -ceq 'seed'){
        if(([regex]::Matches($fixed,$pristine.target)).Count -ne 2 -or $fixed.Contains($fixedPin.target)){
            throw 'Unexpected original replacement digest count.'
        }
        $fixed=$fixed.Replace($pristine.target,$fixedPin.target)
    }
    $undo=$fixed.Replace('$cafeProfileRoot','$home')
    if($role -ceq 'seed'){$undo=$undo.Replace($fixedPin.target,$pristine.target)}
    if($undo -cne $from){throw 'Disposable candidate contains unintended edits.'}
    $dir=Join-Path $derived $role
    [void][IO.Directory]::CreateDirectory($dir)
    $final=Join-Path $dir 'cafe.bat'
    [IO.File]::WriteAllBytes($final,$encoding.GetBytes($fixed))
    if((Get-FileHash -LiteralPath $final -Algorithm SHA256).Hash.ToLowerInvariant() -cne $fixedPin[$role]){
        throw 'Disposable candidate differs from independently derived bytes.'
    }
}
