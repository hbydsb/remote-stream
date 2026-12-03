// CursorLock - keep the mouse on one monitor, switch monitors with a hotkey.
//
// Hotkeys (configurable in cursorlock.cfg next to the exe):
//   prev   Ctrl+Alt+PageUp     move to the previous monitor (and lock there)
//   next   Ctrl+Alt+PageDown   move to the next monitor (and lock there)
//   toggle Ctrl+Alt+M          toggle lock (locked <-> free)
//
// Automation hook: the file "cursorlock.cmd" next to the exe is polled every
// 400 ms. Contents (first line):
//   lock virtual | lock physical | lock <index> | unlock | toggle
//
// Build:
//   csc /target:winexe /out:CursorLock.exe /r:System.Windows.Forms.dll /r:System.Drawing.dll CursorLock.cs

using System;
using System.Collections.Generic;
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
    const int MOD_SHIFT = 0x4;
    const int MOD_WIN = 0x8;

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X, Y; }

    [DllImport("user32.dll")] static extern bool ClipCursor(ref RECT r);
    [DllImport("user32.dll")] static extern bool ClipCursor(IntPtr r);
    [DllImport("user32.dll")] static extern bool GetClipCursor(out RECT r);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    static readonly string Dir = AppDomain.CurrentDomain.BaseDirectory;
    static string CmdFile { get { return Path.Combine(Dir, "cursorlock.cmd"); } }
    static string LogFile { get { return Path.Combine(Dir, "cursorlock.log"); } }
    static string CfgFile { get { return Path.Combine(Dir, "cursorlock.cfg"); } }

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
        ClipCursor(ref r);
    }

    public static void ReleaseClip() { ClipCursor(IntPtr.Zero); }

    // ---------- hotkey parsing ----------

    class Hotkey
    {
        public uint Mods;
        public uint Vk;
        public string Text;
    }

    static readonly Dictionary<string, uint> KeyNames = new Dictionary<string, uint>(StringComparer.OrdinalIgnoreCase)
    {
        { "Left", 0x25 }, { "Right", 0x27 }, { "Up", 0x26 }, { "Down", 0x28 },
        { "PageUp", 0x21 }, { "PageDown", 0x22 }, { "Home", 0x24 }, { "End", 0x23 },
        { "Insert", 0x2D }, { "Delete", 0x2E }, { "Space", 0x20 }, { "Tab", 0x09 },
        { "Enter", 0x0D }, { "Escape", 0x1B }, { "Backspace", 0x08 },
        { "OemComma", 0xBC }, { "OemPeriod", 0xBE }, { "OemMinus", 0xBD },
    };

    static bool TryParseHotkey(string text, out Hotkey hk)
    {
        hk = null;
        if (string.IsNullOrWhiteSpace(text)) return false;
        var parts = text.Split(new[] { '+' }, StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 2) return false;

        uint mods = 0;
        for (int i = 0; i < parts.Length - 1; i++)
        {
            switch (parts[i].Trim().ToLowerInvariant())
            {
                case "ctrl": case "control": mods |= MOD_CONTROL; break;
                case "alt": mods |= MOD_ALT; break;
                case "shift": mods |= MOD_SHIFT; break;
                case "win": mods |= MOD_WIN; break;
                default: return false;
            }
        }

        string key = parts[parts.Length - 1].Trim();
        uint vk;
        if (!KeyNames.TryGetValue(key, out vk))
        {
            if (key.Length == 1 && char.IsLetter(key[0])) vk = (uint)char.ToUpperInvariant(key[0]);
            else if (key.Length == 1 && char.IsDigit(key[0])) vk = (uint)key[0];
            else if (key.StartsWith("F", StringComparison.OrdinalIgnoreCase))
            {
                int n;
                if (int.TryParse(key.Substring(1), out n) && n >= 1 && n <= 24) vk = (uint)(0x70 + n - 1);
                else return false;
            }
            else return false;
        }

        hk = new Hotkey { Mods = mods, Vk = vk, Text = text.Trim() };
        return true;
    }

    static void LoadConfig(Hotkey[] keys)
    {
        TryParseHotkey("Ctrl+Alt+PageUp", out keys[0]);
        TryParseHotkey("Ctrl+Alt+PageDown", out keys[1]);
        TryParseHotkey("Ctrl+Alt+M", out keys[2]);

        try
        {
            if (!File.Exists(CfgFile)) return;
            foreach (var raw in File.ReadAllLines(CfgFile))
            {
                var line = raw.Trim();
                if (line.Length == 0 || line.StartsWith("#") || line.StartsWith(";")) continue;
                int eq = line.IndexOf('=');
                if (eq <= 0) continue;
                string name = line.Substring(0, eq).Trim().ToLowerInvariant();
                string value = line.Substring(eq + 1).Trim();
                Hotkey hk;
                if (!TryParseHotkey(value, out hk)) { Log("cfg: bad hotkey '" + value + "'"); continue; }
                if (name == "prev") keys[0] = hk;
                else if (name == "next") keys[1] = hk;
                else if (name == "toggle") keys[2] = hk;
            }
        }
        catch (Exception ex) { Log("cfg error: " + ex.Message); }
    }

    class HiddenForm : Form
    {
        Timer timer;
        int activeIndex = -1;
        bool locked = true;
        string lastCmd = "";
        readonly Hotkey[] keys = new Hotkey[3];
        readonly bool[] registered = new bool[3];

        public HiddenForm()
        {
            ShowInTaskbar = false;
            WindowState = FormWindowState.Minimized;
            Opacity = 0;
            FormBorderStyle = FormBorderStyle.None;

            LoadConfig(keys);
            registered[0] = RegisterHotKey(Handle, 1, keys[0].Mods, keys[0].Vk);
            registered[1] = RegisterHotKey(Handle, 2, keys[1].Mods, keys[1].Vk);
            registered[2] = RegisterHotKey(Handle, 3, keys[2].Mods, keys[2].Vk);
            Log("hotkeys: prev=" + keys[0].Text + (registered[0] ? " OK" : " FAILED")
                + ", next=" + keys[1].Text + (registered[1] ? " OK" : " FAILED")
                + ", toggle=" + keys[2].Text + (registered[2] ? " OK" : " FAILED"));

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
