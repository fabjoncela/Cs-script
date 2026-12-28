#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Utf=[Text.UTF8Encoding]::new($false,$true)
Add-Type -AssemblyName System.Security

function Get-CafeStarterHeartbeatEntropy($Context){
    return ,$script:Utf.GetBytes(('CafeGithubStarterHeartbeat-v1|{0}|{1}|{2}|{3}' -f
        $Context.Root.ToUpperInvariant(),$Context.Owner,$Context.Controller,$Context.PairTag))
}
function Write-CafeStarterHeartbeat($Context,[Diagnostics.Process]$Native,[IO.FileStream]$Lease){
    if(-not $Lease -or -not $Lease.CanWrite -or $Lease.Name -ine (Join-Path $Context.Root 'starter-loop.lock') -or
       -not [CafeBootstrapIdentity]::SingleRegular($Lease.SafeFileHandle) -or $Native.HasExited){return}
    $time=[DateTime]::UtcNow
    $r=[ordered]@{schema=1;scope='CafeGithubStarterHeartbeat';owner=$Context.Owner;controller=$Context.Controller;pairTag=$Context.PairTag;
        boot=$Context.Boot;logon=$Context.Logon;session=[int]$Context.Session;version=$Context.Version;sha=$Context.ExeSha;
        pid=[int]$Native.Id;started=$Native.StartTime.ToUniversalTime().Ticks;utc=$time.Ticks}
    $path=Join-Path $Context.Root 'starter-heartbeat.v1'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $path
    $clear=$script:Utf.GetBytes((ConvertTo-Json -InputObject $r -Compress))
    $sealed=[Security.Cryptography.ProtectedData]::Protect($clear,(Get-CafeStarterHeartbeatEntropy $Context),[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $tmp=Join-Path $Context.Root ('.starter-heartbeat-'+[guid]::NewGuid().ToString('N'))
    $h=[IO.FileStream]::new($tmp,'CreateNew','Write','None')
    try{
        try{$h.Write($sealed,0,$sealed.Length);$h.Flush($true)}finally{$h.Dispose()}
        if([IO.File]::Exists($path)){[IO.File]::Replace($tmp,$path,[NullString]::Value)}
        else{[IO.File]::Move($tmp,$path)}
    }finally{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}
}

function Read-CafeStarterHeartbeat($Context,[string]$FixedVersion,[string]$ExpectedSHA) {
    $peer=$null
    try{
        $path=Join-Path $Context.Root 'starter-heartbeat.v1'
        $sealed=& $script:Core {param($f) ,(Read-CafeManagedBytes $f 8KB)} $path
        $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,(Get-CafeStarterHeartbeatEntropy $Context),[Security.Cryptography.DataProtectionScope]::CurrentUser)
        try{
            $raw=$script:Utf.GetString($clear)
            $r=ConvertFrom-Json -InputObject $raw
            $exact=[ordered]@{schema=1;scope='CafeGithubStarterHeartbeat';owner=$Context.Owner;controller=$Context.Controller;pairTag=$Context.PairTag;
                boot=$Context.Boot;logon=$Context.Logon;session=[int]$Context.Session;version=$FixedVersion;sha=$ExpectedSHA;
                pid=[int]$r.pid;started=[long]$r.started;utc=[long]$r.utc}
            if((ConvertTo-Json -InputObject $exact -Compress) -cne $raw){return}
        }finally{[Array]::Clear($clear,0,$clear.Length)}
        $now=[DateTime]::UtcNow.Ticks
        if($exact.utc -gt $now -or $exact.utc -lt ($now-[TimeSpan]::FromSeconds(20).Ticks) -or
           $exact.started -ge $exact.utc -or $exact.pid -le 0){return}
        $peer=[Diagnostics.Process]::GetProcessById($exact.pid)
        $exe=Join-Path $Context.Root ('slots\'+$FixedVersion+'\CafeHomeStartBroker.exe')
        if($peer.HasExited -or $peer.SessionId -ne $Context.Session -or $peer.MainModule.FileName -ine $exe -or
           $peer.StartTime.ToUniversalTime().Ticks -ne $exact.started){return}
        $current=& $script:Core {param($p) Get-CafeManagedSHA (Read-CafeManagedBytes $p 12MB)} $exe
        if($current -cne $ExpectedSHA){return}
        return $exact
    }catch{return}
    finally{if($peer){$peer.Dispose()}}
}

Export-ModuleMember -Function @()
