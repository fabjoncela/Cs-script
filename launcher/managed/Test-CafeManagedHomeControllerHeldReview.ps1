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
        $currentVersion='2026.12.26.6';$version='2026.12.26.8'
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
        $current=@{Owner='S-1-5-21-1-2-3-1001';Version=$currentVersion;SourceSha=('a'*40);Digest=$digest;High=$currentVersion;HelperDigest=(Get-FileHash $helper).Hash.ToLowerInvariant();HelperProofDigest=(Get-FileHash $helperProof).Hash.ToLowerInvariant()}
        $candidate=@{Status='ControllerReleaseLocatedNotVerified';Family='HomeController';Tag=('cafe-github-home-controller-v'+$version);
            BuildRef=('refs/tags/cafe-github-home-v'+$version);SourceSha=('b'*40);Version=$version;Assets=$assets}
        # Exact family-specific locator, with a newer runtime-only distribution
        # deliberately present. Inert metadata only, no network.
        $locator=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubReleaseLocator.psm1') -Force -PassThru -DisableNameChecking
        $candidate=& $locator {
            param($c,$floor)
            $script:FixtureTag=$c.Tag;$script:FixtureSource=$c.SourceSha;$script:FixtureBuild='cafe-github-home-v'+$c.Version
            $rows=@(foreach($n in $c.Assets.Keys){[pscustomobject]@{name=$n;state='uploaded';digest=('sha256:'+$c.Assets[$n].Sha256);size=$c.Assets[$n].Bytes;browser_download_url=('https://github.com/fabjoncela/Cs-script/releases/download/'+$c.Tag+'/'+$n)}})
            $script:FixtureRelease=[pscustomobject]@{tag_name=$c.Tag;immutable=$true;draft=$false;published_at='fixture';assets=$rows}
            function script:Get-CafeImmutableGitHubJson([string]$Relative){
                if($Relative -ceq 'releases?per_page=25'){return ,@([pscustomobject]@{tag_name='cafe-github-home-v2026.12.26.99';immutable=$true;draft=$false;published_at='fixture'},$script:FixtureRelease)}
                if($Relative -ceq ('releases/tags/'+$script:FixtureTag)){return $script:FixtureRelease}
                foreach($tag in @($script:FixtureTag,$script:FixtureBuild)){if($Relative -ceq ('git/ref/tags/'+$tag)){return @{ref=('refs/tags/'+$tag);object=@{type='commit';sha=$script:FixtureSource}}}}
                throw 'Unexpected inert candidate API route.'
            }
            Find-CafeImmutableGitHubHomeControllerUpdate $floor -WithMaintenanceHelper
        } $candidate $current.High
        if($candidate.Version -cne $version -or $candidate.Assets.Count -ne 4){throw 'Runtime distribution displaced separate controller selection.'}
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
            # Use real disposable DPAPI controller state plus the exact held
            # proof result. Verification itself is mocked above and structural
            # Auto49 proof is separately fixture-tested, never granted here.
            $state=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoState.psm1') -Force -PassThru -DisableNameChecking
            $planner=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeControllerAutoUpdatePlan.psm1') -Force -PassThru -DisableNameChecking
            $handoff=[IO.FileStream]::new((Join-Path $root 'github-home-handoff.lock'),'CreateNew','ReadWrite','None')
            $activeImage=@($review.Handles|Where-Object {$_.Name -ieq $entry})[0]
            try{
                $pair='a'*64;$boot=@{owner=$current.Owner;controller=$current.Digest;version='2026.12.26.7'}
                $oldProof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;Version=$current.Version;SourceSha=$current.SourceSha;ControllerSha256=$current.Digest}
                $null=& $state {param($r,$l,$b,$p,$i,$v) Initialize-CafeControllerAutoSelection $r $l $b $p $i $v {$true}} $root $handoff $boot $pair $activeImage $oldProof
                $selection=& $state {param($r,$l) Read-CafeControllerAutoSelection $r $l} $root $handoff
                $selection|Add-Member NoteProperty Authenticated $true
                $selectionPath=Join-Path $root 'github-home-controller-selection.v1';$before=(Get-FileHash $selectionPath).Hash
                if($selection.Version -cne $currentVersion -or $selection.High -cne $currentVersion){throw 'Protected controller floor inherited runtime version.'}
                $snapshot=@{Owner=$current.Owner;Pair=$pair;ControllerSha=$current.Digest;SessionId=[int]1;Mode='HomePC';RouteDigest=('f'*64);SelectionDigest=('1'*64);RuntimeVersion='2026.12.26.99'}
                foreach($g in @('OwnerAndPairVerified','StandingConsentVerified','RouteVerified','SingleInteractiveSession','AgentReady','JobIdle','DesktopIdle','CS2Idle','NoRetirementOrOffPending','NoRecoveryPending')){$snapshot[$g]=$true}
                $fixtureProof=@{Status='HomeControllerProofVerified';MaintenanceV2=$true;Auto49CapabilityVerified=$true;Version=$review.Version;SourceSha=$review.SourceSha;ControllerSha256=$review.ControllerSha;ControllerProofSha256=$review.ControllerProofSha256;HelperSha256=$review.HelperSha;HelperProofSha256=$review.HelperProofSha256}
                $plan=& $planner {param($s,$c,$o,$p) New-CafeHomeControllerAutoPlan $s $c $o $p ([DateTime]::UtcNow.Ticks)} $snapshot $selection $candidate $fixtureProof
                if($plan.Status -cne 'LocalHandoffPlanOnly' -or $plan.CurrentVersion -cne $currentVersion -or $plan.CandidateVersion -cne $version){throw 'Exact proof/selection did not reach inert plan.'}
                if((Get-FileHash $selectionPath).Hash -cne $before -or [IO.File]::Exists((Join-Path $root 'github-home-controller-intent.v1'))){throw 'Read-only candidate plan modified protected state.'}
            }finally{$handoff.Dispose()}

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
