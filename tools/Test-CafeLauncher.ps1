# Runs on Windows PowerShell 5.1. Does not launch CafeLauncher or modify PC settings.
# Run locally: powershell.exe -NoProfile -File .\tools\Test-CafeLauncher.ps1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$workflowPath = Join-Path $repoRoot '.github\workflows\cafe-syntax.yml'
$workflowSource = [System.IO.File]::ReadAllText($workflowPath)
if ($workflowSource -notmatch '(?m)^\s+PREVIOUS_COMMIT:\s+\$\{\{\s*github\.event\.before\s*\|\|\s*github\.sha\s*\}\}\s*$') {
    throw 'Manual workflow dispatch must pass a non-empty previous commit to the release-bump step.'
}
$batPath = Join-Path $repoRoot 'cafe.bat'
if (-not (Test-Path -LiteralPath $batPath -PathType Leaf)) {
    throw ('CafeLauncher not found: {0}' -f $batPath)
}

$bytes = [System.IO.File]::ReadAllBytes($batPath)
if ($bytes.Length -lt 100) { throw 'cafe.bat is empty or too small.' }
if ($bytes.Length -gt 1000000) { throw 'cafe.bat exceeds the existing portable updater 1,000,000-byte ceiling. Preserve legacy update compatibility.' }

# The launcher is a hybrid BAT/PowerShell file. Preserve Windows line endings
# so cmd.exe reads the BAT header predictably after downloads from GitHub.
$lineFeeds = 0
for ($i = 0; $i -lt $bytes.Length; $i++) {
    if ($bytes[$i] -eq 10) {
        $lineFeeds++
        if ($i -eq 0 -or $bytes[$i - 1] -ne 13) {
            throw ('cafe.bat has non-Windows (LF-only) line ending at byte {0}.' -f $i)
        }
    }
}
if ($lineFeeds -lt 10) { throw 'cafe.bat does not contain enough lines.' }

$lines = [System.IO.File]::ReadAllLines($batPath)
if ($lines[0] -cne '@echo off') { throw 'cafe.bat must begin with @echo off.' }
$batchSource = [string]::Join([Environment]::NewLine, [string[]]$lines[0..($lines.Length - 1)])

$markers = @(
    for ($i = 0; $i -lt $lines.Length; $i++) {
        if ($lines[$i] -ceq '# POWERSHELL_GUI') { $i }
    }
)
if ($markers.Count -ne 1) { throw ('Expected one PowerShell marker, found {0}.' -f $markers.Count) }
$marker = [int]$markers[0]
if ($marker -ge $lines.Length - 2) { throw 'PowerShell section is missing.' }

$versions = @($lines | Where-Object { $_ -match '^# CAFE_RELEASE=\d{4}\.\d{2}\.\d{2}\.\d+$' })
if ($versions.Count -ne 1) { throw 'Expected exactly one valid # CAFE_RELEASE=YYYY.MM.DD.N metadata line.' }

