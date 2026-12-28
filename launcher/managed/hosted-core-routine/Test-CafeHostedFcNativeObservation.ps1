#Requires -Version 5.1
# Exact comparator observer and actual native helper on private desktop only.
# Does not launch an installed Cafe, change the active desktop, or admit a release.
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Invoke-HostedCoreMatchedStartupTrial.ps1'))
$match=[regex]::Match($source,'(?s)Add-Type -TypeDefinition @"\r?\n(.*?)\r?\n"@\}')
if(-not $match.Success){throw 'Exact observer source missing.'}
if(-not ('CafeHostedMatchedWindowNativeV1' -as [type])){Add-Type -TypeDefinition $match.Groups[1].Value}
if(-not [CafeHostedMatchedWindowNativeV1]::IsExactFcClass(('CafeFcSplash'+('a'*32)))){throw 'Exact class refused.'}
foreach($bad in 'CafeFcSplash',('CafeFcSplash'+('A'*32)),('CafeFcSplash'+('a'*31)),('Other'+('a'*32)),('CafeFcSplash'+('g'*32))){if([CafeHostedMatchedWindowNativeV1]::IsExactFcClass($bad)){throw 'Wrong native class accepted.'}}
if([CafeHostedMatchedWindowNativeV1]::ObserveFcBeforeMain(0) -cne 'Unavailable' -or [CafeHostedMatchedWindowNativeV1]::ObserveMainOwner([IntPtr]::Zero,0) -cne 'Unavailable'){throw 'Wrong native PID/handle accepted.'}
$tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Observer source parse failed.'}
$keyFunctions=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-ExactNativeFcProcessKey'},$true))
if($keyFunctions.Count -ne 1){throw 'Exact creation identity helper missing.'}
. ([scriptblock]::Create($keyFunctions[0].Extent.Text))
$time=[DateTime]::UtcNow;$row=[pscustomobject]@{ProcessId=42;CreationDate=$time};$proc=[pscustomobject]@{Id=42;StartTime=$time;HasExited=$false}
if(-not (Get-ExactNativeFcProcessKey $row $proc)){throw 'Exact creation identity refused.'}
$proc.StartTime=$time.AddMilliseconds(100);if(Get-ExactNativeFcProcessKey $row $proc){throw 'Recycled PID accepted.'}
$proc.StartTime=$time;$proc.Id=43;if(Get-ExactNativeFcProcessKey $row $proc){throw 'Wrong PID accepted.'}
$proc.Id=42;$proc.HasExited=$true;if(Get-ExactNativeFcProcessKey $row $proc){throw 'Exited process accepted.'}
$fixture=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\CafeNativeSplashReview.cs'))
$helper=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\CafeManagedFcSplash.cs'))
$anchor='      WaitForPaint(clock);'
if([regex]::Matches($fixture,[regex]::Escape($anchor)).Count -ne 1){throw 'Native fixture paint anchor changed.'}
$fixture=$fixture.Replace($anchor,$anchor+[Environment]::NewLine+'      var observation=CafeHostedMatchedWindowNativeV1.ObserveFcBeforeMain((uint)Process.GetCurrentProcess().Id);Need(observation=="ObservedBeforeMain","native popup observation failed "+observation);')
$title='Text="Cafe isolated exact managed helper review"'
if([regex]::Matches($fixture,[regex]::Escape($title)).Count -ne 1){throw 'Native fixture title anchor changed.'}
$fixture=$fixture.Replace($title,'Text="CafeLauncher | CS2 Setup Center"')
$main='Need(MainHandle()==main.Handle,"main HWND identity changed");'
if([regex]::Matches($fixture,[regex]::Escape($main)).Count -ne 1){throw 'Native fixture main anchor changed.'}
$fixture=$fixture.Replace($main,$main+'Need(CafeHostedMatchedWindowNativeV1.ObserveMainOwner(main.Handle,(uint)Process.GetCurrentProcess().Id)=="Ownerless","exact native main owner not observed");Need(CafeHostedMatchedWindowNativeV1.ObserveFcBeforeMain((uint)Process.GetCurrentProcess().Id)!="ObservedBeforeMain","late or simultaneous popup accepted as earlier");')
$temp=Join-Path ([IO.Path]::GetTempPath()) ('CafeFcObservationFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($temp)
try{
    $code=Join-Path $temp 'Exact.cs';$observer=Join-Path $temp 'Observer.cs';$exe=Join-Path $temp 'Exact.exe'
    [IO.File]::WriteAllText($code,$fixture+[Environment]::NewLine+$helper,[Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText($observer,$match.Groups[1].Value,[Text.UTF8Encoding]::new($false))
    $csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo /target:exe /r:System.Drawing.dll /r:System.Windows.Forms.dll /out:$exe $code $observer
    if($LASTEXITCODE -ne 0){throw 'Exact observer native fixture compilation failed.'}
    & $exe
    if($LASTEXITCODE -ne 0){throw 'Exact observer private-desktop fixture failed.'}
    'PASS: exact native popup HWND class/title/PID/hidden owner/noncloaked in-monitor bounds observed before the actual ownerless modal main; late/simultaneous not accepted.'
}finally{
    if([IO.Path]::GetDirectoryName($temp) -ieq [IO.Path]::GetTempPath().TrimEnd('\') -and (Split-Path $temp -Leaf) -cmatch '^CafeFcObservationFixture-[a-f0-9]{32}$'){
        foreach($leaf in 'Exact.cs','Observer.cs','Exact.exe'){$file=Join-Path $temp $leaf;if(Test-Path -LiteralPath $file){[IO.File]::Delete($file)}}
        [IO.Directory]::Delete($temp,$false)
    }
}
