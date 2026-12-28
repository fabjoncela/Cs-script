#Requires -Version 5.1
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid,
      [Parameter(Mandatory)][ValidatePattern('\Acafe-hosted-fixture-[a-f0-9]{32}\.invalid\.ts\.net\z')][string]$FixtureHost)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$phase='identity';$cert=$null;$rootCert=$null;$listener=$null;$scratch=$null
try{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
    try{
        if($id.User.Value -cne $ExpectedSid -or $self.SessionId -eq 0 -or -not [Environment]::UserInteractive -or $id.IsSystem -or
          ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Not disposable owner.'}
    }finally{$id.Dispose();$self.Dispose()}
    foreach($key in @([Environment]::GetEnvironmentVariables().Keys)){if($key -match '\A(?:GH_TOKEN|GITHUB_TOKEN|ACTIONS_RUNTIME_TOKEN|ACTIONS_ID_TOKEN_REQUEST_TOKEN|CAFE_.*)\z'){[Environment]::SetEnvironmentVariable($key,$null,'Process')}}
    $local=[Environment]::GetFolderPath('LocalApplicationData')
    if($local -cnotmatch '(?i)\\CafeHTls[a-f0-9]{8}\\AppData\\Local\z' -or $PSScriptRoot -cnotmatch '(?i)\\CafeHomeHostedTls-[a-f0-9]{32}\z' -or
       [IO.Path]::GetDirectoryName($PSScriptRoot) -ine [Environment]::GetFolderPath('CommonApplicationData')){throw 'Wrong disposable scope.'}
    $scratch=Join-Path $local 'CafeTlsFixture'
    if(Test-Path -LiteralPath $scratch){throw 'Unexpected output.'}
    $null=[IO.Directory]::CreateDirectory($scratch)
    $phase='child local-only DNS'
    $addresses=@([Net.Dns]::GetHostAddresses($FixtureHost))
    if(-not $addresses.Count -or @($addresses|Where-Object {$_.ToString() -cne '127.0.0.1'}).Count){throw 'Fixture not loopback.'}
    Write-Host 'PHASE: child loopback DNS accepted'
    $phase='ephemeral current-user certificate generation'
    # Ephemeral certificate only in disposable account. No system trust edits.
    $cert=New-SelfSignedCertificate -DnsName $FixtureHost -CertStoreLocation 'Cert:\CurrentUser\My' -KeyUsage DigitalSignature,KeyEncipherment -Type SSLServerAuthentication -NotAfter ([DateTime]::Now.AddHours(1))
    Write-Host 'PHASE: ephemeral certificate generated'
    $phase='ephemeral public certificate export'
    $public=Join-Path $scratch 'fixture-public.cer'
    $null=Export-Certificate -Cert $cert -FilePath $public
    Write-Host 'PHASE: ephemeral public certificate exported'
    $phase='current-user root trust import'
    $rootCert=Import-Certificate -FilePath $public -CertStoreLocation 'Cert:\CurrentUser\Root'
    if($rootCert.Thumbprint -cne $cert.Thumbprint){throw 'Fixture certificate mismatch.'}
    Write-Host 'PHASE: current-user fixture trust imported'
    $phase='new isolated DPAPI token'
    $random=[Security.Cryptography.RandomNumberGenerator]::Create()
    try{$bytes=[byte[]]::new(32);$random.GetBytes($bytes);$token=[Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+','-').Replace('/','_')}finally{$random.Dispose()}
    $secure=ConvertFrom-SecureString (ConvertTo-SecureString $token -AsPlainText -Force)
    # Never use a real Device.json or installed Cafe profile.
    $credential=[Management.Automation.PSCredential]::new('CafeHostedFixture',(ConvertTo-SecureString $secure))
    if($credential.GetNetworkCredential().Password -cne $token){throw 'DPAPI roundtrip rejected.'}
    $phase='verified fixed request functions'
    $source=Join-Path $PSScriptRoot 'HomeRemote.ps1'
    $e=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$e)
    if($e.Count){throw 'Reviewed source parse failed.'}
    foreach($name in @('Test-Origin','Call-Home')){
        $matches=@($ast.FindAll({param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -ceq $name},$false))
        if($matches.Count -ne 1){throw 'Expected fixed source function missing.'}
        $text=$matches[0].Extent.Text
        if($name -ceq 'Call-Home' -and (-not $text.Contains('-MaximumRedirection 0') -or
            -not $text.Contains('-Uri ($Origin+$Route)') -or $text -match 'SkipCertificateCheck|ServerCertificateValidationCallback')){throw 'Reviewed call transport contract changed.'}
        . ([scriptblock]::Create($text))
    }
    $agentPollIdentity=@{}
    Add-Type -Path (Join-Path $PSScriptRoot 'NoJobTlsFixture.cs')
    $listener=[CafeHostedFixture.NoJobTlsFixture]::new($FixtureHost,$token,$cert)
    $origin='https://'+$FixtureHost+':'+$listener.Port
    $proxy=[Net.WebRequest]::DefaultWebProxy
    if($proxy -and $proxy.GetProxy([uri]$origin).AbsoluteUri -cne ([uri]$origin).AbsoluteUri){throw 'Fixture proxy not direct.'}
    if(-not (Test-Origin $origin)){throw 'Actual origin guard refused.'}
    $phase='actual TLS no-job authenticated poll'
    $answer=Call-Home $origin $token '/device/v2/poll' @{ready=$false;allowed=@()}
    if(-not $answer -or -not $answer.PSObject.Properties['job'] -or $null -ne $answer.job -or $listener.Accepted -ne 1){throw 'Actual no-job poll unconfirmed.'}
    $phase='refuse wrong synthetic token'
    $bad=if($token[0] -ceq 'a'){'b'+$token.Substring(1)}else{'a'+$token.Substring(1)}
    $denied=$false
    try{$null=Call-Home $origin $bad '/device/v2/poll' @{ready=$false;allowed=@()}}catch{$denied=$_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 403}
    if(-not $denied -or $listener.Accepted -ne 1 -or $listener.Rejected -lt 1){throw 'Wrong token not refused.'}
    Write-Host 'PASS: actual TLS hostname validation and synthetic DPAPI authenticated no-job poll. Wrong token refused.'
}catch{
    $reason='UnhandledFixtureError'
    switch -Exact ($_.Exception.Message){
        'Fixture not loopback.' {$reason='DnsNotLoopback'}
        'Fixture certificate mismatch.' {$reason='CertificateMismatch'}
        'DPAPI roundtrip rejected.' {$reason='DpapiRejected'}
        'Fixture proxy not direct.' {$reason='ProxyNotDirect'}
        'Actual no-job poll unconfirmed.' {$reason='NoJobNotConfirmed'}
        'Wrong token not refused.' {$reason='TokenRefusalMissing'}
    }
    if($_.Exception.HResult -eq -2147024891){$reason='AccessDenied'}
    elseif($_.Exception.HResult -eq -2147024774){$reason='InvalidParameter'}
    elseif($_.Exception -is [Net.Sockets.SocketException]){$reason='SocketFailure'}
    elseif($_.Exception -is [Net.WebException]){$reason='WebTransportFailure'}
    Write-Host ('FAIL: '+$phase+' ('+$reason+')');exit 1
}
finally{
    if($listener){$listener.Dispose()}
    if($rootCert -and $cert -and $rootCert.Thumbprint -ceq $cert.Thumbprint){Remove-Item -LiteralPath ('Cert:\CurrentUser\Root\'+$rootCert.Thumbprint) -Force}
    if($cert){Remove-Item -LiteralPath ('Cert:\CurrentUser\My\'+$cert.Thumbprint) -DeleteKey -Force}
}
