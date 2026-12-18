using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace SkyMyWin;

/// <summary>
/// Non-activating top-right floating reminder card for Adobe Camera Raw XMP Quick Save.
/// Uses WS_EX_NOACTIVATE so it never steals keyboard/mouse focus while editing in Camera Raw.
/// </summary>
public partial class CameraRawReminderWindow : Window
{
    [DllImport("user32.dll")]
    private static extern int GetWindowLong(IntPtr hWnd, int nIndex);

    [DllImport("user32.dll")]
    private static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);

    private const int GWL_EXSTYLE = -20;
    private const int WS_EX_NOACTIVATE = 0x08000000;
    private const int WS_EX_TOOLWINDOW = 0x00000080;

    public event Action? SaveAllRequested;
    public event Action? SaveCurrentRequested;
    public event Action? SnoozeRequested;

    public CameraRawReminderWindow()
    {
        InitializeComponent();
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        var hwnd = new WindowInteropHelper(this).Handle;
        if (hwnd != IntPtr.Zero)
        {
            int ex = GetWindowLong(hwnd, GWL_EXSTYLE);
            SetWindowLong(hwnd, GWL_EXSTYLE, ex | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW);
        }
    }

    public void ShowReminder(int minutesElapsed, string shortcutLabel)
    {
        TxtTitle.Text = $"📸 Nhắc lưu màu Camera Raw ({minutesElapsed} phút)";
        TxtSubtitle.Text = $"Bấm để lưu XMP không cần Done — hoặc nhấn {shortcutLabel} bất cứ lúc nào.";
        BtnSaveAll.Content = $"Lưu tất cả ({shortcutLabel})";
        PositionTopRight();
        if (!IsVisible) Show();
    }

    private void PositionTopRight()
    {
        try
        {
            var work = SystemParameters.WorkArea;
            Left = Math.Max(12, work.Right - Width - 16);
            Top = Math.Max(12, work.Top + 16);
        }
        catch { }
    }

    private void BtnSaveAll_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        SaveAllRequested?.Invoke();
    }

    private void BtnSaveCurrent_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        SaveCurrentRequested?.Invoke();
    }

    private void BtnSnooze_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        SnoozeRequested?.Invoke();
    }
}
