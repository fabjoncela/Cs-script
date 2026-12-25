#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Repo='fabjoncela/Cs-script'
$script:Api='https://api.github.com/repos/'+$script:Repo

function Get-CafeImmutableGitHubJson([string]$Relative) {
    # Only fixed HTTPS routes. Never fetch arbitrary URLs from the response.
    if($Relative -cnotmatch '\A(?:releases\?per_page=25|releases/tags/cafe-github-(?:core|home|starter|home-controller)-v[0-9.]+|git/ref/tags/cafe-github-(?:core|home|starter|home-controller)-v[0-9.]+|git/tags/[a-f0-9]{40})\z'){
        throw 'Invalid Cafe release metadata route.'
    }
    $headers=@{'User-Agent'='CafeManagedRelease';'Accept'='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28'}
    Invoke-RestMethod -Uri ($script:Api+'/'+$Relative) -Method Get -TimeoutSec 15 -MaximumRedirection 0 -Headers $headers
}

function Resolve-CafeImmutableGitHubRuntime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Core','Home','Starter')][string]$Family,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$MinimumVersion
    )
    if($Family -cnotin @('Core','Home','Starter')){throw 'Expected exact Cafe release family.'}
    $order=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
    $floor=& $script:Core {param($v) Get-CafeManagedVersion $v} $MinimumVersion
    if($order -le $floor){throw 'Cafe update is at or below its enrollment version floor.'}
    $familyName=$Family.ToLowerInvariant()
    $tag='cafe-github-'+$familyName+'-v'+$Version
    $stem='cafe-'+$familyName+'-runtime'
    $release=Get-CafeImmutableGitHubJson ('releases/tags/'+$tag)
    if($release.tag_name -cne $tag -or $release.immutable -isnot [bool] -or -not $release.immutable -or
       $release.draft -isnot [bool] -or $release.draft -or -not $release.published_at){
        throw 'The requested Cafe release is not published and immutable.'
    }
    $limits=@{'runtime-proof.jsonl'=4MB}
    $limits[$stem+'.manifest.json']=8KB
    $limits[$stem+'.zip']=16MB
    $assets=@{}
    if(@($release.assets).Count -ne $limits.Count){throw 'Unexpected Cafe release asset count.'}
    foreach($asset in $release.assets){
        $n=$asset.name
        if($n -isnot [string] -or $n -cnotin $limits.Keys -or $assets.ContainsKey($n) -or
           $asset.state -cne 'uploaded' -or $asset.digest -isnot [string] -or $asset.digest -cnotmatch '\Asha256:[a-f0-9]{64}\z' -or
           ($asset.size -isnot [int] -and $asset.size -isnot [long]) -or $asset.size -lt 1 -or $asset.size -gt $limits[$n]){
            throw 'Unexpected Cafe release asset record.'
        }
        $url='https://github.com/'+$script:Repo+'/releases/download/'+$tag+'/'+$n
        if($asset.browser_download_url -cne $url){throw 'Unexpected Cafe release asset download path.'}
        $assets[$n]=[pscustomobject]@{Name=$n;Uri=$url;Bytes=[long]$asset.size;Sha256=$asset.digest.Substring(7)}
    }
    $reference=Get-CafeImmutableGitHubJson ('git/ref/tags/'+$tag)
    if($reference.ref -cne ('refs/tags/'+$tag)){throw 'Unexpected Cafe source ref.'}
    $node=$reference.object
    if($node.sha -isnot [string] -or $node.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Invalid Cafe source object ID.'}
    if($node.type -ceq 'tag'){
        $annotation=Get-CafeImmutableGitHubJson ('git/tags/'+$node.sha)
        if($annotation.sha -cne $node.sha -or $annotation.tag -cne $tag){throw 'Cafe annotated tag identity did not match.'}
        $node=$annotation.object
    }
    if($node.type -cne 'commit' -or $node.sha -isnot [string] -or $node.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Cafe tag must point to one exact source commit.'}
    # Metadata is a locator, never execution authority. Reverify the exact
    # manifest and ZIP with the independently installed proof verifier/root.
    [pscustomobject]@{Status='ImmutableReleaseLocatedNotVerified';Family=$Family;Version=$Version;Tag=$tag;SourceSha=$node.sha;Assets=$assets}
}
function Find-CafeGitHubRuntimeUpdate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Core','Home','Starter')][string]$Family,
          [Parameter(Mandatory)][string]$CurrentVersion)
    $prefix='cafe-github-'+$Family.ToLowerInvariant()+'-v'
    $tagPattern='\A'+[regex]::Escape($prefix)+'(\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8})\z'
    $highest=& $script:Core {param($v) Get-CafeManagedVersion $v} $CurrentVersion
    $offer=$null
    $listing=Get-CafeImmutableGitHubJson 'releases?per_page=25'
    $releases=@($listing)
    if($releases.Count -gt 25){throw 'Unexpected Cafe release listing size.'}
    foreach($release in $releases){
        if($null -eq $release -or -not $release.PSObject.Properties['tag_name'] -or
           $release.tag_name -isnot [string] -or
           $release.tag_name -cnotmatch $tagPattern){continue}
        $text=$Matches[1]
        if(-not $release.PSObject.Properties['immutable'] -or -not $release.PSObject.Properties['draft'] -or
           -not $release.PSObject.Properties['published_at'] -or
           $release.immutable -isnot [bool] -or -not $release.immutable -or
           $release.draft -isnot [bool] -or $release.draft -or -not $release.published_at){continue}
        try{$candidate=& $script:Core {param($v) Get-CafeManagedVersion $v} $text}catch{continue}
        if($candidate -gt $highest){$highest=$candidate;$offer=$text}
    }
    if($offer){Resolve-CafeImmutableGitHubRuntime -Family $Family -Version $offer -MinimumVersion $CurrentVersion}
}
function Find-CafeGitHubHomeUpdate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$CurrentVersion)
    Find-CafeGitHubRuntimeUpdate -Family Home -CurrentVersion $CurrentVersion
}
function Find-CafeGitHubCoreUpdate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$HighWaterVersion)
    Find-CafeGitHubRuntimeUpdate -Family Core -CurrentVersion $HighWaterVersion
}
function Find-CafeGitHubStarterUpdate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$CurrentVersion)
    Find-CafeGitHubRuntimeUpdate -Family Starter -CurrentVersion $CurrentVersion
}
function Resolve-CafeGitHubControllerTagCommit([string]$Tag){
    if($Tag -cnotmatch '\Acafe-github-(?:home|home-controller)-v\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z'){throw 'Invalid exact controller build reference.'}
    $reference=Get-CafeImmutableGitHubJson ('git/ref/tags/'+$Tag)
    if($reference.ref -cne ('refs/tags/'+$Tag)){throw 'Unexpected exact controller source ref.'}
    $node=$reference.object
    if($node.sha -isnot [string] -or $node.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Invalid controller source object ID.'}
    if($node.type -ceq 'tag'){
        $annotation=Get-CafeImmutableGitHubJson ('git/tags/'+$node.sha)
        if($annotation.sha -cne $node.sha -or $annotation.tag -cne $Tag){throw 'Controller annotation identity did not match.'}
        $node=$annotation.object
    }
    if($node.type -cne 'commit' -or $node.sha -isnot [string] -or $node.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Controller tag does not identify exact source.'}
    return [string]$node.sha
}

function Resolve-CafeImmutableGitHubHomeController {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$MinimumControllerVersion,[switch]$WithMaintenanceHelper)
    # The floor must come from an independently authenticated controller
    # selection receipt, not the Home runtime or a dashboard input.
    $requested=& $script:Core {param($v) Get-CafeManagedVersion $v} $Version
    $floor=& $script:Core {param($v) Get-CafeManagedVersion $v} $MinimumControllerVersion
    if($requested -le $floor){throw 'Controller candidate is at or below the controller floor.'}
    $tag='cafe-github-home-controller-v'+$Version
    $buildTag='cafe-github-home-v'+$Version
    $release=Get-CafeImmutableGitHubJson ('releases/tags/'+$tag)
    if($release.tag_name -cne $tag -or $release.immutable -isnot [bool] -or -not $release.immutable -or
       $release.draft -isnot [bool] -or $release.draft -or -not $release.published_at){throw 'Controller release is not independently published and immutable.'}
    $limits=@{'CafeManagedUpdateHost.exe'=8MB;'controller-proof.jsonl'=4MB}
    if($WithMaintenanceHelper){
        $limits['CafeHomeControllerMaintenanceHelper.exe']=8MB
        $limits['controller-maintenance-helper-proof.jsonl']=4MB
    }
    $assets=@{}
    if(@($release.assets).Count -ne $limits.Count){throw 'Controller release has an unexpected asset count.'}
    foreach($asset in $release.assets){
        $n=$asset.name
        if($n -isnot [string] -or $n -cnotin $limits.Keys -or $assets.ContainsKey($n) -or
           $asset.state -cne 'uploaded' -or $asset.digest -isnot [string] -or $asset.digest -cnotmatch '\Asha256:[a-f0-9]{64}\z' -or
           ($asset.size -isnot [int] -and $asset.size -isnot [long]) -or $asset.size -lt 1 -or $asset.size -gt $limits[$n]){
            throw 'Unexpected controller release asset record.'
        }
        $url='https://github.com/'+$script:Repo+'/releases/download/'+$tag+'/'+$n
        if($asset.browser_download_url -cne $url){throw 'Unexpected controller asset download URI.'}
        $assets[$n]=[pscustomobject]@{Name=$n;Uri=$url;Bytes=[long]$asset.size;Sha256=$asset.digest.Substring(7)}
    }
    # Distribution tag is distinct from the existing Home runtime three
    # assets. It must resolve to the exact original attested Home build tag.
    $source=Resolve-CafeGitHubControllerTagCommit $tag
    if((Resolve-CafeGitHubControllerTagCommit $buildTag) -cne $source){throw 'Controller distribution source differs from the approved build tag.'}
    [pscustomobject]@{Status='ControllerReleaseLocatedNotVerified';Family='HomeController';Version=$Version;
        Tag=$tag;BuildRef=('refs/tags/'+$buildTag);SourceSha=$source;Assets=$assets}
}
function Find-CafeImmutableGitHubHomeControllerUpdate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$HighWaterControllerVersion,[switch]$WithMaintenanceHelper)
    $highest=& $script:Core {param($v) Get-CafeManagedVersion $v} $HighWaterControllerVersion
    $reply=Get-CafeImmutableGitHubJson 'releases?per_page=25'
    $listing=@($reply)
    if($listing.Count -gt 25){throw 'Unexpected controller release listing size.'}
    $candidateVersion=$null
    foreach($release in $listing){
        if(-not $release -or -not $release.PSObject.Properties['tag_name'] -or
           $release.tag_name -isnot [string] -or
           $release.tag_name -cnotmatch '\Acafe-github-home-controller-v(\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8})\z'){continue}
        $text=$Matches[1]
        if(-not $release.PSObject.Properties['immutable'] -or $release.immutable -isnot [bool] -or -not $release.immutable -or
           -not $release.PSObject.Properties['draft'] -or $release.draft -isnot [bool] -or $release.draft -or
           -not $release.PSObject.Properties['published_at'] -or -not $release.published_at){continue}
        try{$v=& $script:Core {param($a) Get-CafeManagedVersion $a} $text}catch{continue}
        if($v -gt $highest){$highest=$v;$candidateVersion=$text}
    }
    if($candidateVersion){Resolve-CafeImmutableGitHubHomeController -Version $candidateVersion -MinimumControllerVersion $HighWaterControllerVersion -WithMaintenanceHelper:$WithMaintenanceHelper}
}
function Test-CafeUnpublishedStarterReviewTag([string]$Version){
    # Explicit review only. A real 404 on the exact fixed GitHub release tag
    # means unpublished; rate limits, timeouts, malformed replies and other
    # errors never authorize a build-only trial.
    try{
        if((& $script:Core {param($v) Get-CafeManagedVersion $v} $Version) -le (& $script:Core {Get-CafeManagedVersion '2026.12.23.1'})){return $false}
        $null=Get-CafeImmutableGitHubJson ('releases/tags/cafe-github-starter-v'+$Version)
        return $false
    }catch{
        try{return ($_.Exception -is [Net.WebException] -and $_.Exception.Status -eq [Net.WebExceptionStatus]::ProtocolError -and
            $_.Exception.Response -and $_.Exception.Response.StatusCode -eq [Net.HttpStatusCode]::NotFound)}catch{return $false}
    }
}
Export-ModuleMember -Function Resolve-CafeImmutableGitHubRuntime,Find-CafeGitHubHomeUpdate,Find-CafeGitHubCoreUpdate,Find-CafeGitHubStarterUpdate,Resolve-CafeImmutableGitHubHomeController,Find-CafeImmutableGitHubHomeControllerUpdate,Test-CafeUnpublishedStarterReviewTag
