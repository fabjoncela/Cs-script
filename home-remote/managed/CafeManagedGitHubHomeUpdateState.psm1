#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-UpdateVersion([string]$Version){
    & $script:Core {param($v) Get-CafeManagedVersion $v} $Version
}
function New-UpdateContext([string]$Root,[IO.FileStream]$Lock,$Enrollment,[switch]$DesktopRead){
    $r=& $script:Core {param($p) Get-CafeManagedRoot $p} $Root
    $lockName=if($DesktopRead){'activity.lock'}else{'github-home-handoff.lock'}
    if(-not $Lock.CanWrite -or $Lock.Name -ine (Join-Path $r $lockName)){
        throw 'Home update requires the exact controller handoff lock.'
    }
    if($Enrollment.owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $Enrollment.controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Enrollment.source -cnotmatch '\A[a-f0-9]{40}\z'){
        throw 'Invalid authenticated Home enrollment.'
    }
    $null=Get-UpdateVersion $Enrollment.version
    $file=Join-Path $r 'github-home-update-state.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $file
    $entropy=$script:Utf8.GetBytes(('CafeGithubHomeUpdate-v1|{0}|{1}|{2}|{3}|{4}' -f $r.ToUpperInvariant(),$Enrollment.owner,$Enrollment.controller,$Enrollment.version,$Enrollment.source))
    @{Root=$r;File=$file;Entropy=$entropy;BaseVersion=$Enrollment.version;BaseSource=$Enrollment.source}
}
function Assert-UpdateState($Context,$State){
    $floor=Get-UpdateVersion $Context.BaseVersion
    $active=Get-UpdateVersion $State.Active
    $high=Get-UpdateVersion $State.High
    if($active -lt $floor -or $active -gt $high -or $State.Source -cnotmatch '\A[a-f0-9]{40}\z' -or
       ($active -eq $floor -and $State.Source -cne $Context.BaseSource)){throw 'Invalid confirmed update version.'}
    if($State.Pending){
        if((Get-UpdateVersion $State.Pending) -ne $high -or $active -ge $high -or
           $State.PendingSource -cnotmatch '\A[a-f0-9]{40}\z' -or $State.Nonce -cnotmatch '\A[a-f0-9]{64}\z'){
            throw 'Invalid unconfirmed update version.'
        }
    }elseif($State.PendingSource -or $State.Nonce){throw 'Unexpected pending metadata.'}
}
function Read-UpdateState($Context,[byte[]]$CapturedBytes){
    if(-not $CapturedBytes -and -not [IO.File]::Exists($Context.File)){
        return [ordered]@{Schema=1;Active=$Context.BaseVersion;Source=$Context.BaseSource;
                          High=$Context.BaseVersion;Pending='';PendingSource='';Nonce=''}
    }
    Add-Type -AssemblyName System.Security
    $sealed=if($CapturedBytes){$CapturedBytes}else{& $script:Core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $Context.File}
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $raw=$script:Utf8.GetString($clear)
    $old=ConvertFrom-Json -InputObject $raw
    $s=[ordered]@{Schema=1;Active=[string]$old.Active;Source=[string]$old.Source;High=[string]$old.High;
                  Pending=[string]$old.Pending;PendingSource=[string]$old.PendingSource;Nonce=[string]$old.Nonce}
    if((ConvertTo-Json -InputObject $s -Compress) -cne $raw){throw 'Noncanonical protected Home update state.'}
    Assert-UpdateState $Context $s
    return $s
}
function Protect-UpdateState($Context,$State){
    Assert-UpdateState $Context $State
    Add-Type -AssemblyName System.Security
    $clear=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $State -Compress))
    ,([Security.Cryptography.ProtectedData]::Protect($clear,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
function Write-UpdateState($Context,$State){
    $sealed=Protect-UpdateState $Context $State
    $temp=Join-Path $Context.Root ('.home-update-state-'+[guid]::NewGuid().ToString('N'))
    $out=[IO.FileStream]::new($temp,'CreateNew','Write','None')
    try{
        try{$out.Write($sealed,0,$sealed.Length);$out.Flush($true)}finally{$out.Dispose()}
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $Context.File
        if([IO.File]::Exists($Context.File)){[IO.File]::Replace($temp,$Context.File,[NullString]::Value)}
        else{[IO.File]::Move($temp,$Context.File)}
    }finally{[IO.File]::Delete($temp)}
}

function Invoke-UpdateTransition($Context,[string]$Operation,[string]$Version,[string]$Source,[string]$Nonce){
    $s=Read-UpdateState $Context
    switch -CaseSensitive ($Operation){
        'Read' {return $s}
        'Begin' {
            if($s.Pending -or (Get-UpdateVersion $Version) -le (Get-UpdateVersion $s.High)){throw 'Update already attempted or pending.'}
            $s.High=$Version;$s.Pending=$Version;$s.PendingSource=$Source;$s.Nonce=$Nonce
        }
        'Confirm' {
            if(-not $s.Pending -or $s.Pending -cne $Version -or $s.PendingSource -cne $Source -or $s.Nonce -cne $Nonce){
                throw 'No exact matching Home update trial.'
            }
            $s.Active=$Version;$s.Source=$Source;$s.Pending='';$s.PendingSource='';$s.Nonce=''
        }
        'Rollback' {
            if(-not $s.Pending){return $s}
            if($Nonce -and $s.Nonce -cne $Nonce){throw 'Wrong update trial nonce.'}
            # Do not touch the original or confirmed runtime files. The
            # attempted version remains recorded so it cannot boot-loop.
            $s.Pending='';$s.PendingSource='';$s.Nonce=''
        }
        default {throw 'Unsupported update state change.'}
    }
    Write-UpdateState $Context $s
    return $s
}

# Private controller API; no arbitrary paths, release authority, health claims
# or commands are accepted from the dashboard. Caller must first authenticate
# the boot receipt and verify the held slot, and confirm only from a live tray.
function Update-CafeGitHubHomeSelection {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][IO.FileStream]$Lock,
          [Parameter(Mandatory)]$Enrollment,[Parameter(Mandatory)][ValidateSet('Read','Begin','Confirm','Rollback')][string]$Operation,
          $Slot,[string]$Nonce)
    $ctx=New-UpdateContext $Root $Lock $Enrollment
    if($Operation -cin @('Begin','Confirm')){
        if(-not $Slot -or $Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Slot.Family -cne 'Home' -or
           -not $Slot.AgentPath -or -not $Slot.LauncherPath -or $Nonce -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Expected a held verified Home trial.'}
        foreach($file in @($Slot.AgentPath,$Slot.LauncherPath)){
            if(@($Slot.Handles|Where-Object {$_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $file}).Count -ne 1){
                throw 'An update payload is no longer held.'
            }
        }
        return Invoke-UpdateTransition $ctx $Operation $Slot.Version $Slot.SourceSha $Nonce
    }
    return Invoke-UpdateTransition $ctx $Operation '' '' $Nonce
}

# Read-only desktop selection under the same activity fence as every update
# Begin and controller replacement. Never grants permission to write state.
function Read-CafeGitHubHomeDesktopSelection([string]$Root,[IO.FileStream]$ActivityFence,$Enrollment){
    $state=Read-UpdateState (New-UpdateContext $Root $ActivityFence $Enrollment -DesktopRead)
    if($state.Pending){throw 'Home runtime update is not yet confirmed.'}
    return $state
}

# Review-only planning primitive. The eventual authenticated controller
# installer must include these exact bytes in its idle, recoverable file set.
# In particular a new controller may neither reset High nor assume that the
# enrolled baseline is still the selected runtime. No files are changed here.
function New-CafeGitHubHomeUpdateControllerStatePlan {
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][IO.FileStream]$Lock,
          [Parameter(Mandatory)]$Enrollment,[Parameter(Mandatory)][string]$NextController)
    $current=New-UpdateContext $Root $Lock $Enrollment
    if($NextController -cnotmatch '\A[a-f0-9]{64}\z' -or $NextController -ceq $Enrollment.controller){
        throw 'Expected a distinct verified controller identity.'
    }
    $nextEnrollment=@{owner=$Enrollment.owner;controller=$NextController;version=$Enrollment.version;source=$Enrollment.source}
    $next=New-UpdateContext $Root $Lock $nextEnrollment
    $captured=[byte[]](& $script:Core {param($p) ,(Read-CafeManagedBytes $p 12KB)} $current.File)
    if(-not $captured.Length){throw 'Expected existing authenticated update state.'}
    $state=Read-UpdateState $current $captured
    if($state.Pending){throw 'A pending runtime trial must recover before controller maintenance.'}
    $digest=& $script:Core {param($v) Get-CafeManagedSHA $v} $captured
    [pscustomobject]@{ActiveVersion=$state.Active;ActiveSource=$state.Source;High=$state.High
        BeforeSha256=$digest;ReplacementBytes=[byte[]](Protect-UpdateState $next $state)}
}
Export-ModuleMember -Function Update-CafeGitHubHomeSelection
