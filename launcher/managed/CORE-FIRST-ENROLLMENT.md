# First setup on a regular Cafe PC

Use this one-time procedure for a regular Cafe Windows account only. Do not use
it on a machine paired to Cafe Home Remote. It enrolls the current account
without admin rights, creates the Desktop Cafe shortcut, and keeps any existing
BAT. It installs no Home Agent, sign-in task or background updater. After that,
launch the Desktop shortcut and accept a verified **Update â†’ Yes** when offered.

This guide is an authenticated handoff from the project owner, not a bootstrap
embedded in an arbitrary old BAT. If you did not receive it from a trusted
project channel, ask the owner for a separately confirmed copy or hashes before
running the commands below. The expected hashes are independent of the setup
archive. Do not execute source or trust files supplied by that archive.

After the [exact .24.2 Runtime](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-v2026.12.24.2) and
[exact .24.2 Setup](https://github.com/fabjoncela/Cs-script/releases/tag/cafe-github-core-setup-v2026.12.24.2)
are published, close Cafe and CS2, open **Windows PowerShell** normally (not as
administrator), then paste this block. It stops on a download, hash or build
proof failure; the final installation still asks for consent. Do not bypass a
Windows security warning or change execution policy.

```powershell
$ErrorActionPreference='Stop'
$src='4a1bd5d290b027e107a1f94c715a93c908ee933c'
$v='2026.12.24.2'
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
    'launcher/managed/CafeManagedGitHubCoreSetup.psm1'='c72075f1fe3b53b2f991c46631ecfbfc323837eb5238aa290d26fdf1659d1b40'
    'launcher/managed/CafeManagedInstallerAttestation.psm1'='95518958eed8b9d9503d7b1227b0dc137ed2ab17a8fa7789e4b1ec557c26ca73'
    'home-remote/managed/CafeManagedCore.psm1'='1b352d39ce899cd57285f90b6b9e5846a2aba78ab6ef17e81a8d5ab58c8e3b7d'
}
foreach($name in $modules.Keys){$null=Get-KnownCafeFile "$raw/$name" $name $modules[$name] 256KB}
$ghHash='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
$rootHash='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
$gh=Get-KnownCafeFile "$trust/gh.exe" 'trust/gh.exe' $ghHash 42445624
$root=Get-KnownCafeFile "$trust/trusted-root.jsonl" 'trust/trusted-root.jsonl' $rootHash 39441
if((Get-AuthenticodeSignature -LiteralPath $gh).Status -ne 'Valid'){throw 'GitHub CLI Windows signature did not verify.'}
$archive=Get-KnownCafeFile "$setup/cafe-core-setup.zip" 'setup/cafe-core-setup.zip' 'bf564cec35f1d28fc17e654b3489922aa1e9d8b33156533a2f5887861b23dc9f' 2MB
$proof=Get-KnownCafeFile "$setup/core-setup-proof.jsonl" 'setup/core-setup-proof.jsonl' '6f99a9be20d9791a4ea07dc5853e34f8196b50779905f177690e2ebe94548d1c' 4MB
$null=Get-KnownCafeFile "$runtime/cafe-core-runtime.manifest.json" 'runtime/cafe-core-runtime.manifest.json' '382680feb4548215ac6ada2e10a21f4046feb7bfbdf68cc0ee087ad73387d0db' 8KB
$null=Get-KnownCafeFile "$runtime/cafe-core-runtime.zip" 'runtime/cafe-core-runtime.zip' '85060fc8ccb87352f50df9d36ab0762ba9cc6844b07cfb5f99a22d199735c2c9' 16MB
$null=Get-KnownCafeFile "$runtime/runtime-proof.jsonl" 'runtime/runtime-proof.jsonl' 'f1c90db473e15f486ce429e3612edace3a0621bb93e020c57565565a887e7f69' 4MB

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

## Switch from portable Cafe

**Settings > Switch to Managed Cafe** opens this handoff. An updated portable
BAT cannot independently authorize new enrollment. It does not download or
execute an installer from Settings.

For the no-paste path, obtain **Setup-Managed-Cafe.cmd** from the owner-approved
distribution, check its digest against the independently delivered approval,
close old Cafe and CS2, double-click the approved file and select **Yes** once.
It verifies the pinned public .24.2 Setup and Runtime proofs, uses the existing
regular-account installer, and opens the verified managed copy. Use the new
Desktop Cafe shortcut on later launches; updated portable copies redirect after
enrollment. Existing unrelated shortcuts are never overwritten. This setup
does not enroll Home, add any tasks, or change Web Runner.

The independently reviewed companion is built with
`New-CafeCoreEnrollmentCompanion.ps1 -OutputPath <empty-folder>/Setup-Managed-Cafe.cmd`.
The builder prints the digest of the exact generated bytes. Publish only an
independently authenticated build of that file and distribute its exact approval
through the trusted owner channel. If that file has not been separately
delivered and approved, the companion path is not available yet. Do not use a
mutable branch download or trust a hash supplied only by the download itself.
See [the build and exact promotion gates](CORE-ENROLLMENT-COMPANION-RELEASE.md).

## Compatible BAT redirects

When an old portable BAT accepts **Update â†’ Yes**, it gets the compatible
launcher. If the current Windows account already has the protected verified
Managed Cafe route, the BAT opens that official copy instead of its embedded UI.
If it has never enrolled, the portable BAT remains portable. The first setup
above creates the protected route binding and Desktop shortcut; a generic old
BAT update cannot authorize a first enrollment by itself. Home Mode is separate.

The new setup, update, Windows rollback, and actual updated BAT redirect passed
in clean standard-user Windows accounts in the [hosted pilot](https://github.com/fabjoncela/Cs-script/actions/runs/51629416719).

### Repair redirect binding for existing .22.4 / .22.5 Core enrollments

Earlier verified Core setups did not create the protected redirect receipt.
Their Desktop shortcut remains valid. To enable compatibility with updated
portable BATs, use the **new** independently authenticated module download and
verifier pins from the block above, but the exact original setup archive and
proof for the enrollment. This is a local, explicitly approved record repair,
not a reinstall, update or new pairing. Never use it on a Home Mode PC.

Run the block above only up to and including the verified `$gh` / `$root`
checks (stop before `$archive=...`). Keep the new `$raw` module source and module
hashes. Then paste this block, changing `$v` to the actual original installed
Core setup version; both exact old artifacts remain available. If uncertain,
keep using the official Desktop shortcut rather than guessing the version.

```powershell
$v='2026.12.22.5' # original setup version, not the currently selected runtime
$oldSource='e8369c6073549e90abd0477da68d24d6e60b8606'
switch($v){
    '2026.12.22.4' {$zipHash='f28da941c7284da029c42fe3a247cc812a07fe6784bf9a3a6a42614e9f601dca';$proofHash='46b185afe56a8cef5d4ffaae2571e9c68f64e4931325fdf8f27095ef5fdd4e70'}
    '2026.12.22.5' {$zipHash='98d31af4318dcbcbf4701326a9e9631ae7e38c200b433e4f6126000169339132';$proofHash='de6b6d419cbf59073c705c66237e876200e201754bbc9bbd3e98cda65b06abd0'}
    default {throw 'Original setup version is not independently approved here.'}
}
$setup="$download/cafe-github-core-setup-v$v"
$archive=Get-KnownCafeFile "$setup/cafe-core-setup.zip" 'original-setup/cafe-core-setup.zip' $zipHash 2MB
$proof=Get-KnownCafeFile "$setup/core-setup-proof.jsonl" 'original-setup/core-setup-proof.jsonl' $proofHash 4MB
Import-Module (Join-Path $work 'launcher/managed/CafeManagedGitHubCoreSetup.psm1')
Invoke-CafeTrustedCoreSetupUpdate -ArchivePath $archive -ProofPath $proof -Version $v -ApprovedSourceSha $oldSource `
    -VerifierPath $gh -TrustedRootPath $root -IndependentVerifierSha256 $ghHash -IndependentRootSha256 $rootHash `
    -MinimumVersion '2026.12.19.14' -RepairPortableRedirect -Confirm
```

The repair reconstructs the original independently verified stable entry,
checks installed files and the active retained runtime, and commits only the
protected redirect record. If any check fails, leave the installation alone.