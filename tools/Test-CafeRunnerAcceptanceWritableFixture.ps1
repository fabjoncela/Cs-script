#Requires -Version 5.1
# Native disposable registry fixture only. Never touch actual protocol keys.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=Join-Path $PSScriptRoot 'Test-WebRunnerPublished18AcceptanceReview.ps1'
$tokens=$null;$errors=$null;$ast=[System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw 'Acceptance native parse refused.'}
$fn=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Set-CafeRunnerAcceptanceFixtureValue'},$true))
if($fn.Count -ne 1){throw 'Exact writable helper missing.'}
. ([scriptblock]::Create($fn[0].Extent.Text))
$id='CafeRunnerAcceptanceFixture-'+[guid]::NewGuid().ToString('N')
$relative='Software\'+$id
$provider='HKCU:\'+$relative
$base=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser,[Microsoft.Win32.RegistryView]::Registry64)
$owned=$null;$oldHandle=$null;$child=$null;$created=$false
try{
    $collision=$base.OpenSubKey($relative)
    if($collision){$collision.Dispose();throw 'Unique fixture path collision.'}
    $owned=$base.CreateSubKey($relative);$created=$true
    $child=$owned.CreateSubKey('shell\open\command')
    $child.SetValue('','old',[Microsoft.Win32.RegistryValueKind]::String)
    $child.Dispose();$child=$null
    # Actual old fixture bug: registry provider Get-Item returns a read-only key.
    $oldHandle=Get-Item -LiteralPath ($provider+'\shell\open\command')
    $refused=$false
    try{$oldHandle.SetValue('','new',[Microsoft.Win32.RegistryValueKind]::String)}
    catch [System.Management.Automation.MethodInvocationException]{
        if($_.Exception.InnerException -isnot [UnauthorizedAccessException]){throw}
        $refused=$true
    }finally{$oldHandle.Dispose();$oldHandle=$null}
    if(-not $refused){throw 'Expected native WinPS read-only provider refusal not reproduced.'}
    Set-CafeRunnerAcceptanceFixtureValue $owned Command 'old' 'new'
    Set-CafeRunnerAcceptanceFixtureValue $owned Command 'new' 'foreign'
    Set-CafeRunnerAcceptanceFixtureValue $owned Command 'foreign' 'prior'
    Set-CafeRunnerAcceptanceFixtureValue $owned ForeignMetadata $null 'retain'
    $child=$owned.OpenSubKey('shell\open\command')
    if($child.GetValue('') -cne 'prior' -or $owned.GetValue('ForeignFixtureValue') -cne 'retain'){throw 'Native fixture values differ.'}
    $refused=$false
    try{Set-CafeRunnerAcceptanceFixtureValue $owned Command 'wrong' 'bad'}catch{$refused=$true}
    if(-not $refused -or $child.GetValue('') -cne 'prior'){throw 'Unexpected prior value not refused.'}
    $refused=$false
    try{Set-CafeRunnerAcceptanceFixtureValue $owned ForeignMetadata $null 'bad'}catch{$refused=$true}
    if(-not $refused -or $owned.GetValue('ForeignFixtureValue') -cne 'retain'){throw 'Occupied metadata not preserved.'}
}finally{
    foreach($k in @($child,$oldHandle,$owned)){if($k){$k.Dispose()}}
    try{
        if($created){
            if($relative -cnotmatch '\ASoftware\\CafeRunnerAcceptanceFixture-[a-f0-9]{32}\z'){throw 'Fixture cleanup path refused.'}
            $base.DeleteSubKeyTree($relative,$false)
            $verify=$base.OpenSubKey($relative)
            if($verify){$verify.Dispose();throw 'Native scratch cleanup failed.'}
        }
    }finally{$base.Dispose()}
}
'PASS: real WinPS read-only provider refusal reproduced; exact writable synthetic handle transitions, refusal/readback, cleanup.'
