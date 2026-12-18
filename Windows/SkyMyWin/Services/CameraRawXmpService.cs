using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows.Automation;

namespace SkyMyWin.Services;

public enum AcrSaveOutcome
{
    Saved,
    UpToDate,
    NotInCameraRaw,
    MenuNotFound
}

public sealed class AcrWindowInfo
{
    public IntPtr Hwnd { get; init; }
    public uint ProcessId { get; init; }
    public string ProcessName { get; init; } = "";
    public string WindowTitle { get; init; } = "";
    public int Left { get; init; }
    public int Top { get; init; }
    public int Right { get; init; }
    public int Bottom { get; init; }
    public double DpiScale { get; init; } = 1.0;

    public int Width => Right - Left;
    public int Height => Bottom - Top;
    public int RightRailCenterX(double dxDip) => Right - (int)Math.Round(dxDip * DpiScale);
}

public sealed class AcrXmpConfig
{
    public bool Enabled { get; set; } = true;
    public bool ReminderEnabled { get; set; } = true;
    public int IntervalMinutes { get; set; } = 3;
    public bool HotkeySaveAll { get; set; } = true;
    public bool SoundEnabled { get; set; } = true;
    public uint Modifiers { get; set; } = 0x0001 | 0x0004; // MOD_ALT | MOD_SHIFT
    public uint Vk { get; set; } = 0x53;                  // 'S'
    public double DxFromRight { get; set; } = 19.0;       // logical DIPs
    public double DyFromTop { get; set; } = 360.0;        // logical DIPs
    public string BackupFolderPath { get; set; } = "";
}

/// <summary>
/// Safe Adobe Camera Raw XMP quick-save & non-intrusive HUD reminder service for Windows.
/// Guarantees zero Escape keystrokes (Escape = Cancel in ACR!), verifies the exact
/// "Export Settings to XMP" menu item + known sibling via UI Automation, waits until ACR
/// finishes writing XMP files, and restores single-image selection via Ctrl+Shift+A (x2).
/// </summary>
public sealed class CameraRawXmpService : IDisposable
{
    // MARK: - Win32 P/Invoke

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct POINT { public int X, Y; }

