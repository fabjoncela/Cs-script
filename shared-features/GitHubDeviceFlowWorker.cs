using System;
using System.ComponentModel;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;

[DataContract]
public sealed class CafeGitHubRepositoryPermissions {
    [DataMember(Name="push")] public bool Push { get; set; }
}

[DataContract]
public sealed class CafeGitHubResponse {
    [DataMember(Name="device_code")] public string DeviceCode { get; set; }
    [DataMember(Name="user_code")] public string UserCode { get; set; }
    [DataMember(Name="verification_uri")] public string VerificationUri { get; set; }
    [DataMember(Name="expires_in")] public int ExpiresIn { get; set; }
    [DataMember(Name="interval")] public int Interval { get; set; }
    [DataMember(Name="error")] public string Error { get; set; }
    [DataMember(Name="access_token")] public string AccessToken { get; set; }
    [DataMember(Name="login")] public string Login { get; set; }
    [DataMember(Name="full_name")] public string FullName { get; set; }
    [DataMember(Name="permissions")] public CafeGitHubRepositoryPermissions Permissions { get; set; }
}

public sealed class CafeGitHubDeviceFlowWorker : BackgroundWorker {
    private readonly string clientId;
    private readonly string repository;
    private readonly Func<string, string, string, long> timingStart;
    private readonly Action<long, string, int> timingComplete;
    public string UserCode { get; private set; }
    public string VerificationUri { get; private set; }
    public string AuthenticatedLogin { get; private set; }
    public string AccessToken { get; private set; }
    public string ErrorText { get; private set; }
    public string RateLimitRemaining { get; private set; }
    public string RateLimitLimit { get; private set; }

    public CafeGitHubDeviceFlowWorker(string clientId, string repository, Func<string, string, string, long> timingStart, Action<long, string, int> timingComplete) {
        this.clientId = clientId;
        this.repository = repository;
        this.timingStart = timingStart;
        this.timingComplete = timingComplete;
        WorkerReportsProgress = true;
        WorkerSupportsCancellation = true;
        DoWork += RunDeviceFlow;
    }

    public string TakeAccessToken() {
        string token = AccessToken;
        AccessToken = null;
        return token;
    }

    public void ClearAccessToken() { AccessToken = null; }

    private void CaptureRateLimit(HttpWebResponse response) {
        RateLimitRemaining = response.Headers["X-RateLimit-Remaining"];
        RateLimitLimit = response.Headers["X-RateLimit-Limit"];
    }

    private static CafeGitHubResponse ReadJson(HttpWebResponse response) {
        using (var stream = response.GetResponseStream())
            return (CafeGitHubResponse)new DataContractJsonSerializer(typeof(CafeGitHubResponse)).ReadObject(stream);
    }

    private static CafeGitHubResponse Request(string url, string method, string[,] form, string token, CafeGitHubDeviceFlowWorker owner) {
        long timingId = owner.timingStart("HTTP", "GitHub device sign-in request", url);
        int httpStatus = 0;
        try {
        var request = (HttpWebRequest)WebRequest.Create(url);
        request.Method = method;
        request.UserAgent = "CafeLauncher-GitHub-Device-Login";
        bool isApi = url.StartsWith("https://api.github.com/", StringComparison.OrdinalIgnoreCase);
        request.Accept = isApi ? "application/vnd.github+json" : "application/json";
        if (isApi) request.Headers["X-GitHub-Api-Version"] = "2022-11-28";
        request.Timeout = 12000;
        request.ReadWriteTimeout = 12000;
        if (!String.IsNullOrEmpty(token)) request.Headers[HttpRequestHeader.Authorization] = "Bearer " + token;
        if (form != null) {
            request.ContentType = "application/x-www-form-urlencoded";
            var pairs = new string[form.GetLength(0)];
            for (int i=0;i<form.GetLength(0);i++)
                pairs[i] = Uri.EscapeDataString(form[i,0]) + "=" + Uri.EscapeDataString(form[i,1]);
            byte[] bytes = Encoding.UTF8.GetBytes(String.Join("&", pairs));
            request.ContentLength = bytes.Length;
            using (var stream = request.GetRequestStream()) stream.Write(bytes, 0, bytes.Length);
        }
        try {
            using (var response = (HttpWebResponse)request.GetResponse()) {
                httpStatus = (int)response.StatusCode;
                if (isApi && owner != null) owner.CaptureRateLimit(response);
                var result = ReadJson(response);
                owner.timingComplete(timingId, "Success", httpStatus);
                return result;
            }
        } catch (WebException error) {
            var response = error.Response as HttpWebResponse;
            if (isApi && owner != null && response != null) {
                using (response) { httpStatus = (int)response.StatusCode; owner.CaptureRateLimit(response); }
            } else if (response != null) {
                using (response) { httpStatus = (int)response.StatusCode; }
            }
            throw;
        }
        } catch (Exception) {
            owner.timingComplete(timingId, "Failed", httpStatus);
            throw;
        }
    }

