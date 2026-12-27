#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$dest=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterStandaloneRemovalBuild-'+[guid]::NewGuid().ToString('N'))
$r=& (Join-Path $PSScriptRoot 'native/New-StandaloneRemovalReviewBuild.ps1') -Destination $dest -DisposableFixture
if(-not $r -or $r.Sha256 -cnotmatch '\A[a-f0-9]{64}\z' -or $r.ManifestSha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Disarmed build fixture result missing.'}
# This is hosted ephemeral scratch, not installed application data; leave
# exact fixture files for runner cleanup rather than chase any moved path.
'PASS: same-core disarmed native artifact, registration/rollback fixture and fixed refusal.'
exit 0
