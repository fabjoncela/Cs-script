#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Build')]
param(
    [Parameter(Mandatory,ParameterSetName='Build')]
    [Parameter(Mandatory,ParameterSetName='Prepare')]
    [Parameter(Mandatory,ParameterSetName='Attestation')]
    [string]$SourceDirectory,
    [Parameter(Mandatory,ParameterSetName='Build')]
    [Parameter(Mandatory,ParameterSetName='Prepare')]
    [Parameter(Mandatory,ParameterSetName='Attestation')]
    [string]$OutputDirectory,
    [Parameter(Mandatory,ParameterSetName='Build')]
    [string]$SigningKeyPath,
    [Parameter(Mandatory,ParameterSetName='Prepare')]
    [switch]$PrepareDetached,
    [Parameter(Mandatory,ParameterSetName='Attestation')]
    [switch]$PrepareAttestation,
    [Parameter(ParameterSetName='Attestation')]
    [ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')]
    [string]$HomePackageVersion,
    [Parameter(ParameterSetName='Attestation')]
    [ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')]
    [string]$CorePackageVersion,
    [Parameter(Mandatory,ParameterSetName='Verify')]
    [string]$ReleaseDirectory,
    [Parameter(Mandatory,ParameterSetName='Build')]
    [Parameter(Mandatory,ParameterSetName='Prepare')]
    [Parameter(Mandatory,ParameterSetName='Verify')]
    [string]$PublicKeyPath,
    [Parameter(ParameterSetName='Verify')]
    [string]$ExpectedTag,
    [switch]$CoreOnly
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
$script:ReleaseEncoding = New-Object Text.UTF8Encoding($false, $true)
$script:MaxFileBytes = 8388608
$script:MaxZipBytes = 16777216
$script:MaxManifestBytes = 8192
$script:ReleaseNames = @('cafe.bat')
$script:ReleaseStem = 'cafe-core-runtime'
$script:ReleaseSchema = 2
$script:ManifestFields = @('schema','version','packageSha256','packageBytes','files','distribution')
if (-not $CoreOnly) {
    $script:ReleaseNames += 'HomeRemote.ps1'
    $script:ReleaseStem = 'cafe-home-runtime'
    $script:ReleaseSchema = 1
    $script:ManifestFields = @('schema','version','packageSha256','packageBytes','files')
}

function Read-BoundedBytes {
    param([string]$Path, [int]$Limit)
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    try {
        if ($stream.Length -lt 1 -or $stream.Length -gt $Limit) { throw 'File length is outside the permitted range.' }
        [byte[]]$bytes = New-Object byte[] ([int]$stream.Length)
        $offset = 0
        while ($offset -lt $bytes.Length) {
            $read = $stream.Read($bytes, $offset, $bytes.Length - $offset)
            if ($read -eq 0) { throw 'The file was truncated while reading.' }
            $offset += $read
        }
        if ($stream.ReadByte() -ne -1) { throw 'The file grew while reading.' }
        return ,$bytes
    } finally { $stream.Dispose() }
}

function Get-BytesHash {
    param([byte[]]$Bytes)
    $hash = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($hash.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant() }
    finally { $hash.Dispose() }
}

function Open-ReleaseKey {
    param([string]$Path, [bool]$Private)
    # Parse structurally before passing to RSA, with DTD and external resolution disabled.
    $settings = New-Object Xml.XmlReaderSettings
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $bytes = Read-BoundedBytes ($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)) 16384
    $memory = New-Object IO.MemoryStream(,$bytes)
    $reader = [Xml.XmlReader]::Create($memory, $settings)
    $rsa = $null
    try {
        $xml = New-Object Xml.XmlDocument
        $xml.XmlResolver = $null
        $xml.Load($reader)
        $root = $xml.DocumentElement
        if ($null -eq $root -or $root.Name -cne 'RSAKeyValue' -or $root.Attributes.Count -ne 0) { throw 'Invalid RSA XML key.' }
        $names = @('Modulus','Exponent')
        if ($Private) { $names += @('P','Q','DP','DQ','InverseQ','D') }
        $fields = @($root.ChildNodes)
        if ($fields.Count -ne $names.Count) { throw 'Unexpected RSA XML fields for key type.' }
        $parameters = New-Object Security.Cryptography.RSAParameters
        foreach ($name in $names) {
            $matching = @($fields | Where-Object { $_.Name -ceq $name })
            if ($matching.Count -ne 1 -or $matching[0].Attributes.Count -ne 0 -or
                $matching[0].ChildNodes.Count -ne 1 -or $matching[0].FirstChild.NodeType -ne [Xml.XmlNodeType]::Text) {
                throw 'Invalid RSA XML fields.'
            }
            $parameters.$name = [Convert]::FromBase64String($matching[0].InnerText)
        }
        $rsa = [Security.Cryptography.RSA]::Create()
        $rsa.ImportParameters($parameters)
        if ($rsa.KeySize -lt 2048 -or $rsa.KeySize -gt 4096) { throw 'Use a 2048 to 4096 bit RSA key.' }
        return $rsa
    } catch {
        if ($null -ne $rsa) { $rsa.Dispose() }
        throw 'Could not load the supplied RSA XML key. Check key type and size.'
    } finally {
        $reader.Dispose()
        $memory.Dispose()
        [Array]::Clear($bytes, 0, $bytes.Length)
    }
}

function Read-LauncherIdentity {
    param([byte[]]$Bat, [byte[]]$Addon)
    $launcher = $script:ReleaseEncoding.GetString($Bat)
    if ($launcher -match '(?<!\r)\n|\r(?!\n)') { throw 'The launcher must retain its Windows CRLF line endings.' }
    $markers = [regex]::Matches($launcher, '(?m)^# CAFE_RELEASE=[^\r\n]*')
    if ($markers.Count -ne 1 -or $markers[0].Value -cnotmatch '^# CAFE_RELEASE=([0-9]{4}\.[0-9]{2}\.[0-9]{2}\.(?:0|[1-9][0-9]{0,8}))$') {
        throw 'Expected one Cafe launcher release marker in YYYY.MM.DD.N format.'
    }
    $version = $Matches[1]
    $null = [DateTime]::ParseExact($version.Substring(0,10), 'yyyy.MM.dd', [Globalization.CultureInfo]::InvariantCulture)
    if ($CoreOnly) {
        $header = @(($launcher -split '\r\n') | Select-Object -First 32)
        if ($Bat.Length -gt 4MB -or $header[0] -cne '@echo off' -or '# CAFE_SHARED_MANAGED_V1' -cnotin $header -or
            '# POWERSHELL_GUI' -cnotin $header -or '# CAFE_HOME_REMOTE_V1' -cnotin $header -or
            ('# CAFE_RELEASE=' + $version) -cnotin $header -or $version.EndsWith('.0')) {
            throw 'Expected the versioned managed Cafe entry in Windows format.'
        }
        return $version
    }
    $definitions = [regex]::Matches($launcher, '(?m)^function Get-CafeHomeRemotePackageHash\b')
    $pins = [regex]::Matches($launcher, "(?m)^function Get-CafeHomeRemotePackageHash[ \t]*\{[ \t]*\r?\n[ \t]*return[ \t]+'([0-9a-f]{64})'[ \t]*\r?\n\}[ \t]*(?=\r?$)")
    if ($definitions.Count -ne 1 -or $pins.Count -ne 1 -or (Get-BytesHash $Addon) -cne $pins[0].Groups[1].Value) {
        throw 'HomeRemote.ps1 does not match the launcher pin.'
    }
    return $version
}

# The managed-only splash extends the existing verified payload compilation.
# Raw portable BAT stays byte-identical and must remain under its size ceiling.
function Add-AttestedManagedFcSplash {
    param([byte[]]$Bat,[string]$Source)
    $text=$script:ReleaseEncoding.GetString($Bat)
    $nl=[string][char]13+[string][char]10
    $classAnchor='public static class CafeTimingTrace {'
    $styleAnchor='[System.Windows.Forms.Application]::EnableVisualStyles()'
    $paintAnchor='$form.Add_Paint({if($null -eq [CafeTimingTrace]::DashboardReadyMs){[CafeTimingTrace]::MarkDashboardReady();$startupTimer.Start()}})'
    if($text.Contains('// CAFE_ATTESTED_MANAGED_FC_SPLASH_V1')){throw 'Duplicate managed FC splash.'}
    if(-not $text.Contains($classAnchor)){return ,$Bat} # minimal historical fixture source
    $resource=$script:ReleaseEncoding.GetString((Read-BoundedBytes (Join-Path $Source 'launcher\managed\CafeManagedFcSplash.cs') 24KB)).TrimEnd([char]13,[char]10) -replace '\r?\n',$nl
    if(-not $resource.Contains('public static class CafeManagedFcSplash {') -or $resource.Contains("'@")){throw 'Invalid managed FC native source.'}
    $block='// CAFE_ATTESTED_MANAGED_FC_SPLASH_V1'+$nl+$resource+$nl+'// END_CAFE_ATTESTED_MANAGED_FC_SPLASH_V1'+$nl
    $start='try{if([Environment]::UserInteractive -and [Threading.Thread]::CurrentThread.GetApartmentState() -eq ''STA'' -and ($env:CAFE_MANAGED_LAUNCH -ceq ''1'' -or $env:CAFE_SHARED_VERIFIED_PAYLOAD -ceq ''1'') -and -not ($env:CAFE_LAUNCHER_TEST_MODE -or $env:CAFE_WEB_ACTION -or $env:CAFE_WEB_REQUEST_ID -or $env:CAFE_WEB_PROGRESS_DIR -or $env:CAFE_HOME_ACTION -or $env:CAFE_HOME_PLAY_V2_ACTION) -and -not [Windows.Forms.SystemInformation]::HighContrast){[CafeManagedFcSplash]::Start()}}catch{}'
    $stop='$form.Add_Paint({try{[CafeManagedFcSplash]::Cancel()}catch{}});$form.Add_FormClosed({try{[CafeManagedFcSplash]::Cancel()}catch{}})'
    $rewrites=[ordered]@{}
    $rewrites[$classAnchor]=$block+$classAnchor
    $rewrites[$styleAnchor]=$styleAnchor+$nl+$start
    $rewrites[$paintAnchor]=$stop+$nl+$paintAnchor
    foreach($from in $rewrites.Keys){
        if([regex]::Matches($text,[regex]::Escape($from)).Count -ne 1){throw 'Managed FC splash source anchor differs.'}
        $text=$text.Replace($from,$rewrites[$from])
    }
    return ,$script:ReleaseEncoding.GetBytes($text)
}

function Add-AttestedStartupProfileWorker {
    param([byte[]]$Bat,[string]$Source,[switch]$CoreStageProbe)
    $marker='# CAFE_ATTESTED_STARTUP_READ_V1'
    $text=$script:ReleaseEncoding.GetString($Bat)
    $nl=[string][char]13+[string][char]10
    # Reuse the two existing exact startup function declarations in the
    # verified package source; no bytes added to raw portable cafe.bat.
    if(@(($text -split '\r\n') | Where-Object {$_ -ceq $marker}).Count){throw 'Unexpected already injected Startup worker.'}
    $payload=$text.IndexOf('# POWERSHELL_GUI'+$nl,[StringComparison]::Ordinal)
    if($payload -lt 0){throw 'Missing launcher payload.'}
    $begin=$payload+('# POWERSHELL_GUI'+$nl).Length
    $body=$text.Substring($begin)
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($body,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Startup payload parse failed.'}
    $old=@('Start-CafeInitialProfileRefresh','Complete-CafeInitialProfileRefresh')
    $existing=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -cin $old})
    if($existing.Count -eq 0){return ,$Bat} # older source/fixtures not supporting this worker
    if($existing.Count -ne 2){throw 'Incomplete Startup worker source.'}
    $resource=$script:ReleaseEncoding.GetString((Read-BoundedBytes (Join-Path $Source 'launcher\managed\CafeManagedStartupProfileWorker.ps1') 64KB))
    $worker=[Management.Automation.Language.Parser]::ParseInput($resource,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Invalid managed Startup worker resource.'}
    $names=@('Initialize-CafeManagedStartupReadType','Get-CafeManagedCancellableStartupHttpBytes','Stop-CafeManagedStartupProfileWorker','Start-CafeInitialProfileRefresh','Complete-CafeInitialProfileRefresh')
    $defs=@($worker.EndBlock.Statements)
    if($defs.Count -ne $names.Count -or @($defs|Where-Object {$_ -isnot [Management.Automation.Language.FunctionDefinitionAst] -or $_.Name -cnotin $names}).Count){throw 'Unexpected Startup worker resource closure.'}
    $fresh=[Collections.Generic.List[string]]::new()
    foreach($name in $names){
        $found=@($defs|Where-Object {$_.Name -ceq $name})
        if($found.Count -ne 1){throw 'Missing exact Startup worker function.'}
        $fresh.Add(($found[0].Extent.Text -replace '\r?\n',$nl))
    }
    # Replace exact top-level declarations only; retain process worker body.
    foreach($name in @('Complete-CafeInitialProfileRefresh','Start-CafeInitialProfileRefresh')){
        $found=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
        if($found.Count -ne 1){throw 'Missing exact existing Startup worker.'}
        $from='function '+$name+' {'
        $to=if($name -ceq 'Start-CafeInitialProfileRefresh'){'function Start-CafeProcessInitialProfileRefresh {'}else{'function Complete-CafeProcessInitialProfileRefresh {'}
        if([regex]::Matches($body,[regex]::Escape($from)).Count -ne 1){throw 'Startup worker declaration shape differs.'}
        if($name -ceq 'Start-CafeInitialProfileRefresh'){
            $to=$marker+$nl+($fresh -join ($nl+$nl))+$nl+'# END_CAFE_ATTESTED_STARTUP_READ_V1'+$nl+$to
        }
        $body=$body.Replace($from,$to)
    }
    $closing='if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){$script:StartupProfileTimer.Stop();$script:StartupProfileTimer.Dispose();Remove-Job $script:StartupProfileJob -Force}'
    if([regex]::Matches($body,[regex]::Escape($closing)).Count -ne 1){throw 'Startup close route differs.'}
    $body=$body.Replace($closing,'if(Get-Variable StartupProfileJob -Scope Script -ErrorAction SilentlyContinue){$script:StartupProfileInvalid=$true;$script:StartupProfileTimer.Stop();$script:StartupProfileTimer.Dispose();Stop-CafeManagedStartupProfileWorker $script:StartupProfileJob;Remove-Variable StartupProfileJob -Scope Script}')
    if($CoreStageProbe){
        # Managed Core-only diagnostic hooks. Old verified entries simply do
        # not expose the optional timing function; Home/portable remain unchanged.
        $probeRewrites=[ordered]@{}
        # Exact compile and layout boundaries, not a precompiled binary or cache.
        $compile="Add-Type -Language CSharp -TypeDefinition @'"+$nl+'using System;'+$nl+'using System.Collections.Concurrent;'
        $probeRewrites[$compile]='if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''StartupCompileStart''}'+$nl+$compile
        $compileEnd="'@"+$nl+'[System.Windows.Forms.Application]::EnableVisualStyles()'
        $probeRewrites[$compileEnd]="'@"+$nl+'if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''StartupCompileEnd''}'+$nl+'[System.Windows.Forms.Application]::EnableVisualStyles()'
        $layout='$script:DashboardLayoutTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Dashboard layout'' -Group Startup'
        $probeRewrites[$layout]=$layout+$nl+'if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''DashboardLayoutStart''}'
        $layoutEnd='Complete-CafeTimingOperation -Id $script:DashboardLayoutTimingId -Outcome ''Success'''
        $probeRewrites[$layoutEnd]='if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''DashboardLayoutEnd''}'+$nl+$layoutEnd
        $probeRewrites['# BEGIN CAFE PORTABLE MANAGED REDIRECT']='if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''PayloadEntry''}'+$nl+'# BEGIN CAFE PORTABLE MANAGED REDIRECT'
        $probeRewrites['$form.Add_Shown({'+$nl+'    Complete-CafeTimingOperation -Id $script:CafeLauncherInitializationTimingId -Outcome ''Success''']='$form.Add_Shown({'+$nl+'    if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''Shown''}'+$nl+'    Complete-CafeTimingOperation -Id $script:CafeLauncherInitializationTimingId -Outcome ''Success'''
        $probeRewrites['$form.Add_Paint({if($null -eq [CafeTimingTrace]::DashboardReadyMs){[CafeTimingTrace]::MarkDashboardReady();$startupTimer.Start()}})']='$form.Add_Paint({if($null -eq [CafeTimingTrace]::DashboardReadyMs){if(Test-Path Function:Mark-CafeCoreStartupTiming){Mark-CafeCoreStartupTiming ''Paint''};[CafeTimingTrace]::MarkDashboardReady();$startupTimer.Start()}})'
        $probeRewrites['function Complete-CafeStartupPart([bool]$Profile){']='function Complete-CafeStartupPart([bool]$Profile){'+$nl+'    if($Profile -and (Test-Path Function:Mark-CafeCoreStartupTiming)){Mark-CafeCoreStartupTiming ''ProfileSettled''}'
        $foot='if([CafeTimingTrace]::StartupIsComplete -and $footer -and -not $footer.IsDisposed){$footer.Text=''  CAFE | Checks finished | %TEMP%\CafeLauncher.log''}'
        $probeRewrites[$foot]='if([CafeTimingTrace]::StartupIsComplete -and $footer -and -not $footer.IsDisposed){$footer.Text=''  CAFE | Checks finished | %TEMP%\CafeLauncher.log'';if(Test-Path Function:Set-CafeCoreStartupTimingAccessible){Mark-CafeCoreStartupTiming ''ChecksSettled'';Set-CafeCoreStartupTimingAccessible $footer $script:CloudReadSource}}'
        foreach($from in $probeRewrites.Keys){
            if([regex]::Matches($body,[regex]::Escape($from)).Count -ne 1){throw 'Managed Core stage probe anchor differs.'}
            $body=$body.Replace($from,$probeRewrites[$from])
        }
    }
    $null=[Management.Automation.Language.Parser]::ParseInput($body,[ref]$tokens,[ref]$errors)
    $bytes=$script:ReleaseEncoding.GetBytes($text.Substring(0,$begin)+$body)
    if($errors.Count -or $bytes.Length -gt 4MB){throw 'Invalid packaged managed Startup worker.'}
    return ,$bytes
}

# Attested managed-runtime source transform (Core and Home): keep the exact hardware helper C# bodies and
# original try/catch diagnostics, but compile only at their actual action use.
function Add-AttestedManagedDeferredNativeHelpers {
    param([byte[]]$Bat)
    $text=$script:ReleaseEncoding.GetString($Bat)
    $nl=[string][char]13+[string][char]10
    $start='$script:NativeHelperInitializationTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Display and NVIDIA helper initialization'' -Group Startup'
    $end='Complete-CafeTimingOperation -Id $script:NativeHelperInitializationTimingId -Outcome ''Success'''
    if([regex]::Matches($text,[regex]::Escape($start)).Count -ne 1 -or [regex]::Matches($text,[regex]::Escape($end)).Count -ne 1){throw 'Native helper startup region differs.'}
    $at=$text.IndexOf($start,[StringComparison]::Ordinal);$finish=$text.IndexOf($end,$at,[StringComparison]::Ordinal)+$end.Length
    if($finish -le $at){throw 'Native helper startup region missing.'}
    $region=$text.Substring($at,$finish-$at)
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($region,[ref]$tokens,[ref]$errors)
    $stmts=@($ast.EndBlock.Statements)
    if($errors.Count -or $stmts.Count -ne 5 -or $stmts[0].Extent.Text -cne $start -or $stmts[4].Extent.Text -cne $end){throw 'Unexpected native helper startup region syntax.'}
    $names=@('Display','Color','NvApi');$types=@('FabDisplayNative','FabDisplayColorNative','FabNvApi')
    $lines=[Collections.Generic.List[string]]::new()
    $lines.Add('# CAFE_ATTESTED_MANAGED_LAZY_NATIVE_V1')
    $lines.Add('$script:CafeDeferredNativeAttempts=@{}')
    $lines.Add('function Initialize-CafeDeferredNativeHelper {')
    $lines.Add('param([ValidateSet(''Display'',''Color'',''NvApi'')][string]$Kind)')
    $lines.Add('if($script:CafeDeferredNativeAttempts.ContainsKey($Kind)){return}')
    $lines.Add('$script:CafeDeferredNativeAttempts[$Kind]=$true')
    $lines.Add('$timing=Start-CafeTimingOperation -Type ''Local'' -Name (''Native helper on demand: ''+$Kind) -Group Later')
    $lines.Add('switch($Kind){')
    for($i=0;$i -lt 3;$i++){
        $statement=$stmts[$i+1]
        if($statement -isnot [Management.Automation.Language.TryStatementAst] -or [regex]::Matches($statement.Extent.Text,[regex]::Escape('public static class '+$types[$i]+' {')).Count -ne 1){throw 'Unexpected exact native helper closure.'}
        $lines.Add("'"+$names[$i]+"' {")
        $lines.Add(($statement.Extent.Text -replace '\r?\n',$nl))
        $lines.Add('}')
    }
    $lines.Add('}')
    $lines.Add('$typeName=switch($Kind){''Display''{''FabDisplayNative''};''Color''{''FabDisplayColorNative''};''NvApi''{''FabNvApi''}}')
    $lines.Add('Complete-CafeTimingOperation -Id $timing -Outcome $(if($typeName -as [type]){''Success''}else{''Failed''})')
    $lines.Add('}')
    $lines.Add('# END_CAFE_ATTESTED_MANAGED_LAZY_NATIVE_V1')
    $text=$text.Replace($region,($lines -join $nl))
    $callers=[ordered]@{}
    $callers['function Start-ColorWatch {']='function Start-ColorWatch {'+$nl+'    Initialize-CafeDeferredNativeHelper NvApi'
    $scan='function Get-NvidiaCompatibilityScan {'+$nl+'    param([int]$Width=1920,[int]$Height=1080,[int]$RefreshHz=360)'
    $callers[$scan]=$scan+$nl+'    Initialize-CafeDeferredNativeHelper Display'+$nl+'    Initialize-CafeDeferredNativeHelper NvApi'
    $callers['function Apply-NvidiaDesktopColorSettings {']='function Apply-NvidiaDesktopColorSettings {'+$nl+'    Initialize-CafeDeferredNativeHelper Color'
    foreach($from in $callers.Keys){
        if([regex]::Matches($text,[regex]::Escape($from)).Count -ne 1){throw 'Native helper action anchor differs.'}
        $text=$text.Replace($from,$callers[$from])
    }
    $marker=$text.IndexOf('# POWERSHELL_GUI'+$nl,[StringComparison]::Ordinal)
    if($marker -lt 0){throw 'Managed launcher marker missing.'}
    $null=[Management.Automation.Language.Parser]::ParseInput($text.Substring($marker+('# POWERSHELL_GUI'+$nl).Length),[ref]$tokens,[ref]$errors)
    $result=$script:ReleaseEncoding.GetBytes($text)
    if($errors.Count -or $result.Length -gt 4MB){throw 'Invalid generated lazy native helpers.'}
    return ,$result
}

# Managed on-first-Select Tools UI only. Keep the portable launcher
# and visible/pairing/profile paths unchanged.
# Reuse the original reviewed Core initializer unchanged for Home's identical
# hidden Tools inventory. The package family is explicit and the Core bytes
# stay identical; Home gets its own closed marker, not separate action logic.
function Add-AttestedCoreLazyToolsTab {
    param([byte[]]$Bat,[string]$Source,[ValidateSet('Core','Home')][string]$Family='Core')
    $text=$script:ReleaseEncoding.GetString($Bat)
    $nl=[string][char]13+[string][char]10
    function Get-ExactToolsRegion([string]$Start,[string]$End){
        if([regex]::Matches($text,[regex]::Escape($Start)).Count -ne 1 -or [regex]::Matches($text,[regex]::Escape($End)).Count -ne 1){throw 'Core Tools region anchors differ.'}
        $at=$text.IndexOf($Start,[StringComparison]::Ordinal);$finish=$text.IndexOf($End,[StringComparison]::Ordinal)+$End.Length
        if($finish -le $at -or $finish -gt $text.Length){throw 'Core Tools region order differs.'}
        return $text.Substring($at,$finish-$at)
    }
    $g=Get-ExactToolsRegion '$toolsGrid=New-Object System.Windows.Forms.TableLayoutPanel' '$toolsGrid.Controls.Add($script:ToolsFlow,0,1)'
    $a=Get-ExactToolsRegion '$script:DashboardActionTilesTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Dashboard action tiles'' -Group Later' 'Complete-CafeTimingOperation -Id $script:DashboardActionTilesTimingId -Outcome ''Success'''
    $t=Get-ExactToolsRegion '$script:DashboardToolsTilesTimingId=Start-CafeTimingOperation -Type ''Local'' -Name ''Tools & Apps tiles'' -Group Later' 'Complete-CafeTimingOperation -Id $script:DashboardDpiControlsTimingId -Outcome ''Success'''
    if([regex]::Matches($a,'(?m)^New-Tile ').Count -ne 7 -or [regex]::Matches($t,'(?m)^New-Tile ').Count -ne 6){throw 'Unexpected Core Tools action inventory.'}
    $attach='$utilities.Controls.Add($toolsGrid)'+$nl
    $header='$toolsGrid.Controls.Add((New-CafeLabel -Text ''TOOLS & APPLICATIONS   |   Separate from profiles'' -FontSize 13 -Strong),0,0)'
    if([regex]::Matches($g,[regex]::Escape($attach)).Count -ne 1 -or [regex]::Matches($g,[regex]::Escape($header)).Count -ne 1){throw 'Unexpected Core Tools attachment or heading.'}
    $grid=$g.Replace($attach,'').Replace($header,$header.Replace('New-CafeLabel','New-CafeCoreToolsLabel'))
    $grid=$grid.Replace('$script:ToolsFlow','$toolsFlow')
    # Reuse the exact existing label helper body only inside the lazy initializer;
    # track immediately after allocation and before any font/style assignment.
    # Leave the visible dashboard's original New-CafeLabel unchanged.
    $marker='# POWERSHELL_GUI'+$nl;$offset=$text.IndexOf($marker,[StringComparison]::Ordinal)
    if($offset -lt 0){throw 'Core Tools label marker missing.'}
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($text.Substring($offset+$marker.Length),[ref]$tokens,[ref]$errors)
    $labels=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'New-CafeLabel'})
    if($errors.Count -or $labels.Count -ne 1){throw 'Exact Core Tools label helper missing.'}
    $labelHelper=$labels[0].Extent.Text;$alloc='$label=New-Object System.Windows.Forms.Label'
    if([regex]::Matches($labelHelper,[regex]::Escape($alloc)).Count -ne 1){throw 'Exact Core Tools label allocation differs.'}
    $labelHelper=$labelHelper.Replace('function New-CafeLabel {','function New-CafeCoreToolsLabel {').Replace($alloc,$alloc+$nl+'    $script:CafeCoreToolsOwned.Add($label)')
    foreach($line in '$toolsGrid=New-Object System.Windows.Forms.TableLayoutPanel','$toolsFlow=New-Object System.Windows.Forms.FlowLayoutPanel'){
        if([regex]::Matches($grid,[regex]::Escape($line)).Count -ne 1){throw 'Unexpected Core Tools grid.'}
        $variable=$line.Split('=')[0];$grid=$grid.Replace($line,$line+$nl+'$script:CafeCoreToolsOwned.Add('+$variable+')')
    }
    $actions=$a.Replace('-Group Startup','-Group Later')
    $tools=$t.Replace('-Group Startup','-Group Later')
    foreach($id in 'DashboardActionTilesTimingId','DashboardToolsTilesTimingId','DashboardDpiControlsTimingId'){
        $end='Complete-CafeTimingOperation -Id $script:'+$id+' -Outcome ''Success'''
        if($id -ceq 'DashboardActionTilesTimingId'){$actions=$actions.Replace($end,$end+$nl+'$script:'+$id+'=0')}
        else{$tools=$tools.Replace($end,$end+$nl+'$script:'+$id+'=0')}
    }
    foreach($line in '$manualDpiPanel=New-Object System.Windows.Forms.Panel','$manualDpiLabel=New-Object System.Windows.Forms.Label','$script:ManualDpiInput=New-Object System.Windows.Forms.TextBox','$script:ManualDpiChangeButton=New-Object System.Windows.Forms.Button'){
        if([regex]::Matches($tools,[regex]::Escape($line)).Count -ne 1){throw 'Unexpected Core manual DPI controls.'}
        $variable=$line.Split('=')[0];$tools=$tools.Replace($line,$line+$nl+'$script:CafeCoreToolsOwned.Add('+$variable+')')
    }
    $template=[IO.File]::ReadAllText((Join-Path $Source 'launcher/managed/CafeCoreLazyToolsTemplate.txt'),$script:ReleaseEncoding).TrimEnd([char]13,[char]10) -replace '\r?\n',$nl
    foreach($key in '@@LABEL@@','@@GRID@@','@@ACTIONS@@','@@TOOLS@@'){if([regex]::Matches($template,[regex]::Escape($key)).Count -ne 1){throw 'Core Tools template missing marker.'}}
    $body=$template.Replace('@@LABEL@@',$labelHelper).Replace('@@GRID@@',$grid).Replace('@@ACTIONS@@',$actions).Replace('@@TOOLS@@',$tools)
    if($Family -ceq 'Home'){$body=$body.Replace('CAFE_ATTESTED_CORE_LAZY_TOOLS_V1','CAFE_ATTESTED_HOME_LAZY_TOOLS_V1')}
    $button='function New-Tile {'+$nl+"`tparam([string]`$Text,[int]`$Index,[scriptblock]`$Action,[switch]`$Primary,[string]`$EditProfile='')"+$nl+"`t`$button=New-Object System.Windows.Forms.Button"
    if([regex]::Matches($text,[regex]::Escape($button)).Count -ne 1){throw 'Unexpected New-Tile button construction.'}
    $state=@('# CAFE_ATTESTED_CORE_TOOLS_STATE_V1','$script:CafeCoreToolsReady=$false;$script:CafeCoreToolsBuilding=$false;$script:CafeCoreToolsCleanupFailed=$false','$script:CafeCoreToolsOwned=$null;$script:toolsFlow=$null;$script:ManualDpiInput=$null;$script:ManualDpiChangeButton=$null','# END_CAFE_ATTESTED_CORE_TOOLS_STATE_V1') -join $nl
    if($Family -ceq 'Home'){$state=$state.Replace('CAFE_ATTESTED_CORE_TOOLS_STATE_V1','CAFE_ATTESTED_HOME_TOOLS_STATE_V1')}
    $text=$text.Replace($g,$state).Replace($a,$body).Replace($t,('# '+$Family+' Tools controls constructed on first tab selection.')).Replace($button,$button+$nl+"`tif(`$script:CafeCoreToolsBuilding -and -not `$EditProfile){`$script:CafeCoreToolsOwned.Add(`$button)}")
    $marker='# POWERSHELL_GUI'+$nl;$offset=$text.IndexOf($marker,[StringComparison]::Ordinal)
    $tokens=$null;$errors=$null
    if($offset -lt 0){throw 'Core Tools launcher marker missing.'}
    $null=[Management.Automation.Language.Parser]::ParseInput($text.Substring($offset+$marker.Length),[ref]$tokens,[ref]$errors)
    $bytes=$script:ReleaseEncoding.GetBytes($text)
    if($errors.Count -or $bytes.Length -gt 4MB){throw 'Invalid Core lazy Tools payload.'}
    return ,$bytes
}