    [StructLayout(LayoutKind.Sequential)]
    private struct LASTINPUTINFO
    {
        public uint cbSize;
        public uint dwTime;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct INPUT
    {
        public uint type;
        public InputUnion u;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct InputUnion
    {
        [FieldOffset(0)] public MOUSEINPUT mi;
        [FieldOffset(0)] public KEYBDINPUT ki;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MOUSEINPUT
    {
        public int dx;
        public int dy;
        public uint mouseData;
        public uint dwFlags;
        public uint time;
        public IntPtr dwExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct KEYBDINPUT
    {
        public ushort wVk;
        public ushort wScan;
        public uint dwFlags;
        public uint time;
        public IntPtr dwExtraInfo;
    }

    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] private static extern bool GetCursorPos(out POINT lpPoint);
    [DllImport("user32.dll")] private static extern bool SetCursorPos(int X, int Y);
    [DllImport("user32.dll")] private static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);
    [DllImport("user32.dll")] private static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(IntPtr hwnd);
    [DllImport("user32.dll")] private static extern IntPtr SendMessageTimeout(
        IntPtr hWnd, uint msg, UIntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);

    private const uint INPUT_MOUSE = 0;
    private const uint INPUT_KEYBOARD = 1;
    private const uint MOUSEEVENTF_LEFTDOWN = 0x0002;
    private const uint MOUSEEVENTF_LEFTUP = 0x0004;
    private const uint KEYEVENTF_KEYUP = 0x0002;
    private const ushort VK_CONTROL = 0x11;
    private const ushort VK_SHIFT = 0x10;
    private const ushort VK_A = 0x41;
    private const uint SMTO_ABORTIFHUNG = 0x0002;
    private const uint WM_NULL = 0x0000;

    private static readonly string[] ExportMenuTitles =
    {
        "Export Settings to XMP",
        "Xuất cài đặt sang XMP"
    };

    private static readonly string[] BlockedWindowWords =
    {
        "Preferences", "Save", "Export", "Workflow", "Settings", "Preset", "Snapshot", "Progress"
    };

    private static readonly string AppDataDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SkyMyMac");
    private static readonly string ConfigFile = Path.Combine(AppDataDir, "acr_xmp_config.json");

    private readonly ConcurrentDictionary<string, string> _seenBackupHashes = new(StringComparer.OrdinalIgnoreCase);
    private readonly System.Threading.Timer _backupTimer;
    private DateTime _lastSaveOrSnoozeUtc = DateTime.UtcNow;
    private bool _dirtySinceLastPrompt;
    private int _busyFlag;
    private bool _disposed;

    public AcrXmpConfig Config { get; private set; } = new();
    public string HotkeyLabel => ClipboardHistoryService.FormatHotkey(Config.Modifiers, Config.Vk);
    public bool IsBusy => Volatile.Read(ref _busyFlag) == 1;
    public string LastStatus { get; private set; } = "Sẵn sàng • Nhấn Alt+Shift+S trong Camera Raw để lưu XMP.";

    public event Action<string>? StatusChanged;
    public event Action<int>? ReminderDue;
    public event Action? ReminderShouldHide;

    public CameraRawXmpService()
    {
        LoadConfig();
        _backupTimer = new System.Threading.Timer(_ => ScanXmpBackupOnce(), null, TimeSpan.FromSeconds(5), TimeSpan.FromSeconds(8));
    }

    // MARK: - Config Persistence

    public void LoadConfig()
    {
        try
        {
            if (File.Exists(ConfigFile))
            {
                var loaded = JsonSerializer.Deserialize<AcrXmpConfig>(File.ReadAllText(ConfigFile));
                if (loaded != null && loaded.Vk != 0 && loaded.Modifiers != 0)
                {
                    loaded.IntervalMinutes = Math.Clamp(loaded.IntervalMinutes, 1, 30);
                    loaded.DxFromRight = (loaded.DxFromRight >= 4 && loaded.DxFromRight <= 55) ? loaded.DxFromRight : 19.0;
                    loaded.DyFromTop = (loaded.DyFromTop >= 120 && loaded.DyFromTop <= 950) ? loaded.DyFromTop : 360.0;
                    Config = loaded;
                }
            }
        }
        catch { }
    }

    public void SaveConfig()
    {
        try
        {
            Directory.CreateDirectory(AppDataDir);
            File.WriteAllText(ConfigFile, JsonSerializer.Serialize(Config, new JsonSerializerOptions { WriteIndented = true }));
        }
        catch { }
    }

    public void UpdateHotkey(uint modifiers, uint vk)
    {
        Config.Modifiers = modifiers;
        Config.Vk = vk;
        SaveConfig();
    }

    public void SetBackupFolder(string folderPath)
    {
        Config.BackupFolderPath = folderPath;
        _seenBackupHashes.Clear();
        SaveConfig();
        _ = Task.Run(ScanXmpBackupOnce);
        SetStatus(string.IsNullOrWhiteSpace(folderPath)
            ? "Đã tắt tự sao lưu .xmp_backup."
            : $"Đang sao lưu lịch sử XMP tại: {Path.GetFileName(folderPath)}");
    }

    public void SnoozeReminder()
    {
        _lastSaveOrSnoozeUtc = DateTime.UtcNow;
        _dirtySinceLastPrompt = false;
        SetStatus($"Đã hẹn nhắc lại sau {Config.IntervalMinutes} phút.");
    }

    private void SetStatus(string msg)
    {
        LastStatus = msg;
        StatusChanged?.Invoke(msg);
    }

    // MARK: - Periodic Reminder Poll (NEVER auto-clicks!)

    public void TickReminder(bool isReminderCurrentlyVisible)
    {
        if (!Config.Enabled || IsBusy) return;

        var fg = FindCameraRawWindow(allowBackground: false);
        if (fg == null)
        {
            if (isReminderCurrentlyVisible) ReminderShouldHide?.Invoke();
            return;
        }

        if (GetSecondsSinceLastInput() < 3.0)
            _dirtySinceLastPrompt = true;

        if (!Config.ReminderEnabled || !_dirtySinceLastPrompt || isReminderCurrentlyVisible)
            return;

        double elapsedSec = (DateTime.UtcNow - _lastSaveOrSnoozeUtc).TotalSeconds;
        if (elapsedSec >= Config.IntervalMinutes * 60.0)
        {
            int mins = Math.Max(1, (int)Math.Round(elapsedSec / 60.0));
            SetStatus($"Đã {mins} phút — chờ bạn xác nhận lưu XMP.");
            ReminderDue?.Invoke(mins);
        }
    }

    // MARK: - Manual Save & 3-Second Calibration

    public async Task<(AcrSaveOutcome Outcome, string Message)> TriggerSaveAsync(bool selectAll)
    {
        if (Interlocked.Exchange(ref _busyFlag, 1) == 1)
            return (AcrSaveOutcome.NotInCameraRaw, "Đang thực hiện lưu XMP...");

        ReminderShouldHide?.Invoke();
        try
        {
            return await Task.Run(() =>
            {
                var acr = FindCameraRawWindow(allowBackground: true);
                if (acr == null)
                {
                    const string noWin = "Chưa thấy cửa sổ Adobe Camera Raw (Photoshop/Bridge) đang mở.";
                    SetStatus(noWin);
                    return (AcrSaveOutcome.NotInCameraRaw, noWin);
                }

                SetStatus(selectAll
                    ? "Đang lưu TẤT CẢ XMP (Ctrl+A → XMP → Ctrl+Shift+A)..."
                    : "Đang lưu XMP ảnh hiện tại...");

                var outcome = ExportXmpInternal(acr, selectAll);
                string time = DateTime.Now.ToString("HH:mm:ss");
                string msg;
                switch (outcome)
                {
                    case AcrSaveOutcome.Saved:
                        _lastSaveOrSnoozeUtc = DateTime.UtcNow;
                        _dirtySinceLastPrompt = false;
                        msg = selectAll
                            ? $"✓ Đã lưu TẤT CẢ XMP lúc {time} (đã trả về 1 ảnh chính)."
                            : $"✓ Đã lưu XMP ảnh hiện tại lúc {time}.";
                        ScanXmpBackupOnce();
                        if (Config.SoundEnabled)
                        {
                            try { System.Media.SystemSounds.Asterisk.Play(); } catch { }
                        }
                        break;
                    case AcrSaveOutcome.UpToDate:
                        _lastSaveOrSnoozeUtc = DateTime.UtcNow;
                        _dirtySinceLastPrompt = false;
                        msg = $"XMP đã mới nhất ({time}).";
                        break;
                    case AcrSaveOutcome.MenuNotFound:
                        msg = "Chưa khớp nút ••• mép phải — bấm 'Định vị nút ••• (3s)' rồi trỏ đúng nút 3 chấm bên phải Camera Raw.";
                        break;
                    default:
                        msg = "Cửa sổ Camera Raw không còn khả dụng.";
                        break;
                }
                SetStatus(msg);
                return (outcome, msg);
            });
        }
        finally
        {
            Interlocked.Exchange(ref _busyFlag, 0);
        }
    }

    public async Task<(bool Ok, string Message)> CalibrateRightRailAsync()
    {
        if (Interlocked.Exchange(ref _busyFlag, 1) == 1)
            return (false, "Đang bận thao tác khác...");

        ReminderShouldHide?.Invoke();
        try
        {
            for (int sec = 3; sec >= 1; sec--)
            {
                SetStatus($"Đưa chuột vào nút ••• ở mép PHẢI Camera Raw ({sec}s)...");
                await Task.Delay(1000);
            }

            return await Task.Run(() =>
            {
                var acr = FindCameraRawWindow(allowBackground: false);
                if (acr == null || !GetCursorPos(out var pt))
                {
                    const string fail = "Định vị thất bại: cửa sổ Camera Raw chưa nằm phía trước.";
                    SetStatus(fail);
                    return (false, fail);
                }

                double dxDip = (acr.Right - pt.X) / acr.DpiScale;
                if (dxDip < 4.0 || dxDip > 55.0)
                {
                    const string wrong = "Sai vị trí: hãy trỏ vào nút ••• ở thanh dọc MÉP PHẢI Camera Raw.";
                    SetStatus(wrong);
                    return (false, wrong);
                }

                double dyDip = Math.Max(120.0, (pt.Y - acr.Top) / acr.DpiScale);
                Config.DxFromRight = Math.Round(dxDip, 1);
                Config.DyFromTop = Math.Round(dyDip, 1);
                SaveConfig();

                var outcome = ExportXmpInternal(acr, selectAll: false);
                if (outcome is AcrSaveOutcome.Saved or AcrSaveOutcome.UpToDate)
                {
                    _lastSaveOrSnoozeUtc = DateTime.UtcNow;
                    _dirtySinceLastPrompt = false;
                    string okMsg = $"✓ Định vị & lưu XMP thành công (dx={Config.DxFromRight:F0}, dy={Config.DyFromTop:F0}).";
                    SetStatus(okMsg);
                    return (true, okMsg);
                }

                const string retry = "Vị trí vừa trỏ chưa mở được menu XMP — thử lại chính xác vào dấu ••• bên phải.";
                SetStatus(retry);
                return (false, retry);
            });
        }
        finally
        {
            Interlocked.Exchange(ref _busyFlag, 0);
        }
    }

    // MARK: - Core Safe UI Automation Execution (Zero-Escape)

    private AcrSaveOutcome ExportXmpInternal(AcrWindowInfo acr, bool selectAll)
    {
        if (GetForegroundWindow() != acr.Hwnd)
        {
            SetForegroundWindow(acr.Hwnd);
            Thread.Sleep(180);
        }

        if (!IsMainCameraRawTitle(GetWindowTitle(acr.Hwnd)))
            return AcrSaveOutcome.NotInCameraRaw;

        GetCursorPos(out var savedCursor);

        int clickX = acr.RightRailCenterX(Config.DxFromRight);
        int clickY = acr.Top + (int)Math.Round(Config.DyFromTop * acr.DpiScale);

        // If user was typing inside a numeric Edit box, click neutral titlebar once so Ctrl+A targets filmstrip
        if (selectAll && IsEditFieldFocused())
        {
            SafeDismissMenu(acr);
            Thread.Sleep(80);
        }

        bool didSelectAll = selectAll && !IsEditFieldFocused();
        bool didTriggerExport = false;

        try
        {
            if (didSelectAll)
            {
                SendKeyCombo(VK_A, ctrl: true, shift: false); // Ctrl+A = Select All
                Thread.Sleep(200);
            }

            PostLeftClick(clickX, clickY);

            AutomationElement? foundItem = null;
            for (int attempt = 0; attempt < 12; attempt++)
            {
                Thread.Sleep(45);
                foundItem = LocateExportXmpMenuItem(acr, clickX, clickY);
                if (foundItem != null) break;
            }

            if (foundItem == null)
            {
                SafeDismissMenu(acr);
                return AcrSaveOutcome.MenuNotFound;
            }

            if (!foundItem.Current.IsEnabled)
            {
                SafeDismissMenu(acr);
                return AcrSaveOutcome.UpToDate;
            }

            var itemRect = foundItem.Current.BoundingRectangle;
            bool invoked = false;
            try
            {
                if (foundItem.TryGetCurrentPattern(InvokePattern.Pattern, out var patObj) && patObj is InvokePattern invoke)
                {
                    invoke.Invoke();
                    invoked = true;
                }
            }
            catch { }

            Thread.Sleep(120);
            bool stillOpen = LocateExportXmpMenuItem(acr, clickX, clickY) != null;
            if (invoked && !stillOpen)
            {
                didTriggerExport = true;
                return AcrSaveOutcome.Saved;
            }

            if (!itemRect.IsEmpty && itemRect.Width > 20 && itemRect.Height > 8)
            {
                int cx = (int)Math.Round(itemRect.Left + itemRect.Width / 2.0);
                int cy = (int)Math.Round(itemRect.Top + itemRect.Height / 2.0);
                PostLeftClick(cx, cy);
                didTriggerExport = true;
                return AcrSaveOutcome.Saved;
            }

            SafeDismissMenu(acr);
            return AcrSaveOutcome.MenuNotFound;
        }
        finally
        {
            if (didSelectAll)
            {
                if (didTriggerExport)
                    WaitUntilCameraRawIdle(acr, maxSeconds: 12.0);
                else
                    Thread.Sleep(120);

                // Send Ctrl+Shift+A twice (idempotent = Select only main image)
                SendKeyCombo(VK_A, ctrl: true, shift: true);
                Thread.Sleep(180);
                SendKeyCombo(VK_A, ctrl: true, shift: true);
            }
            SetCursorPos(savedCursor.X, savedCursor.Y);
        }
    }

    private static AutomationElement? LocateExportXmpMenuItem(AcrWindowInfo acr, int anchorX, int anchorY)
    {
        double s = acr.DpiScale;
        (int ox, int oy)[] probes =
        {
            ((int)(-110 * s), (int)(60 * s)),
            ((int)(-110 * s), (int)(140 * s)),
            ((int)(-110 * s), (int)(220 * s)),
            ((int)(-110 * s), (int)(-60 * s)),
            ((int)(-110 * s), (int)(-140 * s)),
            ((int)(-180 * s), (int)(100 * s))
        };

        foreach (var (ox, oy) in probes)
        {
            try
            {
                var el = AutomationElement.FromPoint(new System.Windows.Point(anchorX + ox, anchorY + oy));
                if (el == null) continue;
                var menu = FindEnclosingMenu(el);
                if (menu != null)
                {
                    var match = FindVerifiedExportItem(menu);
                    if (match != null) return match;
                }
            }
            catch { }
        }

        // Fallback: search top-level Menu elements belonging to the Adobe host process
        try
        {
            var cond = new AndCondition(
                new PropertyCondition(AutomationElement.ProcessIdProperty, (int)acr.ProcessId),
                new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Menu));
            var menus = AutomationElement.RootElement.FindAll(TreeScope.Children, cond);
            foreach (AutomationElement menu in menus)
            {
                var match = FindVerifiedExportItem(menu);
                if (match != null) return match;
            }
        }
        catch { }

        return null;
    }

