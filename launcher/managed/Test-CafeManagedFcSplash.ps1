#Requires -Version 5.1
# Actual private-desktop native HWND fixture, no desktop switch or installed app.
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$temp=Join-Path ([IO.Path]::GetTempPath()) ('CafeFcSplashFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($temp)
try{
    $fixture=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeNativeSplashReview.cs'))
    $helper=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeManagedFcSplash.cs'))
    $src=Join-Path $temp 'Exact.cs';$exe=Join-Path $temp 'Exact.exe'
    [IO.File]::WriteAllText($src,$fixture+[Environment]::NewLine+$helper,[Text.UTF8Encoding]::new($false))
    $csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $earlySource=Join-Path $PSScriptRoot '..\..\home-remote\managed\native\CafeHomeNativeEarlySplash.cs'
    & $csc /nologo /target:exe /define:CAFE_EARLY_SPLASH_FIXTURE /r:System.Drawing.dll /r:System.Windows.Forms.dll /out:$exe $src $earlySource
    if($LASTEXITCODE -ne 0){throw 'Exact splash fixture compilation failed.'}
    & $exe
    if($LASTEXITCODE -ne 0){throw 'Native private-desktop FC splash fixture failed.'}
}finally{
    if([IO.Path]::GetDirectoryName($temp) -ieq [IO.Path]::GetTempPath().TrimEnd('\') -and (Split-Path $temp -Leaf) -cmatch '^CafeFcSplashFixture-[a-f0-9]{32}$'){
        foreach($leaf in 'Exact.cs','Exact.exe'){$file=Join-Path $temp $leaf;if(Test-Path -LiteralPath $file){[IO.File]::Delete($file)}}
        [IO.Directory]::Delete($temp,$false)
    }
}
