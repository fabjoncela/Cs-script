#Requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('2026.12.26.10')][string]$OriginalSetup,
    [Parameter(Mandatory)][ValidateSet('Upgrade','Restore')][string]$Operation,
    [Parameter(Mandatory)][string]$OutputPath,
    [Parameter(Mandatory)][string]$NativeHelperPath,
    [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentNativeHelperSha256)
$ErrorActionPreference='Stop'
$action=if($Operation -ceq 'Upgrade'){'Repair'}else{'Restore'}
$expected=$action+'-Managed-Cafe-'+$OriginalSetup+'-to-2026.12.28.2.cmd'
$out=[IO.Path]::GetFullPath($OutputPath)
if([IO.Path]::GetFileName($out) -cne $expected){throw ('Use exact handoff filename '+$expected)}
# The retained .27.3 source is deliberately immutable. Compose only the
# fixed new review payload from exact pinned template bytes; no caller-supplied
# source, coordinates, diagnostic data or arbitrary runtime parameters.
function Get-CafeCoreRepairPayload28_2([string]$ExactTemplatePath) {
    $raw=[IO.File]::ReadAllBytes($ExactTemplatePath)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$pin=[BitConverter]::ToString($sha.ComputeHash($raw)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($pin -cnotin @('5ee4ae1fad86c7ac9d194c49b7b7a2e8bf0d8b8f17107c7b72a63e4efdae2a61','582348836cfcf616e4afbb02860616e80342911a8824f634f3fb8fdfd48a7b07')){throw 'Exact retained repair source template differs.'}
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($raw).Replace("`r`n","`n")
    function Replace-Exact([string]$Text,[string]$Old,[string]$New,[int]$Count=1){
        if(([regex]::Matches($Text,[regex]::Escape($Old))).Count -ne $Count){throw 'Expected exact repair composition anchor.'}
        return $Text.Replace($Old,$New)
    }
    $text=Replace-Exact $text '2026.12.27.3' '2026.12.28.2' 2
    $text=Replace-Exact $text '0b714a60df57955614bf17aba59e5b1bd0802832' 'b32b7c1bc2d9e2c480c648de003afd355829b31d'
    $text=Replace-Exact $text '2b6b493accb7ea4fd0285c18ae06e085a125882734d463d556b60e7b26cc2154' 'c69f7f2496088730e638df392280e3b0014adac96edad8cb2bdf3e13c322c595'
    $text=Replace-Exact $text 'e5782bf84918e3cfc5ced3fb5b9532af9bd008102a0c691dbc9043a4648403c4' '8c58686777279fb9e86946b86c547340ab9dd2991d6623152208357a7d0480b1'
    $text=Replace-Exact $text '66a2d5ee8e6fbfed61bae6178e26dae0fb999109' 'e6d62ad8c52c0a065755520744959e3b3ace82ee'
    $text=Replace-Exact $text '0617f913130fde23b597da734aac4a38c4e99a275a77c10bc99dd8539bc74d94' '709d12502a8879925b3ace95ab04c96162f5e252225c1faa8530c4caa02e3720'
    $text=Replace-Exact $text 'a04d344dd420bd573c8112607af2b08606e8268e63e0e03ecc9148adf70a8236' '40db1165448d11e5502c32fc9334367463e2788e8bac152649d083179d83ef93'
    $old='function Write-RepairPhase([string]$Phase){Write-Host (''REPAIR_PHASE: ''+$Phase)}'
    $diagnostic=@'
# Only the independently pinned operator generates this in-memory diagnostic.
# A missing or nonclosed result is not evidence of successful recovery.
function Write-RepairRecoveryDiagnostic($Detail){
    $line='RecoveryDiagnosticUnavailable'
    try{
        $stages=@('LockAdmission','IdleAdmission','PlanMap','ReadState','ActiveProof','ReadJournal','ReadEntryClosure','ReadReceipt','WriteJournal','SelectionCas','VerifyState','VerifyIdle','VerifyHealth','FinalizeJournal')
        $categories=@('AccessDenied','CryptographicFailure','IoFailure','GuardOrScriptFailure')
        $recoveryCategories=$categories+@('StateChanged','HealthNotVerified','JournalChanged')
        if($Detail -is [pscustomobject] -and ($Detail.PSObject.Properties.Name -join ',') -ceq 'Stage,Category,RecoveryStage,RecoveryCategory,Journal,EntryClosure' -and
           $Detail.Stage -is [string] -and $Detail.Stage -cin $stages -and $Detail.Category -is [string] -and $Detail.Category -cin $categories -and
           $Detail.Journal -is [string] -and $Detail.Journal -cin @('Present','Absent','Unknown') -and
           $Detail.EntryClosure -is [string] -and $Detail.EntryClosure -cin @('Old','New','Mixed','Unknown')){
            $recoveryStage='None';$recoveryCategory='None';$valid=($null -eq $Detail.RecoveryStage -and $null -eq $Detail.RecoveryCategory)
            if($Detail.RecoveryStage -is [string] -and $Detail.RecoveryStage -cin @('VerifyState','SelectionCas','VerifyHealth','FinalizeJournal') -and
               $Detail.RecoveryCategory -is [string] -and $Detail.RecoveryCategory -cin $recoveryCategories){
                $recoveryStage=$Detail.RecoveryStage;$recoveryCategory=$Detail.RecoveryCategory;$valid=$true
            }
            if($valid){$line='RecoveryDiagnostic '+(@($Detail.Stage,$Detail.Category,$recoveryStage,$recoveryCategory,$Detail.Journal,$Detail.EntryClosure) -join ' ')}
        }
    }catch{}
    Write-RepairPhase $line
}
'@
    $text=Replace-Exact $text $old ($old+"`n"+$diagnostic)
    $old='    $result=& $module {param($approved) Invoke-CafeVerifiedCoreEntryMaintenance @approved} $args'
    $text=Replace-Exact $text $old ('    $recoveryDiagnostic=$null'+"`n"+'    $args.RecoveryDiagnostic=[ref]$recoveryDiagnostic'+"`n"+$old)
    $old='    Write-RepairPhase (''TransactionReturned ''+$knownResult)'
    $text=Replace-Exact $text $old ($old+"`n"+'    if($knownResult -ceq ''RecoveryRequired''){Write-RepairRecoveryDiagnostic $recoveryDiagnostic}')
    return $text
}
$payload=Get-CafeCoreRepairPayload28_2 (Join-Path $PSScriptRoot 'Repair-Managed-Cafe27_3.ps1')
# Build-only input from the fixed reviewed native compiler step. Embed and
# attest it with the CMD; the runtime never downloads or compiles an assembly.
$held=[IO.FileStream]::new([IO.Path]::GetFullPath($NativeHelperPath),'Open','Read','Read')
try{
    if($held.Length -lt 1024 -or $held.Length -gt 256KB){throw 'Unexpected native helper size.'}
    $native=[byte[]]::new([int]$held.Length)
    $offset=0;while($offset -lt $native.Length){$n=$held.Read($native,$offset,$native.Length-$offset);if($n -le 0){throw 'Native helper truncated.'};$offset+=$n}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$hash=[BitConverter]::ToString($sha.ComputeHash($native)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
    if($hash -cne $IndependentNativeHelperSha256 -or $native[0] -ne 77 -or $native[1] -ne 90){throw 'Exact native helper mismatch.'}
    if(([regex]::Matches($payload,'CAFE_REPAIR_NATIVE_SHA256')).Count -ne 1 -or ([regex]::Matches($payload,'CAFE_REPAIR_NATIVE_BASE64')).Count -ne 1){throw 'Unexpected native helper template markers.'}
    $payload=$payload.Replace('CAFE_REPAIR_NATIVE_SHA256',$hash).Replace('CAFE_REPAIR_NATIVE_BASE64',[Convert]::ToBase64String($native))
}finally{$held.Dispose()}
$errors=$null;$null=[Management.Automation.Language.Parser]::ParseInput($payload,[ref]$null,[ref]$errors)
if($errors.Count -or $payload -match '[^\x09\x0a\x0d\x20-\x7e]'){throw 'Invalid repair payload.'}
$head=@'
@echo off
setlocal
set "CAFE_REPAIR_SCRIPT=%~f0"
echo Managed Cafe repair verifies existing enrollment and exact GitHub setup files.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -Command "$ErrorActionPreference='Stop'; $l=[IO.File]::ReadAllLines($env:CAFE_REPAIR_SCRIPT); $i=[Array]::IndexOf($l,'# CAFE_REPAIR_PAYLOAD'); if($i -lt 0){throw 'Cafe repair payload missing.'}; & ([scriptblock]::Create(($l[($i+1)..($l.Length-1)] -join [Environment]::NewLine))) -OriginalSetup 'ORIGINAL_SETUP' RESTORE_SWITCH"
exit /b %errorlevel%
# CAFE_REPAIR_PAYLOAD
'@
$head=$head.Replace('ORIGINAL_SETUP',$OriginalSetup).Replace('RESTORE_SWITCH',$(if($Operation -ceq 'Restore'){'-Restore'}else{''}))
$lf=[string][char]10;$eol=[string][char]13+[char]10
$bytes=[Text.Encoding]::ASCII.GetBytes((($head.TrimEnd()+$lf+$payload).Replace($eol,$lf)).Replace($lf,$eol))
$stream=[IO.FileStream]::new($out,'CreateNew','Write','None')
try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
Get-FileHash -LiteralPath $out -Algorithm SHA256
