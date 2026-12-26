#Requires -Version 5.1
# Source-only review seam. Intended to be embedded in a future independently
# attested local Center. Do not dot-source from an unverified live checkout.
# No action, path, enrollment, version or URL comes from a status/UI label.
function Get-CafeCenterCore46RepairCatalog {
    @{
        Version='2026.12.24.6';Source='d0f715540e22993ba20dcfc0cc760745d97ca7f1';Minimum='2026.12.19.14'
        GhPin='0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab'
        RootPin='5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940'
        Pins=@{
            'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1'='12b8792f51245da55d63d60783d3311dac5ed3b618f26cd919c438796c468eb4'
            'launcher\managed\CafeManagedGitHubRuntimeAttestation.psm1'='c31600c034c82cd485ea7c78ab8954f56e81e512b7ff3f6cb80249166d55fa5a'
            'launcher\managed\CafeManagedGitHubReleaseLocator.psm1'='faf66a237bbb85d2de5bc30ebc029f1158a400a68f7b95f004e5e0a565a400c4'
            'launcher\managed\CafeManagedInstallerAttestation.psm1'='1e0b2bd23f0902f8651e91b5721f0a718fbe57837f410bba2bc268d30b3ca178'
            'home-remote\managed\CafeManagedCore.psm1'='a63567d7d3806f7d860381a56b9db6512dc4695371ca14ae7cdb70f343346c0e'
        }
        CompanionSource='ad7327355cc9477966617d6fa0c154fe4a3ab6bd'
        Tag='cafe-github-core-entry-repair-v2026.12.24.6-to-2026.12.24.8'
        Cmd='Repair-Managed-Cafe-2026.12.24.6-to-2026.12.24.8.cmd';CmdSha='644e821e943cc3d02c260f2a1f57a593f62d71a9b6e9f943f607193e2027735e';CmdBytes=15058
        Proof='repair-companion-proof.jsonl';ProofSha='4204f59ba85db4fba6daf9a30b0fa273715c3be50f5359107b2da3bbf5737713';ProofBytes=11197
    }
}
function Test-CafeCenterCore46RepairPlan($Plan,[string]$Owner) {
    # Only a plan parsed from the exact, held, DPAPI-authorized stable entry
    # can come here from the local adapter. Match the entire OLD closure, not
    # just original enrollment version: a repaired .24.8 retains .24.6 origin.
    try{
        $c=Get-CafeCenterCore46RepairCatalog
        if($Plan -isnot [hashtable] -or $Plan.Count -ne 7 -or $Plan.Owner -cne $Owner -or
            $Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or
            $Plan.Version -cne $c.Version -or $Plan.Source -cne $c.Source -or $Plan.Minimum -cne $c.Minimum -or
            $Plan.GhPin -cne $c.GhPin -or $Plan.RootPin -cne $c.RootPin -or $Plan.Pins -isnot [hashtable] -or
            $Plan.Pins.Count -ne $c.Pins.Count){return $false}
        foreach($k in $c.Pins.Keys){if($k -cnotin $Plan.Pins.Keys -or $Plan.Pins[$k] -cne $c.Pins[$k]){return $false}}
        return $true
    }catch{return $false}
}
function Test-CafeCenterCore46RepairCmdLiteral([string]$Path) {
    # cmd.exe expands %VAR% even inside quotes. Never hand it a path
    # containing expansion/control characters, unquoted or quoted. Also
    # refuse non-ASCII here rather than guessing a CMD code-page path.
    return ($Path -cmatch '\A[A-Za-z]:\\[ -~]+\z' -and
        $Path -cnotmatch '[%!\^&()<>|*?"'']' -and $Path.Substring(2) -cnotmatch ':')
}
function Test-CafeCenterCore46RepairDirectory([string]$Path) {
    try{
        if(-not(Test-CafeCenterCore46RepairCmdLiteral $Path) -or [IO.Path]::GetFullPath($Path) -ine $Path -or $Path -notmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$' -or
            ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){return $false}
        for($d=$Path;$d;$d=[IO.Path]::GetDirectoryName($d)){
            $a=[IO.File]::GetAttributes($d)
            if(($a -band [IO.FileAttributes]::ReparsePoint) -or -not ($a -band [IO.FileAttributes]::Directory)){return $false}
        }
        return $true
    }catch{return $false}
}
function Get-CafeCenterCore46RepairEligibility([string]$Root) {
    # Existing Center trust/plan helpers are part of the same attested script.
    # This is eligibility only, not proof that the active runtime is healthy.
    $route=$null;$identity=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA -or $Root -ine (Join-Path $local 'CafeLauncher') -or
            -not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -or
            $env:CAFE_LAUNCHER_TEST_MODE -or $env:CAFE_MANAGED_LAUNCH -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -or
            $env:CAFE_WEB_ACTION -or $env:CAFE_HOME_ACTION -or $env:CAFE_HOME_PLAY_V2_ACTION){return 'CoreRepairUnavailable'}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        if($identity.IsSystem -or -not $identity.IsAuthenticated -or -not $identity.User -or
            ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'CoreRepairUnavailable'}
        # Match the existing operator's stronger exclusion: any Home directory,
        # marker or unreadable path blocks rather than guessing the family.
        if(Test-CafeCenterLocalPathPresent (Join-Path $Root 'HomeRemote')){return 'CoreRepairUnavailable'}
        $managed=Join-Path $Root 'Managed'
        if(-not(Test-CafeCenterCore46RepairDirectory $managed)){return 'CoreRepairUnavailable'}
        if(Test-CafeCenterLocalPathPresent (Join-Path $managed 'github-core-entry-maintenance.v1')){return 'CoreRepairRecoveryRequired'}
        $route=Get-CafeCenterCoreEntryTrust $Root
        if(-not $route){return 'CoreRepairUnavailable'}
        $plan=Read-CafeCenterCoreEntryPlan $route.EntryLease
        if(-not(Test-CafeCenterCore46RepairPlan $plan $identity.User.Value)){return 'CoreRepairUnavailable'}
        # Compare held local closure as well as the plan's literal pins. This
        # is a fail-closed old-entry review, not a corrupted-file overwrite.
        foreach($name in $plan.Pins.Keys){
            $path=Join-Path (Join-Path $managed 'github-core') $name
            if(-not(Test-CafeCenterFile $path)){return 'CoreRepairUnavailable'}
            $h=[IO.FileStream]::new($path,'Open','Read','Read')
            try{if((Get-CafeCenterExactDigest $h 256KB) -cne $plan.Pins[$name]){return 'CoreRepairUnavailable'}}finally{$h.Dispose()}
        }
        return 'Core46RepairEligible'
    }catch{return 'CoreRepairUnavailable'}
    finally{if($route){$route.EntryLease.Dispose();$route.ReceiptLease.Dispose()};if($identity){$identity.Dispose()}}
}
function Open-CafeCenterCore46RepairHeldFile([string]$Path,[string]$Sha,[long]$Length){
    # Fixed caller owns the exact catalogue. No executable path enters from
    # UI input. Read leases deny modification/deletion through the handoff.
    if(-not(Test-CafeCenterFile $Path)){throw 'Exact repair file unavailable'}
    $h=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{
        if($h.Length -ne $Length -or (Get-CafeCenterExactDigest $h ([int]$Length)) -cne $Sha){throw 'Exact repair file differs'}
        $held=$h;$h=$null;return $held
    }finally{if($h){$h.Dispose()}}
}
function Test-CafeCenterCore46RepairIdle([string]$Root) {
    $lock=$null
    try{
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return $false}
        $path=Join-Path $Root 'Managed\github-core-desktop.lock'
        if(Test-CafeCenterLocalPathPresent $path){
            if(-not(Test-CafeCenterFile $path)){return $false}
            # Observe existing lock without creating it. Actual operator
            # reacquires and rechecks after native consent.
            $lock=[IO.FileStream]::new($path,'Open','Read','None')
        }
        return $true
    }catch{return $false}
    finally{if($lock){$lock.Dispose()}}
}
function Receive-CafeCenterCore46RepairAsset([string]$Stage,[string]$Name,[long]$Bytes,$Owned) {
    $c=Get-CafeCenterCore46RepairCatalog
    if(-not(Test-CafeCenterCore46RepairDirectory $Stage) -or
       -not (($Name -ceq $c.Cmd -and $Bytes -eq $c.CmdBytes) -or ($Name -ceq $c.Proof -and $Bytes -eq $c.ProofBytes))){throw 'Wrong exact repair asset'}
    $file=Join-Path $Stage $Name;$writer=$null;$download=$null
    try{
        # Create-only scratch. The native binary stream never uses PowerShell
        # text redirection or curl overwrite semantics.
        $writer=[IO.FileStream]::new($file,'CreateNew','Write','None');$Owned.Add($file)
        $url='https://github.com/fabjoncela/Cs-script/releases/download/'+$c.Tag+'/'+$Name
        $curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
        $cmd='--disable --fail --silent --show-error --location --max-redirs 3 --proto =https --proto-redir =https --connect-timeout 15 --max-time 60 --max-filesize '+$Bytes+' --output - '+$url
        $psi=[Diagnostics.ProcessStartInfo]::new($curl,$cmd)
        $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardOutput=$true;$psi.WorkingDirectory=$Stage
        $download=[Diagnostics.Process]::Start($psi)
        $stream=$download.StandardOutput.BaseStream;$buffer=[byte[]]::new(4096);$total=0L
        while(($count=$stream.Read($buffer,0,$buffer.Length)) -gt 0){
            $total+=$count;if($total -gt $Bytes){throw 'Exact repair asset exceeds approved size'}
            $writer.Write($buffer,0,$count)
        }
        $download.WaitForExit()
        if($download.ExitCode -ne 0 -or $total -ne $Bytes){throw 'Exact repair asset download incomplete'}
        $writer.Flush($true)
    }finally{
        if($writer){$writer.Dispose()}
        if($download){
            # Only the owned downloader can be stopped here, before consent,
            # never the actual repair or any user process.
            try{if(-not $download.HasExited){$download.Kill();$download.WaitForExit()}}finally{$download.Dispose()}
        }
    }
    return $file
}
function Read-CafeCenterCore46RepairTerminal([string[]]$Lines,[int]$ExitCode) {
    # The exact native operator owns user interaction and displays its own
    # result. Never interpret generic exit zero or an unrecognized phase as
    # confirmation; even explicit success is a reported transaction, not a
    # fresh independent runtime-health check.
    if($ExitCode -ne 0 -or @($Lines).Count -gt 8){return 'CoreEntryRepairUnconfirmed'}
    $allowed='\AREPAIR_PHASE: (Declined|ConsentAccepted|TrustVerified|OperatorFilesVerified|SetupFilesVerified|OperatorImported|Failed|TransactionReturned (?:CoreEntryUpgraded|PreviousEntryRestored|AlreadyCoreEntryUpgraded|AlreadyPreviousEntryRestored|ExistingEntryNotVerified|DeferredBusy|EntryMaintenanceNotVerified|RecoveryRequired|ActiveCoreNotVerified|SameEntry|NotAuthorized|NewEntryMaintenanceCapabilityMissing|SetupVersionNotNewer|UnrecognizedResult))\z'
    foreach($line in $Lines){if($line -cnotmatch $allowed){return 'CoreEntryRepairUnconfirmed'}}
    if($Lines.Count -eq 1 -and $Lines[0] -ceq 'REPAIR_PHASE: Declined'){return 'CoreEntryRepairDeclined'}
    $prefix=@('REPAIR_PHASE: ConsentAccepted','REPAIR_PHASE: TrustVerified','REPAIR_PHASE: OperatorFilesVerified','REPAIR_PHASE: SetupFilesVerified','REPAIR_PHASE: OperatorImported')
    if($Lines.Count -ne 6){return 'CoreEntryRepairUnconfirmed'}
    for($i=0;$i -lt $prefix.Count;$i++){if($Lines[$i] -cne $prefix[$i]){return 'CoreEntryRepairUnconfirmed'}}
    switch -CaseSensitive ($Lines[5]){
        'REPAIR_PHASE: TransactionReturned CoreEntryUpgraded' {return 'CoreEntryRepairReported'}
        'REPAIR_PHASE: TransactionReturned AlreadyCoreEntryUpgraded' {return 'CoreEntryRepairReported'}
        'REPAIR_PHASE: TransactionReturned DeferredBusy' {return 'CoreEntryRepairDeferred'}
        'REPAIR_PHASE: TransactionReturned RecoveryRequired' {return 'CoreRepairRecoveryRequired'}
        default {return 'CoreEntryRepairUnconfirmed'}
    }
}
function Invoke-CafeCenterCore46RepairHandoff([string]$Root) {
    # Source-only adapter. Future attested Center should call asynchronously
    # from the LOCAL regular Cafe action. It must not ask a second Yes; the
    # original exact repair companion supplies default-No native consent.
    $stage=$null;$owned=[Collections.Generic.List[string]]::new();$held=[Collections.Generic.List[IO.FileStream]]::new();$proc=$null
    try{
        $eligible=Get-CafeCenterCore46RepairEligibility $Root
        if($eligible -cne 'Core46RepairEligible'){return $eligible}
        if(-not(Test-CafeCenterCore46RepairIdle $Root)){return 'CoreEntryRepairDeferred'}
        $c=Get-CafeCenterCore46RepairCatalog
        $managed=Join-Path $Root 'Managed';$trust=Join-Path $managed 'github-core\trust'
        $gh=Join-Path $trust 'gh.exe';$trustRoot=Join-Path $trust 'trusted-root.jsonl'
        $held.Add((Open-CafeCenterCore46RepairHeldFile $gh $c.GhPin 42445624))
        $held.Add((Open-CafeCenterCore46RepairHeldFile $trustRoot $c.RootPin 39441))
        Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1') -ErrorAction Stop
        if((Get-AuthenticodeSignature -LiteralPath $gh).Status -cne 'Valid'){return 'CoreRepairUnavailable'}
        $temp=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) 'Temp'
        if(-not(Test-CafeCenterCore46RepairDirectory $temp)){return 'CoreRepairUnavailable'}
        $candidateStage=Join-Path $temp ('CafeCore46RepairReview-'+[guid]::NewGuid().ToString('N'))
        if(Test-CafeCenterLocalPathPresent $candidateStage){return 'CoreEntryRepairUnconfirmed'}
        $null=[IO.Directory]::CreateDirectory($candidateStage)
        if(-not(Test-CafeCenterCore46RepairDirectory $candidateStage)){return 'CoreEntryRepairUnconfirmed'}
        $stage=$candidateStage
        foreach($asset in @(@($c.Cmd,$c.CmdSha,$c.CmdBytes),@($c.Proof,$c.ProofSha,$c.ProofBytes))){
            $file=Receive-CafeCenterCore46RepairAsset $stage $asset[0] $asset[2] $owned
            $held.Add((Open-CafeCenterCore46RepairHeldFile $file $asset[1] $asset[2]))
        }
        $cmd=Join-Path $stage $c.Cmd;$proof=Join-Path $stage $c.Proof
        & $gh attestation verify $cmd --bundle $proof --custom-trusted-root $trustRoot --repo 'fabjoncela/Cs-script' --signer-workflow 'fabjoncela/Cs-script/.github/workflows/cafe-core-repair-handoff-review.yml' --signer-digest $c.CompanionSource --source-ref 'refs/heads/main' --source-digest $c.CompanionSource --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com | Out-Null
        if($LASTEXITCODE){return 'CoreEntryRepairUnconfirmed'}
        # Recheck same old enrollment after network delay. Do not hold the
        # stable entry/desktop activity lock while the actual operator needs
        # to acquire and replace them; it rechecks mode, active state, idle
        # and both old/new independently verified setup closures itself.
        $eligible=Get-CafeCenterCore46RepairEligibility $Root
        if($eligible -cne 'Core46RepairEligible'){return $eligible}
        if(-not(Test-CafeCenterCore46RepairIdle $Root)){return 'CoreEntryRepairDeferred'}
        if(-not(Test-CafeCenterCore46RepairDirectory $stage) -or -not(Test-CafeCenterFile $cmd) -or -not(Test-CafeCenterCore46RepairCmdLiteral $cmd)){return 'CoreEntryRepairUnconfirmed'}
        $psi=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'cmd.exe'),('/d /v:off /s /c ""'+$cmd+'""'))
        $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardOutput=$true;$psi.WorkingDirectory=$stage
        # This is the only execution, of the exact held approved CMD. Do not
        # force-stop a child after consent; do not retry following uncertainty.
        $proc=[Diagnostics.Process]::Start($psi)
        $phases=[Collections.Generic.List[string]]::new()
        while($null -ne ($line=$proc.StandardOutput.ReadLine())){
            if($line.StartsWith('REPAIR_PHASE:',[StringComparison]::Ordinal)){
                if($phases.Count -lt 9){$phases.Add($line)}
            }
        }
        $proc.WaitForExit()
        return Read-CafeCenterCore46RepairTerminal $phases.ToArray() $proc.ExitCode
    }catch{return 'CoreEntryRepairUnconfirmed'}
    finally{
        if($proc){try{if(-not $proc.HasExited){$proc.WaitForExit()}}finally{$proc.Dispose()}}
        foreach($h in $held){$h.Dispose()}
        foreach($file in $owned){try{if(Test-CafeCenterFile $file){[IO.File]::Delete($file)}}catch{}}
        if($stage){try{if(Test-CafeCenterCore46RepairDirectory $stage){[IO.Directory]::Delete($stage,$false)}}catch{}}
    }
}
