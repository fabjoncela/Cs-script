#Requires -Version 5.1
# Fixture-only pure observer of the real Cafe decode/model functions.
# Never starts Cafe, imports CFG, or calls any action/API.
param([Parameter(Mandatory=$true)][string]$FixturePath)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$lines=[IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker=@(for($i=0;$i -lt $lines.Length;$i++){if($lines[$i] -ceq '# POWERSHELL_GUI'){$i}})
if($marker.Count -ne 1){throw 'Expected one Cafe payload marker.'}
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput(($lines[([int]$marker[0]+1)..($lines.Length-1)] -join "`n"),[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw 'Cafe payload parse failed.'}
Add-Type -AssemblyName System.Numerics
Add-Type -AssemblyName System.Drawing
foreach($name in @('ConvertFrom-CafeCS2CrosshairShareCode','ConvertTo-CafeCS2CrosshairPreviewModel')){
    $definitions=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    if($definitions.Count -ne 1){throw ('Missing or duplicate pure decoder/model: '+$name)}
    . ([scriptblock]::Create($definitions[0].Extent.Text))
}
function Observe-Case($case){
    try{$decoded=ConvertFrom-CafeCS2CrosshairShareCode -ShareCode $case.code}
    catch{return [ordered]@{id=$case.id;status='reject';reason=$_.Exception.Message}}
    $values=[ordered]@{}
    foreach($name in @($decoded.Values.Keys|Sort-Object)){$values[$name]=[string]$decoded.Values[$name]}
    $projection=[ordered]@{Format=[string]$decoded.Format;Values=$values;Warnings=@($decoded.Warnings)}
    try{
        $m=ConvertTo-CafeCS2CrosshairPreviewModel -Values $decoded.Values
        $model=[ordered]@{
            Length=$m.Length;Gap=$m.Gap;Thickness=$m.Thickness;Style=$m.Style;Outline=$m.Outline
            Color=@([int]$m.Color.R,[int]$m.Color.G,[int]$m.Color.B,[int]$m.Color.A)
            OutlineColor=@([int]$m.OutlineColor.R,[int]$m.OutlineColor.G,[int]$m.OutlineColor.B,[int]$m.OutlineColor.A)
            Dot=$m.Dot;TShape=$m.TShape;SourceHeight=$m.SourceHeight;QuadrantSize=$m.QuadrantSize;Warnings=@($m.Warnings)
        }
        $preview=[ordered]@{status='ready';model=$model}
    }catch{$preview=[ordered]@{status='unavailable';reason=$_.Exception.Message}}
    return [ordered]@{id=$case.id;status='accept';value=[ordered]@{reviewOnly=$true;decoded=$projection;preview=$preview}}
}
$inputDoc=[IO.File]::ReadAllText($FixturePath)|ConvertFrom-Json
if($inputDoc -isnot [pscustomobject] -or @($inputDoc.PSObject.Properties.Name).Count -ne 2 -or $inputDoc.schema -isnot [int] -or $inputDoc.schema -ne 1 -or $inputDoc.cases -isnot [array]){throw 'Invalid synthetic fixture envelope.'}
$cases=$inputDoc.cases
if($cases.Count -lt 1 -or $cases.Count -gt 64){throw 'Unexpected fixture corpus size.'}
$ids=@{}
$index=0
foreach($case in $cases){
    $index++
    if($case -isnot [pscustomobject] -or @($case.PSObject.Properties.Name).Count -ne 2){throw ('Invalid synthetic case shape: '+$index)}
    if($case.id -isnot [string] -or $case.id -cnotmatch '\A[a-z0-9-]{1,80}\z' -or $ids.ContainsKey($case.id)){throw ('Invalid synthetic case identity: '+$index)}
    if($case.code -isnot [string] -or $case.code.Length -gt 128){throw ('Invalid synthetic case input: '+$index)}
    $ids[$case.id]=$true
}
$saved=[Threading.Thread]::CurrentThread.CurrentCulture
try{
    $first=$null
    foreach($culture in @('en-US','fr-FR','tr-TR')){
        [Threading.Thread]::CurrentThread.CurrentCulture=[Globalization.CultureInfo]::GetCultureInfo($culture)
        $result=@(foreach($case in $cases){Observe-Case $case})
        $json=ConvertTo-Json -InputObject $result -Depth 10 -Compress
        if($null -eq $first){$first=$json}elseif($first -cne $json){throw ('Native decoder/model changed with culture: '+$culture)}
    }
}finally{[Threading.Thread]::CurrentThread.CurrentCulture=$saved}
Write-Output $first
