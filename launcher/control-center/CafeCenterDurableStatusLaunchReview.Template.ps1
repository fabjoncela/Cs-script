# Distinct Home-only status route. Only an independently attested managed
# payload and a code-bound reviewed holder policy can enable this entry.
function Get-CafeCenterDurableLaunchPolicyReview {
    # No environment, file, CLI, URL, mutable marker or caller can arm this.
    ConvertFrom-Json -InputObject '__ADMITTED_HOLDER_POLICY_JSON__'
}
function Test-CafeCenterDurableLaunchPolicyReview($Policy){
    if($Policy -isnot [pscustomobject] -or ($Policy.PSObject.Properties.Name -join ',') -cne 'schema,status,holderSha256,holderBytes,holderSource,proofSha256,proofBytes'){return $false}
    if($Policy.schema -isnot [int] -or $Policy.schema -ne 1 -or $Policy.status -cne 'IndependentHolderAdmitted'){return $false}
    foreach($name in 'holderSha256','proofSha256','holderSource'){if($Policy.$name -isnot [string]){return $false}}
    return ($Policy.holderSha256 -cmatch '\A[a-f0-9]{64}\z' -and $Policy.proofSha256 -cmatch '\A[a-f0-9]{64}\z' -and $Policy.holderSource -cmatch '\A[a-f0-9]{40}\z' -and
            $Policy.holderBytes -is [int] -and $Policy.holderBytes -gt 0 -and $Policy.holderBytes -le 256KB -and $Policy.proofBytes -is [int] -and $Policy.proofBytes -gt 0 -and $Policy.proofBytes -le 4MB)
}
function Assert-CafeCenterDurableLaunchPathReview([string]$Path,[bool]$Directory){
    if([IO.Path]::GetFullPath($Path) -ine $Path -or [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)).DriveType -ne [IO.DriveType]::Fixed){throw 'Exact durable status path unavailable.'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $a=[IO.File]::GetAttributes($p)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or [bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $p -ine $Path)){throw 'Redirected durable status path.'}
    }
}
function Open-CafeCenterDurableLaunchInputReview([string]$Path,[int]$Length,[string]$Digest){
    Assert-CafeCenterDurableLaunchPathReview $Path $false
    $f=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{
        if($f.Length -ne $Length){throw 'Exact durable status input length differs.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose();$f.Position=0}
        if($actual -cne $Digest){throw 'Exact durable status input differs.'}
        Assert-CafeCenterDurableLaunchPathReview $Path $false
        return ,$f
    }catch{$f.Dispose();throw}
}
function Test-CafeCenterDurableLaunchHomeModeReview([string]$Local){
    $f=$null
    try{
        $p=Join-Path $Local 'CafeLauncher\DeviceSettings.json';Assert-CafeCenterDurableLaunchPathReview $p $false
        $f=[IO.FileStream]::new($p,'Open','Read','Read')
        if($f.Length -lt 2 -or $f.Length -gt 1MB){return $false}
        $b=[byte[]]::new([int]$f.Length);for($n=0;$n -lt $b.Length;$n+=$got){$got=$f.Read($b,$n,$b.Length-$n);if($got -lt 1){return $false}}
        $raw=[Text.UTF8Encoding]::new($false,$true).GetString($b)
        if(-not $raw.TrimStart().StartsWith('{',[StringComparison]::Ordinal)){return $false}
        $count=0
        foreach($key in [regex]::Matches($raw,'"(?:[^"\\]|\\.)*"\s*:')){
            $name=($key.Value -replace '\s*:$','').Trim('"')
            if($name.IndexOf([char]92) -ge 0){return $false}
            if([string]::Equals($name,'Environment',[StringComparison]::OrdinalIgnoreCase)){
                if($name -cne 'Environment'){return $false};$count++
            }
        }
        if($count -ne 1){return $false}
        $mode=ConvertFrom-Json -InputObject $raw
        return ($mode -is [pscustomobject] -and $mode.Environment -is [string] -and $mode.Environment -ceq 'HomePC')
    }catch{return $false}finally{if($f){$f.Dispose()}}
}
function New-CafeCenterDurableAdmissionArgumentsReview($Policy){
    if(-not(Test-CafeCenterDurableLaunchPolicyReview $Policy)){throw 'Exact holder policy unavailable.'}
    $body='try{$d=''D'';$p=[Environment]::GetFolderPath(''LocalApplicationData'')+''\CafeLauncher\ControlCenter\DurableStatusHolder\''+$d+''\CafeControlCenterDurableStatusHolder.ps1'';for($a=$p;$a;$a=[IO.Path]::GetDirectoryName($a)){if([IO.File]::GetAttributes($a)-band 1024){exit 3}};$f=[IO.File]::OpenRead($p);try{if($f.Length-ne __HOLDER_LENGTH__){exit 3};$b=([IO.BinaryReader]::new($f)).ReadBytes(__HOLDER_LENGTH__);$s=[Security.Cryptography.SHA256]::Create();try{$v=[BitConverter]::ToString($s.ComputeHash($b)).Replace(''-'','''')}finally{$s.Dispose()};if($v-ine $d){exit 3};&([scriptblock]::Create([Text.UTF8Encoding]::new($false,$true).GetString($b))) -VerifiedHolderEntryPath $p -VerifiedHolderDigest $d -VerifiedHolderBytes __HOLDER_LENGTH__ -VerifiedHolderBuildSource ''S'' -VerifiedHolderProofSha256 ''H'' -VerifiedHolderProofBytes __PROOF_LENGTH__}finally{$f.Dispose()}}catch{exit 3}'
    $body=$body.Replace("'D'","'$($Policy.holderSha256)'").Replace("'S'","'$($Policy.holderSource)'").Replace("'H'","'$($Policy.proofSha256)'").Replace('__HOLDER_LENGTH__',[string]$Policy.holderBytes).Replace('__PROOF_LENGTH__',[string]$Policy.proofBytes)
    $args='-NoP -STA -W Hidden -C "'+$body+'"'
    $tok=$null;$err=$null;[void][Management.Automation.Language.Parser]::ParseInput($body,[ref]$tok,[ref]$err)
    if($err.Count -or $args.Length -gt 1023){throw 'Exact durable holder admission link arguments differ.'}
    return $args
}
function Open-CafeCenterDurableAdmissionLinkReview([string]$Programs,[string]$Local,$Policy){
    # Inert structural admission artifact only: never an operational consent
    # receipt. The independent holder still verifies all current installed data.
    $f=$null;$shell=$null;$lnk=$null
    try{
        Assert-CafeCenterDurableLaunchPathReview $Programs $true
        $path=Join-Path $Programs 'Cafe Control Center - Durable verified status.lnk'
        Assert-CafeCenterDurableLaunchPathReview $path $false
        $f=[IO.FileStream]::new($path,'Open','Read','Read')
        if($f.Length -lt 1 -or $f.Length -gt 64KB){throw 'Exact separate admission link unavailable.'}
        $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        $slot=Join-Path $Local ('CafeLauncher\ControlCenter\DurableStatusHolder\'+$Policy.holderSha256)
        Assert-CafeCenterDurableLaunchPathReview $slot $true
        $expected=New-CafeCenterDurableAdmissionArgumentsReview $Policy
        $shell=New-Object -ComObject WScript.Shell;$lnk=$shell.CreateShortcut($path)
        if($lnk.TargetPath -ine $exe -or $lnk.Arguments -cne $expected -or $lnk.WorkingDirectory -ine $slot -or $lnk.Description -cne 'Cafe Control Center (verified)' -or $lnk.WindowStyle -ne 1 -or $lnk.Hotkey){throw 'Exact separate admission link metadata differs.'}
        Assert-CafeCenterDurableLaunchPathReview $path $false
        $held=$f;$f=$null;return ,$held
    }catch{return $null}finally{if($f){$f.Dispose()};if($lnk){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($lnk)};if($shell){[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}}
}
function New-CafeCenterDurableLaunchPlanReview([string]$Local,$Policy){
    # Only the normal wrapper supplies actual OS LocalApplicationData and its
    # fixed policy. This private helper is also used by inert source fixtures.
    if(-not (Test-CafeCenterDurableLaunchPolicyReview $Policy)){return $null}
    if([IO.Path]::GetFullPath($Local) -ine $Local){return $null}
    $center=Join-Path $Local 'CafeLauncher\ControlCenter'
    $slot=Join-Path $center ('DurableStatusHolder\'+$Policy.holderSha256)
    $proofSlot=Join-Path $center ('DurableStatusHolderProofs\'+$Policy.holderSha256)
    Assert-CafeCenterDurableLaunchPathReview $slot $true
    Assert-CafeCenterDurableLaunchPathReview $proofSlot $true
    $names=@('CafeControlCenterDurableStatusHolder.ps1','CafeControlCenter.ps1','control-center-proof.jsonl','CafeControlCenterDurableInstalledProof.exe','durable-installed.review.json','durable-host-proof.jsonl')
    $actual=@([IO.Directory]::EnumerateFileSystemEntries($slot));$proofActual=@([IO.Directory]::EnumerateFileSystemEntries($proofSlot))
    if($actual.Count -ne $names.Count -or $proofActual.Count -ne 1){throw 'Closed durable holder inventory differs.'}
    foreach($name in $names){$p=Join-Path $slot $name;if($p -cnotin $actual){throw 'Expected durable holder member missing.'};Assert-CafeCenterDurableLaunchPathReview $p $false}
    $holderPath=Join-Path $slot 'CafeControlCenterDurableStatusHolder.ps1';$proofPath=Join-Path $proofSlot 'durable-holder-proof.jsonl'
    if($proofPath -cnotin $proofActual){throw 'Exact durable holder proof missing.'}
    $holder=Open-CafeCenterDurableLaunchInputReview $holderPath $Policy.holderBytes $Policy.holderSha256
    try{
        $proof=Open-CafeCenterDurableLaunchInputReview $proofPath $Policy.proofBytes $Policy.proofSha256
        try{
            # Hidden console child repeats exact input checks and executes
            # only held hashed bytes. The holder itself independently verifies
            # its own signed subject and full native/companion proof closure.
            $body=@'
try{
 $ErrorActionPreference='Stop';$p='__HOLDER_PATH__';$q='__PROOF_PATH__';$leases=@()
 function OpenExact([string]$path,[int]$length,[string]$digest){
  for($d=$path;$d;$d=[IO.Path]::GetDirectoryName($d)){
   $a=[IO.File]::GetAttributes($d);if(($a-band 1024)-or [bool]($a-band 16)-ne ($d-ine $path)){throw 'Exact durable input path unavailable.'}
  }
  $f=[IO.FileStream]::new($path,'Open','Read','Read')
  try{if($f.Length-ne $length){throw 'Exact durable input length differs.'};$b=[byte[]]::new($length);for($n=0;$n-lt $length;$n+=$got){$got=$f.Read($b,$n,$length-$n);if($got-lt 1){throw 'Exact durable input truncated.'}};if($f.ReadByte()-ne -1){throw 'Exact durable input changed.'};$s=[Security.Cryptography.SHA256]::Create();try{$h=[BitConverter]::ToString($s.ComputeHash($b)).Replace('-','').ToLowerInvariant()}finally{$s.Dispose()};if($h-cne $digest){throw 'Exact durable input differs.'};return @{Held=$f;Bytes=$b}}catch{$f.Dispose();throw}
 }
 try{
  $holder=OpenExact $p __HOLDER_LENGTH__ '__HOLDER_DIGEST__';$leases+=@($holder.Held)
  $proof=OpenExact $q __PROOF_LENGTH__ '__PROOF_DIGEST__';$leases+=@($proof.Held)
  & ([scriptblock]::Create([Text.UTF8Encoding]::new($false,$true).GetString($holder.Bytes))) -VerifiedHolderEntryPath $p -VerifiedHolderDigest '__HOLDER_DIGEST__' -VerifiedHolderBytes __HOLDER_LENGTH__ -VerifiedHolderBuildSource '__HOLDER_SOURCE__' -VerifiedHolderProofSha256 '__PROOF_DIGEST__' -VerifiedHolderProofBytes __PROOF_LENGTH__
 }finally{foreach($f in $leases){$f.Dispose()}}
}catch{exit 3}
'@
            $body=$body.Replace('__HOLDER_PATH__',$holderPath.Replace("'","''")).Replace('__PROOF_PATH__',$proofPath.Replace("'","''")).Replace('__HOLDER_LENGTH__',[string]$Policy.holderBytes).Replace('__HOLDER_DIGEST__',$Policy.holderSha256).Replace('__HOLDER_SOURCE__',$Policy.holderSource).Replace('__PROOF_LENGTH__',[string]$Policy.proofBytes).Replace('__PROOF_DIGEST__',$Policy.proofSha256)
            $args='-NoProfile -STA -NonInteractive -WindowStyle Hidden -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($body))
            return [pscustomobject]@{Directory=$slot;Arguments=$args;Holder=$holder;Proof=$proof}
        }catch{$proof.Dispose();throw}
    }catch{$holder.Dispose();throw}
}
function Open-CafeCenterDurableStatusHolderReview {
    # No operation actions are passed into the status-only holder.
    $plan=$null;$admission=$null
    try{
        $policy=Get-CafeCenterDurableLaunchPolicyReview
        if(-not (Test-CafeCenterDurableLaunchPolicyReview $policy) -or -not [Environment]::UserInteractive -or
           $env:CAFE_LAUNCHER_TEST_MODE -or $env:CAFE_WEB_ACTION -or $env:CAFE_WEB_REQUEST_ID -or $env:CAFE_WEB_PROGRESS_DIR -or $env:CAFE_HOME_ACTION -or $env:CAFE_HOME_PLAY_V2_ACTION){return $false}
        $actor=[Security.Principal.WindowsIdentity]::GetCurrent()
        try{if($actor.IsSystem -or -not $actor.IsAuthenticated -or ([Security.Principal.WindowsPrincipal]::new($actor)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return $false}}finally{$actor.Dispose()}
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
        if(-not $profile -or -not $local.StartsWith(($profile+'\'),[StringComparison]::OrdinalIgnoreCase) -or -not (Test-CafeCenterDurableLaunchHomeModeReview $local)){return $false}
        $startMenu=[Environment]::GetFolderPath([Environment+SpecialFolder]::Programs)
        if(-not $startMenu -or -not $startMenu.StartsWith(($profile+'\'),[StringComparison]::OrdinalIgnoreCase)){return $false}
        $admission=Open-CafeCenterDurableAdmissionLinkReview $startMenu $local $policy
        if(-not $admission){return $false}
        $plan=New-CafeCenterDurableLaunchPlanReview $local $policy
        if(-not $plan){return $false}
        $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe';Assert-CafeCenterDurableLaunchPathReview $ps $false
        $start=[Diagnostics.ProcessStartInfo]::new($ps,$plan.Arguments);$start.WorkingDirectory=$plan.Directory;$start.UseShellExecute=$false;$start.CreateNoWindow=$true
        # Independent holder does not inherit sync/auth/remote/test variables.
        # WinPS5.1 requires the fixed native .EXE suffix to run the pinned
        # verifier in a pipeline. Never copy the caller's PATHEXT.
        $system=[Environment]::SystemDirectory;$windows=[IO.Path]::GetDirectoryName($system);$programs=[Environment]::GetFolderPath('ProgramFiles');$temp=Join-Path $local 'Temp'
        Assert-CafeCenterDurableLaunchPathReview $temp $true
        $start.EnvironmentVariables.Clear()
        foreach($item in ([ordered]@{SystemRoot=$windows;WINDIR=$windows;SystemDrive=([IO.Path]::GetPathRoot($windows).TrimEnd([char]92));ProgramFiles=$programs;ProgramData=[Environment]::GetFolderPath('CommonApplicationData');USERPROFILE=$profile;LOCALAPPDATA=$local;APPDATA=[Environment]::GetFolderPath('ApplicationData');TEMP=$temp;TMP=$temp;PATHEXT='.EXE';PATH=($system+';'+$windows+';'+[IO.Path]::GetDirectoryName($ps));PSModulePath=((Join-Path $system 'WindowsPowerShell\v1.0\Modules')+';'+(Join-Path $programs 'WindowsPowerShell\Modules'))}).GetEnumerator()){$start.EnvironmentVariables[$item.Key]=$item.Value}
        $child=[Diagnostics.Process]::Start($start)
        if(-not $child){return $false}
        $child.Dispose();return $true # launch initiated, not a verified receipt or health claim
    }catch{return $false}finally{if($plan){$plan.Proof.Dispose();$plan.Holder.Dispose()};if($admission){$admission.Dispose()}}
}
