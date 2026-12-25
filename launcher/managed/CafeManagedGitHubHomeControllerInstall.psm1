#Requires -Version 5.1
# Independently trusted local installer. Never run this module from its input package.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Proof=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerAttestation.psm1') -PassThru -DisableNameChecking

function Get-CafeHomeControllerProofPolicy([string]$Version,[string]$SourceSha) {
    $null=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
    if($SourceSha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Missing independently approved source revision.'}
    return [pscustomobject]@{repository='fabjoncela/Cs-script';workflow='.github/workflows/cafe-managed-github-release.yml'
        sourceRef=('refs/tags/cafe-github-home-v'+$Version);sourceSha=$SourceSha;signerSha=$SourceSha}
}

function Test-CafeControllerMaintenanceV2([byte[]]$Bytes) {
    # Only called after verifying the exact executable's GitHub proof.
    # Reflection-only metadata inspection must never run controller code.
    try{
        $image=[Reflection.Assembly]::ReflectionOnlyLoad($Bytes)
        return (@($image.GetManifestResourceNames()|Where-Object {$_ -ceq 'CafeHomeController.Maintenance.v2'}).Count -eq 1)
    }catch{return $false}
}

function Install-CafeVerifiedHomeControllerBytes([string]$Entry,[byte[]]$Bytes) {
    return & $script:Core {
        param($directory,$image)
        $directory=Get-CafeManagedLocalPath $directory
        Assert-CafeManagedPath $directory -Directory -MayBeMissing
        if($image.Length -lt 64 -or $image.Length -gt 8MB -or $image[0] -ne 77 -or $image[1] -ne 90){
            throw 'Invalid native Home controller image.'
        }
        $null=[IO.Directory]::CreateDirectory($directory)
        Assert-CafeManagedPath $directory -Directory
        $target=Join-Path $directory 'CafeManagedUpdateHost.exe'
        Assert-CafeManagedPath $target -MayBeMissing
        $digest=Get-CafeManagedSHA $image
        $existing=$null
        $temp=Join-Path $directory ('.controller-'+[guid]::NewGuid().ToString('N'))
        $ownsTemp=$false
        try{
            try{$existing=[IO.FileStream]::new($target,'Open','Read','Read')}
            catch [IO.FileNotFoundException] {}
            if($existing){
                if($existing.Length -ne $image.Length -or
                    (Get-CafeManagedSHA (Read-CafeManagedExactStream $existing ([int]$existing.Length))) -cne $digest){
                    throw 'A different Home controller is already installed. No files were replaced.'
                }
                return [pscustomobject]@{Status='ControllerAlreadyStaged';ControllerSha256=$digest}
            }
            $held=[IO.FileStream]::new($temp,'CreateNew','Write','None')
            $ownsTemp=$true
            try{$held.Write($image,0,$image.Length);$held.Flush($true)}finally{$held.Dispose()}
            Assert-CafeManagedPath $target -MayBeMissing
            # Create-only atomic publication: a concurrent install cannot be overwritten.
            [IO.File]::Move($temp,$target)
            $ownsTemp=$false
            return [pscustomobject]@{Status='ControllerStagedNotActivated';ControllerSha256=$digest}
        }finally{
            if($existing){$existing.Dispose()}
            if($ownsTemp){[IO.File]::Delete($temp)}
        }
    } $Entry $Bytes
}

function Install-CafeGitHubHomeController {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$ControllerPath,[Parameter(Mandatory)][string]$ProofPath,
        [Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][string]$IndependentVerifierSha256,[Parameter(Mandatory)][string]$IndependentRootSha256,
        [Parameter(Mandatory)][switch]$ExplicitConsent, [switch]$VerifyOnly
    )
    if(-not $ExplicitConsent -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotAuthorized'}
    $owner=[Security.Principal.WindowsIdentity]::GetCurrent()
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($self.SessionId -eq 0 -or -not $owner.IsAuthenticated -or $owner.IsSystem -or
           ([Security.Principal.WindowsPrincipal]::new($owner)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'NotAuthorized'}
    }finally{$self.Dispose();$owner.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){return 'NotAuthorized'}
    $cafe=Join-Path $local 'CafeLauncher'
    try{
        $eligible=& $script:Core {
            param($root)
            $settings=Read-CafeManagedBytes (Join-Path $root 'DeviceSettings.json') 64KB
            $homeEligibility=[Text.UTF8Encoding]::new($false,$true).GetString($settings)|ConvertFrom-Json
            if($homeEligibility.Environment -cne 'HomePC'){return $false}
            $remote=Join-Path $root 'HomeRemote'
            Assert-CafeManagedPath (Join-Path $remote 'Device.json')
            $revoke=Join-Path $remote 'UnpairPending'
            Assert-CafeManagedPath $revoke -MayBeMissing
            return (-not [IO.File]::Exists($revoke))
        } $cafe
        if($eligible -isnot [bool] -or -not $eligible){return 'NotEligible'}
    }catch{return 'NotEligible'}
    $policy=Get-CafeHomeControllerProofPolicy $Version $ApprovedSourceSha
    if(-not $PSCmdlet.ShouldProcess('Cafe Home Agent','Stage the GitHub-verified Windows controller without switching startup')){return 'NotAuthorized'}
    $trust=Join-Path $local 'CafeLauncher\GitHubTrust\Home'
    $entry=Join-Path $local 'CafeLauncher\Managed\entry'
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $image=& $script:Proof {
            param($path,$bundle,$pins,$policy,$trust,$leases)
            $exe=Join-Path $trust 'gh.exe';$root=Join-Path $trust 'trusted-root.jsonl'
            $null=Hold-CafeAttestedInput $exe 'gh.exe' 128MB $pins[0] $leases
            $null=Hold-CafeAttestedInput $root 'trusted-root.jsonl' 2MB $pins[1] $leases
            $sig=Get-AuthenticodeSignature -LiteralPath $exe
            if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Trusted GitHub CLI Windows signature required.'}
            $controller=[IO.FileStream]::new((Assert-CafeAttestedInput $path 'CafeManagedUpdateHost.exe'),'Open','Read','Read')
            $leases.Add($controller)
            $proof=[IO.FileStream]::new((Assert-CafeAttestedInput $bundle 'controller-proof.jsonl'),'Open','Read','Read')
            $leases.Add($proof)
            if($controller.Length -lt 64 -or $controller.Length -gt 8MB -or $proof.Length -lt 1 -or $proof.Length -gt 4MB){
                throw 'Unexpected Home controller or proof size.'
            }
            if(-not (Invoke-CafeAttestationVerifier $exe (Get-CafeAttestationArguments $policy $path $root $bundle) $trust)){
                throw 'Home controller GitHub build proof was rejected.'
            }
            return $controller
        } $ControllerPath $ProofPath @($IndependentVerifierSha256,$IndependentRootSha256) $policy $trust $handles
        $bytes=& $script:Core {param($h) ,(Read-CafeManagedExactStream $h ([int]$h.Length))} $image
        if($VerifyOnly){
            $hash=& $script:Core {param($b) Get-CafeManagedSHA $b} $bytes
            return [pscustomobject]@{Status='HomeControllerProofVerified';Version=$Version;SourceSha=$ApprovedSourceSha;ControllerSha256=$hash;ImageBytes=[byte[]]$bytes;MaintenanceV2=(Test-CafeControllerMaintenanceV2 $bytes)}
        }
        return Install-CafeVerifiedHomeControllerBytes $entry $bytes
    }finally{foreach($handle in $handles){$handle.Dispose()}}
}

Export-ModuleMember -Function Install-CafeGitHubHomeController
