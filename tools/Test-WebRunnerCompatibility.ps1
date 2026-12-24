$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) { throw 'The .NET Framework C# compiler was not found.' }
$repoRoot = Split-Path -Parent $PSScriptRoot
$runnerCode = [IO.File]::ReadAllText((Join-Path $repoRoot 'web-runner\CafeLauncherWebRunner.cs'))
$launcherCode = [IO.File]::ReadAllText((Join-Path $repoRoot 'cafe.bat'))
$manifestPath = Join-Path $repoRoot 'web-runner\CafeLauncherWebRunner.manifest'
$buildScript = [IO.File]::ReadAllText((Join-Path $repoRoot 'web-runner\Build-WebRunner.ps1'))
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw 'The runner Windows manifest is missing.' }
$manifest = [IO.File]::ReadAllText($manifestPath)
if ($manifest -notmatch '<requestedExecutionLevel\s+level="asInvoker"\s+uiAccess="false"\s*/>' -or
    $manifest -notmatch '8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a' -or
    $buildScript -notmatch '/win32manifest:\$manifest') {
    throw 'The runner build must embed the explicit asInvoker Windows manifest to avoid installer-detection heuristics.'
}
$requiredRevisionForwarding = 'start.EnvironmentVariables["CAFE_WEB_PROFILE_REVISION"] = profileRevision.ToString(CultureInfo.InvariantCulture);'
if ($runnerCode -notmatch [regex]::Escape($requiredRevisionForwarding) -or
    $runnerCode -notmatch 'The backend did not pin a valid profile revision to this action') {
    throw 'The runner must forward the claimed revision and fail safely when an in-flight ticket has no revision.'
}
$graphicsLoader = [regex]::Match($launcherCode, '(?s)function Get-CafeVerifiedGraphicsModulePath\s*\{(.*?)\r?\n\}\s*\r?\nfunction Invoke-CafeGraphicsPresetCore')
# The verified action handoff must use selected in-memory bytes and exact
# source/script leases, not the previous second unverified pathname read.
if ($runnerCode -notmatch 'RunLauncherAction\(launcherPath, \(byte\[\]\)release\["bytes"\]' -or
    $runnerCode -notmatch 'launcherLease = HoldExactActionFile\(launcherPath, verifiedLauncherBytes' -or
    $runnerCode -notmatch 'scriptLease = StageVerifiedActionScript\(scriptPath, scriptBytes\)' -or
    $runnerCode -match 'File.ReadAllBytes\(launcherPath\)' -or
    $runnerCode -notmatch 'start.EnvironmentVariables\["CAFE_SCRIPT"\] = launcherPath') {
    throw 'Verified action bytes/path handoff changed.'
}
if (-not $graphicsLoader.Success -or
    $graphicsLoader.Groups[1].Value -notmatch "\`$expected='[0-9a-f]{40}'" -or
    $graphicsLoader.Groups[1].Value -notmatch 'https://raw\.githubusercontent\.com/fabjoncela/Cs-script/main/graphics/ApplyGraphics\.ps1' -or
    $runnerCode -notmatch 'The downloaded graphics helper did not match the launcher-pinned Git blob SHA') {
    throw 'The page-open warm-up must find the launcher pin and verify the downloaded graphics helper before caching it.'
}
$helperUrl = [regex]::Match($runnerCode, 'LogitechHelperUrl = "([^"]+)"')
$helperHash = [regex]::Match($runnerCode, 'LogitechHelperSha256 = "([0-9a-f]{64})"')
if (-not $helperUrl.Success -or -not $helperHash.Success -or
    $launcherCode -notmatch [regex]::Escape($helperUrl.Groups[1].Value) -or
    $launcherCode -notmatch [regex]::Escape($helperHash.Groups[1].Value)) {
    throw 'Runner and launcher Logitech helper URL/SHA-256 pins must match.'
}

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('CafeLauncherCompatibilityTest-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null
try {
    $testSource = Join-Path $testRoot 'CompatibilityTests.cs'
    @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;
using System.Threading;

internal static class CompatibilityTests
{
    private static int Main(string[] args)
    {
        if (args.Length == 2 && args[0] == "--linger")
        {
            File.WriteAllText(args[1], "{\"schemaVersion\":1,\"state\":\"COMPLETED\",\"result\":{\"summary\":\"finished\",\"steps\":[],\"data\":{\"executionOutcomeKnown\":true}}}", new UTF8Encoding(false));
            Thread.Sleep(30000);
            return 0;
        }

        string source = "@echo off\r\n# CAFE_RELEASE=2026.11.12.1\r\n# POWERSHELL_GUI\r\n" +
            "if($env:CAFE_WEB_ACTION -ceq 'detect-pc'){ exit 0 }\r\n" +
            "if($env:CAFE_WEB_ACTION -ceq 'play-exec'){ exit 0 }\r\n" +
            "# CAFE_WEB_DO_ALL_LOGFC_V1\r\n" +
        "if($env:CAFE_WEB_ACTION -in @('apply-profile','apply-graphics','do-all')){ exit 0 }\r\n# " + new string('x', 12000) + "\r\n";
        byte[] bytes = Encoding.UTF8.GetBytes(source);
        if (!CafeLauncherWebRunner.IsWarmupUri("cafelauncher://v1/warmup") ||
            CafeLauncherWebRunner.IsWarmupUri("cafelauncher://v1/warmup?run=anything") ||
            CafeLauncherWebRunner.IsWarmupUri("https://v1/warmup"))
            throw new Exception("Background warm-up protocol URI validation accepted an invalid link or rejected the valid one.");
        Dictionary<string, object> metadata = Payload(bytes);
        byte[] validated = CafeLauncherWebRunner.ValidateGithubLauncherPayload(metadata);
        if (validated.Length != bytes.Length || CafeLauncherWebRunner.GitBlobSha(validated) != CafeLauncherWebRunner.GitBlobSha(bytes))
            throw new Exception("Verified GitHub payload bytes differ.");
        if (!CafeLauncherWebRunner.LauncherSupportsAction(validated, "detect-pc") ||
            !CafeLauncherWebRunner.LauncherSupportsAction(validated, "play-exec") ||
            !CafeLauncherWebRunner.LauncherSupportsAction(validated, "apply-profile") ||
            !CafeLauncherWebRunner.LauncherSupportsAction(validated, "apply-graphics") ||
            !CafeLauncherWebRunner.LauncherSupportsAction(validated, "do-all"))
            throw new Exception("Web action capability detection failed.");
        byte[] logfcLauncher = Encoding.UTF8.GetBytes(source +
            "'logfc'{\r\n    $env:CAFE_LOGFC_HOST_PID=[string]$PID\r\n    Start-FaceitLogfc -ProfileName $webProfile -WebAction\r\n}\r\n");
        var oldDoAllLauncher = Encoding.UTF8.GetBytes(Encoding.UTF8.GetString(validated).Replace("# CAFE_WEB_DO_ALL_LOGFC_V1", "# older launcher"));
    if (CafeLauncherWebRunner.LauncherSupportsAction(oldDoAllLauncher, "do-all") ||
        !CafeLauncherWebRunner.LauncherSupportsAction(oldDoAllLauncher, "apply-profile"))
        throw new Exception("Older cached launcher must not run the superseded Do All flow.");
    if (CafeLauncherWebRunner.LauncherSupportsAction(validated, "logfc") ||
            !CafeLauncherWebRunner.LauncherSupportsAction(logfcLauncher, "logfc"))
            throw new Exception("logFc capability detection did not distinguish older launchers.");
        byte[] repeekLauncher = Encoding.UTF8.GetBytes(source +
            "'rdyrepeek'{\r\n    $env:CAFE_LOGFC_HOST_PID=[string]$PID\r\n    Invoke-CafeWebRdyRepeek\r\n}\r\n");
        if (CafeLauncherWebRunner.LauncherSupportsAction(validated, "rdyrepeek") ||
            !CafeLauncherWebRunner.LauncherSupportsAction(repeekLauncher, "rdyrepeek"))
            throw new Exception("rdyrepeek capability detection did not distinguish older launchers.");
        Dictionary<string, object> release = new Dictionary<string, object> {
            { "version", "0.7.0" }, { "sha256", new string('a', 64) }, { "size", 50000 }
        };
        Dictionary<string, object> checkedRelease = CafeLauncherWebRunner.ValidateRunnerReleaseMetadata(release);
        if ((int)checkedRelease["size"] != 50000 || !CafeLauncherWebRunner.IsRunnerVersionNewer("0.7.7", "0.7.6") ||
            !CafeLauncherWebRunner.IsRunnerVersionNewer("0.7.0", "0.6.0") || CafeLauncherWebRunner.IsRunnerVersionNewer("0.6.0", "0.7.0"))
            throw new Exception("Runner release metadata validation or update ordering failed.");
        if (!CafeLauncherWebRunner.IsLauncherReleaseVersionNewer("2026.11.13.4", "2026.11.13.3") ||
            CafeLauncherWebRunner.IsLauncherReleaseVersionNewer("2026.11.13.3", "2026.11.13.4") ||
            CafeLauncherWebRunner.IsLauncherReleaseVersionNewer("invalid", "2026.11.13.4"))
            throw new Exception("CafeLauncher release version ordering did not reject older or invalid versions.");
        byte[] olderLauncher = Encoding.UTF8.GetBytes(source.Replace("2026.11.12.1", "2026.11.13.3"));
        byte[] newerLauncher = Encoding.UTF8.GetBytes(source.Replace("2026.11.12.1", "2026.11.13.4"));
        Dictionary<string, object> backendLauncher = new Dictionary<string, object> { { "version", "2026.11.13.3" }, { "bytes", olderLauncher }, { "source", "backend" } };
        Dictionary<string, object> githubLauncher = new Dictionary<string, object> { { "version", "2026.11.13.4" }, { "bytes", newerLauncher }, { "source", "github" } };
        if (!Object.ReferenceEquals(CafeLauncherWebRunner.SelectNewestLauncherSource(backendLauncher, githubLauncher, "apply-graphics"), githubLauncher))
            throw new Exception("A newer action-compatible GitHub launcher was not selected over the older backend package.");
        byte[] incompatibleNewLauncher = Encoding.UTF8.GetBytes(Encoding.UTF8.GetString(newerLauncher).Replace("$env:CAFE_WEB_ACTION -in @('apply-profile','apply-graphics','do-all')", "$env:CAFE_WEB_ACTION -ceq 'apply-profile'"));
        Dictionary<string, object> incompatibleGithubLauncher = new Dictionary<string, object> { { "version", "2026.11.13.4" }, { "bytes", incompatibleNewLauncher }, { "source", "github" } };
        if (!Object.ReferenceEquals(CafeLauncherWebRunner.SelectNewestLauncherSource(backendLauncher, incompatibleGithubLauncher, "apply-graphics"), backendLauncher))
            throw new Exception("An incompatible newer GitHub launcher replaced a compatible backend package.");
        if (!Object.ReferenceEquals(CafeLauncherWebRunner.SelectNewestLauncherSource(backendLauncher, backendLauncher, "apply-graphics"), backendLauncher))
            throw new Exception("An equally versioned GitHub launcher unexpectedly replaced the immutable backend package.");
        if (CafeLauncherWebRunner.IsPinnedLogitechHelper(new byte[0]))
            throw new Exception("An unverified Logitech helper was accepted as the pinned helper.");
        bool invalidHelperRejected = false;
        try { CafeLauncherWebRunner.InstallPinnedLogitechHelper(new byte[] { 1, 2, 3 }, Path.Combine(Path.GetTempPath(), "CafeLauncher-invalid-logihub.exe")); }
        catch (InvalidOperationException) { invalidHelperRejected = true; }
        if (!invalidHelperRejected) throw new Exception("A Logitech helper with the wrong SHA-256 was accepted for caching.");
        release["sha256"] = "not-a-sha";
        bool invalidReleaseRejected = false;
        try { CafeLauncherWebRunner.ValidateRunnerReleaseMetadata(release); }
        catch (InvalidOperationException) { invalidReleaseRejected = true; }
        if (!invalidReleaseRejected) throw new Exception("Malformed runner release metadata was accepted.");
        if (CafeLauncherWebRunner.LauncherSupportsAction(Encoding.UTF8.GetBytes("# legacy launcher"), "detect-pc"))
            throw new Exception("A legacy launcher was incorrectly marked compatible.");

        metadata["sha"] = new string('0', 40);
        bool rejected = false;
        try { CafeLauncherWebRunner.ValidateGithubLauncherPayload(metadata); }
        catch (InvalidOperationException) { rejected = true; }
        if (!rejected) throw new Exception("A mismatched Git blob SHA was accepted.");
        DateTime now = new DateTime(2026, 11, 12, 12, 0, 0, DateTimeKind.Utc);
        string sha = CafeLauncherWebRunner.GitBlobSha(bytes);
        if (!CafeLauncherWebRunner.IsGithubLauncherMetadataCacheFresh(now.AddMinutes(-2), now) ||
            CafeLauncherWebRunner.IsGithubLauncherMetadataCacheFresh(now.AddMinutes(-4), now) ||
            CafeLauncherWebRunner.IsGithubLauncherMetadataCacheFresh(now.AddMinutes(1), now))
            throw new Exception("GitHub fallback metadata cache freshness was incorrect.");
        if (!CafeLauncherWebRunner.IsValidGithubLauncherCache("2026.11.12.1", sha, bytes.Length, bytes) ||
            CafeLauncherWebRunner.IsValidGithubLauncherCache("2026.11.12.1", sha, bytes.Length + 1, bytes) ||
            CafeLauncherWebRunner.IsValidGithubLauncherCache("2026.11.12.9", sha, bytes.Length, bytes))
            throw new Exception("Cached launcher size, hash, or release-marker validation failed.");
        if (!CafeLauncherWebRunner.CanReuseGithubLauncherAfterNotModified(304, "\"etag-1\"", "\"etag-1\"", true) ||
            CafeLauncherWebRunner.CanReuseGithubLauncherAfterNotModified(304, "\"etag-1\"", "\"etag-2\"", true) ||
            CafeLauncherWebRunner.CanReuseGithubLauncherAfterNotModified(200, "\"etag-1\"", "\"etag-1\"", true) ||
            CafeLauncherWebRunner.CanReuseGithubLauncherAfterNotModified(304, "\"etag-1\"", "\"etag-1\"", false))
            throw new Exception("Conditional GitHub ETag response handling was incorrect.");

        TestVerifiedActionHandoff(validated, olderLauncher, newerLauncher);
        TestCompletedResultStopsLingeringPowerShell();
        TestTimeoutDiagnosticReportsSafeLocalState();

        Console.WriteLine("PASS: GitHub blob/ETag validation, automatic newer-source selection, verified fallback cache, result-file recovery, safe timeout diagnostics, action detection, and tamper rejection.");
        return 0;
    }

    private static void TestVerifiedActionHandoff(params byte[][] selected)
    {
        string root = Path.Combine(Path.GetTempPath(), "CafeRunnerActionHandoffFixture-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        try
        {
            for (int generation = 0; generation < selected.Length; generation++)
            {
                byte[] verified = selected[generation];
                string package = Path.Combine(root, "package-" + generation.ToString());
                Directory.CreateDirectory(package);
                string launcher = Path.Combine(package, "cafe.bat");
                string nearby = Path.Combine(package, "adjacent-fixture");
                File.WriteAllBytes(launcher, verified);
                File.WriteAllText(nearby, "adjacent package remains available");
                byte[] payload = CafeLauncherWebRunner.BuildVerifiedActionScript(verified);

                // Independently compare the exact payload contract (including
                // UTF8 BOM), not just the helper's own reported digest.
                string text = new UTF8Encoding(false, true).GetString(verified);
                string marker = "# POWERSHELL_GUI\r\n";
                string expected = text.Substring(text.IndexOf(marker, StringComparison.Ordinal) + marker.Length);
                string script = Path.Combine(root, "derived-" + generation.ToString() + ".ps1");
                using (FileStream heldSource = CafeLauncherWebRunner.HoldExactActionFile(launcher, verified, 1000000))
                using (FileStream heldScript = CafeLauncherWebRunner.StageVerifiedActionScript(script, payload))
                {
                    if (payload[0] != 0xef || payload[1] != 0xbb || payload[2] != 0xbf ||
                        File.ReadAllText(script, Encoding.UTF8) != expected ||
                        File.ReadAllText(nearby) != "adjacent package remains available")
                        throw new Exception("Exact derived PowerShell or adjacent package continuity failed.");
                    bool blockedSource = false, blockedScript = false;
                    try { File.WriteAllText(launcher, "inert mutation"); } catch (IOException) { blockedSource = true; }
                    try { File.WriteAllText(script, "inert mutation"); } catch (IOException) { blockedScript = true; }
                    if (!blockedSource || !blockedScript)
                        throw new Exception("Held verified source or derived script was writable.");
                    if (File.ReadAllText(script, Encoding.UTF8) != expected)
                        throw new Exception("Held exact derived script changed.");
                }
                // Native same-size substitution after source selection, before
                // the handoff, must be refused. No changed script is executed.
                byte[] changed = (byte[])verified.Clone();
                changed[changed.Length - 1] ^= 1;
                File.WriteAllBytes(launcher, changed);
                bool refusedSource = false;
                try { using (CafeLauncherWebRunner.HoldExactActionFile(launcher, verified, 1000000)) { } }
                catch (InvalidOperationException) { refusedSource = true; }
                if (!refusedSource) throw new Exception("Changed cache bytes were accepted after verification.");
                // Simulate changed derived bytes during write/open transition.
                File.WriteAllBytes(script, new byte[] { 1, 2, 3 });
                bool refusedScript = false;
                try { using (CafeLauncherWebRunner.HoldExactActionFile(script, payload, 1000003)) { } }
                catch (InvalidOperationException) { refusedScript = true; }
                if (!refusedScript) throw new Exception("Changed derived script accepted.");
                bool refusedOverwrite = false;
                try { using (CafeLauncherWebRunner.StageVerifiedActionScript(script, payload)) { } }
                catch (IOException) { refusedOverwrite = true; }
                if (!refusedOverwrite) throw new Exception("Existing derived script overwritten.");
            }
            bool refusedOversize = false;
            try { CafeLauncherWebRunner.BuildVerifiedActionScript(new byte[1000001]); }
            catch (InvalidOperationException) { refusedOversize = true; }
            if (!refusedOversize) throw new Exception("Oversized selected bytes accepted.");
            Console.WriteLine("PASS: verified raw/current/fallback action bytes, exact derived UTF8 script, adjacent path continuity, held file mutation/overwrite refusal.");
        }
        finally { Directory.Delete(root, true); }
    }

    private static void TestCompletedResultStopsLingeringPowerShell()
    {
        string root = Path.Combine(Path.GetTempPath(), "CafeLauncherLingeringProcessTest-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        string resultPath = Path.Combine(root, "result.json");
        Process child = null;
        try
        {
            ProcessStartInfo start = new ProcessStartInfo(Assembly.GetExecutingAssembly().Location, "--linger \"" + resultPath + "\"");
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            child = Process.Start(start);
            DateTime deadline = DateTime.UtcNow.AddSeconds(10);
            while (!File.Exists(resultPath) && DateTime.UtcNow < deadline) Thread.Sleep(25);
            if (!File.Exists(resultPath)) throw new Exception("The lingering result fixture did not write its result.");

            Dictionary<string, object> result;
            if (!CafeLauncherWebRunner.TryStopLauncherAfterCompletedResult(child, resultPath,
                DateTime.UtcNow.AddSeconds(-3), DateTime.UtcNow, out result))
                throw new Exception("A valid final result did not release the lingering PowerShell process.");
            if (!child.HasExited || (string)result["state"] != "COMPLETED")
                throw new Exception("The lingering process result was not safely returned after process cleanup.");
        }
        finally
        {
            if (child != null)
            {
                try { if (!child.HasExited) child.Kill(); } catch { }
                child.Dispose();
            }
            try { Directory.Delete(root, true); } catch { }
        }
    }

    private static void TestTimeoutDiagnosticReportsSafeLocalState()
    {
        string root = Path.Combine(Path.GetTempPath(), "CafeLauncherTimeoutDiagnosticTest-" + Guid.NewGuid().ToString("N"));
        string progress = Path.Combine(root, "progress");
        Directory.CreateDirectory(progress);
        try
        {
            File.WriteAllText(Path.Combine(progress, "progress-0003.json"),
                "{\"name\":\"Apply CS2 video and NVIDIA graphics settings\",\"status\":\"SUCCESS\",\"detail\":\"C:\\\\Users\\\\private\\\\path\"}", new UTF8Encoding(false));
            string diagnostic = CafeLauncherWebRunner.BuildLocalActionTimeoutDiagnostic(Path.Combine(root, "result.json"), progress);
            if (!diagnostic.Contains("result file: not present") ||
                !diagnostic.Contains("Apply CS2 video and NVIDIA graphics settings (SUCCESS)") ||
                diagnostic.Contains("C:\\Users") || diagnostic.Contains("private"))
                throw new Exception("The timeout diagnostic did not report safe local state or exposed progress detail.");
        }
        finally { try { Directory.Delete(root, true); } catch { } }
    }

    private static Dictionary<string, object> Payload(byte[] bytes)
    {
        return new Dictionary<string, object> {
            { "path", "cafe.bat" }, { "encoding", "base64" },
            { "sha", CafeLauncherWebRunner.GitBlobSha(bytes) }, { "size", bytes.Length },
            { "content", Convert.ToBase64String(bytes, Base64FormattingOptions.InsertLineBreaks) }
        };
    }
}
'@ | Set-Content -LiteralPath $testSource -Encoding ASCII
    $testExe = Join-Path $testRoot 'CompatibilityTests.exe'
    $runnerSource = Join-Path $PSScriptRoot '..\web-runner\CafeLauncherWebRunner.cs'
    & $compiler /nologo /target:exe /optimize+ "/main:CompatibilityTests" "/out:$testExe" /reference:System.dll /reference:System.Core.dll /reference:System.Web.Extensions.dll /reference:System.Windows.Forms.dll $runnerSource $testSource
    if ($LASTEXITCODE -ne 0) { throw "Could not compile runner compatibility tests (exit $LASTEXITCODE)." }
    & $testExe
    if ($LASTEXITCODE -ne 0) { throw "Runner compatibility tests failed (exit $LASTEXITCODE)." }
}
finally {
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
