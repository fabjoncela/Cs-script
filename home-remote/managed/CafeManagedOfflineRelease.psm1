#Requires -Version 5.1
# Local packaging and publication evidence gates. This module never writes to GitHub.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Repo='fabjoncela/Cs-script'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:Assets=@('cafe-home-runtime.zip','cafe-home-runtime.manifest.json','cafe-home-runtime.manifest.sig')
$script:RunnerAssets=@('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')
$script:Tools=$PSScriptRoot
Import-Module (Join-Path $script:Tools 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking
Import-Module (Join-Path $script:Tools 'CafeManagedCore.psm1') -DisableNameChecking

function Read-ReleaseGit([string]$Source,[string[]]$Arguments) {
    $items=@(& git -C $Source @Arguments 2>$null)
    if($LASTEXITCODE -ne 0){throw 'Local Git verification failed.'}
    return $items
}

function Assert-ReviewedMain([string]$Source,[string]$ReviewedCommit) {
    $remote=@(Read-ReleaseGit $Source @('remote','get-url','origin'))
    if($remote.Count -ne 1 -or $remote[0] -cnotmatch '\Ahttps://github\.com/fabjoncela/Cs-script(?:\.git)?\z'){
        throw 'Expected the exact official HTTPS origin.'
    }
    $branch=@(Read-ReleaseGit $Source @('symbolic-ref','--quiet','HEAD'))
    if($branch.Count -ne 1 -or $branch[0] -cne 'refs/heads/main'){throw 'Packaging requires checked-out main.'}
    foreach($ref in @('HEAD','refs/heads/main','refs/remotes/origin/main')){
        $object=@(Read-ReleaseGit $Source @('rev-parse','--verify',($ref+'^{commit}')))
        if($object.Count -ne 1 -or $object[0] -cne $ReviewedCommit){throw 'Reviewed commit, main and the refreshed origin/main must match exactly.'}
    }
    if(@(Read-ReleaseGit $Source @('status','--porcelain=v1','--untracked-files=all')).Count -ne 0){throw 'Packaging requires a clean release checkout.'}
}

function Get-ReleaseEvidenceJson([string]$Path) {
    $item=Get-Item -Force -LiteralPath $Path -ErrorAction Stop
    if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -lt 1 -or $item.Length -gt 256KB){
        throw 'Invalid local release evidence file.'
    }
    return ($script:Utf8.GetString([IO.File]::ReadAllBytes($item.FullName)) | ConvertFrom-Json -ErrorAction Stop)
}

function Get-ReleaseFile([string]$Directory,[string]$Name) {
    $path=Join-Path $Directory $Name
    $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
    if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -lt 1){throw 'Invalid release artifact file.'}
    return [pscustomobject]@{name=$Name;sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant();bytes=[long]$item.Length}
}

function Assert-ReleaseDirectoryNames([string]$Directory,[string[]]$Names) {
    $actual=@(Get-ChildItem -LiteralPath $Directory -Force | Select-Object -First ($Names.Count+1) -ExpandProperty Name)
    if($actual.Count -ne $Names.Count){throw 'Unexpected publication artifact count.'}
    foreach($name in $Names){if($name -cnotin $actual){throw 'Unexpected publication artifact name.'}}
}

function Assert-ReleaseLabel([string]$Version,[string]$Tag,[string]$Name) {
    if($Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       $Tag -cne ('cafe-home-runtime-v'+$Version) -or $Name -cne ('Cafe Home Runtime '+$Version)){
        throw 'Release tag and title must match the signed runtime version exactly.'
    }
}

