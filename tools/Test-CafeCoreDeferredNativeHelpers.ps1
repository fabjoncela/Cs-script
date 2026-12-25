#Requires -Version 5.1
# Exact generated Core source; compiles helpers only, never invokes hardware methods.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path -Parent $PSScriptRoot
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeLazyNativeFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$raw=Join-Path $repo 'cafe.bat';$rawHash=(Get-FileHash -LiteralPath $raw).Hash
try{
    $out=Join-Path $root 'core'
    $built=& (Join-Path $repo 'home-remote\managed\Release-Package.ps1') -SourceDirectory $repo -OutputDirectory $out -PrepareAttestation -CoreOnly -CorePackageVersion '2098.01.01.99'
    if($built.Status -cne 'NeedsGitHubAttestation'){throw 'Unexpected native lazy review package'}
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip=[IO.Compression.ZipFile]::OpenRead((Join-Path $out 'cafe-core-runtime.zip'))
    try{$reader=[IO.StreamReader]::new($zip.GetEntry('cafe.bat').Open());try{$text=$reader.ReadToEnd()}finally{$reader.Dispose()}}finally{$zip.Dispose()}
    $marker='# POWERSHELL_GUI'+[Environment]::NewLine;$i=$text.IndexOf($marker,[StringComparison]::Ordinal)
    $tokens=$null;$errs=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($text.Substring($i+$marker.Length),[ref]$tokens,[ref]$errs)
    if($errs.Count -or (Get-FileHash -LiteralPath $raw).Hash -cne $rawHash){throw 'Generated source invalid or raw changed'}
    $def=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Initialize-CafeDeferredNativeHelper'},$true)
    if(-not $def -or @($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.TryStatementAst] -and $_.Extent.Text -match 'public static class Fab(DisplayNative|DisplayColorNative|NvApi)'}).Count){throw 'Deferred native block remains eager or absent'}
    $calls=@{'Start-ColorWatch'='NvApi';'Get-NvidiaCompatibilityScan'='Display,NvApi';'Apply-NvidiaDesktopColorSettings'='Color'}
    foreach($name in $calls.Keys){
        $node=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true)
        $inits=@($node.Body.EndBlock.Statements|Where-Object {$_.Extent.Text -match '^Initialize-CafeDeferredNativeHelper (Display|Color|NvApi)$'}|ForEach-Object {$_.Extent.Text.Split(' ')[-1]})
        if(($inits -join ',') -cne $calls[$name]){throw 'Missing exact user-action lazy guard'}
        if($node.Body.EndBlock.Statements[0].Extent.Text -notmatch '^Initialize-CafeDeferredNativeHelper '){throw 'Native capability checked before lazy guard'}
    }
    $gaming=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Apply-NvidiaGamingSettings'},$true)
    $diagnostics=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-PCDiagnostics'},$true)
    if($gaming.Extent.Text.IndexOf('Write-NvidiaCompatibilityScan') -gt $gaming.Extent.Text.IndexOf('[FabDisplayNative]::') -or $gaming.Extent.Text.IndexOf('Write-NvidiaCompatibilityScan') -gt $gaming.Extent.Text.IndexOf('[FabNvApi]::') -or $diagnostics.Extent.Text.IndexOf('Get-NvidiaCompatibilityScan') -gt $diagnostics.Extent.Text.IndexOf('[FabDisplayNative]::')){throw 'Direct native call bypasses guarded compatibility scan'}
    foreach($name in 'FabDisplayNative','FabDisplayColorNative','FabNvApi'){if($name -as [type]){throw 'Unexpected already loaded native helper in isolated fixture'}}
    $script:CafeDeferredNativeAttempts=@{};$script:trace=@();$script:outcomes=@();$script:errors=@()
    function Start-CafeTimingOperation($Type,$Name,$Group){if($Group -cne 'Later' -or $Type -cne 'Local'){throw 'Unexpected eager timing group'};$script:trace+=,$Name;return [long]$script:trace.Count}
    function Complete-CafeTimingOperation($Id,$Outcome){$script:outcomes+=,$Outcome}
    function Write-Log($Message,$Level){if($Level -ceq 'ERROR'){$script:errors+=,$Message}}
    . ([scriptblock]::Create($def.Extent.Text))
    if($script:CafeDeferredNativeAttempts.Count){throw 'Function definition executed native helper'}
    # Reproduce first-use compiler failure in this isolated fixture only.
    function Add-Type { [CmdletBinding()]param([Parameter(Position=0)][string]$TypeDefinition) throw 'Disposable native compiler refusal' }
    try{
        Initialize-CafeDeferredNativeHelper NvApi
        Initialize-CafeDeferredNativeHelper NvApi
        if(('FabNvApi' -as [type]) -or $script:CafeDeferredNativeAttempts.Count -ne 1 -or $script:trace.Count -ne 1 -or ($script:outcomes -join ',') -cne 'Failed' -or $script:errors.Count -ne 1){throw 'Failed native helper falsely became available or retried'}
    }finally{Remove-Item Function:\Add-Type -ErrorAction Stop}
    $script:CafeDeferredNativeAttempts=@{};$script:trace=@();$script:outcomes=@();$script:errors=@()
    $names=@('Display','Color','NvApi');$types=@('FabDisplayNative','FabDisplayColorNative','FabNvApi')
    $sum=0
    foreach($i in 0..2){
        $watch=[Diagnostics.Stopwatch]::StartNew();Initialize-CafeDeferredNativeHelper $names[$i];$watch.Stop();$sum+=$watch.ElapsedMilliseconds
        if(-not ($types[$i] -as [type]) -or $script:outcomes[$i] -cne 'Success' -or $script:CafeDeferredNativeAttempts.Count -ne ($i+1)){throw 'Native helper did not compile exactly on first use'}
        foreach($j in 0..2){if($j -gt $i -and ($types[$j] -as [type])){throw 'On-demand initialization warmed unrelated native helper'}}
        Initialize-CafeDeferredNativeHelper $names[$i]
        if($script:trace.Count -ne ($i+1)){throw 'Repeated action recompiled native helper'}
        "Deferred native $($names[$i]) compilation: $($watch.ElapsedMilliseconds) ms in isolated process."
    }
    "PASS: exact native CSharp helpers compiled only by explicit first action, isolated total $sum ms. No native hardware method or live UI invoked."
}finally{
    if([IO.Directory]::Exists($root) -and [IO.Path]::GetDirectoryName($root) -ieq ([IO.Path]::GetTempPath().TrimEnd('\')) -and [IO.Path]::GetFileName($root) -match '^CafeLazyNativeFixture-[a-f0-9]{32}$'){[IO.Directory]::Delete($root,$true)}
}
