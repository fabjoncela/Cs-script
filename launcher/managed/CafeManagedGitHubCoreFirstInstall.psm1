#Requires -Version 5.1
# Operator/desktop code must be independently authenticated before it runs.
# Neither the legacy BAT nor the downloaded core runtime enrolls a verifier.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Core=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedCore.psm1') -PassThru -DisableNameChecking
$script:Runtime=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubRuntimeAttestation.psm1') -PassThru -DisableNameChecking
$script:CoreStartupProbe=$null
$script:CoreEntryFiles=@(
    'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1',
    'launcher\managed\CafeManagedGitHubRuntimeAttestation.psm1',
    'launcher\managed\CafeManagedGitHubReleaseLocator.psm1',
    'launcher\managed\CafeManagedInstallerAttestation.psm1',
    'home-remote\managed\CafeManagedCore.psm1'
)

function Get-CoreProfile {
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $local -ine $env:LOCALAPPDATA -or -not [Environment]::UserInteractive -or
       $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
       $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1'){throw 'A normal local Cafe session is required.'}
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $p=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($p.SessionId -eq 0 -or -not $id.IsAuthenticated -or $id.IsSystem -or -not $id.User -or
           ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
            throw 'Use the Internet Cafe account without administrator elevation.'
        }
        $local=& $script:Core {param($p) Get-CafeManagedRoot $p} $local
        [pscustomobject]@{Parent=(Join-Path $local 'CafeLauncher');Owner=$id.User.Value}
    }finally{$p.Dispose();$id.Dispose()}
}

function Assert-CoreMode([string]$CafeProfile) {
    & $script:Core {
        param($r)
        Assert-CafeManagedPath $r -Directory -MayBeMissing
        $remote=Join-Path $r 'HomeRemote'
        Assert-CafeManagedPath $remote -Directory -MayBeMissing
        foreach($leaf in @('Device.json','UnpairPending')){
            if(Test-CafeManagedExists (Join-Path $remote $leaf)){throw 'Use the separate Home Mode setup.'}
        }
        $settings=Join-Path $r 'DeviceSettings.json'
        if(Test-CafeManagedExists $settings){
            $bytes=Read-CafeManagedBytes $settings 64KB
            $mode=([Text.UTF8Encoding]::new($false,$true).GetString($bytes)|ConvertFrom-Json).Environment
            if($mode -cne 'InternetCafe'){throw 'Use the separate Home Mode setup.'}
        }
    } $CafeProfile
}

function Get-CoreHash([byte[]]$Bytes) {
    & $script:Core {param($b) Get-CafeManagedSHA $b} $Bytes
}

function Read-CoreFile([string]$Path,[long]$Max) {
    & $script:Core {param($p,$size) ,(Read-CafeManagedBytes $p $size)} $Path $Max
}

function Write-CoreNewFile([string]$Path,[byte[]]$Bytes) {
    $f=[IO.FileStream]::new($Path,'CreateNew','Write','None')
    try{$f.Write($Bytes,0,$Bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
}

function Get-CoreLauncherScript($Slot) {
    if($Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Slot.Family -cne 'Core' -or $Slot.AgentPath){
        throw 'This is not a held, verified Core runtime.'
    }
    $h=@($Slot.Handles|Where-Object { $_.Name -ieq $Slot.LauncherPath -and $_.CanRead -and -not $_.CanWrite })
    if($h.Count -ne 1 -or $h[0].Length -gt 4MB){throw 'Verified launcher handle is absent.'}
    $h[0].Position=0
    $bytes=& $script:Core {param($f) ,(Read-CafeManagedExactStream $f ([int]$f.Length))} $h[0]
    if((Get-CoreHash $bytes) -cne $Slot.LauncherSha256){throw 'Held Cafe launcher does not match its proof.'}
    $lines=[Text.UTF8Encoding]::new($false,$true).GetString($bytes) -split '\r\n'
    $i=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
    if($i -lt 1 -or $i -ge 32 -or $i -eq $lines.Length-1){throw 'Invalid Cafe launcher payload.'}
    $code=$lines[($i+1)..($lines.Length-1)] -join ([string][char]13+[char]10)
    $errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($code,[ref]$null,[ref]$errors)
    if($errors.Count){throw 'Invalid Cafe launcher syntax.'}
    # ParseInput already rejected malformed source. Every consumer is a
    # preflight (the returned value is not executed); do not parse 1MB twice.
    return $code
}

function New-CoreEntryPlan([string]$Owner,[hashtable]$Enrollment) {
    $source=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $files=[ordered]@{}
    $pins=[ordered]@{}
    foreach($leaf in $script:CoreEntryFiles){
        $bytes=Read-CoreFile (Join-Path $source $leaf) 256KB
        $files[$leaf]=$bytes
        $pins[$leaf]=Get-CoreHash $bytes
    }
    $defs=($script:CoreEntryFiles|ForEach-Object{"'"+$_+"'='"+$pins[$_]+"'"}) -join ';'
    $bootstrap=@'
$ErrorActionPreference='Stop'
$held=[Collections.Generic.List[IO.FileStream]]::new()
try{
 $p=[Environment]::GetFolderPath('LocalApplicationData')
 if(!$p -or $p -ine $env:LOCALAPPDATA -or ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($p))).DriveType -ne [IO.DriveType]::Fixed){exit 31}
 $base=Join-Path $p 'CafeLauncher\Managed\github-core'
 $pins=@{__FILES__}
 foreach($leaf in $pins.Keys){
  $f=Join-Path $base $leaf
  for($k=$f;$k;$k=[IO.Path]::GetDirectoryName($k)){
   $a=[IO.File]::GetAttributes($k)
   if(($a -band [IO.FileAttributes]::ReparsePoint) -or ([bool]($a -band [IO.FileAttributes]::Directory) -ne ($k -ine $f))){exit 31}
  }
  $h=[IO.FileStream]::new($f,'Open','Read','Read');$held.Add($h)
  if($h.Length -lt 1 -or $h.Length -gt 256KB){exit 31}
  $s=[Security.Cryptography.SHA256]::Create()
  try{$digest=[BitConverter]::ToString($s.ComputeHash($h)).Replace('-','').ToLowerInvariant()}finally{$s.Dispose()}
  if($digest -cne $pins[$leaf]){exit 31}
 }
 Import-Module -Name (Join-Path $base 'launcher\managed\CafeManagedGitHubCoreFirstInstall.psm1') -DisableNameChecking
 Start-CafeGitHubCoreDesktop -Owner '__OWNER__' -Version '__VERSION__' -MinimumVersion '__FLOOR__' -Source '__SOURCE__' -GhPin '__GH__' -RootPin '__ROOT__'
 exit 0
}catch{
 try{Add-Type -AssemblyName System.Windows.Forms;[void][Windows.Forms.MessageBox]::Show('Managed Cafe could not be verified. Your original portable Cafe is unchanged.','Cafe')}catch{}
 exit 31
}finally{foreach($h in $held){$h.Dispose()}}
'@
    $bootstrap=$bootstrap.Replace('__FILES__',$defs).Replace('__OWNER__',$Owner).Replace('__VERSION__',$Enrollment.Version)
    $bootstrap=$bootstrap.Replace('__FLOOR__',$Enrollment.MinimumVersion).Replace('__SOURCE__',$Enrollment.ApprovedSourceSha)
    $bootstrap=$bootstrap.Replace('__GH__',$Enrollment.IndependentVerifierSha256).Replace('__ROOT__',$Enrollment.IndependentRootSha256)
    $errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($bootstrap,[ref]$null,[ref]$errors)
    if($errors.Count){throw 'Invalid generated Cafe desktop route.'}
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($bootstrap))
    $command='"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -EncodedCommand '+$encoded
    if($command.Length -gt 7800){throw 'Cafe desktop route exceeds the Windows command-line budget.'}
    $bytes=[Text.Encoding]::ASCII.GetBytes((('@echo off',$command,'@exit /b %ERRORLEVEL%','') -join ([string][char]13+[char]10)))
    return @{Entry=$bytes;Files=$files;Pins=$pins;Digest=(Get-CoreHash $bytes)}
}

