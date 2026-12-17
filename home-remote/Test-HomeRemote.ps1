# Portable parser and worker tests. Does not change registry, start a real app,
# contact a dashboard, or require a Windows desktop.
$ErrorActionPreference='Stop'
$base=Split-Path -Parent $PSScriptRoot
$launcher=Join-Path $base 'cafe.bat'
$raw=[IO.File]::ReadAllText($launcher)
$source=($raw -split '(?m)^# POWERSHELL_GUI\r?\n',2)[1]
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join "`n")}
$agent=Join-Path $PSScriptRoot 'HomeRemote.ps1'
[void][Management.Automation.Language.Parser]::ParseFile($agent,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors -join "`n")}
$worker=$ast.Find({param($n)
    $n -is [Management.Automation.Language.IfStatementAst] -and
    $n.Clauses[0].Item1.Extent.Text -ceq '$env:CAFE_HOME_ACTION'
},$false)
if(-not $worker){throw 'Missing Home worker.'}
$hash=(Get-FileHash -LiteralPath $agent -Algorithm SHA256).Hash
if(-not $raw.Contains($hash.ToLowerInvariant())){throw 'Package hash mismatch.'}

$tmp=Join-Path ([IO.Path]::GetTempPath()) ('cafe-home-test-'+[guid]::NewGuid().ToString('N'))
$saved=@{}
foreach($key in @('LOCALAPPDATA','CAFE_HOME_ACTION','CAFE_WEB_ACTION')){$saved[$key]=[Environment]::GetEnvironmentVariable($key)}
function Assert-Result($Expected,[string]$Action) {
    $env:CAFE_HOME_ACTION=$Action
    & (Join-Path $PSHOME $(if($PSVersionTable.PSEdition -eq 'Desktop'){'powershell.exe'}elseif($env:OS -eq 'Windows_NT'){'pwsh.exe'}else{'pwsh'})) -NoProfile -File (Join-Path $tmp 'Worker.ps1')
    if($LASTEXITCODE -ne $Expected){throw "Expected $Expected, got $LASTEXITCODE for $Action."}
}
try{
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $remote=Join-Path $tmp 'CafeLauncher/HomeRemote'
    New-Item -ItemType Directory -Path $remote -Force | Out-Null
    $agentAst=[Management.Automation.Language.Parser]::ParseFile($agent,[ref]$tokens,[ref]$errors)
    $logFn=$agentAst.Find({param($n)
        $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Write-HomeRemoteLog'
    },$true)
    if(-not $logFn){throw 'Missing Home Remote action logger.'}
    . ([ScriptBlock]::Create($logFn.Extent.Text))
    $savedTemp=@{TEMP=$env:TEMP;TMP=$env:TMP;TMPDIR=$env:TMPDIR}
    $env:TEMP=$tmp; $env:TMP=$tmp; $env:TMPDIR=$tmp
    try{
        Write-HomeRemoteLog 'open-steam' 'launch_requested' 42
        Write-HomeRemoteLog 'detect-pc' 'detected_steam' 123
        Write-HomeRemoteLog "unexpected`nunsafe" 'failed' 0
        Write-HomeRemoteLog 'open-nvidia' 'unexpected-response' 0
        $logged=@(Get-Content -LiteralPath (Join-Path $tmp 'CafeLauncher.log'))
        if($logged.Count -ne 2 -or $logged[0] -cnotmatch '\[remote\] Open Steam: launch requested \(42 ms\)$' -or
           $logged[1] -cnotmatch '\[remote\] Detect PC: Steam detected \(123 ms\)$'){throw 'Unexpected local Home Remote log.'}
    }finally{
        foreach($key in $savedTemp.Keys){[Environment]::SetEnvironmentVariable($key,$savedTemp[$key])}
    }
    $env:LOCALAPPDATA=$tmp
    $env:CAFE_WEB_ACTION=$null
    $fixture=@'
function Get-SteamExecutable { 'fake steam' }
function Get-PCDiagnostics { param([switch]$AsObject); @{Steam=@{Status='DETECTED'}} }
function Open-NvidiaControlPanel { param([switch]$ReturnStatus); $false }
function Start-Process { param($FilePath); if($FilePath -cne 'fake steam'){throw 'Unexpected launch'} }
'@
    Set-Content -LiteralPath (Join-Path $tmp 'Worker.ps1') -Value ($fixture+"`n"+$worker.Extent.Text)
    $device=Join-Path $tmp 'CafeLauncher/DeviceSettings.json'
    Set-Content -LiteralPath $device -Value '{"Environment":"HomePC"}'
    Assert-Result 25 'open-steam' # not paired
    Set-Content -LiteralPath (Join-Path $remote 'Device.json') -Value '{}'
    Set-Content -LiteralPath $device -Value '{"Environment":"InternetCafe"}'
    Assert-Result 25 'open-steam'
    Set-Content -LiteralPath $device -Value '{"Environment":"HomePC"}'
    Assert-Result 20 'open-steam'
    Assert-Result 21 'open-nvidia'
    Assert-Result 22 'detect-pc'
    Assert-Result 24 'other-action'
    $env:CAFE_WEB_ACTION='detect-pc'
    Assert-Result 24 'open-steam'
}finally{
    foreach($key in $saved.Keys){[Environment]::SetEnvironmentVariable($key,$saved[$key])}
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host 'Home Remote PowerShell checks passed.'
exit 0
