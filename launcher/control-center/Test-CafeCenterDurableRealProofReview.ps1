
#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('2026.12.28.4','2026.12.28.5')][string]$Version)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Separate explicit disposable proof observation. This fixture does not call
# the installed-slot or owner-state reader. It obtains real immutable public
# inputs and invokes the actual cryptographic runtime verifier with exact pins.
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterDurableInstalledStatusReview.psm1') -Force -PassThru -DisableNameChecking
$runtime=Import-Module (Join-Path $repo 'launcher/managed/CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$locator=Import-Module (Join-Path $repo 'launcher/managed/CafeManagedGitHubReleaseLocator.psm1') -PassThru -DisableNameChecking
$source=if($Version -ceq '2026.12.28.4'){'b06dada5f4ddfb99d2c0775122f2371801d10ba8'}else{'57fb36f3d2387556a4fd4733bdeef0b19a41fabc'}
# This snapshot is explicitly inert fixture correlation, never owner evidence.
$selection=[pscustomobject]@{Status='DurableSelectionReviewOnly';Version=$Version;Source=$source;Floor='2026.12.26.6';Snapshot=('0'*64)}
$offer=& $locator {param($v) Resolve-CafeImmutableGitHubRuntime -Family Home -Version $v -MinimumVersion '2026.12.26.6'} $Version
$release=& $locator {param($t) Get-CafeImmutableGitHubJson ('releases/tags/'+$t)} $offer.Tag
if(-not (& $m {param($s,$o,$r) Test-CafeDurablePublicRelease $s $o $r} $selection $offer $release)){throw 'Actual public immutable runtime identity refused.'}
if(-not ('CafeLauncher.CenterNative.InstalledSelectionPathFence' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'native/InstalledSelectionPathFence.cs')}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeDurableRealProof-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$trust=Join-Path $root 'trust';$null=[IO.Directory]::CreateDirectory($trust)
$dir=Join-Path $root 'runtime';$null=[IO.Directory]::CreateDirectory($dir)
$known=@{'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab');'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}
$files=[Collections.Generic.List[string]]::new();$held=[Collections.Generic.List[IO.FileStream]]::new();$fence=$null
try{
    # Existing exact independently pinned trust source, no sign-in or token.
    $curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
    foreach($leaf in $known.Keys){
        $p=Join-Path $trust $leaf;$files.Add($p)
        & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $known[$leaf][0] --output $p ('https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/'+$leaf)
        if($LASTEXITCODE -or (Get-Item -LiteralPath $p).Length -ne $known[$leaf][0] -or (Get-FileHash -LiteralPath $p).Hash.ToLowerInvariant() -cne $known[$leaf][1]){throw 'Exact independent verifier inputs unavailable.'}
    }
    foreach($leaf in $offer.Assets.Keys){
        $p=Join-Path $dir $leaf;$files.Add($p);$pin=$offer.Assets[$leaf]
        & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 120 --max-filesize $pin.Bytes --output $p $pin.Uri
        if($LASTEXITCODE -or (Get-Item -LiteralPath $p).Length -ne $pin.Bytes -or (Get-FileHash -LiteralPath $p).Hash.ToLowerInvariant() -cne $pin.Sha256){throw 'Published proof bytes refused.'}
    }
    $fence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($dir)
    $verified=& $runtime {
        param($v,$s,$d,$gh,$rt,$h)
        Open-CafeGitHubRuntimeInputs -Family Home -Version $v -MinimumVersion '2026.12.26.6' -SourceSha $s -ReleaseDirectory $d -VerifierPath $gh -TrustedRootPath $rt -IndependentVerifierSha256 '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' -IndependentRootSha256 '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940' -RetainedProofHandles $h
    } $Version $source $dir (Join-Path $trust 'gh.exe') (Join-Path $trust 'trusted-root.jsonl') $held
    if($verified.Family -cne 'Home' -or $verified.Version -cne $Version -or $verified.SourceSha -cne $source -or $verified.Payload.Count -ne 2){throw 'Actual independent proof did not produce exact Home payload.'}
    foreach($leaf in @('cafe.bat','HomeRemote.ps1')){
        $p=Join-Path $dir $leaf;$files.Add($p)
        $out=[IO.FileStream]::new($p,'CreateNew','Write','None')
        try{$bytes=[byte[]]$verified.Payload[$leaf];$out.Write($bytes,0,$bytes.Length)}finally{$out.Dispose()}
        $held.Add([IO.FileStream]::new($p,'Open','Read','Read'))
    }
    & $runtime {param($d,$p,$v,$s) Assert-CafeGitHubMaterializedPayload $d $p (Get-CafeGitHubRuntimePolicy Home $v '2026.12.26.6' $s)} $dir $verified $Version $source
    # Same closed five-file handles as genuine Open-CafePublishedGitHubRuntimeSlot;
    # the fixture only materializes them in its disposable directory.
    $launcher=Join-Path $dir 'cafe.bat';$agent=Join-Path $dir 'HomeRemote.ps1'
    $slot=[pscustomobject]@{Status='RetainedProofVerifiedHeld';Family='Home';Version=$Version;SourceSha=$source;LauncherPath=$launcher;AgentPath=$agent;LauncherSha256=(Get-FileHash -LiteralPath $launcher).Hash.ToLowerInvariant();Handles=$held.AsReadOnly()}
    $meta=& $m {param($s,$o,$slot,$f,$d) Get-CafeDurableHeldProofMetadata $s $o $slot $f $d} $selection $offer $slot $fence $dir
    if($meta.Agent -cne (Get-FileHash -LiteralPath $agent).Hash.ToLowerInvariant() -or $meta.Launcher -cne $slot.LauncherSha256){throw 'Exact verified held inputs did not correlate.'}
    $denied=$false;try{$test=[IO.FileStream]::new($launcher,'Open','Write','ReadWrite');$test.Dispose()}catch{$denied=$true};if(-not $denied){throw 'Held launcher allowed write.'}
    $proof=[pscustomobject]@{Slot=$slot;Offer=$offer;Fence=$fence;Directory=$dir;Launcher=$meta.Launcher;Agent=$meta.Agent}
    $now=[DateTime]::UtcNow.Ticks
    $receipt=& $m {param($s,$p,$t) Get-CafeDurableInstalledReceipt $s $s $p '2026.12.26.6' $t $t} $selection $proof $now
    if($receipt -cnotmatch ('\A\{"schema":1,"status":"DurableInstalledActiveSelectionProofOnlyV1","runtime":"'+[regex]::Escape($Version)+'","agent":"'+[regex]::Escape($Version)+'","controller":"2026\.12\.26\.6","nativeStatus":"Unknown","observedUtcTicks":[1-9][0-9]{17}\}\z')){throw 'Disposable proof projection malformed.'}
    $other=$selection|Select-Object *;$other.Snapshot='1'*64
    if((& $m {param($s,$o,$p,$t) Get-CafeDurableInstalledReceipt $s $o $p '2026.12.26.6' $t $t} $selection $other $proof $now) -cne 'ProjectionUnavailable'){throw 'Changing selection admitted.'}
    $pin=$offer.Assets['runtime-proof.jsonl'];$prior=$pin.Sha256;$pin.Sha256='f'*64
    $refused=$false;try{$null=& $m {param($s,$o,$sl,$f,$d) Get-CafeDurableHeldProofMetadata $s $o $sl $f $d} $selection $offer $slot $fence $dir}catch{$refused=$true}finally{$pin.Sha256=$prior}
    if(-not $refused){throw 'Mismatched immutable proof digest admitted.'}
    "PASS: genuine immutable Home $Version public tag, exact cryptographic proof and held five-file correlation; mismatched offer and selection refuse. Disposable only."
}finally{
    foreach($h in $held){$h.Dispose()};if($fence){$fence.Dispose()}
    foreach($p in $files){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
    # The verifier creates its own isolated, noncredential device-id under
    # this fixture's unique trust directory. Remove only that known file and
    # empty ancestors; unknown extras refuse rather than recursive deletion.
    $ghState=Join-Path $trust '.local\state\gh'
    $device=Join-Path $ghState 'device-id'
    if([IO.File]::Exists($device)){[IO.File]::Delete($device)}
    foreach($d in @($ghState,(Join-Path $trust '.local\state'),(Join-Path $trust '.local'),$dir,$trust,$root)){if([IO.Directory]::Exists($d)){[IO.Directory]::Delete($d,$false)}}
}