# Core-only lazy Settings UI, leaving actual device/profile startup state
# and all portable/Home paths unchanged.
function Add-AttestedCoreLazySettingsTab {
    param([byte[]]$Bat,[string]$Source)
    $text=$script:ReleaseEncoding.GetString($Bat);$nl=[string][char]13+[string][char]10
    $start='$settingsLayout=New-Object System.Windows.Forms.TableLayoutPanel'
    $end='$tabs.Add_Selecting({param($s,$e)if($e.TabPage -eq $script:FaceitSettingsTab){$e.Cancel=$true;try{Update-FaceitSettingsPanel;$e.Cancel=$false}catch{Write-Log ''Settings check failed.'' ''WARN''}}})'
    foreach($anchor in $start,$end){if([regex]::Matches($text,[regex]::Escape($anchor)).Count -ne 1){throw 'Core Settings anchors differ.'}}
    $at=$text.IndexOf($start,[StringComparison]::Ordinal);$finish=$text.IndexOf($end,[StringComparison]::Ordinal)
    if($finish -le $at){throw 'Core Settings region order differs.'}
    $original=$text.Substring($at,$finish+$end.Length-$at)
    $controls=$text.Substring($at,$finish-$at).TrimEnd([char]13,[char]10)
    $attach='$script:FaceitSettingsTab.Controls.Add($settingsLayout)'+$nl
    $closure='  if($managedUpdateButton.Visible){$a.UpdateCafe={$managedUpdateButton.PerformClick()}.GetNewClosure()}'
    foreach($anchor in $attach,$closure){if([regex]::Matches($controls,[regex]::Escape($anchor)).Count -ne 1){throw 'Core Settings attachment or closure differs.'}}
    # Callback originally resolved the eager top-level local button. Resolve
    # the exact now-lazy script-owned button before capturing its closure.
    $controls=$controls.Replace($attach,'').Replace($closure,'  $managedUpdateButton=$script:CafeCoreSettingsManagedUpdateButton'+$nl+$closure)
    # Native attach/disposal can raise change notifications. Never save or
    # refresh a half-constructed/disposing control set.
    $save='{Save-FaceitSettingsFromUi}'
    $profile='$script:FaceitCredentialProfileCombo.Add_SelectedIndexChanged({'
    if([regex]::Matches($controls,[regex]::Escape($save)).Count -ne 4 -or [regex]::Matches($controls,[regex]::Escape($profile)).Count -ne 1){throw 'Settings save handler inventory differs.'}
    $controls=$controls.Replace($save,'{if(-not $script:CafeCoreSettingsBuilding){Save-FaceitSettingsFromUi}}').Replace($profile,$profile+$nl+'    if($script:CafeCoreSettingsBuilding){return}')
    $rx=[regex]'(?m)^(\$(?:script:)?[A-Za-z][A-Za-z0-9]*)=(?:New-Object System\.Windows\.Forms\.[A-Za-z]+|\[Windows\.Forms\.Button\]::new\(\)|New-CafeLabel[^\r\n]+)(?=\r?$)'
    $alloc=$rx.Matches($controls)
    if($alloc.Count -ne 33 -or @($alloc|Where-Object Value -match '=New-CafeLabel').Count -ne 9){throw 'Unexpected Settings allocation inventory.'}
    $names=@($alloc|ForEach-Object {$_.Groups[1].Value}|Where-Object {$_ -clike '$script:*'}|ForEach-Object {"'"+$_.Substring(8)+"'"})
    if($names.Count -ne 18 -or @($names|Select-Object -Unique).Count -ne $names.Count){throw 'Unexpected Settings script-owned controls.'}
    $controls=$rx.Replace($controls,[Text.RegularExpressions.MatchEvaluator]{
        param($m)
        $variable=$m.Groups[1].Value
        if($m.Value.Contains('=New-CafeLabel')){return $m.Value.Replace('=New-CafeLabel','=New-CafeCoreSettingsLabel')}
        $line=$m.Value+$nl+'$script:CafeCoreSettingsOwned.Add('+$variable+')'
        if($variable -ceq '$managedUpdateButton'){$line+=$nl+'$script:CafeCoreSettingsManagedUpdateButton=$managedUpdateButton'}
        return $line
    })
    $marker='# POWERSHELL_GUI'+$nl;$offset=$text.IndexOf($marker,[StringComparison]::Ordinal)
    if($offset -lt 0){throw 'Core Settings label marker missing.'}
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($text.Substring($offset+$marker.Length),[ref]$tokens,[ref]$errors)
    $labels=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'New-CafeLabel'})
    if($errors.Count -or $labels.Count -ne 1){throw 'Exact Settings label helper missing.'}
    $label=$labels[0].Extent.Text;$line='$label=New-Object System.Windows.Forms.Label'
    if([regex]::Matches($label,[regex]::Escape($line)).Count -ne 1){throw 'Settings label allocation differs.'}
    $label=$label.Replace('function New-CafeLabel {','function New-CafeCoreSettingsLabel {').Replace($line,$line+$nl+'    $script:CafeCoreSettingsOwned.Add($label)')
    $template=[IO.File]::ReadAllText((Join-Path $Source 'launcher/managed/CafeCoreLazySettingsTemplate.txt'),$script:ReleaseEncoding).TrimEnd([char]13,[char]10) -replace '\r?\n',$nl
    foreach($key in '@@LABEL@@','@@CONTROLS@@','@@NAMES@@'){if([regex]::Matches($template,[regex]::Escape($key)).Count -ne 1){throw 'Settings template marker missing.'}}
    $replacement=$template.Replace('@@LABEL@@',$label).Replace('@@CONTROLS@@',$controls).Replace('@@NAMES@@',($names -join ','))
    $text=$text.Replace($original,$replacement)
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($text.Substring($offset+$marker.Length),[ref]$tokens,[ref]$errors)
    $bytes=$script:ReleaseEncoding.GetBytes($text)
    if($errors.Count -or $bytes.Length -gt 4MB){throw 'Invalid Core lazy Settings payload.'}
    return ,$bytes
}
# Only managed runtime payloads receive this independent UI transform.
# Preserve the original editor C# block and wheel behavior byte for byte;
# initializing an editor type is not required for dashboard first paint.
function Add-AttestedManagedDeferredEditorHelper {
    param([byte[]]$Bat)
    $text=$script:ReleaseEncoding.GetString($Bat)
    $nl=[string][char]13+[string][char]10
    $marker='# POWERSHELL_GUI'+$nl
    $offset=$text.IndexOf($marker,[StringComparison]::Ordinal)
    if($offset -lt 0){throw 'Managed launcher marker missing.'}
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($text.Substring($offset+$marker.Length),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Unexpected editor source syntax.'}
    $nodes=@($ast.EndBlock.Statements|Where-Object {
        $_ -is [Management.Automation.Language.IfStatementAst] -and
        $_.Extent.Text.StartsWith("if (-not ('CafeEditorScrollComboBox' -as [type])) {",[StringComparison]::Ordinal)
    })
    if($nodes.Count -ne 1 -or $nodes[0].Clauses.Count -ne 1 -or $nodes[0].ElseClause){throw 'Exact editor helper source differs.'}
    $region=$nodes[0].Extent.Text
    $types=@('CafeEditorScrollComboBox','CafeEditorScrollNumericUpDown','CafeEditorScrollTextBox','CafeEditorWheelScroll','CafeProfileEditorWheelMessageFilter')
    foreach($name in $types){if([regex]::Matches($region,[regex]::Escape('class '+$name+' ')).Count -ne 1){throw 'Editor type inventory differs.'}}
    $compile=@($nodes[0].FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ceq 'Add-Type'},$true))
    if($compile.Count -ne 1 -or [regex]::Matches($text,[regex]::Escape($region)).Count -ne 1){throw 'Unexpected editor compiler closure.'}
    $lines=@(
        '# CAFE_ATTESTED_MANAGED_LAZY_EDITOR_V1',
        '$script:CafeDeferredEditorAttempted=$false',
        'function Initialize-CafeDeferredEditorHelper {',
        '$typeNames=@(''CafeEditorScrollComboBox'',''CafeEditorScrollNumericUpDown'',''CafeEditorScrollTextBox'',''CafeEditorWheelScroll'',''CafeProfileEditorWheelMessageFilter'')',
        'if(-not @($typeNames|Where-Object {-not ($_ -as [type])}).Count){return}',
        'if($script:CafeDeferredEditorAttempted){throw ''Profile editor UI helper is unavailable. Restart Cafe to retry.''}',
        '$script:CafeDeferredEditorAttempted=$true',
        '$timing=Start-CafeTimingOperation -Type ''Local'' -Name ''Profile editor UI helper on demand'' -Group Later',
        'try{',
        $region,
        'if(@($typeNames|Where-Object {-not ($_ -as [type])}).Count){throw ''Editor helper types missing.''}',
        'Complete-CafeTimingOperation -Id $timing -Outcome ''Success''',
        '}catch{',
        'Complete-CafeTimingOperation -Id $timing -Outcome ''Failed''',
        'Write-Log (''Profile editor UI helper initialization failed: ''+$_.Exception.Message) ''ERROR''',
        'throw ''Profile editor UI helper is unavailable. Restart Cafe to retry.''',
        '}',
        '}',
        '# END CAFE_ATTESTED_MANAGED_LAZY_EDITOR_V1'
    )
    $text=$text.Replace($region,($lines -join $nl))
    $caller='function Show-ProfileEditor {'+$nl+'    param([Parameter(Mandatory=$true)][string]$ProfileName,[switch]$CaptureOnOpen,[scriptblock]$DashboardObserver)'+$nl+'    if(-not $script:GamingProfiles.Contains($ProfileName)){throw "Unknown profile: $ProfileName"}'
    if([regex]::Matches($text,[regex]::Escape($caller)).Count -ne 1){throw 'Exact editor first-action anchor differs.'}
    $text=$text.Replace($caller,$caller+$nl+'    Initialize-CafeDeferredEditorHelper')
    $offset=$text.IndexOf($marker,[StringComparison]::Ordinal)
    $null=[Management.Automation.Language.Parser]::ParseInput($text.Substring($offset+$marker.Length),[ref]$tokens,[ref]$errors)
    $result=$script:ReleaseEncoding.GetBytes($text)
    if($errors.Count -or $result.Length -gt 4MB){throw 'Invalid generated lazy editor helper.'}
    return ,$result
}

