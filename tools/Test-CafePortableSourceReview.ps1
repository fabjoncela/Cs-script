#Requires -Version 5.1
# Read-only parser witness. The Python review layout provides the boundaries.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1){
    throw 'Run this fixture in Windows PowerShell 5.1.'
}
$root = Split-Path -Parent $PSScriptRoot
$anchors = @(& py -B (Join-Path $PSScriptRoot 'cafe_portable_source_review.py') anchors)
if($LASTEXITCODE -or $anchors.Count -lt 1 -or @($anchors|Sort-Object -Unique).Count -ne $anchors.Count){throw 'Invalid layout anchors.'}
$lines = [IO.File]::ReadAllLines((Join-Path $root 'cafe.bat'))
$marker = @($lines|Where-Object {$_ -ceq '# POWERSHELL_GUI'})
if($marker.Count -ne 1){throw 'Invalid payload marker.'}
$i = [Array]::IndexOf($lines, '# POWERSHELL_GUI')
$code = [string]::Join("`r`n",[string[]]$lines[($i+1)..($lines.Length-1)])
$tokens=$null; $errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($code,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Current launcher payload failed Windows PowerShell 5.1 parsing.'}
$functions=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]})
$previous=0
foreach($name in $anchors){
    $matches=@($functions|Where-Object Name -CEQ $name)
    if($matches.Count -ne 1){throw "Layout boundary is not a unique top-level function: $name"}
    $extent=$matches[0].Extent
    if($extent.StartLineNumber -le $previous -or $extent.StartColumnNumber -ne 1){throw "Layout boundary order/column changed: $name"}
    $previous=$extent.StartLineNumber
}
& py -B (Join-Path $PSScriptRoot 'cafe_portable_source_review.py') check
if($LASTEXITCODE){throw 'Exact portable round-trip failed.'}
Write-Output "PASS: $($anchors.Count) ordered top-level function boundaries; no payload execution."
