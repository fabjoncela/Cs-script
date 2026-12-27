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
using System.IO;
using System.Collections.Generic;
using System.Security.Cryptography;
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
    private static bool ActionAllowed(RegistryKey user, RegistryKey machine, RegistryKey merged, string expected)
    {
        string command;
        return CafeLauncherWebRunner.ActionRegistryViewAllows(user, machine, merged, out command) &&
            String.Equals(command, expected, StringComparison.Ordinal);
    }
    private static void WriteOldLegacy(RegistryKey root, string command)
    {
        root.SetValue(null, "URL:CafeLauncher Protocol", RegistryValueKind.String);
        root.SetValue("URL Protocol", "", RegistryValueKind.String);
        using (RegistryKey open = root.CreateSubKey(@"shell\open\command"))
            open.SetValue(null, command, RegistryValueKind.String);
    }
    private static int Main()
    {
        const string expectedPath = @"C:\Fixture\Runner\releases\0.7.17\CafeLauncherWebRunner.exe";
        const string previousPath = @"C:\Fixture\Runner\releases\0.7.16\CafeLauncherWebRunner.exe";
        const string expected = "\"" + expectedPath + "\" \"%1\"";
        const string previous = "\"" + previousPath + "\" \"%1\"";
        const string prefix = @"Software\CafeLauncherReadinessFixture-";
        string path = prefix + Guid.NewGuid().ToString("N");
        try
        {
            using (RegistryKey root = Registry.CurrentUser.CreateSubKey(path))
            {
                Check(Allowed(null, null, null, expected), "Absent registration denied.");
                Check(ActionAllowed(null, null, null, null), "Absent action registration denied.");
                // Simulate the old updater's exact original scheme registration
                // pointing at the newly verified image, with no check scheme.
                // Only these private fixture keys are touched, never HKCR.
                using (RegistryKey legacy = root.CreateSubKey("Legacy"))
                using (RegistryKey effective = root.CreateSubKey("LegacyMerged"))
                using (RegistryKey collision = root.CreateSubKey("LegacyMachine"))
                {
                    WriteOldLegacy(legacy, expected); WriteOldLegacy(effective, expected);
                    Check(ActionAllowed(legacy, null, effective, expected), "Exact action registration denied.");
                    Check(!ActionAllowed(legacy, collision, effective, expected), "Machine action registration accepted.");
                    Check(!ActionAllowed(legacy, null, null, expected), "Missing effective action registration accepted.");
                    Check(!ActionAllowed(null, null, effective, expected), "Merged-only action registration accepted.");
                    Check(CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, effective, expected) && Allowed(null, null, null, expected), "Exact old-bootstrap upgrade with missing check route denied.");
                    Check(!CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, collision, effective, expected), "Foreign machine legacy route admitted.");
                    Check(!CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, null, expected), "Missing effective legacy route admitted.");
                    Check(!CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, effective, previous), "Previous legacy action target treated as current.");
                    legacy.SetValue("Extra", "foreign", RegistryValueKind.String);
                    Check(!ActionAllowed(legacy, null, effective, expected), "Foreign action metadata accepted.");
                    Check(!CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, effective, expected), "Foreign legacy metadata admitted."); legacy.DeleteValue("Extra");
                    using (RegistryKey command = effective.OpenSubKey(@"shell\open\command", true))
                    {
                        command.SetValue("DelegateExecute", "foreign", RegistryValueKind.String);
                        Check(!CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, effective, expected), "Foreign delegate admitted."); command.DeleteValue("DelegateExecute");
                        command.SetValue(null, previous, RegistryValueKind.String);
                        Check(!CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, effective, expected), "Different effective action command admitted."); command.SetValue(null, expected, RegistryValueKind.String);
                    }
                    legacy.DeleteValue("URL Protocol");
                    Check(!CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, effective, expected), "Partial legacy route admitted.");
                    legacy.SetValue("URL Protocol", "", RegistryValueKind.String);
                    Check(CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, effective, expected), "Restored exact legacy route refused.");
                    // Compose exact old route, immutable-proven synthetic
                    // bytes, and missing check registration. This uses the
                    // production proof/registry helpers, not the real registry
                    // or a GitHub network call. A wrong digest must remain absent.
                    byte[] image = new byte[12000]; image[0] = 41;
                    string digest; using (SHA256 sha = SHA256.Create()) digest = BitConverter.ToString(sha.ComputeHash(image)).Replace("-", "").ToLowerInvariant();
                    var asset = new Dictionary<string,object> { {"name","CafeLauncherWebRunner.exe"}, {"digest","sha256:"+digest}, {"size",image.Length}, {"state","uploaded"},
                        {"browser_download_url","https://github.com/fabjoncela/Cs-script/releases/download/cafelauncher-web-runner-v0.7.17/CafeLauncherWebRunner.exe"} };
                    var release = new Dictionary<string,object> { {"tag_name","cafelauncher-web-runner-v0.7.17"}, {"immutable",true}, {"draft",false}, {"prerelease",false}, {"assets",new object[]{asset}} };
                    string pin; int size;
                    Check(CafeLauncherWebRunner.TryReadImmutableRunnerAsset(release, "0.7.17", out pin, out size), "Synthetic immutable current proof rejected.");
                    Check(CafeLauncherWebRunner.IsExactManagedReadinessPath(expectedPath, @"C:\Fixture\Runner", "0.7.17"), "Exact old-bootstrap destination denied.");
                    image[0] = 42;
                    using (var held = new MemoryStream(image, false)) Check(!CafeLauncherWebRunner.ReadinessImageMatches(held, pin, size), "Wrong candidate bytes admitted.");
                    using (RegistryKey missing = root.OpenSubKey("Repaired")) Check(missing == null, "Unverified image created a check route.");
                    image[0] = 41;
                    using (var held = new MemoryStream(image, false))
                    {
                        Check(CafeLauncherWebRunner.ReadinessImageMatches(held, pin, size), "Exact synthetic current bytes refused.");
                        Check(CafeLauncherWebRunner.LegacyRegistryViewMatches(legacy, null, effective, expected) && Allowed(null, null, null, expected), "Owned reconciliation changed before creation.");
                        Check(CafeLauncherWebRunner.CreateReadinessRegistrationIfAbsent(root, "Repaired", expected), "Owned missing check route did not reconcile.");
                    }
                    using (RegistryKey repaired = root.OpenSubKey("Repaired")) Check(CafeLauncherWebRunner.ReadOwnedReadinessCommand(repaired) == expected, "Repaired check command differs from verified current image.");
                }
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
