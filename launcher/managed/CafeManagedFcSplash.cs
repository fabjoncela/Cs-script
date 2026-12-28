// Managed attested payload only; static, nonactivating native artwork.
// No new process, compiler call, GUI Form, message pumping or main-thread wait.
public static class CafeManagedFcSplash {
    private const int Popup=unchecked((int)0x80000000), Tool=0x80, NoActivate=0x08000000, Transparent=0x20, Layered=0x80000;
    private static int started,paintCount,clipKind;private static volatile bool cancelled,finished;
    private static IntPtr owner,window;
    private delegate IntPtr WindowProc(IntPtr h,uint m,IntPtr w,IntPtr l);
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential,CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
    private struct WC {public uint cb,style;public WindowProc proc;public int clsExtra,wndExtra;public IntPtr instance,icon,cursor,background;public string menu,name;public IntPtr smallIcon;}
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]private struct RECT {public int left,top,right,bottom;}
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]private struct PAINT {public IntPtr dc;public int erase;public RECT rect;public int restore,inc;[System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValArray,SizeConst=32)]public byte[] reserved;}
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]private struct MSG {public IntPtr hwnd;public uint msg;public IntPtr w,l;public uint time;public int x,y;public uint lPrivate;}
    [System.Runtime.InteropServices.DllImport("kernel32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern IntPtr GetModuleHandle(string name);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern ushort RegisterClassEx(ref WC wc);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern bool UnregisterClass(string cls,IntPtr instance);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern IntPtr CreateWindowEx(int ex,string cls,string title,int style,int x,int y,int w,int h,IntPtr owner,IntPtr menu,IntPtr inst,IntPtr param);
    [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]private static extern IntPtr DefWindowProc(IntPtr h,uint m,IntPtr w,IntPtr l);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool DestroyWindow(IntPtr hwnd);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool ShowWindow(IntPtr hwnd,int cmd);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool InvalidateRect(IntPtr h,IntPtr rect,bool erase);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool UpdateWindow(IntPtr h);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern IntPtr BeginPaint(IntPtr h,out PAINT p);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool EndPaint(IntPtr h,ref PAINT p);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern IntPtr SetTimer(IntPtr h,IntPtr id,uint ms,IntPtr cb);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool KillTimer(IntPtr h,IntPtr id);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern int GetMessage(out MSG msg,IntPtr h,uint min,uint max);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool TranslateMessage(ref MSG msg);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern IntPtr DispatchMessage(ref MSG msg);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern void PostQuitMessage(int code);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern int GetSystemMetrics(int i);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern bool SetLayeredWindowAttributes(IntPtr h,uint color,byte alpha,uint flags);
    [System.Runtime.InteropServices.DllImport("user32.dll")]private static extern int SetWindowRgn(IntPtr h,IntPtr region,bool redraw);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern IntPtr CreateRoundRectRgn(int l,int t,int r,int b,int w,int h);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern IntPtr CreateSolidBrush(uint color);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern IntPtr CreatePen(int style,int width,uint color);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern IntPtr SelectObject(IntPtr dc,IntPtr obj);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern IntPtr GetStockObject(int id);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool DeleteObject(IntPtr obj);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern int GetClipBox(IntPtr dc,out RECT r);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool RoundRect(IntPtr dc,int l,int t,int r,int b,int w,int h);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool Ellipse(IntPtr dc,int l,int t,int r,int b);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool Arc(IntPtr dc,int l,int t,int r,int b,int xs,int ys,int xe,int ye);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool MoveToEx(IntPtr dc,int x,int y,IntPtr old);
    [System.Runtime.InteropServices.DllImport("gdi32.dll")]private static extern bool LineTo(IntPtr dc,int x,int y);
    private static uint RGB(int r,int g,int b){return (uint)(r|(g<<8)|(b<<16));}
    public static void Start(){
        if(System.Threading.Interlocked.Exchange(ref started,1)!=0||cancelled)return;
        try{var thread=new System.Threading.Thread(Run);thread.IsBackground=true;thread.Start();}catch{finished=true;}
    }
    public static void Cancel(){if(!finished)cancelled=true;}
    private static void Run(){
        string cls=null;IntPtr instance=IntPtr.Zero;ushort registered=0;WindowProc proc=null;
        // Suppress very brief loads, and never hold the dashboard for a minimum duration.
        try{
            System.Threading.Thread.Sleep(100);if(cancelled)return;
            cls="CafeFcSplash"+Guid.NewGuid().ToString("n");instance=GetModuleHandle(null);
            var limit=System.Diagnostics.Stopwatch.StartNew();
            proc=delegate(IntPtr h,uint m,IntPtr w,IntPtr l){
                if(m==15){PAINT ps;IntPtr dc=BeginPaint(h,out ps);try{if(dc!=IntPtr.Zero&&!cancelled&&Draw(dc))System.Threading.Interlocked.Increment(ref paintCount);else PostQuitMessage(0);}catch{PostQuitMessage(0);}finally{EndPaint(h,ref ps);}return IntPtr.Zero;}
                if(m==0x84)return new IntPtr(-1); // HTTRANSPARENT
                if(m==0x21)return new IntPtr(3); // MA_NOACTIVATE
                if(m==0x113&&(cancelled||limit.ElapsedMilliseconds>=5000)){KillTimer(h,w);PostQuitMessage(0);return IntPtr.Zero;}
                return DefWindowProc(h,m,w,l);
            };
            var wc=new WC{cb=(uint)System.Runtime.InteropServices.Marshal.SizeOf(typeof(WC)),instance=instance,proc=proc,name=cls};
            registered=RegisterClassEx(ref wc);if(registered==0)return;
            owner=CreateWindowEx(Tool|NoActivate,"STATIC","",Popup,0,0,1,1,IntPtr.Zero,IntPtr.Zero,instance,IntPtr.Zero);if(owner==IntPtr.Zero)return;
            window=CreateWindowEx(Tool|NoActivate|Transparent|Layered,cls,"FC",Popup|0x08000000,(GetSystemMetrics(0)-152)/2,(GetSystemMetrics(1)-100)/2,152,100,owner,IntPtr.Zero,instance,IntPtr.Zero);if(window==IntPtr.Zero)return;
            IntPtr region=CreateRoundRectRgn(0,0,152,100,22,22);
            if(region==IntPtr.Zero)return;
            if(SetWindowRgn(window,region,false)==0){DeleteObject(region);return;}
            if(!SetLayeredWindowAttributes(window,0,239,2)||cancelled)return;
            ShowWindow(window,4);if(cancelled)return;InvalidateRect(window,IntPtr.Zero,true);if(!UpdateWindow(window))return;
            if(SetTimer(window,new IntPtr(1),25,IntPtr.Zero)==IntPtr.Zero)return;
            MSG msg;while(GetMessage(out msg,IntPtr.Zero,0,0)>0){TranslateMessage(ref msg);DispatchMessage(ref msg);}
            GC.KeepAlive(proc);
        }catch{}finally{
            try{if(window!=IntPtr.Zero)DestroyWindow(window);}catch{}
            try{if(owner!=IntPtr.Zero)DestroyWindow(owner);}catch{}
            try{if(registered!=0)UnregisterClass(cls,instance);}catch{}finally{GC.KeepAlive(proc);finished=true;}
        }
    }
    private static bool Draw(IntPtr dc){
        RECT clip;clipKind=GetClipBox(dc,out clip);if(clipKind<2)return false;
        IntPtr backdrop=CreateSolidBrush(RGB(24,29,38)),border=CreatePen(0,1,RGB(95,110,130)),ink=CreatePen(0,2,RGB(245,250,255));
        IntPtr firstPen=IntPtr.Zero,firstBrush=IntPtr.Zero;
        try{
            if(backdrop==IntPtr.Zero||border==IntPtr.Zero||ink==IntPtr.Zero)return false;
            firstPen=SelectObject(dc,border);firstBrush=SelectObject(dc,backdrop);
            bool ok=RoundRect(dc,0,0,152,100,22,22);SelectObject(dc,GetStockObject(5));SelectObject(dc,ink);
            ok=Ellipse(dc,52,26,100,74)&&ok;
            ok=MoveToEx(dc,65,61,IntPtr.Zero)&&LineTo(dc,65,40)&&LineTo(dc,78,40)&&ok;
            ok=MoveToEx(dc,65,50,IntPtr.Zero)&&LineTo(dc,76,50)&&ok;
            ok=Arc(dc,78,44,90,62,89,47,89,59)&&ok;
            return ok;
        }finally{
            if(firstPen!=IntPtr.Zero)SelectObject(dc,firstPen);if(firstBrush!=IntPtr.Zero)SelectObject(dc,firstBrush);
            if(backdrop!=IntPtr.Zero)DeleteObject(backdrop);if(border!=IntPtr.Zero)DeleteObject(border);if(ink!=IntPtr.Zero)DeleteObject(ink);
        }
    }
}
