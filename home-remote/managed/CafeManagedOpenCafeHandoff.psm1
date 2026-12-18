
#Requires -Version 5.1
# Internal fixed-action bridge. No install, fallback path, or arbitrary command support.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedDesktop.psm1') -DisableNameChecking -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -DisableNameChecking -ErrorAction Stop
$script:Encoding=[Text.UTF8Encoding]::new($false,$true)

function Test-OpenCafeHandoffLocalItem([string]$Path,[bool]$Directory) {
    try{
        for($part=$Path;$part;$part=[IO.Path]::GetDirectoryName($part)){
            $flags=[IO.File]::GetAttributes($part)
            if(($flags -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($flags -band [IO.FileAttributes]::Directory) -ne ($Directory -or $part -ine $Path)){return $false}
        }
        return $true
    }catch{return $false}
}
function Test-OpenCafeHandoffInteger($Value,[long]$Low,[long]$High) {
    return (($Value -is [int] -or $Value -is [long]) -and $Value -ge $Low -and $Value -le $High)
}
function Test-OpenCafeHandoffNonce($Value) {
    return ($Value -is [string] -and $Value -cmatch '\A[a-f0-9]{64}\z')
}
function Get-OpenCafeHandoffObject([string]$Path) {
    if(-not (Test-OpenCafeHandoffLocalItem $Path $false)){return}
    $file=$null
    try{
        $file=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
        if($file.Length -lt 1 -or $file.Length -gt 4096){return}
        $bytes=[byte[]]::new([int]$file.Length)
        for($offset=0;$offset -lt $bytes.Length;$offset+=$count){
            $count=$file.Read($bytes,$offset,$bytes.Length-$offset)
            if($count -le 0){return}
        }
        if($file.ReadByte() -ne -1){return}
        $json=$script:Encoding.GetString($bytes)
        if(-not $json.TrimStart().StartsWith('{')){return}
        return ConvertFrom-Json -InputObject $json
    }catch{return}
    finally{if($file){$file.Dispose()}}
}
function Publish-OpenCafeHandoffObject([string]$Path,$Object) {
    $temp=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try{
        $binary=$script:Encoding.GetBytes((ConvertTo-Json -InputObject $Object -Depth 4 -Compress))
        $file=[IO.FileStream]::new($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$file.Write($binary,0,$binary.Length);$file.Flush($true)}finally{$file.Dispose()}
        [IO.File]::Move($temp,$Path)
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
function Get-OpenCafeHandoffDirectory([string]$Root,[switch]$Create) {
    if(-not (Test-CafeManagedMigrationEnabled -Root $Root)){return}
    $runtime=Join-Path $Root 'runtime'
    if(-not (Test-OpenCafeHandoffLocalItem $runtime $true)){return}
    $handoff=Join-Path $runtime 'open-cafe'
    if($Create){$null=[IO.Directory]::CreateDirectory($handoff)}
    if(Test-OpenCafeHandoffLocalItem $handoff $true){return $handoff}
}
function Get-OpenCafeHandoffNonce {
    $random=[Security.Cryptography.RandomNumberGenerator]::Create()
    try{
        $bytes=[byte[]]::new(32)
        $random.GetBytes($bytes)
        return [BitConverter]::ToString($bytes).Replace('-','').ToLowerInvariant()
    }finally{$random.Dispose()}
}
function Test-OpenCafeHandoffAgent([string]$Root,$Offer) {
    $record=Get-OpenCafeHandoffObject (Join-Path $Root 'runtime\agent-launch.json')
    if(-not $record){return $false}
    try{
        return [bool]($record.schema -eq 1 -and $record.nonce -ceq $Offer.agentNonce -and
            $record.pid -eq $Offer.agentPid -and $record.processStartedUtcTicks -eq $Offer.agentStarted -and
            $record.buildVersion -ceq $Offer.version)
    }catch{return $false}
}
function Test-OpenCafeHandoffActivityHeld([string]$Root) {
    $path=Join-Path $Root 'activity.lock'
    if(-not (Test-OpenCafeHandoffLocalItem $path $false)){return $false}
    $probe=$null
    try{$probe=[IO.FileStream]::new($path,'Open','ReadWrite','None');return $false}
    catch{
        for($cause=$_.Exception;$cause;$cause=$cause.InnerException){
            if($cause -is [IO.IOException] -and ($cause.HResult -band 65535) -eq 32){return $true}
        }
        return $false
    }finally{if($probe){$probe.Dispose()}}
}
function Get-OpenCafeHandoffKey([string]$Id) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($script:Encoding.GetBytes($Id))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Test-OpenCafeHandoffOffer($Offer,[string]$Nonce,[long]$Now) {
    try{
        return [bool]($Offer -and @($Offer.PSObject.Properties).Count -eq 9 -and $Offer.schema -eq 1 -and
          $Offer.nonce -ceq $Nonce -and (Test-OpenCafeHandoffNonce $Offer.jobKey) -and (Test-OpenCafeHandoffNonce $Offer.agentNonce) -and
          (Test-OpenCafeHandoffInteger $Offer.agentPid 1 ([int]::MaxValue)) -and
          (Test-OpenCafeHandoffInteger $Offer.agentStarted 1 $Now) -and
          (Test-OpenCafeHandoffInteger $Offer.offeredAt $Offer.agentStarted $Now) -and
          (Test-OpenCafeHandoffInteger $Offer.deadline $Now ($Offer.offeredAt+[TimeSpan]::FromSeconds(8).Ticks)) -and
          $Offer.version -is [string] -and $Offer.version -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')
    }catch{return $false}
}
function Remove-OpenCafeHandoffOwnGuard([string]$Path,[string]$Nonce) {
    $guard=Get-OpenCafeHandoffObject $Path
    if($guard -and $guard.nonce -ceq $Nonce){[IO.File]::Delete($Path)}
}
function Test-OpenCafeHandoffAck($Ack,$Offer,$Ticket) {
    try{
        return [bool]($Ack -and @($Ack.PSObject.Properties).Count -eq 7 -and $Ack.schema -eq 1 -and
           $Ack.nonce -ceq $Offer.nonce -and $Ack.version -ceq $Offer.version -and
           $Ack.shimPid -eq $Ticket.ProcessId -and $Ack.shimStarted -eq $Ticket.ProcessStartedUtcTicks -and
           (Test-OpenCafeHandoffInteger $Ack.acceptedAt $Ticket.ProcessStartedUtcTicks $Offer.deadline) -and
           $Ack.processAccepted -is [bool] -and $Ack.processAccepted)
    }catch{return $false}
}

function Invoke-CafeManagedOpenCafe {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][IO.FileStream]$ActivityFence,
          [Parameter(Mandatory)][string]$JobId,[Parameter(Mandatory)][string]$AgentNonce,
          [Parameter(Mandatory)][scriptblock]$StartShim,[ValidateRange(100,8000)][int]$TimeoutMilliseconds=6500)
    if($JobId -cnotmatch '\A[A-Za-z0-9_-]{24,64}\z' -or -not (Test-OpenCafeHandoffNonce $AgentNonce)){return 'NotReady'}
    $offerPath=$null
    $cancelPath=$null
    $ticket=$null
    try{
        $chosen=Get-CafeManagedPairedLauncher -Root $Root -ActivityFence $ActivityFence
        if($chosen.Status -cne 'Ready'){return 'NotReady'}
        $dir=Get-OpenCafeHandoffDirectory $Root -Create
        if(-not $dir){return 'NotReady'}
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{$started=$self.StartTime.ToUniversalTime().Ticks}finally{$self.Dispose()}
        $nonce=Get-OpenCafeHandoffNonce
        $jobKey=Get-OpenCafeHandoffKey $JobId
        $now=[datetime]::UtcNow.Ticks
        $offer=[pscustomobject][ordered]@{schema=1;nonce=$nonce;jobKey=$jobKey;agentNonce=$AgentNonce;
            agentPid=$PID;agentStarted=$started;offeredAt=$now;deadline=($now+[TimeSpan]::FromMilliseconds($TimeoutMilliseconds).Ticks);
            version=$chosen.Version}
        if(-not (Test-OpenCafeHandoffAgent $Root $offer)){return 'NotReady'}
        $reservation=Join-Path $dir ('job-'+$jobKey+'.json')
        try{Publish-OpenCafeHandoffObject $reservation @{schema=1;nonce=$nonce}}
        catch [IO.IOException]{return 'DuplicateOrUnavailable'}
        if(-not (Test-CafeManagedDesktopSessionIdle -Root $Root)){return 'NotReady'}
        $offerPath=Join-Path $dir ('offer-'+$nonce+'.json')
        $cancelPath=Join-Path $dir ('canceled-'+$nonce+'.json')
        $ackPath=Join-Path $dir ('ack-'+$nonce+'.json')
        Publish-OpenCafeHandoffObject $offerPath $offer
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $ticket=& $StartShim $nonce
        if(-not $ticket -or $ticket.Process -isnot [IDisposable] -or
           -not (Test-OpenCafeHandoffInteger $ticket.ProcessId 1 ([int]::MaxValue)) -or
           -not (Test-OpenCafeHandoffInteger $ticket.ProcessStartedUtcTicks $now ([datetime]::UtcNow.Ticks))){
            return 'Unconfirmed'
        }
        while($clock.ElapsedMilliseconds -lt $TimeoutMilliseconds -and [datetime]::UtcNow.Ticks -lt $offer.deadline){
            if(Test-OpenCafeHandoffAck (Get-OpenCafeHandoffObject $ackPath) $offer $ticket){return 'LaunchRequested'}
            Start-Sleep -Milliseconds 25
        }
        return 'Unconfirmed'
    }catch{return 'Unconfirmed'}
    finally{
        # Move competes atomically with the shim's consume. A canceled offer
        # cannot start later. A consumed offer already owns the durable guard.
        if($offerPath -and $cancelPath){try{[IO.File]::Move($offerPath,$cancelPath)}catch{}}
        if($ticket){try{if($ticket.Process -is [IDisposable]){$ticket.Process.Dispose()}}catch{}}
    }
}

function Invoke-CafeManagedOpenCafeShim {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$Nonce,
          [Parameter(Mandatory)][scriptblock]$IsParent,
          [Parameter(Mandatory)][scriptblock]$StartVerified,[Parameter(Mandatory)][scriptblock]$WaitForExit,
          [Parameter(Mandatory)][int]$ShimPid,[Parameter(Mandatory)][long]$ShimStartedUtcTicks)
    if(-not (Test-OpenCafeHandoffNonce $Nonce)){return 'NotReady'}
    $lease=$null
    $launcher=$null
    $ownGuard=$false
    $unknownStart=$false
    $guardPath=Join-Path $Root 'desktop-handoff-in-doubt.json'
    try{
        $dir=Get-OpenCafeHandoffDirectory $Root
        if(-not $dir){return 'NotReady'}
        $offerPath=Join-Path $dir ('offer-'+$Nonce+'.json')
        $offer=Get-OpenCafeHandoffObject $offerPath
        if(-not (Test-OpenCafeHandoffOffer $offer $Nonce ([datetime]::UtcNow.Ticks)) -or
           -not (Test-OpenCafeHandoffAgent $Root $offer) -or -not (Test-OpenCafeHandoffActivityHeld $Root)){return 'NotReady'}
        $reservation=Get-OpenCafeHandoffObject (Join-Path $dir ('job-'+$offer.jobKey+'.json'))
        if(-not $reservation -or $reservation.schema -ne 1 -or $reservation.nonce -cne $Nonce){return 'NotReady'}
        $parentProof=& $IsParent $offer
        if($parentProof -isnot [bool] -or -not $parentProof){return 'NotReady'}
        $lease=Enter-CafeManagedDesktopSession -Root $Root
        if(-not $lease){return 'DesktopBusy'}
        $chosen=Get-CafeManagedLaunchSelection -Root $Root -RequireManaged
        if($chosen.Status -cne 'Managed' -or $chosen.Version -cne $offer.version){return 'NotReady'}
        # Reuse the desktop route's exact header, command path, environment and quoting.
        $command=New-CafeManagedDesktopProcessInfo -LauncherPath $chosen.LauncherPath -LauncherSha256 $chosen.LauncherSha256
        if(-not (Test-OpenCafeHandoffOffer $offer $Nonce ([datetime]::UtcNow.Ticks)) -or
           -not (Test-OpenCafeHandoffActivityHeld $Root)){return 'NotReady'}
        Publish-OpenCafeHandoffObject $guardPath @{schema=1;nonce=$Nonce;version=$offer.version;shimPid=$ShimPid;shimStarted=$ShimStartedUtcTicks}
        $ownGuard=$true
        # Claim only after the session guard and durable crash marker exist.
        [IO.File]::Move($offerPath,(Join-Path $dir ('claimed-'+$Nonce+'.json')))
        if(-not (Test-OpenCafeHandoffOffer $offer $Nonce ([datetime]::UtcNow.Ticks))){return 'NotReady'}
        $finalParentProof=& $IsParent $offer
        if($finalParentProof -isnot [bool] -or -not $finalParentProof){return 'NotReady'}
        if(-not (Test-OpenCafeHandoffOffer $offer $Nonce ([datetime]::UtcNow.Ticks))){return 'NotReady'}
        $unknownStart=$true
        $launcher=& $StartVerified $command
        if($launcher -isnot [IDisposable]){return 'Unconfirmed'}
        $ack=[ordered]@{schema=1;nonce=$Nonce;version=$offer.version;shimPid=$ShimPid;shimStarted=$ShimStartedUtcTicks;
                         acceptedAt=[datetime]::UtcNow.Ticks;processAccepted=$true}
        Publish-OpenCafeHandoffObject (Join-Path $dir ('ack-'+$Nonce+'.json')) $ack
        $exited=& $WaitForExit $launcher
        if($exited -isnot [bool] -or -not $exited){return 'SessionUnknown'}
        $unknownStart=$false
        return 'Closed'
    }catch{return 'Unconfirmed'}
    finally{
        if($launcher -is [IDisposable]){$launcher.Dispose()}
        if($ownGuard -and -not $unknownStart){try{Remove-OpenCafeHandoffOwnGuard $guardPath $Nonce}catch{}}
        if($lease){$lease.Dispose()}
    }
}
Export-ModuleMember -Function Invoke-CafeManagedOpenCafe,Invoke-CafeManagedOpenCafeShim
