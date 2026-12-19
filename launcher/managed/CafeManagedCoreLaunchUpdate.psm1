#Requires -Version 5.1
# Only an independently authenticated future core installer/controller may
# provision and load this local dependency closure. There is no remote entry,
# automatic consent, or background/task registration.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Worker=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCoreUpdate.psm1') -DisableNameChecking -PassThru
$script:Core=Import-Module (Join-Path $PSScriptRoot '..\..\home-remote\managed\CafeManagedCore.psm1') -DisableNameChecking -PassThru

function New-CafeCoreCycleResult([string]$Launch,[string]$Update){
    $known=@('NotChecked','DeferredBusy','CheckUnavailable','NoEligibleRelease','Updated','UpdateDeclined',
        'NotApproved','VerificationFailed','RepairRequired','ProbeRejected','SelectionChanged',
        'DowngradeRejected','RolledBack','NoRollback','InvalidRollback','RollbackDeclined','UpdateUnavailable')
    if($Update -cnotin $known){$Update='UpdateUnavailable'}
    [pscustomobject]@{Status=$Launch;UpdateStatus=$Update}
}
function Invoke-CafeCoreStageChild($Info,[int]$BudgetMs){
    $p=[Diagnostics.Process]::Start($Info)
    if(-not $p){return [pscustomobject]@{Status='CheckUnavailable';Version=$null}}
    try{
        $p.StandardInput.Close()
        $stdout=$p.StandardOutput.ReadToEndAsync()
        $stderr=$p.StandardError.ReadToEndAsync()
        if(-not $p.WaitForExit($BudgetMs)){
            # This child only stages; it cannot change the active pointer.
            # Terminate the exact child we started, not processes by name.
            try{$p.Kill();$null=$p.WaitForExit(1000)}catch{}
            return [pscustomobject]@{Status='CheckUnavailable';Version=$null}
        }
        if($p.ExitCode -ne 0 -or -not $stdout.Wait(250) -or -not $stderr.Wait(250)){
            return [pscustomobject]@{Status='CheckUnavailable';Version=$null}
        }
        $line=$stdout.Result.Trim()
        if($line -cnotmatch '\A([A-Za-z][A-Za-z0-9]{0,48})\|(\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8})?\z'){
            return [pscustomobject]@{Status='CheckUnavailable';Version=$null}
        }
        return [pscustomobject]@{Status=$Matches[1];Version=$Matches[2]}
    }finally{$p.Dispose()}
}
function Invoke-CafeCorePinnedStageChild([string]$Sid,[string]$Pin,[string]$ExpectedStageSha){
    $path=Join-Path $PSScriptRoot 'Stage-CafeManagedCoreLaunchUpdate.ps1'
    $lock=& $script:Core {
        param($f,$digest)
        Assert-CafeManagedPath $f
        $h=[IO.FileStream]::new($f,'Open','Read','Read')
        $keep=$false
        try{
            if($h.Length -lt 1 -or $h.Length -gt 65536 -or
                (Get-CafeManagedSHA (Read-CafeManagedExactStream $h ([int]$h.Length))) -cne $digest){
                throw 'Managed stage child did not match its authenticated pin.'
            }
            $keep=$true
            return $h
        }finally{if(-not $keep){$h.Dispose()}}
    } $path $ExpectedStageSha
    try{return (Invoke-CafeCoreStageChild (Get-CafeCoreStageProcessInfo $Sid $Pin) 5000)}
    finally{$lock.Dispose()}
}
function Get-CafeCoreStageProcessInfo([string]$Sid,[string]$Pin){
    $path=Join-Path $PSScriptRoot 'Stage-CafeManagedCoreLaunchUpdate.ps1'
    if($path -notmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or $Sid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
       $Pin -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid fixed managed launch update arguments.'}
    $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $info=[Diagnostics.ProcessStartInfo]::new($exe,('-NoLogo -NoProfile -NonInteractive -File "'+$path+'" -OwnerSid '+$Sid+' -IndependentPublisherPin '+$Pin))
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.WorkingDirectory=$PSScriptRoot
    $info.RedirectStandardInput=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    return $info
}
function Get-CafeCoreLaunchInfo([string]$Path){
    if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>\"|%!?*^&]+\\verified-cafe\.bat\z'){throw 'Invalid managed BAT path.'}
    $exe=Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
    $info=[Diagnostics.ProcessStartInfo]::new($exe,('/d /v:off /s /c ""'+$Path+'""'))
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.WorkingDirectory=[IO.Path]::GetDirectoryName($Path)
    return $info
}
function Get-CafeCoreLaunchPinnedEntry($p){
    $expected=Join-Path $p.Root 'entry\verified-cafe.bat'
    return (& $script:Core {
        param($f,$hash)
        Assert-CafeManagedPath $f
        $h=[IO.FileStream]::new($f,'Open','Read','Read')
        $keep=$false
        try{
            if($h.Length -lt 1 -or $h.Length -gt 4MB -or (Get-CafeManagedSHA (Read-CafeManagedExactStream $h ([int]$h.Length))) -cne $hash){
                throw 'Installed stable Cafe entry differs from its approved pin.'
            }
            $keep=$true
            return $h
        }finally{if(-not $keep){$h.Dispose()}}
    } $expected $p.EntryPin)
}
function Invoke-CafeCoreLaunchRollback($p,[scriptblock]$Idle){
    $f=$null;$d=$null
    try{
        $f=& $script:Worker {param($r) Enter-CoreUpdateLock $r 'activity.lock'} $p.Root
        $d=& $script:Worker {param($r) Enter-CoreUpdateLock $r 'desktop-session.lock'} $p.Root
        $allowed=& $script:Worker {param($r,$pin) Test-CoreUpdateApproval $r $pin} $p.Root $p.Pin
        if($allowed -isnot [bool] -or -not $allowed){return 'NotApproved'}
        $current=& $script:Core {param($r) Get-CafeManagedCurrent -Root $r -CoreOnly} $p.Root
        if($current.Status -cne 'Active' -or -not $current.Confirmed){return 'RepairRequired'}
        $r=& $script:Core {
            param($r,$v,$idle,$resolver,$worker)
            $probe={
                $ready=& $idle
                if($ready -isnot [bool] -or -not $ready){return $false}
                $ptr=Read-CafeManagedPointer $r
                if(-not $ptr -or -not $ptr.previous -or (Test-CafeManagedExists (Join-Path $r 'desktop-handoff-in-doubt.json'))){return $false}
                $key=Get-CafeManagedPublicKey $r
                try{
                    $previous=Get-CafeManagedVerifiedRelease $r $ptr.previous $key -CoreOnly
                    $candidate=[pscustomobject]@{Version=$ptr.previous;LauncherSha256=$previous.LauncherSha256}
                    return (& $worker {param($r,$c,$stable) Test-CoreUpdateProbe $r $c $stable} $r $candidate $resolver)
                }finally{$key.Dispose()}
            }
            Rollback-CafeManagedRelease -Root $r -ExpectedCurrentVersion $v -CoreOnly -IdleCheck $probe
        } $p.Root $current.Version $Idle $p.Resolver $script:Worker
        return [string]$r.Status
    }catch{return 'DeferredBusy'}
    finally{if($d){$d.Dispose()};if($f){$f.Dispose()}}
}

function Invoke-CafeCoreLaunchCycle($p,[scriptblock]$Stage,[scriptblock]$Consent,[scriptblock]$Idle,[scriptblock]$Open,[bool]$Rollback){
    $launchHandle=$null
    $cycleLock=$null
    $candidateHandles=[Collections.Generic.List[IO.FileStream]]::new()
    $update='NotChecked'
    try{
        $allowed=& $script:Worker {param($r,$pin) Test-CoreUpdateApproval $r $pin} $p.Root $p.Pin
        if($allowed -isnot [bool] -or -not $allowed){return (New-CafeCoreCycleResult 'NotEligible' $update)}
        $launchHandle=Get-CafeCoreLaunchPinnedEntry $p
        $idleNow=& $Idle
        if($idleNow -is [bool] -and $idleNow){
            try{$cycleLock=& $script:Worker {param($r) Enter-CoreUpdateLock $r 'launch-update.lock'} $p.Root}
            catch [IO.IOException]{$update='DeferredBusy'}
        }else{$update='DeferredBusy'}
        if($cycleLock){
            if($Rollback){$update=Invoke-CafeCoreLaunchRollback $p $Idle}
            else{
                $worker=$script:Worker
                $core=$script:Core
                $ask={
                    param($r)
                    $current=& $core {param($r) Get-CafeManagedCurrent -Root $r -CoreOnly} $r
                    if($current.Status -cne 'Active' -or -not $current.Confirmed){return @{Status='RepairRequired'}}
                    $free=& $worker {
                        param($r)
                        $a=$null;$d=$null
                        try{
                            $a=Enter-CoreUpdateLock $r 'activity.lock'
                            $d=Enter-CoreUpdateLock $r 'desktop-session.lock'
                            return $true
                        }catch{return $false}
                        finally{if($d){$d.Dispose()};if($a){$a.Dispose()}}
                    } $r
                    if(-not $free){return @{Status='DeferredBusy'}}
                    $staged=& $Stage $r
                    if($staged.Status -cnotin @('Staged','AlreadyStaged')){return $staged}
                    if($staged.Version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z' -or
                       [Version]$staged.Version -le [Version]$current.HighWaterVersion){return @{Status='DowngradeRejected'}}
                    $verified=& $core {
                        param($r,$v,$handles)
                        $key=Get-CafeManagedPublicKey $r
                        try{
                            $dir=Join-Path $r ('versions\'+$v)
                            foreach($leaf in @('cafe.bat','manifest.json','manifest.sig')){
                                $path=Join-Path $dir $leaf
                                Assert-CafeManagedPath $path
                                $handles.Add([IO.FileStream]::new($path,'Open','Read','Read'))
                            }
                            return (Get-CafeManagedVerifiedRelease $r $v $key -CoreOnly)
                        }finally{$key.Dispose()}
                    } $r $staged.Version $candidateHandles
                    if(-not $verified){return @{Status='VerificationFailed'}}
                    $idleNow=& $Idle
                    if($idleNow -isnot [bool] -or -not $idleNow){return @{Status='DeferredBusy'}}
                    $approved=& $Consent $current.Version $staged.Version
                    if($approved -isnot [bool] -or -not $approved){return @{Status='UpdateDeclined'}}
                    return $staged
                }.GetNewClosure()
                try{
                    $r=& $worker {
                        param($p,$idle,$stage)
                        Invoke-CoreUpdateAtRoot $p.Root $p.Pin $p.Resolver $idle $stage
                    } $p $Idle $ask
                    $update=$r.Status
                }catch{$update='VerificationFailed'}
            }
        }
        # Do not hold update admission across the entire interactive session.
        # The original signed BAT will acquire the shared desktop session lock.
        if($cycleLock){$cycleLock.Dispose();$cycleLock=$null}
        foreach($h in $candidateHandles){$h.Dispose()}
        $candidateHandles.Clear()
        $allowed=& $script:Worker {param($r,$pin) Test-CoreUpdateApproval $r $pin} $p.Root $p.Pin
        if($allowed -isnot [bool] -or -not $allowed){return (New-CafeCoreCycleResult 'NotEligible' $update)}
        $ok=& $Open $launchHandle.Name
        if($ok -is [bool] -and $ok){return (New-CafeCoreCycleResult 'Closed' $update)}
        return (New-CafeCoreCycleResult 'LaunchFailed' $update)
    }catch{return (New-CafeCoreCycleResult 'LaunchFailed' $update)}
    finally{
        if($cycleLock){$cycleLock.Dispose()}
        foreach($h in $candidateHandles){$h.Dispose()}
        if($launchHandle){$launchHandle.Dispose()}
    }
}

function Start-CafeManagedCoreWithUpdate {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$StableResolverPin,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$StableLauncherSha256,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentStageScriptSha256,
          [switch]$UsePrevious)
    if(-not [Environment]::UserInteractive -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or
       $env:CAFE_MANAGED_LAUNCH -ceq '1' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){return (New-CafeCoreCycleResult 'NotEligible' 'NotChecked')}
    try{
        $id=[Security.Principal.WindowsIdentity]::GetCurrent()
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{
            if($id.IsSystem -or $id.User.Value -cne $OwnerSid -or $self.SessionId -eq 0 -or
               ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
                return (New-CafeCoreCycleResult 'NotEligible' 'NotChecked')
            }
        }finally{$self.Dispose();$id.Dispose()}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){return (New-CafeCoreCycleResult 'NotEligible' 'NotChecked')}
        if($UsePrevious -and -not $PSCmdlet.ShouldProcess('This installed Internet Cafe copy','Restore the previous verified release')){
            return (New-CafeCoreCycleResult 'NotStarted' 'RollbackDeclined')
        }
        $p=[pscustomobject]@{Root=(Join-Path $local 'CafeLauncher\Managed');Pin=$IndependentPublisherPin;
            Resolver=$StableResolverPin;EntryPin=$StableLauncherSha256}
        $module=$ExecutionContext.SessionState.Module
        $stage={
            param($r)
            & $module {param($owner,$pin,$sha) Invoke-CafeCorePinnedStageChild $owner $pin $sha} $OwnerSid $IndependentPublisherPin $IndependentStageScriptSha256
        }.GetNewClosure()
        $consent={
            param($old,$new)
            Add-Type -AssemblyName System.Windows.Forms
            $reply=[Windows.Forms.MessageBox]::Show(("Update managed Cafe from {0} to {1} before opening? Choose No to keep the current version." -f $old,$new),
                'Verified Cafe Update',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,
                [Windows.Forms.MessageBoxDefaultButton]::Button2)
            return ($reply -eq [Windows.Forms.DialogResult]::Yes)
        }
        $open={
            param($path)
            $child=[Diagnostics.Process]::Start((Get-CafeCoreLaunchInfo $path))
            if(-not $child){return $false}
            try{$child.WaitForExit();return ($child.ExitCode -eq 0)}finally{$child.Dispose()}
        }
        return (Invoke-CafeCoreLaunchCycle $p $stage $consent {
            return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))
        } $open ([bool]$UsePrevious))
    }catch{return (New-CafeCoreCycleResult 'LaunchFailed' 'NotChecked')}
}
Export-ModuleMember -Function Start-CafeManagedCoreWithUpdate
