#Requires -Version 5.1
[CmdletBinding(PositionalBinding=$false)]
param(
    [Parameter(Position=0)][ValidateSet('help','check','build','test','release','status','dashboard')][string]$Action='check',
    [ValidateSet('Launcher','Profiles','Graphics','Discovery','Core','Home','Runner','Center','Portable')][string]$Component,
    [switch]$Online,
    [switch]$Json,
    [string]$GitHubCli,
    [ValidatePattern('\A[1-9][0-9]{0,18}\z')][string]$PrNumber,
    [ValidatePattern('\A[1-9][0-9]{0,18}\z')][string]$RunId,
    [ValidatePattern('\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\z')][string]$ReleaseTag
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Invoke-DevNative([string]$Name,[string[]]$Arguments) {
    $application=Get-Command $Name -CommandType Application -ErrorAction Stop | Select-Object -First 1
    & $application.Source @Arguments
    if($LASTEXITCODE -ne 0){throw "$Name failed (exit $LASTEXITCODE)."}
}
function Resolve-DevPython {
    # Match the canonical source hook: Windows Store aliases may exist without
    # a usable Python. Require an actual Python 3 before running any checks.
    foreach($name in 'py.exe','python3.exe','python.exe'){
        $candidates=@(Get-Command $name -CommandType Application -ErrorAction SilentlyContinue)
        foreach($candidate in $candidates){
            try{& $candidate.Source -B -c 'import sys; sys.exit(sys.version_info.major != 3)' 2>$null | Out-Null
                if($LASTEXITCODE -eq 0){return $candidate.Source}
            }catch{}
        }
    }
    throw 'Canonical portable source checks require a working Python 3.'
}
function Invoke-DevFixture([string]$Relative,[string[]]$Extra=@()) {
    $winps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $path=Join-Path $PSScriptRoot $Relative
    & $winps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $path @Extra
    if($LASTEXITCODE -ne 0){throw "$Relative failed (exit $LASTEXITCODE)."}
}
if($Component -and $Action -notin @('build','test')){throw 'Component is only valid for build or test.'}
if($Online -and $Action -notin @('release','status','dashboard')){throw 'Online is only valid for release, status or dashboard.'}
if($Action -eq 'dashboard' -and -not $Online){throw 'Dashboard requires explicit Online.'}
if($Json -and $Action -ne 'dashboard'){throw 'Json is only valid for dashboard.'}
if($GitHubCli -and $Action -ne 'dashboard'){throw 'GitHubCli is only valid for dashboard.'}
if(($PrNumber -or $RunId) -and ($Action -ne 'status' -or -not $Online)){throw 'PrNumber/RunId require status -Online.'}
if($ReleaseTag -and ($Action -ne 'release' -or -not $Online)){throw 'ReleaseTag requires release -Online.'}
if($Action -in @('build','test') -and -not $Component){throw 'Choose an explicit component; run dev.ps1 help.'}
Push-Location -LiteralPath $PSScriptRoot
$priorPrompt=@{}
try {
    if($Online){
        foreach($name in 'GIT_TERMINAL_PROMPT','GCM_INTERACTIVE','GH_PROMPT_DISABLED'){$priorPrompt[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
        $env:GIT_TERMINAL_PROMPT='0';$env:GCM_INTERACTIVE='Never';$env:GH_PROMPT_DISABLED='1'
    }
    switch($Action){
        'help' {
            @"
Cafe developer commands (Windows PowerShell 5.1):
  .\dev.ps1                         Local check (default)
  .\dev.ps1 check                   Local Git diff + canonical working/staged, packer and metadata/source checks
  .\dev.ps1 status                  Local checkout / known origin/main
  .\dev.ps1 status -Online          Read-only GitHub PR and run inventory
  .\dev.ps1 status -Online -PrNumber <id> -RunId <id>
  .\dev.ps1 build -Component Runner Disposable unsigned native build only
  .\dev.ps1 test -Component Launcher|Profiles|Graphics|Discovery|Core|Home|Runner|Center|Portable
  .\dev.ps1 release                 Local managed plan + portable version dry-run
  .\dev.ps1 release -Online         Read-only GitHub release inventory
  .\dev.ps1 release -Online -ReleaseTag <exact-tag>
  .\dev.ps1 dashboard -Online      Read-only current GitHub candidate/review/published table
  .\dev.ps1 dashboard -Online -Json  Same observation as machine-readable JSON
  Optional dashboard -GitHubCli <absolute path to trusted gh.exe>

No command publishes, dispatches, merges, installs, starts Cafe, changes
pairing, or grants release/operation authority. Core/Home managed release
builds require their existing reviewed workflow; use test for local fixtures.
"@
        }
        'check' {
            Invoke-DevNative 'git.exe' @('status','--short','--branch')
            Invoke-DevNative 'git.exe' @('-c','core.whitespace=cr-at-eol','diff','--check')
            Invoke-DevNative 'git.exe' @('-c','core.whitespace=cr-at-eol','diff','--cached','--check')
            $python=Resolve-DevPython
            Invoke-DevNative $python @('-B','tools/cafe_portable_source.py','check')
            Invoke-DevNative $python @('-B','tools/cafe_portable_source.py','check','--index')
            Invoke-DevNative $python @('-B','shared-features/pack_sources.py','--check')
            Invoke-DevNative $python @('-B','shared-features/pack_sources.py','--check-index')
            Invoke-DevFixture 'tools\Test-ContextFreshness.ps1'
            Invoke-DevFixture 'tools\Test-CafePowerShellReservedWrites.ps1'
        }
        'status' {
            Invoke-DevNative 'git.exe' @('status','--short','--branch')
            Invoke-DevNative 'git.exe' @('branch','-vv')
            if($Online){Invoke-DevNative 'git.exe' @('fetch','--no-tags','origin','main')}
            Invoke-DevNative 'git.exe' @('log','-1','--oneline','origin/main')
            Invoke-DevNative 'git.exe' @('diff','--stat','origin/main...HEAD')
            if($Online){
                if($PrNumber){Invoke-DevNative 'gh.exe' @('pr','checks',$PrNumber,'--repo','fabjoncela/Cs-script')}
                else{Invoke-DevNative 'gh.exe' @('pr','list','--repo','fabjoncela/Cs-script')}
                if($RunId){Invoke-DevNative 'gh.exe' @('run','view',$RunId,'--repo','fabjoncela/Cs-script','--json','headSha,status,conclusion,jobs')}
                else{Invoke-DevNative 'gh.exe' @('run','list','--repo','fabjoncela/Cs-script','--limit','10')}
            }
        }
        'dashboard' {
            $python=Resolve-DevPython
            $format=if($Json){'json'}else{'markdown'}
            if($GitHubCli){
                if(-not [IO.Path]::IsPathRooted($GitHubCli) -or [IO.Path]::GetFileName($GitHubCli) -ine 'gh.exe'){throw 'GitHubCli must name the absolute existing trusted gh.exe.'}
                $gh=(Get-Item -LiteralPath $GitHubCli -ErrorAction Stop)
                if($gh.PSIsContainer -or ($gh.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected GitHub CLI file.'}
                $cli=$gh.FullName
            }else{$cli=(Get-Command gh.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source}
            Invoke-DevNative $python @('-B','tools/cafe_release_dashboard.py','--format',$format,'--gh',$cli)
        }
        'build' {
            if($Component -ne 'Runner'){throw 'Local build supports Runner only. Use test for disposable Core/Home/Portable fixtures; use the separately approved managed build workflow for actual release artifacts.'}
            $scratch=Join-Path ([IO.Path]::GetTempPath()) ('CafeRunnerDev-'+[guid]::NewGuid().ToString('N'))
            $output=Join-Path $scratch 'CafeLauncherWebRunner.exe'
            Invoke-DevFixture 'web-runner\Build-WebRunner.ps1' @('-OutputPath',$output)
            if(-not [IO.File]::Exists($output)){throw 'Expected scratch build is absent.'}
            Write-Output "BuildOnlyUnsigned: $output"
        }
        'test' {
            $tests=@{
                Launcher=@('tools\Test-CafeLauncher.ps1','tools\Test-StartupApiTimings.ps1')
                Profiles=@('tools\Test-ProfileSave.ps1','tools\Test-ProfileHistory.ps1')
                Graphics=@('tools\Test-Graphics.ps1','tools\Test-GraphicsHistory.ps1')
                Discovery=@('tools\Test-SteamPathDiscovery.ps1')
                Core=@('launcher\managed\Test-CafeManagedInstallerBuild.ps1')
                Home=@('home-remote\managed\Test-CafeHomeRemoteUpdateDiscovery.ps1')
                Runner=@('tools\Test-WebRunnerCompatibility.ps1')
                Center=@('launcher\control-center\Test-CafeCenterStandaloneShortcutLeaseReview.ps1')
                Portable=@('tools\Test-CafePortableSourceReview.ps1')
            }
            foreach($fixture in $tests[$Component]){Invoke-DevFixture $fixture}
        }
        'release' {
            Write-Output 'Managed routine release plan (read only):'
            Get-Content -LiteralPath '.\.github\cafe-routine-release.json' -Raw
            Invoke-DevFixture 'tools\Auto-Bump-CafeRelease.ps1' @('-PreviousCommit','origin/main','-EventCommit','HEAD','-DryRun')
            if($Online){
                if($ReleaseTag){Invoke-DevNative 'gh.exe' @('api','--method','GET',('repos/fabjoncela/Cs-script/releases/tags/'+$ReleaseTag),'--jq','{id,tag_name,immutable,draft,prerelease,assets:[.assets[]|{id,name,size,digest}]}')}
                else{Invoke-DevNative 'gh.exe' @('release','list','--repo','fabjoncela/Cs-script','--limit','20')}
            }
        }
    }
}finally{
    foreach($name in $priorPrompt.Keys){[Environment]::SetEnvironmentVariable($name,$priorPrompt[$name],'Process')}
    Pop-Location
}
exit 0