function Assert-ReleaseSourcePaths([string]$Source,[string]$Output,[string]$Key) {
    $scope=$Source.TrimEnd('\','/')+'\'
    if($Output.StartsWith($scope,[StringComparison]::OrdinalIgnoreCase) -or
       $Key.StartsWith($scope,[StringComparison]::OrdinalIgnoreCase) -or
       $Key.StartsWith(($Output.TrimEnd('\','/')+'\'),[StringComparison]::OrdinalIgnoreCase)){
        throw 'Keep release output and the private signing key outside the checkout and separate from one another.'
    }
}

function Export-ReleaseSource([string]$Source,[string]$Commit,[string]$Directory) {
    # Export tracked inputs only, not the working tree, ignored files or hooks.
    Add-Type -AssemblyName System.IO.Compression
    $payload=Join-Path $Directory 'source'
    [void][IO.Directory]::CreateDirectory($payload)
    $zipPath=Join-Path $Directory 'reviewed.zip'
    $null=Read-ReleaseGit $Source @('archive','--format=zip',('--output='+$zipPath),$Commit,'--','cafe.bat','home-remote/HomeRemote.ps1','home-remote/managed')
    $wanted=@('cafe.bat','home-remote/HomeRemote.ps1')
    $base=@('CafeManagedCore.psm1','CafeManagedDesktop.psm1','CafeManagedGitHub.psm1','CafeManagedMigration.psm1','CafeManagedSetup.psm1',
        'CafeManagedSupervisor.psm1','CafeManagedWindowsLifecycle.psm1','Start-CafeManagedDesktop.ps1')
    $optional=@('CafeManagedOpenCafeHandoff.psm1','Start-CafeManagedOpenCafeHandoff.ps1')
    $allowed=@($wanted+@(($base+$optional) | ForEach-Object {'home-remote/managed/'+$_}))
    $legal=@{}
    foreach($line in (Read-ReleaseGit $Source @('ls-tree','-r','--full-tree',$Commit,'--','cafe.bat','home-remote/HomeRemote.ps1','home-remote/managed'))){
        if($line -cmatch '\A(100644|100755) blob [a-f0-9]{40}\t([A-Za-z0-9/._-]+)\z' -and $Matches[2] -cin $allowed){
            $legal.Add($Matches[2],$true)
        }
    }
    $seen=@{}
    $file=[IO.FileStream]::new($zipPath,[IO.FileMode]::Open,[IO.FileAccess]::Read)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($file,[IO.Compression.ZipArchiveMode]::Read)
        foreach($entry in $archive.Entries){
            if($entry.FullName -cnotin $allowed){continue}
            if($seen.ContainsKey($entry.FullName) -or $entry.Length -lt 1 -or $entry.Length -gt 4MB){throw 'Invalid tracked release artifact.'}
            if(-not $legal.ContainsKey($entry.FullName)){throw 'Tracked release inputs must be regular files.'}
            $seen.Add($entry.FullName,$true)
            $path=Join-Path $payload ($entry.FullName.Replace('/','\'))
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            $in=$entry.Open()
            $out=$null
            try{
                $out=[IO.FileStream]::new($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
                $in.CopyTo($out)
                if($out.Length -ne $entry.Length){throw 'Tracked input integrity check failed.'}
            }finally{$in.Dispose();if($null -ne $out){$out.Dispose()}}
        }
    }finally{if($null -ne $archive){$archive.Dispose()};$file.Dispose()}
    foreach($name in @($wanted+@($base | ForEach-Object {'home-remote/managed/'+$_}))){
        if(-not $seen.ContainsKey($name)){throw 'Required tracked release input missing.'}
    }
    return $payload
}

function Test-PreparedRelease([string]$Directory,[string]$PublicKey,[string]$Pin,[string]$ReviewedCommit) {
    if((Get-ReleaseFile ([IO.Path]::GetDirectoryName($PublicKey)) ([IO.Path]::GetFileName($PublicKey))).sha256 -cne $Pin){
        throw 'Independent publisher fingerprint mismatch.'
    }
    Assert-ReleaseDirectoryNames $Directory @('runtime','bootstrap','publication-plan.json')
    $plan=Get-ReleaseEvidenceJson (Join-Path $Directory 'publication-plan.json')
    if($plan.schema -ne 1 -or $plan.repository -cne $script:Repo -or $plan.reviewedCommit -cne $ReviewedCommit -or
       $plan.publisherKeySha256 -cne $Pin -or $plan.runtimeAssets -isnot [array] -or $plan.runtimeAssets.Count -ne $script:Assets.Count){
        throw 'Invalid release preparation plan.'
    }
    Assert-ReleaseLabel $plan.version $plan.tag $plan.title
    $runtime=Join-Path $Directory 'runtime'
    Assert-ReleaseDirectoryNames $runtime $script:Assets
    $runtimeManifest=& (Join-Path $script:Tools 'Release-Package.ps1') -ReleaseDirectory $runtime -PublicKeyPath $PublicKey -ExpectedTag $plan.tag
    if($runtimeManifest.version -cne $plan.version){throw 'Runtime manifest version mismatch.'}
    $boot=Test-CafeManagedBootstrapBundle -BundleDirectory (Join-Path $Directory 'bootstrap') -PublicKeyPath $PublicKey -PublisherKeySha256 $Pin
    if($boot.profile -cne $plan.bootstrapProfile){throw 'Bootstrap profile mismatch.'}
    $bootManifest=Get-ReleaseFile (Join-Path $Directory 'bootstrap') 'cafe-bootstrap.manifest.json'
    if($bootManifest.sha256 -cne $plan.bootstrapManifestSha256){throw 'Bootstrap manifest mismatch.'}
    foreach($asset in $script:Assets){
        $actual=Get-ReleaseFile $runtime $asset
        $record=@($plan.runtimeAssets | Where-Object {$_.name -ceq $asset})
        if($record.Count -ne 1 -or $record[0].sha256 -cne $actual.sha256 -or $record[0].bytes -ne $actual.bytes){
            throw 'Runtime artifact hash/size differs from preparation plan.'
        }
    }
    return $plan
}

function New-CafeManagedReleasePreparation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SourceDirectory,[Parameter(Mandatory)][string]$OutputDirectory,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ReviewedCommit,
          [Parameter(Mandatory)][string]$ReleaseTag,[Parameter(Mandatory)][string]$ReleaseTitle,
          [Parameter(Mandatory)][string]$SigningKeyPath,[Parameter(Mandatory)][string]$PublicKeyPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256,
          [Parameter(Mandatory)][switch]$ApprovedForPreparation)
    if(-not $ApprovedForPreparation){throw 'Local signing requires explicit preparation approval.'}
    $source=(Get-Item -LiteralPath $SourceDirectory -ErrorAction Stop).FullName
    $destination=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
    $private=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SigningKeyPath)
    $public=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PublicKeyPath)
    Assert-ReleaseSourcePaths $source $destination $private
    Assert-ReviewedMain $source $ReviewedCommit
    if(-not [IO.File]::Exists($private)){throw 'An owner-provisioned offline signing key is required.'}
    if((Get-ReleaseFile ([IO.Path]::GetDirectoryName($public)) ([IO.Path]::GetFileName($public))).sha256 -cne $PublisherKeySha256){
        throw 'Independent publisher fingerprint mismatch.'
    }
    $parent=[IO.Path]::GetDirectoryName($destination)
    if(-not $parent -or -not [IO.Directory]::Exists($parent) -or (Test-Path -LiteralPath $destination)){throw 'Choose a new release output with existing parent.'}
    $ticket='CafeReleasePreparation-'+[guid]::NewGuid().ToString('N')
    $scratch=Join-Path $parent $ticket
    [void][IO.Directory]::CreateDirectory($scratch)
    try{
        $snapshot=Export-ReleaseSource $source $ReviewedCommit $scratch
        $header=@(Get-Content -LiteralPath (Join-Path $snapshot 'cafe.bat') -TotalCount 32)
        $versions=@($header | Where-Object {$_ -cmatch '\A# CAFE_RELEASE=[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'})
        if($versions.Count -ne 1){throw 'Missing unique release version.'}
        $version=$versions[0].Substring(15)
        Assert-ReleaseLabel $version $ReleaseTag $ReleaseTitle
        $prepare=Join-Path $scratch 'prepared'
        [void][IO.Directory]::CreateDirectory($prepare)
        $runtime=Join-Path $prepare 'runtime'
        $boot=Join-Path $prepare 'bootstrap'
        $runtimeManifest=& (Join-Path $script:Tools 'Release-Package.ps1') -SourceDirectory $snapshot -OutputDirectory $runtime -PublicKeyPath $public -SigningKeyPath $private
        $bootManifest=New-CafeManagedBootstrapBundle -SourceDirectory $snapshot -OutputDirectory $boot -PublicKeyPath $public -SigningKeyPath $private
        # Prove the real runtime updater parser accepts the producer's bytes before they get a plan.
        $stageRoot=Join-Path $scratch 'runtime-core-fixture'
        [void][IO.Directory]::CreateDirectory($stageRoot)
        [IO.File]::Copy($public,(Join-Path $stageRoot 'publisher-key.xml'))
        $stage=Stage-CafeManagedRelease -Root $stageRoot -ManifestPath (Join-Path $runtime 'cafe-home-runtime.manifest.json') -SignaturePath (Join-Path $runtime 'cafe-home-runtime.manifest.sig') -PackagePath (Join-Path $runtime 'cafe-home-runtime.zip')
        if($stage.Status -cne 'Staged' -or $stage.Version -cne $version -or $runtimeManifest.version -cne $version){
            throw 'Runtime package does not pass the real updater verification.'
        }
        $plan=[ordered]@{schema=1;repository=$script:Repo;reviewedCommit=$ReviewedCommit;version=$version;tag=$ReleaseTag;title=$ReleaseTitle
            publisherKeySha256=$PublisherKeySha256;bootstrapProfile=$bootManifest.profile
            bootstrapManifestSha256=(Get-ReleaseFile $boot 'cafe-bootstrap.manifest.json').sha256
            runtimeAssets=@($script:Assets | ForEach-Object {Get-ReleaseFile $runtime $_})}
        [IO.File]::WriteAllText((Join-Path $prepare 'publication-plan.json'),((ConvertTo-Json -InputObject $plan -Compress -Depth 5)+[char]10),$script:Utf8)
        $verified=Test-PreparedRelease $prepare $public $PublisherKeySha256 $ReviewedCommit
        [IO.Directory]::Move($prepare,$destination)
        return $verified
    }finally{
        $item=Get-Item -LiteralPath $scratch -ErrorAction SilentlyContinue
        if($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
           $item.Name -ceq $ticket -and $item.Parent.FullName -ieq $parent){
            Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
        }
    }
}

function Assert-UploadedAsset($Asset,$Expected) {
    if($Asset.name -cne $Expected.name -or $Asset.state -cne 'uploaded' -or
       ($Asset.size -isnot [long] -and $Asset.size -isnot [int]) -or
       $Asset.size -ne $Expected.bytes -or $Asset.digest -cne ('sha256:'+$Expected.sha256)){
        throw 'GitHub uploaded asset hash, size or name disagrees with the verified file.'
    }
}
function Assert-UnchangedRunnerLatest($Before,$Current) {
    foreach($item in @($Before,$Current)){
        if(($item.id -isnot [int] -and $item.id -isnot [long]) -or $item.id -lt 1 -or
           $item.tag_name -cnotmatch '\Acafelauncher-web-runner-v[0-9]+\.[0-9]+\.[0-9]+\z' -or
           $item.draft -isnot [bool] -or $item.draft -or $item.prerelease -isnot [bool] -or $item.prerelease){
            throw 'Existing Web Runner Latest could not be verified.'
        }
    }
    if($Current.id -ne $Before.id -or $Current.tag_name -cne $Before.tag_name){throw 'Existing Web Runner Latest changed.'}
    foreach($name in $script:RunnerAssets){
        $old=@($Before.assets | Where-Object {$_.name -ceq $name})
        $new=@($Current.assets | Where-Object {$_.name -ceq $name})
        if($old.Count -ne 1 -or $new.Count -ne 1 -or $old[0].id -lt 1 -or $old[0].id -ne $new[0].id -or
           $old[0].state -cne 'uploaded' -or $new[0].state -cne 'uploaded' -or $old[0].size -lt 1 -or $old[0].size -ne $new[0].size){
            throw 'Existing Web Runner download identity changed.'
        }
        # Some existing assets may predate API digest metadata. The recorded immutable
        # upload ID and length must still match; compare digest if present on either side.
        $oldHash=$old[0].PSObject.Properties['digest']
        $newHash=$new[0].PSObject.Properties['digest']
        if(($oldHash -or $newHash) -and (($null -eq $oldHash -or $null -eq $newHash) -or $oldHash.Value -cne $newHash.Value)){
            throw 'Existing Web Runner download digest changed.'
        }
    }
}
function Test-CafeManagedReleasePublicationGate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Fresh','Draft','Published')][string]$Phase,
          [Parameter(Mandatory)][string]$PreparationDirectory,[Parameter(Mandatory)][string]$EvidencePath,
          [Parameter(Mandatory)][string]$PreviousLatestPath,[Parameter(Mandatory)][string]$PublicKeyPath,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ReviewedCommit,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherKeySha256)
    # Evidence must be freshly obtained through the authenticated GitHub channel by the
    # owner; this offline validator cannot attest to the provenance of JSON handed to it.
    $path=(Get-Item -LiteralPath $PreparationDirectory -ErrorAction Stop).FullName
    $pub=(Get-Item -LiteralPath $PublicKeyPath -ErrorAction Stop).FullName
    $plan=Test-PreparedRelease $path $pub $PublisherKeySha256 $ReviewedCommit
    $data=Get-ReleaseEvidenceJson $EvidencePath
    $prior=Get-ReleaseEvidenceJson $PreviousLatestPath
    if($data.schema -ne 1 -or $data.repository -cne $script:Repo -or $data.mainCommit -cne $ReviewedCommit -or
       $data.immutabilityEnabled -isnot [bool] -or -not $data.immutabilityEnabled){
        throw 'Reviewed GitHub main or repository release immutability was not verified.'
    }
    if(($data.tagStatus -isnot [int] -and $data.tagStatus -isnot [long]) -or
       ($data.releaseStatus -isnot [int] -and $data.releaseStatus -isnot [long])){throw 'GitHub ref/release status was not verified.'}
    Assert-UnchangedRunnerLatest $prior $data.latest
    if($Phase -ceq 'Fresh'){
        if($data.tagStatus -ne 404 -or $data.releaseStatus -ne 404 -or $null -ne $data.tagRef -or
           $null -ne $data.tagCommit -or $null -ne $data.release){
            throw 'Release slot is not proven empty; do not overwrite or reuse a tag/draft.'
        }
    }else{
        if($data.tagStatus -ne 200 -or $data.releaseStatus -ne 200 -or $data.tagRef -cne ('refs/tags/'+$plan.tag) -or
           $data.tagCommit -cne $ReviewedCommit -or $data.release.tag_name -cne $plan.tag -or $data.release.name -cne $plan.title -or
           $data.release.prerelease -isnot [bool] -or $data.release.prerelease -or $data.release.draft -isnot [bool] -or
           $data.release.immutable -isnot [bool]){
            throw 'GitHub release name, tag, target commit or state is not the expected reviewed release.'
        }
        if(($Phase -ceq 'Draft' -and -not $data.release.draft) -or
           ($Phase -ceq 'Published' -and ($data.release.draft -or -not $data.release.immutable))){
            throw 'Release is not in the expected draft or immutable published state.'
        }
        if($data.release.assets -isnot [array] -or $data.release.assets.Count -ne $script:Assets.Count){
            throw 'GitHub release must contain exactly the three runtime assets, never the bootstrap.'
        }
        foreach($item in $plan.runtimeAssets){
            $found=@($data.release.assets | Where-Object {$_.name -ceq $item.name})
            if($found.Count -ne 1){throw 'GitHub release asset name mismatch.'}
            Assert-UploadedAsset $found[0] $item
        }
    }
    return [pscustomobject]@{Status=('Verified'+$Phase);Tag=$plan.tag;Commit=$ReviewedCommit;LatestPreserved=$true;PublishedByTool=$false}
}

Export-ModuleMember -Function New-CafeManagedReleasePreparation,Test-CafeManagedReleasePublicationGate
