#Requires -Version 5.1
# Native real disposable file/registry fixtures only; never the live uninstall key.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$install=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterInstall.psm1') -PassThru -DisableNameChecking
$review=Import-Module (Join-Path $PSScriptRoot 'CafeCenterStandaloneUninstallReview.psm1') -PassThru -DisableNameChecking
$utf=[Text.UTF8Encoding]::new($false)
function Check($Actual,[string]$Message){if(-not $Actual){throw $Message}}
function Hash([byte[]]$Bytes){& $install {param($b) Get-CenterInstallDigest $b} $Bytes}
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
function Run-UninstallFixture([bool]$Interrupted){
    $name='CafeCenterUninstallReview-'+[guid]::NewGuid().ToString('N')
    $root=Join-Path $base $name
    $profile=Join-Path $root 'profile';$programs=Join-Path $root 'Programs'
    $null=[IO.Directory]::CreateDirectory($profile);$null=[IO.Directory]::CreateDirectory($programs)
    $registry=$null;$parent=$null
    try{
        $bytes=$utf.GetBytes('# inert review companion')
        $next=$utf.GetBytes('# inert switched companion')
        $pin=Hash $bytes;$nextPin=Hash $next
        $installed=& $install {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $profile $programs $bytes $pin
        Check ($installed -ceq 'Installed') 'Native fixture install failed.'
        $switched=& $install {param($r,$p,$b,$h,$old,$oldHash) Switch-CenterAt $r $p $b $h $old $oldHash} $profile $programs $next $nextPin $bytes $pin
        Check ($switched -ceq 'Selected') 'Native fixture switch failed.'
        $c=& $review {param($r) Get-UninstallReviewContext $r} $root
        $helper=$utf.GetBytes('exit 3 # disarmed synthetic helper')
        [IO.File]::WriteAllBytes($c.Helper,$helper)
        $helperPin=Hash $helper
        $oldLink=[IO.File]::ReadAllBytes($c.Link);$linkHash=Hash $oldLink
        $version='2026.12.27.1'
        $sentinels=@{}
        foreach($leaf in @('DeviceSettings.json','Managed\runtime.bin','HomeRemote\Device.json','HomeRemote\StartupTask.fixture','HomeStarter\state.bin','ControlCenter\home-control.v1','ControlCenter\CafeControlCenter.ps1')){
            $p=Join-Path $profile $leaf
            if(-not [IO.File]::Exists($p)){
                $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p))
                [IO.File]::WriteAllText($p,'inert preserved fixture')
            }
            $sentinels[$p]=Hash ([IO.File]::ReadAllBytes($p))
        }
        $slot=Join-Path $c.Center ('Slots\'+$nextPin+'\CafeControlCenter.ps1')
        $sentinels[$slot]=Hash ([IO.File]::ReadAllBytes($slot))
        foreach($backup in [IO.Directory]::EnumerateFiles($c.Center,'previous-*.lnk.bak')){$sentinels[$backup]=Hash ([IO.File]::ReadAllBytes($backup))}
        $registry=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser,[Microsoft.Win32.RegistryView]::Registry64)
        $parent=$registry.CreateSubKey($c.RegistryParent)
        $foreign=$parent.CreateSubKey($c.RegistryLeaf)
        try{$foreign.SetValue('DisplayName','Foreign owner')}finally{$foreign.Dispose()}
        $result=& $review {param($r,$v,$h,$hp) Invoke-UninstallReview $r Register $v $h $hp} $root $version $nextPin $helperPin
        Check ($result -ceq 'RegistryConflict' -and -not [IO.File]::Exists($c.Journal)) 'Registration overwrote an unowned key.'
        $foreign=$parent.OpenSubKey($c.RegistryLeaf,$false)
        try{Check ($foreign.GetValue('DisplayName') -ceq 'Foreign owner') 'Foreign key changed.'}finally{$foreign.Dispose()}
        $parent.DeleteSubKey($c.RegistryLeaf,$false)
        $result=& $review {param($r,$v,$h,$hp) Invoke-UninstallReview $r Register $v $h $hp} $root $version $nextPin $helperPin
        Check ($result -ceq 'RegisteredReview') ('Native fixture registration failed: '+$result)
        $result=& $review {param($r,$v,$h,$hp) Invoke-UninstallReview $r Register $v $h $hp} $root $version $nextPin $helperPin
        Check ($result -ceq 'AlreadyRegistered') 'Repeated registration was not idempotent.'
        $key=$parent.OpenSubKey($c.RegistryLeaf,$true)
        try{
            Check ($key.GetValue('DisplayName') -ceq 'Cafe Control Center' -and $key.GetValue('DisplayVersion') -ceq $version -and
                $key.GetValue('NoModify') -eq 1 -and $key.GetValue('NoRepair') -eq 1 -and
                $key.GetValue('UninstallString').Contains($helperPin) -and $key.GetValue('UninstallString').Contains('StandaloneUninstallReview.ps1')) 'Closed Installed Apps metadata did not bind the helper.'
            $key.SetValue('ExtraForeign','keep')
        }finally{$key.Dispose()}
        $result=& $review {param($r) Invoke-UninstallReview $r Remove} $root
        Check ($result -ceq 'RegistryConflict' -and (Hash ([IO.File]::ReadAllBytes($c.Link))) -ceq $linkHash) 'Removal ignored foreign registry values.'
        $key=$parent.OpenSubKey($c.RegistryLeaf,$true);try{$key.DeleteValue('ExtraForeign')}finally{$key.Dispose()}
        [IO.File]::WriteAllText($c.Link,'Foreign link must survive')
        $result=& $review {param($r) Invoke-UninstallReview $r Remove} $root
        Check ($result -ceq 'ShortcutConflict' -and [IO.File]::ReadAllText($c.Link) -ceq 'Foreign link must survive') 'Removal ignored foreign shortcut.'
        [IO.File]::WriteAllBytes($c.Link,$oldLink)
        $pending=Join-Path $c.Center 'independent-enrollment.pending.v1'
        [IO.File]::WriteAllText($pending,'fixture pending')
        $result=& $review {param($r) Invoke-UninstallReview $r Remove} $root
        Check ($result -ceq 'RecoveryRequired' -and [IO.File]::Exists($c.Link)) 'Removal ignored pending independent transaction.'
        [IO.File]::Delete($pending)
        $lock=[IO.FileStream]::new($c.Gate,'Open','ReadWrite','None')
        try{
            $result=& $review {param($r) Invoke-UninstallReview $r Remove} $root
            Check ($result -ceq 'DeferredBusy') 'Removal ignored concurrent switch lock.'
        }finally{$lock.Dispose()}
        [IO.File]::AppendAllText($slot,'tamper')
        $result=& $review {param($r) Invoke-UninstallReview $r Remove} $root
        Check ($result -ceq 'ProofRequired') 'Removal ignored changed selected companion.'
        [IO.File]::WriteAllBytes($slot,$next)
        if($Interrupted){
            # Force the exact durable boundary after owned-link removal but
            # before registry deletion, without changing the transaction code.
            $boundary=& $review {
                param($r)
                $c=Get-UninstallReviewContext $r
                $gate=[IO.FileStream]::new($c.Gate,'Open','ReadWrite','None')
                try{
                    $record=Read-UninstallReviewJournal $c
                    $record.phase='Removing';Write-UninstallReviewJournal $c $record
                    return Remove-UninstallReviewExactLink $c $record
                }finally{$gate.Dispose()}
            } $root
            Check ($boundary -and -not [IO.File]::Exists($c.Link)) 'Exact interrupted native link deletion failed.'
        }
        $result=& $review {param($r) Invoke-UninstallReview $r Remove} $root
        Check ($result -ceq 'RemovedReview' -and -not [IO.File]::Exists($c.Link) -and -not $parent.OpenSubKey($c.RegistryLeaf,$false)) ('Standalone remove failed: '+$result)
        $result=& $review {param($r) Invoke-UninstallReview $r Remove} $root
        Check ($result -ceq 'AlreadyRemoved') 'Repeat removal was not idempotent.'
        foreach($p in $sentinels.Keys){Check ([IO.File]::Exists($p) -and (Hash ([IO.File]::ReadAllBytes($p))) -ceq $sentinels[$p]) ('Shared/pair/rollback fixture changed: '+[IO.Path]::GetFileName($p))}
        $receipt=& $review {param($r) Read-UninstallReviewJournal (Get-UninstallReviewContext $r)} $root
        Check ($receipt.phase -ceq 'Removed' -and (Hash ([Convert]::FromBase64String($receipt.linkBytes))) -ceq $linkHash) 'Removal lost retained owned shortcut receipt.'
    }finally{
        if($parent){
            # Cleanup only this unique disposable registry leaf and parent;
            # no recursive registry deletion, no installed-app key.
            $leaf=$parent.OpenSubKey('CafeLauncherControlCenter',$false)
            if($leaf){$empty=$leaf.SubKeyCount -eq 0;$leaf.Dispose();if($empty){$parent.DeleteSubKey('CafeLauncherControlCenter',$false)}}
            $emptyParent=$parent.SubKeyCount -eq 0;$parent.Dispose()
            if($emptyParent){$registry.DeleteSubKey(('Software\'+$name),$false)}
        }
        if($registry){$registry.Dispose()}
        $item=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
        if($item -and $item.Name -ceq $name -and $item.Parent.FullName.TrimEnd('\') -ieq $base -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
            Remove-Item -LiteralPath $item.FullName -Recurse -Force
        }
    }
}
$refused=$false
try{& $review {param($r) Get-UninstallReviewContext $r} (Join-Path $base 'NotAnUninstallReviewRoot') | Out-Null}catch{$refused=$true}
Check $refused 'Review accepted non-fixture path.'
Run-UninstallFixture $false
Run-UninstallFixture $true
'PASS: native standalone Control Center registration/removal fixture, exact foreign refusal, retained shared bytes and interruption recovery; no installed-app or live Cafe changes.'
