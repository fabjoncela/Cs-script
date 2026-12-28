#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
function Check($Value,[string]$Message){if(-not $Value){throw $Message}}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$root=Join-Path $parent ('CafeCenterActivityFeedbackFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'ControlCenter'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'HomeRemote'))
$null=[IO.Directory]::CreateDirectory((Join-Path $root 'Managed'))
[IO.File]::WriteAllText((Join-Path $root 'DeviceSettings.json'),'{"Environment":"HomePC"}')
$lease=$null
try{
    $dir=Join-Path $root 'source'
    $built=& (Join-Path $PSScriptRoot 'New-CafeControlCenterActivityFeedbackSourceReview.ps1') -OutputDirectory $dir
    Check ($built.Status -ceq 'SourceReviewOnlyNoAdmission') 'Unexpected review admission.'
    $path=Join-Path $dir 'CafeControlCenterActivityFeedback-ReviewOnly.ps1'
    $denied=$false;try{& $path}catch{$denied=$_.Exception.Message -ceq 'Review-only Center source is not installable.'}
    Check $denied 'Review source normal launch not refused.'
    . $path -NoShow
    function Read-Dialog([string]$R){
        $d=New-CafeCenterActivityDialogReview $R
        try{return [pscustomobject]@{Text=$d.Label.Text;Count=$d.List.Items.Count;Accessible=$d.Label.AccessibleName}}finally{$d.Form.Dispose()}
    }
    $d=Read-Dialog $root
    Check ($d.Count -eq 0 -and $d.Text -match 'No saved local Control Center actions yet' -and $d.Text -match 'Tray and private dashboard activity are separate' -and $d.Accessible -ceq $d.Text) 'Empty history scope unclear.'
    $d=Read-Dialog (Join-Path $root 'absent')
    Check ($d.Text -match 'Local history is unavailable' -and $d.Count -eq 0) 'Unavailable root misclassified.'
    $history=Join-Path $root 'ControlCenter\activity.v1.json'
    $lock=Join-Path $root 'ControlCenter\activity.v1.lock'
    [IO.File]::WriteAllText($history,'not-json')
    $d=Read-Dialog $root
    Check ($d.Text -match 'Local history is unavailable or unreadable' -and $d.Count -eq 0) 'Invalid history misclassified.'
    [IO.File]::Delete($history)
    $lease=[IO.FileStream]::new($lock,'CreateNew','ReadWrite','None')
    $d=Read-Dialog $root
    Check ($d.Count -eq 0 -and $d.Text -match 'previous history write may not have completed') 'Interrupted history explanation lost.'
    $lease.Dispose();$lease=$null
    # Valid but expired row is not unreadable and not a missing file.
    $aged=[ordered]@{Utc=[DateTime]::UtcNow.AddDays(-31).ToString('yyyy-MM-ddTHH:mm:ssZ');Component='Home Agent';Action='StartAgent';Outcome='Requested';Stage='Awaiting verification';Build='Not verified'}
    [IO.File]::WriteAllText($history,(@{Schema=1;Records=@($aged)}|ConvertTo-Json -Depth 4))
    $d=Read-Dialog $root
    Check ($d.Count -eq 0 -and $d.Text -match 'No recent valid local actions') 'Expired history misclassified.'
    # Existing writer unchanged; one inert local record proves valid history
    # still appears with the same scope wording, no remote records inserted.
    Check (Write-CafeCenterActivity -Root $root -Action StartAgent -Outcome ManagedStartRequested) 'Disposable fixture history write failed.'
    $d=Read-Dialog $root
    $rows=@(Get-CafeCenterActivity -Root $root)
    Check ($d.Count -eq 1 -and $rows[0].Outcome -ceq 'Requested' -and $d.Text -notmatch 'No saved|No recent|unreadable') 'Valid record misrepresented.'
    'PASS: native hidden Activity missing/unreadable/unavailable/interrupted/expired explanations, local-only scope, unchanged valid requested record; no actual user history.'
}finally{
    if($lease){$lease.Dispose()}
    $i=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($i -and $i.Parent.FullName.TrimEnd('\') -ieq $parent -and $i.Name -match '^CafeCenterActivityFeedbackFixture-[a-f0-9]{32}$' -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
