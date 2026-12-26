$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted'){
    throw 'This registry fixture must run on a disposable GitHub-hosted Windows runner.'
}
$compiler=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeRunnerRegistryTest-'+[guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $root)
try{
    $test=Join-Path $root 'RegistryTests.cs'
    @'
using System;
using Microsoft.Win32;

internal static class RegistryTests
{
    private static void Check(bool value, string description)
    {
        if (!value) throw new Exception(description);
    }
    private static bool Allowed(RegistryKey user, RegistryKey machine, RegistryKey merged, string expected, string previous = null)
    {
        bool exists;
        return CafeLauncherWebRunner.ReadinessRegistryViewAllows(user, machine, merged, expected, previous, out exists);
    }
    private static int Main()
    {
        const string expected = "\"C:\\Fixture\\Runner.exe\" \"%1\"";
        const string previous = "\"C:\\Fixture\\Previous.exe\" \"%1\"";
        const string prefix = @"Software\CafeLauncherReadinessFixture-";
        string path = prefix + Guid.NewGuid().ToString("N");
        try
        {
            using (RegistryKey root = Registry.CurrentUser.CreateSubKey(path))
            {
                Check(Allowed(null, null, null, expected), "Absent registration denied.");
                Check(CafeLauncherWebRunner.CreateReadinessRegistrationIfAbsent(root, "User", expected), "New key was not created.");
                Check(!CafeLauncherWebRunner.CreateReadinessRegistrationIfAbsent(root, "User", previous), "Existing key was overwritten.");
                using (RegistryKey user = root.OpenSubKey("User", true))
                using (RegistryKey merged = root.CreateSubKey("Merged"))
                using (RegistryKey machine = root.CreateSubKey("Machine"))
                using (RegistryKey partial = root.CreateSubKey("Partial"))
                {
                    CafeLauncherWebRunner.WriteNewReadinessRegistration(merged, expected);
                    Check(CafeLauncherWebRunner.ReadOwnedReadinessCommand(user) == expected, "New ownership incorrect.");
                    Check(Allowed(user, null, merged, expected), "Exact owned view refused.");
                    Check(!Allowed(user, machine, merged, expected), "Machine-wide collision accepted.");
                    Check(!Allowed(user, null, null, expected), "Missing merged view accepted.");
                    Check(!Allowed(null, null, merged, expected), "Merged-only foreign view accepted.");
                    Check(!Allowed(partial, null, partial, expected), "Partial root accepted.");
                    Check(!Allowed(user, null, merged, previous), "Unrelated command accepted.");
                    Check(Allowed(user, null, merged, previous, expected), "Exact previous owned command refused.");
                    merged.SetValue("Extra", "foreign", RegistryValueKind.String);
                    Check(!Allowed(user, null, merged, expected), "Foreign metadata accepted.");
                    merged.DeleteValue("Extra");
                    using (RegistryKey command = merged.OpenSubKey(@"shell\open\command", true))
                    {
                        command.SetValue("DelegateExecute", "foreign", RegistryValueKind.String);
                        Check(!Allowed(user, null, merged, expected), "Foreign delegate accepted.");
                        command.DeleteValue("DelegateExecute");
                        command.SetValue(null, previous, RegistryValueKind.String);
                        Check(!Allowed(user, null, merged, expected, previous), "Mismatched merged command accepted.");
                        command.SetValue(null, expected, RegistryValueKind.String);
                    }
                    merged.SetValue("CafeLauncherReadinessProtocol", "1", RegistryValueKind.ExpandString);
                    Check(!Allowed(user, null, merged, expected), "Unexpected registry value kind accepted.");
                    merged.SetValue("CafeLauncherReadinessProtocol", "1", RegistryValueKind.String);
                    Check(Allowed(user, null, merged, expected), "Restored exact fixture refused.");
                }
            }
        }
        finally
        {
            // Fixed fixture-only prefix and generated nonce: never the actual protocol.
            if (path.StartsWith(prefix, StringComparison.Ordinal) && path.Length == prefix.Length + 32)
                Registry.CurrentUser.DeleteSubKeyTree(path, false);
        }
        Console.WriteLine("PASS: disposable registry creation disposition, exact ownership, foreign/partial/machine/merged collisions and previous-owned update eligibility.");
        return 0;
    }
}
'@ | Set-Content -LiteralPath $test -Encoding ASCII
    $exe=Join-Path $root 'RegistryTests.exe'
    $source=Join-Path $PSScriptRoot '..\web-runner\CafeLauncherWebRunner.cs'
    & $compiler /nologo /target:exe /optimize+ '/main:RegistryTests' "/out:$exe" /reference:System.dll /reference:System.Core.dll /reference:System.Web.Extensions.dll /reference:System.Windows.Forms.dll $source $test
    if($LASTEXITCODE -ne 0){throw 'Registry fixture compile failed.'}
    & $exe
    if($LASTEXITCODE -ne 0){throw 'Registry fixture failed.'}
}finally{
    $resolved=[IO.Path]::GetFullPath($root)
    if($resolved.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()),[StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $resolved)){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
