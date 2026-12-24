using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace CafeHostedFixture {
    // Hosted disposable test only. No arbitrary commands, jobs, or request dumps.
    public sealed class NoJobTlsFixture : IDisposable {
        readonly TcpListener listener;
        readonly X509Certificate2 cert;
        readonly string hostname, token;
        readonly Thread thread;
        volatile bool stopping;
        int accepted, rejected;
        public int Port { get { return ((IPEndPoint)listener.LocalEndpoint).Port; } }
        public int Accepted { get { return Interlocked.CompareExchange(ref accepted,0,0); } }
        public int Rejected { get { return Interlocked.CompareExchange(ref rejected,0,0); } }
        public NoJobTlsFixture(string hostname, string token, X509Certificate2 cert) {
            if(!Regex.IsMatch(hostname,@"\Acafe-hosted-fixture-[a-f0-9]{32}\.invalid\.ts\.net\z") ||
                !Regex.IsMatch(token,@"\A[A-Za-z0-9_-]{43}\z") || cert == null || !cert.HasPrivateKey) throw new ArgumentException("Fixture identity");
            this.hostname=hostname; this.token=token; this.cert=cert;
            listener=new TcpListener(IPAddress.Loopback,0);
            listener.Start(2);
            thread=new Thread(Run); thread.IsBackground=true; thread.Start();
        }
        public static bool IsNoJobRequest(string header, string host, string token, string body) {
            if(header==null || header.Length>8192 || body==null || body.Length>4096) return false;
            string[] lines=header.Split(new string[]{"\r\n"},StringSplitOptions.None);
            if(lines.Length<4 || lines[0]!="POST /device/v2/poll HTTP/1.1") return false;
            Dictionary<string,string> fields=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
            for(int i=1;i<lines.Length;i++) {
                if(lines[i].Length==0)continue;
                int colon=lines[i].IndexOf(':');
                if(colon<=0 || fields.ContainsKey(lines[i].Substring(0,colon)))return false;
                fields.Add(lines[i].Substring(0,colon),lines[i].Substring(colon+1).Trim());
            }
            string h,a,l,t;
            int length;
            return fields.TryGetValue("Host",out h) && h==host &&
                fields.TryGetValue("Authorization",out a) && a=="Bearer "+token &&
                fields.TryGetValue("Content-Type",out t) && t=="application/json" &&
                fields.TryGetValue("Content-Length",out l) && Int32.TryParse(l,out length) && length==Encoding.UTF8.GetByteCount(body) &&
                !fields.ContainsKey("Transfer-Encoding") &&
                (body=="{\"ready\":false,\"allowed\":[]}" || body=="{\"allowed\":[],\"ready\":false}");
        }
        static string Header(SslStream stream) {
            List<byte> bytes=new List<byte>();
            while(bytes.Count<8192){
                int b=stream.ReadByte(); if(b<0)throw new IOException("header ended");
                if(b>127)throw new IOException("header encoding");
                bytes.Add((byte)b);int n=bytes.Count;
                if(n>=4 && bytes[n-4]==13 && bytes[n-3]==10 && bytes[n-2]==13 && bytes[n-1]==10)return Encoding.ASCII.GetString(bytes.ToArray());
            }
            throw new IOException("header bound");
        }
        static void Send(SslStream stream,string status,string body){
            byte[] data=Encoding.ASCII.GetBytes("HTTP/1.1 "+status+"\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: "+Encoding.ASCII.GetByteCount(body)+"\r\n\r\n"+body);
            stream.Write(data,0,data.Length);stream.Flush();
        }
        void Run(){
            while(!stopping){
                TcpClient client=null;
                try{
                    client=listener.AcceptTcpClient();
                    client.ReceiveTimeout=5000;client.SendTimeout=5000;
                    using(SslStream stream=new SslStream(client.GetStream(),false)){
                        stream.AuthenticateAsServer(cert,false,SslProtocols.Tls12,false);
                        stream.ReadTimeout=5000;stream.WriteTimeout=5000;
                        string header=Header(stream);
                        Match match=Regex.Match(header,@"(?im)^Content-Length: *([0-9]{1,4})\r$");
                        int length;
                        if(!match.Success || !Int32.TryParse(match.Groups[1].Value,out length) || length<1 || length>4096)throw new IOException("body bound");
                        if(Regex.IsMatch(header,@"(?im)^Expect: *100-continue\r$")){
                            byte[] interim=Encoding.ASCII.GetBytes("HTTP/1.1 100 Continue\r\n\r\n");
                            stream.Write(interim,0,interim.Length);stream.Flush();
                        }
                        byte[] body=new byte[length];int offset=0;
                        while(offset<body.Length){int n=stream.Read(body,offset,body.Length-offset);if(n<1)throw new IOException("body ended");offset+=n;}
                        if(IsNoJobRequest(header,hostname+":"+Port,token,Encoding.UTF8.GetString(body))){
                            Interlocked.Increment(ref accepted);
                            Send(stream,"200 OK","{\"job\":null,\"session_controls_v1\":false,\"shutdown_v1\":false}");
                        }else{
                            Interlocked.Increment(ref rejected);Send(stream,"403 Forbidden","{\"error\":\"fixture refusal\"}");
                        }
                    }
                }catch{if(!stopping)Interlocked.Increment(ref rejected);}
                finally{if(client!=null)client.Close();}
            }
        }
        public void Dispose(){stopping=true;listener.Stop();thread.Join(6000);}
    }
}
