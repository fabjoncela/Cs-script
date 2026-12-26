#Requires -Version 5.1
param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$ExpectedSid)
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
# Diagnostic only: this ordinary secondary logon checks the real loaded profile.
# It never launches a native fixture, reads Home state, creates a Home task, or
# claims Explorer/full desktop sign-in. The supervisor keeps this logon alive.
$id=[Security.Principal.WindowsIdentity]::GetCurrent();$self=[Diagnostics.Process]::GetCurrentProcess()
$hive=$null;$current=$null
try{
    if($id.User.Value -cne $ExpectedSid -or $self.SessionId -eq 0 -or -not [Environment]::UserInteractive -or $id.IsSystem -or
       ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {throw 'ProfileIdentity'}
    $profile=[Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    $roaming=[Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData)
    if($profile -cnotmatch '(?i)\\CafeHStatus[a-f0-9]{8}\z' -or $local -ine (Join-Path $profile 'AppData\Local') -or
       $roaming -ine (Join-Path $profile 'AppData\Roaming')) {throw 'ProfileFolders'}
    foreach($path in @($profile,$local,$roaming)){
        if(-not [IO.Directory]::Exists($path) -or ([IO.File]::GetAttributes($path)-band [IO.FileAttributes]::ReparsePoint)){throw 'ProfileFolders'}
    }
    $current=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software',$false)
    $hive=[Microsoft.Win32.Registry]::Users.OpenSubKey($ExpectedSid+'\Software',$false)
    if($null -eq $current -or $null -eq $hive -or -not [IO.File]::Exists((Join-Path $profile 'NTUSER.DAT'))){throw 'ProfileHive'}
    [Console]::Out.WriteLine('DisposableProfileReady');[Console]::Out.Flush()
    # Exact diagnostic-only completion label, followed by EOF. Some
    # redirected Framework writers emit a single UTF-8 BOM on first write.
    # No arbitrary command or arguments are accepted from the pipe.
    [Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
    $closing=[Console]::In.ReadLine()
    if($closing -cne 'DisposableProfileDone' -and $closing -cne (([string][char]0xfeff)+'DisposableProfileDone')){throw 'UnexpectedProfileInput'}
    if($null -ne [Console]::In.ReadLine()){throw 'UnexpectedProfileInput'}
    exit 0
}catch{
    $safe=if($_.Exception.Message -cin @('ProfileIdentity','ProfileFolders','ProfileHive','UnexpectedProfileInput')){$_.Exception.Message}else{'Other'}
    [Console]::Error.WriteLine('DisposableProfileRefused '+$safe);exit 1
}finally{if($hive){$hive.Dispose()};if($current){$current.Dispose()};$self.Dispose();$id.Dispose()}