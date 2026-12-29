// Managed attested payload only; static, nonactivating native artwork.
// No new process, compiler call, GUI Form, message pumping or main-thread wait.
public static class CafeManagedFcSplash {
    private const int Popup=unchecked((int)0x80000000), Tool=0x80, NoActivate=0x08000000, Transparent=0x20, Layered=0x80000;
    private static int started,paintCount,clipKind;private static volatile bool cancelled,finished;
    private static System.Func<bool> dismiss;private static bool immediate;
    private static System.IntPtr owner,window;
    private delegate System.IntPtr WindowProc(System.IntPtr h,uint m,System.IntPtr w,System.IntPtr l);
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential,CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
    private struct WC {public uint cb,style;public WindowProc proc;public int clsExtra,wndExtra;public System.IntPtr instance,icon,cursor,background;public string menu,name;public System.IntPtr smallIcon;}
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]private struct RECT {public int left,top,right,bottom;}
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]private struct PAINT {public System.IntPtr dc;public int erase;public RECT rect;public int restore,inc;[System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValArray,SizeConst=32)]public byte[] reserved;}
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]private struct MSG {public System.IntPtr hwnd;public uint msg;public System.IntPtr w,l;public uint time;public int x,y;public uint lPrivate;}
    [System.Runtime.InteropServices.DllImport("kernel32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern System.IntPtr GetModuleHandle(string name);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern ushort RegisterClassEx(ref WC wc);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern bool UnregisterClass(string cls,System.IntPtr instance);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern System.IntPtr CreateWindowEx(int ex,string cls,string title,int style,int x,int y,int w,int h,System.IntPtr owner,System.IntPtr menu,System.IntPtr inst,System.IntPtr param);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern System.IntPtr DefWindowProc(System.IntPtr h,uint m,System.IntPtr w,System.IntPtr l);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool DestroyWindow(System.IntPtr hwnd);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool ShowWindow(System.IntPtr hwnd,int cmd);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool InvalidateRect(System.IntPtr h,System.IntPtr rect,bool erase);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool UpdateWindow(System.IntPtr h);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern System.IntPtr BeginPaint(System.IntPtr h,out PAINT p);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool EndPaint(System.IntPtr h,ref PAINT p);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern System.IntPtr SetTimer(System.IntPtr h,System.IntPtr id,uint ms,System.IntPtr cb);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool KillTimer(System.IntPtr h,System.IntPtr id);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern int GetMessage(out MSG msg,System.IntPtr h,uint min,uint max);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool TranslateMessage(ref MSG msg);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern System.IntPtr DispatchMessage(ref MSG msg);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern void PostQuitMessage(int code);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern int GetSystemMetrics(int i);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool SetLayeredWindowAttributes(System.IntPtr h,uint color,byte alpha,uint flags);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern int SetWindowRgn(System.IntPtr h,System.IntPtr region,bool redraw);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern System.IntPtr CreateRoundRectRgn(int l,int t,int r,int b,int w,int h);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern System.IntPtr CreateSolidBrush(uint color);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern System.IntPtr CreatePen(int style,int width,uint color);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern System.IntPtr SelectObject(System.IntPtr dc,System.IntPtr obj);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern System.IntPtr GetStockObject(int id);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool DeleteObject(System.IntPtr obj);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern int GetClipBox(System.IntPtr dc,out RECT r);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool RoundRect(System.IntPtr dc,int l,int t,int r,int b,int w,int h);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool Ellipse(System.IntPtr dc,int l,int t,int r,int b);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool Arc(System.IntPtr dc,int l,int t,int r,int b,int xs,int ys,int xe,int ye);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool MoveToEx(System.IntPtr dc,int x,int y,System.IntPtr old);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool LineTo(System.IntPtr dc,int x,int y);
    private static uint RGB(int r,int g,int b){return (uint)(r|(g<<8)|(b<<16));}
    public static void Start(){StartCore(null,false);}
    // The independently trusted native controller can display the same art
    // before its own staging/proof work; the held runtime's existing call
    // remains the fallback (including its quick-launch suppression).
    public static void StartEarly(System.Func<bool> stop){if(stop!=null)StartCore(stop,true);}
    private static void StartCore(System.Func<bool> stop,bool early){
        if(System.Threading.Interlocked.Exchange(ref started,1)!=0||cancelled)return;
        dismiss=stop;immediate=early;
        try{var thread=new System.Threading.Thread(Run);thread.IsBackground=true;thread.Start();}catch{finished=true;}
    }
    public static void Cancel(){if(!finished)cancelled=true;}
    private static bool DismissRequested(){
        if(cancelled)return true;
        try{return dismiss!=null&&dismiss();}catch{return true;}
    }
    private static void Run(){
        string cls=null;System.IntPtr instance=System.IntPtr.Zero;ushort registered=0;WindowProc proc=null;
        // Suppress very brief loads, and never hold the dashboard for a minimum duration.
        try{
            if(!immediate)System.Threading.Thread.Sleep(100);if(DismissRequested())return;
            cls="CafeFcSplash"+System.Guid.NewGuid().ToString("n");instance=GetModuleHandle(null);
            var limit=System.Diagnostics.Stopwatch.StartNew();
            proc=delegate(System.IntPtr h,uint m,System.IntPtr w,System.IntPtr l){
                if(m==15){PAINT ps;System.IntPtr dc=BeginPaint(h,out ps);try{if(dc!=System.IntPtr.Zero&&!DismissRequested()&&Draw(dc))System.Threading.Interlocked.Increment(ref paintCount);else PostQuitMessage(0);}catch{PostQuitMessage(0);}finally{EndPaint(h,ref ps);}return System.IntPtr.Zero;}
                if(m==0x84)return new System.IntPtr(-1); // HTTRANSPARENT
                if(m==0x21)return new System.IntPtr(3); // MA_NOACTIVATE
                if(m==0x113&&(DismissRequested()||limit.ElapsedMilliseconds>=5000)){KillTimer(h,w);PostQuitMessage(0);return System.IntPtr.Zero;}
                return DefWindowProc(h,m,w,l);
            };
            var wc=new WC{cb=(uint)System.Runtime.InteropServices.Marshal.SizeOf(typeof(WC)),instance=instance,proc=proc,name=cls};
            registered=RegisterClassEx(ref wc);if(registered==0)return;
            owner=CreateWindowEx(Tool|NoActivate,"STATIC","",Popup,0,0,1,1,System.IntPtr.Zero,System.IntPtr.Zero,instance,System.IntPtr.Zero);if(owner==System.IntPtr.Zero)return;
            window=CreateWindowEx(Tool|NoActivate|Transparent|Layered,cls,"FC",Popup|0x08000000,(GetSystemMetrics(0)-152)/2,(GetSystemMetrics(1)-100)/2,152,100,owner,System.IntPtr.Zero,instance,System.IntPtr.Zero);if(window==System.IntPtr.Zero)return;
            System.IntPtr region=CreateRoundRectRgn(0,0,152,100,22,22);
            if(region==System.IntPtr.Zero)return;
            if(SetWindowRgn(window,region,false)==0){DeleteObject(region);return;}
            if(!SetLayeredWindowAttributes(window,0,239,2)||DismissRequested())return;
            ShowWindow(window,4);if(DismissRequested())return;InvalidateRect(window,System.IntPtr.Zero,true);if(!UpdateWindow(window))return;
            if(SetTimer(window,new System.IntPtr(1),25,System.IntPtr.Zero)==System.IntPtr.Zero)return;
            MSG msg;while(GetMessage(out msg,System.IntPtr.Zero,0,0)>0){TranslateMessage(ref msg);DispatchMessage(ref msg);}
            System.GC.KeepAlive(proc);
        }catch{}finally{
            try{if(window!=System.IntPtr.Zero)DestroyWindow(window);}catch{}
            try{if(owner!=System.IntPtr.Zero)DestroyWindow(owner);}catch{}
            try{if(registered!=0)UnregisterClass(cls,instance);}catch{}finally{System.GC.KeepAlive(proc);finished=true;}
        }
    }
    private static bool Draw(System.IntPtr dc){
        RECT clip;clipKind=GetClipBox(dc,out clip);if(clipKind<2)return false;
        System.IntPtr backdrop=CreateSolidBrush(RGB(24,29,38)),border=CreatePen(0,1,RGB(95,110,130)),ink=CreatePen(0,2,RGB(245,250,255));
        System.IntPtr firstPen=System.IntPtr.Zero,firstBrush=System.IntPtr.Zero;
        try{
            if(backdrop==System.IntPtr.Zero||border==System.IntPtr.Zero||ink==System.IntPtr.Zero)return false;
            firstPen=SelectObject(dc,border);firstBrush=SelectObject(dc,backdrop);
            bool ok=RoundRect(dc,0,0,152,100,22,22);SelectObject(dc,GetStockObject(5));SelectObject(dc,ink);
            ok=Ellipse(dc,52,26,100,74)&&ok;
            ok=MoveToEx(dc,65,61,System.IntPtr.Zero)&&LineTo(dc,65,40)&&LineTo(dc,78,40)&&ok;
            ok=MoveToEx(dc,65,50,System.IntPtr.Zero)&&LineTo(dc,76,50)&&ok;
            ok=Arc(dc,78,44,90,62,89,47,89,59)&&ok;
            return ok;
        }finally{
            if(firstPen!=System.IntPtr.Zero)SelectObject(dc,firstPen);if(firstBrush!=System.IntPtr.Zero)SelectObject(dc,firstBrush);
            if(backdrop!=System.IntPtr.Zero)DeleteObject(backdrop);if(border!=System.IntPtr.Zero)DeleteObject(border);if(ink!=System.IntPtr.Zero)DeleteObject(ink);
        }
    }
}