    private static AutomationElement? FindEnclosingMenu(AutomationElement element)
    {
        var walker = TreeWalker.ControlViewWalker;
        var cur = element;
        for (int i = 0; i < 6 && cur != null; i++)
        {
            try
            {
                if (cur.Current.ControlType == ControlType.Menu) return cur;
                cur = walker.GetParent(cur);
            }
            catch { return null; }
        }
        return null;
    }

    private static AutomationElement? FindVerifiedExportItem(AutomationElement menu)
    {
        try
        {
            var items = menu.FindAll(TreeScope.Children, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.MenuItem));
            AutomationElement? exportItem = null;
            bool hasKnownSibling = false;

            foreach (AutomationElement item in items)
            {
                string name = item.Current.Name ?? "";
                if (string.IsNullOrEmpty(name)) continue;

                foreach (string target in ExportMenuTitles)
                {
                    if (name.Contains(target, StringComparison.OrdinalIgnoreCase))
                        exportItem = item;
                }

                if (name.Contains("Reset to Default", StringComparison.OrdinalIgnoreCase)
                    || name.Contains("Save Settings", StringComparison.OrdinalIgnoreCase)
                    || name.Contains("Load Settings", StringComparison.OrdinalIgnoreCase)
                    || name.Contains("Update DNG", StringComparison.OrdinalIgnoreCase))
                {
                    hasKnownSibling = true;
                }
            }

            return (exportItem != null && hasKnownSibling) ? exportItem : null;
        }
        catch { return null; }
    }

