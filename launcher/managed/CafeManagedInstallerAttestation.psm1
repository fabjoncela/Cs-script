#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Assert-CafeAttestedInput([string]$Path,[string]$Name) {
    if($Path -cnotmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$' -or [IO.Path]::GetFullPath($Path) -ine $Path -or
       [IO.Path]::GetFileName($Path) -cne $Name -or
       ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){
        throw 'Invalid local Cafe verification input.'
    }
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $a=[IO.File]::GetAttributes($p)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
           [bool]($a -band [IO.FileAttributes]::Directory) -ne ($p -ine $Path)){
            throw 'Redirected verification input.'
        }
    }
    return $Path
}
function Hold-CafeAttestedInput([string]$Path,[string]$Name,[long]$Limit,[string]$Digest,$Handles) {
    $file=[IO.FileStream]::new((Assert-CafeAttestedInput $Path $Name),'Open','Read','Read')
    $Handles.Add($file)
    if($file.Length -lt 1 -or $file.Length -gt $Limit){throw 'Unexpected Cafe verification input length.'}
    if($Digest -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing authenticated input digest.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($sha.ComputeHash($file)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    if($actual -cne $Digest){throw 'Cafe verification input differs from the approved bytes.'}
    $file.Position=0
    return $file
}
function Read-CafeAttestationPolicy($Stream,[string]$ExpectedVersion,[string]$ArtifactSha,[string]$PublisherSha) {
    $reader=[IO.StreamReader]::new($Stream,[Text.UTF8Encoding]::new($false,$true),$false,1024,$true)
    try{$p=$reader.ReadToEnd() | ConvertFrom-Json -ErrorAction Stop}
    finally{$reader.Dispose()}
    $fields=@('version','repository','workflow','sourceRef','sourceSha','signerSha','installerSha','publisherSha','verifierSha','rootSha','proofSha')
    if($null -eq $p -or $p -isnot [pscustomobject] -or
       @($p.PSObject.Properties).Count -ne $fields.Count){throw 'Invalid Cafe approval policy.'}
    foreach($f in $fields){
        if($f -cnotin $p.PSObject.Properties.Name -or $p.$f -isnot [string]){throw 'Invalid Cafe approval field.'}
    }
    if($ExpectedVersion -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or
       $p.version -cne $ExpectedVersion -or $p.repository -cne 'fabjoncela/Cs-script' -or
       $p.workflow -cne '.github/workflows/cafe-managed-setup-release.yml' -or
       $p.sourceRef -cne ('refs/tags/cafe-managed-setup-v'+$ExpectedVersion) -or
       $p.installerSha -cne $ArtifactSha -or $p.publisherSha -cne $PublisherSha){throw 'Unexpected Cafe release or workflow.'}
    foreach($f in @('sourceSha','signerSha')){
        if($p.$f -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Missing immutable Cafe commit identity.'}
    }
    foreach($f in @('installerSha','publisherSha','verifierSha','rootSha','proofSha')){
        if($p.$f -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing approved verification digest.'}
    }
    return $p
}
function Get-CafeAttestationArguments($Policy,[string]$Artifact,[string]$Root,[string]$Proof) {
    return @('attestation','verify',('"'+$Artifact+'"'),'--bundle',('"'+$Proof+'"'),'--custom-trusted-root',('"'+$Root+'"'),
        '--repo',$Policy.repository,'--signer-workflow',($Policy.repository+'/'+$Policy.workflow),'--signer-digest',$Policy.signerSha,
        '--source-ref',$Policy.sourceRef,'--source-digest',$Policy.sourceSha,
        '--cert-oidc-issuer','https://token.actions.githubusercontent.com','--predicate-type','https://slsa.dev/provenance/v1',
        '--deny-self-hosted-runners','--hostname','github.com')
}
function Start-CafeAttestationVerifierProcess([string]$Verifier,[string[]]$Arguments,[string]$Folder) {
    $start=[Diagnostics.ProcessStartInfo]::new($Verifier,($Arguments -join ' '))
    $start.WorkingDirectory=$Folder
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardInput=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $systemRoot=[IO.Path]::GetDirectoryName([Environment]::SystemDirectory)
    $e=$start.EnvironmentVariables
    $e.Clear()
    $e['SystemRoot']=$systemRoot
    $e['WINDIR']=$systemRoot
    $e['GH_CONFIG_DIR']=Join-Path $Folder ('.verify-'+[guid]::NewGuid().ToString('N'))
    $e['GH_PROMPT_DISABLED']='1'
    $e['GH_NO_UPDATE_NOTIFIER']='1'
    $e['GH_NO_EXTENSION_UPDATE_NOTIFIER']='1'
    $e['HOME']=$Folder
    $e['USERPROFILE']=$Folder
    $e['TEMP']=$Folder
    $e['TMP']=$Folder
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $process=[Diagnostics.Process]::Start($start)
    if(-not $process){return}
    try{
        $process.StandardInput.Close()
        $process.BeginOutputReadLine()
        $process.BeginErrorReadLine()
        return @{Process=$process;Clock=$clock}
    }catch{
        Stop-CafeAttestationVerifierProcess @{Process=$process;Clock=$clock}
        throw
    }
}

function Wait-CafeAttestationVerifierProcess($Verifier,[ValidateRange(1,45000)][int]$TimeoutMilliseconds=45000){
    if(-not $Verifier){return $false}
    $remaining=[int][Math]::Max(0,($TimeoutMilliseconds-$Verifier.Clock.ElapsedMilliseconds))
    if(-not $Verifier.Process.WaitForExit($remaining)){return $false}
    return ($Verifier.Process.ExitCode -eq 0)
}

function Stop-CafeAttestationVerifierProcess($Verifier){
    if(-not $Verifier){return}
    try{
        if(-not $Verifier.Process.HasExited){
            try{$Verifier.Process.Kill();$null=$Verifier.Process.WaitForExit(3000)}catch{}
        }
    }finally{$Verifier.Process.Dispose()}
}

function Invoke-CafeAttestationVerifier([string]$Verifier,[string[]]$Arguments,[string]$Folder) {
    $running=Start-CafeAttestationVerifierProcess $Verifier $Arguments $Folder
    try{return (Wait-CafeAttestationVerifierProcess $running)}
    finally{Stop-CafeAttestationVerifierProcess $running}
}

function Invoke-CafeRuntimeAttestationVerifierPair([string]$Verifier,$Policy,[string]$Manifest,[string]$Package,[string]$Root,[string]$Proof,[string]$Folder) {
    # Each subject gets its own complete, exact gh invocation. Both read the
    # held verifier/root/bundle/artifact files and have isolated config dirs.
    # Start both before waiting; never accept one proof as the other.
    $manifestCheck=$null;$packageCheck=$null
    try{
        $manifestCheck=Start-CafeAttestationVerifierProcess $Verifier (Get-CafeAttestationArguments $Policy $Manifest $Root $Proof) $Folder
        if(-not $manifestCheck){return $false}
        $packageCheck=Start-CafeAttestationVerifierProcess $Verifier (Get-CafeAttestationArguments $Policy $Package $Root $Proof) $Folder
        if(-not $packageCheck){return $false}
        if(-not (Wait-CafeAttestationVerifierProcess $manifestCheck)){return $false}
        return (Wait-CafeAttestationVerifierProcess $packageCheck)
    }finally{
        # Failure, timeout or interruption never leaves an unobserved verifier
        # running after its held artifact files are released.
        try{Stop-CafeAttestationVerifierProcess $packageCheck}
        finally{Stop-CafeAttestationVerifierProcess $manifestCheck}
    }
}
function Start-CafeAttestedSetup([string]$Path) {
    $start=[Diagnostics.ProcessStartInfo]::new($Path)
    $start.WorkingDirectory=[IO.Path]::GetDirectoryName($Path)
    $start.UseShellExecute=$false
    $process=[Diagnostics.Process]::Start($start)
    if(-not $process){throw 'Could not start verified Cafe installer.'}
    $process.Dispose()
    return 'InstallerStarted'
}

function Invoke-CafeAttestedInstaller {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$InstallerPath,[Parameter(Mandatory)][string]$ExpectedVersion,
          [Parameter(Mandatory)][string]$AuthenticatedArtifactSha256,[Parameter(Mandatory)][string]$IndependentPolicySha256,
          [Parameter(Mandatory)][string]$IndependentPublisherSha256)
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return 'NotEligible'}
    if(-not $PSCmdlet.ShouldProcess('The current Windows account','Run the Cafe installer after verifying GitHub build proof')){return 'NotApproved'}
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        # Handles deny write/delete sharing from verification through creation.
        $null=Hold-CafeAttestedInput $InstallerPath 'CafeManagedSetup.exe' 32MB $AuthenticatedArtifactSha256 $held
        $folder=[IO.Path]::GetDirectoryName($InstallerPath)
        $policy=Hold-CafeAttestedInput (Join-Path $folder 'setup-policy.json') 'setup-policy.json' 8192 $IndependentPolicySha256 $held
        $p=Read-CafeAttestationPolicy $policy $ExpectedVersion $AuthenticatedArtifactSha256 $IndependentPublisherSha256
        $gh=Join-Path $folder 'gh.exe'
        $root=Join-Path $folder 'trusted-root.jsonl'
        $proof=Join-Path $folder 'setup-proof.jsonl'
        $null=Hold-CafeAttestedInput $gh 'gh.exe' 128MB $p.verifierSha $held
        $null=Hold-CafeAttestedInput $root 'trusted-root.jsonl' 2MB $p.rootSha $held
        $null=Hold-CafeAttestedInput $proof 'setup-proof.jsonl' 4MB $p.proofSha $held
        $sig=Get-AuthenticodeSignature -LiteralPath $gh
        if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){
            throw 'The approved GitHub CLI must have a valid Windows publisher signature.'
        }
        if(-not (Invoke-CafeAttestationVerifier $gh (Get-CafeAttestationArguments $p $InstallerPath $root $proof) $folder)){
            throw 'Cafe GitHub build proof could not be verified.'
        }
        return (Start-CafeAttestedSetup $InstallerPath)
    }finally{foreach($handle in $held){$handle.Dispose()}}
}

Export-ModuleMember -Function Invoke-CafeAttestedInstaller
