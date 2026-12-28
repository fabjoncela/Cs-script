# Backend graphics-history parsing and preset validation. No network or game writes.
param([string]$ManagedPayloadPath)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
$root=Split-Path -Parent $PSScriptRoot
$payloadPath=if($ManagedPayloadPath){$ManagedPayloadPath}else{Join-Path $root 'cafe.bat'}
$lines=[IO.File]::ReadAllLines($payloadPath)
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0){throw 'Launcher PowerShell marker not found.'}
$source=[string]::Join([Environment]::NewLine,[string[]]$lines[($marker+1)..($lines.Length-1)])
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw ('Launcher syntax error: '+$errors[0].Message)}
foreach($name in @('Expand-CafeFeatureSource','ConvertTo-CafeGraphicsPreset','Initialize-CafeGraphicsHistoryValidation','ConvertFrom-CafeBackendGraphicsHistory','ConvertFrom-CafeCloudJson','Get-CafeMirrorGraphicsHistoryJson','Get-CafeGraphicsHistoryPreset','Test-CafeHistoryUiSelection','Set-CafeGraphicsHistoryUi')){
 $node=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
 if(-not $node){throw ('Missing backend history function: '+$name)}
 . ([scriptblock]::Create($node.Extent.Text))
}
$script:GamingProfiles=[ordered]@{FabMode=[pscustomobject]@{ScalingMode=2}}
$current=Get-Content -LiteralPath (Join-Path $root 'graphics/FabMode.json') -Raw|ConvertFrom-Json
$older=$current|ConvertTo-Json -Depth 8|ConvertFrom-Json
$older.Settings.MSAASamples=4
$json=[pscustomobject]@{profile='FabMode';revisions=@(
 [pscustomobject]@{revision=3;createdUtc='2026-11-08T12:00:00Z';graphics=$current},
 [pscustomobject]@{revision=2;createdUtc='2026-11-07T15:30:00+03:30';graphics=$older},
 [pscustomobject]@{revision=1;createdUtc='2026-11-06T12:00:00Z';graphics=$current}
)}|ConvertTo-Json -Depth 9

function Assert-GraphicsHistoryFailure($Payload,[string]$Expected){
    $message=$null
    try{[void](ConvertFrom-CafeBackendGraphicsHistory -ProfileName FabMode -ResponseJson ($Payload|ConvertTo-Json -Depth 9))}
    catch{$message=$_.Exception.Message}
    if($message -cne $Expected){throw "Expected history error '$Expected', got '$message'."}
}

function Test-GraphicsRevisions{
    $versions=@(ConvertFrom-CafeBackendGraphicsHistory -ProfileName FabMode -ResponseJson $json)
    if($versions.Count -ne 2 -or $versions[0].Revision -ne 2 -or $versions[1].Revision -ne 1 -or
       $versions[0].Message -cne 'Backend revision 2' -or $versions[0].DateUtc -cne '2026-11-07T12:00:00.0000000+00:00'){
        throw 'History must omit the current revision and return earlier revisions newest first with UTC dates.'
    }
    $only=$json|ConvertFrom-Json
    $only.revisions=@($only.revisions[0])
    if(@(ConvertFrom-CafeBackendGraphicsHistory FabMode ($only|ConvertTo-Json -Depth 9)).Count){
        throw 'The current revision must not appear as an earlier revision.'
    }
    $only.revisions=@()
    Assert-GraphicsHistoryFailure $only 'Graphics history revision list is invalid.'

    foreach($invalid in @(4,2,0,'bad')){
        $bad=$json|ConvertFrom-Json
        $bad.revisions[2].revision=$invalid
        Assert-GraphicsHistoryFailure $bad 'Graphics history revisions are invalid or out of order.'
    }
    $bad=$json|ConvertFrom-Json
    $bad.revisions[0].revision=[int]::MaxValue
    Assert-GraphicsHistoryFailure $bad 'Graphics history revisions are invalid or out of order.'
    $bad=$json|ConvertFrom-Json
    $bad.profile='fabmode'
    Assert-GraphicsHistoryFailure $bad 'Graphics history profile mismatch.'

    $long=[pscustomobject]@{profile='FabMode';revisions=@(50..1|ForEach-Object{
        @{revision=$_;createdUtc='2026-11-06T12:00:00Z';graphics=$current}
    })}
    $visible=@(ConvertFrom-CafeBackendGraphicsHistory FabMode ($long|ConvertTo-Json -Depth 9))
    if(($visible.Revision -join ',') -cne '49,48,47'){throw 'History must display only the three most recent earlier versions.'}
    $long.revisions[-1].createdUtc='bad date'
    Assert-GraphicsHistoryFailure $long 'Graphics history date is invalid.'
    $long.revisions[-1].createdUtc='2026-11-06T12:00:00Z'
    $long.revisions[-1].graphics=$older|ConvertTo-Json -Depth 8|ConvertFrom-Json
    $long.revisions[-1].graphics.Settings.MSAASamples=3
    Assert-GraphicsHistoryFailure $long 'Out-of-range graphics value: MSAASamples'
    $long.revisions+=@{revision=0;createdUtc='2026-11-06T12:00:00Z';graphics=$current}
    Assert-GraphicsHistoryFailure $long 'Graphics history revision list is invalid.'
    return $versions
}

