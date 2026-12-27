$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) { throw 'The .NET Framework C# compiler was not found.' }
$repoRoot = Split-Path -Parent $PSScriptRoot
$runnerCode = [IO.File]::ReadAllText((Join-Path $repoRoot 'web-runner\CafeLauncherWebRunner.cs'))
$readinessBranch = [regex]::Match($runnerCode, '(?s)if \(args != null && args.Length > 0 && args\[0\] != null &&\s*args\[0\]\.StartsWith\("cafelauncher-check:".*?bool warmupRequested')
if (-not $readinessBranch.Success -or $readinessBranch.Value -notmatch 'AcknowledgeReadiness\(capability\)' -or
    $readinessBranch.Value -match 'RegisterProtocol|TryReconcileReadinessProtocol|FinishNormalEntry|TryUpdateRunner|ClaimWithRetry|ExecuteClaimedAction|MessageBox|WarmupRunner') {
    throw 'Readiness check must dispatch separately before the legacy action and warmup path.'
}
$normalSource=[regex]::Match($runnerCode,'(?s)private static int Main\(string\[\] args\).*?private static int FinishNormalEntry\(int result\)')
if(-not $normalSource.Success){throw 'Normal entry source not found.'}
$normal=$normalSource.Value
$normalAt=$normal.IndexOf('string requestId = warmupRequested ? null : ParseRequestUri(args[0]);',[StringComparison]::Ordinal)
$warmAt=$normal.IndexOf('WarmupRunner();',[StringComparison]::Ordinal)
$warmFinishAt=$normal.IndexOf('return FinishNormalEntry(0);',[StringComparison]::Ordinal)
$claimAt=$normal.IndexOf('Dictionary<string, object> ticket = ClaimWithRetry(requestId, claimBody);',[StringComparison]::Ordinal)
$executeAt=$normal.IndexOf('int actionResult = ExecuteClaimedAction(requestId, action, profile, profileRevision, claimCapability, startedAfterUpdate || profileResetPending);',[StringComparison]::Ordinal)
$actionFinishAt=$normal.IndexOf('return FinishNormalEntry(actionResult);',[StringComparison]::Ordinal)
if($normalAt -lt 0 -or $warmAt -le $normalAt -or $warmFinishAt -le $warmAt -or $claimAt -le $warmFinishAt -or $executeAt -le $claimAt -or $actionFinishAt -le $executeAt -or
   $normal -notmatch 'if \(warmupRequested\)\s*\{\s*WarmupRunner\(\);\s*return FinishNormalEntry\(0\);\s*\}' -or
   [regex]::Matches($normal,'return FinishNormalEntry\(').Count -ne 2 -or $normal -match 'TryReconcileReadinessProtocol|HoldIndependentlyVerifiedReadinessImage|ReadImmutableRunnerRelease'){
    throw 'Optional readiness proof must follow completed warmup or action result, never delay ticket claim/execution.'
}
$finishSource=[regex]::Match($runnerCode,'(?s)private static int FinishNormalEntry\(int result\)\s*\{\s*try \{ TryReconcileReadinessProtocol\(Process.GetCurrentProcess\(\).MainModule.FileName\); \}\s*catch \{ /\* Preserve the already-established normal entry result\. \*/ \}\s*return result;\s*\}')
if(-not $finishSource.Success){throw 'Optional repair may not replace the previously determined result.'}
$updateSource=[regex]::Match($runnerCode,'(?s)private static string TryUpdateRunner\(\).*?private static [^\r\n]+\(')
if(-not $updateSource.Success -or $updateSource.Value -notmatch 'WriteProtocolRegistration\(destination, false\);' -or
   $updateSource.Value -match 'TryRegisterReadinessProtocol|TryReconcileReadinessProtocol|FinishNormalEntry\('){throw 'Updater parent must not register check-only route from a latest manifest.'}
