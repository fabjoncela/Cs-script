#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'CafeControlCenterStatusProvider.ps1')
$now=[DateTime]::UtcNow.Ticks
$root='C:\fixture\CafeLauncher'
function Assert-Equal($Actual,$Expected,[string]$Label){if($Actual -cne $Expected){throw "$Label expected $Expected, got $Actual"}}
function Get-CafeCenterField($Row,[string]$Name){if($Row -and $Row.ContainsKey($Name)){return $Row[$Name]}}
function Read-CafeCenterJson($Path,$Max){if($Path.EndsWith('DeviceSettings.json')){return @{Environment=$script:mode}};if($Path.EndsWith('AgentStatus.json')){return $script:agent};throw 'unexpected file access'}
function Test-CafeCenterLocalPathPresent($Path){return [bool]($script:present -ccontains $Path)}
function Test-CafeCenterFile($Path){return [bool]($script:present -ccontains $Path)}
function Test-CafeCenterLiveAgent($Row){return $script:observed}
function Get-CafeCenterCoreEntryTrust($Root){$script:coreCalls++;if($script:coreProof){return @{EntryLease=[IO.MemoryStream]::new();ReceiptLease=[IO.MemoryStream]::new()}}}
function Get-CafeCenterBoundHomeTrust($Root){$script:homeCalls++;if($script:homeProof){return @{Held=[IO.MemoryStream]::new();Controller=('a'*64)}}}
function Probe {return ,@(Get-CafeCenterVerifiedStatus -Root $root -Now $now)}
$script:mode='InternetCafe';$script:present=@("$root\Managed\github-core-state.v1");$script:coreProof=$true;$script:homeProof=$false;$script:coreCalls=0;$script:homeCalls=0;$script:agent=$null;$script:observed=$false
$rows=Probe
Assert-Equal $rows.Count 1 'regular Core row count'
Assert-Equal $rows[0].ReasonCode 'CoreEntryVerified' 'Core exact trust result'
Assert-Equal $rows[0].Version 'Unknown' 'stable entry not runtime version'
Assert-Equal $script:homeCalls 0 'regular Core never uses Home adapter'
Assert-Equal (Get-CafeCenterStatusFreshness $rows[0] $now) $true 'fresh snapshot'
Assert-Equal (Get-CafeCenterStatusFreshness $rows[0] ($now+[TimeSpan]::FromSeconds(16).Ticks)) $false 'stale snapshot'
Assert-Equal (Get-CafeCenterStatusFreshness $rows[0] ($now-1)) $false 'future snapshot'
$script:present+=@("$root\Managed\github-core-entry-maintenance.v1")
$rows=Probe;Assert-Equal $rows[0].ReasonCode 'CoreRecoveryRequired' 'pending maintenance blocks verification'
$script:present=@("$root\Managed\github-core-state.v1","$root\Managed\github-home-active.v1")
$rows=Probe;Assert-Equal $rows[0].ReasonCode 'RouteReviewRequired' 'conflicting route guard';Assert-Equal $script:homeCalls 0 'conflict does not load Home'
$script:mode='HomePC';$script:present=@("$root\Managed\github-home-active.v1","$root\HomeRemote\Device.json","$root\Managed\HomeStarter\StarterOff")
$script:observed=$true;$script:homeProof=$true
$script:agent=@{version=1;updated=$now;lastPoll=$now;pid=123;started=$now;packageBuild=('b'*12);connection='online';paused=$false;ready=$true}
$rows=Probe;Assert-Equal $rows.Count 4 'Home row count'
Assert-Equal $rows[0].Version 'Unknown' 'baseline receipt not current runtime proof'
Assert-Equal $rows[1].VersionState 'LocalObservation' 'Agent self-report not proof'
Assert-Equal $rows[1].Health 'Reported ready; recent dashboard check-in' 'local observation with fresh poll'
Assert-Equal $rows[2].Version 'Verified build aaaaaaaaaaaa' 'bound exact digest, no invented semantic version'
Assert-Equal $rows[2].VersionState 'VerifiedBuild' 'bound exact digest evidence'
Assert-Equal $rows[3].ReasonCode 'StarterProofUnavailable' 'Off marker not verified retirement'
$script:agent.updated=$now-[TimeSpan]::FromSeconds(11).Ticks
$rows=Probe;Assert-Equal $rows[1].ReasonCode 'LocalStatusUnavailable' 'stale local status'
$script:agent.updated=$now;$script:agent.lastPoll=$now+[TimeSpan]::FromSeconds(1).Ticks;$script:homeProof=$false
$rows=Probe;Assert-Equal $rows[1].Health 'Dashboard check-in not confirmed' 'future poll not fresh';Assert-Equal $rows[2].ReasonCode 'ControllerBindingUnavailable' 'no bound proof'
$script:observed=$false;$rows=Probe;Assert-Equal $rows[1].Version 'Unknown' 'mismatched process ignores reported build'
if(($rows|ConvertTo-Json -Compress) -match 'fixture|not a token|private path'){throw 'Leaked input path in status'}
foreach($row in $rows){Assert-Equal $row.Update 'Not checked' 'no implicit discovery'}
'PASS: fixed status contract, no Home probing on Core, exact route/build evidence distinctions, stale/future process status, no unverified versions or update claims.'
