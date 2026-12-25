#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Trust=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
function Get-CafeHomeFirstEnrollmentInventory([switch]$FutureAuto49Review) {
    # Closed source layout, because the first-switch operator uses exact
    # repository-relative imports. No trust root, verifier, pair, task or payload.
    foreach($name in @('Install-CafeGitHubHomeFirstSwitch.ps1','CafeManagedGitHubHomeControllerInstall.psm1',
      'CafeManagedGitHubRuntimeAttestation.psm1','CafeManagedGitHubReleaseLocator.psm1','CafeManagedInstallerAttestation.psm1')){
        'launcher/managed/'+$name
    }
    foreach($name in @('CafeManagedBootstrapProvision.psm1','CafeManagedCore.psm1','CafeManagedDesktop.psm1','CafeManagedGitHub.psm1',
      'CafeManagedHomeCleanEnrollment.psm1','CafeManagedHomeDesktopShortcutRoute.psm1','CafeManagedHomeDesktopTransition.psm1',
      'CafeManagedHomeInstallPreflight.psm1','CafeManagedHomeNativeRouteEvidence.psm1','CafeManagedHomeOwnerExclusion.psm1',
      'CafeManagedHomeRouteFinalization.psm1','CafeManagedHomeScheduledRoute.psm1','CafeManagedHomeSessionObservation.psm1',
      'CafeManagedHomeSetupTransaction.psm1','CafeManagedHomeSignInRoute.psm1','CafeManagedHomeSignInTaskRoute.psm1','CafeManagedMigration.psm1',
      'CafeManagedSetup.psm1','CafeManagedSupervisor.psm1','CafeManagedTaskApply.psm1','CafeManagedTaskPlan.psm1','CafeManagedWindowsLifecycle.psm1',
      'CafeManagedGitHubHomeSignIn.psm1','CafeManagedGitHubHomeUpdateState.psm1',
      'CafeManagedGitHubStarterQuitLifecycle.psm1','CafeManagedGitHubStarterHeartbeat.psm1','CafeManagedGitHubStarterReviewState.psm1',
      'CafeManagedGitHubStarterControllerTrial.psm1','CafeManagedGitHubStarterNativeProbe.psm1','CafeManagedGitHubStarterFirstEnrollment.psm1',
      'CafeManagedGitHubStarterActivation.psm1','CafeManagedGitHubStarterServeEnrollment.psm1','CafeManagedGitHubStarterSignInTask.psm1',
      'CafeManagedGitHubStarterLegacyFence.psm1','CafeManagedOpenCafeHandoff.psm1')){
        'home-remote/managed/'+$name
    }
    'home-remote/start-broker-review/CafeHomeStarterNative.psm1'
    'home-remote/start-broker-review/CafeHomeStartBrokerEnrollment.psm1'
    if($FutureAuto49Review){
        # Separate future build-only closure. Legacy42 stays byte-exact.
        foreach($name in @('CafeManagedHomeControllerCenterRebind.psm1','CafeManagedHomeControllerAutoConfirmation.psm1',
            'CafeManagedHomeControllerAutoState.psm1','CafeManagedHomeControllerHelperProvision.psm1',
            'CafeManagedHomeControllerAutoUpdatePlan.psm1','CafeManagedHomeControllerHeldReview.psm1')){
            'launcher/managed/'+$name
        }
        'home-remote/managed/native/CafeHomeControllerMaintenanceWitness.psm1'
        'home-remote/managed/native/CafeHomeControllerMaintenanceNativeAdapter.psm1'
    }
}
function Get-CafeHomeEnrollmentDigest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Get-CafeHomeEnrollmentManifest($Plan,[hashtable]$Contents,[switch]$FutureAuto49Review){
    $fields=@('setupVersion','setupSourceSha','runtimeVersion','runtimeSourceSha','minimumRuntimeVersion','runtimeManifestSha256','runtimeZipSha256','runtimeProofSha256','controllerSha256','controllerProofSha256')
    if($Plan -isnot [Collections.IDictionary] -or $Plan.Count -ne $fields.Count){throw 'Invalid closed Home enrollment plan.'}
    foreach($field in $fields){
        if($field -cnotin @($Plan.Keys) -or $Plan[$field] -isnot [string]){throw 'Invalid Home enrollment plan field.'}
    }
    foreach($field in @('setupVersion','runtimeVersion','minimumRuntimeVersion')){
        $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Plan[$field]
    }
    if(([version]$Plan.runtimeVersion) -lt ([version]$Plan.minimumRuntimeVersion)){throw 'Runtime is below the approved minimum.'}
    foreach($field in @('setupSourceSha','runtimeSourceSha')){
        if($Plan[$field] -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Expected immutable source identity.'}
    }
    foreach($field in @('runtimeManifestSha256','runtimeZipSha256','runtimeProofSha256','controllerSha256','controllerProofSha256')){
        if($Plan[$field] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Expected exact external artifact digest.'}
    }
    $names=@(Get-CafeHomeFirstEnrollmentInventory -FutureAuto49Review:$FutureAuto49Review)
    if($Contents.Count -ne $names.Count){throw 'Unexpected source inventory.'}
    $manifest=[ordered]@{schema=1;scope='CafeGitHubHomeFirstEnrollmentBuildOnly';activationAuthorized=$false}
    if($FutureAuto49Review){$manifest.schema=2;$manifest.scope='CafeGitHubHomeFirstEnrollmentAuto49ReviewOnly'}
    foreach($field in $fields){$manifest[$field]=$Plan[$field]}
    $manifest.files=@(foreach($name in $names){
        if($name -cnotin @($Contents.Keys) -or $Contents[$name] -isnot [byte[]] -or $Contents[$name].Length -lt 1 -or $Contents[$name].Length -gt 2MB){throw 'Missing or invalid operator leaf.'}
        [ordered]@{name=$name;bytes=$Contents[$name].Length;sha256=(Get-CafeHomeEnrollmentDigest $Contents[$name])}
    })
    return (ConvertTo-Json -InputObject $manifest -Depth 5 -Compress)
}
function Read-CafeHomeFirstEnrollmentArchive([byte[]]$Bytes,$Plan,[switch]$FutureAuto49Review){
    if($Bytes.Length -lt 1 -or $Bytes.Length -gt 16MB){throw 'Invalid Home enrollment archive length.'}
    $names=@(Get-CafeHomeFirstEnrollmentInventory -FutureAuto49Review:$FutureAuto49Review)
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new($Bytes,$false);$zip=$null
    try{
        $zip=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$false)
        if($zip.Entries.Count -ne ($names.Count+1)){throw 'Unexpected Home enrollment file count.'}
        $contents=@{};$manifest=$null;$total=0L
        foreach($entry in $zip.Entries){
            $name=$entry.FullName;$a=$entry.ExternalAttributes
            $limit=if($name -ceq 'home-enrollment.json'){32KB}else{2MB}
            if($name -cnotin ($names+@('home-enrollment.json')) -or $contents.ContainsKey($name) -or ($name -ceq 'home-enrollment.json' -and $null -ne $manifest) -or
                ($a -band 0xf0000000) -notin @(0,(-2147483648)) -or ($a -band 0x410) -ne 0 -or $entry.Length -lt 1 -or $entry.Length -gt $limit){throw 'Invalid/duplicate Home enrollment ZIP entry.'}
            $total+=$entry.Length;if($total -gt 16MB){throw 'Home enrollment exceeds expanded budget.'}
            $stream=$entry.Open()
            try{$item=& $script:Core {param($s,$n) ,(Read-CafeManagedExactStream $s $n)} $stream ([int]$entry.Length)}finally{$stream.Dispose()}
            if($name -ceq 'home-enrollment.json'){$manifest=$script:Utf8.GetString($item)}else{$contents[$name]=$item}
        }
        $expected=Get-CafeHomeEnrollmentManifest $Plan $contents -FutureAuto49Review:$FutureAuto49Review
        if($manifest -cne $expected){throw 'Home enrollment plan or source bytes differ.'}
        return $contents
    }finally{if($zip){$zip.Dispose()};$memory.Dispose()}
}
function Test-CafeHomeFirstEnrollmentBuildProof {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ArchivePath,[Parameter(Mandatory)][string]$ProofPath,
        [Parameter(Mandatory)][Collections.IDictionary]$ApprovedPlan,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedWorkflowSha,
        [Parameter(Mandatory)][string]$VerifierPath,[Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,[Parameter(Mandatory)][string]$IndependentRootSha256,
        [Parameter(Mandatory)][string]$ApprovedArchiveSha256,[Parameter(Mandatory)][string]$ApprovedProofSha256)
    # Independent bootstrap supplies this verifier, root, plan and artifact pins.
    # Nothing from the archive may establish trust or be imported/executed.
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $files=& $script:Trust {
            param($exe,$root,$ep,$rp,$archive,$ap,$proof,$pp,$held)
            $null=Hold-CafeAttestedInput $exe 'gh.exe' 128MB $ep $held
            $null=Hold-CafeAttestedInput $root 'trusted-root.jsonl' 2MB $rp $held
            $sig=Get-AuthenticodeSignature -LiteralPath $exe
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independently pinned signed GitHub CLI required.'}
            Hold-CafeAttestedInput $archive 'cafe-home-first-enrollment-build.zip' 16MB $ap $held
            $null=Hold-CafeAttestedInput $proof 'home-first-enrollment-build-proof.jsonl' 4MB $pp $held
        } $VerifierPath $TrustedRootPath $IndependentVerifierSha256 $IndependentRootSha256 $ArchivePath $ApprovedArchiveSha256 $ProofPath $ApprovedProofSha256 $handles
        $policy=[pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-home-first-enrollment-build.yml'
            sourceRef='refs/heads/main';sourceSha=$ApprovedPlan.setupSourceSha;signerSha=$ApprovedWorkflowSha}
        if($policy.sourceSha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Invalid approved setup source.'}
        $ok=& $script:Trust {param($exe,$pol,$archive,$root,$proof)
            Invoke-CafeAttestationVerifier $exe (Get-CafeAttestationArguments $pol $archive $root $proof) ([IO.Path]::GetDirectoryName($exe))
        } $VerifierPath $policy $ArchivePath $TrustedRootPath $ProofPath
        if(-not $ok){throw 'Home first-enrollment build proof rejected.'}
        $bytes=& $script:Core {param($s) ,(Read-CafeManagedExactStream $s ([int]$s.Length))} $files
        $contents=Read-CafeHomeFirstEnrollmentArchive $bytes $ApprovedPlan
        [pscustomobject]@{Status='HomeFirstEnrollmentBuildVerifiedNotAuthorized';ActivationAuthorized=$false;Files=$contents.Count}
    }finally{foreach($handle in $handles){$handle.Dispose()}}
}
Export-ModuleMember -Function Test-CafeHomeFirstEnrollmentBuildProof
