
#Requires -Version 5.1
# Process/status adapter only. The caller owns managed migration and the activity fence.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeManagedCore.psm1') -DisableNameChecking -ErrorAction Stop
$script:MigrationModule=Import-Module (Join-Path $PSScriptRoot 'CafeManagedMigration.psm1') -ErrorAction Stop -PassThru
Import-Module (Join-Path $PSScriptRoot 'CafeManagedSupervisor.psm1') -ErrorAction Stop
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-CafeWindowsAdapterProperty($Object,[string]$Name) {
    if($null -eq $Object){return}
    if($Object -is [Collections.IDictionary]){return $Object[$Name]}
    $field=$Object.PSObject.Properties[$Name]
    if($field){return $field.Value}
}
function Test-CafeWindowsAdapterInteger($Value,[long]$Min,[long]$Max) {
    return (($Value -is [int] -or $Value -is [long]) -and $Value -ge $Min -and $Value -le $Max)
}
function Test-CafeWindowsAdapterFields($Object,[string[]]$Keys) {
    if($null -eq $Object -or $Object -isnot [pscustomobject]){return $false}
    $names=@($Object.PSObject.Properties.Name)
    if($names.Count -ne $Keys.Count){return $false}
    foreach($name in $Keys){if($name -cnotin $names){return $false}}
    return $true
}
function Test-CafeWindowsAdapterVersion($Value) {
    if($Value -isnot [string] -or $Value -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){return $false}
    $date=[datetime]::MinValue
    return [datetime]::TryParseExact($Value.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None,[ref]$date)
}
function Get-CafeWindowsAdapterRoot([string]$Path) {
    if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z'){throw 'Expected an absolute local managed path.'}
    $full=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    $drive=[IO.Path]::GetPathRoot($full)
    if($full -ieq $drive.TrimEnd('\') -or [IO.DriveInfo]::new($drive).DriveType -ne [IO.DriveType]::Fixed){throw 'Expected a local fixed drive.'}
    $cursor=$drive
    foreach($part in $full.Substring($drive.Length).Split([char]92)){
        $cursor=[IO.Path]::Combine($cursor,$part)
        $attributes=[IO.File]::GetAttributes($cursor)
        if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or -not ($attributes -band [IO.FileAttributes]::Directory)){
            throw 'Expected a normal managed directory.'
        }
    }
    return $full
}
function Test-CafeWindowsAdapterFile([string]$Path) {
    try{$attr=[IO.File]::GetAttributes($Path)}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
    if(($attr -band [IO.FileAttributes]::Directory) -or ($attr -band [IO.FileAttributes]::ReparsePoint)){throw 'Redirected managed file.'}
    return $true
}
function Get-CafeWindowsAdapterRuntime($Context,[switch]$Create) {
    $root=Get-CafeWindowsAdapterRoot $Context.Root
    $path=Join-Path $root 'runtime'
    if($Create){$null=[IO.Directory]::CreateDirectory($path)}
    try{return (Get-CafeWindowsAdapterRoot $path)}
    catch [IO.FileNotFoundException]{return}
    catch [IO.DirectoryNotFoundException]{return}
}
function Read-CafeWindowsAdapterJson([string]$Path) {
    if(-not (Test-CafeWindowsAdapterFile $Path)){return}
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    try{
        if($stream.Length -lt 1 -or $stream.Length -gt 4096){throw 'Invalid managed status length.'}
        $bytes=[byte[]]::new([int]$stream.Length)
        for($offset=0;$offset -lt $bytes.Length;$offset+=$count){
            $count=$stream.Read($bytes,$offset,$bytes.Length-$offset)
            if($count -le 0){throw 'Truncated managed status.'}
        }
        if($stream.ReadByte() -ne -1){throw 'Invalid managed status length.'}
    }finally{$stream.Dispose()}
    $text=$script:Utf8.GetString($bytes)
    if(-not $text.TrimStart().StartsWith('{')){throw 'Expected managed status object.'}
    return ConvertFrom-Json -InputObject $text -ErrorAction Stop
}
function Write-CafeWindowsAdapterJson([string]$Path,$Value,[switch]$CreateOnly) {
    $exists=Test-CafeWindowsAdapterFile $Path
    if($exists -and $CreateOnly){return}
    $temporary=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    $data=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $Value -Compress))
    try{
        $stream=[IO.FileStream]::new($temporary,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$stream.Write($data,0,$data.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        if($exists){[IO.File]::Replace($temporary,$Path,[NullString]::Value)}
        else{[IO.File]::Move($temporary,$Path)}
    }finally{if([IO.File]::Exists($temporary)){[IO.File]::Delete($temporary)}}
}
function Read-CafeWindowsAdapterLaunch($Context) {
    $runtime=Get-CafeWindowsAdapterRuntime $Context
    if(-not $runtime){return}
    $record=Read-CafeWindowsAdapterJson (Join-Path $runtime 'agent-launch.json')
    if(-not $record){return}
    $fields=@('schema','nonce','buildVersion','agentSha256','pid','processStartedUtcTicks')
    if(-not (Test-CafeWindowsAdapterFields $record $fields) -or
       -not (Test-CafeWindowsAdapterInteger $record.schema 1 1) -or
       $record.nonce -isnot [string] -or $record.nonce -cnotmatch '\A[a-f0-9]{64}\z' -or
       -not (Test-CafeWindowsAdapterVersion $record.buildVersion) -or
       $record.agentSha256 -isnot [string] -or $record.agentSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
       -not (Test-CafeWindowsAdapterInteger $record.pid 1 ([int]::MaxValue)) -or
       -not (Test-CafeWindowsAdapterInteger $record.processStartedUtcTicks 1 ([datetime]::UtcNow.Ticks))){
        throw 'Unrecognized managed agent descriptor.'
    }
    return $record
}
function New-CafeWindowsAdapterNonce {
    $random=[Security.Cryptography.RandomNumberGenerator]::Create()
    try{
        $bytes=[byte[]]::new(32)
        $random.GetBytes($bytes)
        return [BitConverter]::ToString($bytes).Replace('-','').ToLowerInvariant()
    }finally{$random.Dispose()}
}
function Get-CafeWindowsAdapterBootstrap([string]$Root,[string]$Version,[string]$Digest,[string]$Nonce) {
    # Payloads are independently verified before both parent and child read them.
    # No pairing material or remote request field enters the encoded arguments.
    $source=@'
$ErrorActionPreference='Stop'
try {
    $claims=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CAFE_BOOT_CLAIMS')) | ConvertFrom-Json
    $agentPath=[IO.Path]::Combine($claims.Root,'versions',$claims.Version,'HomeRemote.ps1')
    $descriptor=[IO.Path]::Combine($claims.Root,'runtime','agent-launch.json')
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{$started=$self.StartTime.ToUniversalTime().Ticks}finally{$self.Dispose()}
    $wait=[Diagnostics.Stopwatch]::StartNew()
    $approved=$false
    while($wait.Elapsed.TotalSeconds -lt 8){
        try {
            $attrs=[IO.File]::GetAttributes($descriptor)
            if(($attrs -band [IO.FileAttributes]::Directory) -or ($attrs -band [IO.FileAttributes]::ReparsePoint)){exit 83}
            $record=[IO.FileStream]::new($descriptor,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
            try{
                if($record.Length -lt 1 -or $record.Length -gt 4096){exit 83}
                $data=[byte[]]::new([int]$record.Length)
                for($offset=0;$offset -lt $data.Length;$offset+=$count){
                    $count=$record.Read($data,$offset,$data.Length-$offset)
                    if($count -le 0){exit 83}
                }
                if($record.ReadByte() -ne -1){exit 83}
                $current=[Text.UTF8Encoding]::new($false,$true).GetString($data) | ConvertFrom-Json
            }finally{$record.Dispose()}
            if($current.schema -eq 1 -and $current.nonce -ceq $claims.Nonce -and $current.buildVersion -ceq $claims.Version -and
               $current.agentSha256 -ceq $claims.Digest -and $current.pid -eq $PID -and $current.processStartedUtcTicks -eq $started){
                $approved=$true
                break
            }
        }catch{}
        Start-Sleep -Milliseconds 100
    }
    if(-not $approved){exit 81}
    $file=[IO.FileStream]::new($agentPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($file.Length -lt 1 -or $file.Length -gt 2MB){exit 82}
        $buffer=[byte[]]::new([int]$file.Length)
        for($offset=0;$offset -lt $buffer.Length;$offset+=$count){
            $count=$file.Read($buffer,$offset,$buffer.Length-$offset)
            if($count -le 0){exit 82}
        }
        if($file.ReadByte() -ne -1){exit 82}
    }finally{$file.Dispose()}
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($hash.ComputeHash($buffer)).Replace('-','').ToLowerInvariant()}
    finally{$hash.Dispose()}
    if($digest -cne $claims.Digest){exit 82}
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($buffer)
    if($text -cnotmatch '(?m)^# CAFE_MANAGED_AGENT_V1\r?$'){exit 82}
    if($text -cnotmatch '(?m)^# CAFE_MANAGED_STOP_ACK_V1\r?$'){exit 82}
    & ([ScriptBlock]::Create($text)) -Mode Agent -PackageHash $digest -ManagedRoot $claims.Root -ManagedVersion $claims.Version -ManagedNonce $claims.Nonce
}catch{exit 82}
'@
    $payload=[ordered]@{Root=$Root;Version=$Version;Digest=$Digest;Nonce=$Nonce}
    $data=[Convert]::ToBase64String($script:Utf8.GetBytes((ConvertTo-Json -InputObject $payload -Compress)))
    $command=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($source.Replace('CAFE_BOOT_CLAIMS',$data)))
    return '-NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -EncodedCommand '+$command
}

