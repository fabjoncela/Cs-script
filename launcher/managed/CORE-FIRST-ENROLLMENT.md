# First setup on a regular Cafe PC

Use this one-time procedure for a regular Cafe Windows account only. Do not use
it on a machine paired to Cafe Home Remote. It enrolls the current account
without admin rights, creates the Desktop Cafe shortcut, and keeps any existing
BAT. It installs no Home Agent, sign-in task or background updater. After that,
launch the Desktop shortcut and accept a verified **Update → Yes** when offered.

This guide is an authenticated handoff from the project owner, not a bootstrap
embedded in an arbitrary old BAT. If you did not receive it from a trusted
project channel, ask the owner for a separately confirmed copy or hashes before
running the commands below. The expected hashes are independent of the setup
archive. Do not execute source or trust files supplied by that archive.

After the [exact .22.5 Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.22.5) and
[exact .22.5 Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.22.5)
are published, close Cafe and CS2, open **Windows PowerShell** normally (not as
administrator), then paste this block. It stops on a download, hash or build
proof failure; the final installation still asks for consent. Do not bypass a
Windows security warning or change execution policy.

```powershell
$ErrorActionPreference='Stop'
$src='e8369c6073549e90abd0477da68d24d6e60b8606'
$v='2026.12.22.5'
$repo='fabjoncela/Cs-script'
$download="https://github.com/$repo/releases/download"
$raw="https://raw.githubusercontent.com/$repo/$src"
$trust="$download/cafe-managed-setup-v2026.12.19.15"
$setup="$download/cafe-github-core-setup-v$v"
$runtime="$download/cafe-github-core-v$v"
$work=Join-Path ([IO.Path]::GetTempPath()) ('CafeCoreFirst-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($work)
$curl=Join-Path $env:WINDIR 'System32\curl.exe'

function Get-KnownCafeFile($url,$relative,$expected,[long]$limit){
    $path=Join-Path $work $relative
    $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $limit --output $path $url
    if($LASTEXITCODE -ne 0 -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $expected){
        throw "Download or approved hash check failed: $relative"
    }
    return $path
}

$modules=@{
    'launcher/managed/CafeManagedGitHubCoreSetup.psm1'='33abc4915a7cd22ff0a3fbe7d0be70743a8b8d5492819c02f70d9f5c74bd205f'
    'launcher/managed/CafeManagedInstallerAttestation.psm1'='95518958eed8b9d9503d7b1227b0dc137ed2ab17a8fa7789e4b1ec557c26ca73'
    'home-remote/managed/CafeManagedCore.psm1'='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
}
foreach($name in $modules.Keys){$null=Get-KnownCafeFile "$raw/$name" $name $modules[$name] 256KB}
$ghHash='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
$rootHash='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$gh=Get-KnownCafeFile "$trust/gh.exe" 'trust/gh.exe' $ghHash 42445624
$root=Get-KnownCafeFile "$trust/trusted-root.jsonl" 'trust/trusted-root.jsonl' $rootHash 39441
if((Get-AuthenticodeSignature -LiteralPath $gh).Status -ne 'Valid'){throw 'GitHub CLI Windows signature did not verify.'}
$archive=Get-KnownCafeFile "$setup/cafe-core-setup.zip" 'setup/cafe-core-setup.zip' '98d31af4318dcbcbf4701326a9e9631ae7e38c200b433e4f6126000169339132' 2MB
$proof=Get-KnownCafeFile "$setup/core-setup-proof.jsonl" 'setup/core-setup-proof.jsonl' 'de6b6d419cbf59073c705c66237e876200e201754bbc9bbd3e98cda65b06abd0' 4MB
$null=Get-KnownCafeFile "$runtime/cafe-core-runtime.manifest.json" 'runtime/cafe-core-runtime.manifest.json' '25867a4aa7dd23ea7216bfdee2146c12c77687fec25ef306f50c73092103b54b' 8KB
$null=Get-KnownCafeFile "$runtime/cafe-core-runtime.zip" 'runtime/cafe-core-runtime.zip' '14a209a7e771c2769d88bf244ce304f58f8460b22802fc175747d878d268adcf' 16MB
$null=Get-KnownCafeFile "$runtime/runtime-proof.jsonl" 'runtime/runtime-proof.jsonl' '5f70b57d4a7017527120ee780187b0e1bc16e4914776b615d03bb2ae4472de9a' 4MB

Import-Module (Join-Path $work 'launcher/managed/CafeManagedGitHubCoreSetup.psm1')
Invoke-CafeTrustedCoreSetupUpdate -ArchivePath $archive -ProofPath $proof -Version $v -ApprovedSourceSha $src `
    -VerifierPath $gh -TrustedRootPath $root -IndependentVerifierSha256 $ghHash -IndependentRootSha256 $rootHash `
    -ReleaseDirectory (Join-Path $work 'runtime') -MinimumVersion '2026.12.19.14' -Install -Confirm
```

Only use the new Desktop shortcut after setup reports success. If download or
verification fails, leave the current BAT alone. GitHub build proof replaces
the old ProDesk signing step for this route; it does not turn the setup into
an Authenticode-signed Windows executable. The trust pair comes from the exact
pre-existing immutable .15 release; this does not download or run the old
installer.

## Compatible BAT redirects (review pending)

The ordinary legacy BAT update still downloads and caches the full launcher
(with the existing backup), so it works on PCs that have not enrolled. After
verified managed setup has committed the protected stable entry binding, a BAT
containing the new desktop redirect opens the same verified Managed Cafe entry
instead of launching its embedded portable GUI. It never enrolls a Windows
account or executes an arbitrary local shortcut as a result of legacy Update
Yes. Older BATs gain the behavior only after updating to a compatible BAT.

A future independently authenticated setup wrapper can also repair a regular
Cafe installation enrolled before the new binding was added. Use the same
independently approved original setup archive, proof, version, source SHA and
verifier/root pins as the existing enrollment, and explicitly select
-RepairPortableRedirect instead of -Install. The wrapper reconstructs the
original stable entry and validates its installed files and active retained
runtime before committing only the protected redirect record. It neither
reinstalls nor changes the managed runtime. The exact old .22.5 wrapper above
does not yet expose this option; it is not a published repair command until an
updated wrapper is independently authenticated. Continue using the official
Desktop Cafe shortcut on such PCs until approved repair.