    /// <summary>
    /// Safely dismisses any popup menu by clicking the neutral window titlebar.
    /// NEVER sends VK_ESCAPE (Escape = Cancel in Camera Raw!).
    /// </summary>
    private static void SafeDismissMenu(AcrWindowInfo acr)
    {
        int x = acr.Left + acr.Width / 2;
        int y = acr.Top + (int)Math.Round(12 * acr.DpiScale);
        PostLeftClick(x, y);
        Thread.Sleep(80);
    }

    private static bool IsEditFieldFocused()
    {
        try
        {
            var focused = AutomationElement.FocusedElement;
            if (focused == null) return false;
            var ct = focused.Current.ControlType;
            return ct == ControlType.Edit || ct == ControlType.ComboBox;
        }
        catch { return false; }
    }

    private static void WaitUntilCameraRawIdle(AcrWindowInfo acr, double maxSeconds)
    {
        var sw = Stopwatch.StartNew();
        int consecutiveReady = 0;
        Thread.Sleep(280);
        while (sw.Elapsed.TotalSeconds < maxSeconds)
        {
            IntPtr fg = GetForegroundWindow();
            bool titleOk = fg == acr.Hwnd && IsMainCameraRawTitle(GetWindowTitle(fg));
            bool responsive = SendMessageTimeout(acr.Hwnd, WM_NULL, UIntPtr.Zero, IntPtr.Zero, SMTO_ABORTIFHUNG, 250, out _) != IntPtr.Zero;

            if (titleOk && responsive)
            {
                consecutiveReady++;
                if (consecutiveReady >= 3) return;
            }
            else
            {
                consecutiveReady = 0;
            }
            Thread.Sleep(120);
        }
    }