function Find-CafeWindowsAgentProcess([int]$ProcessId) {
    # Return null only for a confirmed absent process. Lookup errors are not absence.
    $p=$null
    try{$p=[Diagnostics.Process]::GetProcessById($ProcessId)}
    catch [ArgumentException]{return}
    try{
        if($p.HasExited){return}
        $started=$p.StartTime.ToUniversalTime().Ticks
        $row=Get-CimInstance -ClassName Win32_Process -Filter ('ProcessId='+$ProcessId) -OperationTimeoutSec 2 -ErrorAction Stop
        if(-not $row){if($p.HasExited){return};throw 'Process metadata is unavailable.'}
        $owner=Invoke-CimMethod -InputObject $row -MethodName GetOwnerSid -OperationTimeoutSec 2 -ErrorAction Stop
        if($p.HasExited){return}
        if($owner.ReturnValue -ne 0 -or -not $owner.Sid -or -not $row.CommandLine -or -not $row.ExecutablePath){
            throw 'Process identity is unavailable.'
        }
        return [pscustomobject]@{ProcessId=$ProcessId;ProcessStartedUtcTicks=$started;SessionId=$p.SessionId;
                                  OwnerSid=[string]$owner.Sid;Exe=[string]$row.ExecutablePath;CommandLine=[string]$row.CommandLine}
    }finally{$p.Dispose()}
}
function Start-CafeWindowsAgentProcess($Plan) {
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=$Plan.Exe
    $start.Arguments=$Plan.Arguments
    $start.WorkingDirectory=$Plan.WorkingDirectory
    $start.UseShellExecute=$false
    $start.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
    $start.CreateNoWindow=$true
    foreach($key in @($start.EnvironmentVariables.Keys)){
        if($key -like 'CAFE_*'){$start.EnvironmentVariables.Remove($key)}
    }
    $process=$null
    try{
        $process=[Diagnostics.Process]::Start($start)
        if(-not $process -or $process.HasExited){return}
        return [pscustomobject]@{ProcessId=$process.Id;ProcessStartedUtcTicks=$process.StartTime.ToUniversalTime().Ticks}
    }finally{if($process){$process.Dispose()}}
}
function Find-CafeWindowsAdapterOwnedProcess($Context,$Descriptor) {
    $process=& $Context.Host.Find ([int]$Descriptor.pid)
    if(-not $process){return}
    $processId=Get-CafeWindowsAdapterProperty $process 'ProcessId'
    $startTicks=Get-CafeWindowsAdapterProperty $process 'ProcessStartedUtcTicks'
    $session=Get-CafeWindowsAdapterProperty $process 'SessionId'
    $owner=Get-CafeWindowsAdapterProperty $process 'OwnerSid'
    $exe=Get-CafeWindowsAdapterProperty $process 'Exe'
    $line=Get-CafeWindowsAdapterProperty $process 'CommandLine'
    $expected=Get-CafeWindowsAdapterBootstrap $Context.Root $Descriptor.buildVersion $Descriptor.agentSha256 $Descriptor.nonce
    $prefix=$Context.Exe
    if($processId -ne $Descriptor.pid -or $startTicks -ne $Descriptor.processStartedUtcTicks -or
       $session -ne $Context.SessionId -or $owner -cne $Context.OwnerSid -or $exe -ine $prefix -or
       $line -isnot [string] -or -not ($line -ieq ($prefix+' '+$expected) -or $line -ieq ('"'+$prefix+'" '+$expected))){
        throw 'Process did not match the managed launch descriptor.'
    }
    # PowerShell command names/executable are case-insensitive; Base64 is not.
    if(-not $line.EndsWith($expected,[StringComparison]::Ordinal)){throw 'Process bootstrap command did not match.'}
    return $process
}

