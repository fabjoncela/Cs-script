#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$phase='hosted standard user identity'
$oldPin='c94221d89b90512656c1f5186cac31902266824f77160e8db7e81633fa05a103'
$newPin='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
$oldSource='e1b31205b7c4f3648d8d0b21d524a42f2368a692'
$newSource='a3323f66df81db23c45a3857ba7a2725e009bb72'
function Check($ok,[string]$message){if(-not $ok){throw $message}}
function Digest([string]$File){(Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash.ToLowerInvariant()}
function NativeSelection($Module,[string]$Root,[string]$Programs,[string]$Pin,[bool]$Slot){
    $directory=Join-Path $Root 'ControlCenter'
    $p=if($Slot){Join-Path $directory ("Slots\$Pin\CafeControlCenter.ps1")}else{Join-Path $directory 'CafeControlCenter.ps1'}
    if(-not [IO.File]::Exists($p) -or (Digest $p) -cne $Pin){return $false}
    $link=Join-Path $Programs 'Cafe Control Center.lnk'
    $shell=New-Object -ComObject WScript.Shell
    try{
        $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        return [bool](& $Module {param($s,$l,$n,$p,$h,$d) Test-CenterShortcut $s $l $n (New-CenterShortcutArguments $p $h) $d} $shell $link $ps $p $Pin $directory)
    }finally{if([Runtime.InteropServices.Marshal]::IsComObject($shell)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}}
}
function Observe-NativeWindow($Module,[string]$Root,[string]$Programs,[string]$Pin,[bool]$Slot){
    Check (NativeSelection $Module $Root $Programs $Pin $Slot) 'Exact native selection is unavailable.'
    $link=Join-Path $Programs 'Cafe Control Center.lnk'
    $shell=New-Object -ComObject WScript.Shell;$shortcut=$null;$worker=$null
    try{
        $shortcut=$shell.CreateShortcut($link)
        $info=[Diagnostics.ProcessStartInfo]::new([string]$shortcut.TargetPath,[string]$shortcut.Arguments)
        $info.WorkingDirectory=$shortcut.WorkingDirectory;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
        $worker=[Diagnostics.Process]::Start($info)
        if(-not $worker){return $false}
        $clock=[Diagnostics.Stopwatch]::StartNew();$stable=$null
        while($clock.Elapsed.TotalSeconds -lt 30){
            $worker.Refresh();if($worker.HasExited){return $false}
            # The exact just-started native shortcut process must expose the
            # real responsive window. No test edits to attested bytes, marker
            # injection, generic UI clicks or unrelated process search.
            if($worker.MainWindowHandle -ne [IntPtr]::Zero -and $worker.MainWindowTitle -ceq 'Cafe Control Center' -and $worker.Responding){
                if($null -eq $stable){$stable=[Diagnostics.Stopwatch]::StartNew()}
                if($stable.ElapsedMilliseconds -ge 1500){
                    return ($worker.CloseMainWindow() -and $worker.WaitForExit(10000) -and $worker.ExitCode -eq 0)
                }
            }else{$stable=$null}
            Start-Sleep -Milliseconds 150
        }
        return $false
    }finally{
        if($worker){
            if(-not $worker.HasExited){$null=$worker.CloseMainWindow();if(-not $worker.WaitForExit(3000)){$worker.Kill();$null=$worker.WaitForExit(3000)}}
            $worker.Dispose()
        }
        foreach($o in @($shortcut,$shell)){if($o -and [Runtime.InteropServices.Marshal]::IsComObject($o)){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($o)}}
    }
}
try{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        Check ($id.User.Value -ceq $ExpectedSid -and $self.SessionId -ne 0 -and [Environment]::UserInteractive -and -not $id.IsSystem -and
               -not ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) 'Expected disposable standard user.'
    }finally{$self.Dispose();$id.Dispose()}
    foreach($key in @([Environment]::GetEnvironmentVariables().Keys)){
        if($key -match '\A(?:GH_TOKEN|GITHUB_TOKEN|ACTIONS_RUNTIME_TOKEN|ACTIONS_ID_TOKEN_REQUEST_TOKEN|CAFE_.*)\z'){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
    }
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $programs=[Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    Check ($local -cmatch '(?i)\\CafeCenterTest[a-f0-9]{8}\\AppData\\Local\z' -and $programs -and $profile -and
           $programs.StartsWith(($profile.TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase) -and
           $PSScriptRoot -cmatch '(?i)\\CafeCenterHostedSwitch-[a-f0-9]{32}\z' -and
           [IO.Path]::GetDirectoryName($PSScriptRoot) -ieq [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)) 'Not a fresh isolated hosted profile.'
    $env:LOCALAPPDATA=$local
    $root=Join-Path $local 'CafeLauncher'
    Check (-not [IO.Directory]::Exists($root) -and -not [IO.File]::Exists((Join-Path $programs 'Cafe Control Center.lnk'))) 'Unexpected existing Cafe state.'
    if(-not [IO.Directory]::Exists($programs)){$null=[IO.Directory]::CreateDirectory($programs)}
    $null=[IO.Directory]::CreateDirectory($root)
    # Synthetic mode only; no pairing, task, controller, managed runtime or secret.
    [IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"HomePC"}',[Text.UTF8Encoding]::new($false))
    Write-Host 'PHASE: fresh hosted standard user without pairing'
    # The verifier needs its own writable isolated config/temp directory;
    # supervisor's exact input copy remains read-only under ProgramData.
    $trust=Join-Path $local 'CafeCenterSwitchIndependentVerifier'
    if(Test-Path -LiteralPath $trust){throw 'Unexpected existing verifier directory.'}
    $null=[IO.Directory]::CreateDirectory($trust)
    foreach($leaf in @('gh.exe','trusted-root.jsonl')){Copy-Item -LiteralPath (Join-Path (Join-Path $PSScriptRoot 'trust') $leaf) -Destination $trust}
    $old=Join-Path $PSScriptRoot 'old-assets';$new=Join-Path $PSScriptRoot 'new-assets'
    $common=@{Family='Home';VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');IndependentVerifierSha256='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab';IndependentRootSha256='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'}
    $phase='genuine old companion installation'
    $oldModule=Import-Module (Join-Path $PSScriptRoot 'old-source\launcher\control-center\CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
    Check ((& $oldModule {$script:ExpectedCompanion}) -ceq $oldPin) 'Old installer has wrong compiled proof pin.'
    $first=Install-CafeVerifiedControlCenter @common -Version '2026.12.24.17' -ApprovedSourceSha $oldSource -CompanionPath (Join-Path $old 'CafeControlCenter.ps1') -ProofPath (Join-Path $old 'control-center-proof.jsonl') -Confirm:$false
    Check ($first -ceq 'Installed' -and (NativeSelection $oldModule $root $programs $oldPin $false)) 'Old genuine companion did not install.'
    $link=Join-Path $programs 'Cafe Control Center.lnk';$oldLinkBytes=[IO.File]::ReadAllBytes($link);$oldLinkHash=Digest $link
    $center=Join-Path $root 'ControlCenter';$base=Join-Path $center 'CafeControlCenter.ps1'
    Check ((Observe-NativeWindow $oldModule $root $programs $oldPin $false)) 'Old native shortcut failed its real startup/close.'
    Write-Host 'PHASE: genuine old companion window observed and closed'
    Remove-Module -ModuleInfo $oldModule
    $m=Import-Module (Join-Path $PSScriptRoot 'new-source\launcher\control-center\CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking -Force
    Check ((& $m {$script:ExpectedCompanion}) -ceq $newPin) 'New installer has wrong compiled proof pin.'
    $switch=$common.Clone()
    $switch.Version='2026.12.24.19';$switch.PreviousVersion='2026.12.24.17';$switch.ApprovedSourceSha=$newSource;$switch.PreviousApprovedSourceSha=$oldSource
    $switch.IndependentCompanionSha256=$newPin;$switch.IndependentPreviousCompanionSha256=$oldPin
    $switch.CompanionPath=Join-Path $new 'CafeControlCenter.ps1';$switch.ProofPath=Join-Path $new 'control-center-proof.jsonl'
    $switch.PreviousCompanionPath=Join-Path $old 'CafeControlCenter.ps1';$switch.PreviousProofPath=Join-Path $old 'control-center-proof.jsonl'
    $newSlot=Join-Path $center ("Slots\$newPin\CafeControlCenter.ps1")
    $phase='unapproved switch and tamper refusal'
    $declined=Switch-CafeVerifiedControlCenter @switch -WhatIf
    Check ($declined -ceq 'NotApproved' -and (Digest $link) -ceq $oldLinkHash -and -not [IO.File]::Exists($newSlot)) 'WhatIf altered old selection.'
    $tamper=Join-Path $local 'CafeCenterTamperFixture'
    $null=[IO.Directory]::CreateDirectory($tamper)
    $bad=Join-Path $tamper 'CafeControlCenter.ps1';[IO.File]::Copy($switch.CompanionPath,$bad,$false);[IO.File]::AppendAllText($bad,'# altered disposable candidate')
    $badSwitch=$switch.Clone();$badSwitch.CompanionPath=$bad
    $refused=$false;try{$null=Switch-CafeVerifiedControlCenter @badSwitch -Confirm:$false}catch{$refused=$true}
    Check ($refused -and (Digest $link) -ceq $oldLinkHash -and -not [IO.File]::Exists($newSlot)) 'Tampered candidate changed old selection.'
    Write-Host 'PHASE: unapproved switch and tampered candidate refused'
    $phase='foreign shortcut refusal'
    [IO.File]::WriteAllText($link,'Foreign fixture link',[Text.UTF8Encoding]::new($false))
    $foreignHash=Digest $link
    $blocked=Switch-CafeVerifiedControlCenter @switch -Confirm:$false
    Check ($blocked -ceq 'PreviousSelectionRejected' -and (Digest $link) -ceq $foreignHash -and -not [IO.File]::Exists($newSlot) -and (Digest $base) -ceq $oldPin) 'Foreign shortcut was not preserved.'
    [IO.File]::WriteAllBytes($link,$oldLinkBytes)
    Check ((Digest $link) -ceq $oldLinkHash -and (NativeSelection $m $root $programs $oldPin $false)) 'Fixture exact old shortcut restore failed.'
    Write-Host 'PHASE: foreign shortcut preserved'
    $phase='genuine new companion switch'
    $result=Switch-CafeVerifiedControlCenter @switch -Confirm:$false
    Check ($result -ceq 'Selected' -and (NativeSelection $m $root $programs $newPin $true) -and (Digest $base) -ceq $oldPin) 'Genuine new slot selection failed.'
    $newLinkHash=Digest $link
    $backups=@([IO.Directory]::GetFiles($center,'previous-*.lnk.bak'))
    Check ($backups.Count -eq 1 -and (Digest $backups[0]) -ceq $oldLinkHash) 'Old exact native shortcut backup missing.'
    Check ((Observe-NativeWindow $m $root $programs $newPin $true)) 'New native shortcut failed actual startup/close.'
    Write-Host 'PHASE: genuine new companion window observed and closed'
    $phase='genuine old companion rollback'
    $rollback=$common.Clone()
    $rollback.Version='2026.12.24.17';$rollback.PreviousVersion='2026.12.24.19';$rollback.ApprovedSourceSha=$oldSource;$rollback.PreviousApprovedSourceSha=$newSource
    $rollback.IndependentCompanionSha256=$oldPin;$rollback.IndependentPreviousCompanionSha256=$newPin
    $rollback.CompanionPath=Join-Path $old 'CafeControlCenter.ps1';$rollback.ProofPath=Join-Path $old 'control-center-proof.jsonl'
    $rollback.PreviousCompanionPath=Join-Path $new 'CafeControlCenter.ps1';$rollback.PreviousProofPath=Join-Path $new 'control-center-proof.jsonl'
    $back=Switch-CafeVerifiedControlCenter @rollback -Rollback -Confirm:$false
    Check ($back -ceq 'Selected' -and (NativeSelection $m $root $programs $oldPin $true) -and (Digest $base) -ceq $oldPin -and (Digest $newSlot) -ceq $newPin) 'Genuine rollback did not preserve the old base and both exact slots.'
    $backups=@([IO.Directory]::GetFiles($center,'previous-*.lnk.bak')|ForEach-Object {Digest $_})
    Check ($backups.Count -eq 2 -and $oldLinkHash -cin $backups -and $newLinkHash -cin $backups) 'Exact prior native shortcut backups missing.'
    Check ((Observe-NativeWindow $m $root $programs $oldPin $true)) 'Restored old native shortcut failed actual startup/close.'
    Check (-not [IO.Directory]::Exists((Join-Path $root 'Managed')) -and -not [IO.Directory]::Exists((Join-Path $root 'HomeRemote')) -and -not [IO.File]::Exists((Join-Path $center 'home-control.v1'))) 'Standalone companion test created Home state.'
    Write-Host 'PASS: genuine Home companion switch and rollback opened actual native windows, preserved old base and foreign link.'
}catch{
    Write-Host ('FAIL: '+$phase)
    exit 1
}