function Get-CorePortableRedirectReceipt([string]$Root,[string]$Owner,[string]$EntrySha) {
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $EntrySha -cnotmatch '\A[a-f0-9]{64}\z'){
        throw 'Invalid managed Cafe entry identity.'
    }
    Add-Type -AssemblyName System.Security
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $doc=[ordered]@{schema=1;owner=$Owner;family='Core';entrySha256=$EntrySha}
    $raw=$utf8.GetBytes((ConvertTo-Json -InputObject $doc -Compress))
    return ,([Security.Cryptography.ProtectedData]::Protect($raw,$utf8.GetBytes('CafeGitHubCorePortableRedirect-v1|'+$Root.ToUpperInvariant()),
        [Security.Cryptography.DataProtectionScope]::CurrentUser))
}

function Install-CoreRoutes([string]$CafeProfile,[string]$Desktop,[string]$Owner,$Policy,$Trust,$Plan,[scriptblock]$BeforeCommit) {
    $root=Join-Path $CafeProfile 'Managed'
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $root
    if([IO.Directory]::Exists($root)){return [pscustomobject]@{Status='AlreadyProvisioned';Shortcut='NotAttempted'}}
    $stage=Join-Path $CafeProfile ('.github-core-install-'+[guid]::NewGuid().ToString('N'))
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $stage
    if([IO.Directory]::Exists($stage)){throw 'Unexpected staging directory.'}
    $null=[IO.Directory]::CreateDirectory($stage)
    $leaves=[Collections.Generic.List[string]]::new()
    $dirs=[Collections.Generic.List[string]]::new()
    $dirs.Add($stage)
    try{
        $state=New-CoreStateContext $root $Policy $Owner
        $file=Join-Path $stage 'github-core-state.v1'
        Write-CoreNewFile $file (Get-CoreStateBytes $state (New-CoreInitialState $state))
        $leaves.Add($file)
        # Bind the stable, independently assembled entry for future ordinary
        # BAT updates to redirect. The receipt and entry become visible together.
        $redirect=Join-Path $stage 'github-core-portable-redirect.v1'
        Write-CoreNewFile $redirect (Get-CorePortableRedirectReceipt $root $Owner $Plan.Digest)
        $leaves.Add($redirect)
        foreach($pair in @(
            @{Folder='entry';Files=@{'cafe.bat'=$Plan.Entry}},
            @{Folder='github-core\trust';Files=$Trust},
            @{Folder='github-core';Files=$Plan.Files}
        )){
            foreach($leaf in $pair.Files.Keys){
                $path=Join-Path (Join-Path $stage $pair.Folder) $leaf
                $parent=[IO.Path]::GetDirectoryName($path)
                $new=[Collections.Generic.List[string]]::new()
                for($d=$parent; -not [IO.Directory]::Exists($d); $d=[IO.Path]::GetDirectoryName($d)){$new.Add($d)}
                for($i=$new.Count-1;$i -ge 0;$i--){
                    $null=[IO.Directory]::CreateDirectory($new[$i])
                    $dirs.Add($new[$i])
                }
                & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $parent
                Write-CoreNewFile $path $pair.Files[$leaf]
                $leaves.Add($path)
            }
        }
        $before=& $BeforeCommit
        if($before -isnot [bool] -or -not $before){return [pscustomobject]@{Status='DeferredBusy';Shortcut='NotAttempted'}}
        # Do not write shared-launch.json: the old RSA route and portable BAT
        # remain independent. The stable route is exposed only after commit.
        [IO.Directory]::Move($stage,$root)
        $stage=$null
    }finally{
        if($stage){
            for($i=$leaves.Count-1;$i -ge 0;$i--){
                & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $leaves[$i]
                [IO.File]::Delete($leaves[$i])
            }
            for($i=$dirs.Count-1;$i -ge 0;$i--){
                & $script:Core {param($p) Assert-CafeManagedPath $p -Directory} $dirs[$i]
                [IO.Directory]::Delete($dirs[$i],$false)
            }
        }
    }
    $shortcut=Import-Module (Join-Path $PSScriptRoot 'CafeManagedShortcut.psm1') -PassThru -DisableNameChecking
    $link=& $shortcut {param($r,$d,$h) Publish-CafeShortcutAt $r $d $h} $root $Desktop $Plan.Digest
    [pscustomobject]@{Status='Installed';Shortcut=$link.Status;Runtime=$Policy.Version}
}

