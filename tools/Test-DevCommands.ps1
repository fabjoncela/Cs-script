#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
$script=Join-Path $repo 'dev.ps1'
$winps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
function Run-Dev([string[]]$Arguments,[bool]$Success){
    $old=$ErrorActionPreference;$ErrorActionPreference='Continue'
    try{$result=@(& $winps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script @Arguments 2>&1);$code=$LASTEXITCODE}
    finally{$ErrorActionPreference=$old}
    if(($code -eq 0) -ne $Success){throw ('Unexpected developer command outcome: '+($Arguments -join ' ')+': '+($result -join [char]10))}
    return ($result -join [char]10)
}
function Check([bool]$Condition,[string]$ErrorText){if(-not $Condition){throw $ErrorText}}
$before=@{};foreach($name in 'cafe.bat','README.md','context.md','.github\cafe-routine-release.json'){$before[$name]=(Get-FileHash -LiteralPath (Join-Path $repo $name)).Hash}
$gitBefore=@(& git -C $repo status --porcelain)
Push-Location ([IO.Path]::GetTempPath())
try{
    $help=Run-Dev @('help') $true
    foreach($action in 'check','build','test','release','status','dashboard'){Check ($help.Contains($action)) 'Help omitted an actual command.'}
    foreach($argsList in @(
        ,@('publish')
        ,@('build')
        ,@('build','-Component','Home')
        ,@('test')
        ,@('test','-Component','Other')
        ,@('check','-Online')
        ,@('dashboard')
        ,@('release','-Online','-Json')
        ,@('status','-Online','-GitHubCli','bad')
        ,@('dashboard','-Online','-GitHubCli','relative.exe')
        ,@('release','-ReleaseTag','v1')
        ,@('status','-PrNumber','1')
        ,@('status','-Online','-RunId','--bogus')
        ,@('release','-Online','-ReleaseTag','../bad')
    )){$null=Run-Dev $argsList $false}
    $check=Run-Dev @() $true
    Check (([regex]::Matches($check,'Canonical portable source check PASS:')).Count -eq 2 -and ([regex]::Matches($check,'Embedded sources are current')).Count -eq 2) 'Default check did not exercise all four working/staged canonical and packer gates.'
    $text=Run-Dev @('test','-Component','Discovery') $true
    Check ($text -match 'PASS: Steam registry/VDF discovery') 'Actual scoped discovery fixture did not run.'
    $text=Run-Dev @('build','-Component','Runner') $true
    $m=[regex]::Match($text,'(?m)^BuildOnlyUnsigned: (?<file>.+?CafeLauncherWebRunner\.exe)\r?$')
    Check $m.Success 'Scratch build result missing.'
    $file=[IO.Path]::GetFullPath($m.Groups['file'].Value)
    $dir=[IO.Path]::GetDirectoryName($file)
    Check ([IO.Path]::GetDirectoryName($dir) -ieq ([IO.Path]::GetTempPath().TrimEnd('\')) -and [IO.Path]::GetFileName($dir) -cmatch '\ACafeRunnerDev-[a-f0-9]{32}\z' -and [IO.File]::Exists($file) -and ([IO.File]::GetAttributes($dir)-band [IO.FileAttributes]::ReparsePoint) -eq 0) 'Scratch path not exact.'
    Check ((Get-AuthenticodeSignature -LiteralPath $file).Status -eq 'NotSigned') 'Local build unexpectedly trusted.'
    [IO.File]::Delete($file);[IO.Directory]::Delete($dir,$false)
    # Shallow hosted checkout may not have origin/main. Never fetch as part of
    # a local fixture; exercise both status and release when the ref exists.
    & git -C $repo show-ref --verify --quiet refs/remotes/origin/main
    if($LASTEXITCODE -eq 0){
        $null=Run-Dev @('status') $true
        $text=Run-Dev @('release') $true
        Check ($text.Contains('Managed routine release plan (read only)')) 'Actual local release dry-run did not run.'
    }else{Write-Output 'Local status/release dry-run require known origin/main; shallow fixture skipped these two.'}
}finally{Pop-Location}
foreach($name in $before.Keys){Check ((Get-FileHash -LiteralPath (Join-Path $repo $name)).Hash -ceq $before[$name]) 'A local command changed tracked release/source bytes.'}
Check ((@(& git -C $repo status --porcelain) -join [char]10) -ceq ($gitBefore -join [char]10)) 'Local developer fixtures changed checkout status.'
'PASS: actual help/build/test and available local release/status; invalid combinations refused; source/release state unchanged.'
exit 0
