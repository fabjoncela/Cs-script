
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:deps=Join-Path $PSScriptRoot '../../home-remote/managed'
$script:core=Import-Module (Join-Path $script:deps 'CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:u=[Text.UTF8Encoding]::new($false,$true)

function Enter-CoreUpdateLock($r,$name) {
    $p=Join-Path $r $name
    try{if(([IO.File]::GetAttributes($p)) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)){throw 'Unsafe lock.'}}
    catch [IO.FileNotFoundException]{}
    return [IO.FileStream]::new($p,'OpenOrCreate','ReadWrite','None')
}
function Test-CoreUpdateApproval($r,$pin) {
    if($env:CAFE_LAUNCHER_TEST_MODE -ceq '1'){return $false}
    return (& $script:core {
        param($r,$pin)
        $null=Get-CafeManagedRoot $r
        $base=[IO.Path]::GetDirectoryName($r)
        $u=[Text.UTF8Encoding]::new($false,$true)
        if((Get-CafeManagedSHA (Read-CafeManagedBytes (Join-Path $r 'publisher-key.xml') 8192)) -cne $pin){return $false}
        if($u.GetString((Read-CafeManagedBytes (Join-Path $r 'shared-launch.json') 256)) -cne ('{"schema":1,"distribution":"InternetCafe","publisherKeySha256":"'+$pin+'"}')){return $false}
        foreach($path in @((Join-Path $r 'migration.json'),(Join-Path $base 'HomeRemote\Device.json'))){if(Test-CafeManagedExists $path){return $false}}
        $path=Join-Path $base 'DeviceSettings.json'
        if(Test-CafeManagedExists $path){
            $state=$u.GetString((Read-CafeManagedBytes $path 1MB)) | ConvertFrom-Json
            if($state.Environment -cne 'InternetCafe'){return $false}
        }
        return $true
    } $r $pin)
}
function Test-CoreUpdateProbe($r,$candidate,$stable) {
    # Run both real resolvers against a private synthetic profile, not against
    # the live locks or the live pointer. Do not execute the GUI or test body.
    $v=$candidate.Version
    $profile=Join-Path ([IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($r))) ('.cafe-probe-'+[guid]::NewGuid().ToString('N'))
    $store=Join-Path $profile 'CafeLauncher\Managed'
    $target=Join-Path $store ('versions\'+$v)
    $boot=Join-Path $store 'shared-bootstrap'
    $u=$script:u
    $saved=$env:LOCALAPPDATA
    $owned=[Collections.Generic.List[string]]::new()
    try{
        $data=& $script:core {
            param($r,$candidate,$stable,$u)
            $source=Join-Path $r ('versions\'+$candidate.Version)
            $bat=Read-CafeManagedBytes (Join-Path $source 'cafe.bat') 4MB
            if((Get-CafeManagedSHA $bat) -cne $candidate.LauncherSha256){throw 'Launcher changed.'}
            $lines=$u.GetString($bat) -split '\r\n'
            $i=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
            if($i -lt 1 -or $i -ge 32 -or $i -ge $lines.Count-1){throw 'Invalid BAT header.'}
            $match=[regex]::Matches(($lines[0..($i-1)] -join [Environment]::NewLine),"\x24pin='([a-f0-9]{64})'; \x24bootstrap=")
            if($match.Count -ne 1){throw 'Unknown entry generation.'}
            $errors=$null
            $null=[Management.Automation.Language.Parser]::ParseInput(($lines[($i+1)..($lines.Count-1)] -join [Environment]::NewLine),[ref]$null,[ref]$errors)
            if($errors.Count){throw 'Invalid signed payload syntax.'}
            $pins=@(@($stable,$match[0].Groups[1].Value) | Select-Object -Unique)
            $files=@{'publisher-key.xml'=(Read-CafeManagedBytes (Join-Path $r 'publisher-key.xml') 8192);
                'shared-launch.json'=(Read-CafeManagedBytes (Join-Path $r 'shared-launch.json') 256)}
            $slot='versions\'+$candidate.Version+'\'
            $files[$slot+'cafe.bat']=$bat
            $files[$slot+'manifest.json']=Read-CafeManagedBytes (Join-Path $source 'manifest.json') 8192
            $files[$slot+'manifest.sig']=Read-CafeManagedBytes (Join-Path $source 'manifest.sig') 512
            foreach($pin in $pins){
                $name='shared-bootstrap\'+$pin+'.ps1'
                $resolver=Read-CafeManagedBytes (Join-Path $r $name) 64KB
                if((Get-CafeManagedSHA $resolver) -cne $pin){throw 'Invalid resolver.'}
                $files[$name]=$resolver
                $corePin=[regex]::Matches($u.GetString($resolver),"(?m)^    \x24corePin='([a-f0-9]{64})'$")
                if($corePin.Count -ne 1){throw 'Unknown resolver dependency.'}
                $hash=$corePin[0].Groups[1].Value
                $name='shared-bootstrap\'+$hash+'.psm1'
                $dependency=Read-CafeManagedBytes (Join-Path $r $name) 128KB
                if((Get-CafeManagedSHA $dependency) -cne $hash){throw 'Invalid resolver dependency.'}
                $files[$name]=$dependency
            }
            return @{Pins=$pins;Files=$files}
        } $r $candidate $stable $u
        [void][IO.Directory]::CreateDirectory($target)
        [void][IO.Directory]::CreateDirectory($boot)
        foreach($leaf in $data.Files.Keys){$dest=Join-Path $store $leaf;[IO.File]::WriteAllBytes($dest,$data.Files[$leaf]);$owned.Add($dest)}
        & $script:core {param($p,$v) Write-CafeManagedPointer $p @{schema=1;version=$v;previous=$null;highWater=$v;confirmed=$true}} $store $v
        $owned.Add((Join-Path $store 'current.json'))
        $env:LOCALAPPDATA=$profile
        foreach($pin in $data.Pins){
            $pick=$null
            try{
                $code=$u.GetString($data.Files['shared-bootstrap\'+$pin+'.ps1'])
                $pick=& ([scriptblock]::Create($code)) -Root $store
                if(-not $pick -or $pick.Session -isnot [IO.FileStream] -or $pick.Path -ine (Join-Path $target 'cafe.bat')){return $false}
            }finally{if($pick -and $pick.Session -is [IO.FileStream]){$pick.Session.Dispose()}}
        }
        return $true
    }catch{return $false}
    finally{
        $env:LOCALAPPDATA=$saved
        foreach($leaf in @('activity.lock','desktop-session.lock')){$owned.Add((Join-Path $store $leaf))}
        foreach($leaf in $owned){try{[IO.File]::Delete($leaf)}catch{}}
        foreach($dir in @($boot,$target,(Join-Path $store 'versions'),$store,[IO.Path]::GetDirectoryName($store),$profile)){
            try{[IO.Directory]::Delete($dir,$false)}catch{}
        }
    }
}
function Invoke-CoreUpdateAtRoot($r,$pin,$resolver,[scriptblock]$idle,[scriptblock]$stage) {
    $activity=$null;$desk=$null;$version=$null;$failure='VerificationFailed'
    try{
        if(-not (Test-CoreUpdateApproval $r $pin)){return [pscustomobject]@{Status='NotApproved';Version=$null}}
        $current=& $script:core {param($r) Get-CafeManagedCurrent -Root $r -CoreOnly} $r
        $version=$current.Version
        if($current.Status -cne 'Active' -or -not $current.Confirmed){return [pscustomobject]@{Status='RepairRequired';Version=$version}}
        $staged=& $stage $r
        if($staged.Status -cnotin @('Staged','AlreadyStaged')){return [pscustomobject]@{Status=$staged.Status;Version=$version}}
        $failure='DeferredBusy'
        $activity=Enter-CoreUpdateLock $r 'activity.lock'
        $desk=Enter-CoreUpdateLock $r 'desktop-session.lock'
        $failure='VerificationFailed'
        $probe=(Get-Item Function:Test-CoreUpdateProbe).ScriptBlock
        $approve=(Get-Item Function:Test-CoreUpdateApproval).ScriptBlock
        $result=& $script:core {
            param($r,$old,$new,$pin,$resolver,$idle,$probe,$approve)
            $lock=Enter-CafeManagedLock $r
            $key=$null
            try{
                $p=Read-CafeManagedPointer $r
                if(-not $p -or -not $p.confirmed -or $p.version -cne $old){return 'SelectionChanged'}
                if((Get-CafeManagedVersion $new) -le (Get-CafeManagedVersion $p.highWater)){return 'DowngradeRejected'}
                if((Test-CafeManagedExists (Join-Path $r 'desktop-handoff-in-doubt.json')) -or -not (Test-CafeManagedIdle $idle)){return 'DeferredBusy'}
                if(-not (& $approve $r $pin)){return 'NotApproved'}
                $key=Get-CafeManagedPublicKey $r
                $null=Get-CafeManagedVerifiedRelease $r $old $key -CoreOnly
                $candidate=Get-CafeManagedVerifiedRelease $r $new $key -CoreOnly
                if(-not (& $probe $r $candidate $resolver)){return 'ProbeRejected'}
                if(-not (& $approve $r $pin) -or -not (Test-CafeManagedIdle $idle)){return 'DeferredBusy'}
                $final=Get-CafeManagedVerifiedRelease $r $new $key -CoreOnly
                if($final.LauncherSha256 -cne $candidate.LauncherSha256 -or $final.PackageSHA -cne $candidate.PackageSHA){return 'VerificationFailed'}
                Write-CafeManagedPointer $r @{schema=1;version=$new;previous=$old;highWater=$new;confirmed=$true}
                return 'Updated'
            }finally{if($key){$key.Dispose()};$lock.Dispose()}
        } $r $version $staged.Version $pin $resolver $idle $probe $approve
        if($result -ceq 'Updated'){$version=$staged.Version}
        return [pscustomobject]@{Status=$result;Version=$version}
    }catch{return [pscustomobject]@{Status=$failure;Version=$version}}
    finally{if($desk){$desk.Dispose()};if($activity){$activity.Dispose()}}
}
function Invoke-CafeManagedCoreOnlyUpdate {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentPublisherPin,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$StableResolverPin)
    if(-not [Environment]::UserInteractive){return [pscustomobject]@{Status='NotApproved';Version=$null}}
    $self=[Diagnostics.Process]::GetCurrentProcess()
    try{if($self.SessionId -eq 0){return [pscustomobject]@{Status='NotApproved';Version=$null}}}finally{$self.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){return [pscustomobject]@{Status='NotApproved';Version=$null}}
    # Run once in an authenticated, dedicated per-user controller process.
    Invoke-CoreUpdateAtRoot (Join-Path $local 'CafeLauncher\Managed') $IndependentPublisherPin $StableResolverPin {
        -not @(Get-Process -Name cs2 -ErrorAction SilentlyContinue).Count
    } {
        param($r)
        $feed=Import-Module (Join-Path $script:deps 'CafeManagedGitHub.psm1') -PassThru -DisableNameChecking
        & $feed {param($path) Invoke-CafeManagedGitHubStage -Root $path -CoreOnly} $r
    }
}
Export-ModuleMember -Function Invoke-CafeManagedCoreOnlyUpdate
