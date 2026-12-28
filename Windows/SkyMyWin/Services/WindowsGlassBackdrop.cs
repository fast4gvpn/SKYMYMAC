using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace SkyMyWin.Services;

/// <summary>
/// Applies Windows 11 native DWM Dark Mode, Rounded Corners, Acrylic/Mica backdrop
/// (safe no-op on Windows 10) and provides reliable foreground-window focus restoration + Ctrl+V paste.
/// </summary>
public static class WindowsGlassBackdrop
{
    private const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
    private const int DWMWA_WINDOW_CORNER_PREFERENCE = 33;
    private const int DWMWA_BORDER_COLOR = 34;
    private const int DWMWA_SYSTEMBACKDROP_TYPE = 38;

    private const int DWMWCP_ROUND = 2;
    private const int DWMSBT_MAINWINDOW = 2;      // Mica
    private const int DWMSBT_TRANSIENTWINDOW = 3; // Acrylic

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    private const byte VK_CONTROL = 0x11;
    private const byte VK_V = 0x56;
    private const uint KEYEVENTF_KEYUP = 0x0002;

    public static void ApplyWindowChrome(Window window, bool useAcrylic = false, int borderColorBgr = 0x00523D34)
    {
        try
        {
            var hwnd = new WindowInteropHelper(window).Handle;
            if (hwnd == IntPtr.Zero) return;

            int dark = 1;
            DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, ref dark, sizeof(int));

            int corner = DWMWCP_ROUND;
            DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, ref corner, sizeof(int));

            int border = borderColorBgr;
            DwmSetWindowAttribute(hwnd, DWMWA_BORDER_COLOR, ref border, sizeof(int));

            // Only apply DWM system backdrop to non-AllowsTransparency windows (Win11 22H2+)
            if (!window.AllowsTransparency && Environment.OSVersion.Version.Build >= 22621)
            {
                int backdrop = useAcrylic ? DWMSBT_TRANSIENTWINDOW : DWMSBT_MAINWINDOW;
                DwmSetWindowAttribute(hwnd, DWMWA_SYSTEMBACKDROP_TYPE, ref backdrop, sizeof(int));
            }
        }
        catch { }
    }

    public static IntPtr CaptureForegroundWindow()
    {
        try { return GetForegroundWindow(); }
        catch { return IntPtr.Zero; }
    }

    public static async Task RestoreFocusAndPasteAsync(IntPtr targetHwnd)
    {
        try
        {
            if (targetHwnd != IntPtr.Zero)
            {
                SetForegroundWindow(targetHwnd);
            }
            await Task.Delay(95);
            keybd_event(VK_CONTROL, 0, 0, UIntPtr.Zero);
            keybd_event(VK_V, 0, 0, UIntPtr.Zero);
            await Task.Delay(18);
            keybd_event(VK_V, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
            keybd_event(VK_CONTROL, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        }
        catch { }
    }
}
