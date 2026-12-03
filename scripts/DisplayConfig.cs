using System;
using System.Runtime.InteropServices;

public static class SDC {
    [StructLayout(LayoutKind.Sequential)]
    public struct LUID { public uint LowPart; public int HighPart; }

    [StructLayout(LayoutKind.Sequential)]
    public struct PATH_SOURCE_INFO {
        public LUID adapterId;
        public uint id;
        public uint modeInfoIdx;
        public uint statusFlags;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct RATIONAL { public uint Numerator; public uint Denominator; }

    [StructLayout(LayoutKind.Sequential)]
    public struct PATH_TARGET_INFO {
        public LUID adapterId;
        public uint id;
        public uint modeInfoIdx;
        public uint outputTechnology;
        public uint rotation;
        public uint scaling;
        public RATIONAL refreshRate;
        public uint scanLineOrdering;
        public int targetAvailable;
        public uint statusFlags;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct PATH_INFO {
        public PATH_SOURCE_INFO sourceInfo;
        public PATH_TARGET_INFO targetInfo;
        public uint flags;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct POINTL { public int x; public int y; }

    [StructLayout(LayoutKind.Sequential)]
    public struct REGION2D { public uint cx; public uint cy; }

    [StructLayout(LayoutKind.Sequential)]
    public struct VIDEO_SIGNAL_INFO {
        public ulong pixelRate;
        public RATIONAL hSyncFreq;
        public RATIONAL vSyncFreq;
        public REGION2D activeSize;
        public REGION2D totalSize;
        public uint videoStandard;
        public uint scanLineOrdering;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct TARGET_MODE {
        public VIDEO_SIGNAL_INFO targetVideoSignalInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct SOURCE_MODE {
        public uint width;
        public uint height;
        public uint pixelFormat;
        public POINTL position;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int left; public int top; public int right; public int bottom; }

    [StructLayout(LayoutKind.Sequential)]
    public struct DESKTOP_IMAGE_INFO {
        public POINTL PathSourceSize;
        public RECT DesktopImageRegion;
        public RECT DesktopImageClip;
    }

    [StructLayout(LayoutKind.Explicit)]
    public struct MODE_UNION {
        [FieldOffset(0)] public TARGET_MODE targetMode;
        [FieldOffset(0)] public SOURCE_MODE sourceMode;
        [FieldOffset(0)] public DESKTOP_IMAGE_INFO desktopImageInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct MODE_INFO {
        public uint infoType;
        public uint id;
        public LUID adapterId;
        public MODE_UNION mode;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct DEVICE_INFO_HEADER {
        public uint type;
        public uint size;
        public LUID adapterId;
        public uint id;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct SOURCE_DEVICE_NAME {
        public DEVICE_INFO_HEADER header;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string viewGdiDeviceName;
    }

    [DllImport("user32.dll")]
    public static extern int GetDisplayConfigBufferSizes(uint flags, out uint numPathArrayElements, out uint numModeInfoArrayElements);

    [DllImport("user32.dll")]
    public static extern int QueryDisplayConfig(uint flags, ref uint numPathArrayElements,
        [Out] PATH_INFO[] pathInfoArray, ref uint numModeInfoArrayElements,
        [Out] MODE_INFO[] modeInfoArray, IntPtr currentTopologyId);

    [DllImport("user32.dll")]
    public static extern int SetDisplayConfig(uint numPathArrayElements, PATH_INFO[] pathArray,
        uint numModeInfoArrayElements, MODE_INFO[] modeInfoArray, uint flags);

    [DllImport("user32.dll")]
    public static extern int DisplayConfigGetDeviceInfo(ref SOURCE_DEVICE_NAME deviceName);

    public static string Describe() {
        uint nPath = 0, nMode = 0;
        int rc = GetDisplayConfigBufferSizes(2 /*QDC_ONLY_ACTIVE_PATHS*/, out nPath, out nMode);
        if (rc != 0) return "buffer sizes rc=" + rc;
        var paths = new PATH_INFO[nPath];
        var modes = new MODE_INFO[nMode];
        rc = QueryDisplayConfig(2, ref nPath, paths, ref nMode, modes, IntPtr.Zero);
        if (rc != 0) return "query rc=" + rc;

        var sb = new System.Text.StringBuilder();
        sb.AppendLine("paths=" + nPath + " modes=" + nMode);
        for (int i = 0; i < nPath; i++) {
            var src = new SOURCE_DEVICE_NAME();
            src.header.type = 1; // GET_SOURCE_NAME
            src.header.size = (uint)Marshal.SizeOf(typeof(SOURCE_DEVICE_NAME));
            src.header.adapterId = paths[i].sourceInfo.adapterId;
            src.header.id = paths[i].sourceInfo.id;
            DisplayConfigGetDeviceInfo(ref src);
            uint mi = paths[i].sourceInfo.modeInfoIdx;
            string pos = "?";
            if (mi != 0xFFFFFFFF && mi < modes.Length) {
                pos = modes[mi].mode.sourceMode.position.x + "," + modes[mi].mode.sourceMode.position.y
                    + " " + modes[mi].mode.sourceMode.width + "x" + modes[mi].mode.sourceMode.height;
            }
            sb.AppendLine("  path[" + i + "] " + src.viewGdiDeviceName + "  pos=" + pos + "  available=" + paths[i].targetInfo.targetAvailable);
        }
        return sb.ToString();
    }
    public static string GetSourceName(PATH_INFO p) {
        var src = new SOURCE_DEVICE_NAME();
        src.header.type = 1;
        src.header.size = (uint)Marshal.SizeOf(typeof(SOURCE_DEVICE_NAME));
        src.header.adapterId = p.sourceInfo.adapterId;
        src.header.id = p.sourceInfo.id;
        DisplayConfigGetDeviceInfo(ref src);
        return src.viewGdiDeviceName;
    }

    public static string SetPositions(string nameA, int ax, int ay, string nameB, int bx, int by) {
        uint nPath = 0, nMode = 0;
        int rc = GetDisplayConfigBufferSizes(2, out nPath, out nMode);
        if (rc != 0) return "buffer rc=" + rc;
        var paths = new PATH_INFO[nPath];
        var modes = new MODE_INFO[nMode];
        rc = QueryDisplayConfig(2, ref nPath, paths, ref nMode, modes, IntPtr.Zero);
        if (rc != 0) return "query rc=" + rc;

        int hit = 0;
        for (int i = 0; i < nPath; i++) {
            string n = GetSourceName(paths[i]);
            uint mi = paths[i].sourceInfo.modeInfoIdx;
            if (mi == 0xFFFFFFFF || mi >= modes.Length) continue;
            if (n == nameA) { modes[mi].mode.sourceMode.position.x = ax; modes[mi].mode.sourceMode.position.y = ay; hit++; }
            if (n == nameB) { modes[mi].mode.sourceMode.position.x = bx; modes[mi].mode.sourceMode.position.y = by; hit++; }
        }
        if (hit == 0) return "no matching paths";
        rc = SetDisplayConfig(nPath, paths, nMode, modes, 0x6A0);
        return "apply rc=" + rc + " hits=" + hit;
    }

    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
    public static string OnlyDisplay(string name) {
        uint nPath = 0, nMode = 0;
        int rc = GetDisplayConfigBufferSizes(2, out nPath, out nMode);
        if (rc != 0) return "buffer rc=" + rc;
        var paths = new PATH_INFO[nPath];
        var modes = new MODE_INFO[nMode];
        rc = QueryDisplayConfig(2, ref nPath, paths, ref nMode, modes, IntPtr.Zero);
        if (rc != 0) return "query rc=" + rc;

        int idx = -1;
        for (int i = 0; i < nPath; i++) { if (GetSourceName(paths[i]) == name) { idx = i; break; } }
        if (idx < 0) return "display not found";

        var p = paths[idx];
        uint smi = p.sourceInfo.modeInfoIdx;
        uint tmi = p.targetInfo.modeInfoIdx;
        if (smi == 0xFFFFFFFF || tmi == 0xFFFFFFFF) return "path has no mode info";

        var modes2 = new MODE_INFO[2];
        modes2[0] = modes[smi];
        modes2[1] = modes[tmi];
        p.sourceInfo.modeInfoIdx = 0;
        p.targetInfo.modeInfoIdx = 1;
        var paths2 = new PATH_INFO[] { p };

        rc = SetDisplayConfig(1, paths2, 2, modes2, 0x4A0);
        return "only rc=" + rc;
    }

    public static string RestoreExtend() {
        int rc = SetDisplayConfig(0, null, 0, null, 0x84 | 0x200);
        return "extend rc=" + rc;
    }
}