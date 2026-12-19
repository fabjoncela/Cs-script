#Requires -Version 5.1
# Dedicated disposable hosted VM only. No production tasks, credentials, or APIs.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'push' -or
    $env:GITHUB_REF -cne 'refs/heads/dot/home-native-route-hosted-fixture' -or $env:CAFE_NATIVE_ROUTE_FIXTURE -cne '1'){
    throw 'The native route experiment runs only in its dedicated disposable hosted VM.'
}
function Assert([bool]$Okay,[string]$Message){if(-not $Okay){throw $Message}}
$nonce=[guid]::NewGuid().ToString('N')
$userName='CafeNt'+$nonce.Substring(0,12)
$taskName='CafeNativeRouteFixture-'+$nonce
$public=[IO.Path]::GetFullPath($env:PUBLIC).TrimEnd('\')
$root=[IO.Path]::GetFullPath((Join-Path $public $taskName))
Assert ($root -ceq ($public+'\'+$taskName)) 'Fixture workspace escaped its root.'
$data=Join-Path $root 'data'
$source=Join-Path $root 'source'
$principal=$env:COMPUTERNAME+'\'+$userName
$secure=ConvertTo-SecureString ('Fxt!7-'+[guid]::NewGuid().ToString('N')) -AsPlainText -Force
$createdUser=$false
$folder=$null
$proc=$null
try{
    $null=New-Item -ItemType Directory -Path $root,$data,$source
    $fixtureUser=New-LocalUser -Name $userName -Password $secure -Description 'Disposable native Home route CI fixture' -AccountExpires (Get-Date).AddHours(1)
    $createdUser=$true
    $sid=$fixtureUser.SID.Value
    $icacls=Join-Path $env:SystemRoot 'System32\icacls.exe'
    & $icacls $root '/grant' ('*'+$sid+':(OI)(CI)RX') | Out-Null
    Assert ($LASTEXITCODE -eq 0) 'Cannot grant fixture source-read ACL.'
    & $icacls $data '/grant' ('*'+$sid+':(OI)(CI)M') | Out-Null
    Assert ($LASTEXITCODE -eq 0) 'Cannot grant fixture result-write ACL.'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-FixtureOwner.ps1') -Destination $source
    $repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..')).Path
    Copy-Item -LiteralPath (Join-Path $repo 'cafe.bat') -Destination $source
    $managed=Join-Path $source 'home-remote\managed'
    $null=New-Item -ItemType Directory -Path $managed
    Copy-Item -LiteralPath (Join-Path $repo 'home-remote\HomeRemote.ps1') -Destination (Join-Path $source 'home-remote')
    foreach($file in Get-ChildItem -LiteralPath (Join-Path $repo 'home-remote\managed') -File){
        if($file.Extension -cin @('.psm1','.ps1')){Copy-Item -LiteralPath $file.FullName -Destination $managed}
    }

    # Administrator observes/cleans only the unique synthetic task. The
    # standard fixture user creates it itself; no foreign owner assignment.
    $service=New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder=$service.GetFolder('\')
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argsText='-NoProfile -NonInteractive -File "'+(Join-Path $source 'Invoke-FixtureOwner.ps1')+'" -Root "'+$root+'" -FixtureUser "'+$userName+'" -FixtureSid "'+$sid+'"'
    $runner=Get-Process -Id $PID
    try{Write-Host ("Hosted parent execution session is nonzero="+($runner.SessionId -ne 0))}finally{$runner.Dispose()}
    $proc=Start-Process -FilePath $exe -ArgumentList $argsText -WorkingDirectory $source -Credential ([pscredential]::new($principal,$secure)) -LoadUserProfile -WindowStyle Hidden -PassThru
    Assert ($proc.WaitForExit(120000)) 'Disposable operator exceeded the fixture limit.'
    $reportPath=Join-Path $data 'result.json'
    Assert (Test-Path -LiteralPath $reportPath -PathType Leaf) 'A bounded native fixture report was not available.'
    $report=Get-Content -Raw -LiteralPath $reportPath | ConvertFrom-Json
    $report|ConvertTo-Json -Depth 5
    $observedExit=$proc.ExitCode
    Write-Host ('Disposable child exit status visible to parent: '+$(if($null -eq $observedExit){'unavailable'}else{[string]$observedExit}))
    Assert ($report.HResult -eq 0 -and ($null -eq $observedExit -or $observedExit -eq 0)) 'Disposable non-elevated fixture did not complete.'
    if($report.SignInTaskCreated){
        $check=$folder.GetTask($taskName)
        Assert ([string]$check.Path -ceq ('\'+$taskName) -and -not $check.Enabled -and [int]$check.State -eq 1) 'The fixture must never enable or run a task.'
    }
}finally{
    if($proc){$proc.Dispose()}
    if($folder){
        try{
            $check=$folder.GetTask($taskName)
            if($check.Path -ceq ('\'+$taskName)){$folder.DeleteTask($taskName,0)}
        }catch{
            $code=$_.Exception.HResult
            if($code -ne -2147024894 -and $_.Exception.InnerException){$code=$_.Exception.InnerException.HResult}
            if($code -ne -2147024894){Write-Warning 'Temporary task cleanup was not confirmed; the test VM will be discarded.'}
        }
    }
    if($createdUser){Remove-LocalUser -SID $fixtureUser.SID}
    if($root -ceq ($public+'\'+$taskName) -and (Test-Path -LiteralPath $root -PathType Container)){Remove-Item -LiteralPath $root -Recurse -Force}
}
