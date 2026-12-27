#Requires -Version 5.1
param([string[]]$ExtractedScript)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Read-only and constant engine variables in the supported PowerShell hosts.
# PowerShell explicitly permits assigning to $null to discard output.
$reserved = @(
    '?', 'EnabledExperimentalFeatures', 'Error', 'ExecutionContext', 'false', 'HOME',
    'Host', 'IsCoreCLR', 'IsLinux', 'IsMacOS', 'IsWindows', 'PID', 'PSCulture', 'PSEdition',
    'PSHOME', 'PSStyle', 'PSUICulture', 'PSVersionTable', 'ShellId', 'true'
)

function Find-ReservedWrite {
    param(
        [System.Management.Automation.Language.Ast]$Ast,
        [int]$LineOffset = 0
    )
    $nodes = $Ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.VariableExpressionAst] -or
        $node -is [System.Management.Automation.Language.StringConstantExpressionAst] -or
        $node -is [System.Management.Automation.Language.ExpandableStringExpressionAst]
    }, $true)
    foreach ($node in $nodes) {
        if ($node -isnot [System.Management.Automation.Language.VariableExpressionAst]) {
            $kind = [string]$node.StringConstantType
            if ($kind -eq 'SingleQuotedHereString') {
                $embedded = $node.Value
            } elseif ($kind -eq 'DoubleQuotedHereString') {
                # Preserve the template's lines and undo dollar escaping used to
                # defer variable evaluation to the generated worker.
                $embedded = $node.Value.Replace('`$', '$')
            } else {
                continue
            }
            if ($embedded.Contains('$')) {
                $embeddedAst = [System.Management.Automation.Language.Parser]::ParseInput($embedded, [ref]$null, [ref]$null)
                Find-ReservedWrite $embeddedAst ($LineOffset + $node.Extent.StartLineNumber)
            }
            continue
        }

        $name = $node.VariablePath.UserPath -replace '^(?:global|local|script|private|variable):', ''
        if ($name -notin $reserved) { continue }
        $target = $node
        while ($target.Parent -is [System.Management.Automation.Language.AttributedExpressionAst] -or
               $target.Parent -is [System.Management.Automation.Language.ArrayLiteralAst]) {
            $target = $target.Parent
        }
        $parent = $target.Parent
        $isWrite = ($parent -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                    $parent.Left -eq $target) -or
                   ($parent -is [System.Management.Automation.Language.ParameterAst] -and
                    $parent.Name -eq $target) -or
                   ($parent -is [System.Management.Automation.Language.ForEachStatementAst] -and
                    $parent.Variable -eq $target) -or
                   ($parent -is [System.Management.Automation.Language.UnaryExpressionAst] -and
                    $parent.TokenKind -in 'PlusPlus', 'MinusMinus', 'PostfixPlusPlus', 'PostfixMinusMinus')
        if ($isWrite) {
            [pscustomobject]@{ Name = $name; Line = $LineOffset + $node.Extent.StartLineNumber }
        }
    }
}

# Prove the rule rejects a case-variant worker regression and ignores reads,
# property writes, and a same-named variable on the environment drive.
$probe = @(
    'param($pId)'
    'foreach ($Host in $items) {}'
    '$script:PSVersionTable, $value = $items'
    '$entry = @' + "'"
    '$hOmE = Get-Location'
    "'@"
    '$env:HOME = $HOME'
    '$entry.Home = $HOME'
    '$count = $PID + 1'
    '$null = $PID'
    '$entry = @"'
    '`$pSHoMe += "fixture"'
    '"@'
    '++$pId'
) -join [Environment]::NewLine
$probeAst = [System.Management.Automation.Language.Parser]::ParseInput($probe, [ref]$null, [ref]$null)
$probeResult = @(Find-ReservedWrite $probeAst)
if (($probeResult.Name -join ',') -ine 'PID,Host,PSVersionTable,HOME,PSHOME,PID' -or
    ($probeResult.Line -join ',') -ne '1,2,3,5,12,14') {
    throw 'Reserved-variable check failed its regression fixture.'
}

$root = Split-Path -Parent $PSScriptRoot
if ($ExtractedScript) {
    $paths = $ExtractedScript
} else {
    $paths = @(git -C $root -c core.quotepath=false ls-files -- '*.ps1' '*.psm1' '*.psd1' 'cafe.bat')
    if ($LASTEXITCODE -or 'cafe.bat' -cnotin $paths) {
        throw 'Could not enumerate tracked PowerShell sources.'
    }
}
$problemCount = 0
foreach ($path in $paths) {
    $fullPath = if ($ExtractedScript) { $path } else { Join-Path $root $path }
    $parseErrors = $null
    $lineOffset = 0
    if ($path -ceq 'cafe.bat') {
        $lines = [IO.File]::ReadAllLines($fullPath)
        $marker = [Array]::IndexOf($lines, '# POWERSHELL_GUI')
        if ($marker -lt 0 -or $marker -ge ($lines.Length - 1)) {
            throw 'cafe.bat PowerShell payload is missing.'
        }
        $lineOffset = $marker + 1
        $payload = $lines[$lineOffset..($lines.Length - 1)] -join [Environment]::NewLine
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($payload, [ref]$null, [ref]$parseErrors)
    } else {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($fullPath, [ref]$null, [ref]$parseErrors)
    }
    foreach ($parseError in $parseErrors) {
        Write-Host ('::error file={0},line={1}::PowerShell parse error ({2}).' -f
            $path, ($lineOffset + $parseError.Extent.StartLineNumber), $parseError.ErrorId)
        $problemCount++
    }
    $writes = @(Find-ReservedWrite $ast $lineOffset)
    if ($writes.Count -eq 1 -and $writes[0].Name -ieq 'HOME' -and $writes[0].Line -eq 116 -and
        [IO.Path]::GetFileName($fullPath) -ceq 'CafeManagedGitHub.psm1') {
        # This legacy module's exact canonical bytes are pinned by the stock
        # Home Agent, frozen Starter pilot and legacy Core operator. Only the
        # already pinned module is exempt from this new source gate.
        $canonical = [IO.File]::ReadAllText($fullPath).Replace("`r`n", "`n")
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $digest = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($canonical))).Replace('-', '')
        } finally {
            $sha.Dispose()
        }
        if ($digest -ieq 'f9d83b01f10e35ff7f0b8057a1ac2e662ecfb4490d0a1939dc8cf6946c9db607') {
            Write-Host "BASELINE: ${path}:116 legacy HOME write in exact pinned module."
            continue
        }
    }
    foreach ($write in $writes) {
        Write-Host ('::error file={0},line={1}::Write to reserved PowerShell variable ${2}.' -f $path, $write.Line, $write.Name)
        $problemCount++
    }
}
if ($problemCount) { throw "PowerShell source check found $problemCount problem(s)." }
Write-Host "PASS: checked $($paths.Count) PowerShell sources and their embedded here-strings for reserved-variable writes."
