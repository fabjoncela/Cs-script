$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHub.psm1') -Force -ErrorAction Stop
function Assert-Cafe($condition,[string]$message){if(-not $condition){throw $message}}
function New-TestRelease([string]$tag,[bool]$immutable=$true,[bool]$draft=$false,[bool]$preview=$false){
    [pscustomobject]@{
        tag_name=$tag;immutable=$immutable;draft=$draft;prerelease=$preview
        assets=@(
            [pscustomobject]@{name='cafe-home-runtime.manifest.json';size=827;state='uploaded';browser_download_url='https://unused.invalid/'}
            [pscustomobject]@{name='cafe-home-runtime.manifest.sig';size=384;state='uploaded'}
            [pscustomobject]@{name='cafe-home-runtime.zip';size=1400000;state='uploaded'}
        )
    }
}
$old=New-TestRelease 'cafe-home-runtime-v2026.12.18.3'
$next=New-TestRelease 'cafe-home-runtime-v2026.12.18.12'
$mutable=New-TestRelease 'cafe-home-runtime-v2026.12.18.13' $false
$draft=New-TestRelease 'cafe-home-runtime-v2026.12.18.14' $true $true
$preview=New-TestRelease 'cafe-home-runtime-v2026.12.18.15' $true $false $true
$badDate=New-TestRelease 'cafe-home-runtime-v2026.12.32.1'
$runner=New-TestRelease 'cafelauncher-web-runner-v0.7.13'
$duplicates=New-TestRelease 'cafe-home-runtime-v2026.12.18.16'
$duplicates.assets+=@($duplicates.assets[2])
$tooLarge=New-TestRelease 'cafe-home-runtime-v2026.12.18.17'
$tooLarge.assets[2].size=16777217
$missing=New-TestRelease 'cafe-home-runtime-v2026.12.18.18'
$missing.assets=@($missing.assets[0],$missing.assets[1])
$wrongCase=New-TestRelease 'cafe-home-runtime-v2026.12.18.19'
$wrongCase.assets[2].name='Cafe-home-runtime.zip'
$uploading=New-TestRelease 'cafe-home-runtime-v2026.12.18.20'
$uploading.assets[2].state='starter'
$partialMetadata=[pscustomobject]@{ tag_name='cafe-home-runtime-v2099.01.01.1' }
$selected=Select-CafeManagedGitHubRelease -Releases @($next,$old,$mutable,$draft,$preview,$badDate,$runner,$duplicates,$tooLarge,$missing,$wrongCase,$uploading,$partialMetadata) -MinimumVersion '2026.12.18.2'
Assert-Cafe ($selected.Version -ceq '2026.12.18.12') 'Choose only the highest complete immutable stable managed release.'
Assert-Cafe ($selected.Sizes['cafe-home-runtime.zip'] -eq 1400000) 'Selected release must have bounded asset lengths.'
Assert-Cafe ($null -eq (Select-CafeManagedGitHubRelease -Releases @($old,$next) -MinimumVersion '2026.12.18.12')) 'An equal or older release must not be offered.'
$rejected=$false
try{[void](Select-CafeManagedGitHubRelease -Releases @($next) -MinimumVersion 'broken')}catch{$rejected=$true}
Assert-Cafe $rejected 'Invalid local version state must not become a fresh install.'
$nonRoot=Join-Path ([IO.Path]::GetTempPath()) ('CafeNoPublisher-'+[Guid]::NewGuid().ToString('N'))
$r=Invoke-CafeManagedGitHubStage -Root $nonRoot
Assert-Cafe ($r.Status -ceq 'PublisherKeyRequired') 'Do not request a release for an unprovisioned publisher.'
Assert-Cafe (-not (Test-Path -LiteralPath $nonRoot)) 'The release checker must not create a managed installation.'
'Cafe managed GitHub discovery checks passed without network or PC changes.'
