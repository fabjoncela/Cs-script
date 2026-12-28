#Requires -Version 5.1
# Manual, offline measurement against independently approved GitHub build proof.
# Does not launch a payload, discover releases, enroll trust, or read the live slot.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ReleaseDirectory,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$MinimumVersion,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$SourceSha,
    [Parameter(Mandatory)][string]$VerifierPath,
    [Parameter(Mandatory)][string]$TrustedRootPath,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
    [ValidateRange(1,10)][int]$Iterations=5
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$entry=[Diagnostics.Stopwatch]::StartNew()
$process=[Diagnostics.Process]::GetCurrentProcess()
try{$processAge=[long]([DateTime]::UtcNow-$process.StartTime.ToUniversalTime()).TotalMilliseconds}finally{$process.Dispose()}
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$importMs=$entry.ElapsedMilliseconds
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$fixture=Join-Path $parent ('CafeProofMeasurement-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($fixture)
function Reject-ProofMeasurement([scriptblock]$Action,[string]$Label){
    $rejected=$false
    try{$unexpected=& $Action;if($unexpected){$unexpected.Dispose()}}catch{$rejected=$true}
    if(-not $rejected){throw ('Accepted modified proof measurement fixture: '+$Label)}
    [pscustomobject]@{Test=$Label;Result='Rejected'}|ConvertTo-Json -Compress
}
try{
    $null=[IO.Directory]::CreateDirectory((Join-Path $fixture 'trust'))
    $slotDir=Join-Path $fixture ('cafe-home-runtime-'+$Version)
    # Validate the version/source before interpolating a fixture path.
    $policy=& $m {param($v,$f,$s) Get-CafeGitHubRuntimePolicy Home $v $f $s} $Version $MinimumVersion $SourceSha
    $null=[IO.Directory]::CreateDirectory($slotDir)
    $verifier=Join-Path $fixture 'trust\gh.exe'
    $trustedRoot=Join-Path $fixture 'trust\trusted-root.jsonl'
    [IO.File]::Copy([IO.Path]::GetFullPath($VerifierPath),$verifier)
    [IO.File]::Copy([IO.Path]::GetFullPath($TrustedRootPath),$trustedRoot)
    foreach($leaf in @('cafe-home-runtime.manifest.json','cafe-home-runtime.zip','runtime-proof.jsonl')){
        [IO.File]::Copy((Join-Path ([IO.Path]::GetFullPath($ReleaseDirectory)) $leaf),(Join-Path $slotDir $leaf))
    }
    $inputs=@{Family='Home';Version=$Version;MinimumVersion=$MinimumVersion;SourceSha=$SourceSha;ReleaseDirectory=$slotDir;
        VerifierPath=$verifier;TrustedRootPath=$trustedRoot;IndependentVerifierSha256=$IndependentVerifierSha256;
        IndependentRootSha256=$IndependentRootSha256}
    [pscustomobject]@{Stage='ProcessInitialization';ProcessAgeAtEntryMs=$processAge;ModuleImportMs=$importMs}|ConvertTo-Json -Compress
    # Use the real verification policy, held inputs and closed ZIP reader. No
    # unsigned archive is extracted and no caller-selected payload is executed.
    for($i=1;$i -le $Iterations;$i++){
        $measurement=& $m {
            param($arguments,$policy)
            $held=[Collections.Generic.List[IO.FileStream]]::new();$total=[Diagnostics.Stopwatch]::StartNew()
            try{
                $ms=& $script:TrustModule {
                    param($a,$h)
                    $t=[Diagnostics.Stopwatch]::StartNew()
                    $null=Hold-CafeAttestedInput $a.VerifierPath 'gh.exe' 128MB $a.IndependentVerifierSha256 $h
                    $hashMs=$t.ElapsedMilliseconds;$t.Restart()
                    $null=Hold-CafeAttestedInput $a.TrustedRootPath 'trusted-root.jsonl' 2MB $a.IndependentRootSha256 $h
                    $rootMs=$t.ElapsedMilliseconds;$t.Restart()
                    $sig=Get-AuthenticodeSignature -LiteralPath $a.VerifierPath
                    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Trusted Windows verifier signature required.'}
                    @{VerifierHashMs=$hashMs;RootHashMs=$rootMs;AuthenticodeMs=$t.ElapsedMilliseconds}
                } $arguments $held
                $t=[Diagnostics.Stopwatch]::StartNew()
                $manifest=Hold-CafeRuntimeFile (Join-Path $arguments.ReleaseDirectory 'cafe-home-runtime.manifest.json') 'cafe-home-runtime.manifest.json' 8KB $held
                $package=Hold-CafeRuntimeFile (Join-Path $arguments.ReleaseDirectory 'cafe-home-runtime.zip') 'cafe-home-runtime.zip' 16MB $held
                $proof=Hold-CafeRuntimeFile (Join-Path $arguments.ReleaseDirectory 'runtime-proof.jsonl') 'runtime-proof.jsonl' 4MB $held
                $ms.OpenProofInputsMs=$t.ElapsedMilliseconds;$t.Restart()
                $ok=& $script:TrustModule {param($a,$p,$m,$z,$b) Invoke-CafeRuntimeAttestationVerifierPair $a.VerifierPath $p $m $z $a.TrustedRootPath $b ([IO.Path]::GetDirectoryName($a.VerifierPath))} $arguments $policy $manifest.Name $package.Name $proof.Name
                if($ok -isnot [bool] -or -not $ok){throw 'GitHub proof rejected.'}
                $ms.ParallelProofMs=$t.ElapsedMilliseconds;$t.Restart()
                $manifestBytes=Get-CafeRuntimeBytes $manifest;$packageBytes=Get-CafeRuntimeBytes $package;$null=Get-CafeRuntimeBytes $proof
                $ms.ReadProofInputsMs=$t.ElapsedMilliseconds;$t.Restart()
                $null=Assert-CafeRuntimeInventory $manifestBytes $packageBytes $policy $arguments.Version
                $ms.ClosedInventoryMs=$t.ElapsedMilliseconds;$ms.TotalMs=$total.ElapsedMilliseconds
                [pscustomobject]$ms
            }finally{foreach($h in $held){$h.Dispose()}}
        } $inputs $policy
        $measurement|Add-Member NoteProperty Iteration $i
        $measurement|ConvertTo-Json -Compress
    }
    # Materialize ONLY the exact verified bytes, using the actual full intake
    # verifier again, then exercise the production retained-slot path.
    $verified=& $m {param($a) Open-CafeGitHubRuntimeInputs @a} $inputs
    foreach($leaf in @('cafe.bat','HomeRemote.ps1')){[IO.File]::WriteAllBytes((Join-Path $slotDir $leaf),$verified.Payload[$leaf])}
    & $m {param($f) $script:ProofMeasurementRoot=$f;function script:Get-CafePublishedRuntimeIntakeRoot([string]$Family,[switch]$ReadOnly){if($Family -cne 'Home' -or -not $ReadOnly){throw 'Unexpected measurement path.'};$script:ProofMeasurementRoot}} $fixture
    $slotArgs=$inputs.Clone();$slotArgs.Remove('ReleaseDirectory');$slotArgs.Remove('SourceSha');$slotArgs.ApprovedSourceSha=$SourceSha
    for($i=1;$i -le $Iterations;$i++){
        $timer=[Diagnostics.Stopwatch]::StartNew();$slot=Open-CafePublishedGitHubRuntimeSlot @slotArgs
        try{
            $elapsed=$timer.ElapsedMilliseconds
            if($slot.Status -cne 'RetainedProofVerifiedHeld' -or $slot.Handles.Count -ne 5){throw 'Expected exact retained proof slot.'}
            foreach($h in $slot.Handles){
                $blocked=$false
                try{$write=[IO.FileStream]::new($h.Name,'Open','Write','ReadWrite');$write.Dispose()}catch [IO.IOException]{$blocked=$true}
                if(-not $blocked){throw 'Exact proof/launcher file was writable while held.'}
            }
            [pscustomobject]@{Stage='RetainedSlot';Iteration=$i;ElapsedMs=$elapsed;HeldInputs=$slot.Handles.Count}|ConvertTo-Json -Compress
        }finally{$slot.Dispose()}
    }
    foreach($leaf in @('cafe.bat','HomeRemote.ps1','cafe-home-runtime.zip','cafe-home-runtime.manifest.json','runtime-proof.jsonl')){
        $path=Join-Path $slotDir $leaf;$original=[IO.File]::ReadAllBytes($path)
        $bad=[byte[]]$original.Clone();$bad[0]=$bad[0] -bxor 1
        [IO.File]::WriteAllBytes($path,$bad)
        try{Reject-ProofMeasurement {Open-CafePublishedGitHubRuntimeSlot @slotArgs} $leaf}
        finally{[IO.File]::WriteAllBytes($path,$original)}
    }
    $wrong=$slotArgs.Clone();$wrong.ApprovedSourceSha=if($SourceSha -ceq ('1'*40)){'2'*40}else{'1'*40}
    Reject-ProofMeasurement {Open-CafePublishedGitHubRuntimeSlot @wrong} 'Wrong source'
    $wrong=$slotArgs.Clone();$wrong.IndependentVerifierSha256=if($IndependentVerifierSha256 -ceq ('1'*64)){'2'*64}else{'1'*64}
    Reject-ProofMeasurement {Open-CafePublishedGitHubRuntimeSlot @wrong} 'Wrong verifier hash'
    $wrong=$slotArgs.Clone();$wrong.IndependentRootSha256=if($IndependentRootSha256 -ceq ('1'*64)){'2'*64}else{'1'*64}
    Reject-ProofMeasurement {Open-CafePublishedGitHubRuntimeSlot @wrong} 'Wrong root hash'
    $slot=Open-CafePublishedGitHubRuntimeSlot @slotArgs
    try{if($slot.Status -cne 'RetainedProofVerifiedHeld'){throw 'Restored exact bytes were not verified.'}}finally{$slot.Dispose()}
    [pscustomobject]@{Stage='FinalFreshProof';Result='Passed'}|ConvertTo-Json -Compress
}finally{
    # Only our own unique scratch fixture can be removed.
    $resolved=(Resolve-Path -LiteralPath $fixture).ProviderPath
    if([IO.Path]::GetDirectoryName($resolved) -ine $parent -or [IO.Path]::GetFileName($resolved) -cnotmatch '\ACafeProofMeasurement-[a-f0-9]{32}\z'){throw 'Refusing unexpected measurement cleanup path.'}
    # A just-exited attestation verifier or scanner can briefly retain the
    # copied gh.exe. Retry only this exact validated scratch path, then keep
    # the failure visible if cleanup still cannot complete.
    for($attempt=1;$attempt -le 5;$attempt++){
        try{Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction Stop;break}
        catch [System.UnauthorizedAccessException]{if($attempt -eq 5){throw};Start-Sleep -Milliseconds 200}
        catch [System.IO.IOException]{if($attempt -eq 5){throw};Start-Sleep -Milliseconds 200}
    }
}
