#Requires -Version 5.1
# Tests only disposable signed data, a harmless BAT GUI body and a stage
# timeout child. No real launch, profile, desktop, scheduling, or network.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedCoreLaunchUpdate.psm1') -Force -DisableNameChecking -PassThru
$installer=Import-Module (Join-Path $PSScriptRoot 'CafeManagedFirstInstall.psm1') -DisableNameChecking -PassThru
$managed=Join-Path $repo 'home-remote\managed'
$boot=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$core=Import-Module (Join-Path $managed 'CafeManagedCore.psm1') -DisableNameChecking -PassThru
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$raw=Join-Path $base ('CafeForegroundFixture-'+[guid]::NewGuid().ToString('N'))
$local=Join-Path $raw 'fake\Local'
$parent=Join-Path $local 'CafeLauncher'
$root=Join-Path $parent 'Managed'
$flag=Join-Path $raw 'observed.txt'
$v1='2026.12.19.71';$v2='2026.12.19.72'
$u=[Text.UTF8Encoding]::new($false)
$e=[string][char]13+[char]10
$envSaved=@{Local=$env:LOCALAPPDATA;Test=$env:CAFE_LAUNCHER_TEST_MODE;Managed=$env:CAFE_MANAGED_LAUNCH;Verified=$env:CAFE_SHARED_VERIFIED_PAYLOAD}
function Assert-Flag($condition,[string]$message){if(-not $condition){throw $message}}
function Hash([string]$p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Run-Cycle([scriptblock]$Stage,[scriptblock]$Ask,[scriptblock]$Idle,[bool]$Rollback=$false){
    [IO.File]::Delete($flag)
    & $module {
        param($p,$stage,$ask,$idle,$open,$rollback)
        Invoke-CafeCoreLaunchCycle $p $stage $ask $idle $open $rollback
    } $plan $Stage $Ask $Idle $launch $Rollback
}
try{
    [void][IO.Directory]::CreateDirectory($parent)
    $env:LOCALAPPDATA=$local
    $env:CAFE_LAUNCHER_TEST_MODE=$null
    $env:CAFE_MANAGED_LAUNCH=$null
    $env:CAFE_SHARED_VERIFIED_PAYLOAD=$null
    $priv=Join-Path $raw 'fixture-only-key.xml'
    $pub=Join-Path $raw 'fixture-public.xml'
    $options=New-Object Security.Cryptography.CspParameters(24)
    $options.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
    $key=New-Object Security.Cryptography.RSACryptoServiceProvider(2048,$options)
    try{
        [IO.File]::WriteAllText($priv,$key.ToXmlString($true),$u)
        [IO.File]::WriteAllText($pub,$key.ToXmlString($false),$u)
    }finally{$key.Dispose()}
    $generation=Join-Path $raw 'generation'
    $null=& $boot {
        param($r,$g,$s,$p)
        New-CafeManagedBootstrapBundle -SharedEntry -SourceDirectory $r -OutputDirectory $g -SigningKeyPath $s -PublicKeyPath $p
    } $repo $generation $priv $pub
    $source=Join-Path $raw 'source'
    [void][IO.Directory]::CreateDirectory($source)
    $stock=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
    $m='# POWERSHELL_GUI'+$e
    $header=$stock.Substring(0,$stock.IndexOf($m)+$m.Length)
    $header=[regex]::Replace($header,"try \{ Add-Type -AssemblyName System\.Windows\.Forms; \[void\]\[System\.Windows\.Forms\.MessageBox\]::Show\(\x24msg,'CafeLauncher Startup Error'\) \} catch \{\}",'')
    $releases=@{}
    foreach($version in @($v1,$v2)){
        $txt=$header+'# CAFE_RELEASE='+$version+$e+'# CAFE_HOME_REMOTE_V1'+$e+'# CAFE_SHARED_MANAGED_V1'+$e+
            ('[IO.File]::WriteAllText($env:CAFE_FOREGROUND_FIXTURE,''{0}'')' -f $version)+$e
        [IO.File]::WriteAllText((Join-Path $source 'cafe.bat'),$txt,$u)
        $dir=Join-Path $raw ('release-'+$version)
        $null=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -SourceDirectory $source -OutputDirectory $dir -SigningKeyPath $priv -PublicKeyPath $pub
        $releases[$version]=$dir
    }
    [IO.File]::Delete($priv)
    $pin=Hash $pub
    $setup=& $installer {
        param($r,$runtime,$gen,$key,$pin,$v)
        Install-CafeFirstCoreAtRoot -Root $r -RuntimeDirectory $runtime -GenerationDirectory $gen -PublisherBytes $key -PublisherPin $pin -Version $v -CanActivate {$true}
    } $root $releases[$v1] $generation ([IO.File]::ReadAllBytes($pub)) $pin $v1
    Assert-Flag ($setup -ceq 'Installed') 'Disposable signed baseline did not install.'
    $plan=[pscustomobject]@{Root=$root;Pin=$pin;Resolver=(Hash (Join-Path $generation 'Resolve-CafeSharedEntry.ps1'));
        EntryPin=(Hash (Join-Path $root 'entry\verified-cafe.bat'))}
    $launch={
        param($path)
        $info=& $module {param($p) Get-CafeCoreLaunchInfo $p} $path
        $info.EnvironmentVariables['CAFE_FOREGROUND_FIXTURE']=$flag
        $info.EnvironmentVariables['TEMP']=$raw
        $p=[Diagnostics.Process]::Start($info)
        try{
            if(-not $p.WaitForExit(10000)){try{$p.Kill()}catch{};throw 'Harmless BAT did not finish.'}
            return ($p.ExitCode -eq 0 -and [IO.File]::Exists($flag))
        }finally{$p.Dispose()}
    }.GetNewClosure()
    $claims=@{Consent=0}
    $r=Run-Cycle {param($r) @{Status='CheckUnavailable'}} {throw 'Offline must never prompt.'} {$true}
    Assert-Flag ($r.Status -ceq 'Closed' -and $r.UpdateStatus -ceq 'CheckUnavailable' -and [IO.File]::ReadAllText($flag) -ceq $v1) 'Offline did not use confirmed original.'
    $r=Run-Cycle {throw 'Busy case must not stage.'} {throw 'Busy case must not prompt.'} {$false}
    Assert-Flag ($r.Status -ceq 'Closed' -and $r.UpdateStatus -ceq 'DeferredBusy' -and [IO.File]::ReadAllText($flag) -ceq $v1) 'Busy did not launch baseline.'
    $incoming=$releases[$v2]
    $stage={
        param($r)
        & $core {
            param($r,$incoming)
            Stage-CafeManagedRelease -Root $r -CoreOnly -ManifestPath (Join-Path $incoming 'cafe-core-runtime.manifest.json') -SignaturePath (Join-Path $incoming 'cafe-core-runtime.manifest.sig') -PackagePath (Join-Path $incoming 'cafe-core-runtime.zip')
        } $r $incoming
    }.GetNewClosure()
    $deny={param($old,$new) $claims.Consent++; if($old -cne $v1 -or $new -cne $v2){throw 'Prompt bound to wrong version.'};return $false}.GetNewClosure()
    $r=Run-Cycle $stage $deny {$true}
    Assert-Flag ($r.UpdateStatus -ceq 'UpdateDeclined' -and $claims.Consent -eq 1 -and [IO.File]::ReadAllText($flag) -ceq $v1) 'No did not keep baseline.'
    $accept={
        param($old,$new)
        $claims.Consent++
        if($old -cne $v1 -or $new -cne $v2){throw 'Prompt bound to wrong version.'}
        # Approval must hold exact reviewed candidate through activation.
        $probe=$null
        try{$probe=[IO.FileStream]::new((Join-Path $root ('versions\'+$new+'\manifest.sig')),'Open','Write','ReadWrite');throw 'Candidate signature was not held.'}
        catch [IO.IOException]{if(($_.Exception.HResult -band 65535) -ne 32){throw}}
        finally{if($probe){$probe.Dispose()}}
        return $true
    }.GetNewClosure()
    $r=Run-Cycle $stage $accept {$true}
    Assert-Flag ($r.UpdateStatus -ceq 'Updated' -and $claims.Consent -eq 2 -and [IO.File]::ReadAllText($flag) -ceq $v2) ('Yes did not launch verified candidate: '+$r.UpdateStatus)
    $r=Run-Cycle {throw 'Rollback must not contact source.'} {throw 'Rollback must not offer new releases.'} {$true} $true
    Assert-Flag ($r.UpdateStatus -ceq 'RolledBack' -and [IO.File]::ReadAllText($flag) -ceq $v1) ('Verified previous launch failed: '+$r.UpdateStatus)
    $r=Run-Cycle $stage {$true} {$true}
    Assert-Flag ($r.UpdateStatus -ceq 'DowngradeRejected' -and [IO.File]::ReadAllText($flag) -ceq $v1) 'Rollback high-water allowed replay.'
    [IO.File]::WriteAllText((Join-Path $parent 'DeviceSettings.json'),'{"Environment":"HomePC"}',$u)
    $r=Run-Cycle {throw 'Home Mode is not eligible.'} {throw 'Home Mode is not eligible.'} {$true}
    Assert-Flag ($r.Status -ceq 'NotEligible' -and -not [IO.File]::Exists($flag)) 'Core route ran in Home Mode.'
    $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $slow=[Diagnostics.ProcessStartInfo]::new($exe,'-NoProfile -NonInteractive -Command "Start-Sleep -Seconds 30"')
    $slow.UseShellExecute=$false;$slow.CreateNoWindow=$true
    $slow.RedirectStandardInput=$true;$slow.RedirectStandardOutput=$true;$slow.RedirectStandardError=$true
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $hung=& $module {param($i) Invoke-CafeCoreStageChild $i 250} $slow
    Assert-Flag ($hung.Status -ceq 'CheckUnavailable' -and $clock.Elapsed.TotalSeconds -lt 5) 'Stage child timeout was not bounded.'
    'PASS: real signed launch on offline/busy/no, exact Yes, protected staged files, signed rollback and high-water, Home exclusion and bounded stage-only child.'
}finally{
    $env:LOCALAPPDATA=$envSaved.Local;$env:CAFE_LAUNCHER_TEST_MODE=$envSaved.Test
    $env:CAFE_MANAGED_LAUNCH=$envSaved.Managed;$env:CAFE_SHARED_VERIFIED_PAYLOAD=$envSaved.Verified
    if([IO.Directory]::Exists($raw)){
        $item=Get-Item -LiteralPath $raw -Force
        if($item.Parent.FullName -ine $base -or $item.Name -cnotmatch '^CafeForegroundFixture-[a-f0-9]{32}$' -or
            ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing to clean outside disposable fixture.'}
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
