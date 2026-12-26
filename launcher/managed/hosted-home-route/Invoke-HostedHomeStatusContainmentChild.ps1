#Requires -Version 5.1
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,[Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$FixtureSha256)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
try{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.User.Value -cne $ExpectedSid -or $self.SessionId -eq 0 -or -not [Environment]::UserInteractive -or $id.IsSystem -or
            ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Not disposable standard owner.'}
    }finally{$self.Dispose();$id.Dispose()}
    foreach($key in @([Environment]::GetEnvironmentVariables().Keys)){
        if($key -match '\A(?:GH_TOKEN|GITHUB_TOKEN|ACTIONS_RUNTIME_TOKEN|ACTIONS_ID_TOKEN_REQUEST_TOKEN|CAFE_.*)\z'){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
    }
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if($local -cnotmatch '(?i)\\CafeHStatus[a-f0-9]{8}\\AppData\\Local\z' -or $PSScriptRoot -cnotmatch '(?i)\\CafeHomeHostedStatus-[a-f0-9]{32}\z' -or
        [IO.Path]::GetDirectoryName($PSScriptRoot) -ine [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)){throw 'Wrong disposable scope.'}
    # Clean standard-user temp path; no inherited supervisor profile or live files.
    $tmp=Join-Path $local 'Temp'
    $null=[IO.Directory]::CreateDirectory($tmp)
    if(([IO.File]::GetAttributes($tmp)-band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Unexpected redirected temp.'}
    $env:TEMP=$tmp;$env:TMP=$tmp;$env:LOCALAPPDATA=$local
    $env:USERPROFILE=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    $env:APPDATA=[Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData)
    $native=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0'
    $env:PSModulePath=(Join-Path $native 'Modules')+';'+(Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules')
    $fixture=Join-Path $PSScriptRoot 'source\home-remote\managed\native\Test-CafeManagedUpdateHostStatusFixture.ps1'
    $exe=Join-Path $PSScriptRoot 'inert\CafeManagedUpdateHost.Fixture.exe'
    $writable=$false;$writeProbe=$null
    try{$writeProbe=[IO.FileStream]::new($exe,'Open','Write','ReadWrite');$writable=$true}catch [UnauthorizedAccessException]{}finally{if($writeProbe){$writeProbe.Dispose()}}
    if($writable){throw 'Disposable user could write sealed inert fixture.'}
    $rows=@(& $fixture -FixtureExe $exe -FixtureSha256 $FixtureSha256)
    $expected=@(
        'PASS: inert native status pipe, child stderr refusal and exact closed positive/negative receipt grammar.',
        'PASS: inert native process tree exits on normal completion and exact wrapper termination; child and grandchild both confirmed gone.',
        'PASS: inert nested native process tree exits on normal completion and exact wrapper termination.'
    )
    foreach($line in $expected){if($line -cnotin $rows){throw 'Native containment fixture receipt missing.'}}
    Write-Output 'PASS: native status fixture and descendant containment completed in disposable standard user.'
}catch{
    $type=$_.Exception.GetType().Name
    # Enumerated, non-secret reason labels only. No arbitrary exception text.
    $message=$_.Exception.Message
    if($message -cmatch '\ANativeStatusFailure (0|65|66|70|75|Timeout|Other) (Closed|Empty|Oversize|Other) (Empty|ReadDeadline(?:NoBytes|SomeBytes)(?:Exited|Running)(?:Absent|Entered|Written)?|(?:ReadDeadline|ChildExit|ExitDeadline|ChildStderrOrDeadline|ReceiptInvalid|CaptureException)(?:Absent|Entered|Written)?|Oversize|Other) (Restricted|AllSigned|RemoteSigned|Unrestricted|Bypass|Undefined|Default|Other)\z'){
        Write-Output ('FAIL: '+$message+'.')
        # The original cold native invocation has failed, and this remains
        # an unconditional failed test. A second inert fresh native wrapper
        # only distinguishes a warmed account from the first caller.
        try{
            $diagnostic=@(& $fixture -FixtureExe $exe -FixtureSha256 $FixtureSha256)
            if($diagnostic -cnotcontains 'PASS: inert native status pipe, child stderr refusal and exact closed positive/negative receipt grammar.'){throw 'Diagnostic receipt missing.'}
            Write-Output 'FAIL: second native wrapper diagnostic passed, cold invocation failed.'
        }catch{
            $second=$_.Exception.Message
            if($second -cmatch '\ANativeStatusFailure (0|65|66|70|75|Timeout|Other) (Closed|Empty|Oversize|Other) (Empty|ReadDeadline(?:NoBytes|SomeBytes)(?:Exited|Running)(?:Absent|Entered|Written)?|(?:ReadDeadline|ChildExit|ExitDeadline|ChildStderrOrDeadline|ReceiptInvalid|CaptureException)(?:Absent|Entered|Written)?|Oversize|Other) (Restricted|AllSigned|RemoteSigned|Unrestricted|Bypass|Undefined|Default|Other)\z'){
                Write-Output ('FAIL: second native wrapper '+$second+'.')
            }else{Write-Output 'FAIL: second native wrapper diagnostic unavailable.'}
        }
    }
    $reason=switch -Exact ($_.Exception.Message){
        'Native Home controller compilation failed.' {'CompilerFailed'}
        'The fixed x64 Windows .NET Framework compiler is unavailable.' {'CompilerUnavailable'}
        'The fixed inert Home controller fixture entry is missing.' {'FixtureEntryMissing'}
        'Controller source bundle exceeds the fixed input limits.' {'BundleBounds'}
        'Use a new output directory with an existing parent.' {'OutputScope'}
        'Native containment fixture receipt missing.' {'ReceiptMissing'}
        default {'Other'}
    }
    Write-Output ('FAIL: native fixture reason '+$reason+'.')
    $line=[int]$_.InvocationInfo.ScriptLineNumber
    if($type -cmatch '\A[A-Za-z0-9]{1,80}\z' -and $line -gt 0){Write-Output ('FAIL: native fixture '+$type+' line '+$line+'.')}
    else{Write-Output 'FAIL: disposable status fixture did not complete.'}
    exit 1
}
