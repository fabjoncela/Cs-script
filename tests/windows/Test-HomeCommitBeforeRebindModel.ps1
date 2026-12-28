# Pure route-order model. No module imports, task/shortcut API, process launch, or writes.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Assert([bool]$Condition,[string]$Message){if(-not $Condition){throw $Message}}
function New-Fixture {
    @{Intent=$false;Committed=$false;Finalized=$false;Desktop='Absent';OldDesktop='Original';SignIn='Original';Writes=0;Owners=1;CandidateReady=$false}
}
function Stage-Fixture($State){
    Assert ($State.SignIn -cin @('Original','Absent','Disabled')) 'Old SignIn is not recognizable.'
    Assert ($State.Desktop -ceq 'Absent') 'Reserved Desktop path is not free.'
    $State.Intent=$true
}
function Commit-Fixture($State){
    Assert ($State.Intent -and $State.CandidateReady -and $State.Owners -eq 1) 'Commit requires exactly one verified healthy candidate.'
    $State.Committed=$true
}
function Finalize-Fixture($State,[switch]$Authorized,[switch]$Idle,[switch]$OriginProven,[switch]$TaskRunning,[switch]$PauseAfterDesktop){
    if(-not($Authorized -and $Idle -and $State.Intent -and $State.Committed) -or $State.Owners -ne 1){return 'Deferred'}
    if($State.Desktop -cnotin @('Absent','Managed') -or $State.SignIn -cnotin @('Original','Managed','Absent','Disabled')){return 'Conflict'}
    if($State.SignIn -cin @('Original','Managed') -and -not $OriginProven){return 'OriginUnproven'}
    if($State.Desktop -ceq 'Absent'){$State.Desktop='Managed';++$State.Writes}
    if($PauseAfterDesktop){return 'Interrupted'}
    if($State.SignIn -ceq 'Original'){
        if($TaskRunning){return 'DeferredTask'}
        $State.SignIn='Managed';++$State.Writes
    }
    $State.Finalized=$true
    return 'Finalized'
}
$s=New-Fixture
Assert ((Finalize-Fixture $s -Authorized -Idle -OriginProven) -ceq 'Deferred' -and $s.Writes -eq 0) 'No write without intent or commit.'
Stage-Fixture $s
Assert ((Finalize-Fixture $s -Authorized -Idle -OriginProven) -ceq 'Deferred' -and $s.OldDesktop -ceq 'Original' -and $s.SignIn -ceq 'Original' -and $s.Writes -eq 0) 'Crash after precommit intent retains old routes.'
$s.CandidateReady=$true
Commit-Fixture $s
Assert ($s.SignIn -ceq 'Original' -and $s.Desktop -ceq 'Absent' -and $s.Writes -eq 0) 'A durable commit is not a route mutation.'
Assert ((Finalize-Fixture $s -Authorized -Idle) -ceq 'OriginUnproven' -and $s.Writes -eq 0) 'Do not publish automatic managed route without independent origin authority.'
Assert ((Finalize-Fixture $s -Authorized -Idle -OriginProven -PauseAfterDesktop) -ceq 'Interrupted' -and $s.Writes -eq 1 -and $s.SignIn -ceq 'Original' -and $s.OldDesktop -ceq 'Original') 'Crash after create-only Desktop step retains the old task/shortcut.'
Assert ((Finalize-Fixture $s -Authorized -Idle -OriginProven -TaskRunning) -ceq 'DeferredTask' -and $s.SignIn -ceq 'Original' -and $s.Writes -eq 1) 'Do not rewrite a running task.'
$s.Owners=2
Assert ((Finalize-Fixture $s -Authorized -Idle -OriginProven) -ceq 'Deferred' -and $s.SignIn -ceq 'Original') 'Never finalize with ambiguous/duplicate workers.'
$s.Owners=1
$s.SignIn='Unrelated'
Assert ((Finalize-Fixture $s -Authorized -Idle -OriginProven) -ceq 'Conflict' -and $s.Writes -eq 1) 'Preserve foreign edits.'
$s.SignIn='Original'
Assert ((Finalize-Fixture $s -Authorized -Idle -OriginProven) -ceq 'Finalized' -and $s.SignIn -ceq 'Managed' -and $s.Writes -eq 2) 'Resume remaining task only.'
Assert ((Finalize-Fixture $s -Authorized -Idle -OriginProven) -ceq 'Finalized' -and $s.Writes -eq 2) 'Resume after final readback never repeats a route write.'
foreach($option in 'Absent','Disabled'){
    $s=New-Fixture;$s.SignIn=$option
    Stage-Fixture $s
    $s.CandidateReady=$true
    Commit-Fixture $s
    Assert ((Finalize-Fixture $s -Authorized -Idle) -ceq 'Finalized' -and $s.SignIn -ceq $option -and $s.Writes -eq 1) 'Preserve sign-in opt-out, no auto-enrollment.'
}
$s=New-Fixture;$s.Desktop='Foreign'
try { Stage-Fixture $s; throw 'Foreign path incorrectly eligible.' }
catch { Assert ($_.Exception.Message -ceq 'Reserved Desktop path is not free.' -and -not $s.Intent -and $s.Writes -eq 0) 'Never replace an existing reserved shortcut.' }
Write-Host 'Inert commit-before-route model passed. No Windows handlers or signed runtime were tested.'
