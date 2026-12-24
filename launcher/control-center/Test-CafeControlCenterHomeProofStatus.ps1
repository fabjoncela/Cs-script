#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'CafeControlCenterHomeProofStatus.ps1')
function Assert-Equal($Actual,$Expected,[string]$Label){if($Actual -cne $Expected){throw "$Label expected $Expected, got $Actual"}}
function Test-CafeHomeHandoffOwner($Owner){return $false}
Assert-Equal (Get-CafeHomeHeldComponentStatus $null) 'HomeStatusUnavailable' 'missing boot'
Assert-Equal (Get-CafeHomeHeldComponentStatus ([pscustomobject]@{Status='BootRuntimeVerifiedHeld';Slot=@{Version='2026.12.24.99'};StillOwnsRoute={$false}})) 'HomeStatusUnavailable' 'unowned boot cannot inspect'
Assert-Equal (Get-CafeHomeHeldComponentStatus ([pscustomobject]@{Status='BootRuntimeVerifiedHeld';Slot=@{Version='2026.12.24.99'};StillOwnsRoute={$true};UpdateTrial=$true})) 'HomeStatusUnavailable' 'trial boot does not advertise current version'
Assert-Equal (Get-CafeHomeHeldComponentStatus ([pscustomobject]@{Status='BootRuntimeVerifiedHeld';Slot=@{Version='2026.12.24.99'};StillOwnsRoute={$true};ControllerReview=$true})) 'HomeStatusUnavailable' 'controller review blocks'
Assert-Equal (Get-CafeHomeControllerReadOnlyStatus 'S-1-5-21-1-2-3-1001' ('a'*64) $null) 'HomeStatusUnavailable' 'unverified owner'
$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'CafeControlCenterHomeProofStatus.ps1'),[ref]$null,[ref]$errors)
if($errors.Count){throw 'Home status source invalid.'}
$automatic=@('HOME','PID','PSHOME','Host','Error','ExecutionContext','PSVersionTable','PSCommandPath','PSScriptRoot','MyInvocation','PWD','ShellId','PROFILE')
$assigned=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left -is [Management.Automation.Language.VariableExpressionAst]},$true))
foreach($assignment in $assigned){if($assignment.Left.VariablePath.UserPath -in $automatic){throw 'Home proof producer writes a readonly automatic variable.'}}
$cmd=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.CommandAst]},$true)|ForEach-Object {$_.GetCommandName()})
if($cmd -contains 'Start-Process' -or $cmd -contains 'Invoke-WebRequest' -or $cmd -contains 'Register-ScheduledTask' -or $cmd -contains 'Set-Content'){throw 'Mutating status producer.'}
foreach($required in @('Read-CafeGithubHomeBootReceipt','Read-CafeGitHubHomeDesktopSelection','Open-CafePublishedGitHubRuntimeSlot','Open-CafeStarterUpdateEnrollment','Open-CafeCommittedStarterRuntimeSlot','Read-CafeStarterHeartbeat')){if($required -notin $cmd){throw ('Missing exact existing proof route '+$required)}}
$raw=$ast.Extent.Text;if($raw.Contains("'OpenOrCreate'") -or $raw.Contains('starter-scoped.v1')){throw 'Status may not create state or inspect scoped credential.'}
'PASS: unowned and pending Home status gates; exact existing retained and Starter heartbeat proof path; no live mutation, no claimed positive native verification.'
