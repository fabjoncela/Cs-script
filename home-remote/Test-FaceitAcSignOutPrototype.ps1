# Local-only UI acceptance prototype. Never imported or called by HomeRemote.ps1.
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([switch]$SignOut)

Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Test-PlainLocalFile([string]$Path) {
    if($Path -notmatch '^[A-Za-z]:\\[^:"\r\n]+$'){return $false}
    try{
        $item=Get-Item -LiteralPath $Path -Force
        if($item.PSIsContainer){return $false}
        while($item){
            if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){return $false}
            $item=if($item -is [IO.FileInfo]){$item.Directory}else{$item.Parent}
        }
        return $true
    }catch{return $false}
}

function Invoke-CafeFaceitSignOutTrial {
    # Only the installed client's known Program Files location and exact verified publisher.
    if(-not [Environment]::UserInteractive){return 'Windows desktop not available.'}
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$session=$self.SessionId}finally{$self.Dispose()}
    if($session -eq 0){return 'Open this from your signed-in Windows desktop.'}
    if(@(Get-Process -Name 'cs2' -ErrorAction SilentlyContinue).Count){return 'Close CS2 before using this prototype.'}
    $clients=@(Get-Process -Name 'faceitclient' -ErrorAction SilentlyContinue | Where-Object SessionId -EQ $session)
    if($clients.Count -ne 1){return 'Open one FACEIT Anti-Cheat window on this Windows desktop, then try again.'}
    try {
        $client=$clients[0]
        $client.Refresh()
        $clientPath=$client.Path
        $known=@([Environment]::GetFolderPath('ProgramFiles'),[Environment]::GetFolderPath('ProgramFilesX86')) |
            Where-Object {$_} | ForEach-Object {Join-Path $_ 'FACEIT AC\faceitclient.exe'}
        if($clientPath -notin $known -or -not (Test-PlainLocalFile $clientPath)){
            return 'Could not verify the FACEIT Anti-Cheat executable.'
        }
        $signature=Get-AuthenticodeSignature -LiteralPath $clientPath
        if($signature.Status -ne 'Valid' -or -not $signature.SignerCertificate -or
           $signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -cne 'ESL FACEIT Group Ltd.'){
            return 'Could not verify the FACEIT Anti-Cheat publisher.'
        }
        $client.Refresh()
        $handle=$client.MainWindowHandle.ToInt64()
        if($handle -eq 0){return 'Open the FACEIT Anti-Cheat window from its tray icon first.'}
        $instance=$client.StartTime.ToUniversalTime().ToFileTimeUtc()

        # Exact binary from the official 2.0.31 zip, validated against the publisher's release checksum.
        # https://github.com/AutoHotkey/AutoHotkey/releases/tag/v2.0.31
        $runtime=Join-Path $env:LOCALAPPDATA 'CafeLauncher\Tools\AutoHotkeyV2\v2.0.31\AutoHotkey64.exe'
        $helper=Join-Path $PSScriptRoot 'FaceitAcSignOutPrototype.ahk'
        if(-not (Test-PlainLocalFile $runtime) -or
           (Get-FileHash -LiteralPath $runtime -Algorithm SHA256).Hash -cne '5073EE85DA091653C7C6CE32CACDA3A0B4BFB51649823C10015BA0BD71ACB73C'){
            return 'Verified AutoHotkey v2.0.31 is unavailable. This prototype does not install anything.'
        }
        if(-not (Test-PlainLocalFile $helper)){return 'The local prototype script was not found.'}
        $mode='probe'
        if($SignOut){
            if(-not $PSCmdlet.ShouldProcess('the verified FACEIT Anti-Cheat window','Sign out of FACEIT Anti-Cheat')){
                return 'No sign-out was requested.'
            }
            $mode='signout'
        }
        $start=[Diagnostics.ProcessStartInfo]::new()
        $start.FileName=$runtime
        # Never pass text from the window or the user. These are fixed locally verified paths and numeric identifiers.
        $start.Arguments='/ErrorStdOut "'+$helper+'" '+$mode+' "'+$clientPath+'" '+$client.Id+' '+$handle+' '+$instance+' '+$session
        $start.WorkingDirectory=$PSScriptRoot
        $start.UseShellExecute=$false
        $start.CreateNoWindow=$true
        $start.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
        $start.RedirectStandardError=$true
        $start.RedirectStandardOutput=$true
        $worker=[Diagnostics.Process]::Start($start)
        try{
            # Only the helper started above is stopped on timeout; never the Anti-Cheat process.
            if(-not $worker.WaitForExit(16000)){
                try{$worker.Kill()}catch{}
                return 'The check timed out. If you requested sign-out, check the client locally. Nothing was retried.'
            }
            switch($worker.ExitCode){
                20 {'Sign-out control found. Nothing was clicked.'}
                21 {'Already signed out. Nothing was clicked.'}
                22 {'Signed out. The sign-in button was verified.'}
                23 {'Could not safely find one supported sign-out control. Nothing was clicked.'}
                24 {'Sign-out could not be confirmed. Check the client locally. Nothing was retried.'}
                25 {'Windows is locked, CS2 is open, or the verified window changed.'}
                default {'The local prototype could not verify the client state.'}
            }
        }finally{$worker.Dispose()}
    }finally{foreach($p in $clients){$p.Dispose()}}
}

try {Invoke-CafeFaceitSignOutTrial} catch {Write-Output 'The local prototype could not verify the client state.'}
