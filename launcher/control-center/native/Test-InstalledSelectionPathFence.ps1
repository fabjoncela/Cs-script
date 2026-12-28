#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $base ('CafeInstalledSelectionFenceFixture-'+[guid]::NewGuid().ToString('N'))
$exe=Join-Path $root 'fence-fixture.exe'
try{
    $null=[IO.Directory]::CreateDirectory($root)
    $sources=@('InstalledSelectionPathFence.cs','InstalledSelectionPathFenceFixture.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
    & $csc /nologo /target:exe "/out:$exe" @sources
    if($LASTEXITCODE){throw 'Installed selection fence fixture compilation failed.'}
    & $exe $root
    if($LASTEXITCODE){throw 'Installed selection fence fixture failed.'}
}finally{
    if([IO.Path]::GetDirectoryName($root) -ieq $base -and [IO.Path]::GetFileName($root) -cmatch '\ACafeInstalledSelectionFenceFixture-[a-f0-9]{32}\z' -and
        [IO.Directory]::Exists($root) -and ([IO.File]::GetAttributes($root)-band [IO.FileAttributes]::ReparsePoint) -eq 0){
        foreach($name in @('ancestor','ancestor-moved')){
            $parent=Join-Path $root $name
            $leaf=Join-Path $parent 'leaf'
            $file=Join-Path $leaf 'module.psm1'
            if([IO.File]::Exists($file)){[IO.File]::Delete($file)}
            if([IO.Directory]::Exists($leaf)){[IO.Directory]::Delete($leaf,$false)}
            if([IO.Directory]::Exists($parent)){[IO.Directory]::Delete($parent,$false)}
        }
        $bundle=Join-Path $root 'bundle'
        if([IO.Directory]::Exists($bundle) -and ([IO.File]::GetAttributes($bundle)-band [IO.FileAttributes]::ReparsePoint) -eq 0){
            foreach($i in 0..20){
                $row=Join-Path $bundle ('row-'+$i.ToString('D2')+'.bin')
                if([IO.File]::Exists($row)){[IO.File]::Delete($row)}
            }
            [IO.Directory]::Delete($bundle,$false)
        }
        if([IO.File]::Exists($exe)){[IO.File]::Delete($exe)}
        [IO.Directory]::Delete($root,$false)
    }
}