function Read-CafeWindowsAdapterSnapshot($Context,$Launch) {
    $runtime=Get-CafeWindowsAdapterRuntime $Context
    if(-not $runtime){return}
    $record=Read-CafeWindowsAdapterJson (Join-Path $runtime ('agent-health.'+$Launch.nonce+'.json'))
    if(-not $record){return}
    $fields=@('schema','nonce','buildVersion','agentSha256','pid','processStartedUtcTicks','updatedUtcTicks',
              'lastSuccessfulPollUtcTicks','connected','ready','inFlight')
    $now=[datetime]::UtcNow.Ticks
    if(-not (Test-CafeWindowsAdapterFields $record $fields) -or
       -not (Test-CafeWindowsAdapterInteger $record.schema 1 1) -or
       $record.nonce -isnot [string] -or $record.nonce -cne $Launch.nonce -or
       $record.buildVersion -isnot [string] -or $record.buildVersion -cne $Launch.buildVersion -or
       $record.agentSha256 -isnot [string] -or $record.agentSha256 -cne $Launch.agentSha256 -or
       -not (Test-CafeWindowsAdapterInteger $record.pid 1 ([int]::MaxValue)) -or $record.pid -ne $Launch.pid -or
       -not (Test-CafeWindowsAdapterInteger $record.processStartedUtcTicks 1 $now) -or
       $record.processStartedUtcTicks -ne $Launch.processStartedUtcTicks -or
       -not (Test-CafeWindowsAdapterInteger $record.updatedUtcTicks $Launch.processStartedUtcTicks $now) -or
       ($now-$record.updatedUtcTicks) -gt [TimeSpan]::FromSeconds(8).Ticks -or
       -not (Test-CafeWindowsAdapterInteger $record.lastSuccessfulPollUtcTicks 0 $record.updatedUtcTicks) -or
       ($record.lastSuccessfulPollUtcTicks -ne 0 -and $record.lastSuccessfulPollUtcTicks -lt $Launch.processStartedUtcTicks) -or
       $record.connected -isnot [bool] -or $record.ready -isnot [bool] -or $record.inFlight -isnot [bool]){
        return
    }
    return $record
}
function Get-CafeWindowsAdapterVerifiedCandidate($Context,$Requested) {
    $current=Get-CafeManagedCurrent -Root $Context.Root
    if($current.Status -cne 'Active' -or $current.Version -cne (Get-CafeWindowsAdapterProperty $Requested 'Version') -or
       $current.AgentPath -ine (Get-CafeWindowsAdapterProperty $Requested 'AgentPath') -or
       $current.LauncherPath -ine (Get-CafeWindowsAdapterProperty $Requested 'LauncherPath')){
        throw 'Requested managed pair is not the verified selection.'
    }
    $expectedRoot=Join-Path (Join-Path $Context.Root 'versions') $current.Version
    if($current.AgentPath -ine (Join-Path $expectedRoot 'HomeRemote.ps1') -or $current.LauncherPath -ine (Join-Path $expectedRoot 'cafe.bat')){
        throw 'Unexpected verified pair path.'
    }
    if(-not (Test-CafeWindowsAdapterFile $current.AgentPath)){throw 'Managed agent not found.'}
    $stream=[IO.FileStream]::new($current.AgentPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($stream.Length -lt 1 -or $stream.Length -gt 2MB){throw 'Invalid managed agent length.'}
        $bytes=[byte[]]::new([int]$stream.Length)
        for($offset=0;$offset -lt $bytes.Length;$offset+=$count){
            $count=$stream.Read($bytes,$offset,$bytes.Length-$offset)
            if($count -le 0){throw 'Truncated managed agent.'}
        }
    }finally{$stream.Dispose()}
    if($script:Utf8.GetString($bytes) -cnotmatch '(?m)^# CAFE_MANAGED_AGENT_V1\r?$'){throw 'Agent does not support managed startup.'}
    if($script:Utf8.GetString($bytes) -cnotmatch '(?m)^# CAFE_MANAGED_STOP_ACK_V1\r?$'){throw 'Agent does not support acknowledged maintenance stop.'}
    $commitPath=Join-Path $Context.Root 'migration.json'
    if(Test-CafeWindowsAdapterFile $commitPath){
        $commit=& $script:MigrationModule {param($p) Read-MigrationCommit (Read-MigrationFile $p 256)} $commitPath
        if($commit.HomeIntent -and $script:Utf8.GetString($bytes) -cnotmatch '(?m)^# CAFE_HOME_OWNER_WORKER_GATE_V1\r?$'){
            throw 'A migrated Home account cannot start a build without the owner-wide worker gate.'
        }
    }
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}
    finally{$hash.Dispose()}
    # The core signs/validates the bytes. Recheck the selection after reading the
    # script and check its trusted BAT pin directly before approving the loader.
    if(-not (Test-CafeWindowsAdapterFile $current.LauncherPath)){throw 'Missing managed BAT.'}
    $launcherStream=[IO.FileStream]::new($current.LauncherPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        if($launcherStream.Length -lt 1 -or $launcherStream.Length -gt 4MB){throw 'Unexpected managed BAT length.'}
        $reader=[IO.StreamReader]::new($launcherStream,$script:Utf8,$false,4096,$true)
        try{$launcher=$reader.ReadToEnd()}finally{$reader.Dispose()}
    }finally{$launcherStream.Dispose()}
    $pin=[regex]::Matches($launcher,"(?m)^function Get-CafeHomeRemotePackageHash \{\r\n    return '([a-f0-9]{64})'\r\n\}\r$")
    if($pin.Count -ne 1 -or $pin[0].Groups[1].Value -cne $digest){throw 'Managed agent hash pin changed.'}
    $rechecked=Get-CafeManagedCurrent -Root $Context.Root
    if($rechecked.Status -cne 'Active' -or $rechecked.Version -cne $current.Version){throw 'Managed selection changed.'}
    return @{Version=$current.Version;AgentSha256=$digest}
}
function Test-CafeWindowsAdapterEnabled($Context,[string]$Root) {
    if((Get-CafeWindowsAdapterRoot $Root) -ine $Context.Root){return $false}
    try{$enabled=& $Context.Host.Enabled $Context.Root;return ($enabled -is [bool] -and $enabled)}
    catch{return $false}
}
function Test-CafeWindowsAdapterAcknowledgedExit($Context,$Launch) {
    $known=$Context.AcknowledgedExit
    return [bool]($known -and $known.nonce -ceq $Launch.nonce -and $known.pid -eq $Launch.pid -and
                  $known.processStartedUtcTicks -eq $Launch.processStartedUtcTicks)
}
function Test-CafeWindowsAdapterStopCompatible($Context,$Launch) {
    $agent=Join-Path $Context.Root ('versions\'+$Launch.buildVersion+'\HomeRemote.ps1')
    if(-not (Test-CafeWindowsAdapterFile $agent)){return $false}
    $f=[IO.FileStream]::new($agent,'Open','Read','Read')
    try{
        if($f.Length -lt 1 -or $f.Length -gt 2MB){return $false}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$digest=[BitConverter]::ToString($sha.ComputeHash($f)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($digest -cne $Launch.agentSha256){return $false}
        $f.Position=0
        $reader=[IO.StreamReader]::new($f,$script:Utf8,$false,4096,$true)
        try{return ($reader.ReadToEnd() -cmatch '(?m)^# CAFE_MANAGED_STOP_ACK_V1\r?$')}finally{$reader.Dispose()}
    }finally{$f.Dispose()}
}
function Test-CafeWindowsAdapterIdle($Context,[string]$Root) {
    try{
        if(-not (Test-CafeWindowsAdapterEnabled $Context $Root)){return $false}
        $idle=& $Context.Host.Idle $Root
        if($idle -isnot [bool] -or -not $idle){return $false}
        $launch=Read-CafeWindowsAdapterLaunch $Context
        if(-not $launch){return $Context.AllowColdStart}
        $process=Find-CafeWindowsAdapterOwnedProcess $Context $launch
        if(-not $process){return (Test-CafeWindowsAdapterAcknowledgedExit $Context $launch)}
        $snapshot=Read-CafeWindowsAdapterSnapshot $Context $launch
        return [bool]($snapshot -and -not $snapshot.inFlight)
    }catch{return $false}
}
function Open-CafeWindowsAgentExitWitness($Tracked) {
    $process=$null
    try {
        $process=[Diagnostics.Process]::GetProcessById([int]$Tracked.ProcessId)
        # Cache the native handle before validating. Do not turn a later PID
        # lookup, a reused PID, or an already-dead process into proof of exit.
        if($process.Handle -eq [IntPtr]::Zero -or $process.HasExited -or
           $process.StartTime.ToUniversalTime().Ticks -ne [long]$Tracked.ProcessStartedUtcTicks -or
           $process.SessionId -ne [int]$Tracked.SessionId){return}
        $witness=[pscustomobject]@{Process=$process}
        $process=$null
        return $witness
    }catch{return}
    finally{if($process){$process.Dispose()}}
}

function Stop-CafeWindowsAdapterGracefully($Context,$Launch,$Process) {
    $live=Find-CafeWindowsAdapterOwnedProcess $Context $Launch
    if(-not $live -or -not (Test-CafeWindowsAdapterStopCompatible $Context $Launch)){return $false}
    if((Get-CafeWindowsAdapterProperty $Process 'ProcessId') -ne $live.ProcessId -or
       (Get-CafeWindowsAdapterProperty $Process 'ProcessStartedUtcTicks') -ne $live.ProcessStartedUtcTicks){
        return $false
    }
    $check=Read-CafeWindowsAdapterSnapshot $Context $Launch
    if(-not $check -or $check.inFlight){return $false}
    $idle=& $Context.Host.Idle $Context.Root
    if($idle -isnot [bool] -or -not $idle){return $false}
    $stop=[ordered]@{schema=1;nonce=$Launch.nonce;buildVersion=$Launch.buildVersion;agentSha256=$Launch.agentSha256;
                     pid=$Launch.pid;processStartedUtcTicks=$Launch.processStartedUtcTicks;
                     requestId=(New-CafeWindowsAdapterNonce);requestedUtcTicks=[datetime]::UtcNow.Ticks}
    $path=Join-Path (Get-CafeWindowsAdapterRuntime $Context) ('agent-stop.'+$Launch.nonce+'.json')
    $witness=$null
    try{
        if($Context.Host.ContainsKey('OpenExitWitness')){
            $witness=& $Context.Host.OpenExitWitness $live
            if(-not $witness -or $witness.Process.HasExited){return $false}
        }
        Write-CafeWindowsAdapterJson $path $stop
        $finished=if($witness){$witness.Process.WaitForExit(12000)}else{& $Context.Host.Wait $live 12000}
        if($finished -isnot [bool] -or -not $finished){return $false}
    }finally{if($witness){$witness.Process.Dispose()}}
    # Don't trust a provider's successful wait until the exact process is gone.
    if(Find-CafeWindowsAdapterOwnedProcess $Context $Launch){return $false}
    $ack=Read-CafeWindowsAdapterJson ($path+'.ack')
    if(-not (Test-CafeWindowsAdapterFields $ack @('schema','nonce','buildVersion','agentSha256','pid','processStartedUtcTicks','requestId','requestedUtcTicks','acknowledgedUtcTicks'))){return $false}
    foreach($field in $stop.Keys){if($ack.$field -cne $stop[$field]){return $false}}
    if(-not (Test-CafeWindowsAdapterInteger $ack.acknowledgedUtcTicks $stop.requestedUtcTicks ([datetime]::UtcNow.Ticks))){return $false}
    # Only this lifecycle instance may reuse its own accepted stop during a
    # verified rollback. A later scheduled process never infers ownership.
    $Context.AcknowledgedExit=$Launch
    return $true
}
function Start-CafeWindowsAdapterCandidate($Context,$target,[string]$runtime,[long]$RequestUtcTicks,[string]$nonce) {
    if(-not $nonce){$nonce=New-CafeWindowsAdapterNonce}
    if($nonce -cnotmatch '\A[a-f0-9]{64}\z'){return}
    $arguments=Get-CafeWindowsAdapterBootstrap $Context.Root $target.Version $target.AgentSha256 $nonce
    # The holder of the trusted activity fence is the only lifecycle caller.
    $plan=[pscustomobject]@{Exe=$Context.Exe;Arguments=$arguments;WorkingDirectory=$Context.Root;
                           Nonce=$nonce;Version=$target.Version;AgentSha256=$target.AgentSha256}
    # Drop recovery authority before a potentially ambiguous process start.
    # A normal no-ticket result is the native adapter's explicit no-process
    # outcome; only that can restore the same-run stop acknowledgment.
    $ownedStop=$Context.AcknowledgedExit
    $Context.AcknowledgedExit=$null
    $started=& $Context.Host.Start $plan
    if($null -eq $started){$Context.AcknowledgedExit=$ownedStop;return}
    $processId=Get-CafeWindowsAdapterProperty $started 'ProcessId'
    $startedTicks=Get-CafeWindowsAdapterProperty $started 'ProcessStartedUtcTicks'
    if(-not (Test-CafeWindowsAdapterInteger $processId 1 ([int]::MaxValue)) -or
       -not (Test-CafeWindowsAdapterInteger $startedTicks $RequestUtcTicks ([datetime]::UtcNow.Ticks))){return}
    $launch=[pscustomobject][ordered]@{
        schema=1;nonce=$nonce;buildVersion=$target.Version;agentSha256=$target.AgentSha256
        pid=$processId;processStartedUtcTicks=$startedTicks
    }
    if(-not (Find-CafeWindowsAdapterOwnedProcess $Context $launch)){return}
    Write-CafeWindowsAdapterJson (Join-Path $runtime 'agent-launch.json') $launch
    $Context.AcknowledgedExit=$null
    return [pscustomobject]@{ProcessId=$processId;ProcessStartedUtcTicks=$startedTicks}
}
function Restart-CafeWindowsAdapterExpected($Context,$Requested,[long]$RequestUtcTicks) {
    try{
        $now=[datetime]::UtcNow.Ticks
        if($RequestUtcTicks -gt $now -or $RequestUtcTicks -lt ($now-[TimeSpan]::FromSeconds(30).Ticks)){return}
        if(-not (Test-CafeWindowsAdapterIdle $Context $Context.Root)){return}
        $target=Get-CafeWindowsAdapterVerifiedCandidate $Context $Requested
        $runtime=Get-CafeWindowsAdapterRuntime $Context -Create
        $prior=Read-CafeWindowsAdapterLaunch $Context
        if($prior){
            $process=Find-CafeWindowsAdapterOwnedProcess $Context $prior
            if($process){
                if(-not (Stop-CafeWindowsAdapterGracefully $Context $prior $process)){return}
            }elseif(-not (Test-CafeWindowsAdapterAcknowledgedExit $Context $prior)){return}
        }elseif(-not $Context.AllowColdStart){return}
        $idle=& $Context.Host.Idle $Context.Root
        if($idle -isnot [bool] -or -not $idle -or -not (Test-CafeWindowsAdapterEnabled $Context $Context.Root)){return}
        $target=Get-CafeWindowsAdapterVerifiedCandidate $Context $Requested
        return (Start-CafeWindowsAdapterCandidate $Context $target $runtime $RequestUtcTicks)
    }catch{return}
}
function Read-CafeWindowsAdapterHealth($Context,$Release) {
    try{
        $target=Get-CafeWindowsAdapterVerifiedCandidate $Context $Release
        $launch=Read-CafeWindowsAdapterLaunch $Context
        if(-not $launch -or $launch.buildVersion -cne $Release.Version -or $launch.agentSha256 -cne $target.AgentSha256 -or
           -not (Find-CafeWindowsAdapterOwnedProcess $Context $launch)){return}
        $snapshot=Read-CafeWindowsAdapterSnapshot $Context $launch
        if(-not $snapshot -or -not $snapshot.connected -or -not $snapshot.lastSuccessfulPollUtcTicks -or
           ([datetime]::UtcNow.Ticks-$snapshot.lastSuccessfulPollUtcTicks) -gt [TimeSpan]::FromSeconds(30).Ticks){return}
        $selected=Get-CafeManagedCurrent -Root $Context.Root
        if($selected.Status -cne 'Active' -or $selected.Version -cne $target.Version -or
           (-not $selected.Confirmed -and ($snapshot.ready -or $snapshot.inFlight))){return}
        return [pscustomobject]@{BuildVersion=$snapshot.buildVersion;AgentSha256=$snapshot.agentSha256;
            ProcessId=$snapshot.pid;ProcessStartedUtcTicks=$snapshot.processStartedUtcTicks;
            LastSuccessfulPollUtcTicks=$snapshot.lastSuccessfulPollUtcTicks;Connected=$true}
    }catch{return}
}
function New-CafeWindowsLifecycleContext {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[switch]$AllowColdStart,[scriptblock]$InteractiveIdleCheck,[hashtable]$FixtureHost)
    $Root=Get-CafeWindowsAdapterRoot $Root
    # A fixture never receives a default/native process provider inadvertently.
    if($PSBoundParameters.ContainsKey('FixtureHost')){
        foreach($name in @('Enabled','Idle','Find','Start','Wait')){
            if($FixtureHost[$name] -isnot [scriptblock]){throw ('Missing fixture host adapter: '+$name)}
        }
        $hostAPI=$FixtureHost
        $sessionId=91
        $ownerSid='S-1-5-21-111-222-333-1001'
    }else{
        $expected=Join-Path $env:LOCALAPPDATA 'CafeLauncher\Managed'
        if([IO.Path]::GetFullPath($expected) -ine $Root -or -not [Environment]::UserInteractive){throw 'Managed Cafe requires its per-user interactive store.'}
        $self=[Diagnostics.Process]::GetCurrentProcess()
        try{$sessionId=$self.SessionId}finally{$self.Dispose()}
        if($sessionId -eq 0){throw 'Managed Cafe requires the signed-in desktop.'}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{$ownerSid=$identity.User.Value}finally{$identity.Dispose()}
        if(-not $InteractiveIdleCheck){throw 'Managed Cafe requires the local bootstrap interactive-idle policy.'}
        $windowsModule=$ExecutionContext.SessionState.Module
        $nativeIdle={
            param($Store)
            $eligible=& $InteractiveIdleCheck $Store
            if($eligible -isnot [bool] -or -not $eligible){return $false}
            return (& $windowsModule {Test-CafeManagedCS2Idle})
        }.GetNewClosure()
        $hostAPI=@{
            Enabled={
                param($Store)
                if(-not (Test-CafeManagedMigrationEnabled -Root $Store)){return $false}
                $settings=Join-Path $env:LOCALAPPDATA 'CafeLauncher\DeviceSettings.json'
                $paired=Join-Path $env:LOCALAPPDATA 'CafeLauncher\HomeRemote\Device.json'
                $revoked=Join-Path ([IO.Path]::GetDirectoryName($paired)) 'UnpairPending'
                if(Test-CafeWindowsAdapterFile $revoked){return $false}
                $record=Read-CafeWindowsAdapterJson $settings
                return [bool]($record -and (Get-CafeWindowsAdapterProperty $record 'Environment') -ceq 'HomePC' -and (Test-CafeWindowsAdapterFile $paired))
            }
            Idle=$nativeIdle
            InitialGate={param($sid) & $windowsModule {param($s) Test-CafeInitialOwnerAgentGates $s} $sid}.GetNewClosure()
            Find={param($ProcessId) Find-CafeWindowsAgentProcess $ProcessId}
            Start={param($Plan) Start-CafeWindowsAgentProcess $Plan}
            OpenExitWitness={param($Tracked) Open-CafeWindowsAgentExitWitness $Tracked}
        }
    }
    $exe=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::System)) 'WindowsPowerShell\v1.0\powershell.exe'
    return @{Root=$Root;Host=$hostAPI;SessionId=$sessionId;OwnerSid=$ownerSid;Exe=$exe;AllowColdStart=$AllowColdStart.IsPresent;AcknowledgedExit=$null}
}
function New-CafeManagedWindowsLifecycle {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[switch]$AllowColdStart,[scriptblock]$InteractiveIdleCheck,[hashtable]$FixtureHost)
    $state=New-CafeWindowsLifecycleContext @PSBoundParameters
    $module=$ExecutionContext.SessionState.Module
    return @{
        IsEnabled={
            param($store)
            & $module {param($context,$requested) Test-CafeWindowsAdapterEnabled $context $requested} $state $store
        }.GetNewClosure()
        IsIdle={
            param($store)
            & $module {param($context,$requested) Test-CafeWindowsAdapterIdle $context $requested} $state $store
        }.GetNewClosure()
        RestartExpected={
            param($release,$requestTicks)
            & $module {param($context,$candidate,$at) Restart-CafeWindowsAdapterExpected $context $candidate $at} $state $release $requestTicks
        }.GetNewClosure()
        ReadHealth={
            param($release)
            & $module {param($context,$candidate) Read-CafeWindowsAdapterHealth $context $candidate} $state $release
        }.GetNewClosure()
    }
}