function Install-CafeGitHubCoreFirst {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[0-9.]+\z')][string]$Version,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9.]+\z')][string]$MinimumVersion,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{40}\z')][string]$ApprovedSourceSha,
        [Parameter(Mandatory)][string]$ReleaseDirectory,
        [Parameter(Mandatory)][string]$VerifierPath,
        [Parameter(Mandatory)][string]$TrustedRootPath,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentVerifierSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentRootSha256,
        [Parameter(Mandatory)][switch]$ExplicitConsent,[switch]$ApprovedUnpublishedPilot
    )
    if(-not $ExplicitConsent){return 'NotAuthorized'}
    $account=Get-CoreProfile
    $parent=$account.Parent
    Assert-CoreMode $parent
    $root=Join-Path $parent 'Managed'
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $root
    if([IO.Directory]::Exists($root)){return 'AlreadyProvisioned'}
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
    if(-not $PSCmdlet.ShouldProcess('This Windows account','Set up verified Managed Cafe and create its Desktop shortcut')){return 'NotAuthorized'}
    $intake=@{Family='Core';Version=$Version;MinimumVersion=$MinimumVersion;
        VerifierPath=$VerifierPath;TrustedRootPath=$TrustedRootPath;
        IndependentVerifierSha256=$IndependentVerifierSha256;IndependentRootSha256=$IndependentRootSha256}
    # A separately authorized pre-publication pilot verifies exact tagged
    # production-workflow bytes against the independent approval. Normal
    # first setup and all future updates still require immutable releases.
    if($ApprovedUnpublishedPilot){
        $first=Test-CafeGitHubRuntimeRelease @intake -ReleaseDirectory $ReleaseDirectory -SourceSha $ApprovedSourceSha
        if($first.Status -cne 'VerifiedReviewOnly'){throw 'Core pilot runtime proof rejected.'}
    }else{
        $first=Test-CafePublishedGitHubRuntime @intake -ReleaseDirectory $ReleaseDirectory
        if($first.Status -cne 'PublishedProofVerifiedNotInstalled' -or $first.SourceSha -cne $ApprovedSourceSha){
            throw 'This is not the independently approved first Cafe runtime.'
        }
    }
    $policy=$intake.Clone();$policy.ApprovedSourceSha=$ApprovedSourceSha
    $trust=@{}
    foreach($item in @(@{Leaf='gh.exe';Path=$VerifierPath;Pin=$IndependentVerifierSha256;Max=128MB},
                     @{Leaf='trusted-root.jsonl';Path=$TrustedRootPath;Pin=$IndependentRootSha256;Max=2MB})){
        if([IO.Path]::GetFileName($item.Path) -cne $item.Leaf){throw 'Unexpected verifier or root filename.'}
        $content=Read-CoreFile $item.Path $item.Max
        if((Get-CoreHash $content) -cne $item.Pin){throw 'Installer trust did not match independently approved bytes.'}
        $trust[$item.Leaf]=$content
    }
    $plan=New-CoreEntryPlan $account.Owner $policy
    $lockPath=Join-Path $parent 'github-core-first-install.lock'
    & $script:Core {param($p) Assert-CafeManagedPath $p -Directory -MayBeMissing} $parent
    $null=[IO.Directory]::CreateDirectory($parent)
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $lockPath
    $lock=[IO.FileStream]::new($lockPath,'OpenOrCreate','ReadWrite','None')
    $slot=$null
    try{
        if([IO.Directory]::Exists($root)){return 'AlreadyProvisioned'}
        $intakeRoot=& $script:Runtime {Get-CafePublishedRuntimeIntakeRoot 'Core'}
        $slotPath=Join-Path $intakeRoot ('cafe-core-runtime-'+$Version)
        if(-not [IO.Directory]::Exists($slotPath)){
            if($ApprovedUnpublishedPilot){
                $approval=$intake.Clone();$approval.SourceSha=$ApprovedSourceSha;$approval.ReleaseDirectory=$ReleaseDirectory
                $saved=& $script:Runtime {
                    param($r,$p)
                    $verified=Open-CafeGitHubRuntimeInputs @p
                    Write-CafeVerifiedRuntimeStage $r $verified $p $true
                } $intakeRoot $approval
                if($saved.Status -cne 'ProofVerifiedSlotNotActivated' -or $saved.Directory -ine $slotPath){throw 'Core pilot staging failed.'}
            }else{
                $saved=Save-CafePublishedGitHubRuntime @intake -ReleaseDirectory $ReleaseDirectory
                if($saved.Status -cne 'PublishedProofStagedNotInstalled' -or $saved.SourceSha -cne $ApprovedSourceSha){
                    throw 'The staged first Cafe runtime did not match approval.'
                }
            }
        }
        $slot=Open-CafePublishedGitHubRuntimeSlot @policy
        $null=Get-CoreLauncherScript $slot
        $desktop=[Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
        Install-CoreRoutes $parent $desktop $account.Owner $policy $trust $plan {
            Assert-CoreMode $parent
            return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))
        }
    }finally{if($slot){$slot.Dispose()};$lock.Dispose()}
}


