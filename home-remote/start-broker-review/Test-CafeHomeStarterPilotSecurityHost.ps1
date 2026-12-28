#Requires -Version 5.1
# Exercises the exact pilot-only helper from a fresh hidden PS5.1 process with dummy
# CurrentUser DPAPI data. Does not run Cafe, Agent, Settings UI or any network.
param([ValidateSet('Parent','Missing','Canonical','Shadow')][string]$Mode='Parent',
      [ValidatePattern('\A[a-f0-9]{32}\z')][string]$FixtureId)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Assert-True([bool]$Value,[string]$Message){if(-not $Value){throw $Message}}

$name='Initialize-CafeHomeStarterPilotWindowsSecurity'
$hostPath=[IO.Path]::Combine($PSScriptRoot,'Open-CafeHomeStarterPilotSettings.ps1')
$batPath=[IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot,'..\..\cafe.bat'))
Assert-True (-not [IO.File]::ReadAllText($batPath).Contains($name)) 'Stock BAT must not use the pilot prerequisite.'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($hostPath,[ref]$tokens,[ref]$errors)
Assert-True ($errors.Count -eq 0) 'The isolated Settings host does not parse.'
$initializer=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
$pilot=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Open-CafeHomeStarterPilotControl'},$true))
$calls=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst] -and $n.GetCommandName() -ceq $name},$true))
Assert-True ($initializer.Count -eq 1 -and $pilot.Count -eq 1 -and $calls.Count -eq 1) 'Security dependency is not exclusive to the pilot Settings path.'
$verify=$pilot[0].Extent.Text.IndexOf('if($actual -cne $PackageHash)',[StringComparison]::Ordinal)
$init=$pilot[0].Extent.Text.IndexOf("if(-not ($name))",[StringComparison]::Ordinal)
$offer=$pilot[0].Extent.Text.IndexOf('$offer=Get-HomeStarterSettingsOffer',[StringComparison]::Ordinal)
Assert-True ($verify -ge 0 -and $init -gt $verify -and $offer -gt $init -and
    $pilot[0].Extent.Text.Contains("if(-not ($name)){return 'Unavailable'}")) 'The signed pilot check and fail-closed import must both precede its Settings offer.'

$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
if($Mode -ne 'Parent'){
    Assert-True ($FixtureId -cmatch '\A[a-f0-9]{32}\z') 'A generated fixture ID is required for the child.'
    $fixture=[IO.Path]::Combine($temp,('CafeStarterSecurityHost-'+$FixtureId))
    $protectedFile=[IO.Path]::Combine($fixture,'fixture.dpapi')
    $resultFile=[IO.Path]::Combine($fixture,($Mode+'.txt'))
    Assert-True (([IO.File]::GetAttributes($fixture) -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
        ([IO.File]::GetAttributes($protectedFile) -band [IO.FileAttributes]::ReparsePoint) -eq 0 -and
        [IO.FileInfo]::new($protectedFile).Length -lt 16384) 'Unexpected disposable child fixture.'
    # Don't let an ambient module cache or autoload make the old path pass.
    $PSModuleAutoLoadingPreference='None'
    Assert-True (-not (Microsoft.PowerShell.Core\Get-Module Microsoft.PowerShell.Security)) 'Fresh hidden child already loaded the Security module.'
    . ([scriptblock]::Create($initializer[0].Extent.Text))
    $nested=Microsoft.PowerShell.Core\New-Module -ScriptBlock {
        function Test-NestedFixtureDpapi([string]$Value){
            $secure=ConvertTo-SecureString -String $Value -ErrorAction Stop
            try{
                $secure.MakeReadOnly()
                return ($secure -is [Security.SecureString] -and $secure.Length -eq 43 -and $secure.IsReadOnly())
            }finally{$secure.Dispose()}
        }
    }
    if($Mode -ceq 'Shadow'){
        function script:ConvertTo-SecureString {throw 'The shadow fixture must never run.'}
        Assert-True (-not (Initialize-CafeHomeStarterPilotWindowsSecurity)) 'A same-name function shadowed the trusted cmdlet.'
        [IO.File]::WriteAllText($resultFile,'ShadowRefused')
        return
    }
    if($Mode -ceq 'Canonical'){
        Assert-True (Initialize-CafeHomeStarterPilotWindowsSecurity) 'Canonical Security manifest did not load.'
    }
    $status='SecureString43ReadOnly'
    try{
        $ok=& $nested {param($p) Test-NestedFixtureDpapi $p} ([IO.File]::ReadAllText($protectedFile))
        Assert-True $ok 'Nested fixture did not return the expected SecureString metadata.'
    }catch [Management.Automation.CommandNotFoundException]{
        $status='CmdletUnavailable'
    }
    [IO.File]::WriteAllText($resultFile,$status)
    return
}

$id=[guid]::NewGuid().ToString('N')
$fixture=[IO.Path]::Combine($temp,('CafeStarterSecurityHost-'+$id))
$null=[IO.Directory]::CreateDirectory($fixture)
$values=[ordered]@{Missing='CmdletUnavailable';Canonical='SecureString43ReadOnly';Shadow='ShadowRefused'}
try{
    $synthetic=ConvertTo-SecureString -String ('Z'*43) -AsPlainText -Force
    try{[IO.File]::WriteAllText([IO.Path]::Combine($fixture,'fixture.dpapi'),(ConvertFrom-SecureString -SecureString $synthetic))}
    finally{$synthetic.Dispose()}
    $exe=[IO.Path]::Combine([Environment]::SystemDirectory,'WindowsPowerShell\v1.0\powershell.exe')
    foreach($child in $values.Keys){
        $arguments=@('-NoLogo','-NoProfile','-STA','-WindowStyle','Hidden','-File',('"'+$PSCommandPath+'"'),'-Mode',$child,'-FixtureId',$id)
        $process=Start-Process -FilePath $exe -ArgumentList $arguments -WindowStyle Hidden -PassThru
        try{
            if(-not $process.WaitForExit(30000)){
                if(-not $process.HasExited){$process.Kill();$null=$process.WaitForExit(5000)}
                throw 'A fresh hidden fixture child did not finish.'
            }
            Assert-True ($process.ExitCode -eq 0) ('Hidden fixture child failed: '+$child)
        }finally{$process.Dispose()}
        Assert-True ([IO.File]::ReadAllText([IO.Path]::Combine($fixture,($child+'.txt'))) -ceq $values[$child]) ('Unexpected hidden fixture result: '+$child)
    }
    'PASS: fresh hidden PS5.1 reproduced missing cmdlet, verified canonical import inside nested DPAPI scope, and refused a shadow command.'
}finally{
    if([IO.Path]::GetDirectoryName($fixture) -ieq $temp -and [IO.Directory]::Exists($fixture) -and
       ([IO.File]::GetAttributes($fixture) -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        foreach($item in @('fixture.dpapi','Missing.txt','Canonical.txt','Shadow.txt')){
            [IO.File]::Delete([IO.Path]::Combine($fixture,$item))
        }
        [IO.Directory]::Delete($fixture,$false)
    }
}
