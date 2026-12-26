using System;
using System.ComponentModel;
using System.IO;
using System.Net;
using System.Text;

public sealed class CafeGraphicsHistoryBackgroundWorker : BackgroundWorker {
    public string WorkerName { get { return "GraphicsHistory"; } }
    public string ResultText { get; private set; }
    public string ErrorText { get; private set; }
    public string RequestUri { get; private set; }
    public int HttpStatusCode { get; private set; }
    public object RequestContext { get; set; }
    public string RateLimitRemaining { get; private set; }
    public string RateLimitLimit { get; private set; }
    public int WorkerThreadId { get; private set; }
    private readonly Func<string, string, string, long> timingStart;
    private readonly Action<long, string, int> timingComplete;
    private void CaptureRateLimit(HttpWebResponse response) {
        RateLimitRemaining = response.Headers["X-RateLimit-Remaining"];
        RateLimitLimit = response.Headers["X-RateLimit-Limit"];
    }
    public CafeGraphicsHistoryBackgroundWorker(Func<string, string, string, long> timingStart, Action<long, string, int> timingComplete) {
        this.timingStart = timingStart;
        this.timingComplete = timingComplete;
        DoWork += delegate(object sender, DoWorkEventArgs e) {
            WorkerThreadId = System.Threading.Thread.CurrentThread.ManagedThreadId;
            RequestUri = e.Argument as string;
            if (String.IsNullOrWhiteSpace(RequestUri)) throw new ArgumentException("Graphics history request URL is missing.");
            long timingId = timingStart("HTTP", "GitHub graphics history", RequestUri);
            int httpStatus = 0;
            try {
                var request = (HttpWebRequest)WebRequest.Create(RequestUri);
                request.Method = "GET";
                request.UserAgent = "CafeLauncher-Graphics-History";
                request.Accept = "application/vnd.github+json";
                request.Timeout = 12000;
                request.ReadWriteTimeout = 12000;
                request.Headers[HttpRequestHeader.CacheControl] = "no-cache";
                using (var response = (HttpWebResponse)request.GetResponse())
                using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8)) {
                    httpStatus = (int)response.StatusCode;
                    HttpStatusCode = httpStatus;
                    CaptureRateLimit(response);
                    ResultText = reader.ReadToEnd();
                }
                timingComplete(timingId, "Success", httpStatus);
            } catch (Exception error) {
                var webError = error as WebException;
                var response = webError == null ? null : webError.Response as HttpWebResponse;
                if (response != null) {
                    using (response) { httpStatus = (int)response.StatusCode; HttpStatusCode = httpStatus; CaptureRateLimit(response); }
                }
                timingComplete(timingId, "Failed", httpStatus);
                ErrorText = error.Message;
            }
        };
    }
}