function New-CoreStateContext([string]$Managed,$Policy,[string]$Owner) {
    $text='CafeGitHubCoreState-v1|'+$Managed.ToUpperInvariant()+'|'+$Owner+'|'+$Policy.Version+'|'+$Policy.ApprovedSourceSha+'|'+$Policy.IndependentVerifierSha256+'|'+$Policy.IndependentRootSha256
    @{Path=(Join-Path $Managed 'github-core-state.v1');Entropy=[Text.Encoding]::UTF8.GetBytes($text);
      BaseVersion=$Policy.Version;BaseSource=$Policy.ApprovedSourceSha}
}
function New-CoreInitialState($Context) {
    [ordered]@{Schema=1;Active=$Context.BaseVersion;Source=$Context.BaseSource;
        High=$Context.BaseVersion;Previous='';PreviousSource=''}
}
function Get-CoreVersion([string]$Version) {
    & $script:Core {param($v) Get-CafeManagedVersion $v} $Version
}
function Assert-CoreState($Context,$State) {
    $base=Get-CoreVersion $Context.BaseVersion
    $active=Get-CoreVersion $State.Active
    $high=Get-CoreVersion $State.High
    if($active -lt $base -or $active -gt $high -or $State.Source -cnotmatch '\A[a-f0-9]{40}\z' -or
       ($active -eq $base -and $State.Source -cne $Context.BaseSource)){
        throw 'Invalid confirmed Core update state.'
    }
    if($State.Previous){
        $previous=Get-CoreVersion $State.Previous
        if($previous -lt $base -or $previous -ge $active -or $State.PreviousSource -cnotmatch '\A[a-f0-9]{40}\z' -or
           ($previous -eq $base -and $State.PreviousSource -cne $Context.BaseSource)){
            throw 'Invalid previous Core version.'
        }
    }elseif($State.PreviousSource){throw 'Unexpected previous Core source.'}
}
function Get-CoreStateBytes($Context,$State) {
    Assert-CoreState $Context $State
    Add-Type -AssemblyName System.Security
    $raw=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $State -Compress))
    return ,([Security.Cryptography.ProtectedData]::Protect($raw,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))
}
function Read-CoreState($Context) {
    Add-Type -AssemblyName System.Security
    $sealed=Read-CoreFile $Context.Path 16KB
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$Context.Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    $raw=[Text.UTF8Encoding]::new($false,$true).GetString($clear)
    $doc=ConvertFrom-Json -InputObject $raw
    $s=[ordered]@{Schema=1;Active=[string]$doc.Active;Source=[string]$doc.Source;High=[string]$doc.High;
        Previous=[string]$doc.Previous;PreviousSource=[string]$doc.PreviousSource}
    if((ConvertTo-Json -InputObject $s -Compress) -cne $raw){throw 'Invalid protected Cafe Core state.'}
    Assert-CoreState $Context $s
    return $s
}
function Write-CoreState($Context,$State) {
    & $script:Core {param($p) Assert-CafeManagedPath $p} $Context.Path
    $tmp=Join-Path ([IO.Path]::GetDirectoryName($Context.Path)) ('.github-core-state-'+[guid]::NewGuid().ToString('N'))
    Write-CoreNewFile $tmp (Get-CoreStateBytes $Context $State)
    try{[IO.File]::Replace($tmp,$Context.Path,[NullString]::Value)}
    finally{[IO.File]::Delete($tmp)}
}
function Open-CoreDesktopSlot($Policy,[string]$Version,[string]$Source) {
    $request=$Policy.Clone()
    $request.Version=$Version
    $request.ApprovedSourceSha=$Source
    $proofStart=[Diagnostics.Stopwatch]::GetTimestamp()
    $slot=Open-CafePublishedGitHubRuntimeSlot @request
    if($script:CoreStartupProbe){
        try{if($script:CoreStartupProbe.Slots.Count -ge 8){$script:CoreStartupProbe.Slots.Clear()};$script:CoreStartupProbe.Slots[$Version+':'+$Source]=@($proofStart,[Diagnostics.Stopwatch]::GetTimestamp())}catch{}
    }
    return $slot
}
function Test-CoreBackgroundUpdateCapability($Slot){
    # Compatibility gate: an older retained runtime has no banner hook, so
    # its independently upgraded entry must retain the foreground prompt.
    if($Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Slot.Family -cne 'Core'){return $false}
    $h=@($Slot.Handles|Where-Object {$_.Name -ieq $Slot.LauncherPath -and $_.CanRead -and -not $_.CanWrite})
    if($h.Count -ne 1){return $false}
    $position=$h[0].Position
    try{
        $h[0].Position=0
        $length=[int][Math]::Min(8192,$h[0].Length)
        $bytes=[byte[]]::new($length)
        for($offset=0;$offset -lt $length;$offset+=$n){
            $n=$h[0].Read($bytes,$offset,$length-$offset)
            if($n -le 0){return $false}
        }
        $lines=[Text.Encoding]::ASCII.GetString($bytes) -split '\r\n'
        $gui=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
        $marker=[Array]::IndexOf($lines,'# CAFE_CORE_BG_UPDATE_V1')
        return ($gui -ge 0 -and $marker -gt $gui -and $marker -lt 32)
    }finally{$h[0].Position=$position}
}
function Invoke-CoreDesktopSelection($Context,$Policy,[scriptblock]$Open,[scriptblock]$Stage,
                                     [scriptblock]$Consent,[scriptblock]$Launch,[scriptblock]$Idle) {
    $current=$null;$candidate=$null
    try{
        $s=Read-CoreState $Context
        try{$current=& $Open $Policy $s.Active $s.Source}
        catch{
            if(-not $s.Previous){throw}
            $current=& $Open $Policy $s.Previous $s.PreviousSource
            # Existing exact prior-slot recovery occurs before any dispatch.
            # Do not commit its selection until that verified child succeeds.
            if((& $Idle) -ne $true){return 'PreviousKeptNoReopen'}
            if((& $Launch $current) -ne $true){throw 'The previous verified Cafe could not start.'}
            $s.Active=$s.Previous;$s.Source=$s.PreviousSource;$s.Previous='';$s.PreviousSource=''
            Write-CoreState $Context $s
            return 'Closed'
        }
        if((& $Idle) -eq $true){
            # Discovery or proof failure is not an instruction to replace the
            # active version. The opened old slot is verified without network.
            try{$candidate=& $Stage $Policy $s.High $current}catch{$candidate=$null}
            if($candidate -isnot [string] -and $candidate -and
               $candidate.Status -ceq 'RetainedProofVerifiedHeld' -and $candidate.Family -ceq 'Core' -and
               (Get-CoreVersion $candidate.Version) -gt (Get-CoreVersion $s.High) -and
               (& $Consent $s.Active $candidate.Version) -eq $true -and (& $Idle) -eq $true){
                # Commit only after a normal launch and close. If interrupted,
                # the original remains active; the high-water floor prevents a loop.
                $s.High=$candidate.Version
                Write-CoreState $Context $s
                $success=$false;$dispatch='Unknown'
                try{$success=((& $Launch $candidate ([ref]$dispatch)) -eq $true)}catch{}
                if($success){
                    $s.Previous=$s.Active;$s.PreviousSource=$s.Source
                    $s.Active=$candidate.Version;$s.Source=$candidate.SourceSha
                    Write-CoreState $Context $s
                    return 'Updated'
                }
                # A failed or uncertain dispatched child could have shown the
                # UI or taken actions. Never reopen another window in that case.
                # Only a trusted pre-Start failure may use the held prior UI.
                if($dispatch -isnot [string] -or $dispatch -cne 'KnownPreDispatchFailure' -or (& $Idle) -ne $true){return 'PreviousKeptNoReopen'}
                if((& $Launch $current) -ne $true){throw 'The previous verified Cafe could not start.'}
                return 'PreviousKept'
            }
        }
        if((& $Launch $current) -ne $true){throw 'The previous verified Cafe could not start.'}
        return 'Closed'
    }finally{
        if($candidate -is [IDisposable]){$candidate.Dispose()}
        elseif($candidate -and $candidate -isnot [string] -and $candidate.PSObject.Methods['Dispose']){$candidate.Dispose()}
        if($current){$current.Dispose()}
    }
}

function Start-CoreBackgroundStage($Policy,[string]$Floor) {
    # Reuse the independently installed entry modules, holding their exact
    # files while a separate runspace imports them. No active route writes:
    # this is the existing verified, unactivated Core intake only.
    $entry=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    $leases=[Collections.Generic.List[IO.FileStream]]::new()
    $worker=$null
    try{
        foreach($name in $script:CoreEntryFiles){
            $p=Join-Path $entry $name
            & $script:Core {param($p) Assert-CafeManagedPath $p} $p
            $leases.Add([IO.FileStream]::new($p,'Open','Read','Read'))
        }
        if(Test-Path -LiteralPath (Join-Path $entry 'home-remote/managed/CafeManagedGitHubStarterLegacyFence.psm1')){throw 'Unexpected Core entry dependency.'}
        return New-CoreBackgroundStageWorker $script:Runtime.Path $Policy $Floor $leases
    }catch{
        foreach($s in $leases){$s.Dispose()}
        return $null
    }
}
function New-CoreBackgroundStageWorker([string]$ModulePath,$Policy,[string]$Floor,$Leases){
    $worker=$null
    try{
        $worker=[PowerShell]::Create()
        $null=$worker.AddScript({
            param($modulePath,$floor,$p)
            $ErrorActionPreference='Stop'
            $slot=$null
            try{
                Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1') -ErrorAction Stop
                Import-Module -Name $modulePath -DisableNameChecking -ErrorAction Stop
                $slot=Save-CafeGitHubCoreUpdateCandidate -HighWaterVersion $floor -VerifierPath $p.VerifierPath -TrustedRootPath $p.TrustedRootPath -IndependentVerifierSha256 $p.IndependentVerifierSha256 -IndependentRootSha256 $p.IndependentRootSha256
                if($slot -is [string]){
                    if($slot -ceq 'UpToDate'){return [pscustomobject]@{Status='UpToDate'}}
                }elseif($slot -and $slot.Status -ceq 'RetainedProofVerifiedHeld' -and $slot.Family -ceq 'Core'){
                    return [pscustomobject]@{Status='Available';Version=$slot.Version;Source=$slot.SourceSha;LauncherSha256=$slot.LauncherSha256}
                }
                [pscustomobject]@{Status='Unavailable'}
            }catch{[pscustomobject]@{Status='Unavailable'}}
            finally{if($slot -and $slot -isnot [string] -and $slot.PSObject.Methods['Dispose']){$slot.Dispose()}}
        }.ToString()).AddArgument($ModulePath).AddArgument($Floor).AddArgument($Policy)
        $async=$worker.BeginInvoke()
        return @{Worker=$worker;Async=$async;Leases=$Leases}
    }catch{
        if($worker){$worker.Dispose()}
        foreach($s in $Leases){$s.Dispose()}
        return $null
    }
}
function Stop-CoreBackgroundStage($Work){
    if(-not $Work){return}
    try{if(-not $Work.Async.IsCompleted){$Work.Worker.Stop()}}catch{}
    finally{try{$Work.Worker.Dispose()}finally{foreach($s in $Work.Leases){$s.Dispose()}}}
}
function Read-CoreBackgroundStage($Work){
    if(-not $Work){return [pscustomobject]@{Status='Unavailable'}}
    if(-not $Work.Async.IsCompleted){return [pscustomobject]@{Status='Checking'}}
    try{
        $rows=@($Work.Worker.EndInvoke($Work.Async))
        if($rows.Count -eq 1){return $rows[0]}
    }catch{}
    return [pscustomobject]@{Status='Unavailable'}
}
function Open-CoreAcceptedBackgroundCandidate($Approved,$Policy,[string]$Floor,[scriptblock]$Open){
    $candidate=$null;$success=$false
    try{
        $candidate=& $Open $Policy $Approved.Version $Approved.Source
        if(-not $candidate -or $candidate.Status -cne 'RetainedProofVerifiedHeld' -or $candidate.Family -cne 'Core' -or
           $candidate.Version -cne $Approved.Version -or $candidate.SourceSha -cne $Approved.Source -or
           $candidate.LauncherSha256 -cne $Approved.LauncherSha256 -or
           (Get-CoreVersion $candidate.Version) -le (Get-CoreVersion $Floor)){throw 'The approved background candidate no longer matches.'}
        $success=$true
        return $candidate
    }finally{if(-not $success -and $candidate -and $candidate.PSObject.Methods['Dispose']){$candidate.Dispose()}}
}

