#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubCoreSetup.psm1') -Force -PassThru -DisableNameChecking
$trust=& $m {$script:Trust}
$temp=Join-Path ([IO.Path]::GetTempPath()) ('CafeGitHubCoreSetupFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($temp)
$e=[Text.UTF8Encoding]::new($false)
$sha='1'*40
$ver='2026.12.22.2'
function Reject([scriptblock]$Attempt,[string]$Message){
    $failed=$false
    try{$null=& $Attempt}catch{$failed=$true}
    if(-not $failed){throw ('Accepted '+$Message)}
}
Add-Type -AssemblyName System.IO.Compression
function Write-FixtureZip([string]$Path,[string]$Defect) {
    $file=[IO.FileStream]::new($Path,'Create','Write','None')
    try{
        $zip=[IO.Compression.ZipArchive]::new($file,[IO.Compression.ZipArchiveMode]::Create,$true)
        try{
            foreach($n in @(& $m {Get-CafeGitHubCoreSetupNames})){
                $name=$n
                if($Defect -ceq 'home' -and $n -ceq 'core-setup.json'){$name='HomeRemote.ps1'}
                if($Defect -ceq 'escape' -and $n -ceq 'core-setup.json'){$name='../core-setup.json'}
                $member=$zip.CreateEntry($name)
                $member.ExternalAttributes=0
                $str=if($n -ceq 'core-setup.json'){
                    & $m {param($v,$s) Get-CafeGitHubCoreSetupIdentity $v $s} $ver $(if($Defect -ceq 'commit'){'3'*40}else{$sha})
                }else{'inert fixture bytes, never imported'}
                $payload=$e.GetBytes($str)
                $out=$member.Open()
                try{$out.Write($payload,0,$payload.Length)}finally{$out.Dispose()}
            }
        }finally{$zip.Dispose()}
    }finally{$file.Dispose()}
}
$keys=@('GITHUB_ACTIONS','GITHUB_EVENT_NAME','GITHUB_REPOSITORY','GITHUB_SHA','GITHUB_REF','APPROVED_STANDARD_USER_PILOT_SHA','GH_TOKEN','CAFE_IMMUTABILITY_READ_TOKEN')
$prior=@{}
foreach($key in $keys){$prior[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try{
    $archive=Join-Path $temp 'cafe-core-setup.zip'
    $proof=Join-Path $temp 'core-setup-proof.jsonl'
    $gh=Join-Path $temp 'gh.exe'
    $root=Join-Path $temp 'trusted-root.jsonl'
    foreach($p in @($proof,$gh,$root)){[IO.File]::WriteAllText($p,'inert fixture bytes')}
    Write-FixtureZip $archive 'none'
    & $trust {
        $script:ApproveFixture=$true
        function script:Get-AuthenticodeSignature($LiteralPath) {
            [pscustomobject]@{Status='Valid';SignatureType='Authenticode';SignerCertificate=$true}
        }
        function script:Invoke-CafeAttestationVerifier([string]$Verifier,[string[]]$Arguments,[string]$Folder) {
            $line=$Arguments -join ' '
            if($line -cnotlike '* --source-ref refs/tags/cafe-github-core-v2026.12.22.2 *' -or
               $line -cnotlike '* --signer-workflow fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml *' -or
               $line -cnotlike ('* --source-digest '+('1'*40)+' *')){
                throw 'Core setup verifier took an unexpected family, signer workflow or source.'
            }
            return $script:ApproveFixture
        }
    }
    $options=@{ArchivePath=$archive;ProofPath=$proof;Version=$ver;ApprovedSourceSha=$sha;VerifierPath=$gh;TrustedRootPath=$root;
        IndependentVerifierSha256=(Get-FileHash -LiteralPath $gh).Hash.ToLowerInvariant();
        IndependentRootSha256=(Get-FileHash -LiteralPath $root).Hash.ToLowerInvariant()}
    $checked=Invoke-CafeTrustedCoreSetupUpdate @options
    if($checked.Status -cne 'CoreSetupProofVerifiedNotInstalled' -or $checked.Files -ne 7 -or $checked.SourceSha -cne $sha){
        throw 'Core setup verification receipt did not bind the archive.'
    }
    $decline=Invoke-CafeTrustedCoreSetupUpdate @options -Install -ReleaseDirectory $temp -MinimumVersion '2026.12.19.14' -WhatIf
    if($decline -cnotin @('NotApproved','NotAuthorized')){throw 'Verify/WhatIf invoked setup.'}
    Reject {Invoke-CafeTrustedCoreSetupUpdate @options -ApprovedUnpublishedPilot} 'prepublication flag without setup intent'
    Reject {Invoke-CafeTrustedCoreSetupUpdate @options -Install -RepairPortableRedirect} 'ambiguous setup and repair intent'
    Reject {Invoke-CafeTrustedCoreSetupUpdate @options -RepairPortableRedirect -ApprovedUnpublishedPilot} 'repair with unpublished installer authority'
    Reject {Invoke-CafeTrustedCoreSetupUpdate @options -RepairDesktopShortcut} 'shortcut repair without verified existing entry'
    Reject {Invoke-CafeTrustedCoreSetupUpdate @options -RepairPortableRedirect -EnrollmentVersion '2026.12.22.1'} 'partial original enrollment identity'
    Reject {Invoke-CafeTrustedCoreSetupUpdate @options -EnrollmentVersion '2026.12.22.1' -EnrollmentSourceSha ('2'*40)} 'original enrollment override outside repair'
    $declineShortcut=Invoke-CafeTrustedCoreSetupUpdate @options -RepairPortableRedirect -RepairDesktopShortcut -EnrollmentVersion '2026.12.22.1' -EnrollmentSourceSha ('2'*40) -MinimumVersion '2026.12.19.14' -WhatIf
    if($declineShortcut -cnotin @('NotApproved','NotAuthorized')){throw 'WhatIf invoked existing shortcut repair.'}
    $declineRepair=Invoke-CafeTrustedCoreSetupUpdate @options -RepairPortableRedirect -MinimumVersion '2026.12.19.14' -WhatIf
    if($declineRepair -cnotin @('NotApproved','NotAuthorized')){throw 'WhatIf invoked existing redirect repair.'}
    foreach($fault in @('home','escape','commit')){
        Write-FixtureZip $archive $fault
        Reject {Invoke-CafeTrustedCoreSetupUpdate @options} $fault
    }
    Write-FixtureZip $archive 'none'
    & $trust {$script:ApproveFixture=$false}
    Reject {Invoke-CafeTrustedCoreSetupUpdate @options} 'failed proof'
    & $trust {$script:ApproveFixture=$true}
    [IO.File]::AppendAllText($root,'tamper')
    Reject {Invoke-CafeTrustedCoreSetupUpdate @options} 'runtime-supplied or changed trust root'

    $env:GITHUB_ACTIONS='true'
    $env:GITHUB_EVENT_NAME='workflow_dispatch'
    $env:GITHUB_REPOSITORY='fabjoncela/Cs-script'
    $env:GITHUB_SHA=$sha
    $env:GITHUB_REF='refs/tags/cafe-github-home-v2026.12.22.2'
    $env:APPROVED_STANDARD_USER_PILOT_SHA=$sha
    $publish=Join-Path $PSScriptRoot 'Publish-CafeGitHubCoreRuntime.ps1'
    # Cross-family and missing pilot are rejected before accessing credentials
    # or invoking a network command. Do not run the publisher against GitHub.
    $env:GH_TOKEN=$null
    $env:CAFE_IMMUTABILITY_READ_TOKEN=$null
    foreach($mode in @('Home','WebRunner','NoPilot')){
        switch ($mode) {
            'Home' {$env:GITHUB_REF='refs/tags/cafe-github-home-v2026.12.22.2'}
            'WebRunner' {$env:GITHUB_REF='refs/tags/cafelauncher-web-runner-v0.7.15'}
            'NoPilot' {$env:GITHUB_REF='refs/tags/cafe-github-core-v2026.12.22.2';$env:APPROVED_STANDARD_USER_PILOT_SHA='0'*40}
        }
        $rejected=$false
        try{$null=& $publish -Version $ver}catch{
            if($_.Exception.Message -cnotlike '*protected standard-user pilot approval*'){throw}
            $rejected=$true
        }
        if(-not $rejected){throw "Publisher allowed $mode."}
    }
    # Exercise the production assembly contract from the same clean committed
    # checkout GitHub uses. Source SHA remains the checkout commit even though
    # the separately attested version is newer than the portable BAT marker.
    $repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
    $sourceBat=Join-Path $repo 'cafe.bat'
    $before=(Get-FileHash -LiteralPath $sourceBat).Hash
    $builtVersion='2098.01.01.2'
    $builder=Join-Path $PSScriptRoot 'New-CafeGitHubCoreSetupCandidate.ps1'
    $candidate=& $builder -OutputDirectory (Join-Path $temp 'built') -CorePackageVersion $builtVersion
    $commit=git -C $repo rev-parse HEAD
    if($LASTEXITCODE -or $candidate.Status -cne 'CoreSetupArchiveNeedsAttestation' -or $candidate.Version -cne $builtVersion -or
       $candidate.Tag -cne ('cafe-github-core-v'+$builtVersion) -or $candidate.SourceSha -cne $commit -or
       (Get-FileHash -LiteralPath $sourceBat).Hash -cne $before){throw 'A separately versioned Core setup did not preserve source and tag.'}
    $bytes=[IO.File]::ReadAllBytes($candidate.ArchivePath)
    $assembled=& $m {param($b,$v,$s) Read-CafeGitHubCoreSetupArchive $b $v $s} $bytes $builtVersion $commit
    if($assembled.Count -ne 7){throw 'Separately versioned Core setup returned an unexpected inventory.'}
    Reject {& $m {param($b,$v,$s) Read-CafeGitHubCoreSetupArchive $b $v $s} $bytes $ver $commit} 'separately versioned Core setup with the source BAT version'
    Reject {& $m {param($b,$v,$s) Read-CafeGitHubCoreSetupArchive $b $v $s} $bytes $builtVersion ('0'*40)} 'separately versioned Core setup with a different source'
    $sourceVersion=[regex]::Match([IO.File]::ReadAllText($sourceBat),'(?m)^# CAFE_RELEASE=([0-9.]+)\r?$').Groups[1].Value
    Reject {& $builder -OutputDirectory (Join-Path $temp 'equal') -CorePackageVersion $sourceVersion} 'equal Core setup override'
    Reject {& $builder -OutputDirectory (Join-Path $temp 'backwards') -CorePackageVersion '2020.01.01.1'} 'downgraded Core setup override'
    'PASS: Core setup has a closed archive, exact separate version and source, independent proof pins, verify-only by default, and no install. Core release publisher rejects Home, Web Runner and unapproved commits before the network.'
}finally{
    foreach($key in $keys){[Environment]::SetEnvironmentVariable($key,$prior[$key],'Process')}
    $own=Get-Item -LiteralPath $temp
    if($own.Name -cmatch '\ACafeGitHubCoreSetupFixture-[a-f0-9]{32}\z' -and
       $own.Parent.FullName.TrimEnd('\') -ieq [IO.Path]::GetTempPath().TrimEnd('\') -and
       -not ($own.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $own.FullName -Recurse -Force
    }
}
