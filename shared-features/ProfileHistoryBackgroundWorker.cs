using System;
using System.ComponentModel;
using System.IO;
using System.Net;
using System.Text;
public sealed class CafeProfileHistoryBackgroundWorker : BackgroundWorker {
    public string ResultText { get; private set; }
    public string ErrorText { get; private set; }
    public string RequestUri { get; private set; }
    public int HttpStatusCode { get; private set; }
    public object RequestContext { get; set; }
    private readonly Func<string, string, string, long> timingStart;
    private readonly Action<long, string, int> timingComplete;
    public CafeProfileHistoryBackgroundWorker(Func<string, string, string, long> start, Action<long, string, int> complete) {
        timingStart=start; timingComplete=complete;
        DoWork += delegate(object sender, DoWorkEventArgs e) {
            RequestUri=e.Argument as string;
            if(String.IsNullOrWhiteSpace(RequestUri)) throw new ArgumentException("Profile history URL is missing.");
            long id=timingStart("HTTP","Backend profile history",RequestUri); int status=0;
            try {
                var request=(HttpWebRequest)WebRequest.Create(RequestUri); request.Method="GET";
                request.UserAgent="CafeLauncher-ProfileHistory"; request.Accept="application/json";
                request.Timeout=15000; request.ReadWriteTimeout=15000;
                request.Headers[HttpRequestHeader.CacheControl]="no-cache";
                using(var response=(HttpWebResponse)request.GetResponse())
                using(var stream=response.GetResponseStream())
                using(var memory=new MemoryStream()) {
                    status=(int)response.StatusCode; HttpStatusCode=status; byte[] buffer=new byte[8192]; int read;
                    while((read=stream.Read(buffer,0,buffer.Length))>0) {
                        if(memory.Length+read>1048576) throw new InvalidDataException("Profile history exceeds the response size limit.");
                        memory.Write(buffer,0,read);
                    }
                    ResultText=new UTF8Encoding(false,true).GetString(memory.ToArray());
                }
                timingComplete(id,"Success",status);
            } catch(Exception error) {
                var web=error as WebException; var response=web==null?null:web.Response as HttpWebResponse;
                if(response!=null) using(response) { status=(int)response.StatusCode; HttpStatusCode=status; }
                timingComplete(id,"Failed",status); ErrorText=error.Message;
            }
        };
    }
}