function Test-CafeSignInAuthority($Context,[string]$OwnerSid,[string]$PublisherPin) {
    if($Context.OwnerSid -cne $OwnerSid -or -not (Test-CafeWindowsAdapterEnabled $Context $Context.Root)){return $false}
    $key=Join-Path $Context.Root 'publisher-key.xml'
    if(-not (Test-CafeWindowsAdapterFile $key) -or ([IO.FileInfo]::new($key)).Length -gt 8192){return $false}
    return ((Get-FileHash -LiteralPath $key -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $PublisherPin)
}
function Invoke-CafeSignInOnce($Context,[string]$OwnerSid,[string]$LogonSid,[long]$BootUtcTicks,[string]$PublisherPin) {
    $lease=$null
    try{
        if($LogonSid -cnotmatch '\AS-1-5-5-[0-9]+-[0-9]+\z' -or
           $BootUtcTicks -le 0 -or $BootUtcTicks -gt [DateTime]::UtcNow.Ticks -or
           -not (Test-CafeSignInAuthority $Context $OwnerSid $PublisherPin)){return 'NotEligible'}
        $lease=Enter-CafeManagedActivityFence -Root $Context.Root
        if(-not $lease){return 'Busy'}
        if(-not (Test-CafeSignInAuthority $Context $OwnerSid $PublisherPin)){return 'NotEligible'}
        $idle=& $Context.Host.Idle $Context.Root
        if($idle -isnot [bool] -or -not $idle){return 'DeferredBusy'}
        $release=Get-CafeManagedCurrent -Root $Context.Root
        if($release.Status -cne 'Active' -or -not $release.Confirmed){return 'RecoveryRequired'}
        $target=Get-CafeWindowsAdapterVerifiedCandidate $Context $release
        $runtime=Get-CafeWindowsAdapterRuntime $Context -Create
        $origin=Join-Path $runtime 'sign-in-origin.json'
        $receipt=Join-Path $runtime ('sign-in.'+$BootUtcTicks+'.'+$LogonSid+'.json')
        $prior=Read-CafeWindowsAdapterLaunch $Context
        if(-not (Test-CafeWindowsAdapterFile $origin)){
            # Enrollment in the present login never starts or reopens the tray.
            # Later startup needs a distinct Windows logon and explicit origin.
            Write-CafeWindowsAdapterJson $origin ([ordered]@{schema=1;ownerSid=$OwnerSid;publisherPin=$PublisherPin;logonSid=$LogonSid;bootUtcTicks=$BootUtcTicks}) -CreateOnly
            return 'BaselineRecorded'
        }
        $before=Read-CafeWindowsAdapterJson $origin
        if(-not (Test-CafeWindowsAdapterFields $before @('schema','ownerSid','publisherPin','logonSid','bootUtcTicks')) -or
           $before.schema -ne 1 -or $before.ownerSid -cne $OwnerSid -or $before.publisherPin -cne $PublisherPin -or
           -not (Test-CafeWindowsAdapterInteger $before.bootUtcTicks 1 ([DateTime]::UtcNow.Ticks)) -or
           $before.logonSid -cnotmatch '\AS-1-5-5-[0-9]+-[0-9]+\z'){return 'RecoveryRequired'}
        if(($before.logonSid -ceq $LogonSid -and $before.bootUtcTicks -eq $BootUtcTicks) -or (Test-CafeWindowsAdapterFile $receipt)){return 'AlreadyHandled'}

        # A missing/foreign descriptor alone does not authorize maintenance.
        # This separate sign-in path has a distinct live token and a one-shot
        # receipt. Before start, reject an existing or unreadable tracked PID.
        if($prior -and (Find-CafeWindowsAdapterOwnedProcess $Context $prior)){
            Write-CafeWindowsAdapterJson $receipt ([ordered]@{schema=1;logonSid=$LogonSid;bootUtcTicks=$BootUtcTicks}) -CreateOnly
            return 'AlreadyRunning'
        }
        if(-not (Test-CafeSignInAuthority $Context $OwnerSid $PublisherPin)){return 'NotEligible'}
        $again=& $Context.Host.Idle $Context.Root
        if($again -isnot [bool] -or -not $again){return 'DeferredBusy'}
        $target=Get-CafeWindowsAdapterVerifiedCandidate $Context $release
        if($prior -and (Find-CafeWindowsAdapterOwnedProcess $Context $prior)){
            Write-CafeWindowsAdapterJson $receipt ([ordered]@{schema=1;logonSid=$LogonSid;bootUtcTicks=$BootUtcTicks}) -CreateOnly
            return 'AlreadyRunning'
        }
        # Consume before touching the process: even uncertain creation must not
        # cause a second automatic start in this sign-in, including after Quit.
        $requestTicks=[DateTime]::UtcNow.Ticks
        $nonce=New-CafeWindowsAdapterNonce
        $request=[ordered]@{
            schema=2;ownerSid=$OwnerSid;logonSid=$LogonSid;bootUtcTicks=$BootUtcTicks;sessionId=$Context.SessionId
            nonce=$nonce;version=$target.Version;agentSha256=$target.AgentSha256;requestedUtcTicks=$requestTicks
        }
        Write-CafeWindowsAdapterJson $receipt $request -CreateOnly
        $saved=Read-CafeWindowsAdapterJson $receipt
        if(-not (Test-CafeWindowsAdapterFields $saved @($request.Keys))){return 'LaunchUnconfirmed'}
        foreach($key in $request.Keys){if($saved.$key -cne $request[$key]){return 'LaunchUnconfirmed'}}
        $ticket=Start-CafeWindowsAdapterCandidate $Context $target $runtime $requestTicks $nonce
        if($ticket){return 'LaunchRequested'}
        return 'LaunchUnconfirmed'
    }catch{return 'RecoveryRequired'}
    finally{if($lease){$lease.Dispose()}}
}
function Read-CafeSignInCheckInAtRoot($Context,[string]$OwnerSid,[string]$LogonSid,[long]$BootUtcTicks,[string]$PublisherPin) {
    # A consumed start request is not a success receipt. Correlate the
    # exact nonce with the signed current pair and a live fresh poll.
    # Read-only: must never open, resume, stop, or retry an agent.
    try{
        $now=[DateTime]::UtcNow.Ticks
        if($LogonSid -cnotmatch '\AS-1-5-5-[0-9]+-[0-9]+\z' -or $BootUtcTicks -le 0 -or $BootUtcTicks -gt $now -or
           -not (Test-CafeSignInAuthority $Context $OwnerSid $PublisherPin)){return 'Unverified'}
        $runtime=Get-CafeWindowsAdapterRuntime $Context
        if(!$runtime){return 'Unverified'}
        $origin=Read-CafeWindowsAdapterJson (Join-Path $runtime 'sign-in-origin.json')
        if(-not (Test-CafeWindowsAdapterFields $origin @('schema','ownerSid','publisherPin','logonSid','bootUtcTicks')) -or
           -not (Test-CafeWindowsAdapterInteger $origin.schema 1 1) -or $origin.ownerSid -cne $OwnerSid -or
           $origin.publisherPin -cne $PublisherPin -or $origin.logonSid -cnotmatch '\AS-1-5-5-[0-9]+-[0-9]+\z' -or
           -not (Test-CafeWindowsAdapterInteger $origin.bootUtcTicks 1 $BootUtcTicks) -or
           ($origin.logonSid -ceq $LogonSid -and $origin.bootUtcTicks -eq $BootUtcTicks)){return 'Unverified'}
        $request=Read-CafeWindowsAdapterJson (Join-Path $runtime ('sign-in.'+$BootUtcTicks+'.'+$LogonSid+'.json'))
        if(-not (Test-CafeWindowsAdapterFields $request @('schema','ownerSid','logonSid','bootUtcTicks','sessionId','nonce','version','agentSha256','requestedUtcTicks')) -or
           -not (Test-CafeWindowsAdapterInteger $request.schema 2 2) -or $request.ownerSid -cne $OwnerSid -or
           $request.logonSid -cne $LogonSid -or -not (Test-CafeWindowsAdapterInteger $request.bootUtcTicks $BootUtcTicks $BootUtcTicks) -or
           -not (Test-CafeWindowsAdapterInteger $request.sessionId $Context.SessionId $Context.SessionId) -or
           $request.nonce -isnot [string] -or $request.nonce -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not (Test-CafeWindowsAdapterVersion $request.version) -or $request.agentSha256 -isnot [string] -or
           $request.agentSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or
           -not (Test-CafeWindowsAdapterInteger $request.requestedUtcTicks $BootUtcTicks $now)){return 'Unverified'}
        $release=Get-CafeManagedCurrent -Root $Context.Root
        if($release.Status -cne 'Active' -or -not $release.Confirmed -or $release.Version -cne $request.version){return 'Unverified'}
        $verified=Get-CafeWindowsAdapterVerifiedCandidate $Context $release
        if($verified.AgentSha256 -cne $request.agentSha256){return 'Unverified'}
        $launch=Read-CafeWindowsAdapterLaunch $Context
        if(!$launch){return 'AwaitingCheckIn'}
        if($launch.nonce -cne $request.nonce -or $launch.buildVersion -cne $request.version -or
           $launch.agentSha256 -cne $request.agentSha256 -or $launch.processStartedUtcTicks -lt $request.requestedUtcTicks){return 'Unverified'}
        $health=Read-CafeWindowsAdapterHealth $Context $release
        if(!$health){return 'AwaitingCheckIn'}
        if($health.ProcessId -ne $launch.pid -or $health.ProcessStartedUtcTicks -ne $launch.processStartedUtcTicks -or
           $health.LastSuccessfulPollUtcTicks -lt $request.requestedUtcTicks -or $health.AgentSha256 -cne $request.agentSha256){return 'Unverified'}
        $again=Read-CafeWindowsAdapterLaunch $Context
        if(!$again -or $again.nonce -cne $launch.nonce -or $again.pid -ne $launch.pid -or
           $again.processStartedUtcTicks -ne $launch.processStartedUtcTicks -or
           $again.agentSha256 -cne $launch.agentSha256 -or $again.buildVersion -cne $launch.buildVersion -or
           -not (Test-CafeSignInAuthority $Context $OwnerSid $PublisherPin)){return 'Unverified'}
        return 'ExactAgentCheckedIn'
    }catch{return 'Unverified'}
}
function Start-CafeManagedHomeAgentAtSignIn {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][scriptblock]$InteractiveIdleCheck
    )
    # Invoke only from the separately authenticated local sign-in controller,
    # never from a maintenance schedule or the dashboard job worker.
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'NotEligible'}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){return 'NotEligible'}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{
            if($identity.User.Value -cne $OwnerSid -or [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'NotEligible'}
            $sessions=@($identity.Groups | ForEach-Object{$_.Value} | Where-Object {$_ -cmatch '\AS-1-5-5-[0-9]+-[0-9]+\z'})
            if($sessions.Count -ne 1){return 'NotEligible'}
        }finally{$identity.Dispose()}
        $root=Join-Path $local 'CafeLauncher\Managed'
        $policy=$InteractiveIdleCheck
        $check={
            param($store)
            try{$null=[IO.File]::GetAttributes((Join-Path $local 'CafeLauncher\HomeRemote\UnpairPending'));return $false}
            catch [IO.FileNotFoundException]{}
            return (& $policy $store)
        }.GetNewClosure()
        $context=New-CafeWindowsLifecycleContext -Root $root -InteractiveIdleCheck $check
        $os=Get-CimInstance -ClassName Win32_OperatingSystem -Property LastBootUpTime -OperationTimeoutSec 2 -ErrorAction Stop
        if(-not $os -or $os.LastBootUpTime -isnot [DateTime]){return 'NotEligible'}
        return (Invoke-CafeSignInOnce $context $OwnerSid $sessions[0] $os.LastBootUpTime.ToUniversalTime().Ticks $IndependentPublisherPin)
    }catch{return 'RecoveryRequired'}
}