    // MARK: - Window Detection Helpers

    public static bool IsMainCameraRawTitle(string title)
    {
        if (string.IsNullOrWhiteSpace(title) || !title.Contains("Camera Raw", StringComparison.OrdinalIgnoreCase))
            return false;
        foreach (string word in BlockedWindowWords)
        {
            if (title.Contains(word, StringComparison.OrdinalIgnoreCase)) return false;
        }
        return true;
    }

    public static AcrWindowInfo? FindCameraRawWindow(bool allowBackground)
    {
        IntPtr fg = GetForegroundWindow();
        if (TryBuildWindowInfo(fg, out var fgInfo))
            return fgInfo;

        if (!allowBackground) return null;

        AcrWindowInfo? found = null;
        EnumWindows((hWnd, _) =>
        {
            if (TryBuildWindowInfo(hWnd, out var info))
            {
                found = info;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    private static bool TryBuildWindowInfo(IntPtr hWnd, out AcrWindowInfo? info)
    {
        info = null;
        if (hWnd == IntPtr.Zero || !IsWindowVisible(hWnd)) return false;

        string title = GetWindowTitle(hWnd);
        if (!IsMainCameraRawTitle(title)) return false;

        GetWindowThreadProcessId(hWnd, out uint pid);
        if (pid == 0) return false;

        string procName = "";
        try
        {
            using var p = Process.GetProcessById((int)pid);
            procName = p.ProcessName;
        }
        catch { return false; }

        if (!procName.Contains("Photoshop", StringComparison.OrdinalIgnoreCase) &&
            !procName.Contains("Bridge", StringComparison.OrdinalIgnoreCase))
            return false;

        if (!GetWindowRect(hWnd, out var rect)) return false;
        if (rect.Right - rect.Left < 500 || rect.Bottom - rect.Top < 400) return false;

        double dpiScale = 1.0;
        try
        {
            uint dpi = GetDpiForWindow(hWnd);
            if (dpi >= 96) dpiScale = dpi / 96.0;
        }
        catch { }

        info = new AcrWindowInfo
        {
            Hwnd = hWnd,
            ProcessId = pid,
            ProcessName = procName,
            WindowTitle = title,
            Left = rect.Left,
            Top = rect.Top,
            Right = rect.Right,
            Bottom = rect.Bottom,
            DpiScale = dpiScale
        };
        return true;
    }

    private static string GetWindowTitle(IntPtr hWnd)
    {
        var sb = new StringBuilder(256);
        int len = GetWindowText(hWnd, sb, sb.Capacity);
        return len > 0 ? sb.ToString() : "";
    }

    private static double GetSecondsSinceLastInput()
    {
        var lii = new LASTINPUTINFO { cbSize = (uint)Marshal.SizeOf<LASTINPUTINFO>() };
        if (!GetLastInputInfo(ref lii)) return 9999;
        uint elapsedMs = unchecked((uint)Environment.TickCount - lii.dwTime);
        return elapsedMs / 1000.0;
    }

    private static void PostLeftClick(int screenX, int screenY)
    {
        SetCursorPos(screenX, screenY);
        Thread.Sleep(25);
        var inputs = new INPUT[2];
        inputs[0] = new INPUT { type = INPUT_MOUSE, u = new InputUnion { mi = new MOUSEINPUT { dwFlags = MOUSEEVENTF_LEFTDOWN } } };
        inputs[1] = new INPUT { type = INPUT_MOUSE, u = new InputUnion { mi = new MOUSEINPUT { dwFlags = MOUSEEVENTF_LEFTUP } } };
        SendInput(1, new[] { inputs[0] }, Marshal.SizeOf<INPUT>());
        Thread.Sleep(30);
        SendInput(1, new[] { inputs[1] }, Marshal.SizeOf<INPUT>());
    }

    private static void SendKeyCombo(ushort vk, bool ctrl, bool shift)
    {
        var seq = new List<INPUT>();
        if (ctrl) seq.Add(MakeKey(VK_CONTROL, keyUp: false));
        if (shift) seq.Add(MakeKey(VK_SHIFT, keyUp: false));
        seq.Add(MakeKey(vk, keyUp: false));
        seq.Add(MakeKey(vk, keyUp: true));
        if (shift) seq.Add(MakeKey(VK_SHIFT, keyUp: true));
        if (ctrl) seq.Add(MakeKey(VK_CONTROL, keyUp: true));
        SendInput((uint)seq.Count, seq.ToArray(), Marshal.SizeOf<INPUT>());
    }

    private static INPUT MakeKey(ushort vk, bool keyUp) => new()
    {
        type = INPUT_KEYBOARD,
        u = new InputUnion { ki = new KEYBDINPUT { wVk = vk, dwFlags = keyUp ? KEYEVENTF_KEYUP : 0 } }
    };

    // MARK: - Rolling .xmp_backup Watcher

    public void ScanXmpBackupOnce()
    {
        string folder = Config.BackupFolderPath;
        if (string.IsNullOrWhiteSpace(folder) || !Directory.Exists(folder)) return;

        try
        {
            string backupDir = Path.Combine(folder, ".xmp_backup");
            const int maxVersions = 10;

            foreach (string fullPath in Directory.EnumerateFiles(folder, "*.xmp", SearchOption.TopDirectoryOnly))
            {
                var fi = new FileInfo(fullPath);
                string fp = $"{fi.LastWriteTimeUtc.Ticks}_{fi.Length}";
                bool isFirst = !_seenBackupHashes.TryGetValue(fullPath, out string? prev);
                if (!isFirst && prev == fp) continue;
                _seenBackupHashes[fullPath] = fp;

                Directory.CreateDirectory(backupDir);
                string stem = Path.GetFileNameWithoutExtension(fullPath);
                var existing = Directory.GetFiles(backupDir, stem + "_*.xmp").OrderBy(p => p, StringComparer.OrdinalIgnoreCase).ToList();
                if (isFirst && existing.Count > 0) continue;

                string dest = Path.Combine(backupDir, $"{stem}_{DateTime.Now:yyyyMMdd_HHmmss}.xmp");
                if (!File.Exists(dest))
                    File.Copy(fullPath, dest, overwrite: false);

                var updated = Directory.GetFiles(backupDir, stem + "_*.xmp").OrderBy(p => p, StringComparer.OrdinalIgnoreCase).ToList();
                if (updated.Count > maxVersions)
                {
                    foreach (string old in updated.Take(updated.Count - maxVersions))
                    {
                        try { File.Delete(old); } catch { }
                    }
                }
            }
        }
        catch { }
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        _backupTimer.Dispose();
    }
}
