#Requires -Version 5.1
# Exact generated managed Core and Home source; compile helpers only, never invoke hardware methods.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path -Parent $PSScriptRoot
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeLazyNativeFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$raw=Join-Path $repo 'cafe.bat';$rawHash=(Get-FileHash -LiteralPath $raw).Hash
try{
    $def=$null;$editorDef=$null
    foreach($family in @('core','home')){
        $out=Join-Path $root $family
        $args=@{SourceDirectory=$repo;OutputDirectory=$out;PrepareAttestation=$true}
        if($family -ceq 'core'){$args.CoreOnly=$true;$args.CorePackageVersion='2098.01.01.99'}
        else{$args.HomePackageVersion='2098.01.01.99'}
        $built=& (Join-Path $repo 'home-remote\managed\Release-Package.ps1') @args
        if($built.Status -cne 'NeedsGitHubAttestation'){throw 'Unexpected native lazy review package'}
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip=[IO.Compression.ZipFile]::OpenRead((Join-Path $out ('cafe-'+$family+'-runtime.zip')))
        try{$reader=[IO.StreamReader]::new($zip.GetEntry('cafe.bat').Open());try{$text=$reader.ReadToEnd()}finally{$reader.Dispose()}}finally{$zip.Dispose()}
        $marker='# POWERSHELL_GUI'+[Environment]::NewLine;$i=$text.IndexOf($marker,[StringComparison]::Ordinal)
        $tokens=$null;$errs=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($text.Substring($i+$marker.Length),[ref]$tokens,[ref]$errs)
        if($errs.Count -or (Get-FileHash -LiteralPath $raw).Hash -cne $rawHash){throw 'Generated source invalid or raw changed'}
        $candidateDef=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Initialize-CafeDeferredNativeHelper'},$true)
        if(-not $candidateDef -or @($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.TryStatementAst] -and $_.Extent.Text -match 'public static class Fab(DisplayNative|DisplayColorNative|NvApi)'}).Count){throw 'Deferred native block remains eager or absent'}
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
        $candidateEditor=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Initialize-CafeDeferredEditorHelper'},$true)
        if(-not $candidateEditor -or @($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.IfStatementAst] -and $_.Extent.Text -match 'class CafeEditorScrollComboBox'}).Count){throw 'Editor helper remains eager or absent'}
        $editor=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-ProfileEditor'},$true)
        if(-not $editor -or $editor.Body.EndBlock.Statements[1].Extent.Text -cne 'Initialize-CafeDeferredEditorHelper' -or
           @($ast.FindAll({param($n)$n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ceq 'Initialize-CafeDeferredEditorHelper'},$true)).Count -ne 1){throw 'Editor initialization is missing, duplicated or after profile reads/edits'}
        if($editor.Extent.Text -notmatch '\$wheelFilter=New-Object CafeProfileEditorWheelMessageFilter' -or $editor.Extent.Text -notmatch 'Application\]::AddMessageFilter\(\$wheelFilter\)' -or $editor.Extent.Text -notmatch 'Application\]::RemoveMessageFilter\(\$wheelFilter\)'){throw 'Editor scoped wheel filter changed'}
        if($def -and ($candidateDef.Extent.Text -cne $def.Extent.Text -or $candidateEditor.Extent.Text -cne $editorDef.Extent.Text)){throw 'Core/Home helper source differs'}
        $def=$candidateDef;$editorDef=$candidateEditor
    }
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
    # Verify the exact generated editor initializer without displaying UI
    # or calling the actual profile editor. Core and Home definitions above
    # must be identical before this shared compile fixture.
    $editorTypes=@('CafeEditorScrollComboBox','CafeEditorScrollNumericUpDown','CafeEditorScrollTextBox','CafeEditorWheelScroll','CafeProfileEditorWheelMessageFilter')
    foreach($name in $editorTypes){if($name -as [type]){throw 'Editor type unexpectedly eager'}}
    $script:CafeDeferredEditorAttempted=$false;$script:trace=@();$script:outcomes=@();$script:errors=@()
    . ([scriptblock]::Create($editorDef.Extent.Text))
    if($script:CafeDeferredEditorAttempted){throw 'Editor function definition compiled types'}
    function Add-Type { [CmdletBinding()]param([string[]]$ReferencedAssemblies,[string]$TypeDefinition) throw 'Disposable editor compiler refusal' }
    try{
        foreach($attempt in 1..2){
            $failed=$false
            try{Initialize-CafeDeferredEditorHelper}catch{$failed=$true}
            if(-not $failed){throw 'Failed editor helper became available'}
        }
        if(-not $script:CafeDeferredEditorAttempted -or $script:trace.Count -ne 1 -or ($script:outcomes -join ',') -cne 'Failed' -or $script:errors.Count -ne 1){throw 'Failed editor helper retried or lost failure outcome'}
        foreach($name in $editorTypes){if($name -as [type]){throw 'Failed editor falsely compiled a control'}}
    }finally{Remove-Item Function:\Add-Type -ErrorAction Stop}
    # Reset only this isolated fixture, never a live initialized launcher.
    $script:CafeDeferredEditorAttempted=$false;$script:trace=@();$script:outcomes=@();$script:errors=@()
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $watch=[Diagnostics.Stopwatch]::StartNew();Initialize-CafeDeferredEditorHelper;$watch.Stop()
    foreach($name in $editorTypes){if(-not ($name -as [type])){throw 'Editor type missing after explicit first action'}}
    if(-not [CafeEditorScrollComboBox].IsSubclassOf([System.Windows.Forms.ComboBox]) -or
       -not [CafeEditorScrollNumericUpDown].IsSubclassOf([System.Windows.Forms.NumericUpDown]) -or
       -not [CafeEditorScrollTextBox].IsSubclassOf([System.Windows.Forms.TextBox])){throw 'Original editor type contract changed'}
    Initialize-CafeDeferredEditorHelper
    if($script:trace.Count -ne 1 -or ($script:outcomes -join ',') -cne 'Success'){throw 'Editor helper recompiled or success outcome lost'}
    "Deferred editor compilation: $($watch.ElapsedMilliseconds) ms in isolated process, no editor or user window opened."
    "PASS: identical generated managed Core/Home first-action hardware and editor helpers, isolated native hardware compile total $sum ms, no hardware method or live UI invoked."

}finally{
    if([IO.Directory]::Exists($root) -and [IO.Path]::GetDirectoryName($root) -ieq ([IO.Path]::GetTempPath().TrimEnd('\')) -and [IO.Path]::GetFileName($root) -match '^CafeLazyNativeFixture-[a-f0-9]{32}$'){[IO.Directory]::Delete($root,$true)}
}
