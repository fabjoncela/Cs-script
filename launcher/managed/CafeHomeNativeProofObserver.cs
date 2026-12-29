// Read-only diagnostic process observer. No raw output is retained or printed.
using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading.Tasks;

public static class CafeHomeNativeProofObserver
{
    public sealed class Receipt
    {
        public string Status;
        public int? ExitCode;
        public long StdoutBytes;
        public long StderrBytes;
        public int Milliseconds;
    }
    private sealed class DrainResult
    {
        public long Count;
        public bool Overflow;
    }
    // Windows CreateProcess argv quoting: preserve spaces, quotes, and
    // backslashes (including terminal backslashes); never invoke a shell.
    private static string Quote(string arg)
    {
        if (arg == null || arg.IndexOf('\0') >= 0) throw new ArgumentException();
        StringBuilder b = new StringBuilder("\"");
        int slashes = 0;
        foreach (char ch in arg)
        {
            if (ch == '\\') { slashes++; continue; }
            if (ch == '"') { b.Append('\\', slashes * 2 + 1); b.Append(ch); }
            else { b.Append('\\', slashes); b.Append(ch); }
            slashes = 0;
        }
        b.Append('\\', slashes * 2);
        b.Append('"');
        return b.ToString();
    }
    private static async Task<DrainResult> Drain(Stream stream, int limit)
    {
        byte[] scratch = new byte[8192];
        DrainResult r = new DrainResult();
        try
        {
            for (;;)
            {
                int n = await stream.ReadAsync(scratch, 0, scratch.Length).ConfigureAwait(false);
                if (n == 0) return r;
                r.Count += n;
                if (r.Count > limit) { r.Overflow = true; return r; }
            }
        }
        finally { Array.Clear(scratch, 0, scratch.Length); }
    }
    private static bool TryTerminate(Process p)
    {
        try { if (!p.HasExited) p.Kill(); return p.WaitForExit(3000); }
        catch { return false; }
    }
    private static Receipt Run(string exe, string[] args, int timeoutMs, int byteLimit)
    {
        Receipt r = new Receipt { Status = "LaunchRefused" };
        Stopwatch timer = Stopwatch.StartNew();
        Process p = null;
        Task<DrainResult> output = null, errors = null;
        bool started = false;
        try
        {
            ProcessStartInfo info = new ProcessStartInfo();
            info.FileName = exe;
            info.Arguments = String.Join(" ", Array.ConvertAll(args, Quote));
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            info.RedirectStandardOutput = true;
            info.RedirectStandardError = true;
            info.RedirectStandardInput = true;
            p = new Process { StartInfo = info };
            started = p.Start();
            if (!started) return r;
            p.StandardInput.Close();
            output = Drain(p.StandardOutput.BaseStream, byteLimit);
            errors = Drain(p.StandardError.BaseStream, byteLimit);
            // Both byte pipes drain concurrently; poll exit and drain state.
            // Bound capture memory, native execution and post-exit EOF wait.
            for (;;)
            {
                if (output.IsFaulted || errors.IsFaulted)
                { r.Status = "CaptureRefused"; break; }
                if ((output.IsCompleted && output.Result.Overflow) ||
                    (errors.IsCompleted && errors.Result.Overflow))
                { r.Status = "OutputLimit"; break; }
                if (p.HasExited && output.IsCompleted && errors.IsCompleted)
                {
                    r.ExitCode = p.ExitCode;
                    r.StdoutBytes = output.Result.Count;
                    r.StderrBytes = errors.Result.Count;
                    if (r.ExitCode.Value != 0) r.Status = "NativeExitNonzero";
                    else if (r.StdoutBytes == 0 && r.StderrBytes == 0) r.Status = "OutputEmpty";
                    else r.Status = r.StderrBytes > 0 ? "SuccessWithStderr" : "Success";
                    return r;
                }
                if (timer.ElapsedMilliseconds >= timeoutMs)
                { r.Status = "DeadlineObserved"; break; }
                System.Threading.Thread.Sleep(15);
            }
        }
        catch { if (started) r.Status = "CaptureRefused"; }
        finally
        {
            if (p != null)
            {
                if (started)
                {
                    // On refusal terminate exactly the child we launched,
                    // not unrelated processes. EOF may remain unavailable;
                    // outer hosted timeout is the final job bound.
                    if (!r.ExitCode.HasValue)
                    {
                        if (!TryTerminate(p)) r.Status = "CleanupUnconfirmed";
                        try { p.StandardOutput.Close(); p.StandardError.Close(); } catch {}
                        if (output != null && errors != null)
                        {
                            try { if (!Task.WaitAll(new Task[] { output, errors }, 3000)) r.Status = "CleanupUnconfirmed"; }
                            catch (AggregateException) { /* closed streams can fault; no raw error */ }
                        }
                        if (output != null && output.Status == TaskStatus.RanToCompletion)
                            r.StdoutBytes = output.Result.Count;
                        if (errors != null && errors.Status == TaskStatus.RanToCompletion)
                            r.StderrBytes = errors.Result.Count;
                    }
                }
                p.Dispose();
            }
            timer.Stop();
            r.Milliseconds = (int)Math.Min(300000L, timer.ElapsedMilliseconds);
        }
        return r;
    }
    // Exactly two known independent proof calls; either both run concurrently
    // or each runs in order. All children return before the observer returns.
    public static Receipt[] Observe(string exe, string[][] args, bool serial, int timeoutMs, int byteLimit)
    {
        if (args == null || args.Length != 2 || timeoutMs < 100 || timeoutMs > 45000 ||
            byteLimit < 8192 || byteLimit > 4194304) throw new ArgumentException("Diagnostic bounds rejected.");
        Receipt[] r = new Receipt[2];
        if (serial)
        {
            r[0] = Run(exe, args[0], timeoutMs, byteLimit);
            r[1] = Run(exe, args[1], timeoutMs, byteLimit);
        }
        else
        {
            Task<Receipt> first = Task.Run(() => Run(exe, args[0], timeoutMs, byteLimit));
            Task<Receipt> second = Task.Run(() => Run(exe, args[1], timeoutMs, byteLimit));
            Task.WaitAll(first, second);
            r[0] = first.Result; r[1] = second.Result;
        }
        return r;
    }
}
