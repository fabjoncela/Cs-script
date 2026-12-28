#Requires -Version 5.1
# Construct only inside an independently authenticated core installer. No
# setup paths or bytes are accepted from the installed runtime or network.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Closure=@(
    'launcher\managed\CafeManagedCoreLaunchUpdate.psm1',
    'launcher\managed\Stage-CafeManagedCoreLaunchUpdate.ps1',
    'launcher\managed\CafeManagedCoreUpdate.psm1',
    'home-remote\managed\CafeManagedCore.psm1',
    'home-remote\managed\CafeManagedGitHub.psm1'
)
function Read-CafeForegroundLocal([string]$Path){
    if($Path -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or [IO.Path]::GetFullPath($Path) -ine $Path -or
        ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path))).DriveType -ne [IO.DriveType]::Fixed){throw 'Invalid foreground closure path.'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $flags=[IO.File]::GetAttributes($p)
        if(($flags -band [IO.FileAttributes]::ReparsePoint) -or
           ([bool]($flags -band [IO.FileAttributes]::Directory) -ne ($p -ine $Path))){throw 'Redirected foreground closure.'}
    }
    $file=[IO.FileStream]::new($Path,'Open','Read','Read')
    try{
        if($file.Length -lt 1 -or $file.Length -gt 256KB){throw 'Invalid foreground helper size.'}
        $data=[byte[]]::new([int]$file.Length)
        for($at=0;$at -lt $data.Length;$at+=$n){
            $n=$file.Read($data,$at,$data.Length-$at)
            if($n -lt 1){throw 'Incomplete foreground closure.'}
        }
        return ,$data
    }finally{$file.Dispose()}
}
function Get-CafeForegroundDigest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function New-CafeManagedForegroundPlan {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$AuthenticatedSourceRoot,
          [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$OwnerSid,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$PublisherPin,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ResolverPin,
          [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$StableLauncherPin)
    $files=[ordered]@{}
    $pins=[ordered]@{}
    foreach($relative in $script:Closure){
        $bytes=Read-CafeForegroundLocal (Join-Path $AuthenticatedSourceRoot $relative)
        $files.Add($relative,$bytes)
        $pins.Add($relative,(Get-CafeForegroundDigest $bytes))
    }
    $definitions=($script:Closure|ForEach-Object{"'"+$_+"'='"+$pins[$_]+"'"}) -join ';'
    # This code is part of the exact installed router bytes. No external policy
    # file can choose a replacement operator or change a pin after setup.
    $bootstrap=@'
$ErrorActionPreference='Stop'
$held=[Collections.Generic.List[IO.FileStream]]::new()
try{
 $local=[Environment]::GetFolderPath('LocalApplicationData')
 if(!$local -or $local -ine $env:LOCALAPPDATA -or ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($local))).DriveType -ne [IO.DriveType]::Fixed){exit 31}
 $base=Join-Path $local 'CafeLauncher\Managed\foreground'
 $pins=@{__LEAVES__}
 foreach($leaf in $pins.Keys){
  $f=Join-Path $base $leaf
  for($x=$f;$x;$x=[IO.Path]::GetDirectoryName($x)){
   $a=[IO.File]::GetAttributes($x)
   if(($a -band [IO.FileAttributes]::ReparsePoint) -or ([bool]($a -band [IO.FileAttributes]::Directory) -ne ($x -ine $f))){exit 31}
  }
  $h=[IO.FileStream]::new($f,'Open','Read','Read')
  $held.Add($h)
  if($h.Length -lt 1 -or $h.Length -gt 256KB){exit 31}
  $s=[Security.Cryptography.SHA256]::Create()
  try{$actual=[BitConverter]::ToString($s.ComputeHash($h)).Replace('-','').ToLowerInvariant()}finally{$s.Dispose()}
  if($actual -cne $pins[$leaf]){exit 31}
 }
 $m=Import-Module -LiteralPath (Join-Path $base 'launcher\managed\CafeManagedCoreLaunchUpdate.psm1') -DisableNameChecking -Force -PassThru
 $r=& $m {Start-CafeManagedCoreWithUpdate -OwnerSid '__SID__' -IndependentPublisherPin '__PUB__' -StableResolverPin '__RES__' -StableLauncherSha256 '__BAT__' -IndependentStageScriptSha256 '__CHILD__'}
 if($r.Status -ceq 'Closed'){exit 0}
 exit 31
}catch{exit 31}finally{foreach($h in $held){$h.Dispose()}}
'@
    # Import-Module only has -Name in Windows PowerShell 5.1; the validated,
    # absolute path has no wildcard or search step.
    $bootstrap=$bootstrap.Replace('Import-Module -LiteralPath','Import-Module -Name').Replace('__LEAVES__',$definitions)
    $bootstrap=$bootstrap.Replace('__SID__',$OwnerSid).Replace('__PUB__',$PublisherPin).Replace('__RES__',$ResolverPin)
    $bootstrap=$bootstrap.Replace('__BAT__',$StableLauncherPin).Replace('__CHILD__',$pins['launcher\managed\Stage-CafeManagedCoreLaunchUpdate.ps1'])
    # Normalize the encoded program so building from a Windows checkout with
    # CRLF conversions does not change the installed route digest.
    $bootstrap=$bootstrap.Replace(([string][char]13+[char]10),[string][char]10)
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($bootstrap,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Generated Cafe foreground bootstrap did not parse.'}
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($bootstrap))
    $invocation='"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -EncodedCommand '+$encoded
    if($invocation.Length -gt 7800){throw 'Foreground launcher exceeds the Windows command-line budget.'}
    $e=[string][char]13+[char]10
    $bytes=[Text.Encoding]::ASCII.GetBytes((('@echo off',$invocation,'@exit /b %ERRORLEVEL%','') -join $e))
    return [pscustomobject]@{Router=$bytes;RouterSha256=(Get-CafeForegroundDigest $bytes);Files=$files;Pins=$pins}
}
function Copy-CafeManagedForegroundClosure {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$StagedRoot,[Parameter(Mandatory)]$Plan)
    if($StagedRoot -cnotmatch '\\\.managed-stage-[a-f0-9]{32}\\CafeLauncher\\Managed\z' -or
       -not [IO.Directory]::Exists($StagedRoot)){throw 'Foreground closure only installs into a fresh first-install stage.'}
    for($p=$StagedRoot;$p;$p=[IO.Path]::GetDirectoryName($p)){
        $a=[IO.File]::GetAttributes($p)
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or -not ($a -band [IO.FileAttributes]::Directory)){
            throw 'Foreground stage is redirected.'
        }
    }
    $target=Join-Path $StagedRoot 'foreground'
    if([IO.Directory]::Exists($target) -or [IO.File]::Exists($target)){throw 'Foreground closure already exists.'}
    if($Plan.Files.Count -ne $script:Closure.Count){throw 'Unexpected foreground closure.'}
    foreach($relative in $script:Closure){
        $bytes=$Plan.Files[$relative]
        if($bytes -isnot [byte[]] -or (Get-CafeForegroundDigest $bytes) -cne $Plan.Pins[$relative]){throw 'Foreground staging bytes changed.'}
        $dest=Join-Path $target $relative
        $dir=[IO.Path]::GetDirectoryName($dest)
        [void][IO.Directory]::CreateDirectory($dir)
        for($p=$dir;$p;$p=[IO.Path]::GetDirectoryName($p)){
            $a=[IO.File]::GetAttributes($p)
            if(($a -band [IO.FileAttributes]::ReparsePoint) -or -not ($a -band [IO.FileAttributes]::Directory)){throw 'Foreground leaf is redirected.'}
        }
        $stream=[IO.FileStream]::new($dest,'CreateNew','Write','None')
        try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    }
}
function Test-CafeManagedForegroundClosure {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)]$Plan)
    foreach($relative in $script:Closure){
        $bytes=Read-CafeForegroundLocal (Join-Path (Join-Path $Root 'foreground') $relative)
        if((Get-CafeForegroundDigest $bytes) -cne $Plan.Pins[$relative]){return $false}
    }
    return $true
}
Export-ModuleMember -Function New-CafeManagedForegroundPlan,Copy-CafeManagedForegroundClosure,Test-CafeManagedForegroundClosure
