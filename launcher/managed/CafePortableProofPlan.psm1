#Requires -Version 5.1
Set-StrictMode -Version Latest
$script:ProofTag='refs/tags/cafe-portable-transition-v2026.12.19.14-to-v2026.12.19.15'
$script:ProofWorkflow='fabjoncela/Cs-script/.github/workflows/cafe-portable-transition-attest.yml@'+$script:ProofTag
$script:SeedDigest='e43981deae810c6eb9cffed3bcf15e6ed9cc3c0f15385a542a98024d3bea0d63'
$script:TargetDigest='9db65f10558a3f1a2f51ff620e67d663acc67efa5e37234bad21ed381a4fbbd5'
function Confirm-CafePortableProofGate {
    [CmdletBinding()]
    param([string]$Repository,[string]$EventName,[string]$Ref,[string]$WorkflowRef,
          [string]$Commit,[string]$WorkflowCommit,[string]$ReviewedCommit,
          [string]$ApprovedSeedSha256,[string]$ApprovedTargetSha256,[string]$Confirmation)
    if($Repository -cne 'fabjoncela/Cs-script' -or $EventName -cne 'workflow_dispatch' -or
       $Ref -cne $script:ProofTag -or $WorkflowRef -cne $script:ProofWorkflow -or
       $Commit -cnotmatch '\A[a-f0-9]{40}\z' -or $Commit -cne $WorkflowCommit -or $Commit -cne $ReviewedCommit -or
       $ApprovedSeedSha256 -cne $script:SeedDigest -or $ApprovedTargetSha256 -cne $script:TargetDigest -or
       $Confirmation -cne 'APPROVE EXACT .14 TO .15 PORTABLE PROOF ONLY'){
        throw 'Submission is not the exact independently approved portable attestation build.'
    }
    return $true
}
function Assert-CafePortableProofPair {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Seed,[Parameter(Mandatory)][string]$Target)
    foreach($item in @(@($Seed,$script:SeedDigest,989166),@($Target,$script:TargetDigest,988305))){
        $path=[IO.Path]::GetFullPath($item[0])
        for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){
                throw 'Portable attestation subjects may not use redirected files.'
            }
        }
        $file=Get-Item -LiteralPath $path -ErrorAction Stop
        if($file.PSIsContainer -or $file.Length -ne $item[2] -or
           (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -cne $item[1]){
            throw 'Portable attestation subject is not the independently approved exact role and digest.'
        }
    }
}
Export-ModuleMember -Function Confirm-CafePortableProofGate,Assert-CafePortableProofPair