function Add-AttestedHomeStarterSettings {
    param([byte[]]$Bat,[string]$Source)
    $marker='# CAFE_GITHUB_HOME_STARTER_SETTINGS_PAYLOAD'
    $body=$script:ReleaseEncoding.GetString($Bat)
    $lines=$body -split '\r\n'
    if(@($lines | Where-Object {$_ -ceq $marker}).Count -ne 1){throw 'Expected one managed Starter Settings anchor.'}
    $legacy=Join-Path $Source 'home-remote\start-broker-review\Open-CafeHomeStarterPilotSettings.ps1'
    $settings=Join-Path $Source 'home-remote\managed\CafeManagedHomeStarterSettings.ps1'
    $blocks=[Collections.Generic.List[string]]::new()
    foreach($path in @($legacy,$settings)){
        $text=$script:ReleaseEncoding.GetString((Read-BoundedBytes $path 64KB))
        $tokens=$null;$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
        if($errors.Count){throw 'Invalid managed Starter Settings source.'}
        $names=if($path -ceq $legacy){
            @('Get-CafeHomeStarterPilotPackageHash','Initialize-CafeHomeStarterPilotWindowsSecurity',
              'Initialize-CafePilotRemovalNative','Read-CafePilotRemovalFile','Invoke-CafePilotRemovalFiles',
              'Get-CafePilotRemovalStatusText')
        }else{@('Open-HomeStarterSettingsClosure','Enter-CafeManagedStarterMaintenanceAuthority','Invoke-CafeManagedStarterLocalRetirement','Get-CafeManagedStarterMaintenanceProbe','Get-CafeManagedStarterMaintenanceView','Invoke-CafeManagedHomeStarterMaintenance','Show-CafeManagedHomeStarterSettings')}
        foreach($name in $names){
            $match=@($ast.EndBlock.Statements | Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
            if($match.Count -ne 1){throw 'Missing exact managed Starter Settings function.'}
            $blocks.Add(($match[0].Extent.Text -replace '\r?\n',([string][char]13+[string][char]10)))
        }
    }
    $nl=[string][char]13+[string][char]10
    $installed=$body.Replace($marker+$nl,($marker+$nl+($blocks -join ($nl+$nl))+$nl+'# END_CAFE_GITHUB_HOME_STARTER_SETTINGS_PAYLOAD'+$nl))
    $payloadStart=$installed.IndexOf('# POWERSHELL_GUI'+$nl,[StringComparison]::Ordinal)
    if($payloadStart -lt 0){throw 'Missing launcher payload.'}
    $tokens=$null;$errors=$null
    $null=[Management.Automation.Language.Parser]::ParseInput($installed.Substring($payloadStart),[ref]$tokens,[ref]$errors)
    $bytes=$script:ReleaseEncoding.GetBytes($installed)
    if($errors.Count -or $bytes.Length -gt 4MB){throw 'Invalid packaged managed Starter Settings.'}
    return ,$bytes
}

function Assert-JsonFields {
    param($Object, [string[]]$Names)
    if ($null -eq $Object -or $Object -isnot [pscustomobject]) { throw 'Expected a JSON object.' }
    $properties = @($Object.PSObject.Properties.Name)
    if ($properties.Count -ne $Names.Count) { throw 'Unexpected manifest fields.' }
    foreach ($name in $Names) { if ($properties -cnotcontains $name) { throw 'Unexpected manifest fields.' } }
}

function Test-ReleaseInteger {
    param($Value)
    return ($Value -is [int] -or $Value -is [long])
}

function Verify-Release {
    param([string]$Directory, [Security.Cryptography.RSA]$PublicKey, [string]$Tag)
    $manifestBytes = Read-BoundedBytes (Join-Path $Directory ($script:ReleaseStem + '.manifest.json')) $script:MaxManifestBytes
    $signature = Read-BoundedBytes (Join-Path $Directory ($script:ReleaseStem + '.manifest.sig')) 512
    if ($signature.Length -ne ($PublicKey.KeySize / 8) -or -not $PublicKey.VerifyData($manifestBytes, $signature,
        [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)) {
        throw 'Manifest signature rejected.'
    }
    $manifest = $script:ReleaseEncoding.GetString($manifestBytes) | ConvertFrom-Json
    Assert-JsonFields $manifest $script:ManifestFields
    if (-not (Test-ReleaseInteger $manifest.schema) -or $manifest.schema -ne $script:ReleaseSchema -or
        ($CoreOnly -and ($manifest.distribution -isnot [string] -or $manifest.distribution -cne 'InternetCafe')) -or
        $manifest.version -isnot [string] -or $manifest.version -cnotmatch '^[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.(?:0|[1-9][0-9]{0,8})$' -or
        $manifest.packageSha256 -isnot [string] -or $manifest.packageSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        -not (Test-ReleaseInteger $manifest.packageBytes) -or
        $manifest.packageBytes -lt 1 -or $manifest.packageBytes -gt $script:MaxZipBytes -or
        $manifest.files -isnot [array] -or $manifest.files.Count -ne $script:ReleaseNames.Count) {
        throw 'Invalid manifest metadata.'
    }
    if ($Tag -and $Tag -cne (($script:ReleaseStem + '-v') + $manifest.version)) { throw 'Release tag does not match the signed launcher version.' }
    $zip = Read-BoundedBytes (Join-Path $Directory ($script:ReleaseStem + '.zip')) $script:MaxZipBytes
    if ($zip.Length -ne $manifest.packageBytes -or (Get-BytesHash $zip) -cne $manifest.packageSha256) { throw 'Package integrity check failed.' }
    $entries = @{}
    foreach ($item in $manifest.files) {
        Assert-JsonFields $item @('name','sha256','bytes')
        if ($item.name -isnot [string] -or $script:ReleaseNames -cnotcontains $item.name -or
            $entries.ContainsKey($item.name) -or
            $item.sha256 -isnot [string] -or $item.sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
            -not (Test-ReleaseInteger $item.bytes) -or $item.bytes -lt 1 -or $item.bytes -gt $script:MaxFileBytes) {
            throw 'Invalid manifest payload file.'
        }
        $entries.Add($item.name, $item)
    }

    $payload = @{}
    $memory = New-Object IO.MemoryStream(,$zip)
    $archive = $null
    try {
        $archive = New-Object IO.Compression.ZipArchive($memory, [IO.Compression.ZipArchiveMode]::Read)
        if ($archive.Entries.Count -ne $script:ReleaseNames.Count) { throw 'Unexpected archive entry count.' }
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName
            if ($script:ReleaseNames -cnotcontains $name -or $payload.ContainsKey($name)) { throw 'Unexpected archive entry.' }
            $item = $entries[$name]
            if ($entry.Length -ne $item.bytes) { throw 'Archive file length does not match manifest.' }
            # Verify bytes without extracting. This also rejects truncated/overstated compressed streams.
            $stream = $entry.Open()
            try {
                [byte[]]$buffer = New-Object byte[] ([int]$item.bytes)
                $offset = 0
                while ($offset -lt $buffer.Length) {
                    $read = $stream.Read($buffer, $offset, $buffer.Length - $offset)
                    if ($read -eq 0) { throw 'Truncated archive entry.' }
                    $offset += $read
                }
                if ($stream.ReadByte() -ne -1 -or (Get-BytesHash $buffer) -cne $item.sha256) { throw 'Archive file integrity check failed.' }
                $payload.Add($name, $buffer)
            } finally { $stream.Dispose() }
        }
    } finally {
        if ($null -ne $archive) { $archive.Dispose() }
        $memory.Dispose()
    }
    if ((Read-LauncherIdentity $payload['cafe.bat'] $payload['HomeRemote.ps1']) -cne $manifest.version) {
        throw 'Launcher version does not match signed manifest.'
    }
    return $manifest
}

$attestation = $PSCmdlet.ParameterSetName -eq 'Attestation'
if($attestation -and -not $PrepareAttestation){throw 'Attestation preparation requires explicit consent.'}
if($CorePackageVersion -and (-not $CoreOnly -or $HomePackageVersion)){
    throw 'A separate Core version requires an attested Core-only build, without a Home package version.'
}
$publicKey = if(-not $attestation){Open-ReleaseKey $PublicKeyPath $false}

try {
    if ($PSCmdlet.ParameterSetName -eq 'Verify') {
        Verify-Release ($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReleaseDirectory)) $publicKey $ExpectedTag
        return
    }

    $source = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SourceDirectory)
    $output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory).TrimEnd([char[]]@('\','/'))
    $parent = [IO.Path]::GetDirectoryName($output)
    if (-not $parent -or -not [IO.Directory]::Exists($parent) -or (Test-Path -LiteralPath $output)) {
        throw 'Choose a new output directory with an existing parent.'
    }
    $payload = @{
        'cafe.bat'       = Read-BoundedBytes (Join-Path $source 'cafe.bat') $script:MaxFileBytes
    }
    if (-not $CoreOnly) { $payload['HomeRemote.ps1'] = Read-BoundedBytes (Join-Path $source 'home-remote\HomeRemote.ps1') $script:MaxFileBytes }
    $version = Read-LauncherIdentity $payload['cafe.bat'] $payload['HomeRemote.ps1']
    if($HomePackageVersion){
        if($CoreOnly -or -not $PrepareAttestation){throw 'A separate version is only for an attested Home package.'}
        if([version]$HomePackageVersion -le [version]$version){throw 'An independent Home package version must be newer than the source launcher.'}
        # Change only the exact validated version marker in the in-memory
        # Home artifact. The source checkout and regular Cafe stay unchanged.
        $body=$script:ReleaseEncoding.GetString($payload['cafe.bat'])
        $rx=[regex]('(?m)^# CAFE_RELEASE='+[regex]::Escape($version)+'(?=\r$)')
        if($rx.Matches($body).Count -ne 1){throw 'Expected one source launcher version marker.'}
        $payload['cafe.bat']=$script:ReleaseEncoding.GetBytes($rx.Replace($body,('# CAFE_RELEASE='+$HomePackageVersion)))
        $version=Read-LauncherIdentity $payload['cafe.bat'] $payload['HomeRemote.ps1']
        if($version -cne $HomePackageVersion){throw 'The Home package did not get the intended version.'}
    }
    if($CorePackageVersion){
        if([version]$CorePackageVersion -le [version]$version){throw 'An independent Core package version must be newer than the source launcher.'}
        # Preserve the ordinary portable file and every non-version payload byte.
        $body=$script:ReleaseEncoding.GetString($payload['cafe.bat'])
        $rx=[regex]('(?m)^# CAFE_RELEASE='+[regex]::Escape($version)+'(?=\r$)')
        if($rx.Matches($body).Count -ne 1){throw 'Expected one source launcher version marker.'}
        $payload['cafe.bat']=$script:ReleaseEncoding.GetBytes($rx.Replace($body,('# CAFE_RELEASE='+$CorePackageVersion)))
        $version=Read-LauncherIdentity $payload['cafe.bat'] $null
        if($version -cne $CorePackageVersion){throw 'The Core package did not get the intended version.'}
    }
    if($attestation){
        $payload['cafe.bat']=Add-AttestedManagedFcSplash $payload['cafe.bat'] $source
        $payload['cafe.bat']=Add-AttestedStartupProfileWorker $payload['cafe.bat'] $source -CoreStageProbe:$CoreOnly
        $payload['cafe.bat']=Add-AttestedManagedDeferredNativeHelpers $payload['cafe.bat']
        $payload['cafe.bat']=Add-AttestedManagedDeferredEditorHelper $payload['cafe.bat']
        $payload['cafe.bat']=Add-AttestedCoreLazyToolsTab $payload['cafe.bat'] $source -Family $(if($CoreOnly){'Core'}else{'Home'})
        if($CoreOnly){$payload['cafe.bat']=Add-AttestedCoreLazySettingsTab $payload['cafe.bat'] $source}
        $null=Read-LauncherIdentity $payload['cafe.bat'] $payload['HomeRemote.ps1']
    }
    if($attestation -and -not $CoreOnly){
        $payload['cafe.bat']=Add-AttestedHomeStarterSettings $payload['cafe.bat'] $source
        $null=Read-LauncherIdentity $payload['cafe.bat'] $payload['HomeRemote.ps1']
    }
    if($PSCmdlet.ParameterSetName -eq 'Prepare' -and -not $PrepareDetached){throw 'Detached output requires explicit preparation.'}
    $signingKey = $null
    $stage = Join-Path $parent ('.cafe-release-' + [Guid]::NewGuid().ToString('N'))
    $created = $false
    try {
        if(-not $PrepareDetached -and -not $attestation){
            $signingKey = Open-ReleaseKey $SigningKeyPath $true
            if($signingKey.ToXmlString($false) -cne $publicKey.ToXmlString($false)){throw 'Signing key does not match the expected public key.'}
        }
        [void][IO.Directory]::CreateDirectory($stage)
        $created = $true
        $archivePath = Join-Path $stage ($script:ReleaseStem + '.zip')
        $zipStream = [IO.File]::Open($archivePath, [IO.FileMode]::CreateNew)
        $archive = $null
        $files = @()
        try {
            $archive = New-Object IO.Compression.ZipArchive($zipStream, [IO.Compression.ZipArchiveMode]::Create)
            foreach ($name in $script:ReleaseNames) {
                $bytes = $payload[$name]
                $entry = $archive.CreateEntry($name, [IO.Compression.CompressionLevel]::Optimal)
                $entry.LastWriteTime = [DateTimeOffset]::Parse('1980-01-01T00:00:00+00:00')
                $file = $entry.Open()
                try { $file.Write($bytes, 0, $bytes.Length) } finally { $file.Dispose() }
                $files += [ordered]@{ name = $name; sha256 = Get-BytesHash $bytes; bytes = $bytes.Length }
            }
        } finally {
            if ($null -ne $archive) { $archive.Dispose() }
            $zipStream.Dispose()
        }
        $zip = Read-BoundedBytes $archivePath $script:MaxZipBytes
        $record = [ordered]@{
            schema = $script:ReleaseSchema
            version = $version
            packageSha256 = Get-BytesHash $zip
            packageBytes = $zip.Length
            files = $files
        }
        if ($CoreOnly) { $record['distribution']='InternetCafe' }
        $manifestBytes = $script:ReleaseEncoding.GetBytes(($record | ConvertTo-Json -Depth 4 -Compress) + [char]10)
        [IO.File]::WriteAllBytes((Join-Path $stage ($script:ReleaseStem + '.manifest.json')), $manifestBytes)
        if($PrepareDetached -or $attestation){
            [IO.Directory]::Move($stage,$output)
            $created=$false
            if($attestation){
                $family=if($CoreOnly){'core'}else{'home'}
                return [pscustomobject]@{Status='NeedsGitHubAttestation';Version=$version;ManifestSha256=(Get-BytesHash $manifestBytes);Tag=('cafe-github-'+$family+'-v'+$version)}
            }
            return [pscustomobject]@{Status='UnsignedNeedsSignature';Version=$version;ManifestSha256=(Get-BytesHash $manifestBytes);Tag=($script:ReleaseStem+'-v'+$version)}
        }
        $signature = $signingKey.SignData($manifestBytes, [Security.Cryptography.HashAlgorithmName]::SHA256,
            [Security.Cryptography.RSASignaturePadding]::Pkcs1)
        [IO.File]::WriteAllBytes((Join-Path $stage ($script:ReleaseStem + '.manifest.sig')), $signature)
        $verified = Verify-Release $stage $publicKey (($script:ReleaseStem + '-v') + $version)
        [IO.Directory]::Move($stage, $output)
        $created = $false
        $verified
    } finally {
        if($null -ne $signingKey){$signingKey.Dispose()}
        if ($created) {
            foreach ($name in @(($script:ReleaseStem + '.manifest.json'),($script:ReleaseStem + '.manifest.sig'),($script:ReleaseStem + '.zip'))) {
                [IO.File]::Delete((Join-Path $stage $name))
            }
            [IO.Directory]::Delete($stage)
        }
    }
} finally { if($publicKey){$publicKey.Dispose()} }
