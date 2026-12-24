#Requires -Version 5.1
# Separately authenticated private-pilot UI source. The stock BAT, ordinary
# update/install paths, and the dashboard cannot invoke this host.
[CmdletBinding()]
param([ValidateSet('Show','Enable','Disable','Remove')][string]$Choice='Show',[switch]$IndependentlyReviewed)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Get-CafeHomeStarterPilotPackageHash {
    return '15da56539c9d655946ed15b59358b16017a1b7678c3ae91330e3122a84594a9f'
}

function Initialize-CafeHomeStarterPilotWindowsSecurity {
    # The pinned Settings closure opens the existing DPAPI pairing through
    # ConvertTo-SecureString. A fresh Windows UI host must not depend on
    # module autoloading or a module found on the user's PSModulePath.
    if($PSVersionTable.PSEdition -cne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or
       $PSVersionTable.PSVersion.Minor -ne 1){return $false}
    $systemPs=[IO.Path]::Combine([Environment]::SystemDirectory,'WindowsPowerShell\v1.0')
    if($PSHOME -ine $systemPs){return $false}
    $manifest=[IO.Path]::Combine($systemPs,'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1')
    try{
        # Global within this Windows PowerShell host, reachable by the nested
        # verified modules after this initialization function returns.
        $modules=@(Microsoft.PowerShell.Core\Import-Module -Name $manifest -Global -PassThru -ErrorAction Stop)
        if($modules.Count -ne 1 -or $modules[0].Path -ine $manifest){return $false}
        $export=$modules[0].ExportedCmdlets['ConvertTo-SecureString']
        $command=Microsoft.PowerShell.Core\Get-Command -Name 'ConvertTo-SecureString' -ListImported -ErrorAction Stop
        if($command -isnot [Management.Automation.CmdletInfo] -or $export -isnot [Management.Automation.CmdletInfo] -or
           $command.ImplementingType -ne $export.ImplementingType -or
           $command.ImplementingType.FullName -cne 'Microsoft.PowerShell.Commands.ConvertToSecureStringCommand' -or
           -not $command.ImplementingType.Assembly.GlobalAssemblyCache){return $false}
        if($command.Module -and $command.Module.Path -ieq $manifest){return $true}
        # A pristine RunspaceFactory Windows PowerShell 5.1 runspace already
        # registers the genuine security snap-in; its CmdletInfo.Module.Path
        # can be empty even after the exact manifest was imported. The matched
        # implementing type must be the same as the pinned manifest export.
        return ($null -eq $command.Module -and $command.ModuleName -ceq 'Microsoft.PowerShell.Security' -and
            $command.PSSnapIn -and $command.PSSnapIn.Name -ceq 'Microsoft.PowerShell.Security')
    }catch{return $false}
}