    private void RunDeviceFlow(object sender, DoWorkEventArgs e) {
        try {
            var form = new string[,] { { "client_id", clientId }, { "scope", "offline_access" } };
            var code = Request("https://github.com/login/device/code", "POST", form, null, this);
            string deviceCode = code.DeviceCode;
            UserCode = code.UserCode;
            VerificationUri = code.VerificationUri;
            int expires = code.ExpiresIn;
            int interval = Math.Max(1, code.Interval);
            if (String.IsNullOrEmpty(deviceCode) || String.IsNullOrEmpty(UserCode) ||
                VerificationUri != "https://github.com/login/device" || expires < 1 || expires > 1800)
                throw new InvalidOperationException("GitHub returned an invalid device-login response.");
            ReportProgress(1, new string[] { VerificationUri, UserCode });

            var deadline = DateTime.UtcNow.AddSeconds(expires);
            while (DateTime.UtcNow < deadline) {
                int waitMs = interval * 1000;
                while (waitMs > 0) {
                    if (CancellationPending) { e.Cancel = true; return; }
                    int slice = Math.Min(waitMs, 250);
                    Thread.Sleep(slice);
                    waitMs -= slice;
                }
                var tokenForm = new string[,] {
                    { "client_id", clientId },
                    { "device_code", deviceCode },
                    { "grant_type", "urn:ietf:params:oauth:grant-type:device_code" }
                };
                var result = Request("https://github.com/login/oauth/access_token", "POST", tokenForm, null, this);
                string error = result.Error;
                if (error == "authorization_pending") continue;
                if (error == "slow_down") { interval += 5; continue; }
                if (!String.IsNullOrEmpty(error)) throw new InvalidOperationException("GitHub sign-in failed: " + error.Replace('_', ' ') + ".");
                string token = result.AccessToken;
                if (String.IsNullOrEmpty(token)) throw new InvalidOperationException("GitHub did not return an access token.");
                if (result.ExpiresIn < 1)
                    throw new InvalidOperationException("GitHub did not issue an expiring token. Enable token expiration for the GitHub App and try again.");

                var user = Request("https://api.github.com/user", "GET", null, token, this);
                AuthenticatedLogin = user.Login;
                if (String.IsNullOrEmpty(AuthenticatedLogin)) throw new InvalidOperationException("Could not verify the GitHub account returned by sign-in.");
                // Confirm this account can at least access the exact repository before returning the token.
                var repo = Request("https://api.github.com/repos/" + repository, "GET", null, token, this);
                if (!String.Equals(repo.FullName, repository, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("The signed-in account cannot access the CafeLauncher repository.");
                if (repo.Permissions == null || !repo.Permissions.Push)
                    throw new InvalidOperationException("The signed-in account does not have verified write access to the CafeLauncher repository. Grant it repository write access and try again.");
                if (CancellationPending) { e.Cancel = true; return; }
                AccessToken = token;
                return;
            }
            throw new TimeoutException("The GitHub device code expired. Start sign-in again.");
        } catch (Exception error) {
            ErrorText = error.Message;
        }
    }
}