$registrationSource=[regex]::Match($runnerCode,'(?s)private static int WriteProtocolRegistration\(string executable, bool showMessage\).*?private const string ReadinessProtocolRegistryPath')
if(-not $registrationSource.Success -or $registrationSource.Value -notmatch 'if \(showMessage\)\s*\{\s*TryReconcileReadinessProtocol\(executable\);\s*MessageBox.Show\(' -or
   [regex]::Matches($registrationSource.Value,'TryReconcileReadinessProtocol\(').Count -ne 1){throw 'Only deliberate setup/registration may repair before its result; background updater false must not repair.'}
$repairSource=[regex]::Match($runnerCode,'(?s)private static void TryReconcileReadinessProtocol\(string executable\).*?private static void RemoveReadinessProtocolRegistration')
if(-not $repairSource.Success -or $repairSource.Value -match 'args\[|startedAfterUpdate|WriteProtocolRegistration\(' -or
   $repairSource.Value -notmatch 'HoldIndependentlyVerifiedReadinessImage\(executable, root, RunnerVersion\)' -or
   $repairSource.Value -notmatch 'HoldIndependentlyVerifiedReadinessImage\(previousPath, root, previousVersion\)' -or
   $repairSource.Value -notmatch 'previousPath != null && prior == null\) return;' -or
   $repairSource.Value -notmatch 'catch \{ /\* No optional repair failure may change the action or update route\.' -or
   $repairSource.Value -notmatch 'TryRegisterReadinessProtocol\(executable, previous\)'){throw 'Repair route lost independent image/owned protocol scope.'}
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
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

internal static class CompatibilityTests
{
    private static void Check(bool value, string message) { if (!value) throw new Exception(message); }

    private static Dictionary<string,object> ImmutableFixture(string digest, int size, string version = "0.7.17")
    {
        // Same JSON data types as the real fixed GitHub public release API.
        string json = "{\"tag_name\":\"cafelauncher-web-runner-v" + version + "\",\"immutable\":true,\"draft\":false,\"prerelease\":false,\"assets\":[{\"name\":\"CafeLauncherWebRunner.exe\",\"state\":\"uploaded\",\"digest\":\"sha256:" + digest + "\",\"size\":" + size + ",\"browser_download_url\":\"https://github.com/fabjoncela/Cs-script/releases/download/cafelauncher-web-runner-v" + version + "/CafeLauncherWebRunner.exe\"}]}";
        return new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(json);
    }

