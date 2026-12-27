#Requires -Version 5.1
# Fixture-only observer of the actual pure Cafe viewmodel parsers.
param([Parameter(Mandatory=$true)][string]$FixturePath)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:CafeCS2ResetToDefaultMarker='__CAFE_RESET_TO_DEFAULT__'
$root=Split-Path -Parent $PSScriptRoot
$lines=[IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker=@(for($i=0;$i -lt $lines.Length;$i++){if($lines[$i] -ceq '# POWERSHELL_GUI'){$i}})
if($marker.Count -ne 1){throw 'Expected one Cafe payload marker.'}
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput(($lines[([int]$marker[0]+1)..($lines.Length-1)] -join "`n"),[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw 'Cafe payload parse failed.'}
foreach($name in @('ConvertFrom-CafeCS2ViewmodelCommands','ConvertFrom-CafeCS2ViewmodelPaste')){
    $definitions=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    if($definitions.Count -ne 1){throw ('Missing or duplicate pure viewmodel parser: '+$name)}
    . ([scriptblock]::Create($definitions[0].Extent.Text))
}
function Get-FixedRefusal([string]$Message,[string]$CaseId,[string]$ErrorType){
    if($Message -ceq 'Viewmodel command text is too long.'){return 'too-long'}
    if($Message.StartsWith('Invalid value for ',[StringComparison]::Ordinal)){return 'invalid-number'}
    if($Message.StartsWith('Out-of-range value for ',[StringComparison]::Ordinal)){return 'out-of-range'}
    if($Message.StartsWith('Unsupported or malformed viewmodel command: ',[StringComparison]::Ordinal)){return 'unsupported-command'}
    if($Message.StartsWith('Paste contains more than one hand-switch bind for ',[StringComparison]::Ordinal)){return 'duplicate-bind'}
    if($Message.StartsWith('Paste at least one supported viewmodel ',[StringComparison]::Ordinal)){return 'empty'}
    if($Message.StartsWith('A built-in preset cannot be combined with custom FOV or offsets.',[StringComparison]::Ordinal)){return 'preset-conflict'}
    throw ('Native fixture returned an unexpected refusal category: '+$CaseId+' ['+$ErrorType+']')
}
function Observe-Case($case){
    # The real launcher has no strict-mode directive. Its legacy parser
    # reads optional regex-group keys before checking the fallback; match the
    # native call scope only, preserving strict guards/projection outside it.
    try{$decoded=& {param([string]$Text) Set-StrictMode -Off;ConvertFrom-CafeCS2ViewmodelPaste -Text $Text} $case.text}
    catch{return [ordered]@{id=$case.id;status='reject';reason=(Get-FixedRefusal $_.Exception.Message $case.id ($_.Exception.GetType().Name))}}
    $convars=[ordered]@{};$binds=[ordered]@{}
    $allowed=@('viewmodel_fov','viewmodel_offset_x','viewmodel_offset_y','viewmodel_offset_z','viewmodel_presetpos','cl_prefer_lefthanded')
    foreach($name in @($decoded.Convars.Keys|Sort-Object)){
        if($name -cnotin $allowed){throw 'Unexpected native convar name.'}
        $value=[string]$decoded.Convars[$name]
        if($value -ceq $script:CafeCS2ResetToDefaultMarker){
            if($name -cnotin @('viewmodel_fov','viewmodel_offset_x','viewmodel_offset_y','viewmodel_offset_z')){throw 'Unexpected native reset field.'}
            $convars[$name]=[ordered]@{kind='restore-default'}
        }else{$convars[$name]=[ordered]@{kind='set';value=$value}}
    }
    foreach($key in @($decoded.Binds.Keys|Sort-Object)){
        if($key -cnotmatch '\A[A-Z0-9_]{1,24}\z' -or $decoded.Binds[$key] -cne 'switchhands'){throw 'Unexpected native bind output.'}
        $binds[$key]=[ordered]@{action='switchhands'}
    }
    return [ordered]@{id=$case.id;status='accept';value=[ordered]@{reviewOnly=$true;convars=$convars;binds=$binds}}
}
$inputDoc=[IO.File]::ReadAllText($FixturePath)|ConvertFrom-Json
if($inputDoc -isnot [pscustomobject] -or @($inputDoc.PSObject.Properties.Name).Count -ne 2 -or $inputDoc.schema -isnot [int] -or $inputDoc.schema -ne 1 -or $inputDoc.cases -isnot [array]){throw 'Invalid synthetic fixture envelope.'}
$cases=$inputDoc.cases
if($cases.Count -lt 1 -or $cases.Count -gt 64){throw 'Unexpected fixture size.'}
$ids=@{}
foreach($case in $cases){
    if(@($case.PSObject.Properties.Name).Count -ne 2 -or $case.id -isnot [string] -or $case.id -cnotmatch '\A[a-z0-9-]{1,80}\z' -or $ids.ContainsKey($case.id) -or $case.text -isnot [string] -or $case.text.Length -gt 4097){throw 'Invalid synthetic case.'}
    $ids[$case.id]=$true
}
$saved=[Threading.Thread]::CurrentThread.CurrentCulture
try{
    # Native -match is culture-sensitive. Browser review deliberately uses
    # deterministic ASCII; compare standard en-US native semantics, not all
    # locale edge cases or a change to the existing desktop parser.
    [Threading.Thread]::CurrentThread.CurrentCulture=[Globalization.CultureInfo]::GetCultureInfo('en-US')
    $result=@(foreach($case in $cases){Observe-Case $case})
    $json=ConvertTo-Json -InputObject $result -Depth 10 -Compress
}finally{[Threading.Thread]::CurrentThread.CurrentCulture=$saved}
Write-Output $json
