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
$registered=$false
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

    # Register a disabled, inert task only with its unique test name. Actual
    # installer/rebinding below has no admin token and won't register a task.
    $service=New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder=$service.GetFolder('\')
    $def=$service.NewTask(0)
    $def.RegistrationInfo.Description='Disposable fixture. This disabled task is never run.'
    $def.Principal.UserId=$principal
    $def.Principal.LogonType=3
    $def.Principal.RunLevel=0
    $def.Settings.Enabled=$false
    $def.Settings.Hidden=$true
    $def.Settings.ExecutionTimeLimit='PT5M'
    $def.Settings.DisallowStartIfOnBatteries=$false
    $def.Settings.StopIfGoingOnBatteries=$false
    $def.Settings.MultipleInstances=2
    $trigger=$def.Triggers.Create(9)
    $trigger.UserId=$principal
    $action=$def.Actions.Create(0)
    $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $action.Path=$exe
    $action.Arguments='-NoProfile -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('exit 89'))
    $descriptor='O:'+$sid+'G:SYD:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FA;;;'+$sid+')'
    $registeredTask=$folder.RegisterTaskDefinition($taskName,$def,2,$principal,$null,3,$descriptor)
    $registered=$true
    Assert ([string]$registeredTask.Path -ceq ('\'+$taskName) -and -not $registeredTask.Enabled -and [int]$registeredTask.State -eq 1) 'Fixture task is not an exact disabled route.'

    $argsText='-NoProfile -NonInteractive -File "'+(Join-Path $source 'Invoke-FixtureOwner.ps1')+'" -Root "'+$root+'" -FixtureUser "'+$userName+'" -FixtureSid "'+$sid+'"'
    $runner=Get-Process -Id $PID
    try{Write-Host ("Hosted parent execution session is nonzero="+($runner.SessionId -ne 0))}finally{$runner.Dispose()}
    $proc=Start-Process -FilePath $exe -ArgumentList $argsText -WorkingDirectory $source -Credential ([pscredential]::new($principal,$secure)) -LoadUserProfile -WindowStyle Hidden -PassThru
    Assert ($proc.WaitForExit(120000)) 'Disposable operator exceeded the fixture limit.'
    $reportPath=Join-Path $data 'result.json'
    Assert (Test-Path -LiteralPath $reportPath -PathType Leaf) 'A bounded native fixture report was not available.'
    $report=Get-Content -Raw -LiteralPath $reportPath | ConvertFrom-Json
    $report|ConvertTo-Json -Depth 5
    Assert ($proc.ExitCode -eq 0) 'Disposable non-elevated fixture did not complete.'
    $check=$folder.GetTask($taskName)
    Assert (-not $check.Enabled -and [int]$check.State -eq 1) 'The fixture must never enable or run a task.'
}finally{
    if($proc){$proc.Dispose()}
    if($registered){$folder.DeleteTask($taskName,0)}
    if($createdUser){Remove-LocalUser -SID $fixtureUser.SID}
    if($root -ceq ($public+'\'+$taskName) -and (Test-Path -LiteralPath $root -PathType Container)){Remove-Item -LiteralPath $root -Recurse -Force}
}
