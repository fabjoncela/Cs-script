#Requires -Version 5.1
# Test-only adapter for a future genuine disposable Home enrollment host.
# Not a production entry, not bundled, and no direct invocation is supported.
function Get-CafeHostedReviewedStarterOffer($Receipt,[string]$Archive){
    Set-StrictMode -Version Latest
    $ErrorActionPreference='Stop'
    $keys='agentSha256,artifactId,artifactSha256,controllerSha256,homeSource,homeVersion,launcherSha256,manifestSha256,packageSha256,proofSha256,runAttempt,runId,source,version'
    if($Receipt -isnot [pscustomobject] -or @($Receipt.PSObject.Properties|Where-Object MemberType -ne NoteProperty).Count -or (@($Receipt.PSObject.Properties.Name|Sort-Object) -join ',') -cne $keys){throw 'Unexpected reviewed offer receipt.'}
    foreach($name in 'runId','runAttempt','artifactId'){if(($Receipt.$name -isnot [int] -and $Receipt.$name -isnot [long]) -or $Receipt.$name -le 0){throw 'Invalid reviewed artifact coordinates.'}}
    foreach($name in 'version','homeVersion'){if($Receipt.$name -isnot [string] -or $Receipt.$name -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z'){throw 'Invalid reviewed version.'}}
    if([version]$Receipt.version -le [version]'2026.12.23.1'){throw 'Legacy review candidate refused.'}
    foreach($name in 'source','homeSource'){if($Receipt.$name -isnot [string] -or $Receipt.$name -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Invalid reviewed source.'}}
    foreach($name in 'agentSha256','artifactSha256','controllerSha256','launcherSha256','manifestSha256','packageSha256','proofSha256'){if($Receipt.$name -isnot [string] -or $Receipt.$name -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid reviewed digest.'}}
    function Assert-ReviewPath([string]$Path,[switch]$Directory){
        if([IO.Path]::GetFullPath($Path) -ine $Path){throw 'Noncanonical reviewed input.'}
        for($cursor=$Path;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
            $a=[IO.File]::GetAttributes($cursor)
            if(($a -band [IO.FileAttributes]::ReparsePoint) -or (([bool]($a -band [IO.FileAttributes]::Directory)) -ne ($Directory -or $cursor -ine $Path))){throw 'Unexpected reviewed input path.'}
        }
    }
    Assert-ReviewPath $Archive
    $file=[IO.FileStream]::new($Archive,'Open','Read','Read');$sha=[Security.Cryptography.SHA256]::Create();$zip=$null
    try{
        if($file.Length -lt 1 -or $file.Length -gt 24MB -or [BitConverter]::ToString($sha.ComputeHash($file)).Replace('-','').ToLowerInvariant() -cne $Receipt.artifactSha256){throw 'Exact approved archive digest mismatch.'}
        $file.Position=0;Add-Type -AssemblyName System.IO.Compression
        $zip=[IO.Compression.ZipArchive]::new($file,[IO.Compression.ZipArchiveMode]::Read,$true)
        $expected=@{'cafe-starter-runtime.manifest.json'=@($Receipt.manifestSha256,8KB);'cafe-starter-runtime.zip'=@($Receipt.packageSha256,16MB);'runtime-proof.jsonl'=@($Receipt.proofSha256,4MB)}
        if($zip.Entries.Count -ne 3){throw 'Unexpected reviewed artifact inventory.'}
        $files=@{}
        foreach($entry in $zip.Entries){
            $leaf=$entry.FullName
            if($leaf -cnotin $expected.Keys -or $files.ContainsKey($leaf) -or $entry.Name -cne $leaf -or (($entry.ExternalAttributes -shr 16) -band 0xf000) -eq 0xa000){throw 'Linked, duplicate or unexpected reviewed asset.'}
            $spec=$expected[$leaf]
            if($entry.Length -lt 1 -or $entry.Length -gt $spec[1]){throw 'Reviewed asset exceeds bound.'}
            $stream=$entry.Open()
            try{
                $bytes=[byte[]]::new([int]$entry.Length)
                for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$stream.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){throw 'Truncated reviewed asset.'}}
                if($stream.ReadByte() -ne -1 -or [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant() -cne $spec[0]){throw 'Exact reviewed asset digest mismatch.'}
                $files[$leaf]=$bytes
            }finally{$stream.Dispose()}
        }
        return [pscustomobject]@{Coordinates=('{0}|{1}|{2}|{3}|{4}' -f $Receipt.version,$Receipt.source,$Receipt.manifestSha256,$Receipt.packageSha256,$Receipt.proofSha256);Files=$files}
    }finally{if($zip){$zip.Dispose()};$sha.Dispose();$file.Dispose()}
}

function Invoke-CafeHostedStarterMaintainerOffer($Receipt,[string]$FixtureRoot,$Boot,$Parent,[ValidateSet('Prepare','Trial')][string]$Action){
    Set-StrictMode -Version Latest
    $ErrorActionPreference='Stop'
    # This caller is only a reviewed, independently authenticated disposable
    # setup host. Reject the real user's account before touching paths/proofs.
    if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
       $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
       $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/cafe-starter-reviewed-first-acceptance.yml@refs/heads/main'){throw 'Reviewed hosted disposable workflow required.'}
    $id=[Security.Principal.WindowsIdentity]::GetCurrent();$process=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not [Environment]::UserInteractive -or $id.IsSystem -or $process.SessionId -eq 0 -or
           ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
           $local -cnotmatch '(?i)\\CafeStTest[a-f0-9]{8}\\AppData\\Local\z' -or $env:LOCALAPPDATA -ine $local -or
           [Threading.Thread]::CurrentThread.ApartmentState -ne 'STA'){throw 'Expected exact throwaway standard interactive owner.'}
        $owner=$id.User.Value
    }finally{$id.Dispose();$process.Dispose()}
    $programData=[Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    $fixture=[IO.Path]::GetFullPath($FixtureRoot)
    if($fixture -ine $FixtureRoot -or [IO.Path]::GetDirectoryName($fixture) -ine $programData -or [IO.Path]::GetFileName($fixture) -cnotmatch '\ACafeStarterFirstReviewedPilot-[a-f0-9]{32}\z'){throw 'Expected reviewed hosted input directory.'}
    $offer=Get-CafeHostedReviewedStarterOffer $Receipt (Join-Path $fixture 'starter-artifact.zip')
    $managed=Join-Path $local 'CafeLauncher\Managed'
    # Never create a boot object or substitute a fake proof. The future genuine
    # setup harness obtains it from the already independently attested native
    # controller's held route, after verified standard-user Home enrollment.
    if(-not $Boot -or $Boot.Status -cne 'BootRuntimeVerifiedHeld' -or -not $Boot.Slot -or $Boot.Slot.Status -cne 'RetainedProofVerifiedHeld' -or $Boot.Slot.Family -cne 'Home' -or
       $Boot.HandoffLock -isnot [IO.FileStream] -or -not $Boot.HandoffLock.CanWrite -or $Boot.HandoffLock.Name -ine (Join-Path $managed 'github-home-handoff.lock') -or
       $Boot.Record.owner -cne $owner -or $Boot.Record.controller -cne $Receipt.controllerSha256 -or $Boot.Slot.Version -cne $Receipt.homeVersion -or $Boot.Slot.SourceSha -cne $Receipt.homeSource -or
       $Boot.StillOwnsRoute -isnot [scriptblock] -or -not (& $Boot.StillOwnsRoute) -or ($Boot.PSObject.Properties['UpdateTrial'] -and $Boot.UpdateTrial) -or ($Boot.PSObject.Properties['ControllerReview'] -and $Boot.ControllerReview)){throw 'Genuine held Home authority required.'}
    # Hold only the exact existing retained inputs; do not read pairing or raw config.
    foreach($item in @(@{Path=$Boot.Slot.AgentPath;Pin=$Receipt.agentSha256},@{Path=$Boot.Slot.LauncherPath;Pin=$Receipt.launcherSha256})){
        $held=@($Boot.Slot.Handles|Where-Object {$_ -is [IO.FileStream] -and $_.CanRead -and -not $_.CanWrite -and $_.Name -ieq $item.Path})
        if($held.Count -ne 1 -or $held[0].Length -lt 1 -or $held[0].Length -gt 16MB){throw 'Exact retained Home payload lease missing.'}
        $h=$held[0];$sha=[Security.Cryptography.SHA256]::Create();$pos=$h.Position
        try{$h.Position=0;if([BitConverter]::ToString($sha.ComputeHash($h)).Replace('-','').ToLowerInvariant() -cne $item.Pin){throw 'Exact reviewed Home payload changed.'}}
        finally{$h.Position=$pos;$sha.Dispose()}
    }
    Add-Type -AssemblyName System.Windows.Forms
    if($Parent -isnot [Windows.Forms.Form] -or -not $Parent.Visible -or -not $Parent.IsHandleCreated -or $Parent.Handle -eq [IntPtr]::Zero){throw 'Visible local confirmation owner required.'}
    $controllerPath=Join-Path $managed 'entry\CafeManagedUpdateHost.exe'
    for($cursor=$controllerPath;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
        if(([IO.File]::GetAttributes($cursor) -band [IO.FileAttributes]::ReparsePoint) -or (($cursor -ine $controllerPath) -ne [IO.Directory]::Exists($cursor))){throw 'Unsafe exact controller path.'}
    }
    $controller=[IO.FileStream]::new($controllerPath,'Open','Read','Read');$controllerHash=[Security.Cryptography.SHA256]::Create()
    try{
        if($controller.Length -lt 1 -or $controller.Length -gt 32MB -or [BitConverter]::ToString($controllerHash.ComputeHash($controller)).Replace('-','').ToLowerInvariant() -cne $Receipt.controllerSha256){throw 'Exact approved controller image changed.'}

    if(-not (& $Boot.StillOwnsRoute)){throw 'Held route changed before consent.'}
    if($Action -ceq 'Trial'){
        if(-not $Boot.PSObject.Properties['StarterReviewedPilotTrial'] -or $Boot.StarterReviewedPilotTrial -isnot [scriptblock]){throw 'Exact private review trial unavailable.'}
        # Actual private controller callback shows its own distinct default-No
        # native dialog and revalidates the protected exact dormant seed.
        return (& $Boot.StarterReviewedPilotTrial $Parent $offer.Coordinates)
    }
    if(-not $Boot.PSObject.Properties['StarterReviewPrepare'] -or $Boot.StarterReviewPrepare -isnot [scriptblock]){throw 'Exact private review preparation unavailable.'}
    $base=Join-Path $local 'CafeLauncher\StarterReviewInput';$directory=Join-Path $base ([guid]::NewGuid().ToString('N'))
    $owned=$false
    try{
        if(-not [IO.Directory]::Exists($base)){$null=New-Item -Path $base -ItemType Directory -ErrorAction Stop}
        for($p=$base;$p;$p=[IO.Path]::GetDirectoryName($p)){if(([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) -or -not [IO.Directory]::Exists($p)){throw 'Unsafe review destination.'}}
        $null=New-Item -Path $directory -ItemType Directory -ErrorAction Stop;$owned=$true
        foreach($name in $offer.Files.Keys){
            $writer=[IO.FileStream]::new((Join-Path $directory $name),'CreateNew','Write','None')
            try{$bytes=$offer.Files[$name];$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
        }
        if(-not (& $Boot.StillOwnsRoute)){throw 'Held route changed before consent.'}
        # The reviewed controller shows default-No local preparation approval.
        # No synthetic consent response, AlreadyApproved override or UI click.
        return (& $Boot.StarterReviewPrepare $Parent $offer.Coordinates $directory)
    }finally{
        if($owned){
            try{
                for($cursor=$directory;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
                    if(([IO.File]::GetAttributes($cursor) -band [IO.FileAttributes]::ReparsePoint) -or -not [IO.Directory]::Exists($cursor)){throw 'Review scratch path changed.'}
                }
                foreach($name in $offer.Files.Keys){
                    $p=Join-Path $directory $name
                    if([IO.File]::Exists($p) -and -not ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint)){[IO.File]::Delete($p)}
                }
                [IO.Directory]::Delete($directory,$false)
            }catch{} # Never recurse or delete unfamiliar contents.
        }
    }
    }finally{$controllerHash.Dispose();$controller.Dispose()}
}