[void](ConvertTo-CafeGraphicsPreset -ProfileName FabMode -Preset $current)
$script:historyCompileAttempts=0
function Add-Type {$script:historyCompileAttempts++;throw 'Fixture history compiler unavailable.'}
$fallback=@(Test-GraphicsRevisions)
if($script:historyCompileAttempts -ne 1 -or ('Cafe.SharedFeatures.GraphicsHistoryV1' -as [type])){
    throw 'Expected one compilation attempt followed by PowerShell history validation.'
}
Remove-Item -LiteralPath Function:\Add-Type
Remove-Variable -Scope Script -Name CafeGraphicsHistoryAdapter,CafePinnedHistoryAdapter
$versions=@(Test-GraphicsRevisions)
if(-not ('Cafe.SharedFeatures.GraphicsHistoryV1' -as [type]) -or
   ($versions|ConvertTo-Json -Depth 9 -Compress) -cne ($fallback|ConvertTo-Json -Depth 9 -Compress)){
    throw 'C# history did not load or its output differs from PowerShell.'
}


# Deterministic legacy history comparisons across revision and date boundaries.
$historyMatrixCount=0
$priorCulture=[Threading.Thread]::CurrentThread.CurrentCulture
function Get-HistoryMatrixResult([string]$candidate,[type]$validator){
    try { return 'OK:' + (@(& $script:CafeGraphicsHistoryAdapter 'FabMode' $candidate $validator) | ConvertTo-Json -Depth 9 -Compress) }
    catch { return 'ERR:' + $_.Exception.Message }
}
try{
    foreach($culture in @('en-US','de-DE','tr-TR')){
        [Threading.Thread]::CurrentThread.CurrentCulture=[Globalization.CultureInfo]::GetCultureInfo($culture)
        foreach($field in @('revision','createdUtc')){
            $values=if($field -eq 'revision'){@(0,1,2,3,4,-1,[int]::MaxValue,'+2','2.0','bad','2147483648',' 1 ')}else{@('2026-11-08T12:00:00Z','2026-11-08T12:00:00+03:30','bad date','','2026-02-30T10:00:00Z','2026-11-08T12:00:00.1234567Z')}
            for($i=0;$i -lt 3;$i++){
                foreach($value in $values){
                    $candidate=$json|ConvertFrom-Json
                    $candidate.revisions[$i].$field=$value
                    $raw=$candidate|ConvertTo-Json -Depth 9
                    $fallbackResult=Get-HistoryMatrixResult $raw $null
                    $nativeResult=Get-HistoryMatrixResult $raw ('Cafe.SharedFeatures.GraphicsHistoryV1' -as [type])
                    if(-not [string]::Equals($fallbackResult,$nativeResult,[StringComparison]::Ordinal)){throw "Legacy history matrix mismatch $culture/$field/$i case $historyMatrixCount"}
                    $historyMatrixCount++
                }
            }
        }
    }
}finally{[Threading.Thread]::CurrentThread.CurrentCulture=$priorCulture}
if($historyMatrixCount -lt 144){throw 'Legacy history matrix unexpectedly narrowed.'}
Write-Host "Legacy history matrix $historyMatrixCount C# versus PowerShell comparisons passed."
$script:MirrorRawBase='https://fixture.invalid'
$script:mirrorBytes=[Text.Encoding]::UTF8.GetBytes($json)
$sha=[Security.Cryptography.SHA256]::Create()
try{$hash=[BitConverter]::ToString($sha.ComputeHash($script:mirrorBytes)).Replace('-','')}
finally{$sha.Dispose()}
$script:mirrorManifest=@{
    schemaVersion=1;repository='fabjoncela/cafelauncher-backend-mirror';branch='main';generation=1
    profiles=@{FabMode=@{
        revision=4;graphicsRevision=3;files=@{graphicsHistory='history/graphics/FabMode.json'}
        sha256=@{graphicsHistory=$hash}
    }}
}
function Get-CafeHttpBytes{
    param([string]$Uri,[int]$MaxBytes)
    $address=[Uri]$Uri
    if($address.GetLeftPart([UriPartial]::Authority) -cne $script:MirrorRawBase){throw 'Unexpected mirror fixture origin.'}
    switch -CaseSensitive ($address.AbsolutePath){
        '/mirror-manifest.json' {return @{Bytes=[Text.Encoding]::UTF8.GetBytes(($script:mirrorManifest|ConvertTo-Json -Depth 8))}}
        '/history/graphics/FabMode.json' {
            if($MaxBytes -ne 2097152){throw 'Unexpected mirror history payload limit.'}
            return @{Bytes=$script:mirrorBytes}
        }
        default {throw 'Unexpected mirror fixture path.'}
    }
}
$mirror=@(ConvertFrom-CafeBackendGraphicsHistory FabMode (Get-CafeMirrorGraphicsHistoryJson FabMode))
if(($mirror|ConvertTo-Json -Depth 9 -Compress) -cne ($versions|ConvertTo-Json -Depth 9 -Compress)){
    throw 'Verified mirror history did not produce the same revisions as the backend.'
}
$script:mirrorManifest.profiles.FabMode.graphicsRevision=2
$message=$null
try{[void](Get-CafeMirrorGraphicsHistoryJson FabMode)}catch{$message=$_.Exception.Message}
if($message -cne 'Mirror graphics history revision is inconsistent with the manifest.'){
    throw 'Mirror history head mismatch must be refused before display.'
}
$script:mirrorManifest.profiles.FabMode.graphicsRevision=3
$script:mirrorBytes=[Text.Encoding]::UTF8.GetBytes($json+' ')
$message=$null
try{[void](Get-CafeMirrorGraphicsHistoryJson FabMode)}catch{$message=$_.Exception.Message}
if($message -cne 'Mirror graphics history hash mismatch.'){
    throw 'Tampered mirror history must be refused before display.'
}
$restored=Get-CafeGraphicsHistoryPreset -ProfileName FabMode -Version $versions[0]
if($restored.Settings.MSAASamples -ne 4){throw 'Selected historical preset was not validated and restored.'}
$context=@{HistoryChoice=(New-Object System.Windows.Forms.ComboBox);LoadButton=(New-Object System.Windows.Forms.Button);RestoreButton=(New-Object System.Windows.Forms.Button);StatusLabel=(New-Object System.Windows.Forms.Label);HistoryState=[pscustomobject]@{Loaded=$false}}
try{
 Set-CafeGraphicsHistoryUi -Context $context -Versions $versions
 if(-not $context.RestoreButton.Enabled -or $context.HistoryChoice.Items[0] -notmatch 'Backend revision 2') {throw 'History UI must expose revision labels and restore action.'}
 Set-CafeGraphicsHistoryUi -Context $context -ErrorMessage 'test outage'
 if($context.StatusLabel.Text -notmatch 'test outage' -or -not $context.LoadButton.Enabled){throw 'History outage must remain visible and retryable.'}
}finally{$context.HistoryChoice.Dispose();$context.LoadButton.Dispose();$context.RestoreButton.Dispose();$context.StatusLabel.Dispose()}
Write-Host 'PASS: C# and PowerShell graphics history, mirror verification, restore, outage display, and retry state.'
