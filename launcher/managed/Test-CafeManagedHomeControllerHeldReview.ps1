#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Inert exact subject bytes with deliberately mocked verifier. No network.
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeControllerHeldReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
try{
    $mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerHeldReview.psm1') -PassThru -Force -DisableNameChecking
    & $mod {
        param($root)
        $currentVersion='2026.12.24.13';$version='2026.12.24.14'
        $dir=Join-Path $root ('controller-maintenance-review\'+$version)
        $currentDir=Join-Path $root ('controller-maintenance-current\'+$currentVersion)
        foreach($d in @($dir,$currentDir,(Join-Path $root 'entry'))){$null=[IO.Directory]::CreateDirectory($d)}
        $entry=Join-Path $root 'entry\CafeManagedUpdateHost.exe'
        [IO.File]::WriteAllBytes($entry,[byte[]](1..128))
        [IO.File]::WriteAllBytes((Join-Path $currentDir 'controller-proof.jsonl'),[byte[]](11..29))
        $helper=Join-Path $currentDir 'CafeHomeControllerMaintenanceHelper.exe'
        $helperProof=Join-Path $currentDir 'controller-maintenance-helper-proof.jsonl'
        [IO.File]::WriteAllBytes($helper,[byte[]](17..79))
        [IO.File]::WriteAllBytes($helperProof,[byte[]](31..59))
        $assets=@{};$i=0
        foreach($name in (Get-CafeControllerMaintenanceAssetLimits).Keys){
            $i++;$path=Join-Path $dir $name
            [IO.File]::WriteAllBytes($path,[byte[]]($i..($i+127)))
            $assets[$name]=@{Sha256=(Get-FileHash $path).Hash.ToLowerInvariant();Bytes=[long]128}
        }
        $digest=(Get-FileHash $entry).Hash.ToLowerInvariant()
        $current=@{Owner='fixture';Version=$currentVersion;SourceSha=('a'*40);Digest=$digest;High=$currentVersion;HelperDigest=(Get-FileHash $helper).Hash.ToLowerInvariant();HelperProofDigest=(Get-FileHash $helperProof).Hash.ToLowerInvariant()}
        $candidate=@{Status='ControllerReleaseLocatedNotVerified';Family='HomeController';Tag=('cafe-github-home-controller-v'+$version);
            BuildRef=('refs/tags/cafe-github-home-v'+$version);SourceSha=('b'*40);Version=$version;Assets=$assets}
        $trust=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'CafeLauncher\GitHubTrust\Home'
        $record=@{controller=$digest;owner=$current.Owner;verifierPath=(Join-Path $trust 'gh.exe');rootPath=(Join-Path $trust 'trusted-root.jsonl');
            verifier=('c'*64);root=('d'*64)}
        # Override trust/signature and verifier ONLY in this disposable scope.
        & $script:Proof {
            $script:OriginalHold=(Get-Command Hold-CafeAttestedInput -CommandType Function).ScriptBlock
            $script:VerifierCalls=[Collections.Generic.List[object]]::new()
            $script:RefuseSubject=$null
            function script:Hold-CafeAttestedInput($Path,$Name,$Limit,$Digest,$Handles){
                if($Name -cin @('gh.exe','trusted-root.jsonl')){return}
                & $script:OriginalHold $Path $Name $Limit $Digest $Handles
            }
            function script:Get-AuthenticodeSignature {param($LiteralPath) @{Status='Valid';SignatureType='Authenticode';SignerCertificate=$true}}
            function script:Invoke-CafeAttestationVerifier($Verifier,$Arguments,$Folder){
                $script:VerifierCalls.Add(@($Arguments))
                return (-not $script:RefuseSubject -or @($Arguments|Where-Object {$_ -like ('*\'+$script:RefuseSubject+'"')}).Count -eq 0)
            }
        }
        $review=Open-CafeControllerMaintenanceHeldReview $root $record $current $candidate $dir
        try{
            if($review.Status -cne 'ControllerMaintenanceInputsVerifiedHeldNotActivated' -or $review.Handles.Count -ne 8){throw 'Expected eight exact file leases.'}
            $calls=& $script:Proof {,$script:VerifierCalls.ToArray()}
            if($calls.Count -ne 4 -or $calls[0] -cnotcontains ('refs/tags/cafe-github-home-v'+$currentVersion) -or
               $calls[1] -cnotcontains ('refs/tags/cafe-github-home-v'+$currentVersion) -or
               $calls[2] -cnotcontains ('refs/tags/cafe-github-home-v'+$version) -or
               $calls[3] -cnotcontains ('refs/tags/cafe-github-home-v'+$version) -or
               $calls[3] -cnotcontains ('"'+(Join-Path $dir 'controller-maintenance-helper-proof.jsonl')+'"')){throw 'Distinct subject proof confused.'}
            $blocked=$false
            try{$h=[IO.FileStream]::new((Join-Path $dir 'CafeHomeControllerMaintenanceHelper.exe'),'Open','Write','None');$h.Dispose()}catch [IO.IOException]{$blocked=$true}
            if(-not $blocked){throw 'Held helper mutation possible.'}
        }finally{$review.Dispose()}
        function Assert-Rejected($work){$blocked=$false;try{$v=& $work;if($v){$v.Dispose()}}catch{$blocked=$true};if(-not $blocked){throw 'Unsafe held review admitted.'}}
        & $script:Proof {$script:RefuseSubject='CafeHomeControllerMaintenanceHelper.exe'}
        Assert-Rejected {Open-CafeControllerMaintenanceHeldReview $root $record $current $candidate $dir}
        & $script:Proof {$script:RefuseSubject=$null}
        [IO.File]::WriteAllBytes((Join-Path $dir 'CafeHomeControllerMaintenanceHelper.exe'),[byte[]](1..3))
        Assert-Rejected {Open-CafeControllerMaintenanceHeldReview $root $record $current $candidate $dir}
    } $root
    'PASS: separate current/candidate/helper source-bound verifier arguments and real subject leases; independent verifier mocked, no actual proof or installation.'
}finally{
    $full=[IO.Path]::GetFullPath($root)
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if($full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($full) -cmatch '\ACafeControllerHeldReview-[a-f0-9]{32}\z'){
        [IO.Directory]::Delete($full,$true)
    }
}
