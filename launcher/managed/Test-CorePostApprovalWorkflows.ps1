# Syntax/route checks; no workflow dispatch, secret access or external requests.
$ErrorActionPreference='Stop'
$r=Join-Path $PSScriptRoot '..\..\.github\workflows'
function Require($Condition,$Description){if(-not $Condition){throw $Description}}
foreach($file in @('cafe-core-github-promote.yml','cafe-core-repair6-promote.yml')){
    $s=(Get-Content -LiteralPath (Join-Path $r $file) -Raw).Replace([string][char]13,'')
    Require ($s -match '(?m)^    environment: cafe-core-production$') 'Protected publisher environment absent'
    Require ($s -match '(?m)^      group: cafe-core-production$') 'Shared publisher concurrency absent'
    Require ($s -match '(?m)^      cancel-in-progress: false$') 'Publication cancellation drift'
    Require ($s -notmatch 'needs: read-release-lock') 'Stale preapproval lock dependency remains'
    Require ($s -match 'id: fresh-lock' -and $s -match 'CorePostApprovalLock.py parent') 'Missing post-approval lock step'
    Require ($s -match 'CAFE_REPO_IMMUTABILITY_CHECK_AT: \$\{\{ steps.fresh-lock.outputs.checked-at(?:-unix)? \}\}') 'Missing fresh publisher receipt'
    Require ($s -notmatch 'CAFE_IMMUTABILITY_READ_TOKEN') 'Policy secret leaked into publisher workflow'
    Require ($s.IndexOf('id: fresh-lock') -lt $s.IndexOf('CAFE_REPO_IMMUTABILITY_CHECK_AT:')) 'Lock must precede publication'
}
$child=(Get-Content -LiteralPath (Join-Path $r 'cafe-core-post-approval-lock.yml') -Raw).Replace([string][char]13,'')
Require ($child -match '(?m)^    environment: cafe-home-production$') 'Wrong read credential environment'
Require ($child -match "github.actor == 'github-actions\[bot\]'") 'Fixed bot-only child absent'
Require ($child -notmatch '(?m)^\s*(contents|actions): write') 'Child has write permission'
Require ($child -match 'CAFE_IMMUTABILITY_READ_TOKEN' -and $child -match 'CorePostApprovalLock.py child') 'Child fixed reader absent'
Require ($child -match 'path: \$\{\{ runner.temp \}\}/lock-receipt.json') 'Receipt artifact path drift'
Write-Output 'PASS: protected Core workflow boundaries and fresh lock receipt wiring'
