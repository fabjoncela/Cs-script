#Requires -Version 5.1
# Exact maintainer-reviewed paired baseline executor. NOT bundled or an
# automatic entry point. Only invoke after independent proof of installed
# matching .20 health, explicit owner authorization, and graceful idle yield.
. (Join-Path $PSScriptRoot 'Read-CafePairedStarterBaselineReview.ps1')
. (Join-Path $PSScriptRoot 'Invoke-CafeHostedStarterMaintainerOffer.ps1')

function Invoke-CafePairedStarterBaselineReview {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Prepare','Trial')][string]$Phase)
    Set-StrictMode -Version Latest;$ErrorActionPreference='Stop'
    # No caller-selected path, image, version, coordinate, owner or command.
    if($Phase -cnotin @('Prepare','Trial') -or $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $PSVersionTable.PSEdition -cne 'Desktop' -or
       [Threading.Thread]::CurrentThread.ApartmentState -ne [Threading.ApartmentState]::STA -or -not [Environment]::UserInteractive){return 'ReviewNotAuthorized'}
    # The real controller owns idle/route/pair policy as well; this earlier
    # read-only check is conservative and never closes the user's game.
    if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
    $id=[Security.Principal.WindowsIdentity]::GetCurrent();$process=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.IsSystem -or -not $id.IsAuthenticated -or $process.SessionId -eq 0 -or ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return 'ReviewNotAuthorized'}
        $owner=$id.User.Value
    }finally{$process.Dispose();$id.Dispose()}
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local -or $env:LOCALAPPDATA -ine $local){return 'ReviewNotAuthorized'}
    $root=Join-Path $local 'CafeLauncher';$managed=Join-Path $root 'Managed';$center=Join-Path $root 'ControlCenter';$pins=Get-CafePairedStarterBaselinePins
    $ccFile=$null;$trust=$null;$stage=$null;$ps=$null;$runspace=$null;$owned=[Collections.Generic.List[string]]::new();$handles=[Collections.Generic.List[IO.FileStream]]::new()
    function Assert-ReviewFixedPath([string]$Path,[switch]$Directory){
        if([IO.Path]::GetFullPath($Path) -ine $Path){throw 'Review path not canonical.'}
        for($cursor=$Path;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
            $a=[IO.File]::GetAttributes($cursor)
            if(($a -band [IO.FileAttributes]::ReparsePoint) -or (([bool]($a -band [IO.FileAttributes]::Directory)) -ne ($Directory -or $cursor -ine $Path))){throw 'Unexpected reviewed path.'}
        }
    }
    try{
        Assert-ReviewFixedPath $root -Directory;Assert-ReviewFixedPath $center -Directory
        # Only the independently verified unchanged .19/.20 companion bytes.
        # Digest slot first; an existing unrelated slot is never substituted.
        $ccPath=Join-Path $center ('Slots\'+$pins.companion+'\CafeControlCenter.ps1')
        if([IO.Directory]::Exists($ccPath)){return 'ControllerBindingUnavailable'}
        if(-not [IO.File]::Exists($ccPath)){$ccPath=Join-Path $center 'CafeControlCenter.ps1'}
        Assert-ReviewFixedPath $ccPath
        $ccFile=[IO.FileStream]::new($ccPath,'Open','Read','Read')
        $sha=[Security.Cryptography.SHA256]::Create()
        try{
            if($ccFile.Length -lt 1 -or $ccFile.Length -gt 128KB -or [BitConverter]::ToString($sha.ComputeHash($ccFile)).Replace('-','').ToLowerInvariant() -cne $pins.companion){return 'ControllerBindingUnavailable'}
            $ccFile.Position=0;$bytes=[byte[]]::new([int]$ccFile.Length)
            for($i=0;$i -lt $bytes.Length;$i+=$n){$n=$ccFile.Read($bytes,$i,$bytes.Length-$i);if($n -lt 1){return 'ControllerBindingUnavailable'}}
        }finally{$sha.Dispose()}
        # Reuse the existing exact verified local binding reader, no new
        # receipt, permission expansion or protected config output.
        . ([scriptblock]::Create([Text.UTF8Encoding]::new($false,$true).GetString($bytes))) -NoShow
        $trust=Get-CafeCenterBoundHomeTrust $root
        if(-not $trust -or $trust.Owner -cne $owner -or $trust.Controller -cne $pins.controller -or $trust.Path -ine (Join-Path $managed 'entry\CafeManagedUpdateHost.exe')){return 'ControllerBindingUnavailable'}
        $resources=Read-CafePairedStarterBaselineControllerResources $trust.Held
        $receipt=[pscustomobject]@{version=$pins.version;source=$pins.source;runId=$pins.runId;runAttempt=$pins.runAttempt;artifactId=$pins.artifactId;artifactSha256=$pins.artifactSha256;
            manifestSha256=$pins.manifestSha256;packageSha256=$pins.packageSha256;proofSha256=$pins.proofSha256;controllerSha256=$pins.controller;homeVersion=$pins.homeVersion;homeSource=$pins.homeSource;agentSha256=$pins.agent;launcherSha256=$pins.launcher}
        $reviewBase=Join-Path $root 'StarterReviewInput';$archive=Join-Path $reviewBase 'approved-baseline-2026.12.23.3.zip'
        # The maintainer independently verified and staged this exact archive;
        # nothing here is sourced from a dashboard, URL or a user-pasted hash.
        $offer=Get-CafeHostedReviewedStarterOffer $receipt $archive
        Assert-ReviewFixedPath (Join-Path $managed 'github-home-handoff.lock')
        if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
        # Same bounded native resource extraction/lease discipline as the
        # verified companion, with a fixed private review target, not a general
        # controller operation. Hold every exact source until the dialog returns.
        $candidateStage=Join-Path $center ('.starter-review-'+[guid]::NewGuid().ToString('N'))
        if([IO.Directory]::Exists($candidateStage) -or [IO.File]::Exists($candidateStage)){return 'ReviewNotAuthorized'}
        $acl=[Security.AccessControl.DirectorySecurity]::new();$acl.SetAccessRuleProtection($true,$false)
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($owner),'FullControl','ContainerInherit, ObjectInherit','None','Allow'))
        [void][IO.Directory]::CreateDirectory($candidateStage,$acl)
        $stage=$candidateStage
        Assert-ReviewFixedPath $stage -Directory
        foreach($name in $resources.Keys){
            $p=Join-Path $stage $name;$item=$resources[$name]
            $out=[IO.FileStream]::new($p,'CreateNew','Write','None');$owned.Add($p)
            try{$out.Write($item.Bytes,0,$item.Bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
            Assert-ReviewFixedPath $p
            $lease=[IO.FileStream]::new($p,'Open','Read','Read');$handles.Add($lease)
            if((Get-CafeCenterExactDigest $lease 2MB) -cne $item.Sha256){return 'ReviewNotAuthorized'}
        }
        # Fresh STA runspace keeps imports separate from the maintainer and the
        # actual owner Agent. Native local dialogs are never answered by code.
        $runspace=[RunspaceFactory]::CreateRunspace();$runspace.ApartmentState='STA';$runspace.ThreadOptions='ReuseThread';$runspace.Open()
        $ps=[PowerShell]::Create();$ps.Runspace=$runspace
        $pinsFunction=(Get-Command Get-CafePairedStarterBaselinePins -CommandType Function).ScriptBlock.Ast.Extent.Text
        $bootFunction=(Get-Command Test-CafePairedStarterBaselineBoot -CommandType Function).ScriptBlock.Ast.Extent.Text
        $null=$ps.AddScript({
            param($ModulePath,$Owner,$Controller,$Pair,$Local,$Phase,$Offer,$PinsFunction,$BootFunction)
            $ErrorActionPreference='Stop';Set-StrictMode -Version Latest
            . ([scriptblock]::Create($PinsFunction));. ([scriptblock]::Create($BootFunction))
            if(Get-Process -Name cs2 -ErrorAction SilentlyContinue){return 'DeferredBusy'}
            $m=Import-Module -Name $ModulePath -PassThru -DisableNameChecking
            $boot=$null;$parent=$null;$inputDir=$null
            try{
                # Do not create or simulate a Boot. The real route opener must
                # obtain the existing held handoff, protected receipt and slot.
                $boot=Open-CafeCommittedGitHubHomeAtSignIn -PairedUserSid $Owner -AuthenticatedControllerSha256 $Controller -InspectOnly
                if($boot -is [string]){return 'HeldHomeBootUnavailable'}
                if(-not (Test-CafePairedStarterBaselineBoot $boot @{Owner=$Owner;Controller=$Controller} $Local)){return 'HeldHomeBootUnavailable'}
                $samePair=& $m {param($expect) $ctx=Get-CafeHomeSignInJournalContext; (Get-CafeControllerPairDigest $ctx) -ceq $expect} $Pair
                if($samePair -isnot [bool] -or -not $samePair -or -not (& $boot.StillOwnsRoute)){return 'HeldHomeBootUnavailable'}
                Add-Type -AssemblyName System.Windows.Forms
                Add-Type -AssemblyName System.Drawing
                $parent=New-Object Windows.Forms.Form
                $parent.Text='Private reviewed Home Starter baseline';$parent.StartPosition='CenterScreen';$parent.ClientSize=New-Object Drawing.Size(410,105)
                $label=New-Object Windows.Forms.Label;$label.Text='Review the actual local Home Starter consent. The unpublished trial is separate from production Enable.';$label.SetBounds(12,12,385,70);$parent.Controls.Add($label)
                $parent.Show();$parent.Refresh()
                if($Phase -ceq 'Prepare'){
                    $base=Join-Path $Local 'CafeLauncher\StarterReviewInput';$new=Join-Path $base ([guid]::NewGuid().ToString('N'))
                    $null=New-Item -Path $new -ItemType Directory -ErrorAction Stop;$inputDir=$new
                    foreach($name in $Offer.Files.Keys){$writer=[IO.FileStream]::new((Join-Path $inputDir $name),'CreateNew','Write','None');try{$content=$Offer.Files[$name];$writer.Write($content,0,$content.Length);$writer.Flush($true)}finally{$writer.Dispose()}}
                    return (& $m {param($b,$p,$c,$d) Invoke-CafeManagedStarterFirstUseSettings $b $p -PreparePilot -ReviewedCoordinates $c -ReviewedDirectory $d} $boot $parent $Offer.Coordinates $inputDir)
                }
                return (& $m {param($b,$p,$c) Invoke-CafeManagedStarterFirstUseSettings $b $p -ReviewedPilotTrial -ReviewedCoordinates $c} $boot $parent $Offer.Coordinates)
            }finally{
                if($parent){$parent.Close();$parent.Dispose()}
                if($inputDir){try{
                    for($cursor=$inputDir;$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){
                        if(([IO.File]::GetAttributes($cursor) -band [IO.FileAttributes]::ReparsePoint) -or -not [IO.Directory]::Exists($cursor)){throw 'Reviewed input path changed.'}
                    }
                    foreach($name in $Offer.Files.Keys){$p=Join-Path $inputDir $name;if([IO.File]::Exists($p) -and -not ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint)){[IO.File]::Delete($p)}}
                    [IO.Directory]::Delete($inputDir,$false)
                }catch{}}
                if($boot -and $boot -isnot [string]){$boot.Dispose()}
            }
        }.ToString()).AddArgument((Join-Path $stage 'CafeManagedGitHubHomeSignIn.psm1')).AddArgument($owner).AddArgument($pins.controller).AddArgument($trust.Pair).AddArgument($local).AddArgument($Phase).AddArgument($offer).AddArgument($pinsFunction).AddArgument($bootFunction)
        $rows=@($ps.Invoke())
        if($ps.InvocationStateInfo.State -ne [Management.Automation.PSInvocationState]::Completed -or $ps.Streams.Error.Count -or $rows.Count -ne 1 -or $rows[0] -isnot [string]){return 'ReviewUnconfirmed'}
        return [string]$rows[0]
    }catch{return 'ReviewUnconfirmed'}
    finally{
        if($ps){$ps.Dispose()};if($runspace){$runspace.Dispose()}
        foreach($h in $handles){$h.Dispose()}
        foreach($p in $owned){try{Assert-ReviewFixedPath $p;[IO.File]::Delete($p)}catch{}}
        if($stage){try{Assert-ReviewFixedPath $stage -Directory;[IO.Directory]::Delete($stage,$false)}catch{}}
        if($trust){$trust.Held.Dispose()};if($ccFile){$ccFile.Dispose()}
        # No forced agent/game stop or restart. The maintainer independently
        # observes result and restores normal verified Agent route separately.
    }
}
