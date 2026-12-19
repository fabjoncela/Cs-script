# No production data. Requires disposable GitHub-hosted account/task only.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:CAFE_RUN_SCHEDULER_FIXTURE -cne '1' -or
    $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'push' -or
    $env:GITHUB_REF -cne 'refs/heads/dot/home-scheduler-identity-fixture') {
    throw 'This fixture is only for the dedicated ephemeral GitHub-hosted push job.'
}
function Assert([bool]$condition, [string]$message) { if (-not $condition) { throw $message } }
function Wait-Observation([string]$path) {
    for ($i=0; $i -lt 60; $i++) {
        if (Test-Path -LiteralPath $path -PathType Leaf) { return (Get-Content -Raw -LiteralPath $path | ConvertFrom-Json) }
        $errorPath = [IO.Path]::ChangeExtension($path, 'error')
        if (Test-Path -LiteralPath $errorPath -PathType Leaf) {
            throw ('Native fixture error: ' + (Get-Content -Raw -LiteralPath $errorPath))
        }
        Start-Sleep -Milliseconds 250
    }
    throw ('No fixture observation: ' + [IO.Path]::GetFileName($path))
}
function Get-InstanceEvents([string]$path, [datetime]$start) {
    # Service-authored XML, not localized message text or a task-provided report.
    $filter = @{ LogName = 'Microsoft-Windows-TaskScheduler/Operational'; Id = 100, 101, 102, 104, 110, 129, 200, 201, 202, 203; StartTime = $start }
    $queryErrors = @()
    $events = Get-WinEvent -FilterHashtable $filter -ErrorAction SilentlyContinue -ErrorVariable queryErrors
    foreach ($queryError in $queryErrors) {
        if ($queryError.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound,*') { throw $queryError }
    }
    foreach ($event in $events) {
        $map = @{}
        foreach ($item in ([xml]$event.ToXml()).Event.EventData.Data) { $map[[string]$item.Name] = [string]$item.'#text' }
        if ($map['TaskName'] -ieq $path) { [pscustomobject]@{ Id = $event.Id; Fields = $map; Activity = $event.ActivityId; RelatedActivity = $event.RelatedActivityId } }
    }
}
$nonce = [guid]::NewGuid().ToString('N')
$public = [IO.Path]::GetFullPath($env:PUBLIC).TrimEnd('\')
$root = [IO.Path]::GetFullPath((Join-Path $public ('CafeSchedulerFixture-' + $nonce)))
Assert ($root -ceq ($public + '\CafeSchedulerFixture-' + $nonce)) 'Bad fixture workspace.'
$data = Join-Path $root 'data'
$userName = 'CafeFx' + $nonce.Substring(0,12)
$taskName = 'CafeSchedulerFixture-' + $nonce
$password = 'FxA!7-' + [guid]::NewGuid().ToString('N')
$secure = ConvertTo-SecureString $password -AsPlainText -Force
$principal = $env:COMPUTERNAME + '\' + $userName
$createdUser = $false
$grantedBatchRight = $false
$registered = $false
$changedLog = $false
$directProc = $null
$collector = [Diagnostics.Eventing.Reader.EventLogConfiguration]::new('Microsoft-Windows-TaskScheduler/Operational')
try {
    New-Item -ItemType Directory -Path $root, $data | Out-Null
    $fixtureUser = New-LocalUser -Name $userName -Password $secure -Description 'Disposable CI Scheduler fixture' -AccountExpires (Get-Date).AddHours(1)
    $createdUser = $true
    $sid = $fixtureUser.SID.Value
    # Server 2022 refused batch logon for the new user (0x80070569). This right
    # is scoped only to the throwaway SID; no group/default ACL changes.
    Add-Type -Path (Join-Path $PSScriptRoot 'HostedBatchRight.cs')
    $fixtureSidBytes = New-Object byte[] $fixtureUser.SID.BinaryLength
    $fixtureUser.SID.GetBinaryForm($fixtureSidBytes, 0)
    [HostedBatchRight]::Change($fixtureSidBytes, $true)
    $grantedBatchRight = $true
    $icacls = Join-Path $env:SystemRoot 'System32\icacls.exe'
    & $icacls $root '/grant' ('*' + $sid + ':(OI)(CI)RX') | Out-Null
    Assert ($LASTEXITCODE -eq 0) 'Fixture root read ACL failed.'
    & $icacls $data '/grant' ('*' + $sid + ':(OI)(CI)M') | Out-Null
    Assert ($LASTEXITCODE -eq 0) 'Fixture data write ACL failed.'
    $exe = Join-Path $root 'SchedulerTokenProbe.exe'
    $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /warnaserror /target:exe "/out:$exe" (Join-Path $PSScriptRoot 'SchedulerTokenProbe.cs')
    Assert ($LASTEXITCODE -eq 0) 'Native probe compile failed.'
    if (-not $collector.IsEnabled) {
        $collector.IsEnabled = $true
        $collector.SaveChanges()
        $changedLog = $true
    }
    $scheduler = New-Object -ComObject 'Schedule.Service'
    $scheduler.Connect()
    $folder = $scheduler.GetFolder('\')
    $task = $scheduler.NewTask(0)
    $task.Principal.UserId = $principal
    $task.Principal.LogonType = 1 # TASK_LOGON_PASSWORD; not interactive sign-in.
    $task.Principal.RunLevel = 0
    $task.Settings.ExecutionTimeLimit = 'PT1M'
    $task.Settings.AllowDemandStart = $true
    $task.Settings.DisallowStartIfOnBatteries = $false
    $action = $task.Actions.Create(0)
    $action.Path = $exe
    $action.Arguments = 'scheduled'
    $action.WorkingDirectory = $root
    $record = $folder.RegisterTaskDefinition($taskName, $task, 2, $principal, $password, 1, $null)
    $registered = $true
    $password = $null
    Assert ([string]$record.Path -ceq ('\' + $taskName)) 'Unexpected registered task path.'

    $start = (Get-Date).AddSeconds(-1)
    $directProc = Start-Process -FilePath $exe -ArgumentList 'direct' -WorkingDirectory $root -Credential ([pscredential]::new($principal, $secure)) -LoadUserProfile -WindowStyle Hidden -PassThru
    $directFacts = Wait-Observation (Join-Path $data 'direct.json')
    $run = $record.Run($null)
    $guid = [guid]$run.InstanceGuid
    Assert ($guid -ne [guid]::Empty) 'Scheduler did not assign an instance.'
    try { $scheduledFacts = Wait-Observation (Join-Path $data 'scheduled.json') }
    catch {
        $fresh = $folder.GetTask($taskName)
        Write-Host ('Hosted fixture task observation missing: state=' + $fresh.State + '; last result=' + $fresh.LastTaskResult)
        foreach ($event in @(Get-InstanceEvents $record.Path $start)) {
            Write-Host ('Fixture event ' + $event.Id + '; ResultCode=' + [string]$event.Fields['ResultCode'] +
                '; ErrorCode=' + [string]$event.Fields['ErrorCode'] + '; keys=' + (($event.Fields.Keys | Sort-Object) -join ','))
        }
        throw
    }
    Assert ($directFacts.sid -ceq $sid -and $scheduledFacts.sid -ceq $sid) 'The owner SID should be shared by both fixture processes.'
    Assert ($directFacts.pid -eq $directProc.Id -and $directFacts.pid -ne $scheduledFacts.pid) 'Fixture process IDs are wrong.'
    Assert ($directFacts.luid -cne $scheduledFacts.luid -and $scheduledFacts.type -eq 4) 'Expected independent LSA logons including a Scheduler batch logon.'
    $live = Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId=' + [int]$scheduledFacts.pid)
    Assert ($null -ne $live -and $live.ExecutablePath -ieq $exe -and [int]$live.SessionId -eq [int]$scheduledFacts.session) 'Live exact fixture process is not independently visible.'
    $instances = $record.GetInstances(0)
    Assert ($instances.Count -eq 1) 'Expected exactly one live instance.'
    $instance = $instances.Item(1)
    Assert (([guid]$instance.InstanceGuid -eq $guid) -and ([string]$instance.Path -ceq $record.Path) -and ([int]$instance.State -eq 4)) 'Scheduler live instance and registered task did not agree.'
    $events = @()
    for ($i=0; $i -lt 16; $i++) {
        $events = @(Get-InstanceEvents $record.Path $start)
        if (@($events | Where-Object Id -eq 129).Count -gt 0 -and @($events | Where-Object Id -eq 200).Count -gt 0) { break }
        Start-Sleep -Milliseconds 250
    }
    $matched = @($events | Where-Object { $_.Fields['TaskInstanceId'] -ieq $guid.ToString('B') })
    $pidEvents = @($events | Where-Object { $_.Id -eq 129 -and ($_.Fields['TaskInstanceId'] -ieq $guid.ToString('B') -or $_.Activity -eq $guid) })
    $actionEvents = @($matched | Where-Object Id -eq 200)
    $exact = @($pidEvents | Where-Object { $_.Fields['ProcessID'] -eq [string]$scheduledFacts.pid -and $_.Fields['Path'] -ieq $exe })
    $direct = @($pidEvents | Where-Object { $_.Fields['ProcessID'] -eq [string]$directFacts.pid })
    $actionMatch = @($actionEvents | Where-Object { $_.Fields['ActionName'] -ieq $exe })
    Assert ($direct.Count -eq 0) 'Same-owner direct process must not have an event for this task instance.'
    Write-Host ("Fixture evidence: same owner SID; different native LSA AuthenticationId; batch logon; exact COM task/path/instance/state. " +
        "Event129=$($pidEvents.Count); event200=$($actionEvents.Count); exact action PID/path=$($exact.Count); exact action event=$($actionMatch.Count); COM EnginePID equals action PID=$([int]$instance.EnginePID -eq [int]$scheduledFacts.pid). Direct token vs LSA desktop session equal=$($directFacts.session -eq $directFacts.lsaSession); batch token vs LSA desktop session equal=$($scheduledFacts.session -eq $scheduledFacts.lsaSession).")
    if ($exact.Count -eq 1 -and $actionMatch.Count -eq 1) {
        Write-Host 'HOSTED_BATCH_PROOF: exact observer-visible Scheduler instance and action PID; direct lookalike rejected.'
    } else {
        Write-Host 'HOSTED_BATCH_LIMIT: exact action ownership not proven; no fallback to same SID, process name, instance count, or EnginePID.'
        foreach ($event in $events) {
            Write-Host ("Fixture-event schema: " + $event.Id + ' ' + (($event.Fields.Keys | Sort-Object) -join ', ') +
                " same payload instance=$($event.Fields['TaskInstanceId'] -ieq $guid.ToString('B')); same activity=$($event.Activity -eq $guid); same related activity=$($event.RelatedActivity -eq $guid); matches action PID=$($event.Fields['ProcessID'] -eq [string]$scheduledFacts.pid).")
        }
    }
    Write-Host 'NOT PROVEN: genuine new interactive sign-in, normal-user event-reader access, production task/legacy worker ownership, or migration.'
}
finally {
    $cleanupErrors = @()
    foreach ($role in ('direct', 'scheduled')) {
        try { if (Test-Path -LiteralPath $data -PathType Container) { New-Item -ItemType File -Path (Join-Path $data ($role + '.stop')) -Force | Out-Null } } catch { $cleanupErrors += $_ }
    }
    if ($null -ne $directProc) {
        try { if (-not $directProc.WaitForExit(4000)) { Stop-Process -Id $directProc.Id -Force } } catch { $cleanupErrors += $_ }
        $directProc.Dispose()
    }
    if ($registered) {
        try { try { $record.Stop(0) } finally { $folder.DeleteTask($taskName, 0) } } catch { $cleanupErrors += $_ }
    }
    if ($grantedBatchRight) { try { [HostedBatchRight]::Change($fixtureSidBytes, $false) } catch { $cleanupErrors += $_ } }
    if ($createdUser) { try { Remove-LocalUser -SID $fixtureUser.SID } catch { $cleanupErrors += $_ } }
    if ($changedLog) { try { $collector.IsEnabled = $false; $collector.SaveChanges() } catch { $cleanupErrors += $_ } }
    $collector.Dispose()
    if ($root -ceq ($public + '\CafeSchedulerFixture-' + $nonce) -and (Test-Path -LiteralPath $root -PathType Container)) {
        try { Remove-Item -LiteralPath $root -Recurse -Force } catch { $cleanupErrors += $_ }
    }
    if ($cleanupErrors.Count -gt 0) { Write-Warning "Fixture cleanup reported $($cleanupErrors.Count) error(s); hosted VM will be discarded." }
}