$psSource = [string]::Join([Environment]::NewLine, [string[]]$lines[($marker + 1)..($lines.Length - 1)])
$parseTokens = $null
$parseErrors = $null
$psAst=[System.Management.Automation.Language.Parser]::ParseInput(
    $psSource, [ref]$parseTokens, [ref]$parseErrors
)
if (@($parseErrors).Count -gt 0) {
    foreach ($parseError in @($parseErrors)) {
        $absoluteLine = $marker + 1 + $parseError.Extent.StartLineNumber
        $column = $parseError.Extent.StartColumnNumber
        $message = $parseError.Message.Replace([string][char]13, ' ').Replace([string][char]10, ' ')
        Write-Host ('::error file=cafe.bat,line={0},col={1}::{2}' -f $absoluteLine, $column, $message)
    }
    throw ('PowerShell syntax check failed: {0} error(s). First error at cafe.bat line {1}, column {2}: {3}; text: {4}' -f @($parseErrors).Count, ($marker + 1 + $parseErrors[0].Extent.StartLineNumber), $parseErrors[0].Extent.StartColumnNumber, $parseErrors[0].Message, $parseErrors[0].Extent.Text)
}
function Assert-CafeActionCallsDefinedBeforeDispatch {
    param(
        [Parameter(Mandatory=$true)]$Ast,
        [Parameter(Mandatory=$true)][string]$Action,
        [Parameter(Mandatory=$true)][string]$EntryPoint,
        [Parameter(Mandatory=$true)][int]$DispatchOffset
    )
    $functionMap=@{}
    foreach($definition in @($Ast.FindAll({param($node)$node -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true))){
        $functionMap[$definition.Name]=$definition
    }
    $pending=New-Object System.Collections.Queue
    $pending.Enqueue($EntryPoint)
    $visited=@{}
    while($pending.Count -gt 0){
        $functionName=[string]$pending.Dequeue()
        if($visited.ContainsKey($functionName) -or -not $functionMap.ContainsKey($functionName)){continue}
        $visited[$functionName]=$true
        $definition=$functionMap[$functionName]
        if($definition.Extent.StartOffset -ge $DispatchOffset){
            throw ("{0} can reach {1}, which is defined after the top-level action dispatcher." -f $Action,$functionName)
        }
        foreach($command in @($definition.Body.FindAll({param($node)$node -is [System.Management.Automation.Language.CommandAst]},$true))){
            $calledName=$command.GetCommandName()
            if($calledName -and $functionMap.ContainsKey($calledName)){$pending.Enqueue($calledName)}
        }
    }
}
$rateLimitFunctionNames=@('Set-CafeGitHubRateLimitDisplay','Update-CafeGitHubRateLimitFromHeaders','Invoke-CafeGitHubRestMethod','Set-CafeCloudReadSourceDisplay')
foreach($functionName in $rateLimitFunctionNames){
    $functionAst=@($psAst.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName},$true))
    if($functionAst.Count -ne 1){throw ('Missing or duplicate GitHub rate-limit function: '+$functionName)}
    Invoke-Expression $functionAst[0].Extent.Text
}
if($psSource -match '(?i)Invoke-RestMethod\s+-Uri\s+(?!''https://api\.steampowered\.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/''|"https://api\.steampowered\.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/"|\$workshopUri|\$uri)'){
    throw 'GitHub REST requests must use the response-header tracking wrapper.'
}
$cloudSnapshotFunction=@($psAst.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-CafeCloudSnapshot'},$true))
$backendSnapshotFunction=@($psAst.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-CafeBackendSnapshot'},$true))
$mirrorSnapshotFunction=@($psAst.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-CafeMirrorSnapshot'},$true))
if($cloudSnapshotFunction.Count -ne 1 -or
   $backendSnapshotFunction.Count -ne 1 -or $backendSnapshotFunction[0].Extent.Text -notmatch "Set-CafeCloudReadSourceDisplay -Source 'Backend'" -or
   $mirrorSnapshotFunction.Count -ne 1 -or $mirrorSnapshotFunction[0].Extent.Text -notmatch "Set-CafeCloudReadSourceDisplay -Source 'GitHubMirror'" -or
   $cloudSnapshotFunction[0].Extent.Text -notmatch "Set-CafeCloudReadSourceDisplay -Source 'LocalFallback'"){
    throw 'Cloud snapshot reads must report backend, mirror, and local fallback source changes to the dashboard.'
}

# Regression: the retired standalone NVIDIA shortcut stays absent while
# profile workflows and their underlying function remain available.
if($psSource -match '(?m)^[ \t]*#?[ \t]*New-Tile "Apply NVIDIA Settings" \d+'){
    throw 'Retired standalone NVIDIA tile must be removed from the dashboard source.'
}
if($psSource -match '(?i)at\.cfg|Install-AtCfg|Get-AtCfgSource|EmbeddedAtCfgBase64'){
    throw 'The retired standalone at.cfg workflow must be removed.'
}
if($psSource -notmatch 'function Apply-NvidiaGamingSettings' -or
   $psSource -notmatch 'function Install-ProfileCfg' -or
   $psSource -notmatch 'Install-ProfileCfg -Silent -CfgName \$profileCfgName' -or
   $psSource -notmatch 'Apply-NvidiaGamingSettings -Width'){
    throw 'Profile-level NVIDIA and CS2 CFG functions must remain accessible.'
}
foreach($requiredEditorFeature in @(
    '$pointerSpeedValues=@(1,2,4,6,8,10,12,14,16,18,20)',
    'New-EditorTabChoice -Grid $mouseGrid -Title ''Windows pointer speed (11 levels)''',
    '$pointer.add_SelectionChangeCommitted',
    '$pointerSpeedSelectionState.UserChanged',
    '$cs2Page.Text=''CS2 / Apps''',
    '$cs2Grid=New-EditorTabGrid -Page $cs2Page -Rows 35',
    'function Add-EditorTabFullRowField',
    'function New-EditorTabFullRowChoice',
    '$captureGraphics.Text=''Capture from CS2''',
    'Show-CafeCS2CaptureOptionsDialog -OwnerWindow $dialog',
    'Invoke-CafeCS2CaptureReview -ProfileName $ProfileName -BasePreset $graphicsPreset -Groups $groups -OwnerWindow $dialog',
    'New-EditorTabNumber -Grid $cs2Grid -Title ''CS2 resolution width'' -Column 0 -Row 21',
    'New-EditorTabChoice -Grid $cs2Grid -Title ''Stretch / scaling''',
    'Stretch / scaling',
    'Earlier backend graphics revisions (revision number shown)',
    'Restore selected version',
    'ConvertFrom-CafeBackendGraphicsHistory -ProfileName $profileForHistory -ResponseJson ([string]$sender.ResultText)',
    'Get-CafeGraphicsHistoryPreset -ProfileName $ProfileName -Version $version',
    '$graphicsPresetState[$ProfileName]=$graphicsPreset',
    'GraphicsSettings',
    'graphics/$ProfileName.json'
)){
    if($psSource -notmatch [regex]::Escape($requiredEditorFeature)){
        throw ('CS2 Graphics editor/local/cloud persistence feature missing: '+$requiredEditorFeature)
    }
}
if($psSource -notmatch '\$p\.PointerSpeed=\$pointerSpeedOriginalValue' -and
   $psSource -notmatch '\$p\.PointerSpeed=\[int\]\$pointerSpeedSelectionState\.OriginalValue'){
    throw 'Profile editor must preserve the original pointer-speed value when its dropdown selection is unchanged.'
}
$framePacingIndex=$psSource.IndexOf("-Title 'Frame Pacing'",[StringComparison]::Ordinal)
$presetsIndex=$psSource.IndexOf("-Title 'Presets'",[StringComparison]::Ordinal)
if($framePacingIndex -lt 0 -or $presetsIndex -le $framePacingIndex){
    throw 'CS2 Frame Pacing section must appear before Presets.'
}
foreach($requiredGraphicsCaption in @(
    "-Title 'V-Sync'",
    "-Title 'NVIDIA Reflex Low Latency'",
    "-Title 'Multisampling Anti-Aliasing Mode'",
    "-Title 'Global Shadow Quality'",
    "-Title 'Dynamic Shadows'",
    "-Title 'Model / Texture Detail'",
    "-Title 'Texture Filtering Mode'",
    "-Title 'Shader Detail'",
    "-Title 'Particle Detail'",
    "-Title 'Ambient Occlusion'",
    "-Title 'High Dynamic Range'",
    "-Title 'FidelityFX Super Resolution'",
    '$vsyncChoice=',
    '$reflexChoice=',
    '$msaaChoice=',
    '$shadowChoice=',
    '$dynamicShadowChoice=',
    '$textureChoice=',
    '$filterChoice=',
    '$shaderChoice=',
    '$particleChoice=',
    '$aoChoice=',
    '$hdrChoice=',
    '$fsrChoice=',
    'function Get-CafeCS2AntiAliasingOptions',
    'function ConvertTo-CafeCS2AntiAliasingChoiceValue',
    'function ConvertFrom-CafeCS2AntiAliasingChoiceValue',
    '$msaaOptions=@(Get-CafeCS2AntiAliasingOptions)',
    "-Title 'V-Sync' -Row 8 -Labels @('Disabled','Enabled')",
    "-Title 'NVIDIA Reflex Low Latency' -Row 9 -Labels @('Disabled','Enabled','Enabled + Boost')",
    "-Title 'Global Shadow Quality' -Row 12 -Labels @('Low','Medium','High','Very High')",
    "-Title 'Dynamic Shadows' -Row 13 -Labels @('Sun Only','All')",
    "-Title 'Model / Texture Detail' -Row 14 -Labels @('Low','Medium','High')",
    "-Title 'Texture Filtering Mode' -Row 15 -Labels @('Bilinear','Trilinear','Anisotropic 2X','Anisotropic 4X','Anisotropic 8X','Anisotropic 16X')",
    "-Title 'Shader Detail' -Row 16 -Labels @('Low','High')",
    "-Title 'Particle Detail' -Row 17 -Labels @('Low','Medium','High','Very High')",
    "-Title 'Ambient Occlusion' -Row 18 -Labels @('Disabled','Medium','High')",
    "-Title 'High Dynamic Range' -Row 19 -Labels @('Performance','Quality')",
    "-Title 'FidelityFX Super Resolution' -Row 20 -Labels @('Performance','Balanced','Quality','Ultra Quality','Disabled (Highest Quality)')",
    'Saved value (preserved):',
    'ConvertTo-CafeCS2AntiAliasingChoiceValue -MSAASamples ([int]$values.MSAASamples) -CMAA ([int]$values.CMAA)',
    '$graphicsSettings[''MSAASamples'']=[int]$antiAliasing.MSAASamples',
    '$graphicsSettings[''CMAA'']=[int]$antiAliasing.CMAA'
)){
    if(-not $psSource.Contains($requiredGraphicsCaption)){
        throw ('CS2 graphics UI caption or setting variable missing: '+$requiredGraphicsCaption)
    }
}
foreach($expectedFullRowField in @(
    "-Title 'V-Sync' -Row 8",
    "-Title 'NVIDIA Reflex Low Latency' -Row 9",
    "-Title 'Multisampling Anti-Aliasing Mode' -Row 11",
    "-Title 'Global Shadow Quality' -Row 12",
    "-Title 'Dynamic Shadows' -Row 13",
    "-Title 'Model / Texture Detail' -Row 14",
    "-Title 'Texture Filtering Mode' -Row 15",
    "-Title 'Shader Detail' -Row 16",
    "-Title 'Particle Detail' -Row 17",
    "-Title 'Ambient Occlusion' -Row 18",
    "-Title 'High Dynamic Range' -Row 19",
    "-Title 'FidelityFX Super Resolution' -Row 20"
)){
    if($psSource -notmatch [regex]::Escape("New-EditorTabFullRowChoice -Grid `$cs2Grid $expectedFullRowField")){
        throw ('CS2 Frame Pacing/Presets field is not assigned its own full-width row: '+$expectedFullRowField)
    }
}
if($psSource -match "-Title 'CMAA'" -or $psSource -match "-Labels @\('Off','2×','4×','8×','16×'\)"){
    throw 'CS2 anti-aliasing must use one menu-matched control without a separate CMAA row or extra sample choices.'
}
$antiAliasingFunctionNames=@('Get-CafeCS2AntiAliasingOptions','ConvertTo-CafeCS2AntiAliasingChoiceValue','ConvertFrom-CafeCS2AntiAliasingChoiceValue')
foreach($functionName in $antiAliasingFunctionNames){
    $functionAst=@($psAst.FindAll({param($node)$node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $functionName},$true))
    if($functionAst.Count -ne 1){throw ('Expected one anti-aliasing mapping function: '+$functionName)}
    Invoke-Expression $functionAst[0].Extent.Text
}
$antiAliasingOptions=@(Get-CafeCS2AntiAliasingOptions)
$expectedAntiAliasingLabels=@('None','CMAA2','2X MSAA','4X MSAA','8X MSAA')
$expectedAntiAliasingValues=@('0|0','0|1','2|0','4|0','8|0')
if($antiAliasingOptions.Count -ne $expectedAntiAliasingLabels.Count){throw 'The CS2 anti-aliasing menu must expose exactly five options.'}
for($i=0;$i -lt $antiAliasingOptions.Count;$i++){
    if($antiAliasingOptions[$i].Label -cne $expectedAntiAliasingLabels[$i] -or $antiAliasingOptions[$i].Value -cne $expectedAntiAliasingValues[$i]){
        throw ('CS2 anti-aliasing menu mapping mismatch at option '+$expectedAntiAliasingLabels[$i]+'.')
    }
    $decoded=ConvertFrom-CafeCS2AntiAliasingChoiceValue -Value $antiAliasingOptions[$i].Value
    $encoded=ConvertTo-CafeCS2AntiAliasingChoiceValue -MSAASamples $decoded.MSAASamples -CMAA $decoded.CMAA
    if($encoded -cne $expectedAntiAliasingValues[$i]){throw ('CS2 anti-aliasing round trip failed for '+$antiAliasingOptions[$i].Label+'.')}
}
$legacyPair=ConvertTo-CafeCS2AntiAliasingChoiceValue -MSAASamples 16 -CMAA 0
$legacyDecoded=ConvertFrom-CafeCS2AntiAliasingChoiceValue -Value $legacyPair
if($legacyDecoded.MSAASamples -ne 16 -or $legacyDecoded.CMAA -ne 0){throw 'An older anti-aliasing value was not preserved through the editor mapping.'}
$pointerValuesAst=@($psAst.FindAll({
    param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -eq '$pointerSpeedValues'
},$true))
$pointerLabelsAst=@($psAst.FindAll({
    param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -eq '$pointerSpeedLabels'
},$true))
if($pointerValuesAst.Count -ne 1 -or $pointerLabelsAst.Count -ne 1){
    throw 'The pointer-speed dropdown must define one value list and one label list.'
}
$pointerValues=@(Invoke-Expression $pointerValuesAst[0].Right.Extent.Text)
$pointerLabels=@(Invoke-Expression $pointerLabelsAst[0].Right.Extent.Text)
if($pointerValues.Count -ne 11 -or $pointerLabels.Count -ne 11 -or
   [string]::Join(',', [string[]]$pointerValues) -ne '1,2,4,6,8,10,12,14,16,18,20' -or
   [Array]::IndexOf([int[]]$pointerValues,10) -ne 5){
    throw 'Pointer speed dropdown must have the 11 classic Windows levels and map its default 6/11 position to value 10.'
}
$pointerLevelHelper=@($psAst.FindAll({
    param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Get-CafePointerSpeedLevelLabel'
},$true))
if($pointerLevelHelper.Count -ne 1 -or
   $psSource -notmatch 'Pointer:\s*''\+\(Get-CafePointerSpeedLevelLabel -Value \(\[int\]\$p\.PointerSpeed\)\)'){
    throw 'The selected-profile card must format pointer speed using the Windows 11-level mapping.'
}
Invoke-Expression $pointerLevelHelper[0].Extent.Text
for($index=0;$index -lt $pointerValues.Count;$index++){
    $label=Get-CafePointerSpeedLevelLabel -Value $pointerValues[$index]
    if($label -cne ([string]($index+1)+'/11')){throw ('Pointer speed '+$pointerValues[$index]+' must display as '+($index+1)+'/11, not '+$label+'.')}
}
if((Get-CafePointerSpeedLevelLabel -Value 10) -cne '6/11' -or
   (Get-CafePointerSpeedLevelLabel -Value 3) -cne '2/11'){
    throw 'Pointer speed display must match the editor index and nearest-level behavior.'
}
$cs2ResolutionHelper=@($psAst.FindAll({
    param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Get-CafeCS2ResolutionLabel'
},$true))
if($cs2ResolutionHelper.Count -ne 1 -or
   $psSource -notmatch 'Get-CafeCS2ResolutionLabel -Preset \$cs2Preset' -or
   $psSource -notmatch '\$script:GraphicsPresets\.Contains\(\$Name\)'){
    throw 'The selected-profile card must show the CS2 resolution from its already-loaded graphics preset.'
}
Invoke-Expression $cs2ResolutionHelper[0].Extent.Text
$cs2Label=Get-CafeCS2ResolutionLabel -Preset ([pscustomobject]@{RefreshPolicy='Exact';Settings=[pscustomobject]@{Width=1280;Height=960;RefreshHz=360}})
$cs2HighestLabel=Get-CafeCS2ResolutionLabel -Preset ([pscustomobject]@{RefreshPolicy='Highest';Settings=[pscustomobject]@{Width=1280;Height=960;RefreshHz=360}})
$cs2UnknownPolicyLabel=Get-CafeCS2ResolutionLabel -Preset ([pscustomobject]@{Settings=[pscustomobject]@{Width=1280;Height=960;RefreshHz=360}})
if($cs2Label -cne '1280x960 @360 Hz' -or
   $cs2HighestLabel -cne '1280x960 @ highest refresh' -or
   $cs2UnknownPolicyLabel -cne 'Unavailable' -or
   (Get-CafeCS2ResolutionLabel -Preset $null) -cne 'Unavailable'){
    throw 'CS2 resolution display must format a valid preset and safely handle unavailable settings.'
}
$backendRevisionHelper=@($psAst.FindAll({
    param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Get-CafeBackendRevisionLabel'
},$true))
if($backendRevisionHelper.Count -ne 1 -or
   $psSource -notmatch 'Backend version: Not loaded' -or
   $psSource -notmatch 'local edits pending sync' -or
   $psSource -notmatch '\$backendRevisionLabel'){
    throw 'The selected-profile card must show the saved backend revision and identify unloaded or pending local state.'
}
Invoke-Expression $backendRevisionHelper[0].Extent.Text
if((Get-CafeBackendRevisionLabel -HasRevision $true -Revision 12 -PendingSync $false) -cne 'Backend version: 12' -or
   (Get-CafeBackendRevisionLabel -HasRevision $true -Revision 12 -PendingSync $true) -cne 'Backend version: 12 (local edits pending sync)' -or
   (Get-CafeBackendRevisionLabel -HasRevision $false -Revision 0 -PendingSync $false) -cne 'Backend version: Not loaded'){
    throw 'Backend revision display must distinguish verified, pending, and not-yet-loaded profile versions.'
}
$cacheBustFunctions=@($psAst.FindAll({
    param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Add-CafeCacheBust'
},$true))
if($cacheBustFunctions.Count -ne 1){throw 'Expected one cache-busting helper for mutable GitHub raw reads.'}
Invoke-Expression $cacheBustFunctions[0].Extent.Text
$freshUrlOne=Add-CafeCacheBust -Uri 'https://raw.githubusercontent.com/owner/repo/main/profiles/FabMode.json'
$freshUrlTwo=Add-CafeCacheBust -Uri 'https://raw.githubusercontent.com/owner/repo/main/profiles/FabMode.json'
if($freshUrlOne -notmatch '\?fresh=[a-f0-9]{32}$' -or $freshUrlTwo -notmatch '\?fresh=[a-f0-9]{32}$' -or $freshUrlOne -ceq $freshUrlTwo){
    throw 'Cache-busting URLs must include a unique per-request token.'
}
$rateLimitHelper=@($psAst.FindAll({
    param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Get-CafeUpdateRateLimitMessage'
},$true))
if($rateLimitHelper.Count -ne 1){throw 'Expected a specific updater API rate-limit classifier.'}
Invoke-Expression $rateLimitHelper[0].Extent.Text
$quotaMessage=Get-CafeUpdateRateLimitMessage -StatusCode 403 -ResponseBody '{"message":"API rate limit exceeded"}' -RateLimitRemaining '0'
$secondaryMessage=Get-CafeUpdateRateLimitMessage -StatusCode 403 -ResponseBody '{"message":"You have exceeded a secondary rate limit"}' -RateLimitRemaining ''
$forbiddenMessage=Get-CafeUpdateRateLimitMessage -StatusCode 403 -ResponseBody '{"message":"Resource not accessible by integration"}' -RateLimitRemaining '12'
if($quotaMessage -notmatch 'API quota limit reached' -or
   $secondaryMessage -notmatch 'temporarily rate-limiting' -or
   $null -ne $forbiddenMessage){
    throw 'Updater must identify confirmed API rate limits without mislabeling other 403 failures.'
}
foreach($freshReadFunctionName in @(
    'Install-ProfileCfg',
    'Check-CafeLauncherUpdates','Invoke-GraphicsOnly'
)){
    $freshReadFunction=@($psAst.FindAll({
        param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $node.Name -eq $freshReadFunctionName
    },$true))
    $expectedText=if($freshReadFunctionName -eq 'Invoke-GraphicsOnly'){'Get-CafeVerifiedGraphicsModulePath'}else{'Add-CafeCacheBust'}
    if($freshReadFunction.Count -ne 1 -or $freshReadFunction[0].Extent.Text -notmatch [regex]::Escape($expectedText)){
        throw ("$freshReadFunctionName must use the cache-busted verified request path.")
    }
}
$graphicsLoader=@($psAst.FindAll({
    param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-CafeVerifiedGraphicsModulePath'
},$true))
if($graphicsLoader.Count -ne 1 -or $graphicsLoader[0].Extent.Text -notmatch 'Add-CafeCacheBust' -or $graphicsLoader[0].Extent.Text -notmatch 'Get-GitBlobSha'){
    throw 'The shared graphics loader must cache-bust remote fetches and enforce the pinned Git blob hash.'
}
$webGraphicsDispatchAt=$psSource.IndexOf("if(`$env:CAFE_WEB_ACTION -in @('apply-profile','apply-graphics','do-all') -or `$webLogfcRequested -or `$env:CAFE_WEB_ACTION -ceq 'rdyrepeek'){",[StringComparison]::Ordinal)
if($webGraphicsDispatchAt -lt 0 -or $graphicsLoader[0].Extent.StartOffset -ge $webGraphicsDispatchAt){
    throw 'The verified graphics helper must be defined before the top-level web action dispatch can invoke it.'
}
$graphicsLoaderBody=$graphicsLoader[0].Extent.Text
$cacheValidationAt=$graphicsLoaderBody.IndexOf('$v=& $r $c',[StringComparison]::Ordinal)
$networkFetchAt=$graphicsLoaderBody.IndexOf('Invoke-WebRequest -Uri $u',[StringComparison]::Ordinal)
if($cacheValidationAt -lt 0 -or $networkFetchAt -le $cacheValidationAt){throw 'A valid cached graphics module must be reused before any network fetch.'}
$webGraphics=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-CafeWebApplyGraphics'},$true))
$graphicsCore=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-CafeGraphicsPresetCore'},$true))
$standardGraphics=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-GraphicsOnly'},$true))
if($webGraphics.Count -ne 1 -or $graphicsCore.Count -ne 1 -or $standardGraphics.Count -ne 1 -or $webGraphics[0].Extent.Text -notmatch 'Invoke-CafeGraphicsPresetCore' -or $standardGraphics[0].Extent.Text -notmatch 'Invoke-CafeGraphicsPresetCore'){throw 'Windows and web Apply Graphics must use the same preset action core.'}
$webPlayDispatchAt=$psSource.IndexOf("if(`$env:CAFE_WEB_ACTION -ceq 'play-exec'){",[StringComparison]::Ordinal)
Assert-CafeActionCallsDefinedBeforeDispatch -Ast $psAst -Action 'Apply profile' -EntryPoint 'Invoke-CafeWebApplyProfile' -DispatchOffset $webGraphicsDispatchAt
Assert-CafeActionCallsDefinedBeforeDispatch -Ast $psAst -Action 'Apply game graphics' -EntryPoint 'Invoke-CafeWebApplyGraphics' -DispatchOffset $webGraphicsDispatchAt
Assert-CafeActionCallsDefinedBeforeDispatch -Ast $psAst -Action 'Do All' -EntryPoint 'Invoke-CafeWebDoAll' -DispatchOffset $webGraphicsDispatchAt
Assert-CafeActionCallsDefinedBeforeDispatch -Ast $psAst -Action 'Play + Exec' -EntryPoint 'Invoke-CafeWebPlayExec' -DispatchOffset $webPlayDispatchAt
$profileApiFunction=@($psAst.FindAll({
    param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Get-GitHubJsonFromContentsApi'
},$true))
if($profileApiFunction.Count -ne 1){throw 'Expected one GitHub Contents API JSON reader.'}
$profileApiSource=$profileApiFunction[0].Extent.Text
if($profileApiSource -notmatch 'api\.github\.com/repos/\$Repo/contents/\$\{encodedPath\}' -or
   $profileApiSource -notmatch 'Cache-Control.*no-cache' -or
   $profileApiSource -notmatch 'Add-CafeCacheBust' -or
   $profileApiSource -notmatch 'FromBase64String' -or
   $profileApiSource -notmatch 'file\.path -cne \$Path' -or
   $profileApiSource -match 'raw\.githubusercontent\.com'){
    throw 'The shared JSON reader must validate GitHub Contents API data and never read mutable profile JSON from raw CDN.'
}
$profileRefreshFunction=@($psAst.FindAll({
    param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Refresh-ProfileFromGitHub'
},$true))
if($profileRefreshFunction.Count -ne 1 -or
   $profileRefreshFunction[0].Extent.Text -notmatch 'Get-GitHubJsonFromContentsApi' -or
   $profileRefreshFunction[0].Extent.Text -notmatch 'decision=local-fallback' -or
   $profileRefreshFunction[0].Extent.Text -notmatch 'pointerKept='){
    throw 'Profile refresh must use the validated API reader and retain local values when it fails.'
}
$graphicsPresetFunction=@($psAst.FindAll({
    param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Get-ProfileGraphicsPreset'
},$true))
if($graphicsPresetFunction.Count -ne 1 -or
   $graphicsPresetFunction[0].Extent.Text -notmatch 'Get-CafeCloudSnapshot' -or
   $graphicsPresetFunction[0].Extent.Text -notmatch 'RequireVerifiedCloud'){
    throw 'CS2 graphics presets must use the backend/mirror adapter and require verified cloud data for Apply.'
}

# Exercise the extracted API reader against a mocked Contents API response.
$script:ProfileApiFixture=$null
$script:ProfileApiRequest=$null
function Invoke-CafeGitHubRestMethod {
    [CmdletBinding()]
    param([string]$Uri,[string]$Method,$Headers,[int]$TimeoutSec,[int]$MaximumRedirection,
        [string]$TimingName,[string]$TimingGroup)
    $script:ProfileApiRequest=[pscustomobject]@{Uri=$Uri;Headers=$Headers;Method=$Method}
    return $script:ProfileApiFixture
}
Invoke-Expression $profileApiFunction[0].Extent.Text
$profileFixtureJson='{"SchemaVersion":1,"ProfileName":"FabMode","PointerSpeed":18}'
$script:ProfileApiFixture=[pscustomobject]@{
    type='file';path='profiles/FabMode.json';encoding='base64';sha=('a'*40)
    size=[Text.Encoding]::UTF8.GetByteCount($profileFixtureJson)
    content=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($profileFixtureJson))
}
$profileFixture=Get-GitHubJsonFromContentsApi -Repo 'owner/repo' -Branch 'main' -Path 'profiles/FabMode.json'
if([int]$profileFixture.PointerSpeed -ne 18 -or
   $script:ProfileApiRequest.Uri -notmatch '/contents/profiles/FabMode\.json\?ref=main&fresh=[0-9a-f]{32}$' -or
   $script:ProfileApiRequest.Headers['Cache-Control'] -ne 'no-cache'){
    throw 'The profile reader did not decode the current validated API fixture or send no-cache headers.'
}
$script:ProfileApiFixture.path='graphics/FabMode.json'
$graphicsFixture=Get-GitHubJsonFromContentsApi -Repo 'owner/repo' -Branch 'main' -Path 'graphics/FabMode.json' -MaxBytes 1048576
if([int]$graphicsFixture.PointerSpeed -ne 18 -or
   $script:ProfileApiRequest.Uri -notmatch '/contents/graphics/FabMode\.json\?ref=main&fresh=[0-9a-f]{32}$'){
    throw 'The shared Contents API reader did not load the graphics preset path.'
}
$script:ProfileApiFixture.path='profiles/OliMode.json'
$invalidProfileRejected=$false
try{[void](Get-GitHubJsonFromContentsApi -Repo 'owner/repo' -Branch 'main' -Path 'profiles/FabMode.json')}catch{$invalidProfileRejected=$true}
if(-not $invalidProfileRejected){throw 'The profile reader must reject a mismatched GitHub path.'}
$copyHandlerStart=$psSource.IndexOf('$copyGraphics.Add_Click({')
$copyHandlerEnd=$psSource.IndexOf('$restoreHistory.Add_Click({',$copyHandlerStart)
if($copyHandlerStart -lt 0 -or $copyHandlerEnd -le $copyHandlerStart){
    throw 'Copy/reset graphics event handlers could not be located for PowerShell compatibility checks.'
}
$copyAndResetHandlers=$psSource.Substring($copyHandlerStart,$copyHandlerEnd-$copyHandlerStart)
if($copyAndResetHandlers -match '\[void\]\(& \$applyGraphicsPresetToEditor' -or
   $copyAndResetHandlers -match '\[void\]\[System\.Windows\.Forms\.MessageBox\]::Show'){
    throw 'Copy/reset event handlers must avoid void-typed expressions inside try/catch because Windows PowerShell can fail compiling them at click time.'
}
# Launch All button should still start G HUB, but every player-profile
# LaunchApps path must skip it so the external DPI helper stays in control.
$definitions=@{}
foreach($def in $psAst.FindAll({
    param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst]
},$true)){
    $definitions[$def.Name]=$def.Extent.Text
}
if(-not $definitions.ContainsKey('Launch-ProfileApps') -or -not $definitions.ContainsKey('Invoke-GamingProfile') -or -not $definitions.ContainsKey('Show-ProfileEditor')){
    throw 'Missing expected launcher and editor functions.'
}
if(-not $definitions.ContainsKey('Get-CafeLauncherRelease')){throw 'Dynamic launcher release lookup is missing.'}
Invoke-Expression $definitions['Get-CafeLauncherRelease']
$env:CAFE_SCRIPT=$batPath
$expectedRelease=[regex]::Match($versions[0], '\d{4}\.\d{2}\.\d{2}\.\d+').Value
$script:LauncherRunningRelease='2026.10.14.15'
if((Get-CafeLauncherRelease) -ne $script:LauncherRunningRelease){throw 'Launcher release lookup must retain the version captured by the running process even if the BAT on disk is replaced.'}
$script:LauncherRunningRelease=$expectedRelease
if((Get-CafeLauncherRelease) -ne $expectedRelease){throw 'Launcher release lookup must use the active CAFE_RELEASE marker captured at startup.'}
if($definitions['Invoke-GamingProfile'] -notmatch 'Launch-ProfileApps -SkipGHub -ProfileName \$ProfileName' -or
   $definitions['Invoke-GamingProfile'] -notmatch 'Request-LogitechLiveDPI -DPI'){
    throw 'Profile actions must skip G HUB while retaining custom live DPI.'
}
if($psSource -notmatch '(?m)^New-Tile "LAUNCH ALL" 0 \{ Launch-ProfileApps \}' -or
   $psSource -notmatch '(?m)^New-Tile "Logitech G HUB" 5 \{ Open-GHub \}'){
    throw 'Standalone Launch All and G HUB buttons must remain unchanged.'
}
if($definitions['Show-ProfileEditor'] -notmatch 'Mouse Options \(no G HUB\)'){
    throw 'Profile editor must explain that Launch Apps skips G HUB.'
}
$script:TestGHubCalls=0
$script:TestSpotifyCalls=0
$script:TestWebsiteUrls=New-Object System.Collections.ArrayList
$script:GamingProfiles=@{}
foreach($profileName in @('FabMode','ArliMode','BrileMode','ArmlMode','OliMode','Provmode')){
    $script:GamingProfiles[$profileName]=@{LaunchWebsiteEnabled=$true;LaunchWebsiteUrl='https://metastack.gg/'}
}
function Start-DetectedSteam {}
function Launch-App {param([string]$Name,[string[]]$Paths)}
function Open-FaceitMatchmaking {}
function Open-Spotify {$script:TestSpotifyCalls++}
function Open-ProfileWebsite {param([string]$Url);[void]$script:TestWebsiteUrls.Add($Url)}
function Get-ProfileLaunchWebsite {param([string]$ProfileName);return $script:GamingProfiles[$ProfileName].LaunchWebsiteUrl}
function Open-GHub {$script:TestGHubCalls++}
function Open-MousePointerOptions {}
function Write-Log {param([string]$Message,[string]$Level='INFO')}
Invoke-Expression $definitions['Launch-ProfileApps']
Launch-ProfileApps -SkipGHub -ProfileName ArliMode
if($script:TestGHubCalls -ne 0){throw 'Profile launch unexpectedly starts G HUB.'}
if($script:TestWebsiteUrls.Count -ne 1 -or $script:TestWebsiteUrls[0] -ne 'https://metastack.gg/' -or $script:TestSpotifyCalls -ne 0){throw 'ArliMode must open its default website instead of Spotify.'}
foreach($otherProfile in @('BrileMode','ArmlMode','OliMode','Provmode')){Launch-ProfileApps -SkipGHub -ProfileName $otherProfile}
if($script:TestWebsiteUrls.Count -ne 5 -or $script:TestSpotifyCalls -ne 0){throw 'Other profiles must open their configured websites instead of Spotify.'}
Launch-ProfileApps -SkipGHub -ProfileName FabMode
if($script:TestWebsiteUrls.Count -ne 6 -or $script:TestSpotifyCalls -ne 0){throw 'FabMode must open its configured website instead of Spotify.'}
$script:GamingProfiles['FabMode'].LaunchWebsiteUrl='https://example.com/'
Launch-ProfileApps -SkipGHub -ProfileName FabMode
if($script:TestWebsiteUrls.Count -ne 7 -or $script:TestWebsiteUrls[6] -ne 'https://example.com/'){throw 'Custom website URL was not respected.'}
$script:GamingProfiles['FabMode'].LaunchWebsiteEnabled=$false
Launch-ProfileApps -SkipGHub -ProfileName FabMode
if($script:TestWebsiteUrls.Count -ne 7){throw 'Disabled second website must not launch.'}
Launch-ProfileApps
if($script:TestGHubCalls -ne 1){throw 'Standalone Launch All must still open G HUB.'}
if($script:TestWebsiteUrls.Count -ne 7 -or $script:TestSpotifyCalls -ne 1){throw 'Standalone Launch All must still open Spotify.'}

# Preview UI: fixed-coordinate label overlays have been replaced by isolated
# table cells on distinct tabs, so labels cannot cover neighboring inputs.
$editorSource=$definitions['Show-ProfileEditor']
foreach($historyFunction in @('Get-CafeMirrorGraphicsHistoryJson','ConvertFrom-CafeBackendGraphicsHistory','Get-CafeGraphicsHistoryPreset','Set-CafeGraphicsHistoryUi','New-CafeGraphicsHistoryWorker')){
    if(-not $definitions.ContainsKey($historyFunction)){
        throw ('Backend graphics history helper missing: '+$historyFunction)
    }
}
$historyLoadStart=$editorSource.IndexOf('$loadHistory.Add_Click({',[StringComparison]::Ordinal)
$historyLoadEnd=$editorSource.IndexOf('}.GetNewClosure())',$historyLoadStart,[StringComparison]::Ordinal)
if($historyLoadStart -lt 0 -or $historyLoadEnd -le $historyLoadStart){throw 'Cannot identify graphics history load handler.'}
$historyLoadBody=$editorSource.Substring($historyLoadStart,$historyLoadEnd-$historyLoadStart)
$historyWorkerSource=[IO.File]::ReadAllText((Join-Path $repoRoot 'shared-features\GraphicsHistoryBackgroundWorker.cs'))
if(-not $editorSource.Contains('$worker.Add_RunWorkerCompleted({') -or
   $editorSource -notmatch '\$worker\.RunWorkerAsync\(\$historyUri\)' -or
   $historyLoadBody -notmatch '/v1/graphics/.*/history\?limit=4' -or
   $editorSource -notmatch '\$worker\.RequestContext=\$historyUiContext' -or
   $editorSource -notmatch '\$request=\$sender\.RequestContext' -or
   $editorSource -notmatch 'Set-CafeGraphicsHistoryUi -Context \$request -ErrorMessage \$message' -or
   $editorSource -notmatch '\$historyState\.Worker\.IsBusy' -or
   $editorSource -match 'PollTimer' -or
   $historyWorkerSource -notmatch 'class CafeGraphicsHistoryBackgroundWorker : BackgroundWorker' -or
   $historyWorkerSource -notmatch 'public object RequestContext \{ get; set; \}'){
    throw 'Graphics history must load in the background without blocking its button handler.'
}
if($editorSource -notmatch 'You can continue using the editor' -or
   $editorSource -notmatch '\$historyDialog -or \$historyDialog\.IsDisposed -or \$historyDialog\.Disposing'){
    throw 'Background history loading must keep the editor responsive and ignore completion after close.'
}
$restoreStart=$editorSource.IndexOf('$restoreHistory.Add_Click({',[StringComparison]::Ordinal)
$restoreEnd=$editorSource.IndexOf('}.GetNewClosure())',$restoreStart,[StringComparison]::Ordinal)
if($restoreStart -lt 0 -or $restoreEnd -le $restoreStart){throw 'Cannot identify graphics history restore handler.'}
$restoreBody=$editorSource.Substring($restoreStart,$restoreEnd-$restoreStart)
if($restoreBody -notmatch 'Get-CafeGraphicsHistoryPreset' -or $restoreBody -notmatch 'applyGraphicsPresetToEditor' -or
   $restoreBody -match 'Save-ProfileSettings|Sync-ProfileToBackend|Invoke-GraphicsOnly'){
    throw 'History restore must validate and load into the editor without saving or applying graphics.'
}
foreach($tabLabel in @('Mouse','NVIDIA / Display','CS2 / Apps')){
    if(-not $editorSource.Contains("'"+$tabLabel+"'")){
        throw ('Profile editor tab missing: '+$tabLabel)
    }
}
foreach($field in @('Resolution width','Resolution height','Refresh rate (Hz)',
    'Logitech DPI (live, per profile)')){
    if(-not $editorSource.Contains($field)){throw ('Editor field missing: '+$field)}
}
if($editorSource -match 'CfgDownloadUrl|CFG URL|\.cfg URL'){
    throw 'CFG download URL must remain hidden from the profile editor.'
}
if($editorSource -notmatch 'New-EditorTabGrid' -or
   $editorSource -notmatch 'New-EditorTabNumber' -or
   $editorSource -notmatch 'SetColumnSpan' -or
   $editorSource -notmatch 'Add-EditorTabField'){
    throw 'Tab layout must use separate responsive table-layout field cells.'
}
if($editorSource -match 'New-EditorLabel \$dialog ''Resolution (?:width|height)'''){
    throw 'Old overlapping absolute-positioned resolution labels are still present.'
}
if($editorSource -notmatch '\$saveEditorValues = \{' -or
   $editorSource -notmatch 'Save-ProfileSettings' -or
   $editorSource -notmatch 'Sync-ProfileToBackend'){
    throw 'Tab redesign must preserve local saving and backend sync.'
}
foreach($fn in @('New-EditorTabGrid','Add-EditorTabField','New-EditorTabNumber','Add-EditorTabWide')){
    if(-not $definitions.ContainsKey($fn)){throw ('Tab layout helper missing: '+$fn)}
}
# Construct the field layout without opening CafeLauncher or touching devices.
Add-Type -AssemblyName System.Windows.Forms
Invoke-Expression $definitions['Test-CafeHistoryUiSelection']
Invoke-Expression $definitions['Set-CafeGraphicsHistoryUi']
$historyUiTestContext=@{
    HistoryChoice=(New-Object System.Windows.Forms.ComboBox)
    LoadButton=(New-Object System.Windows.Forms.Button)
    RestoreButton=(New-Object System.Windows.Forms.Button)
    StatusLabel=(New-Object System.Windows.Forms.Label)
    HistoryState=[pscustomobject]@{Loaded=$false}
}
try{
    $historyUiTestContext.HistoryChoice.Tag=[object[]]@()
    $historyUiTestContext.LoadButton.Enabled=$false
    Set-CafeGraphicsHistoryUi -Context $historyUiTestContext -ErrorMessage 'HTTP 503 test failure'
    if($historyUiTestContext.StatusLabel.Text -notmatch 'History load failed: HTTP 503' -or
       -not $historyUiTestContext.LoadButton.Enabled -or $historyUiTestContext.RestoreButton.Enabled){
        throw 'Graphics history error handling must report failures, restore the Load button, and keep unavailable history disabled.'
    }
    $historyUiTestContext.LoadButton.Enabled=$false
    Set-CafeGraphicsHistoryUi -Context $historyUiTestContext -NoHistory
    if($historyUiTestContext.HistoryChoice.Items.Count -ne 1 -or
       $historyUiTestContext.HistoryChoice.Enabled -or
       $historyUiTestContext.RestoreButton.Enabled -or
       -not $historyUiTestContext.LoadButton.Enabled -or
       -not $historyUiTestContext.HistoryState.Loaded){
        throw 'An empty backend or mirror history must show an empty-history state and permit retry.'
    }
}finally{
    $historyUiTestContext.HistoryChoice.Dispose();$historyUiTestContext.LoadButton.Dispose()
    $historyUiTestContext.RestoreButton.Dispose();$historyUiTestContext.StatusLabel.Dispose()
}
if($psSource -notmatch '(?s)Add-Type -ReferencedAssemblies @\(''System.Windows.Forms'',''System.Drawing''\) -TypeDefinition @''\r?\n(?<editorControls>.*?)\r?\n''@'){
    throw 'Profile editor wheel-aware controls were not found.'
}
Add-Type -ReferencedAssemblies @('System.Windows.Forms','System.Drawing') -TypeDefinition $Matches['editorControls']
$WHITE=[System.Drawing.Color]::White
foreach($fn in @('New-EditorTabGrid','Add-EditorTabField','New-EditorTabNumber','Add-EditorTabWide')){
    Invoke-Expression $definitions[$fn]
}
$page=New-Object System.Windows.Forms.TabPage
$page.Size=New-Object System.Drawing.Size(660,330)
$grid=New-EditorTabGrid -Page $page -Rows 2
$n1=New-EditorTabNumber -Grid $grid -Title 'Resolution width' -Column 0 -Row 0 -Min 640 -Max 7680 -Value 1920
$n2=New-EditorTabNumber -Grid $grid -Title 'Resolution height' -Column 1 -Row 0 -Min 480 -Max 4320 -Value 1080
if($grid.ColumnCount -ne 2 -or $n1.Value -ne 1920 -or $n2.Value -ne 1080){
    throw 'Tabbed editor layout or numeric values were not built correctly.'
}
$page.Dispose()
$dashboardSource=$psSource.Substring($psSource.IndexOf('# Modern CafeLauncher dashboard.'))
if($dashboardSource -notmatch 'New-Object System.Windows.Forms.TabControl' -or
   $dashboardSource -notmatch 'Update-SelectedProfileCard' -or
   $dashboardSource -match 'Refresh-DashboardProfiles' -or
   $dashboardSource -notmatch "Update-SelectedProfileCard -Name 'FabMode'" -or
   $dashboardSource -notmatch 'Refresh-SelectedProfileCard -Name \$selectedProfile' -or
   $dashboardSource -notmatch 'Show Logs' -or
   $dashboardSource -notmatch 'Tools & Apps'){
    throw 'Main dashboard, selected-profile GitHub refresh, profile summary, tools, or collapsible logs are missing, or dashboard still refreshes every profile.'
}
$liveLogHistory=@($psAst.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Initialize-LiveLogHistory'},$true))
if($liveLogHistory.Count -ne 1 -or
   $liveLogHistory[0].Extent.Text -notmatch "Name 'Retained log load' -Group Later" -or
   $liveLogHistory[0].Extent.Text -notmatch '\[CafeLiveLogHistoryBackgroundWorker\]::new' -or
   $liveLogHistory[0].Extent.Text -match 'Add_RunWorkerCompleted' -or
   $psSource -notmatch 'Task\.Factory\.StartNew' -or
   $psSource -notmatch '\$worker\.IsBusy\)\{return\}' -or
   $liveLogHistory[0].Extent.Text -notmatch '\$script:LiveLogHydrationTimer\.Start\(\)' -or
   $psSource -notmatch '\$script:LiveLogHydrationTimer\.Interval=15' -or
   $psSource -notmatch '\$processed -lt 15' -or
   $liveLogHistory[0].Extent.Text -notmatch '\$script:LiveLogHydrated' -or
   $dashboardSource -notmatch '\$logToggle\.Add_Click\(\{(?s:.*?)Initialize-LiveLogHistory' -or
   $psSource -notmatch '\$liveSequence -gt \$script:LiveLogHydrationCutoff'){
    throw 'Retained LIVE LOGS history must load on demand, retry after failure, and suppress queued duplicates.'
}
if(([regex]::Matches($psSource,'Initialize-LiveLogHistory')).Count -ne 2){
    throw 'Retained LIVE LOGS history must only be initialized by its helper and the Show Logs action.'
}
if($editorSource -notmatch 'Refresh-ProfileFromBackend -ProfileName \$ProfileName -PassThruSnapshot' -or
   $editorSource -notmatch 'Get-ProfileGraphicsPreset -ProfileName \$ProfileName -CloudSnapshot \$editorSnapshot' -or
   $editorSource -notmatch 'Get-ProfileCfgSensitivity -ProfileName \$ProfileName -CloudSnapshot \$editorSnapshot' -or
   $editorSource -notmatch 'Get-ProfileGraphicsPreset -ProfileName \$ProfileName -LocalOnly' -or
   $editorSource -notmatch 'Get-ProfileCfgSensitivity -ProfileName \$ProfileName .* -LocalOnly' -or
   $editorSource -notmatch '\$voiceCfg=\[string\]\$editorSnapshot\.Cfg' -or
   $editorSource -notmatch 'Resolve-PendingProfileChanges -ProfileName \$ProfileName' -or
   $editorSource -notmatch 'Confirm-LocalProfileApply -ProfileName \$ProfileName -Source \$profileSource -Action edit' -or
   $editorSource -notmatch '\[void\]\$dialog\.ShowDialog\(\$form\)'){
    throw 'Opening the profile editor must refresh its profile and graphics from the backend/mirror and require explicit local fallback confirmation.'
}
$queuedSaveGuard='$resolveQueuedBackendWriteBeforeSave'
$saveLocalStart=$editorSource.IndexOf('$saveLocal.Add_Click(',[StringComparison]::Ordinal)
$saveSyncStart=$editorSource.IndexOf('$saveSync.Add_Click(',[StringComparison]::Ordinal)
$saveLocalBlock=if($saveLocalStart -ge 0 -and $saveSyncStart -gt $saveLocalStart){$editorSource.Substring($saveLocalStart,$saveSyncStart-$saveLocalStart)}else{''}
$saveSyncBlock=if($saveSyncStart -ge 0){$editorSource.Substring($saveSyncStart)}else{''}
$localGuardAt=$saveLocalBlock.IndexOf("if(& $queuedSaveGuard){return}",[StringComparison]::Ordinal)
$localSaveAt=$saveLocalBlock.IndexOf('& $saveEditorValues',[StringComparison]::Ordinal)
$syncGuardAt=$saveSyncBlock.IndexOf("if(& $queuedSaveGuard){return}",[StringComparison]::Ordinal)
$syncSaveAt=$saveSyncBlock.IndexOf('& $saveEditorValues',[StringComparison]::Ordinal)
$saveEditorBlock=[regex]::Match($editorSource,'(?s)\$saveEditorValues\s*=\s*\{.*?(?=\r?\n\s*\$saveLocal\.Add_Click)')
if($editorSource -notmatch '\$resolveQueuedBackendWriteBeforeSave\s*=\s*\{' -or
   $localGuardAt -lt 0 -or $localSaveAt -lt $localGuardAt -or
   $syncGuardAt -lt 0 -or $syncSaveAt -lt $syncGuardAt -or
   -not $saveEditorBlock.Success -or $saveEditorBlock.Value -match 'Clear-CafeBackendQueue'){
    throw 'A durable ambiguous backend request must be resolved before a new editor save and must not be cleared by local save staging.'
}
$graphicsReader=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-ProfileGraphicsPreset'},$true))
if($graphicsReader.Count -ne 1 -or $graphicsReader[0].Extent.Text -notmatch '\[switch\]\$RequireVerifiedCloud' -or
   $graphicsReader[0].Extent.Text -notmatch 'if\(\$RequireVerifiedCloud\)\{throw'){
    throw 'Editor cloud graphics refresh must fail closed so local fallback requires a separate user confirmation.'
}
$cfgSourceFunction=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-ProfileCfgSource'},$true))
$cfgFallbackFunction=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Confirm-LocalProfileCfgFallback'},$true))
if($cfgSourceFunction.Count -ne 1 -or
   $cfgSourceFunction[0].Extent.Text -notmatch '\[switch\]\$UseSnapshotOnly' -or
   $cfgSourceFunction[0].Extent.Text -notmatch 'Confirm-LocalProfileCfgFallback' -or
   $cfgSourceFunction[0].Extent.Text -notmatch '\$CloudSnapshot' -or
   $cfgFallbackFunction.Count -ne 1 -or
   $cfgFallbackFunction[0].Extent.Text -notmatch 'Get-CafeCfgFileSha256' -or
   $cfgFallbackFunction[0].Extent.Text -notmatch 'Button2'){
    throw 'Apply CFG source must reuse its verified snapshot or require default-cancel confirmation with local path/hash.'
}
$startupTimerMatch=[regex]::Match($dashboardSource,'\$startupTimer\s*=\s*New-Object System\.Windows\.Forms\.Timer')
if(-not $startupTimerMatch.Success){throw 'Startup update timer is missing.'}
$startupSource=$dashboardSource.Substring($startupTimerMatch.Index)
if($startupSource -match 'Refresh-DashboardProfiles|Refresh-ProfileFromBackend'){
    throw 'Dashboard startup must not refresh all backend profiles.'
}
$pendingResolver=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Resolve-PendingProfileChanges'},$true))
$pendingResolverText=if($pendingResolver.Count -eq 1){$pendingResolver[0].Extent.Text}else{''}
if($pendingResolver.Count -ne 1 -or
   $pendingResolverText -notmatch 'PendingTarget\[\$ProfileName\].*GitHubLegacy' -or
   $pendingResolverText -notmatch 'Sync-ProfileToBackend' -or
   $pendingResolverText -notmatch 'Get-CafeBackendSyncToken' -or
   $pendingResolverText -notmatch 'Get-CafeBackendSnapshot' -or
   $pendingResolverText -notmatch 'Clear-CafeBackendQueue' -or
   $pendingResolverText -notmatch 'local changes waiting to sync to the backend'){
    throw 'Pending backend edits must be preserved, sync only to the backend, and discard only after a fresh backend read.'
}
$profileApply=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-GamingProfile'},$true))
$graphicsApply=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-GraphicsOnly'},$true))
$playExec=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Start-CS2WithProfileCfg'},$true))
if($profileApply.Count -ne 1 -or $profileApply[0].Extent.Text -notmatch 'Resolve-PendingProfileChanges' -or
   $graphicsApply.Count -ne 1 -or $graphicsApply[0].Extent.Text -notmatch 'Resolve-PendingProfileChanges' -or
   $playExec.Count -ne 1 -or $playExec[0].Extent.Text -notmatch 'Resolve-PendingProfileChanges'){
    throw 'Profile and graphics apply actions must resolve unsynced edits before using cloud settings.'
}
$profileApplyBody=$profileApply[0].Extent.Text
$playCfgCore=@($psAst.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Install-CafePlayExecCfg'},$true))
if($profileApplyBody -notmatch 'Refresh-ProfileFromBackend -ProfileName \$ProfileName -PassThruSnapshot' -or
   $profileApplyBody -notmatch 'Get-ProfileGraphicsPreset -ProfileName \$ProfileName -CloudSnapshot \$profileSnapshot' -or
   $profileApplyBody -notmatch 'Install-ProfileCfg .* -CloudSnapshot \$profileCfgSnapshot -UseSnapshotOnly' -or
   $playExec[0].Extent.Text -notmatch 'Refresh-ProfileFromBackend -ProfileName \$ProfileName -PassThruSnapshot' -or
   $playExec[0].Extent.Text -notmatch 'Install-CafePlayExecCfg -Kind Profile .* -CloudSnapshot \$profileSnapshot' -or
   $playCfgCore.Count -ne 1 -or $playCfgCore[0].Extent.Text -notmatch 'Install-ProfileCfg .* -CloudSnapshot \$CloudSnapshot -UseSnapshotOnly'){
    throw 'Apply and Play + Exec must install their CFG from the same verified profile snapshot used for refresh.'
}
$graphicsRefreshAt=$profileApplyBody.IndexOf('Get-ProfileGraphicsPreset -ProfileName $ProfileName -RequireVerifiedCloud',[StringComparison]::Ordinal)
$routineStartAt=$profileApplyBody.IndexOf('full routine started',[StringComparison]::Ordinal)
if($graphicsRefreshAt -lt 0 -or $routineStartAt -le $graphicsRefreshAt -or
   $profileApplyBody -notmatch '\$script:GamingProfiles\[\$ProfileName\]\.ScalingMode=\[int\]\$graphicsPreset\.ScalingMode' -or
   $profileApplyBody -notmatch 'No profile actions were applied' -or
   $profileApplyBody -notmatch 'Cloud Graphics Refresh Failed'){
    throw 'Normal profile Apply must verify the cloud graphics preset, use its ScalingMode, and cancel before all actions if verification fails.'
}
if($dashboardSource -match "New-CafeLabel -Text 'v\d{4}\.\d{2}\.\d{2}\.\d+'" -or
   $dashboardSource -notmatch "New-CafeLabel -Text \('v'\+\(Get-CafeLauncherRelease\)\)" -or
   $psSource -notmatch 'Check-CafeLauncherUpdates -Manual'){
    throw 'Version badge must use the active CAFE_RELEASE marker and manual update checks must remain wired.'
}
if($psSource -match 'CAFE_PREVIEW_BRANCH|\$script:PreviewBranch|UI PREVIEW' -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'Test-LauncherIsCurrent -CurrentPath \$source -RemoteBlobSha \$remote\.sha' -or
    $definitions['Check-CafeLauncherUpdates'] -notmatch '\$remoteRelease -lt \$runningRelease' -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'CafeLauncher Update Available'){
    throw 'Production dashboard must use normal verified main-branch updates without preview restrictions.'
}
if($definitions['Check-CafeLauncherUpdates'] -notmatch '\$runningReleaseText=Get-CafeLauncherRelease' -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'Newer Build Already Installed' -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'Click OK to restart' -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'Restart-CafeLauncherAfterUpdate -Path \$source' -or
   $batchSource -notmatch '(?m)^:CAFE_LAUNCH\r?$' -or
   $batchSource -notmatch 'set "CAFE_RESTART_SIGNAL=' -or
   $batchSource -notmatch 'if exist "%CAFE_RESTART_SIGNAL%"' -or
   $batchSource -notmatch 'goto CAFE_LAUNCH' -or
   $batchSource -match '(?im)^start\s+""\s+powershell\.exe' -or
   $definitions['Restart-CafeLauncherAfterUpdate'] -notmatch '\$env:CAFE_RESTART_SIGNAL' -or
   $definitions['Restart-CafeLauncherAfterUpdate'] -notmatch '\[IO\.File\]::WriteAllText\(\$restartSignal' -or
   $definitions['Restart-CafeLauncherAfterUpdate'] -match 'Start-Process' -or
   $definitions['Restart-CafeLauncherAfterUpdate'] -notmatch '\[System\.Windows\.Forms\.Application\]::Exit\(\)'){
    throw 'Launcher updates must exit through the supervising BAT loop so the next PowerShell process starts only after the old one exits.'
}
$startupAt=$psSource.IndexOf('$startupTimer.Add_Tick({')
if($startupAt -lt 0){throw 'Startup inventory timer is missing.'}
$startupSource=$psSource.Substring($startupAt)
$startupInventoryAt=$startupSource.IndexOf('Get-PCDiagnostics',[StringComparison]::Ordinal)
if($startupSource -match 'Get-PCDiagnostics' -or
   $startupSource -notmatch 'Start-CafeLauncherUpdateCheckAsync' -or
   $definitions['Start-CafeLauncherUpdateCheckAsync'] -notmatch 'RunWorkerAsync\(\)' -or
   $definitions['Start-CafeLauncherUpdateCheckAsync'] -notmatch 'Check-CafeLauncherUpdates -RemoteMetadata \$remote' -or
   $startupInventoryAt -ge 0){
    throw 'Startup must defer PC diagnostics and dispatch the launcher update check asynchronously.'
}
if($definitions['Check-CafeLauncherUpdates'] -match "Update Installed.*Click OK to restart" -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'restart automatically after the update is verified' -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'Restart-CafeLauncherAfterUpdate -Path \$source'){
    throw 'A confirmed verified update must restart without a success acknowledgment dialog.'
}

if($definitions['Show-PCDiagnostics'] -notmatch "Name 'PC diagnostics inventory' -Group Later" -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'CafeLauncher is up to date \(\$runningRelease\)' -or
   $definitions['Check-CafeLauncherUpdates'] -notmatch 'if \(\$Manual\).*CafeLauncher is up to date'){
    throw 'PC inventory must be timed on demand, and a manual up-to-date check must still show its information dialog.'
}
if($editorSource -notmatch 'Sync-ProfileToBackend -ProfileName \$ProfileName -Token \$token' -or
   $editorSource -notmatch 'Confirm backend sync'){
    throw 'Production editor must confirm and sync profile, graphics, and CFG to the backend.'
}

# Construct the production dashboard in memory. No GUI is shown and none
# of the profile / tool button actions are clicked, so no devices are changed.
$dashboardStart=$psSource.IndexOf('# Modern CafeLauncher dashboard.')
$dashboardEnd=$psSource.IndexOf('# PC detection remains available on demand',$dashboardStart)
if($dashboardStart -lt 0 -or $dashboardEnd -le $dashboardStart){
    throw 'Production dashboard code region not found.'
}
$BG=[System.Drawing.Color]::FromArgb(20,23,30)
$PANEL=[System.Drawing.Color]::FromArgb(31,36,46)
$BLUE=[System.Drawing.Color]::FromArgb(35,125,245)
$MUTED=[System.Drawing.Color]::FromArgb(160,170,185)
$script:GamingProfiles=[ordered]@{}
$script:GraphicsPresets=[ordered]@{}
foreach($name in @('FabMode','ArliMode','BrileMode','ArmlMode','OliMode','Provmode')){
    $script:GamingProfiles[$name]=@{LogitechDPI=800;PointerSpeed=10;Width=1920;Height=1080;RefreshHz=360;ConfigFile=($name.ToLower()+'.cfg')}
    $script:GraphicsPresets[$name]=[pscustomobject]@{Settings=[pscustomobject]@{Width=1280;Height=960;RefreshHz=360}}
}
$script:PendingSync=@{}
$script:BackendRevisions=@{}
$script:ProfileRefreshStatus=@{}
$script:ProfileRefreshCalls=New-Object System.Collections.ArrayList
foreach($name in @($script:GamingProfiles.Keys)){$script:PendingSync[$name]=$false;$script:BackendRevisions[$name]=12}
$script:FaceitCredentialRepositoryUrl='file://unused-faceit-test-repository'
$script:FaceitCredentialRoot=Join-Path $env:TEMP ('CafeLauncher-faceit-dashboard-CI-'+[Guid]::NewGuid().ToString('N'))
$script:FaceitCredentialCachePath=Join-Path $script:FaceitCredentialRoot 'cache'
$script:FaceitCredentialRepoPath=Join-Path $script:FaceitCredentialRoot 'repository'
    $script:FaceitCredentialSyncStatePath=Join-Path $script:FaceitCredentialRoot 'sync-status.json'
    $script:FaceitCredentialSyncState=@{}
$script:FaceitDeviceSettingsPath=Join-Path $script:FaceitCredentialRoot 'DeviceSettings.json'
$script:FaceitRuntimeVersion='2.0.31'
$script:FaceitDeviceSettings=[ordered]@{Environment='InternetCafe';HomeFeatures=[ordered]@{FaceitAutomation=[ordered]@{Enabled=$false;WebsiteAutoLogin=$false;AntiCheatAutoLogin=$false}}}
function Start-CafeTimingOperation { param([string]$Type,[string]$Name,[string]$Uri,[string]$Group) return 1L }
function Complete-CafeTimingOperation { param([long]$Id,[string]$Outcome,[int]$HttpStatus) }
function Refresh-ProfileFromGitHub {
    param([string]$ProfileName)
    [void]$script:ProfileRefreshCalls.Add($ProfileName)
    $script:ProfileRefreshStatus[$ProfileName]='GitHub'
    return 'GitHub'
}
function Refresh-ProfileFromBackend {
    param([string]$ProfileName)
    [void]$script:ProfileRefreshCalls.Add($ProfileName)
    $script:ProfileRefreshStatus[$ProfileName]='Backend'
    Set-CafeCloudReadSourceDisplay -Source 'Backend'
    return 'Backend'
}
$script:LogPath=Join-Path $env:TEMP ('CafeLauncher-dashboard-CI-'+[Guid]::NewGuid().ToString('N')+'.log')
$script:GitHubRateLimitSnapshot=$null
$script:GitHubRateLimitLabel=$null
$script:CloudReadSource='Checking'
$script:CloudReadSourceLabel=$null
# Load the production dashboard palette explicitly because this CI test evaluates
# the dashboard code separately from the launcher startup sequence.
$paletteMatch=[regex]::Match($psSource,'(?ms)^\$script:DashboardPalette\s*=\s*@\{.*?^\}')
if(-not $paletteMatch.Success){throw 'Production dashboard palette missing.'}
Invoke-Expression $paletteMatch.Value
$accentMatch=[regex]::Match($psSource,'(?ms)^\$script:ProfileAccentColors\s*=\s*@\{.*?^\}')
if(-not $accentMatch.Success){throw 'Production profile accent palette missing.'}
Invoke-Expression $accentMatch.Value
foreach($faceitDashboardHelper in @('Get-FaceitAutomationSettings','Get-FaceitExpectedAccount','Test-FaceitAutomationEnabled','Save-FaceitDeviceSettings','Save-FaceitSettingsFromUi','Get-FaceitPortableRuntimePath','Get-FaceitCredentialCacheFile','Get-FaceitCredentialDeleteMarker','Get-FaceitCredentialFileFingerprint','Update-FaceitCredentialStatus','Update-FaceitRuntimeStatus','Update-FaceitSettingsPanel')){
    if(-not $definitions.ContainsKey($faceitDashboardHelper)){throw ('FACEIT Settings helper is missing: '+$faceitDashboardHelper)}
    Invoke-Expression $definitions[$faceitDashboardHelper]
}
foreach($dashboardHelper in @('New-CafeRoundedPath','Update-CafeDashboardRoundedRegion')){
    if(-not $definitions.ContainsKey($dashboardHelper)){throw ('Production dashboard helper missing: '+$dashboardHelper)}
    if($dashboardHelper -eq 'Update-CafeDashboardRoundedRegion'){
        # Region assignment can provoke platform-specific native resize callbacks;
        # the drawing test below isolates the owner-drawn tab callback itself.
        Set-Item -Path ("Function:\global:"+$dashboardHelper) -Value {param($Control,[int]$Radius=8)}
    }else{
        Set-Item -Path ("Function:\global:"+$dashboardHelper) -Value ([scriptblock]::Create($definitions[$dashboardHelper]))
    }
}
$form=$null
try {
    $script:CafeLauncherTestMode=$false
    Invoke-Expression $psSource.Substring($dashboardStart,$dashboardEnd-$dashboardStart)
    # This synthetic legacy Settings fixture is not the installed Windows account route.
    function Test-CafeManagedHomeLifecycleGuard {return $false}
    $drawHandlerStart=$psSource.IndexOf('$tabs.Add_DrawItem({',[StringComparison]::Ordinal)
    $drawHandlerEnd=$psSource.IndexOf('}.GetNewClosure())',$drawHandlerStart,[StringComparison]::Ordinal)
    if($drawHandlerStart -lt 0 -or $drawHandlerEnd -le $drawHandlerStart){throw 'Owner-drawn dashboard tab handler was not found.'}
    $drawHandlerSource=$psSource.Substring($drawHandlerStart,$drawHandlerEnd-$drawHandlerStart)
    if(-not $psSource.Contains('$tabs.DrawMode=[System.Windows.Forms.TabDrawMode]::OwnerDrawFixed')){
        throw 'Dashboard tabs must keep owner-draw mode enabled.'
    }
    foreach($requiredDrawFeature in @('$path=New-CafeRoundedPath','$e.Graphics.FillPath','$e.Graphics.DrawString')){
        if(-not $drawHandlerSource.Contains($requiredDrawFeature)){throw ('Owner-drawn dashboard tab handler is missing: '+$requiredDrawFeature)}
    }
    if($drawHandlerSource -notmatch '\$textBounds\s*=\s*\[System\.Drawing\.RectangleF\]::new' -or
       $drawHandlerSource -notmatch '\.DrawString\([^\r\n]*\$textBounds,\$format\)'){
        throw 'Owner-drawn tabs must use RectangleF bounds when rendering their labels.'
    }
    $roundingBounds=[System.Drawing.Rectangle]::new(0,0,80,24)
    $roundingPath=New-CafeRoundedPath -Bounds $roundingBounds -Radius 6
    try{
        if($roundingPath -isnot [System.Drawing.Drawing2D.GraphicsPath] -or $roundingPath.PointCount -lt 4){
            throw 'Rounded dashboard geometry must produce a nonempty GraphicsPath.'
        }
    }finally{$roundingPath.Dispose()}
    if($tabs.TabPages.Count -ne 3 -or $script:ProfileSelector.Items.Count -ne 6 -or
       ($script:ProfileSelector.Items -join '|') -cne ($script:GamingProfiles.Keys -join '|') -or
       $script:ProfileDashboardButtons.Count -ne 8 -or $script:ProfileSelector.DropDownStyle -ne 'DropDownList'){
        throw 'Dashboard must construct one selector covering all six profiles and eight independent actions.'
    }
    if($script:ProfileTopRow.GetControlFromPosition(0,0) -ne $script:ProfileSelector -or
       $script:ProfileTopRow.GetControlFromPosition(1,0) -ne $script:ProfileDashboardButtons.Edit -or
       $script:ProfileTopRow.GetControlFromPosition(2,0) -ne $script:ProfileDashboardButtons.DoAll){
        throw 'Top profile controls are not in selector/Edit/Do All order.'
    }
    foreach($action in @('Apply','Graphics','Play','LogFc','Repeek','Capture','Edit','DoAll')){
        if($script:ProfileDashboardButtons[$action].Tag -cne $action){throw 'Profile action identity changed.'}
    }
    # Profile-only visual hierarchy is native, accessible and static (no
    # new per-resize drawing work, network or device actions).
    function Get-ContrastRatio([Drawing.Color]$Foreground,[Drawing.Color]$Background){
        function Get-Luminance([Drawing.Color]$C){
            $x=@($C.R,$C.G,$C.B)|ForEach-Object{$v=[double]$_/255;if($v -le 0.04045){$v/12.92}else{[Math]::Pow(($v+0.055)/1.055,2.4)}}
            return (0.2126*$x[0]+0.7152*$x[1]+0.0722*$x[2])
        }
        $a=Get-Luminance $Foreground;$b=Get-Luminance $Background
        return (([Math]::Max($a,$b)+0.05)/([Math]::Min($a,$b)+0.05))
    }
    $palette=$script:DashboardPalette
    foreach($role in @('DoAll','Apply','Graphics','Play','Edit','LogFc','Repeek','Capture')){
        $button=$script:ProfileDashboardButtons[$role]
        if(-not $button.TabStop -or $button.AccessibleName -cne $button.Text){throw 'Accessible profile action identity lost.'}
        # Exercise both style states without changing system accessibility settings.
        $fixtureButton=[Windows.Forms.Button]::new()
        try{
            $fixtureButton.Tag=$role;$fixtureButton.Text=$button.Text
            Style-CafeProfileDashboardButton $fixtureButton -HighContrast:$false
            $main=$role -cin @('Apply','Graphics','Play')
            $expectedBack=if($role -ceq 'DoAll'){$palette.ProfileAction}elseif($main){$palette.ProfileMain}else{$palette.ProfileQuick}
            if($fixtureButton.BackColor -ne $expectedBack -or $fixtureButton.Region -or $fixtureButton.FlatStyle -ne 'Flat'){throw 'Profile visual roles or native layout changed.'}
            foreach($bgColor in @($fixtureButton.BackColor,$fixtureButton.FlatAppearance.MouseOverBackColor,$fixtureButton.FlatAppearance.MouseDownBackColor)){
                if((Get-ContrastRatio $fixtureButton.ForeColor $bgColor) -lt 4.5){throw 'Profile button state has low text contrast.'}
            }
            Style-CafeProfileDashboardButton $fixtureButton -HighContrast:$true
            if($fixtureButton.FlatStyle -ne 'System' -or $fixtureButton.ForeColor -ne [Drawing.SystemColors]::ControlText -or $fixtureButton.BackColor -ne [Drawing.SystemColors]::Control -or -not $fixtureButton.UseVisualStyleBackColor){throw 'High-contrast action must use the native system style.'}
        }finally{$fixtureButton.Dispose()}
    }
    if($script:ProfileSelector.AccessibleName -cne 'Choose profile' -or $script:ProfileSelector.TabIndex -ne 0){throw 'Accessible profile selector lost.'}
    $keyboardRows=@($script:ProfileTopRow,$script:ProfileMainRow,$script:ProfileQuickRow)
    for($i=0;$i -lt $keyboardRows.Count;$i++){
        $row=$keyboardRows[$i]
        if($row.TabIndex -ne $i){throw 'Profile row keyboard order changed.'}
        $current=$null
        for($j=0;$j -lt 3;$j++){
            $current=$row.GetNextControl($current,$true)
            if($current -ne $row.GetControlFromPosition($j,0) -or -not $current.TabStop){throw 'Native profile tab order changed.'}
        }
    }
    # Render the actual ComboBox owner-draw event to an offscreen bitmap.
    $bitmap=[Drawing.Bitmap]::new(320,40);$graphics=[Drawing.Graphics]::FromImage($bitmap)
    try{
        $drawMethod=[Windows.Forms.ComboBox].GetMethod('OnDrawItem',[Reflection.BindingFlags]'Instance,NonPublic')
        foreach($index in 0..5){
            foreach($state in @([Windows.Forms.DrawItemState]::None,[Windows.Forms.DrawItemState]::Selected,[Windows.Forms.DrawItemState]::Focus)){
                $drawArgs=[Windows.Forms.DrawItemEventArgs]::new($graphics,$script:ProfileSelector.Font,[Drawing.Rectangle]::new(0,0,320,40),$index,$state,$script:ProfileSelector.ForeColor,$script:ProfileSelector.BackColor)
                $null=$drawMethod.Invoke($script:ProfileSelector,@($drawArgs))
            }
        }
    }finally{$graphics.Dispose();$bitmap.Dispose()}
    foreach($fg in @($palette.Text,$palette.ProfileStatusWarning,$palette.ProfileStatusVerified,$palette.Muted)){
        if((Get-ContrastRatio $fg $palette.Background) -lt 4.5){throw 'Profile status text has low contrast.'}
    }
    if($script:FaceitCredentialStatusLabel.Text -or $script:FaceitRuntimeStatusLabel.Text){
        throw 'Hidden Settings status must not be inspected at dashboard construction.'
    }
    $null=$tabs.Handle
    $tabs.SelectedTab=$script:FaceitSettingsTab
    if($tabs.SelectedTab -ne $script:FaceitSettingsTab){throw 'Settings entry did not finish its fresh status check.'}
    if(-not $script:FaceitCredentialStatusLabel.Text.StartsWith('NOT SAVED') -or
       (-not $script:FaceitRuntimeStatusLabel.Text.StartsWith('READY') -and -not $script:FaceitRuntimeStatusLabel.Text.StartsWith('NOT READY')) -or
       $script:FaceitRuntimeStatusLabel.Text -notlike '*profile*'){
        throw ('Settings status text mismatch: credential="'+$script:FaceitCredentialStatusLabel.Text+'"; runtime="'+$script:FaceitRuntimeStatusLabel.Text+'".')
    }
    $fixtureCache=Get-FaceitCredentialCacheFile -ProfileName 'FabMode'
    $fixtureRepoFile=Join-Path (Join-Path $script:FaceitCredentialRepoPath 'credentials') 'FabMode.json'
    foreach($fixturePath in @((Split-Path -Parent $fixtureCache),(Split-Path -Parent $fixtureRepoFile))){if(-not(Test-Path -LiteralPath $fixturePath -PathType Container)){New-Item -ItemType Directory -Path $fixturePath -Force | Out-Null}}
    [IO.File]::WriteAllText($fixtureCache,'synthetic-encrypted-record-fixture')
    [IO.File]::WriteAllText($fixtureRepoFile,'synthetic-encrypted-record-fixture')
    $fixtureFingerprint=Get-FaceitCredentialFileFingerprint -Path $fixtureCache
    $script:FaceitCredentialSyncState['FabMode']=[ordered]@{Status='Synced';Fingerprint=$fixtureFingerprint;SyncedAtUtc=[DateTime]::UtcNow.ToString('o')}
    Update-FaceitCredentialStatus
    if(-not $script:FaceitCredentialStatusLabel.Text.StartsWith('SYNCED') -or $script:FaceitCredentialStatusLabel.Text -notlike '*FabMode*'){
        throw ('Settings did not clearly identify a synced FabMode credential: '+$script:FaceitCredentialStatusLabel.Text)
    }
    $script:FaceitCredentialProfileCombo.SelectedItem='BrileMode'
    if(-not $script:FaceitCredentialStatusLabel.Text.StartsWith('NOT SAVED') -or $script:FaceitCredentialStatusLabel.Text -notlike '*BrileMode*'){
        throw ('Settings did not show credential status for the newly selected profile: '+$script:FaceitCredentialStatusLabel.Text)
    }
    $script:FaceitCredentialProfileCombo.SelectedItem='FabMode'
    if($tabs.TabPages[2].Text -cne 'Settings' -or
       $script:FaceitEnvironmentCombo.Items.Count -ne 2 -or
       [string]$script:FaceitEnvironmentCombo.Items[0] -notlike 'Internet Caf*' -or
       [string]$script:FaceitEnvironmentCombo.Items[1] -cne 'Home PC' -or
       $script:FaceitPasswordInput.UseSystemPasswordChar -ne $true -or
       $script:FaceitSaveCredentialButton.Text -cne 'Save + Sync Encrypted'){
        throw ('FACEIT Settings control contract mismatch: tab='+[string]$tabs.TabPages[2].Text+'; itemCount='+[string]$script:FaceitEnvironmentCombo.Items.Count+'; env0='+([string]$script:FaceitEnvironmentCombo.Items[0] -ceq 'Internet Cafe')+'; env1='+([string]$script:FaceitEnvironmentCombo.Items[1] -ceq 'Home PC')+'; masked='+([bool]$script:FaceitPasswordInput.UseSystemPasswordChar)+'; saveExact='+($script:FaceitSaveCredentialButton.Text -ceq 'Save + Sync Encrypted')+'; saveLen='+[string]$script:FaceitSaveCredentialButton.Text.Length)
    }
    $positionedSettingsLabels=@($profileLabel,$loginLabel,$passwordLabel,$script:FaceitCredentialStatusLabel,$script:FaceitRuntimeStatusLabel)
    if(@($positionedSettingsLabels|Where-Object {$_.Dock -ne [System.Windows.Forms.DockStyle]::None}).Count -gt 0){
        throw 'Positioned FACEIT Settings labels must not dock over their input fields or action buttons.'
    }
    $script:FaceitEnvironmentCombo.SelectedItem=$script:FaceitEnvironmentCombo.Items[1]
    if($script:FaceitExpectedNameInput.Text -cne 'Unn4m3d'){throw 'FabMode FACEIT name default is missing.'}
    $script:FaceitCredentialProfileCombo.SelectedItem='BrileMode'
    if($script:FaceitExpectedNameInput.Text){throw 'BrileMode inherited another profile FACEIT name.'}
    $script:FaceitExpectedNameInput.Text='FixtureBrile'
    # This fixture constructs the dashboard without showing its window.
    $onClick=$script:FaceitSaveExpectedNameButton.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'Instance, NonPublic')
    [void]$onClick.Invoke($script:FaceitSaveExpectedNameButton,@([EventArgs]::Empty))
    $storedFaceitNames=(Get-Content -LiteralPath $script:FaceitDeviceSettingsPath -Raw | ConvertFrom-Json).FaceitAccountNames
    if($storedFaceitNames.BrileMode -cne 'FixtureBrile'){throw 'BrileMode FACEIT name was not saved locally.'}
    $script:FaceitCredentialProfileCombo.SelectedItem='FabMode'
    if($script:FaceitExpectedNameInput.Text -cne 'Unn4m3d'){throw 'Saving BrileMode changed the FabMode FACEIT name.'}
    $script:FaceitAutomationEnabledCheck.Checked=$true
    $script:FaceitWebsiteAutoLoginCheck.Checked=$true
    $script:FaceitAntiCheatAutoLoginCheck.Checked=$true
    $settingsPath=$script:FaceitDeviceSettingsPath
    if(-not(Test-Path -LiteralPath $settingsPath -PathType Leaf) -or -not(Test-FaceitAutomationEnabled)){
        throw 'FACEIT Home PC Settings controls did not persist enabled automation.'
    }
    $savedSettings=Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    if($savedSettings.Environment -cne 'HomePC' -or
       -not [bool]$savedSettings.HomeFeatures.FaceitAutomation.Enabled -or
       -not [bool]$savedSettings.HomeFeatures.FaceitAutomation.WebsiteAutoLogin -or
       -not [bool]$savedSettings.HomeFeatures.FaceitAutomation.AntiCheatAutoLogin){
        throw 'FACEIT Settings controls did not persist the Home PC selections.'
    }
    $script:FaceitEnvironmentCombo.SelectedItem=$script:FaceitEnvironmentCombo.Items[0]
    if(Test-FaceitAutomationEnabled){throw 'FACEIT automation must be inactive in Internet Cafe mode.'}
    $savedSettings=Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    if($savedSettings.Environment -cne 'InternetCafe' -or -not [bool]$savedSettings.HomeFeatures.FaceitAutomation.Enabled){
        throw 'Switching to Internet Cafe did not persist the environment while preserving the explicit Home PC feature choice.'
    }
    $script:FaceitEnvironmentCombo.SelectedItem=$script:FaceitEnvironmentCombo.Items[1]
    if(-not(Test-FaceitAutomationEnabled)){throw 'Returning to Home PC did not restore the explicitly enabled feature state.'}
    $script:FaceitAutomationEnabledCheck.Checked=$false
    $script:FaceitWebsiteAutoLoginCheck.Checked=$false
    $script:FaceitAntiCheatAutoLoginCheck.Checked=$false
    $script:FaceitEnvironmentCombo.SelectedItem=$script:FaceitEnvironmentCombo.Items[0]
    if(Test-FaceitAutomationEnabled){throw 'FACEIT automation remained active after resetting the test controls.'}
    # Selection remains display-only; no action or synchronous network refresh.
    if(-not $script:ProfileSelector.TabStop -or $script:ProfileSelector.TabIndex -ne 0){throw 'Profile selection must support normal keyboard/tab access.'}
    $script:StartupProfileJob='inert pending FabMode result'
    $script:StartupProfileInvalid=$false
    foreach($profileKey in $script:GamingProfiles.Keys){
        $script:ProfileSelector.SelectedIndex=$script:ProfileSelector.Items.IndexOf($profileKey)
        if($script:SelectedProfile -cne $profileKey -or $script:SelectedProfileTitle.Text -cne $profileKey -or $script:ProfileRefreshCalls.Count){
            throw 'Selecting one profile must not invoke an action or refresh a different profile.'
        }
    }
    if(-not $script:StartupProfileInvalid){throw 'Changing profile failed to invalidate old startup result.'}
    Remove-Variable StartupProfileJob -Scope Script
    $script:ProfileSelector.SelectedItem='FabMode'
    if($script:SelectedProfileTitle.Text -ne 'FabMode' -or
       $script:ManualDpiInput.Text -ne '' -or
       $toolsFlow.Controls.Count -lt 9){
        throw 'Dashboard summary, manual DPI or utility buttons were not created correctly.'
    }
    if($script:ProfileRefreshCalls.Count -ne 0 -or
       $script:SelectedProfileHint.Text -ne 'Checking profile; local values shown.'){
        throw 'Dashboard must display initial cached profile without blocking on backend before showing the window.'
    }
    $script:PendingSync['FabMode']=$true
    Update-SelectedProfileCard -Name 'FabMode'
    if($script:SelectedProfileHint.Text -ne 'Showing local values; changes are pending sync.'){
        throw 'Dashboard must identify selected-profile values with pending local changes.'
    }
    if(-not [Windows.Forms.SystemInformation]::HighContrast -and $script:SelectedProfileHint.ForeColor -ne $palette.ProfileStatusWarning){throw 'Pending sync must use a warning status style.'}
    $script:PendingSync['FabMode']=$false
    $script:ProfileRefreshStatus['FabMode']='LocalFallback'
    Set-CafeCloudReadSourceDisplay -Source 'LocalFallback'
    Update-SelectedProfileCard -Name 'FabMode'
    if($script:SelectedProfileHint.Text -ne 'Backend and mirror unavailable; showing local values.'){
        throw 'Dashboard must identify local values shown after backend and mirror reads fail.'
    }
    if(-not [Windows.Forms.SystemInformation]::HighContrast -and $script:SelectedProfileHint.ForeColor -ne $palette.ProfileStatusWarning){throw 'Local fallback must not look verified.'}
    if(-not $script:CloudReadSourceLabel -or $script:CloudReadSourceLabel.Text -ne 'Read source: Local data' -or
       -not $script:GitHubRateLimitLabel -or $script:GitHubRateLimitLabel.Visible){
        throw 'Dashboard must identify local read fallback and hide GitHub API quota unless the mirror is active.'
    }
    # The form is intentionally never shown in this test, so a child label's
    # Visible getter includes the hidden parent's state. Detach it to assert
    # the visibility state that the source-display helper sets directly.
    $quotaLabelParent=$script:GitHubRateLimitLabel.Parent
    if($quotaLabelParent){$quotaLabelParent.Controls.Remove($script:GitHubRateLimitLabel)}
    Update-CafeGitHubRateLimitFromHeaders -Headers @{
        'X-RateLimit-Remaining'='42';'X-RateLimit-Limit'='60';'X-RateLimit-Reset'='1792000000';'X-RateLimit-Resource'='core'
    }
    if($script:GitHubRateLimitLabel.Text -notmatch '^GitHub API: 42/60 left\r?\nLast checked \d{2}:\d{2}:\d{2}$' -or
       $script:GitHubRateLimitLabel.Height -lt 32){
        throw ('The dashboard did not display the latest remaining count from response headers. Actual label="'+$script:GitHubRateLimitLabel.Text+'"; snapshot='+[string]$script:GitHubRateLimitSnapshot.Remaining)
    }
    Set-CafeCloudReadSourceDisplay -Source 'GitHubMirror'
    if($script:CloudReadSourceLabel.Text -ne 'Read source: GitHub fallback' -or -not $script:GitHubRateLimitLabel.Visible){
        throw 'Dashboard must identify the GitHub mirror as fallback and show its API quota status.'
    }
    Set-CafeCloudReadSourceDisplay -Source 'Backend'
    if($script:CloudReadSourceLabel.Text -ne 'Read source: Backend API' -or $script:GitHubRateLimitLabel.Visible){
        throw 'Dashboard must identify backend reads and hide the GitHub API quota status.'
    }
    # Actual hidden native controls: every button snapshots the chosen profile,
    # including Provmode; inert callbacks never touch Steam, drivers or credentials.
    $script:DashboardCalls=[Collections.Generic.List[string]]::new()
    function Invoke-GamingProfile {
        param($ProfileName)
        if(-not $script:ProfileDashboardBusy -or $script:ProfileSelector.Enabled -or @($script:ProfileDashboardButtons.Values|Where-Object Enabled).Count){throw 'Profile actions were not disabled while active.'}
        Invoke-CafeProfileDashboardAction $script:ProfileDashboardButtons.Play
        $script:DashboardCalls.Add('Apply|'+$ProfileName)
    }
    function Invoke-GraphicsOnly {param($ModeName)$script:DashboardCalls.Add('Graphics|'+$ModeName)}
    function Start-CS2WithProfileCfg {param($ProfileName)$script:DashboardCalls.Add('Play|'+$ProfileName)}
    function Show-ProfileEditor {param($ProfileName,[switch]$CaptureOnOpen)$script:DashboardCalls.Add($(if($CaptureOnOpen){'Capture|'}else{'Edit|'})+$ProfileName)}
    function Start-FaceitLogfc {param($ProfileName,$Button)$script:DashboardCalls.Add('LogFc|'+$ProfileName)}
    function Invoke-CafeWebRdyRepeek {$script:DashboardCalls.Add('Repeek|');return @{}}
    function Invoke-CafeDashboardDoAll {param($Name)$script:DashboardCalls.Add('DoAll|'+$Name)}
    function Show-CafeProfileActionResult($Result){}
    $click=[Windows.Forms.Control].GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic')
    foreach($name in $script:GamingProfiles.Keys){
        $script:ProfileSelector.SelectedItem=$name
        foreach($action in $script:ProfileDashboardButtons.Keys){
            $before=$script:DashboardCalls.Count
            $null=$click.Invoke($script:ProfileDashboardButtons[$action],@([EventArgs]::Empty))
            $expected=$action+'|'+$(if($action -cne 'Repeek'){$name}else{''})
            if($script:DashboardCalls.Count -ne $before+1 -or $script:DashboardCalls[$before] -cne $expected -or
               $script:ProfileDashboardBusy -or -not $script:ProfileSelector.Enabled){throw "Wrong native click routing: $expected"}
        }
    }
    $tabs.SelectedTab=$dashboard
    function Assert-DashboardLayoutWidth([int]$Width,[int]$Height){
        $form.ClientSize=[Drawing.Size]::new($Width,$Height);$form.PerformLayout();$tabs.PerformLayout();$profilesGrid.PerformLayout()
        foreach($row in @($script:ProfileTopRow,$script:ProfileMainRow,$script:ProfileQuickRow)){
            $row.PerformLayout()
            foreach($c in $row.Controls){
                if($c.Width -lt 60 -or $c.Height -lt 22 -or $c.Right -gt $row.ClientSize.Width -or $c.Bottom -gt $row.ClientSize.Height){throw "Clipped profile control at client width $Width"}
            }
        }
        $summary=$script:SelectedProfileDetails
        $lines=@($summary.Text -split '\r?\n').Count
        if($lines -ne 5 -or $summary.Height -lt ($lines*$summary.Font.Height+$summary.Padding.Vertical) -or
           $script:SelectedProfileHint.Height -lt $script:SelectedProfileHint.Font.Height){throw "Clipped profile summary at $Width x $Height"}
    }
    foreach($width in @(960,1080,1280)){Assert-DashboardLayoutWidth $width 825}
    Assert-DashboardLayoutWidth 960 745
    if($root.RowStyles[2].Height -ne 44){
        throw 'LIVE LOGS must start collapsed.'
    }
    # Actual native WinForms font/layout scaling simulation, not changing the
    # desktop monitor or claiming an observed physical DPI.
    $form.Scale([Drawing.SizeF]::new(1.25,1.25))
    Assert-DashboardLayoutWidth 1200 1031
    $form.Scale([Drawing.SizeF]::new(1.2,1.2))
    Assert-DashboardLayoutWidth 1440 1238
    if($env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_OS -ceq 'Windows' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:GITHUB_REPOSITORY -ceq 'fabjoncela/Cs-script'){
    # Return this inert form to nominal scale after the existing portable
    # tests; the second simulation may retain native rounding differences.
    $form.Scale([Drawing.SizeF]::new((2.0/3.0),(2.0/3.0)))
    # Add only the production Managed Cafe card initializer to this existing
    # inert, full dashboard. Do not exercise its actions or open a window.
    $cardInit=@($psAst.EndBlock.Statements|Where-Object{
        $_ -is [Management.Automation.Language.IfStatementAst] -and $_.Extent.Text.Contains('$actionCardTitle=New-CafeLabel')
    })
    if($cardInit.Count -ne 1 -or ((Get-Variable actionCard -ErrorAction Ignore) -and $actionCard -and -not $actionCard.IsDisposed)){throw 'Managed card layout fixture is not isolated.'}
    $managedBefore=$env:CAFE_MANAGED_LAUNCH
    $homePlayBefore=Get-Variable CafeHomePlayV2 -Scope Script -ErrorAction Ignore
    $homePlayValue=if($homePlayBefore){$homePlayBefore.Value}else{$null}
    try{
        $env:CAFE_MANAGED_LAUNCH='1';$script:CafeHomePlayV2=$false
        . ([scriptblock]::Create($cardInit[0].Extent.Text))
    }finally{
        $env:CAFE_MANAGED_LAUNCH=$managedBefore
        if($homePlayBefore){$script:CafeHomePlayV2=$homePlayValue}else{Remove-Variable CafeHomePlayV2 -Scope Script -ErrorAction Ignore}
    }
    if(-not $actionCard -or $actionCard.IsDisposed -or $actionCard.Parent -ne $detailGrid){throw 'Managed action card did not initialize in the real dashboard.'}
    # Hidden WinForms TabPage geometry was stale even after native handles
    # existed. Qualify the actual selected tab in the disposable Windows
    # job only. The extracted construction ends before startup Shown
    # handlers, no actions are invoked and no application loop is started.
    # Refuse a running refresh timer before pumping native resize messages.
    foreach($name in @('LiveLogHydrationTimer','LiveRemoteLogTimer','StartupProfileTimer')){
        $timer=Get-Variable $name -Scope Script -ErrorAction Ignore
        if($timer -and $timer.Value -and $timer.Value.Enabled){throw 'Disposable visible layout fixture has an active timer.'}
    }
    $form.ShowInTaskbar=$false
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
    if(-not $form.Visible -or -not $dashboard.Visible -or -not $actionCard.Visible -or $tabs.SelectedTab -ne $dashboard){
        throw 'Disposable visible Dashboard tab did not become active.'
    }
    $summaryText='Do All completed in order: Apply Profile, Game Graphics, then Play + Settings. Automatic PhysX selection was skipped; the current setting was left unchanged.'
    $script:DashboardActionCardStatus.Text='COMPLETED'
    $script:DashboardActionCardAction.Text='Do All | Provmode'
    $script:DashboardActionCardStep.Text='Action completed.'
    $script:DashboardActionCardLast.Text='Last result: '+$summaryText
    function Assert-ManagedActionCardLayout([int]$Width,[int]$Height,[int]$Percent){
        $form.ClientSize=[Drawing.Size]::new($Width,$Height)
        [Windows.Forms.Application]::DoEvents()
        $form.PerformLayout();$root.PerformLayout();$tabs.PerformLayout();$dashboard.PerformLayout();$dashGrid.PerformLayout();$profilesGrid.PerformLayout();$detailGrid.PerformLayout();$actionCard.PerformLayout()
        [Windows.Forms.Application]::DoEvents()
        $hierarchy=@($root,$tabs,$dashboard,$dashGrid,$profilesGrid,$detailGrid,$actionCard)
        $sizes=@($hierarchy|ForEach-Object{[string]$_.Width+'x'+[string]$_.Height})
        Write-Host ('ManagedActionCardHierarchy|Scale='+$Percent+'|Root,Tab,Page,Dash,Profiles,Detail,Card='+($sizes -join ','))
        if($form.ClientSize.Width -ne $Width -or $form.ClientSize.Height -ne $Height -or
           $root.Width -gt $form.ClientSize.Width -or $root.Height -gt $form.ClientSize.Height){
            throw ('Managed action card requested native client dimensions were not applied at '+$Percent+'%')
        }
        if($actionCard.Width -le 0 -or $actionCard.Height -le 0 -or
           $actionCard.Right -gt $detailGrid.ClientSize.Width -or $actionCard.Bottom -gt $detailGrid.ClientSize.Height -or
           $script:SelectedProfileDetails.Right -gt $actionCard.Left -or $script:SelectedProfileHint.Right -gt $actionCard.Left){
            throw ('Managed action card overlaps profile details or leaves its pane at '+$Percent+'%')
        }
        $previousBottom=0
        foreach($label in $actionCardLabels){
            if($label.Width -le 0 -or $label.Height -lt $label.Font.Height -or
               $label.Left -lt 0 -or $label.Top -lt $previousBottom -or
               $label.Right -gt $actionCard.ClientSize.Width -or $label.Bottom -gt $actionCard.ClientSize.Height){
                throw ('Managed action card label geometry clipped at '+$Percent+'%')
            }
            $previousBottom=$label.Bottom
        }
        if($script:DashboardActionCardLast.Text -cne ('Last result: '+$summaryText) -or
           $script:DashboardActionCardStatus.Text -cne 'COMPLETED'){throw 'Managed card retained result/status changed on resize.'}
        # Report measured wrap fit separately from geometry: AutoEllipsis is
        # intentional for long text, and a synthetic Scale is not physical DPI.
        $label=$script:DashboardActionCardLast
        $flags=[Windows.Forms.TextFormatFlags]::WordBreak -bor [Windows.Forms.TextFormatFlags]::TextBoxControl -bor [Windows.Forms.TextFormatFlags]::NoPrefix
        $available=[Drawing.Size]::new($label.ClientSize.Width-$label.Padding.Horizontal,[int]::MaxValue)
        $measured=[Windows.Forms.TextRenderer]::MeasureText($label.Text,$label.Font,$available,$flags)
        $fits=($measured.Height -le ($label.ClientSize.Height-$label.Padding.Vertical))
        Write-Host ('ManagedActionCardLayout|Scale='+$Percent+'|ActualClient='+$form.ClientSize.Width+'x'+$form.ClientSize.Height+'|Card='+$actionCard.Width+'x'+$actionCard.Height+'|LongResultFits='+$fits)
        return $actionCard.Size
    }
    $cardMin=Assert-ManagedActionCardLayout 960 745 100
    $cardNominal=Assert-ManagedActionCardLayout 1080 825 100
    if($cardMin.Width -ge $cardNominal.Width -or $cardMin.Height -ge $cardNominal.Height){throw 'Managed card did not track the smaller native client size.'}
    # Actual native WinForms font/layout scaling simulation, not changing the
    # desktop monitor or claiming an observed physical DPI.
    $form.Scale([Drawing.SizeF]::new(1.25,1.25))
    Assert-ManagedActionCardLayout 1200 931 125
    $form.Scale([Drawing.SizeF]::new(1.2,1.2))
    Assert-ManagedActionCardLayout 1440 1118 150
    $form.Hide()
    }else{Write-Host 'ManagedActionCardLayout|Skipped=HostedVisibleFixtureOnly'}
} finally {
    if($form){$form.Dispose()}
    Remove-Item -LiteralPath $script:LogPath -Force -ErrorAction SilentlyContinue
    if($script:FaceitCredentialRoot -and (Test-Path -LiteralPath $script:FaceitCredentialRoot -PathType Container)){
        $faceitTestRoot=[IO.Path]::GetFullPath($script:FaceitCredentialRoot)
        $tempPrefix=[IO.Path]::GetFullPath($env:TEMP).TrimEnd([char[]]@('\','/'))+[IO.Path]::DirectorySeparatorChar
        if(-not $faceitTestRoot.StartsWith($tempPrefix,[StringComparison]::OrdinalIgnoreCase) -or
           [IO.Path]::GetFileName($faceitTestRoot) -notlike 'CafeLauncher-faceit-dashboard-CI-*'){
            throw 'FACEIT dashboard test cleanup path is outside its generated temporary directory.'
        }
        Remove-Item -LiteralPath $faceitTestRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# Sanity check: this test must reject the precise interpolation bug that broke
# the October 13 launcher: "$name:" without braces around the variable name.
$badExample = 'throw "Cannot save $name: exporter returned nothing"'
$badTokens = $null
$badErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseInput(
    $badExample, [ref]$badTokens, [ref]$badErrors
)
if (@($badErrors).Count -lt 1) {
    throw 'Validator self-test failed: invalid $name: interpolation was not detected.'
}

Write-Host ('PASS: {0} | Windows CRLF | {1} BAT lines | embedded PowerShell parses in PS {2}.' -f $versions[0], $lines.Length, $PSVersionTable.PSVersion)
