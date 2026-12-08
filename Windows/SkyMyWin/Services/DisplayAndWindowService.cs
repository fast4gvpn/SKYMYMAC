using System.Management;
using System.Runtime.InteropServices;

namespace SkyMyWin.Services;

public sealed class DisplayModeOption
{
    public int Width { get; set; }
    public int Height { get; set; }
    public int Frequency { get; set; }
    public string Label => $"{Width}×{Height} @ {Frequency}Hz";
    public override string ToString() => Label;
}

public sealed class DisplayAndWindowService
{
    [DllImport("gdi32.dll")]
    private static extern bool SetDeviceGammaRamp(IntPtr hDC, ref GammaRamp lpRamp);

    [DllImport("user32.dll")]
    private static extern IntPtr GetDC(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

    [DllImport("user32.dll")]
    private static extern bool EnumDisplaySettings(string? deviceName, int modeNum, ref DEVMODE devMode);

    [DllImport("user32.dll")]
    private static extern int ChangeDisplaySettings(ref DEVMODE devMode, int flags);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [StructLayout(LayoutKind.Sequential)]
    private struct GammaRamp
    {
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 256)] public ushort[] Red;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 256)] public ushort[] Green;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 256)] public ushort[] Blue;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    private struct DEVMODE
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX;
        public int dmPositionY;
        public int dmDisplayOrientation;
        public int dmDisplayFixedOutput;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
        public int dmICMMethod;
        public int dmICMIntent;
        public int dmMediaType;
        public int dmDitherType;
        public int dmReserved1;
        public int dmReserved2;
        public int dmPanningWidth;
        public int dmPanningHeight;
    }

    private const int ENUM_CURRENT_SETTINGS = -1;
    private const int DM_PELSWIDTH = 0x80000;
    private const int DM_PELSHEIGHT = 0x100000;
    private const int DM_DISPLAYFREQUENCY = 0x400000;
    private const uint SWP_NOZORDER = 0x0004;
    private const int SW_RESTORE = 9;

    public IntPtr LastExternalWindow { get; private set; }
    public bool IsNightLightEnabled { get; private set; }
    public int NightWarmthPercent { get; private set; } = 35;

    public void TrackForegroundWindow(IntPtr ownHwnd)
    {
        var fg = GetForegroundWindow();
        if (fg != IntPtr.Zero && fg != ownHwnd)
            LastExternalWindow = fg;
    }

    public int? GetBrightnessPercent()
    {
        try
        {
            using var searcher = new ManagementObjectSearcher("root\\WMI", "SELECT CurrentBrightness FROM WmiMonitorBrightness");
            foreach (ManagementObject obj in searcher.Get())
            {
                return Convert.ToInt32(obj["CurrentBrightness"]);
            }
        }
        catch { }
        return null;
    }

    public bool SetBrightnessPercent(int percent)
    {
        percent = Math.Clamp(percent, 5, 100);
        try
        {
            using var searcher = new ManagementObjectSearcher("root\\WMI", "SELECT * FROM WmiMonitorBrightnessMethods");
            foreach (ManagementObject obj in searcher.Get())
            {
                obj.InvokeMethod("WmiSetBrightness", new object[] { 1, (byte)percent });
                return true;
            }
        }
        catch { }
        return false;
    }

    public void SetNightLight(bool enable, int warmthPercent = 35)
    {
        IsNightLightEnabled = enable;
        NightWarmthPercent = Math.Clamp(warmthPercent, 10, 70);
        ApplyGammaWarmth(enable ? NightWarmthPercent : 0);
    }

    private static void ApplyGammaWarmth(int warmthPercent)
    {
        try
        {
            double factor = warmthPercent / 100.0;
            var ramp = new GammaRamp
            {
                Red = new ushort[256],
                Green = new ushort[256],
                Blue = new ushort[256]
            };
            for (int i = 0; i < 256; i++)
            {
                double baseVal = i * 257.0;
                ramp.Red[i] = (ushort)Math.Clamp(baseVal, 0, 65535);
                ramp.Green[i] = (ushort)Math.Clamp(baseVal * (1.0 - factor * 0.22), 0, 65535);
                ramp.Blue[i] = (ushort)Math.Clamp(baseVal * (1.0 - factor * 0.52), 0, 65535);
            }
            IntPtr hdc = GetDC(IntPtr.Zero);
            if (hdc != IntPtr.Zero)
            {
                SetDeviceGammaRamp(hdc, ref ramp);
                ReleaseDC(IntPtr.Zero, hdc);
            }
        }
        catch { }
    }

    public List<DisplayModeOption> GetCommonDisplayModes()
    {
        var list = new List<DisplayModeOption>();
        var seen = new HashSet<string>();
        var dm = new DEVMODE { dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)) };
        int i = 0;
        while (EnumDisplaySettings(null, i++, ref dm))
        {
            if (dm.dmBitsPerPel >= 32 && dm.dmPelsWidth >= 1280 && dm.dmDisplayFrequency >= 59)
            {
                string key = $"{dm.dmPelsWidth}x{dm.dmPelsHeight}@{dm.dmDisplayFrequency}";
                if (seen.Add(key))
                {
                    list.Add(new DisplayModeOption
                    {
                        Width = dm.dmPelsWidth,
                        Height = dm.dmPelsHeight,
                        Frequency = dm.dmDisplayFrequency
                    });
                }
            }
        }
        return list.OrderByDescending(m => m.Width * m.Height).ThenByDescending(m => m.Frequency).Take(16).ToList();
    }

    public DisplayModeOption? GetCurrentDisplayMode()
    {
        var dm = new DEVMODE { dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)) };
        if (EnumDisplaySettings(null, ENUM_CURRENT_SETTINGS, ref dm))
        {
            return new DisplayModeOption
            {
                Width = dm.dmPelsWidth,
                Height = dm.dmPelsHeight,
                Frequency = dm.dmDisplayFrequency
            };
        }
        return null;
    }

    public bool ApplyDisplayMode(DisplayModeOption opt)
    {
        var dm = new DEVMODE { dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)) };
        if (!EnumDisplaySettings(null, ENUM_CURRENT_SETTINGS, ref dm)) return false;
        dm.dmPelsWidth = opt.Width;
        dm.dmPelsHeight = opt.Height;
        dm.dmDisplayFrequency = opt.Frequency;
        dm.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY;
        return ChangeDisplaySettings(ref dm, 0) == 0;
    }

    public bool SnapLastWindow(string layout)
    {
        if (LastExternalWindow == IntPtr.Zero) return false;
        var area = System.Windows.Forms.Screen.PrimaryScreen?.WorkingArea
            ?? new System.Drawing.Rectangle(0, 0, 1920, 1040);

        ShowWindow(LastExternalWindow, SW_RESTORE);
        int x = area.Left, y = area.Top, w = area.Width, h = area.Height;
        switch (layout)
        {
            case "left":
                w = area.Width / 2;
                break;
            case "right":
                x = area.Left + area.Width / 2;
                w = area.Width / 2;
                break;
            case "center":
                w = (int)(area.Width * 0.72);
                h = (int)(area.Height * 0.80);
                x = area.Left + (area.Width - w) / 2;
                y = area.Top + (area.Height - h) / 2;
                break;
            case "max":
            default:
                break;
        }
        return SetWindowPos(LastExternalWindow, IntPtr.Zero, x, y, w, h, SWP_NOZORDER);
    }
}
