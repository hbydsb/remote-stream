// CursorLock - keep the mouse on one monitor, switch monitors with a hotkey.
//
// Controls:
//   Ctrl+Alt+Left   move to the previous monitor (and lock there)
//   Ctrl+Alt+Right  move to the next monitor (and lock there)
//   Ctrl+Alt+M      toggle lock (locked <-> free)
//
// Automation hook: the file next to the exe named "cursorlock.cmd" is polled
// every 400 ms. Contents (first line):
//   lock virtual | lock physical | lock <index> | unlock | toggle
//
// Build:
//   csc /target:winexe /out:CursorLock.exe CursorLock.cs

using System;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

static class CursorLock
{
    const int WM_HOTKEY = 0x0312;
    const int MOD_ALT = 0x1;
    const int MOD_CONTROL = 0x2;
    const int VK_LEFT = 0x25;
    const int VK_RIGHT = 0x27;
    const int VK_M = 0x4D;

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll")] static extern bool ClipCursor(ref RECT r);
    [DllImport("user32.dll")] static extern bool ClipCursor(IntPtr r);
    [DllImport("user32.dll")] static extern bool GetClipCursor(out RECT r);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X, Y; }

    static readonly string Dir = AppDomain.CurrentDomain.BaseDirectory;
    static string CmdFile { get { return Path.Combine(Dir, "cursorlock.cmd"); } }
    static string LogFile { get { return Path.Combine(Dir, "cursorlock.log"); } }

    static void Log(string msg)
    {
        try { File.AppendAllText(LogFile, DateTime.Now.ToString("HH:mm:ss.fff") + " " + msg + "\r\n", Encoding.UTF8); }
        catch { }
    }

    public static Screen[] Screens { get { return Screen.AllScreens; } }

    public static int IndexOf(Screen s)
    {
        var all = Screen.AllScreens;
        for (int i = 0; i < all.Length; i++) if (all[i].DeviceName == s.DeviceName) return i;
        return 0;
    }

    public static int ScreenByWidth(int width)
    {
        var all = Screen.AllScreens;
        for (int i = 0; i < all.Length; i++) if (all[i].Bounds.Width == width) return i;
        return -1;
    }

    public static void MoveTo(int index)
    {
        var all = Screen.AllScreens;
        if (index < 0 || index >= all.Length) return;
        var b = all[index].Bounds;
        SetCursorPos(b.Left + b.Width / 2, b.Top + b.Height / 2);
    }

    public static void ApplyClip(int index)
    {
        var all = Screen.AllScreens;
        if (index < 0 || index >= all.Length) return;
        var b = all[index].Bounds;
        var r = new RECT { Left = b.Left, Top = b.Top, Right = b.Right, Bottom = b.Bottom };
        // clip rect must use virtual-screen coordinates; Screen.Bounds already does
        ClipCursor(ref r);
    }

    public static void ReleaseClip()
    {
        ClipCursor(IntPtr.Zero);
    }

    class HiddenForm : Form
    {
        Timer timer;
        int activeIndex = -1;
        bool locked = true;
        string lastCmd = "";

        public HiddenForm()
        {
            ShowInTaskbar = false;
            WindowState = FormWindowState.Minimized;
            Opacity = 0;
            FormBorderStyle = FormBorderStyle.None;

            RegisterHotKey(Handle, 1, MOD_CONTROL | MOD_ALT, VK_LEFT);
            RegisterHotKey(Handle, 2, MOD_CONTROL | MOD_ALT, VK_RIGHT);
            RegisterHotKey(Handle, 3, MOD_CONTROL | MOD_ALT, VK_M);

            activeIndex = LockToCursorScreen();
            Log("started, active=" + activeIndex + " locked=" + locked);

            timer = new Timer();
            timer.Interval = 400;
            timer.Tick += (s, e) => Poll();
            timer.Start();
        }

        int LockToCursorScreen()
        {
            POINT p;
            GetCursorPos(out p);
            var s = Screen.FromPoint(new Point(p.X, p.Y));
            return IndexOf(s);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY)
            {
                int id = m.WParam.ToInt32();
                if (id == 1) { activeIndex = (activeIndex - 1 + Screens.Length) % Screens.Length; locked = true; MoveTo(activeIndex); ApplyClip(activeIndex); Log("hotkey prev -> " + activeIndex); }
                if (id == 2) { activeIndex = (activeIndex + 1) % Screens.Length; locked = true; MoveTo(activeIndex); ApplyClip(activeIndex); Log("hotkey next -> " + activeIndex); }
                if (id == 3) { locked = !locked; if (locked) ApplyClip(activeIndex); else ReleaseClip(); Log("hotkey toggle -> locked=" + locked); }
            }
            base.WndProc(ref m);
        }

        void Poll()
        {
            if (locked && activeIndex >= 0)
            {
                ApplyClip(activeIndex);
                POINT p;
                if (GetCursorPos(out p))
                {
                    var b = Screens[activeIndex].Bounds;
                    if (!b.Contains(new Point(p.X, p.Y)))
                    {
                        int x = Math.Min(Math.Max(p.X, b.Left + 1), b.Right - 2);
                        int y = Math.Min(Math.Max(p.Y, b.Top + 1), b.Bottom - 2);
                        SetCursorPos(x, y);
                    }
                }
            }

            try
            {
                if (File.Exists(CmdFile))
                {
                    string cmd = File.ReadAllText(CmdFile).Trim().ToLowerInvariant();
                    if (cmd != lastCmd && cmd.Length > 0)
                    {
                        lastCmd = cmd;
                        Execute(cmd);
                    }
                }
            }
            catch { }
        }

        void Execute(string cmd)
        {
            var parts = cmd.Split(' ');
            string verb = parts[0];
            string arg = parts.Length > 1 ? parts[1] : "";

            if (verb == "unlock") { locked = false; ReleaseClip(); Log("cmd unlock"); return; }
            if (verb == "toggle") { locked = !locked; if (locked) ApplyClip(activeIndex); else ReleaseClip(); Log("cmd toggle -> " + locked); return; }

            int idx = activeIndex;
            if (arg == "virtual") idx = ScreenByWidth(1920);
            else if (arg == "physical") idx = ScreenByWidth(2560);
            else if (arg.Length > 0) int.TryParse(arg, out idx);

            if (idx >= 0 && idx < Screens.Length)
            {
                activeIndex = idx;
                locked = true;
                MoveTo(idx);
                ApplyClip(idx);
                Log("cmd " + cmd + " -> active=" + idx + " locked=true");
            }
            else Log("cmd " + cmd + " -> screen not found");
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            ReleaseClip();
            UnregisterHotKey(Handle, 1);
            UnregisterHotKey(Handle, 2);
            UnregisterHotKey(Handle, 3);
            base.OnFormClosing(e);
        }
    }

    static System.Threading.Mutex mutex;
    [STAThread]
    static void Main()
    {
        bool createdNew = false;
        mutex = new System.Threading.Mutex(true, "Global\\CursorLockSingleInstance", out createdNew);
        if (!createdNew) { return; }
        Log("main enter");
        Application.EnableVisualStyles();
        try { Application.Run(new HiddenForm()); }
        catch (Exception ex) { Log("fatal: " + ex.Message); }
    }
}
