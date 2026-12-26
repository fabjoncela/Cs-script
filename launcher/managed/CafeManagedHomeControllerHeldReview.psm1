#Requires -Version 5.1
# Private exact held-input review. Never installs or executes the helper,
# invokes a scheduler, or accepts a candidate-provided verification policy.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Proof=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking
function Get-CafeControllerMaintenanceAssetLimits {
    return @{'CafeManagedUpdateHost.exe'=8MB;'controller-proof.jsonl'=4MB;
        'CafeHomeControllerMaintenanceHelper.exe'=8MB;'controller-maintenance-helper-proof.jsonl'=4MB}
}
function Get-CafeControllerMaintenanceReviewPolicy([string]$Version,[string]$Source){
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
    if($Source -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Exact source required.'}
    return @{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml';
        sourceRef=('refs/tags/cafe-github-home-v'+$Version);sourceSha=$Source;signerSha=$Source}
}
function Open-CafeControllerMaintenanceHeldReview([string]$Root,$Record,$Current,$Candidate,[string]$Directory){
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    $keep=$false
    try{
        # Caller must be the independently verified local controller; these
        # are its committed boot coordinates, never dashboard data.
        if($Record.controller -cne $Current.Digest -or $Record.owner -cne $Current.Owner -or
           $Current.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or $Candidate.SourceSha -cnotmatch '\A[a-f0-9]{40}\z' -or
           $Candidate.Status -cne 'ControllerReleaseLocatedNotVerified' -or $Candidate.Family -cne 'HomeController' -or
           $Candidate.Tag -cne ('cafe-github-home-controller-v'+$Candidate.Version) -or
           $Candidate.BuildRef -cne ('refs/tags/cafe-github-home-v'+$Candidate.Version)){
            throw 'Wrong reviewed controller coordinates.'
        }
        $currentPolicy=Get-CafeControllerMaintenanceReviewPolicy $Current.Version $Current.SourceSha
        $candidatePolicy=Get-CafeControllerMaintenanceReviewPolicy $Candidate.Version $Candidate.SourceSha
        if([version]$Candidate.Version -le [version]$Current.High){throw 'Controller replay floor refused.'}
        $expected=Join-Path $Root ('controller-maintenance-review\'+$Candidate.Version)
        if($Directory -ine $expected){throw 'Unexpected controller review directory.'}
        $currentDirectory=Join-Path $Root ('controller-maintenance-current\'+$Current.Version)
        $currentProof=Join-Path $currentDirectory 'controller-proof.jsonl'
        # The running helper must be from the authenticated CURRENT release,
        # never the candidate's helper before its controller is confirmed.
        $currentHelper=Join-Path $currentDirectory 'CafeHomeControllerMaintenanceHelper.exe'
        $currentHelperProof=Join-Path $currentDirectory 'controller-maintenance-helper-proof.jsonl'
        if($Current.HelperDigest -cnotmatch '\A[a-f0-9]{64}\z' -or $Current.HelperProofDigest -cnotmatch '\A[a-f0-9]{64}\z'){
            throw 'No independently authenticated current helper binding.'
        }
        $entry=Join-Path $Root 'entry\CafeManagedUpdateHost.exe'
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $trust=Join-Path $local 'CafeLauncher\GitHubTrust\Home'
        if($Record.verifierPath -ine (Join-Path $trust 'gh.exe') -or
           $Record.rootPath -ine (Join-Path $trust 'trusted-root.jsonl')){throw 'Wrong independent verifier coordinates.'}
        $limits=Get-CafeControllerMaintenanceAssetLimits
        if(@($Candidate.Assets.Keys).Count -ne $limits.Count){throw 'Exact separate helper proof required.'}
        & $script:Core {param($d) Assert-CafeManagedPath $d -Directory} $Directory
        $files=@([IO.Directory]::EnumerateFileSystemEntries($Directory)|ForEach-Object {[IO.Path]::GetFileName($_)})
        if($files.Count -ne $limits.Count -or @($files|Where-Object {$_ -cnotin $limits.Keys}).Count){throw 'Unexpected held review inventory.'}
        $proofs=& $script:Proof {
            param($r,$current,$cp,$candidate,$np,$directory,$limits,$entry,$currentProof,$currentHelper,$currentHelperProof,$trust,$held)
            $null=Hold-CafeAttestedInput $r.verifierPath 'gh.exe' 128MB $r.verifier $held
            $null=Hold-CafeAttestedInput $r.rootPath 'trusted-root.jsonl' 2MB $r.root $held
            $sig=Get-AuthenticodeSignature -LiteralPath $r.verifierPath
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){
                throw 'Independent verifier signature refused.'
            }
            $currentImage=Hold-CafeAttestedInput $entry 'CafeManagedUpdateHost.exe' 8MB $current.Digest $held
            $oldProof=[IO.FileStream]::new((Assert-CafeAttestedInput $currentProof 'controller-proof.jsonl'),'Open','Read','Read')
            $held.Add($oldProof)
            if($oldProof.Length -lt 1 -or $oldProof.Length -gt 4MB){throw 'Current controller proof bound exceeded.'}
            $null=Hold-CafeAttestedInput $currentHelper 'CafeHomeControllerMaintenanceHelper.exe' 8MB $current.HelperDigest $held
            $null=Hold-CafeAttestedInput $currentHelperProof 'controller-maintenance-helper-proof.jsonl' 4MB $current.HelperProofDigest $held
            $paths=@{}
            foreach($name in $limits.Keys){
                $asset=$candidate.Assets[$name]
                $path=Join-Path $directory $name
                $lease=Hold-CafeAttestedInput $path $name $limits[$name] $asset.Sha256 $held
                if($lease.Length -ne $asset.Bytes){throw 'Controller release byte count changed.'}
                $paths[$name]=$path
            }
            foreach($subject in @(
                @($cp,$entry,$currentProof),
                @($cp,$currentHelper,$currentHelperProof),
                @($np,$paths['CafeManagedUpdateHost.exe'],$paths['controller-proof.jsonl']),
                @($np,$paths['CafeHomeControllerMaintenanceHelper.exe'],$paths['controller-maintenance-helper-proof.jsonl'])
            )){
                if(-not (Invoke-CafeAttestationVerifier $r.verifierPath (Get-CafeAttestationArguments $subject[0] $subject[1] $r.rootPath $subject[2]) $trust)){
                    throw 'Independent exact subject proof refused.'
                }
            }
            return $true
        } $Record $Current $currentPolicy $Candidate $candidatePolicy $Directory $limits $entry $currentProof $currentHelper $currentHelperProof $trust $held
        if($proofs -isnot [bool] -or -not $proofs){throw 'Held controller proof unavailable.'}
        $result=[pscustomobject]@{Status='ControllerMaintenanceInputsVerifiedHeldNotActivated';Version=$Candidate.Version;SourceSha=$Candidate.SourceSha;
            ControllerSha=$Candidate.Assets['CafeManagedUpdateHost.exe'].Sha256;ControllerProofSha256=$Candidate.Assets['controller-proof.jsonl'].Sha256;HelperSha=$Candidate.Assets['CafeHomeControllerMaintenanceHelper.exe'].Sha256;
            HelperProofSha256=$Candidate.Assets['controller-maintenance-helper-proof.jsonl'].Sha256;
            CurrentSha=$Current.Digest;CurrentHelperSha=$Current.HelperDigest;CurrentHelperPath=$currentHelper;Directory=$Directory;Handles=$held}
        $result|Add-Member ScriptMethod Dispose {foreach($h in $this.Handles){$h.Dispose()}}
        $keep=$true
        return $result
    }finally{if(-not $keep){foreach($handle in $held){$handle.Dispose()}}}
}
Export-ModuleMember -Function @()