    private static void OwnedRepairProofFixture()
    {
        const string version = "0.7.17";
        const string root = @"C:\CafeFixture\Runner";
        const string current = @"C:\CafeFixture\Runner\releases\0.7.17\CafeLauncherWebRunner.exe";
        const string prior = @"C:\CafeFixture\Runner\releases\0.7.16\CafeLauncherWebRunner.exe";
        string hint;
        Check(CafeLauncherWebRunner.IsExactManagedReadinessPath(current, root, version), "Exact upgraded image path rejected.");
        Check(CafeLauncherWebRunner.IsExactManagedReadinessPath(@"C:\CafeFixture\Runner\CafeLauncherWebRunner.exe", root, version), "Exact first setup path rejected.");
        Check(CafeLauncherWebRunner.TryGetManagedReadinessPathVersion(prior, root, out hint) && hint == "0.7.16", "Exact prior route not identified.");
        Check(!CafeLauncherWebRunner.IsExactManagedReadinessPath(prior, root, version), "Prior image accepted as current.");
        Check(!CafeLauncherWebRunner.TryGetManagedReadinessPathVersion(current, "relative", out hint), "Relative managed root admitted.");
        Check(!CafeLauncherWebRunner.TryGetManagedReadinessPathVersion(@"\\foreign\share\Runner\CafeLauncherWebRunner.exe", @"\\foreign\share\Runner", out hint), "Network root admitted.");
        foreach (string bad in new string[] { @"C:\CafeFixture\Runner\releases\0.7.17\nested\CafeLauncherWebRunner.exe", @"C:\CafeFixture\RunnerOther\CafeLauncherWebRunner.exe", @"C:\CafeFixture\Runner\releases\0.7.16\..\0.7.17\CafeLauncherWebRunner.exe", @"\\foreign\share\CafeLauncherWebRunner.exe", @"C:\CafeFixture\Runner\releases\00.7.17\CafeLauncherWebRunner.exe" })
            Check(!CafeLauncherWebRunner.TryGetManagedReadinessPathVersion(bad, root, out hint), "Foreign/noncanonical repair path accepted.");
        byte[] image = new byte[12000]; image[0] = 1;
        string digest;
        using (SHA256 hash = SHA256.Create()) digest = BitConverter.ToString(hash.ComputeHash(image)).Replace("-", "").ToLowerInvariant();
        string pin; int size;
        var fixture = ImmutableFixture(digest, image.Length);
        Check(CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, version, out pin, out size) && pin == digest && size == image.Length, "Immutable release API proof rejected.");
        using (var held = new MemoryStream(image, false)) Check(CafeLauncherWebRunner.ReadinessImageMatches(held, pin, size), "Verified held image rejected.");
        using (var held = new MemoryStream(image, false)) Check(!CafeLauncherWebRunner.ReadinessImageMatches(held, pin, size + 1), "Wrong-size held image accepted.");
        // A previous 0.7.16 registration requires separate exact immutable
        // proof for its own image, never the current 0.7.17 digest or metadata.
        byte[] previousImage = (byte[])image.Clone(); previousImage[0] = 16;
        string previousDigest;
        using (SHA256 hash = SHA256.Create()) previousDigest = BitConverter.ToString(hash.ComputeHash(previousImage)).Replace("-", "").ToLowerInvariant();
        string priorPin; int priorSize;
        var priorFixture = ImmutableFixture(previousDigest, previousImage.Length, "0.7.16");
        Check(CafeLauncherWebRunner.TryReadImmutableRunnerAsset(priorFixture, "0.7.16", out priorPin, out priorSize), "Prior immutable release proof rejected.");
        using (var held = new MemoryStream(previousImage, false)) Check(CafeLauncherWebRunner.ReadinessImageMatches(held, priorPin, priorSize), "Prior exact independent image rejected.");
        using (var held = new MemoryStream(previousImage, false)) Check(!CafeLauncherWebRunner.ReadinessImageMatches(held, pin, size), "Prior image matched current proof.");
        using (var held = new MemoryStream(image, false)) Check(!CafeLauncherWebRunner.ReadinessImageMatches(held, priorPin, priorSize), "Current image matched prior proof.");
        Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(priorFixture, version, out priorPin, out priorSize), "Prior proof accepted for current release.");
        Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(null, version, out pin, out size), "Unavailable release metadata admitted.");
        pin = digest; size = image.Length;
        image[0] = 2;
        using (var tampered = new MemoryStream(image, false)) Check(!CafeLauncherWebRunner.ReadinessImageMatches(tampered, pin, size), "Tampered held image accepted.");
        foreach (string key in new string[] { "immutable", "draft", "prerelease", "tag_name", "assets" })
        {
            fixture = ImmutableFixture(digest, image.Length); fixture.Remove(key);
            Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, version, out pin, out size), "Missing release proof field accepted.");
        }
        fixture = ImmutableFixture(digest, image.Length); fixture["immutable"] = false;
        Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, version, out pin, out size), "Mutable release accepted.");
        fixture = ImmutableFixture(digest, image.Length); fixture["immutable"] = "true";
        Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, version, out pin, out size), "Coerced immutable claim accepted.");
        fixture = ImmutableFixture(digest, image.Length); fixture["draft"] = true;
        Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, version, out pin, out size), "Draft accepted.");
        fixture = ImmutableFixture(digest, image.Length); fixture["prerelease"] = true;
        Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, version, out pin, out size), "Prerelease accepted.");
        fixture = ImmutableFixture(digest, image.Length);
        Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, "0.7.16", out pin, out size), "Different version proof accepted.");
        var asset = (Dictionary<string,object>)((System.Collections.IList)fixture["assets"])[0];
        foreach (string field in new string[] { "digest", "size", "state", "browser_download_url" })
        {
            fixture = ImmutableFixture(digest, image.Length); asset = (Dictionary<string,object>)((System.Collections.IList)fixture["assets"])[0]; asset[field] = "wrong";
            Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, version, out pin, out size), "Invalid asset proof accepted.");
        }
        fixture = ImmutableFixture(digest, image.Length); asset = (Dictionary<string,object>)((System.Collections.IList)fixture["assets"])[0]; fixture["assets"] = new object[] { asset, asset };
        Check(!CafeLauncherWebRunner.TryReadImmutableRunnerAsset(fixture, version, out pin, out size), "Duplicate executable proof accepted.");
        Console.WriteLine("PASS: immutable exact release proof, held image digest, canonical old/current managed paths and invalid metadata rejection.");
    }

    private static int Main(string[] args)
    {
        if (args.Length == 2 && args[0] == "--linger")
        {
            File.WriteAllText(args[1], "{\"schemaVersion\":1,\"state\":\"COMPLETED\",\"result\":{\"summary\":\"finished\",\"steps\":[],\"data\":{\"executionOutcomeKnown\":true}}}", new UTF8Encoding(false));
            Thread.Sleep(30000);
            return 0;
        }

        OwnedRepairProofFixture();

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
        string challenge = new string('A', 43), actual;
        string checkUri = "cafelauncher-check://v1/check/" + challenge;
        if (!CafeLauncherWebRunner.TryParseReadinessUri(checkUri, out actual) || actual != challenge ||
            CafeLauncherWebRunner.IsWarmupUri(checkUri))
            throw new Exception("Check-only URI is not independent of the old action/warmup scheme.");
        foreach (string invalid in new string[] {
            "cafelauncher://v1/check/" + challenge, "cafelauncher-check://v1/run/" + challenge,
            checkUri + "\n", checkUri + "?", checkUri + "#", checkUri + "/",
            "cafelauncher-check://other/check/" + challenge,
            "cafelauncher-check://user@v1/check/" + challenge,
            "cafelauncher-check://v1:80/check/" + challenge,
            "cafelauncher-check://v1/check/%41" + challenge.Substring(1),
            "cafelauncher-check://v1/check/" + challenge.Substring(1),
            "cafelauncher-check://v1/../check/" + challenge,
        })
            if (CafeLauncherWebRunner.TryParseReadinessUri(invalid, out actual) || actual != null)
                throw new Exception("Invalid readiness URI passed the exact raw grammar.");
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
        byte[] exactLfMarker = Encoding.UTF8.GetBytes(Encoding.UTF8.GetString(validated).Replace("\r\n", "\n"));
        if (!CafeLauncherWebRunner.LauncherSupportsAction(exactLfMarker, "do-all"))
            throw new Exception("Exact LF Do All marker must retain the same compatibility as CRLF.");
        byte[] nearLfMarker = Encoding.UTF8.GetBytes(Encoding.UTF8.GetString(exactLfMarker).Replace("# CAFE_WEB_DO_ALL_LOGFC_V1", "# CAFE_WEB_DO_ALL_LOGFC_V1_extra"));
        if (CafeLauncherWebRunner.LauncherSupportsAction(nearLfMarker, "do-all"))
            throw new Exception("Near-match LF Do All marker must not authorize the action.");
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

        TestCompletedResultStopsLingeringPowerShell();
        TestTimeoutDiagnosticReportsSafeLocalState();

        Console.WriteLine("PASS: GitHub blob/ETag validation, automatic newer-source selection, verified fallback cache, result-file recovery, safe timeout diagnostics, action detection, and tamper rejection.");
        return 0;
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
