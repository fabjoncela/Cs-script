# PowerShell 5.1. This module only discovers, downloads and stages signed
# packages. It never changes the active pointer, starts a process, or schedules a task.
Set-StrictMode -Version Latest
$script:ManagedRepository = 'fabjoncela/Cs-script'
function Get-CafeManagedReleaseFamily([switch]$CoreOnly) {
    $stem=if($CoreOnly){'cafe-core-runtime'}else{'cafe-home-runtime'}
    $limits=[ordered]@{}
    $limits["$stem.manifest.json"]=8192
    $limits["$stem.manifest.sig"]=512
    $limits["$stem.zip"]=16777216
    return [pscustomobject]@{Stem=$stem;Prefix="$stem-v";Limits=$limits}
}

function Get-CafeReleaseProperty($Object,[string]$Name) {
    if($null -eq $Object){return $null}
    if($Object -is [Collections.IDictionary]){return $Object[$Name]}
    $property=$Object.PSObject.Properties[$Name]
    if($property){return $property.Value}
}
function ConvertTo-CafeManagedVersion([string]$Text) {
    if($Text -cnotmatch '^[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}$'){return $null}
    $date=[DateTime]::MinValue
    if(-not [DateTime]::TryParseExact($Text.Substring(0,10),'yyyy.MM.dd',
        [Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)){
        return $null
    }
    return [Version]::Parse($Text)
}

function Select-CafeManagedGitHubRelease {
    param([object[]]$Releases,[string]$MinimumVersion,[switch]$CoreOnly)
    $family=Get-CafeManagedReleaseFamily -CoreOnly:$CoreOnly
    $min=$null
    if($MinimumVersion){
        $min=ConvertTo-CafeManagedVersion $MinimumVersion
        if($null -eq $min){throw 'Invalid local managed release version.'}
    }
    $best=$null
    $chosen=$null
    foreach($release in $Releases){
        $tag=Get-CafeReleaseProperty $release 'tag_name'
        if($tag -isnot [string] -or -not $tag.StartsWith($family.Prefix,[StringComparison]::Ordinal)){continue}
        if((Get-CafeReleaseProperty $release 'draft') -isnot [bool] -or (Get-CafeReleaseProperty $release 'draft') -or
           (Get-CafeReleaseProperty $release 'prerelease') -isnot [bool] -or (Get-CafeReleaseProperty $release 'prerelease') -or
           (Get-CafeReleaseProperty $release 'immutable') -isnot [bool] -or -not (Get-CafeReleaseProperty $release 'immutable')){continue}
        $versionText=$tag.Substring($family.Prefix.Length)
        $version=ConvertTo-CafeManagedVersion $versionText
        if($null -eq $version -or ($min -and $version -le $min) -or ($best -and $version -le $best)){continue}
        $assets=@(Get-CafeReleaseProperty $release 'assets')
        $sizes=[ordered]@{}
        foreach($name in $family.Limits.Keys){
            $matches=@($assets | Where-Object { (Get-CafeReleaseProperty $_ 'name') -ceq $name })
            if($matches.Count -ne 1){break}
            $asset=$matches[0]
            $size=Get-CafeReleaseProperty $asset 'size'
            if((Get-CafeReleaseProperty $asset 'state') -cne 'uploaded' -or
               ($size -isnot [int] -and $size -isnot [long]) -or
               $size -le 0 -or $size -gt $family.Limits[$name]){break}
            $sizes[$name]=[long]$size
        }
        if($sizes.Count -ne $family.Limits.Count){continue}
        $best=$version
        $chosen=[pscustomobject]@{Tag=$tag;Version=$versionText;Sizes=$sizes}
    }
    return $chosen
}

function Read-CafeManagedGitHubBytes([Uri]$Uri,[long]$Limit,[string[]]$Hosts) {
    $target=$Uri
    for($hop=0;$hop -lt 4;$hop++){
        if(-not $target.IsAbsoluteUri -or $target.Scheme -cne 'https' -or $target.Port -ne 443 -or
           $target.UserInfo -or $target.Fragment -or $target.DnsSafeHost -notin $Hosts){
            throw 'GitHub release URL or redirect was not permitted.'
        }
        $request=[Net.HttpWebRequest]::Create($target)
        $request.AllowAutoRedirect=$false
        $request.UserAgent='CafeManagedUpdater/1'
        $request.Accept=if($target.DnsSafeHost -eq 'api.github.com'){'application/vnd.github+json'}else{'application/octet-stream'}
        $request.Timeout=8000
        $request.ReadWriteTimeout=8000
        $response=$request.GetResponse()
        try{
            $status=[int]$response.StatusCode
            if($status -in @(301,302,303,307,308)){
                $location=$response.Headers['Location']
                if([string]::IsNullOrWhiteSpace($location)){throw 'GitHub release redirect is incomplete.'}
                $target=[Uri]::new($target,$location)
                continue
            }
            if($status -ne 200 -or $response.ContentLength -gt $Limit){throw 'GitHub release response was invalid or too large.'}
            $inputStream=$response.GetResponseStream()
            $out=[IO.MemoryStream]::new()
            try{
                $buffer=New-Object byte[] 16384
                $timer=[Diagnostics.Stopwatch]::StartNew()
                while(($count=$inputStream.Read($buffer,0,$buffer.Length)) -gt 0){
                    if($out.Length+$count -gt $Limit -or $timer.Elapsed.TotalSeconds -gt 25){
                        throw 'GitHub release response exceeded its limit.'
                    }
                    $out.Write($buffer,0,$count)
                }
                return ,($out.ToArray())
            }finally{
                $out.Dispose()
                $inputStream.Dispose()
            }
        }finally{$response.Dispose()}
    }
    throw 'GitHub release redirected too many times.'
}

function Invoke-CafeManagedGitHubStage {
    [CmdletBinding()]
    param([Parameter(Mandatory=$true)][string]$Root,[switch]$CoreOnly)
    $family=Get-CafeManagedReleaseFamily -CoreOnly:$CoreOnly
    $managedRoot=[IO.Path]::GetFullPath($Root)
    $keyPath=Join-Path $managedRoot 'publisher-key.xml'
    if(-not (Test-Path -LiteralPath $keyPath -PathType Leaf)){
        return [pscustomobject]@{Status='PublisherKeyRequired';Version=$null}
    }
    Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -ErrorAction Stop
    $current=Get-CafeManagedCurrent -Root $managedRoot -CoreOnly:$CoreOnly
    if($current.Status -notin @('Active','NoCurrent')){
        return [pscustomobject]@{Status='CurrentNeedsReview';Version=$null}
    }
    $minimum=Get-CafeReleaseProperty $current 'HighWaterVersion'
    if(-not $minimum){$minimum=Get-CafeReleaseProperty $current 'Version'}
    $pick=$null
    try{
        $enc=[Text.UTF8Encoding]::new($false,$true)
        $feed=[Uri]("https://api.github.com/repos/$script:ManagedRepository/releases?per_page=100")
        $metadata=Read-CafeManagedGitHubBytes $feed 16777216 @('api.github.com')
        $feedText=$enc.GetString($metadata)
        if(-not $feedText.TrimStart().StartsWith('[')){throw 'Expected a release list.'}
        # Windows PowerShell emits the entire JSON array as a single pipeline
        # item. Assign first, then normalize the result to avoid a nested array.
        $parsedReleases=ConvertFrom-Json -InputObject $feedText -ErrorAction Stop
        $releases=@($parsedReleases)
        $pick=Select-CafeManagedGitHubRelease -Releases $releases -MinimumVersion $minimum -CoreOnly:$CoreOnly
    }catch{
        return [pscustomobject]@{Status='ReleaseFeedUnavailable';Version=$null}
    }
    if(-not $pick){return [pscustomobject]@{Status='NoEligibleRelease';Version=$minimum}}
    # Use our own unique scratch directory. Cleanup deletes only the three named
    # downloads and the empty directory, never the managed root or a recursive tree.
    $scratch=[IO.Path]::Combine([IO.Path]::GetTempPath(),'CafeManagedDownload-'+[Guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($scratch)
    try{
        try{
            foreach($name in $family.Limits.Keys){
                # Do not use URLs returned in release metadata.
                $uri=[Uri]("https://github.com/$script:ManagedRepository/releases/download/$($pick.Tag)/$name")
                $bytes=Read-CafeManagedGitHubBytes $uri $family.Limits[$name] @(
                    'github.com','release-assets.githubusercontent.com','objects.githubusercontent.com'
                )
                if($bytes.LongLength -ne $pick.Sizes[$name]){throw 'Downloaded release asset has the wrong size.'}
                [IO.File]::WriteAllBytes((Join-Path $scratch $name),$bytes)
            }
        }catch{
            return [pscustomobject]@{Status='ReleaseDownloadUnavailable';Version=$pick.Version}
        }
        $manifestPath=Join-Path $scratch ($family.Stem+'.manifest.json')
        try{
            # This checks the tag only. The core verifies the exact signed
            # manifest bytes and ZIP before trusting or staging any payload.
            $candidate=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($manifestPath,$enc)) -ErrorAction Stop
            if((Get-CafeReleaseProperty $candidate 'version') -cne $pick.Version){throw 'Release tag does not match its manifest.'}
            return Stage-CafeManagedRelease -Root $managedRoot -ManifestPath $manifestPath -SignaturePath (
                Join-Path $scratch ($family.Stem+'.manifest.sig')) -PackagePath (Join-Path $scratch ($family.Stem+'.zip')) -CoreOnly:$CoreOnly
        }catch{
            return [pscustomobject]@{Status='ReleaseVerificationFailed';Version=$pick.Version}
        }
    }finally{
        foreach($name in $family.Limits.Keys){
            try{[IO.File]::Delete((Join-Path $scratch $name))}catch{}
        }
        try{[IO.Directory]::Delete($scratch,$false)}catch{}
    }
}
Export-ModuleMember -Function Select-CafeManagedGitHubRelease,Invoke-CafeManagedGitHubStage
