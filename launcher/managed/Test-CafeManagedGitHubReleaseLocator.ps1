#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubReleaseLocator.psm1') -PassThru -Force -DisableNameChecking
Add-Type -TypeDefinition @"
using System.Net;
public sealed class CafeStarterFixtureResponse : WebResponse {
    public HttpStatusCode StatusCode { get; private set; }
    public CafeStarterFixtureResponse(HttpStatusCode code) { StatusCode=code; }
}
"@
& $m {
    $script:FixtureMode='normal'
    function script:Get-CafeImmutableGitHubJson([string]$Relative){
        if($Relative -ceq 'releases?per_page=25'){
            return @(
                [pscustomobject]@{tag_name='cafe-github-home-v2026.12.22.1';immutable=$true;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-home-v2026.12.22.10';immutable=$false;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-home-v2026.12.22.3';immutable=$true;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-starter-v2026.12.24.1';immutable=$true;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-starter-v2026.12.24.5';immutable=$false;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-starter-v2026.12.24.9';immutable=$true;draft=$true;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-home-v2026.12.22.2';immutable=$true;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-home-v2026.12.22.11';immutable=$true;draft=$true;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-core-v2026.12.23.1';immutable=$true;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-core-v2027.02.03.1';immutable=$true;draft=$true;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-core-v2027.02.03.2';immutable=$false;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-HOME-v2027.02.03.1';immutable=$true;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='v99.0.0';immutable=$true;draft=$false;published_at='yes'},
                [pscustomobject]@{tag_name='cafe-github-home-v2026.12.23.2';draft=$false;published_at='yes'})
        }
        if($Relative -cmatch 'releases/tags/(cafe-github-(core|home|starter)-v[0-9.]+)$'){
            if($script:FixtureMode -cin @('notFound','forbidden','timeout')){
                if($script:FixtureMode -ceq 'timeout'){throw [Net.WebException]::new('fixture timeout',[Net.WebExceptionStatus]::Timeout)}
                $code=if($script:FixtureMode -ceq 'notFound'){[Net.HttpStatusCode]::NotFound}else{[Net.HttpStatusCode]::Forbidden}
                throw [Net.WebException]::new('fixture status',$null,[Net.WebExceptionStatus]::ProtocolError,[CafeStarterFixtureResponse]::new($code))
            }
            $tag=$Matches[1];$family=$Matches[2]
            $assets=@(foreach($n in @("cafe-$family-runtime.manifest.json","cafe-$family-runtime.zip",'runtime-proof.jsonl')){
                [pscustomobject]@{name=$n;state='uploaded';digest=('sha256:'+('1'*64));size=200;
                    browser_download_url="https://github.com/fabjoncela/Cs-script/releases/download/$tag/$n"}
            })
            if($script:FixtureMode -ceq 'redirect'){$assets[0].browser_download_url='https://example.invalid/elsewhere'}
            if($script:FixtureMode -ceq 'duplicate'){$assets[1]=$assets[0]}
            if($script:FixtureMode -ceq 'extra'){$assets+=@($assets[0])}
            if($script:FixtureMode -ceq 'oversized'){$assets[0].size=32MB}
            if($script:FixtureMode -ceq 'missingDigest'){$assets[0].digest=$null}
            if($script:FixtureMode -ceq 'otherFamily'){$assets[1].name='other.zip'}
            return [pscustomobject]@{tag_name=$tag;immutable=($script:FixtureMode -cne 'mutable');
                draft=($script:FixtureMode -ceq 'draft');published_at='2026-12-22T12:00:00Z';assets=$assets}
        }
        if($Relative -cmatch 'git/ref/tags/(cafe-github-(?:core|home|starter)-v[0-9.]+)$'){
            $ref='refs/tags/'+$Matches[1]
            if($script:FixtureMode -ceq 'wrongRef'){$ref+='-extra'}
            $type=if($script:FixtureMode -cin @('annotated','nested')){'tag'}else{'commit'}
            return [pscustomobject]@{ref=$ref;object=@{type=$type;sha=('2'*40)}}
        }
        if($Relative -ceq ('git/tags/'+('2'*40))){
            $type=if($script:FixtureMode -ceq 'nested'){'tag'}else{'commit'}
            return [pscustomobject]@{tag='cafe-github-home-v2026.12.22.2';sha=('2'*40);object=@{type=$type;sha=('3'*40)}}
        }
        throw 'Unexpected fixture API route.'
    }
}
$base=@{Family='Home';Version='2026.12.22.2';MinimumVersion='2026.12.22.1'}
function Mode([string]$Name){& $m {param($v)$script:FixtureMode=$v} $Name}
function Reject([hashtable]$Arguments,[string]$Label){
    $rejected=$false
    try{$null=Resolve-CafeImmutableGitHubRuntime @Arguments}catch{$rejected=$true}
    if(-not $rejected){throw "Accepted invalid release: $Label"}
}
$homeResult=Resolve-CafeImmutableGitHubRuntime @base
if($homeResult.Status -cne 'ImmutableReleaseLocatedNotVerified' -or $homeResult.SourceSha -cne ('2'*40) -or $homeResult.Assets.Count -ne 3){throw 'Incorrect lightweight tag resolution.'}
$core=Resolve-CafeImmutableGitHubRuntime -Family Core -Version '2026.12.22.2' -MinimumVersion '2026.12.22.1'
if(-not $core.Assets.ContainsKey('cafe-core-runtime.zip') -or $core.Assets.ContainsKey('cafe-home-runtime.zip')){throw 'Core resolved a Home asset.'}
Mode annotated
if((Resolve-CafeImmutableGitHubRuntime @base).SourceSha -cne ('3'*40)){throw 'Incorrect annotated tag resolution.'}
foreach($kind in @('mutable','draft','redirect','duplicate','extra','oversized','missingDigest','otherFamily','wrongRef','nested')){
    Mode $kind
    Reject $base $kind
}
Mode normal
$base.MinimumVersion=$base.Version
Reject $base 'equal version'
$base.MinimumVersion='2027.01.01.1'
Reject $base 'downgrade'
$offer=Find-CafeGitHubHomeUpdate -CurrentVersion '2026.12.22.1'
if($offer.Version -cne '2026.12.22.3' -or $offer.SourceSha -cne ('2'*40)){throw 'Wrong highest immutable Home update.'}
if(Find-CafeGitHubHomeUpdate -CurrentVersion '2026.12.22.3'){throw 'Update discovery accepted a downgrade or a draft.'}
$offer=Find-CafeGitHubCoreUpdate -HighWaterVersion '2026.12.22.1'
if($offer.Family -cne 'Core' -or $offer.Version -cne '2026.12.23.1' -or
   -not $offer.Assets.ContainsKey('cafe-core-runtime.zip')){throw 'Wrong highest immutable Core update.'}
if(Find-CafeGitHubCoreUpdate -HighWaterVersion '2026.12.23.1'){throw 'Core discovery accepted an older/draft/mutable/cross-family release.'}
$starter=Find-CafeGitHubStarterUpdate -CurrentVersion '2026.12.23.4'
if($starter.Family -cne 'Starter' -or $starter.Version -cne '2026.12.24.1' -or
   $starter.Status -cne 'ImmutableReleaseLocatedNotVerified' -or -not $starter.Assets.ContainsKey('cafe-starter-runtime.zip') -or
   $starter.Assets.ContainsKey('cafe-home-runtime.zip')){throw 'Starter locator selected another family or an untrusted release.'}
if(Find-CafeGitHubStarterUpdate -CurrentVersion '2026.12.24.1'){throw 'Starter locator accepted downgrade, mutable, or draft.'}
$starterArgs=@{Family='Starter';Version='2026.12.24.1';MinimumVersion='2026.12.23.4'}
foreach($kind in @('mutable','draft','redirect','duplicate','extra','oversized','missingDigest','otherFamily','wrongRef')){
    Mode $kind
    Reject $starterArgs ('Starter '+$kind)
}
'PASS: exact immutable Core, Home and optional Starter candidate discovery, annotated tags and fail-closed metadata. No release was downloaded, published, or installed.'

# The review gate accepts only an actual 404 protocol signal for the fixed
# newer Starter release tag; never a generic failure or published release.
foreach($case in @(@('notFound',$true),@('forbidden',$false),@('timeout',$false),@('normal',$false),@('draft',$false))){
    Mode $case[0]
    if((Test-CafeUnpublishedStarterReviewTag '2026.12.24.19') -ne $case[1]){throw 'Unexpected exact unpublished review gate.'}
}
Mode 'notFound'
if((Test-CafeUnpublishedStarterReviewTag '2026.12.23.1') -or (Test-CafeUnpublishedStarterReviewTag 'arbitrary/path')){throw 'Invalid review tag accepted.'}
'PASS: explicit review accepts only newer fixed-tag 404; published/draft/forbidden/timeout/invalid refused with no network.'