# This adapter is for an authenticated first-install controller only. Its local
# eligibility callback must account for the existing agent, not just CS2.
function Test-CafeInitialCandidateFence($Context,[IO.FileStream]$Fence) {
    try{
        $expected=Join-Path $Context.Root 'activity.lock'
        if(-not $Fence -or $Fence.SafeFileHandle.IsClosed -or -not $Fence.CanWrite -or
            $Fence.Name -ine $expected -or -not (Test-CafeWindowsAdapterFile $expected)){return $false}
        # An exclusive lease must prevent another open; a shared handle cannot
        # authorize a first activation.
        try{$probe=[IO.FileStream]::new($expected,'Open','Read','ReadWrite');$probe.Dispose();return $false}
        catch [IO.IOException]{return (($PSItem.Exception.HResult -band 65535) -eq 32)}
    }catch{return $false}
}
function Test-CafeInitialCandidateAuthority($Context,[IO.FileStream]$Fence,[string]$PublisherPin) {
    if(-not (Test-CafeInitialCandidateFence $Context $Fence)){return $false}
    $marker=Join-Path $Context.Root 'migration.json'
    try{$null=[IO.File]::GetAttributes($marker);return $false}
    catch [IO.FileNotFoundException]{}
    $key=Join-Path $Context.Root 'publisher-key.xml'
    if(-not (Test-CafeWindowsAdapterFile $key) -or ([IO.FileInfo]::new($key)).Length -gt 8192 -or
        (Get-FileHash -LiteralPath $key -Algorithm SHA256).Hash.ToLowerInvariant() -cne $PublisherPin){return $false}
    $idle=& $Context.Host.Idle $Context.Root
    return ($idle -is [bool] -and $idle)
}
function Test-CafeInitialAgentGateAvailable([string]$Name,[string]$ExpectedOwner){
    $mutex=$null
    $held=$false
    try{
        try{$mutex=[Threading.Mutex]::OpenExisting($Name)}
        catch [Threading.WaitHandleCannotBeOpenedException]{
            # Reopen or create a temporary gate. Windows rejects a collision
            # with another object type; access denial never means idle.
            $created=$false
            if($ExpectedOwner){
                $sid=[Security.Principal.SecurityIdentifier]::new($ExpectedOwner)
                $acl=[Security.AccessControl.MutexSecurity]::new()
                $acl.SetOwner($sid)
                $acl.SetAccessRuleProtection($true,$false)
                $acl.AddAccessRule([Security.AccessControl.MutexAccessRule]::new($sid,
                    [Security.AccessControl.MutexRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow))
                $mutex=[Threading.Mutex]::new($false,$Name,[ref]$created,$acl)
            }else{$mutex=[Threading.Mutex]::new($false,$Name,[ref]$created)}
        }
        if($ExpectedOwner -and $mutex.GetAccessControl().GetOwner([Security.Principal.SecurityIdentifier]).Value -cne $ExpectedOwner){return $false}
        try{$held=$mutex.WaitOne(0)}
        catch [Threading.AbandonedMutexException]{$held=$true;return $false}
        return [bool]$held
    }catch{return $false}
    finally{if($mutex){try{if($held){$mutex.ReleaseMutex()}}finally{$mutex.Dispose()}}}
}
function Test-CafeInitialOwnerAgentGates([string]$OwnerSid){
    if($OwnerSid -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z'){return $false}
    return ((Test-CafeInitialAgentGateAvailable ('Global\CafeHomeRemoteAgentV1-'+$OwnerSid) $OwnerSid) -and
            (Test-CafeInitialAgentGateAvailable ('Local\CafeHomeRemote-'+$OwnerSid) ''))
}

function Start-CafeInitialCandidate($Context,$State,[IO.FileStream]$Fence,[string]$PublisherPin,$Candidate) {
    try{
        if($State.Attempted -or -not (Test-CafeInitialCandidateAuthority $Context $Fence $PublisherPin) -or
            $Candidate.Nonce -cnotmatch '\A[a-f0-9]{32}\z'){return}
        $current=Get-CafeManagedCurrent -Root $Context.Root
        if($current.Status -cne 'Active' -or $current.Confirmed){return}
        $target=Get-CafeWindowsAdapterVerifiedCandidate $Context $Candidate
        if($target.AgentSha256 -cne $Candidate.AgentSha256){return}
        $runtime=Get-CafeWindowsAdapterRuntime $Context -Create
        try{$null=[IO.File]::GetAttributes((Join-Path $runtime 'agent-launch.json'));return}
        catch [IO.FileNotFoundException]{}
        if(-not (Test-CafeInitialCandidateAuthority $Context $Fence $PublisherPin)){return}
        if($Context.Host.InitialGate -isnot [scriptblock]){return}
        $gate=& $Context.Host.InitialGate $Context.OwnerSid
        if($gate -isnot [bool] -or -not $gate){return}
        $State.Attempted=$true
        $State.ControllerNonce=$Candidate.Nonce
        $State.Nonce=New-CafeWindowsAdapterNonce
        $ticket=Start-CafeWindowsAdapterCandidate $Context $target $runtime ([DateTime]::UtcNow.Ticks) $State.Nonce
        if(-not $ticket){return}
        $State.Identity=('{0}-{1}' -f $ticket.ProcessId,$ticket.ProcessStartedUtcTicks)
        return $State.Identity
    }catch{return}
}
function Read-CafeInitialCandidate($Context,$State,[IO.FileStream]$Fence,[string]$PublisherPin,$Candidate,[string]$Identity) {
    try{
        if(-not $State.Identity -or $Identity -cne $State.Identity -or $Candidate.Nonce -cne $State.ControllerNonce -or
            -not (Test-CafeInitialCandidateAuthority $Context $Fence $PublisherPin)){return}
        $target=Get-CafeWindowsAdapterVerifiedCandidate $Context $Candidate
        $launch=Read-CafeWindowsAdapterLaunch $Context
        if(-not $launch -or $launch.nonce -cne $State.Nonce -or
            ('{0}-{1}' -f $launch.pid,$launch.processStartedUtcTicks) -cne $Identity -or
            $launch.buildVersion -cne $target.Version -or $launch.agentSha256 -cne $target.AgentSha256 -or
            -not (Find-CafeWindowsAdapterOwnedProcess $Context $launch)){return}
        $snapshot=Read-CafeWindowsAdapterSnapshot $Context $launch
        if(-not $snapshot -or -not $snapshot.connected -or $snapshot.ready -or $snapshot.inFlight -or
            $snapshot.lastSuccessfulPollUtcTicks -eq 0 -or
            ([DateTime]::UtcNow.Ticks-$snapshot.lastSuccessfulPollUtcTicks) -gt [TimeSpan]::FromSeconds(15).Ticks){return}
        return @{ProcessIdentity=$Identity;Version=$target.Version;AgentSha256=$target.AgentSha256;Nonce=$State.ControllerNonce;CheckedIn=$true}
    }catch{return}
}
function Write-CafeCleanSignInOrigin($Context,[IO.FileStream]$Fence,[string]$PublisherPin,[string]$LogonSid,[long]$BootUtcTicks){
    if(-not (Test-CafeInitialCandidateAuthority $Context $Fence $PublisherPin) -or
       $LogonSid -cnotmatch '\AS-1-5-5-[0-9]+-[0-9]+\z' -or
       $BootUtcTicks -le 0 -or $BootUtcTicks -gt [DateTime]::UtcNow.Ticks){return $false}
    $runtime=Get-CafeWindowsAdapterRuntime $Context
    if(-not $runtime){return $false}
    $current=Get-CafeManagedCurrent -Root $Context.Root
    if($current.Status -cne 'Active' -or -not $current.Confirmed){return $false}
    $origin=Join-Path $runtime 'sign-in-origin.json'
    try{
        Write-CafeWindowsAdapterJson $origin ([ordered]@{
            schema=1;ownerSid=$Context.OwnerSid;publisherPin=$PublisherPin;logonSid=$LogonSid;bootUtcTicks=$BootUtcTicks
        }) -CreateOnly
        $actual=Read-CafeWindowsAdapterJson $origin
        return ($actual.ownerSid -ceq $Context.OwnerSid -and $actual.publisherPin -ceq $PublisherPin -and
            $actual.logonSid -ceq $LogonSid -and $actual.bootUtcTicks -eq $BootUtcTicks)
    }catch{return $false}
}
function Test-CafeRetainedFirstCheckIn($Context,$Receipt,[long]$NowUtcTicks){
    try{
        if(!$Receipt -or $Receipt.ownerSid -cne $Context.OwnerSid -or
           -not (Test-CafeWindowsAdapterInteger $Receipt.observedUtcTicks ($NowUtcTicks-[TimeSpan]::FromMinutes(5).Ticks) $NowUtcTicks)){return $false}
        $selected=Get-CafeManagedCurrent -Root $Context.Root
        if($selected.Status -cne 'Active' -or -not $selected.Confirmed -or $selected.Version -cne $Receipt.version){return $false}
        $target=Get-CafeWindowsAdapterVerifiedCandidate $Context $selected
        if($target.AgentSha256 -cne $Receipt.agentSha256){return $false}
        $launch=Read-CafeWindowsAdapterLaunch $Context
        if(!$launch -or ('{0}-{1}' -f $launch.pid,$launch.processStartedUtcTicks) -cne $Receipt.processIdentity -or
           $launch.agentSha256 -cne $target.AgentSha256 -or $launch.buildVersion -cne $target.Version -or
           -not (Find-CafeWindowsAdapterOwnedProcess $Context $launch)){return $false}
        $check=Read-CafeWindowsAdapterSnapshot $Context $launch
        return [bool]($check -and $check.connected -and -not $check.ready -and -not $check.inFlight -and
            $check.lastSuccessfulPollUtcTicks -ge $Receipt.observedUtcTicks -and
            ($NowUtcTicks-$check.lastSuccessfulPollUtcTicks) -le [TimeSpan]::FromSeconds(15).Ticks)
    }catch{return $false}
}

function Stop-CafeInitialCandidate($Context,$State,[IO.FileStream]$Fence,[string]$PublisherPin) {
    try{
        if(-not $State.Attempted){return $true}
        if(-not (Test-CafeInitialCandidateAuthority $Context $Fence $PublisherPin)){return $false}
        $launch=Read-CafeWindowsAdapterLaunch $Context
        if(-not $launch -or $launch.nonce -cne $State.Nonce){return $false}
        $process=Find-CafeWindowsAdapterOwnedProcess $Context $launch
        if(-not $process){return $true}
        return (Stop-CafeWindowsAdapterGracefully $Context $launch $process)
    }catch{return $false}
}
function New-CafeManagedWindowsMigrationCandidate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][IO.FileStream]$ActivityFence,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
        [Parameter(Mandatory)][scriptblock]$InteractiveIdleCheck)
    $context=New-CafeWindowsLifecycleContext -Root $Root -InteractiveIdleCheck $InteractiveIdleCheck
    return (New-CafeInitialCandidateCallbacks $context $ActivityFence $IndependentPublisherPin)
}
function New-CafeInitialCandidateCallbacks($Context,[IO.FileStream]$Fence,[string]$Pin){
    $state=@{Attempted=$false;Nonce=$null;ControllerNonce=$null;Identity=$null}
    $module=$ExecutionContext.SessionState.Module
    return @{
        StartCandidate={param($candidate) & $module {param($c,$s,$f,$p,$x) Start-CafeInitialCandidate $c $s $f $p $x} $Context $state $Fence $Pin $candidate}.GetNewClosure()
        ReadCandidateHealth={param($candidate,$identity) & $module {param($c,$s,$f,$p,$x,$i) Read-CafeInitialCandidate $c $s $f $p $x $i} $Context $state $Fence $Pin $candidate $identity}.GetNewClosure()
        StopCandidate={& $module {param($c,$s,$f,$p) Stop-CafeInitialCandidate $c $s $f $p} $Context $state $Fence $Pin}.GetNewClosure()
    }
}
function Get-CafeManagedHomeSignInCheckIn {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin
    )
    # Do not accept process IDs, logon IDs, or paths from callers. This is
    # live corroboration for an authenticated controller, not task or
    # migration authority by itself.
    try{
        if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or -not [Environment]::UserInteractive){return 'Unverified'}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $env:LOCALAPPDATA -ine $local){return 'Unverified'}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{
            if($identity.IsSystem -or -not $identity.IsAuthenticated -or $identity.User.Value -cne $OwnerSid -or
               ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'Unverified'}
            $logons=@($identity.Groups | ForEach-Object {$_.Value} | Where-Object {$_ -cmatch '\AS-1-5-5-[0-9]+-[0-9]+\z'})
            if($logons.Count -ne 1){return 'Unverified'}
        }finally{$identity.Dispose()}
        $context=New-CafeWindowsLifecycleContext -Root (Join-Path $local 'CafeLauncher\Managed') -InteractiveIdleCheck {$false}
        $os=Get-CimInstance -ClassName Win32_OperatingSystem -Property LastBootUpTime -OperationTimeoutSec 2 -ErrorAction Stop
        if(!$os -or $os.LastBootUpTime -isnot [DateTime]){return 'Unverified'}
        return (Read-CafeSignInCheckInAtRoot $context $OwnerSid $logons[0] $os.LastBootUpTime.ToUniversalTime().Ticks $IndependentPublisherPin)
    }catch{return 'Unverified'}
}
Export-ModuleMember -Function New-CafeManagedWindowsLifecycle,Start-CafeManagedHomeAgentAtSignIn,Get-CafeManagedHomeSignInCheckIn,New-CafeManagedWindowsMigrationCandidate