# The authenticated Settings host owns this allowlist. It is not a general
# uninstaller and is never imported into the ordinary launcher or task.
function Initialize-CafePilotRemovalNative {
    if('CafeStarterPilotRemoval' -as [type]){return}
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class CafeStarterPilotRemoval {
    [StructLayout(LayoutKind.Sequential)]
    private struct Info {
        public uint Attributes, CreatedLow, CreatedHigh, AccessedLow, AccessedHigh,
            WrittenLow, WrittenHigh, Volume, SizeHigh, SizeLow, Links, IdHigh, IdLow;
    }
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern SafeFileHandle CreateFileW(string path, uint access, uint share,
        IntPtr security, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern bool GetFileInformationByHandle(SafeFileHandle file, out Info info);
    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern bool SetFileInformationByHandle(SafeFileHandle file, int kind, ref byte value, uint size);

    // Like the managed Desktop rollback, delete the verified file object,
    // not a possibly replaced name. Hold each ancestor against rename and
    // reject junctions/reparse points and hard-linked leaf files.
    public static bool DeleteExact(string path, byte[] expected) {
        var dirs = new List<SafeFileHandle>();
        try {
            var parents = new Stack<string>();
            for (string p = Path.GetDirectoryName(path); p != null && p != Path.GetPathRoot(p); p = Path.GetDirectoryName(p))
                parents.Push(p);
            foreach (string p in parents) {
                var d = CreateFileW(p, 0x80, 3, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
                dirs.Add(d);
                Info di;
                if (d.IsInvalid || !GetFileInformationByHandle(d, out di) ||
                    (di.Attributes & 0x410) != 0x10) return false;
            }
            using (var f = CreateFileW(path, 0x80010000, 0, IntPtr.Zero, 3, 0x00200000, IntPtr.Zero)) {
                Info i;
                if (f.IsInvalid || !GetFileInformationByHandle(f, out i) ||
                    (i.Attributes & 0x410) != 0 || i.Links != 1 ||
                    i.SizeHigh != 0 || i.SizeLow != expected.Length) return false;
                using (var stream = new FileStream(f, FileAccess.Read)) {
                    for (int n = 0; n < expected.Length; n++)
                        if (stream.ReadByte() != expected[n]) return false;
                    if (stream.ReadByte() != -1) return false;
                    byte disposition = 1;
                    return SetFileInformationByHandle(f, 4, ref disposition, 1);
                }
            }
        } finally {
            for (int n = dirs.Count - 1; n >= 0; n--) dirs[n].Dispose();
        }
    }
}
'@
}

function Read-CafePilotRemovalFile($Boot,[string]$Path,[int]$Limit) {
    $present=& $Boot {param($p) Test-ArtifactExists $p} $Path
    if(-not $present){return $null}
    $safe=& $Boot {param($p) Resolve-Artifact $p $false} $Path
    $f=[IO.FileStream]::new($safe,'Open','Read','Read')
    try{
        if(-not [CafeBootstrapIdentity]::SingleRegular($f.SafeFileHandle) -or $f.Length -gt $Limit){
            throw 'Unexpected Starter removal file identity or size.'
        }
        $reader=[IO.BinaryReader]::new($f,[Text.Encoding]::UTF8,$true)
        try{$bytes=$reader.ReadBytes([int]$f.Length)}finally{$reader.Dispose()}
        if($bytes.Length -ne $f.Length -or $f.ReadByte() -ne -1){throw 'Starter file changed.'}
        return ,$bytes
    }finally{$f.Dispose()}
}

function Invoke-CafePilotRemovalFiles($Boot,[string]$Root,[string]$ExePin,$LifecyclePins,[scriptblock]$DeleteOne,[switch]$InspectOnly) {
    # Caller holds authenticated owner/pair, durable Off, and the three
    # existing Settings/loop/lifecycle fences. InspectOnly is a read-only
    # status probe: it never invokes a deletion callback or changes files.
    if($InspectOnly -and $DeleteOne){throw 'Inspection cannot accept a deletion callback.'}
    if(-not $InspectOnly -and -not $DeleteOne){throw 'A verified deletion callback is required.'}
    $Root=& $Boot {param($p) Resolve-Artifact $p $true} $Root
    if([IO.Path]::GetFileName($Root) -cne 'StartBroker' -or $ExePin -cnotmatch '\A[a-f0-9]{64}\z'){
        throw 'Invalid Starter cleanup boundary.'
    }
    $marker=Read-CafePilotRemovalFile $Boot (Join-Path $Root 'StarterOff') 128
    if($null -eq $marker -or [Text.Encoding]::UTF8.GetString($marker) -cne 'Disabled locally.'){
        throw 'Durable local Off is required before cleanup.'
    }
    $items=[ordered]@{}
    $items.Add('CafeHomeStartBroker.exe',@{Limit=16MB;Pin=$ExePin})
    foreach($name in @('starter-consent.bin','starter-scoped.json','starter-lifecycle.bin')){
        $items.Add($name,@{Limit=4096;Pin=$null})
    }
    $expected=@('broker\CafeHomeStartBrokerApproval.psm1','broker\CafeHomeStarterLifecycle.psm1',
        'broker\CafeHomeStarterNative.psm1','managed\CafeManagedCore.psm1','managed\CafeManagedBootstrapProvision.psm1')
    if(@($LifecyclePins).Count -ne $expected.Count){throw 'Unexpected lifecycle inventory.'}
    foreach($pin in $LifecyclePins){
        if($pin.Path -cnotin $expected -or $pin.Sha256 -cnotmatch '\A[a-f0-9]{64}\z'){
            throw 'Unexpected lifecycle file pin.'
        }
        $items.Add(('AgentLifecycle\'+$pin.Path),@{Limit=2MB;Pin=$pin.Sha256})
    }
    $ledger=Join-Path $Root 'UsedRequests'
    if(& $Boot {param($p) Test-ArtifactExists $p} $ledger){
        $ledger=& $Boot {param($p) Resolve-Artifact $p $true} $ledger
        $entries=@([IO.Directory]::EnumerateFileSystemEntries($ledger)|Select-Object -First 4097)
        if($entries.Count -gt 4096){throw 'Unexpected Starter receipt inventory.'}
        foreach($entry in $entries){
            $leaf=[IO.Path]::GetFileName($entry)
            if($leaf -cmatch '\A[a-f0-9]{64}\.used\z'){
                $items.Add(('UsedRequests\'+$leaf),@{Limit=8;Pin=$null})
            }
        }
    }
    # Read every candidate before deleting any. Unknown names are never
    # followed or removed, even from the Starter subtree.
    $inventory=[ordered]@{}
    foreach($item in $items.GetEnumerator()){
        $path=Join-Path $Root $item.Key
        $bytes=Read-CafePilotRemovalFile $Boot $path $item.Value.Limit
        if($null -eq $bytes){continue}
        if($item.Value.Pin -and (& $Boot {param($b) Get-ArtifactHash $b} $bytes) -cne $item.Value.Pin){
            throw 'A pinned Starter file changed; leave it for review.'
        }
        if($item.Key.StartsWith('UsedRequests\',[StringComparison]::Ordinal) -and
           $bytes.Length -ne 0 -and [Text.Encoding]::UTF8.GetString($bytes) -cne 'consumed'){
            throw 'Unrecognized Starter receipt; leave it for review.'
        }
        $inventory.Add($path,$bytes)
    }
    if($inventory.Count -eq 0){return 'AlreadyRemoved'}
    if($InspectOnly){return 'RemovalIncomplete'}
    foreach($item in $inventory.GetEnumerator()){
        if((& $DeleteOne $item.Key $item.Value) -isnot [bool]){return 'RemovalIncomplete'}
        # Confirm absence as well as the callback result. A lost result leaves
        # an already deleted file absent, and the next explicit retry skips it.
        if(& $Boot {param($p) Test-ArtifactExists $p} $item.Key){return 'RemovalIncomplete'}
    }
    return 'Removed'
}

function Test-CafePilotRemovalAuthority([string]$PublisherPin,[string]$AgentPin) {
    $v=Open-HomeStarterSettingsClosure
    if(-not $v){return $false}
    try{
        # Signed Settings authority is independent of whether the helper EXE
        # still exists. This also permits recovery after an interrupted removal.
        return (& $v.Module {
            param($pin,$agent)
            $paths=Get-CafeStarterSettingsPaths
            $actor=Get-CafeStarterCurrentIdentity
            if(-not (Test-CafeStarterDesktop $actor.Session)){return $false}
            $policy=Read-CafeStarterSettingsPolicy $paths.Root $pin $actor.Owner $agent
            return ((Get-CafeStarterPairTag $paths.Home) -ceq $policy.pairTag)
        } $PublisherPin $AgentPin)
    }catch{return $false}
    finally{foreach($handle in $v.Leases){$handle.Dispose()}}
}

function Invoke-CafePilotStarterRemoval($OwnerWindow,[string]$PublisherPin,[string]$AgentPin,$LifecyclePins) {
    # Do not even offer destructive consent without authenticated ownership.
    if(-not (Test-CafePilotRemovalAuthority $PublisherPin $AgentPin)){return 'Unavailable'}
    try{
        $message='Remove Home Starter only? Phone Start Agent will be turned off first. Cafe, pairing, the ordinary Home Agent and its existing Windows sign-in task will stay unchanged. If any Starter file is in use, retry after it releases the file. The existing Off confirmation appears next.'
        if([Windows.Forms.MessageBox]::Show($OwnerWindow,$message,'Remove Home Starter','YesNo','Question','Button2') -ne [Windows.Forms.DialogResult]::Yes){return 'NotApproved'}
    }catch{return 'Unavailable'}

    # Reuse the existing Off transaction (including its default-No consent,
    # durable barrier and best-effort scoped revoke); never use the full token.
    $off=Invoke-HomeStarterSettingsChoiceFromWindow 'Disable' $OwnerWindow
    if($off -cnotin @('LocalOffRevoked','LocalOffRemoteUnconfirmed')){return $off}
    $remote=if($off -ceq 'LocalOffRevoked'){'Revoked'}else{'RemoteUnconfirmed'}
    $v=Open-HomeStarterSettingsClosure
    if(-not $v){return ('LocalOffRemovalIncomplete'+$remote)}
    $context=$null
    try{
        Initialize-CafePilotRemovalNative
        $context=& $v.Module {
            param($pin,$agent)
            $leases=[Collections.Generic.List[IDisposable]]::new()
            $accepted=$false
            try{
                $paths=Get-CafeStarterSettingsPaths
                $actor=Get-CafeStarterCurrentIdentity
                $facts=Get-CafeStarterVerifiedSettingsBinding $paths $actor $pin $agent -AllowOff
                if($facts.LocalPhase -cne 'Off'){return 'RemovalIncomplete'}
                $gate=Enter-CafeStarterSettingsFence $paths.Root
                if(-not $gate){return 'RemovalBusy'}
                $leases.Add($gate)
                # The durable Off must remain present for old native hosts and
                # the unchanged tray's startup. Hold its exact record and
                # ownership proof against replacement until cleanup completes.
                foreach($leaf in @('StarterOff','starter-publisher.xml','starter-settings.json','starter-settings.sig')){
                    $p=& $script:Boot {param($r,$n) Resolve-Artifact (Join-Path $r $n) $false} $paths.Root $leaf
                    $f=[IO.FileStream]::new($p,'Open','Read','Read')
                    $leases.Add($f)
                    if(-not [CafeBootstrapIdentity]::SingleRegular($f.SafeFileHandle)){return 'RemovalIncomplete'}
                }
                $barrier=& $script:Boot {param($r) return ,(Read-Artifact (Join-Path $r 'StarterOff') 128)} $paths.Root
                if([Text.Encoding]::UTF8.GetString($barrier) -cne 'Disabled locally.'){return 'RemovalIncomplete'}
                $facts=Get-CafeStarterVerifiedSettingsBinding $paths $actor $pin $agent -AllowOff
                if($facts.LocalPhase -cne 'Off'){return 'RemovalIncomplete'}
                $policy=Read-CafeStarterSettingsPolicy $paths.Root $pin $actor.Owner $agent
                $pairPath=& $script:Boot {param($h) Resolve-Artifact (Join-Path $h 'Device.json') $false} $paths.Home
                $pair=[IO.FileStream]::new($pairPath,'Open','Read','Read')
                $leases.Add($pair)
                if(-not [CafeBootstrapIdentity]::SingleRegular($pair.SafeFileHandle)){return 'RemovalIncomplete'}
                $null=Get-CafeStarterSettingsPairConfig $pair $policy.pairTag $policy.origin
                foreach($leaf in @('starter-loop.lock','starter-lifecycle.lock')){
                    $p=& $script:Boot {param($r,$n) Resolve-Artifact (Join-Path $r $n) $false $true} $paths.Root $leaf
                    try{$f=[IO.FileStream]::new($p,'OpenOrCreate','ReadWrite','None')}catch [IO.IOException]{return 'RemovalBusy'}
                    $leases.Add($f)
                    if(-not [CafeBootstrapIdentity]::SingleRegular($f.SafeFileHandle)){return 'RemovalIncomplete'}
                }
                $now=Get-CafeStarterVerifiedSettingsBinding $paths $actor $pin $agent -AllowOff
                if($now.LocalPhase -cne 'Off' -or $now.PairTag -cne $facts.PairTag){return 'RemovalIncomplete'}
                $accepted=$true
                return @{Root=$paths.Root;Boot=$script:Boot;ExePin=$policy.starterSha256;Leases=$leases}
            }catch{return 'RemovalIncomplete'}
            finally{if(-not $accepted){for($n=$leases.Count-1;$n -ge 0;$n--){$leases[$n].Dispose()}}}
        } $PublisherPin $AgentPin
        if($context -is [string]){return ('LocalOff'+$context+$remote)}
        if($context -isnot [hashtable]){return ('LocalOffRemovalIncomplete'+$remote)}
        # Call the host's fixed cleanup in its own scope; the verified module
        # returns the still-held authority and fences, not arbitrary callbacks.
        $delete={param($p,$b) [CafeStarterPilotRemoval]::DeleteExact($p,$b)}
        $result=Invoke-CafePilotRemovalFiles $context.Boot $context.Root $context.ExePin $LifecyclePins $delete
        return ('LocalOff'+$result+$remote)
    }catch{return ('LocalOffRemovalIncomplete'+$remote)}
    finally{
        if($context -is [hashtable]){for($n=$context.Leases.Count-1;$n -ge 0;$n--){$context.Leases[$n].Dispose()}}
        foreach($handle in $v.Leases){$handle.Dispose()}
    }
}

function Get-CafePilotRemovalStatusText([string]$Status) {
    if($Status -cmatch '\ALocalOff(?:Removed|AlreadyRemoved)Revoked\z'){return 'Home Starter removed. Phone Start Agent was revoked on the dashboard. Cafe and pairing are unchanged.'}
    if($Status -cmatch '\ALocalOff(?:Removed|AlreadyRemoved)RemoteUnconfirmed\z'){return 'Home Starter removed locally. Dashboard revocation was not confirmed. Cafe and pairing are unchanged.'}
    if($Status -cmatch '\ALocalOffRemoval(?:Busy|Incomplete)'){
        $detail=if($Status.EndsWith('RemoteUnconfirmed',[StringComparison]::Ordinal)){' Dashboard revocation was not confirmed.'}else{''}
        return ('Phone Start Agent is off locally. Removal is incomplete. Let the helper exit; if needed, Quit the tray normally, then retry Remove Home Starter.'+$detail)
    }
    switch -CaseSensitive ($Status){
        'LocalOffRevoked' {return 'Phone Start Agent is off locally and revoked on the dashboard.'}
        'LocalOffRemoteUnconfirmed' {return 'Phone Start Agent is off locally. Dashboard revocation was not confirmed.'}
        'RecordsPreparedNotStarted' {return 'Consent saved. The verified helper has not been started.'}
        'NotApproved' {return 'No further changes approved.'}
        'DeferredBusy' {return 'Home Starter is busy. Try again.'}
        default {return 'Could not verify or complete the operation. No removal was confirmed.'}
    }
}

function Open-CafeHomeStarterPilotControl([string]$RequestedChoice,$OwnerWindow) {
    $held=$null
    try{
        $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $local -or $local -ine $env:LOCALAPPDATA){return 'NotEligible'}
        $root=Join-Path $local 'CafeLauncher\HomeRemote'
        $PackageHash=Get-CafeHomeStarterPilotPackageHash
        $path=Join-Path $root ('HomeRemote-'+$PackageHash+'.ps1')
        if(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($path))).DriveType -ne [IO.DriveType]::Fixed){return 'Unavailable'}
        for($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)){
            if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){return 'Unavailable'}
        }
        $held=[IO.FileStream]::new($path,'Open','Read','Read')
        if($held.Length -lt 1 -or $held.Length -gt 1MB){return 'Unavailable'}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($held)).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        if($actual -cne $PackageHash){return 'Unavailable'}
        $held.Position=0
        $reader=[IO.StreamReader]::new($held,[Text.UTF8Encoding]::new($false,$true),$false,4096,$true)
        try{$source=$reader.ReadToEnd()}finally{$reader.Dispose()}
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
        if($errors.Count){return 'Unavailable'}
        $names=@('Test-HomeManagedSafeItem','Get-HomeManagedFileDigest','Get-HomeManagedSetupPublisherPin',
                 'Get-HomeStarterPinnedModuleSet','Get-HomeStarterSettingsClosurePins','Open-HomeStarterSettingsClosure','Get-HomeStarterSettingsOffer',
                 'Invoke-HomeStarterSettingsChoiceFromWindow')
        foreach($name in $names){
            $match=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name},$false))
            if($match.Count -ne 1){return 'Unavailable'}
            # Only fixed leaf definitions from the independently pinned agent.
            # Never run its Configure body, Start agent handler, or ordinary updater.
            . ([ScriptBlock]::Create($match[0].Extent.Text))
        }
        if(-not (Initialize-CafeHomeStarterPilotWindowsSecurity)){return 'Unavailable'}
        $offer=Get-HomeStarterSettingsOffer
        if($RequestedChoice -ceq 'Remove'){
            return (Invoke-CafePilotStarterRemoval $OwnerWindow (Get-HomeManagedSetupPublisherPin) $PackageHash (Get-HomeStarterPinnedModuleSet))
        }
        if($RequestedChoice -ceq 'Show'){
            # A separate local pilot Settings dialog keeps the frozen, signed
            # HomeRemote bytes and the existing Windows sign-in task untouched.
            $OwnerWindow.Text='Cafe Home Starter Settings'
            $OwnerWindow.StartPosition='CenterScreen'
            $OwnerWindow.ClientSize=New-Object Drawing.Size(560,180)
            $status=New-Object Windows.Forms.Label
            $status.Location=New-Object Drawing.Point(15,65)
            $status.Size=New-Object Drawing.Size(530,95)
            $status.Text='Control only the optional phone Start Agent helper. Your normal Home Agent and pairing stay unchanged.'
            $OwnerWindow.Controls.Add($status)
            $offButton=New-Object Windows.Forms.Button
            $offButton.Location=New-Object Drawing.Point(15,15)
            $offButton.Size=New-Object Drawing.Size(250,36)
            $offButton.Text=if($offer -ceq 'CanRequestOptIn'){'Allow phone Start Agent'}else{'Turn off phone Start Agent'}
            $offButton.Tag=if($offer -ceq 'CanRequestOptIn'){'Enable'}else{'Disable'}
            $offButton.Enabled=$offer -cin @('CanRequestOptIn','CanDisableLocally')
            $OwnerWindow.Controls.Add($offButton)
            $removeButton=New-Object Windows.Forms.Button
            $removeButton.Location=New-Object Drawing.Point(280,15)
            $removeButton.Size=New-Object Drawing.Size(265,36)
            $removeButton.Text='Remove Home Starter'
            $removeButton.Enabled=Test-CafePilotRemovalAuthority (Get-HomeManagedSetupPublisherPin) $PackageHash
            $OwnerWindow.Controls.Add($removeButton)
            $offButton.Add_Click({
                $outcome=Invoke-HomeStarterSettingsChoiceFromWindow ([string]$offButton.Tag) $OwnerWindow
                $status.Text=Get-CafePilotRemovalStatusText $outcome
                if($outcome -ceq 'RecordsPreparedNotStarted'){
                    $offButton.Tag='Disable';$offButton.Text='Turn off phone Start Agent'
                }
                if($outcome -cin @('LocalOffRevoked','LocalOffRemoteUnconfirmed')){$offButton.Enabled=$false}
            })
            $removeButton.Add_Click({
                $outcome=Invoke-CafePilotStarterRemoval $OwnerWindow (Get-HomeManagedSetupPublisherPin) $PackageHash (Get-HomeStarterPinnedModuleSet)
                $status.Text=Get-CafePilotRemovalStatusText $outcome
                if($outcome -cmatch '\ALocalOff(?:Removed|AlreadyRemoved|RemovalBusy|RemovalIncomplete)'){$offButton.Enabled=$false}
            })
            $null=$OwnerWindow.ShowDialog()
            return 'Closed'
        }
        if(($RequestedChoice -ceq 'Enable' -and $offer -ceq 'CanRequestOptIn') -or
           ($RequestedChoice -ceq 'Disable' -and $offer -ceq 'CanDisableLocally')){
            return (Invoke-HomeStarterSettingsChoiceFromWindow $RequestedChoice $OwnerWindow)
        }
        return 'Unavailable'
    }catch{return 'Unavailable'}
    finally{if($held){$held.Dispose()}}
}

# This switch records that the separate provisioner verified the reviewed host
# and staged bundle. It cannot replace signed local policy, native readiness
# checks, or the default-No consent dialog owned by the pinned Settings closure.
if(-not $IndependentlyReviewed -or $Choice -cnotin @('Show','Enable','Disable','Remove') -or
   $env:CAFE_LAUNCHER_TEST_MODE -ceq '1' -or $env:CAFE_MANAGED_LAUNCH -ceq '1' -or
   $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq '1' -or -not [Environment]::UserInteractive -or
   [Threading.Thread]::CurrentThread.ApartmentState -ne [Threading.ApartmentState]::STA){return 'NotEligible'}
$ownerWindow=$null
try{
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    $ownerWindow=New-Object Windows.Forms.Form
    $ownerWindow.Text='Cafe Home Starter pilot'
    $ownerWindow.TopMost=$true
    return (Open-CafeHomeStarterPilotControl $Choice $ownerWindow)
}catch{return 'Unavailable'}
finally{if($ownerWindow){$ownerWindow.Dispose()}}
