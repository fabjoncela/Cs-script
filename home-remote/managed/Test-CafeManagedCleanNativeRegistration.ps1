#Requires -Version 5.1
[CmdletBinding()]
param([switch]$RunNativeFixture)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(-not $RunNativeFixture){throw 'Opt in with RunNativeFixture: temporarily creates one uniquely named, inert Windows logon task.'}
$actor=[Security.Principal.WindowsIdentity]::GetCurrent()
try{
    if(-not $actor.IsAuthenticated -or $actor.IsSystem -or -not [Environment]::UserInteractive -or
       ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Use the non-elevated desktop account.'}
    $sid=$actor.User.Value
}finally{$actor.Dispose()}
$adapter=Import-Module (Join-Path $PSScriptRoot 'CafeManagedTaskApply.psm1') -DisableNameChecking -PassThru
$name='CafeCleanNativeFixture-'+[guid]::NewGuid().ToString('N')
$system=[Environment]::SystemDirectory
$exe=Join-Path $system 'WindowsPowerShell\v1.0\powershell.exe'
$task=@{
    Name=$name;UserSid=$sid;Executable=$exe;Arguments='-NoProfile -NonInteractive -WindowStyle Hidden -Command exit'
    WorkingDirectory=[IO.Path]::GetDirectoryName($exe);RepeatMinutes=0;WakeToRun=$false
    StartWhenAvailable=$false;DisallowStartOnBattery=$true;ExecutionLimitMinutes=1
}
& $adapter {
    param($t)
    if($t.Name -cnotmatch '\ACafeCleanNativeFixture-[a-f0-9]{32}\z'){throw 'Unsafe fixture task name.'}
    $folder=Get-CafeManagedTaskFolder
    if(Get-CafeManagedTaskRecord $folder $t.Name){throw 'Fixture name already exists; no task modified.'}
    $attempted=$false
    try{
        $attempted=$true
        if((New-CafeManagedTaskNative $t) -cne 'Registered'){throw 'Native create-only registration was not confirmed.'}
        $entry=Get-CafeManagedTaskRecord $folder $t.Name
        if(-not $entry -or -not (Test-CafeManagedTaskRecord $entry $t)){throw 'Native non-repeating task read-back differed.'}
        if((New-CafeManagedTaskNative $t) -cne 'TaskNeedsReview'){throw 'A same-name registration must be refused.'}
    }finally{
        if($attempted){
            $entry=Get-CafeManagedTaskRecord $folder $t.Name
            if($entry){
                # Undo only this unique fixture, with its originally expected
                # inert command and owner, even if Windows normalizes settings.
                $definition=$entry.Definition
                $action=$definition.Actions.Item(1)
                if($entry.Path -cne ('\'+$t.Name) -or $definition.Actions.Count -ne 1 -or
                   -not (Test-CafeManagedTaskSid $definition.Principal.UserId $t.UserSid) -or
                   $action.Path -ine $t.Executable -or $action.Arguments -cne $t.Arguments){throw ('Fixture changed unexpectedly; left untouched: '+$t.Name)}
                $folder.DeleteTask($t.Name,0)
            }
        }
    }
    if(Get-CafeManagedTaskRecord $folder $t.Name){throw 'The temporary task was not removed.'}
    'PASS: real non-elevated Windows task created, read back, duplicate refused, and removed. The action was never started.'
} $task
