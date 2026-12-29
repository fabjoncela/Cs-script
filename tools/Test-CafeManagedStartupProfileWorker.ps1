#Requires -Version 5.1
# Disposable exact managed package source and hidden native close fixture.
# Default retains the entire historical suite; CI shards exercise each
# generated family independently, with the original Home shared checks once.
param([ValidateSet('Both','Home','Core')][string]$Family='Both')
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dir=Join-Path $parent ('CafePackStartupRead-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($dir)
$rawPath=Join-Path $repo 'cafe.bat'
$rawDigest=(Get-FileHash -LiteralPath $rawPath).Hash
if((Get-Item -LiteralPath $rawPath).Length -gt 999139){throw 'Raw BAT lacks verified transition seed budget.'}
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.Windows.Forms
try{
    $requestedFamilies=if($Family -ieq 'Both'){@('home','core')}else{@($Family.ToLowerInvariant())}
    foreach($packageFamily in $requestedFamilies){
        $root=Join-Path $dir $packageFamily
        $argsForBuild=@{SourceDirectory=$repo;OutputDirectory=$root;PrepareAttestation=$true}
        if($packageFamily -ceq 'home'){$argsForBuild.HomePackageVersion='2098.01.01.99'}else{$argsForBuild.CoreOnly=$true;$argsForBuild.CorePackageVersion='2098.01.01.99'}
        $built=& (Join-Path $repo 'home-remote\managed\Release-Package.ps1') @argsForBuild
        if($built.Status -cne 'NeedsGitHubAttestation'){throw 'Unexpected scratch package.'}
        $zipPath=Join-Path $root ('cafe-'+$packageFamily+'-runtime.zip')
        $f=[IO.FileStream]::new($zipPath,'Open','Read','Read');$zip=$null
        try{
            $zip=[IO.Compression.ZipArchive]::new($f,[IO.Compression.ZipArchiveMode]::Read,$false)
            $expected=if($packageFamily -ceq 'home'){@('cafe.bat','HomeRemote.ps1')}else{@('cafe.bat')}
            if($zip.Entries.Count -ne @($expected).Count -or @($zip.Entries|Where-Object FullName -CNotIn $expected).Count){throw 'Unexpected managed package inventory.'}
            $entry=$zip.GetEntry('cafe.bat');$payload=Join-Path $root 'cafe.bat'
            $stream=$entry.Open();$out=[IO.FileStream]::new($payload,'CreateNew','Write','None')
            try{$stream.CopyTo($out)}finally{$out.Dispose();$stream.Dispose()}
        }finally{if($zip){$zip.Dispose()};$f.Dispose()}
        if((-not (Select-String -LiteralPath $payload -SimpleMatch '# END_CAFE_ATTESTED_STARTUP_READ_V1' -Quiet)) -or
           (Get-FileHash -LiteralPath $rawPath).Hash -cne $rawDigest){throw 'Managed injection missing or source changed.'}
        $probe=(Select-String -LiteralPath $payload -SimpleMatch 'Mark-CafeCoreStartupTiming' -Quiet)
        if($probe -ne ($packageFamily -ceq 'core')){throw 'Core diagnostic hook leaked into Home or went missing.'}
        if($probe){foreach($phase in 'PayloadEntry','Shown','Paint','ProfileSettled','ChecksSettled','StartupCompileStart','StartupCompileEnd','DashboardLayoutStart','DashboardLayoutEnd'){
            if(@(Select-String -LiteralPath $payload -SimpleMatch ("Mark-CafeCoreStartupTiming '"+$phase+"'")).Count -ne 1){throw 'Missing exact managed Core timing hook.'}
        }}
        & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-CafeStartupProfileRefresh.ps1') -ManagedPayloadPath $payload
        if($LASTEXITCODE){throw 'Generated managed startup fixture failed.'}
        & powershell.exe -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-GraphicsHistory.ps1') -ManagedPayloadPath $payload
        if($LASTEXITCODE){throw 'Generated managed graphics history fixture failed.'}
        $coreTools=Select-String -LiteralPath $payload -SimpleMatch '# CAFE_ATTESTED_CORE_LAZY_TOOLS_V1' -Quiet
        $homeTools=Select-String -LiteralPath $payload -SimpleMatch '# CAFE_ATTESTED_HOME_LAZY_TOOLS_V1' -Quiet
        if($coreTools -ne ($packageFamily -ceq 'core') -or $homeTools -ne ($packageFamily -ceq 'home')){throw 'Managed Tools family markers differ.'}
        & powershell.exe -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-CafeCoreLazyToolsTab.ps1') -ManagedPayloadPath $payload -Family $(if($packageFamily -ceq 'home'){'Home'}else{'Core'})
        if($LASTEXITCODE){throw 'Generated managed Tools fixture failed.'}
        $lazySettings=Select-String -LiteralPath $payload -SimpleMatch '# CAFE_ATTESTED_CORE_LAZY_SETTINGS_V1' -Quiet
        if($lazySettings -ne ($packageFamily -ceq 'core')){throw 'Core Settings lazy construction leaked into Home or is missing.'}
        if($lazySettings){
            & powershell.exe -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-CafeCoreLazySettingsTab.ps1') -ManagedPayloadPath $payload
            if($LASTEXITCODE){throw 'Generated Core Settings fixture failed.'}
        }
    }
    if($Family -ieq 'Core'){
        'PASS: exact generated Core source, existing freshness/revision gates, hidden Tools and Settings; shared close/transport checks run with Home.'
        return
    }
    & powershell.exe -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-CafeCoreLazyToolsTab.ps1') -ManagedPayloadPath $rawPath -Family Portable
    if($LASTEXITCODE){throw 'Canonical portable Tools fixture failed.'}
    # Native hidden form's actual generated cleanup condition. No window shown.
    $lines=[IO.File]::ReadAllLines((Join-Path $dir 'home\cafe.bat'))
    $marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI');$tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput(($lines[($marker+1)..($lines.Length-1)] -join [Environment]::NewLine),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Generated native fixture parse failed.'}
    foreach($name in @('Initialize-CafeManagedStartupReadType','Stop-CafeManagedStartupProfileWorker')){
        $defs=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
        if($defs.Count -ne 1){throw 'Missing exact generated helper.'}
        . ([scriptblock]::Create($defs[0].Extent.Text))
    }
    Initialize-CafeManagedStartupReadType
    $cleanup=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.IfStatementAst] -and
        $n.Extent.Text -match '^if\(Get-Variable StartupProfileJob' -and $n.Extent.Text -match 'Stop-CafeManagedStartupProfileWorker' -and $n.Extent.Text -match 'StartupProfileTimer\.Stop\(\)'},$true))
    if($cleanup.Count -ne 1){throw 'Missing exact FormClosed cleanup condition.'}
    $callback=[scriptblock]::Create($cleanup[0].Extent.Text)
    foreach($case in @('in-flight','completion-race','late-blocking')){
        $space=[RunspaceFactory]::CreateRunspace();$space.Open();$power=[PowerShell]::Create();$power.Runspace=$space
        $cancel=[Threading.CancellationTokenSource]::new()
                $entered=[Threading.ManualResetEventSlim]::new($false)
        $null=$power.AddScript('param([string]$case,[Threading.CancellationToken]$token,[Threading.ManualResetEventSlim]$entered) $entered.Set();if($case -ceq "late-blocking"){[Threading.Thread]::Sleep(5200)}elseif($case -ceq "in-flight"){while(-not $token.IsCancellationRequested){Start-Sleep -Milliseconds 20}};$token.ThrowIfCancellationRequested();return "inert-late-response"').AddArgument($case).AddArgument($cancel.Token).AddArgument($entered)
        $worker=[CafeManagedStartupReadWorkerV1]::new($power,$space,$cancel)
        if(-not $entered.Wait(3000)){throw 'Native worker did not enter fixture.'}
        if($case -ceq 'completion-race'){$deadline=[DateTime]::UtcNow.AddSeconds(3);while(-not $worker.Completed -and [DateTime]::UtcNow -lt $deadline){Start-Sleep -Milliseconds 10};if(-not $worker.Completed){throw 'Finished worker fixture stalled.'}}
        $script:StartupProfileJob=$worker;$script:StartupProfileTimer=[Windows.Forms.Timer]::new();$script:StartupProfileInvalid=$false
        $form=[Windows.Forms.Form]::new()
        try{
            $form.Add_FormClosed({& $callback})
            $method=[Windows.Forms.Form].GetMethod('OnFormClosed',[Reflection.BindingFlags]'Instance,NonPublic')
            $watch=[Diagnostics.Stopwatch]::StartNew()
            $null=$method.Invoke($form,@([Windows.Forms.FormClosedEventArgs]::new([Windows.Forms.CloseReason]::UserClosing)))
            if($watch.ElapsedMilliseconds -gt 500 -or -not $script:StartupProfileInvalid -or (Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue)){throw 'Form close blocked or retained live UI worker.'}
            $until=[DateTime]::UtcNow.AddSeconds($(if($case -ceq 'late-blocking'){8}else{4}))
            while(-not $worker.Released -and [DateTime]::UtcNow -lt $until){Start-Sleep -Milliseconds 20}
            if(-not $worker.Released){throw 'Canceled/late worker did not release off UI.'}
            $refused=$false
            try{$null=$worker.TakeSnapshot()}catch{$refused=$true}
            if(-not $refused){throw 'Closed generation exposed late snapshot.'}
            Write-Output ('Native hidden close '+$case+' returned and released at '+$watch.ElapsedMilliseconds+'ms.')
        }finally{$form.Dispose();$worker.CancelAndRelease();$entered.Dispose()}
    }
    & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Test-CafeStartupCancellableTransportPrototype.ps1') -ManagedWorkerSource (Join-Path $repo 'launcher\managed\CafeManagedStartupProfileWorker.ps1')
    if($LASTEXITCODE){throw 'Exact transport body fixture failed.'}
    if($Family -ieq 'Both'){
        'PASS: exact generated Home and Core source, existing freshness/revision gates, native hidden FormClosed in-flight/completed cancellation, actual transport body loopback; no live UI or action.'
    }else{
        'PASS: exact generated Home source, existing freshness/revision gates, native hidden FormClosed in-flight/completed cancellation, actual transport body loopback; no live UI or action.'
    }
}finally{
    if([IO.Directory]::Exists($dir) -and [IO.Path]::GetDirectoryName($dir) -ieq $parent -and [IO.Path]::GetFileName($dir) -cmatch '\ACafePackStartupRead-[a-f0-9]{32}\z' -and ([IO.File]::GetAttributes($dir)-band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
}