function Invoke-CoreLauncherChild($Slot,[string]$WindowLock,$Manual=$null,$Background=$null,[ref]$DispatchOutcome) {
    if($DispatchOutcome){$DispatchOutcome.Value='Unknown'}
    # The caller keeps the exact slot/proof handles open through the child.
    # A clean child exit is required before promoting a candidate; its process
    # cannot leave partially loaded GUI types in the fallback's new process.
    $preflightStart=[Diagnostics.Stopwatch]::GetTimestamp()
    $null=Get-CoreLauncherScript $Slot
    # Current held payload was independently verified. Failures during host
    # preparation cannot have dispatched the child; proof failures above cannot
    # produce this witness. Reset before the first actual Process.Start attempt.
    if($DispatchOutcome){$DispatchOutcome.Value='KnownPreDispatchFailure'}
    $preflightEnd=[Diagnostics.Stopwatch]::GetTimestamp()
    $pipe=$null;$pipeHandle=''
    if($Background -and $Manual -and $Manual.Allowed){
        try{
            $pipe=[IO.Pipes.AnonymousPipeServerStream]::new([IO.Pipes.PipeDirection]::Out,[IO.HandleInheritability]::Inheritable)
            $pipeHandle=$pipe.GetClientHandleAsString()
        }catch{if($pipe){$pipe.Dispose()};$pipe=$null}
    }
    $runner=@'
$ErrorActionPreference='Stop'
# Diagnostics are monotonic, numeric-only and never authorize or select anything.
$script:CafeCoreStageTicks=@{HostEntry=[Diagnostics.Stopwatch]::GetTimestamp()}
try{
    $seed=$env:CAFE_CORE_STARTUP_PROBE_V1
    [Environment]::SetEnvironmentVariable('CAFE_CORE_STARTUP_PROBE_V1',$null,'Process')
    if($seed -cmatch '\A[0-9]{1,19}(,[0-9]{1,19}){5}\z'){
        $parts=@($seed.Split(',')|ForEach-Object {[long]$_})
        if($parts.Count -eq 6 -and $parts[0] -gt 0 -and $parts[0] -le $parts[1] -and $parts[1] -le $parts[2] -and $parts[2] -le $parts[3] -and $parts[3] -le $parts[4] -and $parts[4] -le $parts[5] -and $parts[5] -le $script:CafeCoreStageTicks.HostEntry){
            $i=0;foreach($name in 'Entry','ProofStart','ProofEnd','PreflightStart','PreflightEnd','Spawn'){$script:CafeCoreStageTicks[$name]=$parts[$i];$i++}
        }
    }
}catch{}
function Mark-CafeCoreStartupTiming([string]$Phase){
    if($Phase -cin @('ReverifyStart','ReverifyEnd','PayloadInvoke','PayloadEntry','Shown','Paint','ProfileSettled','ChecksSettled','StartupCompileStart','StartupCompileEnd','DashboardLayoutStart','DashboardLayoutEnd') -and -not $script:CafeCoreStageTicks.ContainsKey($Phase)){$script:CafeCoreStageTicks[$Phase]=[Diagnostics.Stopwatch]::GetTimestamp()}
}
function Get-CafeCoreStartupTimingSummary([string]$Source){
    # Only fixed stage labels and bounded milliseconds; no paths, account,
    # profile names, revision data, URLs or credentials are ever emitted.
    if($Source -cnotin @('Backend','GitHubMirror','LocalFallback','LocalPending','Checking')){$Source='Unknown'}
    $pairs=[ordered]@{entryBeforeProof=@('Entry','ProofStart');proof=@('ProofStart','ProofEnd');proofToPreflight=@('ProofEnd','PreflightStart');preflight=@('PreflightStart','PreflightEnd');spawnPrep=@('PreflightEnd','Spawn');hostBoot=@('Spawn','HostEntry');childReverify=@('ReverifyStart','ReverifyEnd');payloadPrep=@('ReverifyEnd','PayloadInvoke');payloadParse=@('PayloadInvoke','PayloadEntry');uiShown=@('PayloadEntry','Shown');uiPaint=@('PayloadEntry','Paint');profileSettled=@('Paint','ProfileSettled');checksSettled=@('Paint','ChecksSettled')}
    $format='CafeStartupStagesV1'
    # A new Core runtime supplies these optional diagnostic marks. Older
    # runtimes retain their exact V1 string; partial V2 evidence is explicit.
    $detail=@('StartupCompileStart','StartupCompileEnd','DashboardLayoutStart','DashboardLayoutEnd')
    if(@($detail|Where-Object {$script:CafeCoreStageTicks.ContainsKey($_)}).Count){
        $format='CafeStartupStagesV2'
        $pairs['startupCompile']=@($detail[0],$detail[1]);$pairs['dashboardLayout']=@($detail[2],$detail[3])
    }
    $rows=@(foreach($key in $pairs.Keys){
        $p=$pairs[$key];$ms=-1
        if($script:CafeCoreStageTicks.ContainsKey($p[0]) -and $script:CafeCoreStageTicks.ContainsKey($p[1])){
            $d=$script:CafeCoreStageTicks[$p[1]]-$script:CafeCoreStageTicks[$p[0]]
            if($d -ge 0 -and $d -le 120*[Diagnostics.Stopwatch]::Frequency){$ms=[long]($d*1000/[Diagnostics.Stopwatch]::Frequency)}
        }
        "$key=$ms"
    })
    return ($format+' '+($rows -join ' ')+' source='+$Source)
}
function Set-CafeCoreStartupTimingAccessible($Control,[string]$Source){
    try{if($Control -and -not $Control.IsDisposed){$Control.AccessibleDescription=Get-CafeCoreStartupTimingSummary $Source}}catch{}
}
$lease=$null
try{
    Mark-CafeCoreStartupTiming 'ReverifyStart'
    $path='__CAFE_PAYLOAD__'
    $lock='__WINDOW_LOCK__'
    foreach($file in @($path,$lock)){
        for($p=$file;$p;$p=[IO.Path]::GetDirectoryName($p)){
            try{$f=[IO.File]::GetAttributes($p)}
            catch [IO.FileNotFoundException]{if($p -ceq $lock){continue};throw}
            if(($f -band [IO.FileAttributes]::ReparsePoint) -or
               [bool]($f -band [IO.FileAttributes]::Directory) -ne ($p -ine $file)){throw 'Invalid managed path.'}
        }
    }
    $lease=[IO.FileStream]::new($lock,'OpenOrCreate','ReadWrite','None')
    $file=[IO.FileStream]::new($path,'Open','Read','Read')
    try{
        if($file.Length -lt 1 -or $file.Length -gt 4MB){throw 'Unexpected payload length.'}
        $body=[byte[]]::new([int]$file.Length)
        for($at=0;$at -lt $body.Length;$at+=$n){
            $n=$file.Read($body,$at,$body.Length-$at)
            if($n -le 0){throw 'Incomplete payload.'}
        }
        if($file.ReadByte() -ne -1){throw 'Payload changed length.'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$hash=[BitConverter]::ToString($sha.ComputeHash($body)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
        if($hash -cne '__PAYLOAD_SHA__'){throw 'Payload changed after verification.'}
        $lines=[Text.UTF8Encoding]::new($false,$true).GetString($body) -split '\r\n'
        $i=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
        if($i -lt 1 -or $i -ge 32 -or $i -eq $lines.Length-1){throw 'Invalid launcher payload.'}
        Mark-CafeCoreStartupTiming 'ReverifyEnd'
        $env:CAFE_MANAGED_LAUNCH='1'
        $env:CAFE_SCRIPT=$path
        $script:CafeCoreManualUpdateRequested=$false
        $script:CafeCoreVerifiedUpdateContext=@{File=$file;Lease=$lease;Path=$path;Lock=$lock;Allowed=__MANUAL_ALLOWED__}
        $script:CafeCoreBackgroundAccepted=$false
        $script:CafeCoreBackgroundOffer=$null
        $script:CafeCoreBackgroundReader=$null
        $script:CafeCoreBackgroundRead=$null
        if('__BACKGROUND_PIPE__' -cmatch '\A[0-9]+\z'){
            try{
                $incoming=[IO.Pipes.AnonymousPipeClientStream]::new([IO.Pipes.PipeDirection]::In,'__BACKGROUND_PIPE__')
                $script:CafeCoreBackgroundReader=[IO.StreamReader]::new($incoming,[Text.UTF8Encoding]::new($false,$true))
                $script:CafeCoreBackgroundRead=$script:CafeCoreBackgroundReader.ReadLineAsync()
            }catch{}
        }
        function Request-CafeGitHubCoreUpdateNow {
            $c=$script:CafeCoreVerifiedUpdateContext
            if(-not $c.Allowed -or -not $c.File.CanRead -or $c.File.CanWrite -or $c.File.Name -ine $c.Path -or
               -not $c.Lease.CanWrite -or $c.Lease.Name -ine $c.Lock -or $env:CAFE_SCRIPT -ine $c.Path -or
               $env:CAFE_MANAGED_LAUNCH -cne '1' -or -not [Environment]::UserInteractive -or
               [Threading.Thread]::CurrentThread.ApartmentState -ne 'STA'){return $false}
            $script:CafeCoreManualUpdateRequested=$true
            return $true
        }
        function Get-CafeGitHubCoreBackgroundUpdateOffer {
            if($script:CafeCoreBackgroundOffer){return $script:CafeCoreBackgroundOffer}
            if(-not $script:CafeCoreBackgroundRead){return [pscustomobject]@{Status='Unavailable'}}
            if(-not $script:CafeCoreBackgroundRead.IsCompleted){return [pscustomobject]@{Status='Checking'}}
            $line=$null
            try{$line=$script:CafeCoreBackgroundRead.GetAwaiter().GetResult()}catch{}
            if($line -cmatch '\AAvailable\|([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8})\|([a-f0-9]{40})\z'){
                $script:CafeCoreBackgroundOffer=[pscustomobject]@{Status='Available';Version=$Matches[1];Source=$Matches[2]}
            }else{
                $script:CafeCoreBackgroundOffer=[pscustomobject]@{Status=$(if($line -ceq 'UpToDate'){'UpToDate'}else{'Unavailable'})}
            }
            return $script:CafeCoreBackgroundOffer
        }
        function Request-CafeGitHubCoreBackgroundUpdate([string]$Version,[string]$Source) {
            $offer=Get-CafeGitHubCoreBackgroundUpdateOffer
            if($offer.Status -cne 'Available' -or $offer.Version -cne $Version -or $offer.Source -cne $Source -or
               (Request-CafeGitHubCoreUpdateNow) -ne $true){return $false}
            $script:CafeCoreBackgroundAccepted=$true
            return $true
        }
        function Start-CafeGitHubCoreBackgroundUpdateBanner($Window,$Subtitle) {
            if(-not $script:CafeCoreBackgroundRead -or -not $Window -or $Window.IsDisposed -or -not $Subtitle){return}
            $getOffer=Get-Command Get-CafeGitHubCoreBackgroundUpdateOffer -CommandType Function
            $acceptOffer=Get-Command Request-CafeGitHubCoreBackgroundUpdate -CommandType Function
            $timer=New-Object Windows.Forms.Timer
            $timer.Interval=250
            $originalText=$Subtitle.Text
            $Subtitle.Text='Checking for verified Cafe updates...'
            $timer.Add_Tick({
                try{
                    if($Window.IsDisposed){$timer.Stop();return}
                    $offer=& $getOffer
                    if($offer.Status -ceq 'Checking'){return}
                    $timer.Stop()
                    if($offer.Status -cne 'Available'){$Subtitle.Text=$originalText;return}
                    $Subtitle.Text='Verified Cafe update '+$offer.Version+' available - click to update'
                    $Subtitle.Cursor=[Windows.Forms.Cursors]::Hand
                    # Nested click closure must capture explicit locals from this tick,
                    # not variables hidden in the enclosing timer module scope.
                    $requestOffer=$acceptOffer;$targetWindow=$Window
                    $targetVersion=$offer.Version;$targetSource=$offer.Source
                    $Subtitle.Add_Click({
                        if(-not $targetWindow -or $targetWindow.IsDisposed -or (Get-Process -Name cs2 -ErrorAction SilentlyContinue)){return}
                        $msg='Update managed Cafe to '+$targetVersion+'? Cafe will close and reopen. Choose No to keep the current copy.'
                        if([Windows.Forms.MessageBox]::Show($targetWindow,$msg,'Verified Cafe Update','YesNo','Question','Button2') -ne 'Yes'){return}
                        if((& $requestOffer $targetVersion $targetSource) -eq $true){$targetWindow.Close()}
                    }.GetNewClosure())
                }catch{$timer.Stop();if(-not $Window.IsDisposed){$Subtitle.Text=$originalText}}
            }.GetNewClosure())
            $Window.Add_FormClosed({$timer.Stop();$timer.Dispose()}.GetNewClosure())
            $timer.Start()
        }
        # Match the portable and existing managed desktop scope after byte
        # verification. WinForms GetNewClosure handlers must be able to
        # resolve helpers defined by the payload in this child script scope.
        $code=$lines[($i+1)..($lines.Length-1)] -join ([string][char]13+[char]10)
        Mark-CafeCoreStartupTiming 'PayloadInvoke'
        $null=Invoke-Expression $code
    }finally{if($script:CafeCoreBackgroundReader){$script:CafeCoreBackgroundReader.Dispose()};$file.Dispose()}
    if($script:CafeCoreBackgroundAccepted){exit 43}
    if($script:CafeCoreManualUpdateRequested){exit 42}
    exit 0
}catch{exit 31}finally{if($lease){$lease.Dispose()}}
'@
    $runner=$runner.Replace('__CAFE_PAYLOAD__',$Slot.LauncherPath.Replace("'","''")).Replace('__WINDOW_LOCK__',$WindowLock.Replace("'","''"))
    $runner=$runner.Replace('__PAYLOAD_SHA__',$Slot.LauncherSha256)
    $runner=$runner.Replace('__MANUAL_ALLOWED__',$(if($Manual -and $Manual.Allowed){'$true'}else{'$false'}))
    $runner=$runner.Replace('__BACKGROUND_PIPE__',$pipeHandle)
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $info.Arguments='-NoLogo -NoProfile -NonInteractive -STA -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($runner))
    $info.WorkingDirectory=[IO.Path]::GetDirectoryName($Slot.LauncherPath)
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    foreach($key in @($info.EnvironmentVariables.Keys)){
        if($key -match '\ACAFE_'){$info.EnvironmentVariables.Remove($key)}
    }
    $child=$null;$work=$null;$candidate=$null;$sent=$false
    try{
        try{
            if($script:CoreStartupProbe){
                $p=$script:CoreStartupProbe.Slots[$Slot.Version+':'+$Slot.SourceSha]
                if($p -and $p.Count -eq 2){$info.EnvironmentVariables['CAFE_CORE_STARTUP_PROBE_V1']=(@($script:CoreStartupProbe.Entry,$p[0],$p[1],$preflightStart,$preflightEnd,[Diagnostics.Stopwatch]::GetTimestamp()) -join ',')}
            }
        }catch{}
        if($DispatchOutcome){$DispatchOutcome.Value='Unknown'}
        $child=[Diagnostics.Process]::Start($info)
        if(-not $child){return $false}
        if($DispatchOutcome){$DispatchOutcome.Value='Dispatched'}
        if($pipe){
            $pipe.DisposeLocalCopyOfClientHandle()
            $idleClock=[Diagnostics.Stopwatch]::StartNew()
            try{if(-not $Background.ContainsKey('Idle') -or (& $Background.Idle) -eq $true){$work=& $Background.Start}}catch{}
            while(-not $child.WaitForExit(100)){
                if($sent){continue}
                if($work -and $Background.ContainsKey('Idle') -and $idleClock.ElapsedMilliseconds -ge 500){
                    $idleClock.Restart()
                    $stillIdle=$false
                    try{$stillIdle=((& $Background.Idle) -eq $true)}catch{}
                    if(-not $stillIdle){
                        try{& $Background.Stop $work}catch{}
                        $work=$null
                    }
                }
                $answer=$null
                try{$answer=& $Background.Poll $work}catch{}
                if($answer -and $answer.Status -ceq 'Checking'){continue}
                $line='Unavailable'
                if($answer -and $answer.Status -ceq 'UpToDate'){$line='UpToDate'}
                elseif($answer -and $answer.Status -ceq 'Available' -and
                       $answer.Version -cmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -and
                       $answer.Source -cmatch '\A[a-f0-9]{40}\z' -and $answer.LauncherSha256 -cmatch '\A[a-f0-9]{64}\z'){
                    # Reopen with the parent verifier, and hold this exact
                    # candidate until the verified current window exits.
                    try{
                        $candidate=& $Background.Open $answer.Version $answer.Source
                        if($candidate -and $candidate.Status -ceq 'RetainedProofVerifiedHeld' -and $candidate.Family -ceq 'Core' -and
                           $candidate.Version -ceq $answer.Version -and $candidate.SourceSha -ceq $answer.Source -and
                           $candidate.LauncherSha256 -ceq $answer.LauncherSha256){
                            $line='Available|'+$candidate.Version+'|'+$candidate.SourceSha
                        }
                    }catch{}
                }
                try{
                    $writer=[IO.StreamWriter]::new($pipe,[Text.UTF8Encoding]::new($false))
                    try{$writer.WriteLine($line);$writer.Flush();$sent=$true}finally{$writer.Dispose()}
                }catch{$sent=$true;$line='Unavailable'}
                if($line -notlike 'Available|*' -and $candidate){$candidate.Dispose();$candidate=$null}
            }
        }else{$child.WaitForExit()}
        if($child.ExitCode -eq 43 -and $candidate -and $sent -and $Manual -and $Manual.Allowed){
            $Manual.Accepted=@{Version=$candidate.Version;Source=$candidate.SourceSha;LauncherSha256=$candidate.LauncherSha256}
            $Manual.Requested=$true
            return $true
        }
        if($child.ExitCode -eq 42 -and $Manual -and $Manual.Allowed){$Manual.Requested=$true;return $true}
        return ($child.ExitCode -eq 0)
    }
    finally{
        if($pipe){$pipe.Dispose()}
        if($work){try{& $Background.Stop $work}catch{}}
        if($candidate){$candidate.Dispose()}
        if($child){$child.Dispose()}
    }
}
function Invoke-CoreManualRecheckLoop([scriptblock]$Cycle,[scriptblock]$Idle){
    $manual=@{Allowed=$true;Requested=$false;Repeat=$false;Result='';Remaining=3;Accepted=$null;ConsentVersion='';BackgroundFloor=''}
    do{
        $manual.Requested=$false
        $manual.Result=''
        $manual.ConsentVersion=''
        $manual.BackgroundFloor=''
        $manual.Allowed=($manual.Remaining -gt 0)
        & $Cycle $manual
        if(-not $manual.Requested -or -not $manual.Allowed -or (& $Idle) -ne $true){break}
        $manual.Remaining--
        $manual.Repeat=$true
    }while($true)
}

function Start-CafeGitHubCoreDesktop {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$Owner,
        [Parameter(Mandatory)][string]$Version,[Parameter(Mandatory)][string]$MinimumVersion,
        [Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$GhPin,[Parameter(Mandatory)][string]$RootPin
    )
    $entryTick=[Diagnostics.Stopwatch]::GetTimestamp()
    $account=Get-CoreProfile
    if($account.Owner -cne $Owner){throw 'This managed Cafe desktop belongs to a different Windows account.'}
    Assert-CoreMode $account.Parent
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){throw 'Close CS2 before opening managed Cafe.'}
    $managed=Join-Path $account.Parent 'Managed'
    $leasePath=Join-Path $managed 'github-core-desktop.lock'
    & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $leasePath
    $lease=[IO.FileStream]::new($leasePath,'OpenOrCreate','ReadWrite','None')
    $script:CoreStartupProbe=@{Entry=$entryTick;Slots=@{}}
    try{
        # CAFE_CORE_ENTRY_MAINTENANCE_V1
        $maintenance=Join-Path $managed 'github-core-entry-maintenance.v1'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $maintenance
        if(& $script:Core {param($p) Test-CafeManagedExists $p} $maintenance){throw 'Managed Cafe entry maintenance requires recovery.'}
        $windowLock=Join-Path $managed 'github-core-live-window.lock'
        & $script:Core {param($p) Assert-CafeManagedPath $p -MayBeMissing} $windowLock
        # If the parent was interrupted but the desktop child survived, do
        # not switch selection or start a second copy.
        $ready=[IO.FileStream]::new($windowLock,'OpenOrCreate','ReadWrite','None')
        $ready.Dispose()
        $trust=Join-Path $managed 'github-core\trust'
        $policy=@{Family='Core';Version=$Version;MinimumVersion=$MinimumVersion;ApprovedSourceSha=$Source;
            VerifierPath=(Join-Path $trust 'gh.exe');TrustedRootPath=(Join-Path $trust 'trusted-root.jsonl');
            IndependentVerifierSha256=$GhPin;IndependentRootSha256=$RootPin}
        $context=New-CoreStateContext $managed $policy $Owner
        Invoke-CoreManualRecheckLoop {
            param($manual)
            $cycleResult=Invoke-CoreDesktopSelection $context $policy {
            param($policy,$version,$source)
            Open-CoreDesktopSlot $policy $version $source
        } {
            param($policy,$floor,$current)
            try{
                if(-not $manual.Repeat -and (Test-CoreBackgroundUpdateCapability $current)){
                    # Start the exact retained current UI first. Candidate
                    # discovery/proof belongs to the optional background path.
                    $manual.BackgroundFloor=$floor
                    return 'UpToDate'
                }
                if($manual.Accepted){
                    $approved=$manual.Accepted
                    $manual.Accepted=$null
                    $candidate=Open-CoreAcceptedBackgroundCandidate $approved $policy $floor {param($p,$v,$source) Open-CoreDesktopSlot $p $v $source}
                    $manual.ConsentVersion=$candidate.Version
                    $manual.Result='Available'
                    return $candidate
                }
                $candidate=Save-CafeGitHubCoreUpdateCandidate -HighWaterVersion $floor -VerifierPath $policy.VerifierPath -TrustedRootPath $policy.TrustedRootPath -IndependentVerifierSha256 $policy.IndependentVerifierSha256 -IndependentRootSha256 $policy.IndependentRootSha256
                $manual.Result=if($candidate -is [string] -and $candidate -ceq 'UpToDate'){'NoNewer'}elseif($candidate -and $candidate -isnot [string]){'Available'}else{'Unavailable'}
                return $candidate
            }catch{$manual.Result='Unavailable';throw}
        } {
            param($old,$next)
            if($manual.ConsentVersion -ceq $next){$manual.ConsentVersion='';return $true}
            Add-Type -AssemblyName System.Windows.Forms
            $answer=[Windows.Forms.MessageBox]::Show(("Update managed Cafe from {0} to {1} and open it? Choose No to open the current copy." -f $old,$next),
                'Verified Cafe Update',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,
                [Windows.Forms.MessageBoxDefaultButton]::Button2)
            return ($answer -eq [Windows.Forms.DialogResult]::Yes)
        } {
            param($selected,[ref]$dispatchOutcome)
            Assert-CoreMode $account.Parent
            if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){throw 'Close CS2 before opening managed Cafe.'}
            if($manual.Repeat -and $manual.Result -cin @('NoNewer','Unavailable')){
                Add-Type -AssemblyName System.Windows.Forms
                $message=if($manual.Result -ceq 'NoNewer'){'No newer eligible verified release was found. Cafe will reopen.'}else{'No verified update could be obtained. Cafe will reopen the retained version.'}
                $manual.Result=''
                [void][Windows.Forms.MessageBox]::Show($message,'Managed Cafe update')
            }
            $background=$null
            if(-not $manual.Repeat -and $manual.BackgroundFloor -and $manual.Allowed){
                $background=@{
                    Start={Start-CoreBackgroundStage $policy $manual.BackgroundFloor}
                    Poll={param($work) Read-CoreBackgroundStage $work}
                    Open={param($v,$source)
                        if((Get-CoreVersion $v) -le (Get-CoreVersion $manual.BackgroundFloor)){throw 'Background candidate is no longer above the trusted floor.'}
                        Open-CoreDesktopSlot $policy $v $source
                    }
                    Stop={param($work) Stop-CoreBackgroundStage $work}
                    Idle={
                        Assert-CoreMode $account.Parent
                        return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))
                    }
                }
            }
            Invoke-CoreLauncherChild $selected $windowLock $manual $background $dispatchOutcome
            } {
                Assert-CoreMode $account.Parent
                return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))
            }
            if($cycleResult -ceq 'PreviousKeptNoReopen'){
                $manual.Requested=$false;$manual.Accepted=$null
                Add-Type -AssemblyName System.Windows.Forms
                [void][Windows.Forms.MessageBox]::Show('Cafe could not confirm a safe startup. The previous verified release is retained. Open Cafe again when ready.','Managed Cafe recovery')
            }
        } {
            Assert-CoreMode $account.Parent
            return (-not [bool](Get-Process -Name cs2 -ErrorAction SilentlyContinue))
        }
    }finally{$script:CoreStartupProbe=$null;$lease.Dispose()}
}
Export-ModuleMember -Function Install-CafeGitHubCoreFirst,Start-CafeGitHubCoreDesktop
