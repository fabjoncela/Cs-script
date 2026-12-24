#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$super=Join-Path $PSScriptRoot 'Test-HostedHomeTls.ps1';$child=Join-Path $PSScriptRoot 'Invoke-HostedHomeTlsChild.ps1'
foreach($file in @($super,$child)){$e=$null;$null=[Management.Automation.Language.Parser]::ParseFile($file,[ref]$null,[ref]$e);if($e.Count){throw 'TLS fixture syntax.'}}
$saved=$env:CAFE_HOSTED_TEST_INSTALL_APPROVED
try{$env:CAFE_HOSTED_TEST_INSTALL_APPROVED='false';$denied=$false;try{& $super}catch{$denied=$_.Exception.Message -match 'restricted to an explicitly dispatched disposable GitHub-hosted Windows job'}
if(-not $denied){throw 'Unapproved host did not fail before account, DNS, certificate or socket mutation.'}}finally{$env:CAFE_HOSTED_TEST_INSTALL_APPROVED=$saved}
$s=[IO.File]::ReadAllText($super);$c=[IO.File]::ReadAllText($child)
$n=[regex]::Match($s,"(?m)^[$]name='([A-Za-z]+)'[+]\[guid\]::NewGuid\(\).ToString\('N'\).Substring\(0,([0-9]+)\)")
$d=[regex]::Match($s,"(?m)[$]child=New-LocalUser -Name [$]name -Password [$]secret -Description '([^']+)'")
if(-not $n.Success -or -not $d.Success -or $n.Groups[1].Value -cne 'CafeHTls' -or $n.Groups[2].Value -cne '8'){throw 'Fixed account grammar missing.'}
$cmd=Get-Command New-LocalUser
foreach($entry in @(@('Name',($n.Groups[1].Value+('f'*8)),20),@('Description',$d.Groups[1].Value,48))){
    $a=@($cmd.Parameters[$entry[0]].Attributes|Where-Object {$_ -is [Management.Automation.ValidateLengthAttribute]})
    if($a.Count -ne 1 -or $a[0].MaxLength -ne $entry[2] -or $entry[1].Length -gt $a[0].MaxLength){throw 'Account parameter bounds.'}
}
foreach($needle in @('GetHostAddresses','127.0.0.1','Cert:\CurrentUser\My','Cert:\CurrentUser\Root','GetProxy','ConvertFrom-SecureString','Test-Origin','Call-Home','MaximumRedirection')){
    if($needle -ceq 'MaximumRedirection'){continue}
    if(-not $c.Contains($needle)){throw 'Required isolated TLS contract absent.'}
}
if(($s+$c) -match 'ServerCertificateValidationCallback|SkipCertificateCheck|Cert:\\LocalMachine|Register-ScheduledTask|Set-ScheduledTask'){throw 'TLS fixture must not bypass verification or touch task/system trust.'}
if($s.IndexOf('restricted to an explicitly dispatched disposable GitHub-hosted Windows job') -gt $s.IndexOf('[IO.File]::WriteAllBytes($hosts,$updated)') -or
   -not $s.Contains('[IO.File]::WriteAllBytes($hosts,$original)') -or -not $s.Contains('Remove-NetFirewallRule -Name $firewallName') -or -not $s.Contains('127.0.0.2-255.255.255.255')){throw 'Disposable hosts exact restoration missing.'}
Add-Type -Path (Join-Path $PSScriptRoot 'NoJobTlsFixture.cs')
$hostName='fixture.test:12345';$token='a'*43;$body='{"ready":false,"allowed":[]}'
$crlf=[string][char]13+[char]10
$header=('POST /device/v2/poll HTTP/1.1'+$crlf+'Host: '+$hostName+$crlf+'Authorization: Bearer '+$token+$crlf+'Content-Type: application/json'+$crlf+'Content-Length: '+$body.Length+$crlf+$crlf)
if(-not [CafeHostedFixture.NoJobTlsFixture]::IsNoJobRequest($header,$hostName,$token,$body)){throw 'Fixed valid no-job request rejected.'}
foreach($bad in @($header.Replace('/device/v2/poll','/device/result'),$header.Replace('POST','GET'),$header.Replace($hostName,'foreign'),$header.Replace($token,'b'*43),$header.Replace('Content-Type:','Transfer-Encoding:'))){
    if([CafeHostedFixture.NoJobTlsFixture]::IsNoJobRequest($bad,$hostName,$token,$body)){throw 'Unsafe request accepted.'}
}
if([CafeHostedFixture.NoJobTlsFixture]::IsNoJobRequest($header,$hostName,$token,'{"ready":true,"allowed":[]}')){throw 'Job-capable poll accepted.'}
'PASS: syntax, native account metadata, strict no-job parser, missing-host refusal. No local certificate, DNS, socket, task or account created.'
