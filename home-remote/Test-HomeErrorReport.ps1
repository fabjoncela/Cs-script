$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$parseErrors=$null
$agent=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'HomeRemote.ps1'),[ref]$null,[ref]$parseErrors)
if($parseErrors){throw 'Agent did not parse.'}
foreach($name in @('New-CafeHomeErrorReport','New-CafeHomeSentryEnvelope','Show-CafeHomeErrorReport','Send-CafeHomeErrorReport')){
    $fn=$agent.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
    if(-not $fn){throw ('Missing '+$name)}
    . ([scriptblock]::Create($fn.Extent.Text))
}
$sender=(Get-Command Send-CafeHomeErrorReport -CommandType Function).Definition
foreach($rule in @('AllowAutoRedirect=$false','UseDefaultCredentials=$false','Proxy=$null','Timeout=6000')){
    if(-not $sender.Contains($rule)){throw ('Sentry transport missing restriction: '+$rule)}
}
$script:consent=$false
$script:preview=''
$script:status=''
$script:calls=0
$script:sent=$true
$script:wire=$null
function Confirm-CafeHomeErrorReport($Text) {$script:preview=$Text;return $script:consent}
function Write-CafeHomeErrorReportStatus($Text) {$script:status=$Text}
function Send-CafeHomeErrorReport($Report) {
    $script:calls++
    $script:wire=New-CafeHomeSentryEnvelope $Report
    return $script:sent
}
$fixture=@{Action='open-steam';Step='execute-action';Result='failed';ElapsedMs=[long]523
    Discard="D:\Users\test-user\Secret.txt"; SessionCookie='ignore-me'; PairingSecret='ignore-me'; IP='192.168.1.5'}
$build='a'*64
$state=@{LastSubmitted=$null}
Show-CafeHomeErrorReport $build $fixture $state
if($script:calls -ne 0 -or $state.LastSubmitted -or -not $script:preview.Contains('523 ms')){
    throw 'Cancel should not send, but should show the measured preview.'
}
$script:consent=$true
Show-CafeHomeErrorReport $build $fixture $state
Show-CafeHomeErrorReport $build $fixture $state
if($script:calls -ne 1 -or -not $script:status.Contains('already submitted')){
    throw 'A confirmed report should be sent once.'
}
$payload=[Text.Encoding]::UTF8.GetString($script:wire)
if($payload -match 'test-user|ignore-me|192\.168|attachment' -or $script:preview -match 'test-user|ignore-me|192\.168'){
    throw 'Private fixture data must never appear in the envelope or UI preview.'
}
$lines=$payload.Split([char]10)
$head=$lines[0] | ConvertFrom-Json
$item=$lines[1] | ConvertFrom-Json
$event=$lines[2] | ConvertFrom-Json
if($script:wire.Length -ge 2048 -or $item.length -ne [Text.Encoding]::UTF8.GetByteCount($lines[2]) -or
   $head.event_id -cne $event.event_id -or $event.tags.component -cne 'Home Agent' -or
   $event.tags.step -cne 'execute-action' -or $event.extra.elapsed_ms -ne 523 -or
   -not $script:preview.Contains($event.event_id)){
    throw 'The envelope did not preserve the exact previewed diagnostics.'
}
$script:sent=$false
$failure=@{Action='none';Step='poll';Result='unreachable';ElapsedMs=[long]1580}
Show-CafeHomeErrorReport $build $failure $state
if($script:calls -ne 2 -or -not $script:status.Contains('not retried')){
    throw 'An uncertain Sentry receipt should be shown clearly without retrying.'
}
$bad=@{Action='https://tailnet.private';Step='poll';Result='unreachable'}
Show-CafeHomeErrorReport $build $bad $state
if($script:calls -ne 2 -or -not $script:status.Contains('no reportable error')){
    throw 'Private network data was treated as a reportable action.'
}
$report=New-CafeHomeErrorReport $build $fixture
$testWire=[Text.Encoding]::UTF8.GetString((New-CafeHomeSentryEnvelope $report -LabeledTest))
$testEvent=$testWire.Split([char]10)[2] | ConvertFrom-Json
if(-not $testEvent.message.StartsWith('[TEST]') -or $testEvent.environment -cne 'test'){
    throw 'The acceptance fixture must clearly mark test events.'
}
'Home Agent report consent, payload, redaction, dedupe, and uncertain delivery tests passed.'
