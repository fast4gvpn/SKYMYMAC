using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using QRCoder;
using SkyMyWin.Services;

namespace SkyMyWin;

public partial class MainWindow : Window
{
    [DllImport("user32.dll")]
    private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll")]
    private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    private const int HOTKEY_CLIPBOARD_ID = 9001;
    private const int HOTKEY_LAUNCHER_ID = 9002;
    private const int HOTKEY_ACR_XMP_ID = 9003;
    private const int WM_HOTKEY = 0x0312;

    private readonly SystemMonitorService _sysMon = new();
    private readonly DisplayAndWindowService _displaySvc = new();
    private readonly ClipboardHistoryService _clipboardSvc = new();
    private readonly WindowsAdBlockService _adBlockSvc = new();
    private readonly SkyLinkService _skyLinkSvc = new();
    private readonly SkyAiService _skyAiSvc = new();
    private readonly SkyLauncherService _launcherSvc = new();
    private readonly CameraRawXmpService _acrXmpSvc = new();
    private readonly WindowsAutoUpdaterService _updaterSvc = new();
    private readonly HashSet<string> _alertedLowBtDevices = new();
    private readonly System.Windows.Threading.DispatcherTimer _tickTimer;
    private readonly System.Windows.Threading.DispatcherTimer _updateCheckTimer;
    private System.Windows.Forms.NotifyIcon? _trayIcon;
    private HwndSource? _hwndSource;
    private DynamicIslandWindow? _islandWindow;
    private SkyLauncherWindow? _launcherWindow;
    private ClipboardHudWindow? _clipboardHudWindow;
    private CameraRawReminderWindow? _acrReminderWindow;
    private bool _suppressAcrUiEvents;

    private static readonly (string Name, System.Windows.Media.Color Accent, System.Windows.Media.Color Secondary)[] AppAccentThemes =
    {
        ("Xanh Đại Dương", System.Windows.Media.Color.FromRgb(10, 132, 255), System.Windows.Media.Color.FromRgb(56, 189, 248)),
        ("Tím Neon", System.Windows.Media.Color.FromRgb(139, 92, 246), System.Windows.Media.Color.FromRgb(236, 72, 153)),
        ("Ngọc Lục Bảo", System.Windows.Media.Color.FromRgb(16, 185, 129), System.Windows.Media.Color.FromRgb(45, 212, 191)),
        ("Hoàng Hôn", System.Windows.Media.Color.FromRgb(249, 115, 22), System.Windows.Media.Color.FromRgb(250, 204, 21)),
        ("Hồng Sakura", System.Windows.Media.Color.FromRgb(236, 72, 153), System.Windows.Media.Color.FromRgb(168, 85, 247)),
        ("Đỏ Ruby", System.Windows.Media.Color.FromRgb(239, 68, 68), System.Windows.Media.Color.FromRgb(251, 146, 60))
    };
    private int _accentThemeIndex;
    private int _currentMainTabIdx;
    private bool _islandEnabled = true;
    private bool _reduceEffectsMode;

    private bool _isExpandedWindow;
    private bool _suppressBrightnessEvent;
    private int _batteryAlertThreshold = 80;
    private bool _batteryAlertSentForCycle;
    private bool _allowRealClose;

    public MainWindow()
    {
        InitializeComponent();
        _skyLinkSvc.StatusChanged += msg => Dispatcher.Invoke(() => TxtSkyLinkStatus.Text = msg);
        _skyLinkSvc.PeersChanged += () => Dispatcher.Invoke(RefreshPeersList);

        _clipboardSvc.Items.CollectionChanged += (_, _) => Dispatcher.Invoke(RefreshClipboardList);

        Loaded += MainWindow_Loaded;
        Closing += MainWindow_Closing;
        Deactivated += (_, _) =>
        {
            if (!_isExpandedWindow && IsVisible)
            {
                // Keep window usable; user can minimize to tray via close or tray click
            }
        };

        _tickTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1.5) };
        _tickTimer.Tick += (_, _) => SampleTelemetry();

        _updateCheckTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromHours(6) };
        _updateCheckTimer.Tick += (_, _) => _ = _updaterSvc.CheckForUpdatesAsync(false);

        _updaterSvc.StatusChanged += msg => Dispatcher.BeginInvoke(() =>
        {
            BtnHeaderUpdate.ToolTip = msg;
            if (_updaterSvc.AvailableUpdate != null)
            {
                BtnHeaderUpdate.Content = $"⬆ Cập nhật v{_updaterSvc.AvailableUpdate.Version}";
                BtnHeaderUpdate.Foreground = new SolidColorBrush(System.Windows.Media.Color.FromRgb(251, 146, 60));
            }
        });
        _updaterSvc.UpdateAvailable += info => Dispatcher.BeginInvoke(() =>
        {
            BtnHeaderUpdate.Content = $"⬆ Cập nhật v{info.Version}";
            BtnHeaderUpdate.Foreground = new SolidColorBrush(System.Windows.Media.Color.FromRgb(251, 146, 60));
            _islandWindow?.ShowBanner($"⬆ Có bản mới SkyMyMac v{info.Version} — bấm nút cập nhật!");
        });
    }

    private void MainWindow_Loaded(object sender, RoutedEventArgs e)
    {
        SetupTrayIcon();
        PositionNearTray();
        RegisterClipboardHotkey();
        RegisterLauncherHotkey();
        RegisterAcrXmpHotkey();

        _launcherSvc.OpenScreenshotAnnotatorCallback = () => Dispatcher.Invoke(LaunchScreenshotAnnotator);
        _launcherSvc.OpenSkyAiCallback = () => Dispatcher.Invoke(() => BtnOpenIslandAi_Click(this, new RoutedEventArgs()));
        _launcherSvc.SaveCameraRawXmpCallback = () => Dispatcher.Invoke(() => _ = TriggerAcrXmpSaveAsync(_acrXmpSvc.Config.HotkeySaveAll));
        _launcherSvc.OpenMainWindowCallback = () => Dispatcher.Invoke(() =>
        {
            if (!IsVisible) ToggleWindowFromTray();
            else Activate();
        });
        _launcherSvc.NotifyBannerCallback = msg =>
        {
            try { Dispatcher.BeginInvoke(() => _islandWindow?.ShowBanner(msg)); } catch { }
        };
        _launcherSvc.IndexUpdated += () =>
        {
            try { Dispatcher.BeginInvoke(UpdateLauncherStatusUi); } catch { }
        };

        _acrXmpSvc.StatusChanged += msg =>
        {
            try { Dispatcher.BeginInvoke(() => TxtAcrStatus.Text = msg); } catch { }
        };
        _acrXmpSvc.ReminderDue += mins =>
        {
            try { Dispatcher.BeginInvoke(() => ShowAcrReminderHud(mins)); } catch { }
        };
        _acrXmpSvc.ReminderShouldHide += () =>
        {
            try { Dispatcher.BeginInvoke(() => _acrReminderWindow?.Hide()); } catch { }
        };

        BtnClipHotkey.Content = $"⌨ {_clipboardSvc.HotkeyLabel}";
        SyncLauncherUi();
        SyncAcrXmpUi();
        _ = _launcherSvc.StartIndexingAsync();

        TxtSkyLinkPin.Text = _skyLinkSvc.PairingPin;
        BtnToggleSkyLink.Content = _skyLinkSvc.IsRunning ? "Đang Bật" : "Đang Tắt";

        ComboIslandTheme.ItemsSource = DynamicIslandWindow.Themes.Select(t => t.Name).ToList();
        ComboIslandTheme.SelectedIndex = 0;
        ComboIslandBorder.ItemsSource = DynamicIslandWindow.BorderEffectNames.ToList();
        ComboIslandBorder.SelectedIndex = 0;
        EnsureIslandWindowVisible();
        ApplyAccentTheme(_accentThemeIndex);

        LoadAiSettingsUi();
        _ = RefreshBluetoothBatteryAsync();

        LoadDisplayControls();
        RefreshClipboardList();
        RefreshAdBlockUI(0);
        RefreshStartupList();
        SampleTelemetry();
        _tickTimer.Start();
        _updateCheckTimer.Start();
        BtnHeaderUpdate.Content = $"Windows v{_updaterSvc.CurrentVersion} ✓";
        _ = Task.Run(async () =>
        {
            await Task.Delay(TimeSpan.FromSeconds(6));
            await _updaterSvc.CheckForUpdatesAsync(false);
        });

        _skyLinkSvc.Start();
        SelectMainTab(0);
        AnimatePopupOpen();
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        WindowsGlassBackdrop.ApplyWindowChrome(this, useAcrylic: true);
        var helper = new WindowInteropHelper(this);
        _hwndSource = HwndSource.FromHwnd(helper.Handle);
        _hwndSource?.AddHook(WndProc);
    }

    private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == WM_HOTKEY)
        {
            int id = wParam.ToInt32();
            if (id == HOTKEY_CLIPBOARD_ID)
            {
                ShowWindowAndOpenClipboard();
                handled = true;
            }
            else if (id == HOTKEY_LAUNCHER_ID && _launcherSvc.Config.Enabled)
            {
                ToggleSkyLauncher();
                handled = true;
            }
            else if (id == HOTKEY_ACR_XMP_ID && _acrXmpSvc.Config.Enabled)
            {
                _ = TriggerAcrXmpSaveAsync(_acrXmpSvc.Config.HotkeySaveAll);
                handled = true;
            }
        }
        return IntPtr.Zero;
    }

    private void RegisterAcrXmpHotkey()
    {
        try
        {
            var hwnd = new WindowInteropHelper(this).Handle;
            if (hwnd == IntPtr.Zero) return;
            UnregisterHotKey(hwnd, HOTKEY_ACR_XMP_ID);
            if (_acrXmpSvc.Config.Enabled)
                RegisterHotKey(hwnd, HOTKEY_ACR_XMP_ID, _acrXmpSvc.Config.Modifiers, _acrXmpSvc.Config.Vk);
        }
        catch { }
    }

    private void RegisterClipboardHotkey()
    {
        try
        {
            var hwnd = new WindowInteropHelper(this).Handle;
            if (hwnd == IntPtr.Zero) return;
            UnregisterHotKey(hwnd, HOTKEY_CLIPBOARD_ID);
            RegisterHotKey(hwnd, HOTKEY_CLIPBOARD_ID, _clipboardSvc.HotkeyModifiers, _clipboardSvc.HotkeyVk);
        }
        catch { }
    }

    private void RegisterLauncherHotkey()
    {
        try
        {
            var hwnd = new WindowInteropHelper(this).Handle;
            if (hwnd == IntPtr.Zero) return;
            UnregisterHotKey(hwnd, HOTKEY_LAUNCHER_ID);
            if (_launcherSvc.Config.Enabled)
                RegisterHotKey(hwnd, HOTKEY_LAUNCHER_ID, _launcherSvc.Config.Modifiers, _launcherSvc.Config.Vk);
        }
        catch { }
    }

    private void PositionNearTray()
    {
        var work = System.Windows.Forms.Screen.PrimaryScreen?.WorkingArea
            ?? new System.Drawing.Rectangle(0, 0, 1920, 1040);
        Left = Math.Max(12, work.Right - Width - 14);
        Top = Math.Max(12, work.Bottom - Height - 14);
    }

    private void SetupTrayIcon()
    {
        if (_trayIcon != null) return;
        System.Drawing.Icon? icon = null;
        try
        {
            var uri = new Uri("pack://application:,,,/Assets/app.ico");
            var streamInfo = System.Windows.Application.GetResourceStream(uri);
            if (streamInfo != null)
                icon = new System.Drawing.Icon(streamInfo.Stream);
        }
        catch { }

        _trayIcon = new System.Windows.Forms.NotifyIcon
        {
            Icon = icon ?? System.Drawing.SystemIcons.Application,
            Text = "SkyMyMac for Windows v2.3.2",
            Visible = true
        };

        var menu = new System.Windows.Forms.ContextMenuStrip();
        menu.Items.Add("Mở SkyMyMac", null, (_, _) => Dispatcher.Invoke(ToggleWindowFromTray));
        menu.Items.Add($"🔍 Tìm nhanh SkyLauncher ({_launcherSvc.HotkeyLabel})", null, (_, _) => Dispatcher.Invoke(ToggleSkyLauncher));
        menu.Items.Add($"📸 Lưu XMP Camera Raw ({_acrXmpSvc.HotkeyLabel})", null, (_, _) => Dispatcher.Invoke(() => _ = TriggerAcrXmpSaveAsync(_acrXmpSvc.Config.HotkeySaveAll)));
        menu.Items.Add("Bật / Tắt Dynamic Island", null, (_, _) => Dispatcher.Invoke(() => ToggleDynamicIsland()));
        menu.Items.Add("Chụp & Vẽ chú thích", null, (_, _) => Dispatcher.Invoke(LaunchScreenshotAnnotator));
        menu.Items.Add("Lịch sử Copy", null, (_, _) => Dispatcher.Invoke(ShowWindowAndOpenClipboard));
        menu.Items.Add(new System.Windows.Forms.ToolStripSeparator());
        menu.Items.Add("Thoát hoàn toàn", null, (_, _) => Dispatcher.Invoke(QuitCompletely));
        _trayIcon.ContextMenuStrip = menu;
        _trayIcon.MouseClick += (_, args) =>
        {
            if (args.Button == System.Windows.Forms.MouseButtons.Left)
                Dispatcher.Invoke(ToggleWindowFromTray);
        };
    }

    private void AnimatePopupOpen()
    {
        if (_reduceEffectsMode)
        {
            RootGrid.Opacity = 1;
            RootSlide.Y = 0;
            return;
        }
        RootGrid.Opacity = 0;
        RootSlide.Y = 18;
        var ease = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.24 };
        RootGrid.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(220)));
        RootSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(18, 0, TimeSpan.FromMilliseconds(280)) { EasingFunction = ease });
    }

    private void HideAnimated()
    {
        if (_reduceEffectsMode)
        {
            Hide();
            return;
        }
        var ease = new CubicEase { EasingMode = EasingMode.EaseIn };
        var fade = new DoubleAnimation(0, TimeSpan.FromMilliseconds(150));
        fade.Completed += (_, _) =>
        {
            Hide();
            RootGrid.Opacity = 1;
            RootSlide.Y = 0;
        };
        RootGrid.BeginAnimation(OpacityProperty, fade);
        RootSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(0, 12, TimeSpan.FromMilliseconds(150)) { EasingFunction = ease });
    }

    private void AnimateTabReveal(UIElement panel, int slideDirection = 0)
    {
        if (_reduceEffectsMode)
        {
            panel.Opacity = 1.0;
            if (panel.RenderTransform is TranslateTransform existing)
            {
                existing.X = 0;
                existing.Y = 0;
            }
            return;
        }
        if (panel.RenderTransform is not TranslateTransform tt)
        {
            tt = new TranslateTransform();
            panel.RenderTransform = tt;
        }
        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
        panel.BeginAnimation(OpacityProperty, new DoubleAnimation(0.22, 1.0, TimeSpan.FromMilliseconds(220)) { EasingFunction = ease });
        if (slideDirection != 0)
        {
            tt.Y = 0;
            tt.BeginAnimation(TranslateTransform.XProperty, new DoubleAnimation(slideDirection * 18, 0, TimeSpan.FromMilliseconds(240)) { EasingFunction = ease });
        }
        else
        {
            tt.X = 0;
            tt.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(10, 0, TimeSpan.FromMilliseconds(230)) { EasingFunction = ease });
        }
    }

    private void ToggleWindowFromTray()
    {
        if (IsVisible && WindowState != WindowState.Minimized)
        {
            HideAnimated();
        }
        else
        {
            Show();
            WindowState = WindowState.Normal;
            if (!_isExpandedWindow) PositionNearTray();
            Activate();
            AnimatePopupOpen();
        }
    }

    private void EnsureClipboardHudWindow()
    {
        if (_clipboardHudWindow == null)
        {
            _clipboardHudWindow = new ClipboardHudWindow(_clipboardSvc);
            _clipboardHudWindow.StatusBannerRequested += msg => Dispatcher.BeginInvoke(() => _islandWindow?.ShowBanner(msg));
            var (_, ac, _) = AppAccentThemes[_accentThemeIndex];
            _clipboardHudWindow.ApplyTheme(ac, _reduceEffectsMode);
        }
    }

    private void ToggleClipboardHud()
    {
        EnsureClipboardHudWindow();
        _clipboardHudWindow!.ToggleOverlay();
    }

    private void ShowWindowAndOpenClipboard() => ToggleClipboardHud();

    private void BtnOpenClipboardHud_Click(object sender, RoutedEventArgs e) => ToggleClipboardHud();

    private void MainWindow_Closing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        if (!_allowRealClose)
        {
            e.Cancel = true;
            Hide();
            return;
        }
        _tickTimer.Stop();
        _updateCheckTimer.Stop();
        _displaySvc.SetNightLight(false);
        try { _clipboardHudWindow?.Close(); } catch { }
        _clipboardHudWindow = null;
        _skyLinkSvc.Stop();
        _launcherSvc.Dispose();
        _acrXmpSvc.Dispose();
        try { _acrReminderWindow?.Close(); } catch { }
        _acrReminderWindow = null;
        try { _launcherWindow?.Close(); } catch { }
        _launcherWindow = null;
        try { _islandWindow?.Close(); } catch { }
        _islandWindow = null;
        var hwnd = new WindowInteropHelper(this).Handle;
        if (hwnd != IntPtr.Zero)
        {
            UnregisterHotKey(hwnd, HOTKEY_CLIPBOARD_ID);
            UnregisterHotKey(hwnd, HOTKEY_LAUNCHER_ID);
            UnregisterHotKey(hwnd, HOTKEY_ACR_XMP_ID);
        }
        if (_trayIcon != null)
        {
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
        }
    }

    private void QuitCompletely()
    {
        _allowRealClose = true;
        Close();
        System.Windows.Application.Current.Shutdown();
    }

    // MARK: - Navigation

    private void TabBtn_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && int.TryParse(btn.Tag?.ToString(), out int idx))
            SelectMainTab(idx);
    }

    private void SelectMainTab(int idx)
    {
        int dir = idx == _currentMainTabIdx ? 0 : (idx > _currentMainTabIdx ? 1 : -1);
        _currentMainTabIdx = idx;
        PanelDisplays.Visibility = idx == 0 ? Visibility.Visible : Visibility.Collapsed;
        PanelSystem.Visibility = idx == 1 ? Visibility.Visible : Visibility.Collapsed;
        PanelProductivity.Visibility = idx == 2 ? Visibility.Visible : Visibility.Collapsed;
        PanelStartup.Visibility = idx == 3 ? Visibility.Visible : Visibility.Collapsed;
        PanelCleaner.Visibility = idx == 4 ? Visibility.Visible : Visibility.Collapsed;

        var ac = AppAccentThemes[_accentThemeIndex].Accent;
        var sec = AppAccentThemes[_accentThemeIndex].Secondary;
        var activeBg = new LinearGradientBrush(
            System.Windows.Media.Color.FromArgb(68, ac.R, ac.G, ac.B),
            System.Windows.Media.Color.FromArgb(36, sec.R, sec.G, sec.B),
            45);
        var activeBorder = new SolidColorBrush(System.Windows.Media.Color.FromArgb(120, sec.R, sec.G, sec.B));
        var activeFg = new SolidColorBrush(System.Windows.Media.Colors.White);
        var mutedFg = new SolidColorBrush(System.Windows.Media.Color.FromRgb(152, 162, 179));

        System.Windows.Controls.Button[] tabs = { TabBtnDisplays, TabBtnSystem, TabBtnProductivity, TabBtnStartup, TabBtnCleaner };
        for (int i = 0; i < tabs.Length; i++)
        {
            tabs[i].Background = i == idx ? activeBg : System.Windows.Media.Brushes.Transparent;
            tabs[i].BorderBrush = i == idx ? activeBorder : System.Windows.Media.Brushes.Transparent;
            tabs[i].Foreground = i == idx ? activeFg : mutedFg;
        }

        UIElement activePanel = idx switch
        {
            0 => PanelDisplays,
            1 => PanelSystem,
            2 => PanelProductivity,
            3 => PanelStartup,
            _ => PanelCleaner
        };
        AnimateTabReveal(activePanel, dir);

        if (idx == 1) RefreshTasksList();
        if (idx == 3) RefreshStartupList();
    }

    private void SysSubTab_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && int.TryParse(btn.Tag?.ToString(), out int sub))
        {
            SysSubPerf.Visibility = sub == 0 ? Visibility.Visible : Visibility.Collapsed;
            SysSubPower.Visibility = sub == 1 ? Visibility.Visible : Visibility.Collapsed;
            SysSubTasks.Visibility = sub == 2 ? Visibility.Visible : Visibility.Collapsed;

            SysSubBtnPerf.Style = (Style)FindResource(sub == 0 ? "PrimaryBtn" : "SecondaryBtn");
            SysSubBtnPower.Style = (Style)FindResource(sub == 1 ? "PrimaryBtn" : "SecondaryBtn");
            SysSubBtnTasks.Style = (Style)FindResource(sub == 2 ? "PrimaryBtn" : "SecondaryBtn");
            AnimateTabReveal(sub == 0 ? SysSubPerf : (sub == 1 ? SysSubPower : SysSubTasks));
            if (sub == 2) RefreshTasksList();
        }
    }

    // MARK: - Header Actions & Dynamic Island

    private void ApplyAccentTheme(int idx)
    {
        var (name, ac, sec) = AppAccentThemes[idx];
        Resources["AccentGradBrush"] = new LinearGradientBrush(ac, sec, 45);
        AmbientStopLeft.Color = System.Windows.Media.Color.FromArgb(72, ac.R, ac.G, ac.B);
        AmbientStopRight.Color = System.Windows.Media.Color.FromArgb(54, sec.R, sec.G, sec.B);
        BtnHeaderTheme.ToolTip = $"Chủ đề hiện tại: {name}";
        TxtBrightnessVal.Foreground = new SolidColorBrush(ac);
        TxtCpuStat.Foreground = new SolidColorBrush(ac);
        _launcherWindow?.ApplyTheme(ac, sec, _reduceEffectsMode);
        _clipboardHudWindow?.ApplyTheme(ac, _reduceEffectsMode);
    }

    private void BtnReduceEffects_Click(object sender, RoutedEventArgs e)
    {
        _reduceEffectsMode = !_reduceEffectsMode;
        BtnReduceEffects.Content = _reduceEffectsMode ? "⚡" : "✨";
        BtnReduceEffects.ToolTip = _reduceEffectsMode
            ? "Đang bật Chế độ Siêu Mượt (Tắt hiệu ứng) — bấm để bật lại"
            : "Đang bật Hiệu ứng đẹp — bấm để tắt hiệu ứng về chế độ siêu mượt";
        AmbientStopLeft.Color = _reduceEffectsMode ? System.Windows.Media.Colors.Transparent : System.Windows.Media.Color.FromArgb(72, AppAccentThemes[_accentThemeIndex].Accent.R, AppAccentThemes[_accentThemeIndex].Accent.G, AppAccentThemes[_accentThemeIndex].Accent.B);
        AmbientStopRight.Color = _reduceEffectsMode ? System.Windows.Media.Colors.Transparent : System.Windows.Media.Color.FromArgb(54, AppAccentThemes[_accentThemeIndex].Secondary.R, AppAccentThemes[_accentThemeIndex].Secondary.G, AppAccentThemes[_accentThemeIndex].Secondary.B);
        _islandWindow?.SetReduceEffects(_reduceEffectsMode);
        var (_, ac, sec) = AppAccentThemes[_accentThemeIndex];
        _launcherWindow?.ApplyTheme(ac, sec, _reduceEffectsMode);
        _clipboardHudWindow?.ApplyTheme(ac, _reduceEffectsMode);
    }

    private void BtnHeaderTheme_Click(object sender, RoutedEventArgs e)
    {
        _accentThemeIndex = (_accentThemeIndex + 1) % AppAccentThemes.Length;
        ApplyAccentTheme(_accentThemeIndex);
        SelectMainTab(_currentMainTabIdx);
        _islandWindow?.ShowBanner($"🎨 Đã đổi chủ đề: {AppAccentThemes[_accentThemeIndex].Name}");
    }

    private void EnsureIslandWindowVisible()
    {
        if (!_islandEnabled) return;
        if (_islandWindow == null)
        {
            _islandWindow = new DynamicIslandWindow();
            _islandWindow.AnnotateRequested += () => Dispatcher.Invoke(LaunchScreenshotAnnotator);
            _islandWindow.OcrRequested += () => Dispatcher.Invoke(() => BtnOcr_Click(this, new RoutedEventArgs()));
            _islandWindow.ClipboardRequested += () => Dispatcher.Invoke(ToggleClipboardHud);
        }
        if (!_islandWindow.IsVisible) _islandWindow.Show();
        _islandWindow.PositionTopCenter();
        SyncIslandButtons();
    }

    private void ToggleDynamicIsland()
    {
        _islandEnabled = !_islandEnabled;
        if (_islandEnabled)
        {
            EnsureIslandWindowVisible();
        }
        else
        {
            _islandWindow?.Hide();
        }
        SyncIslandButtons();
    }

    private void SyncIslandButtons()
    {
        BtnToggleIsland.Content = _islandEnabled ? "Đang Bật" : "Đang Tắt";
        BtnToggleIsland.Style = (Style)FindResource(_islandEnabled ? "PrimaryBtn" : "SecondaryBtn");
        BtnHeaderIsland.Style = (Style)FindResource(_islandEnabled ? "PrimaryBtn" : "SecondaryBtn");
    }

    private void BtnToggleIsland_Click(object sender, RoutedEventArgs e) => ToggleDynamicIsland();

    private void ComboIslandTheme_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!IsLoaded || ComboIslandTheme.SelectedIndex < 0) return;
        _islandWindow?.SetThemeIndex(ComboIslandTheme.SelectedIndex);
    }

    private void ComboIslandBorder_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!IsLoaded || ComboIslandBorder.SelectedIndex < 0) return;
        _islandWindow?.SetBorderEffectIndex(ComboIslandBorder.SelectedIndex);
    }

    private void BtnHeaderClipboard_Click(object sender, RoutedEventArgs e) => ToggleClipboardHud();

    // MARK: - SkyLauncher Spotlight (Windows)

    private void EnsureLauncherWindow()
    {
        if (_launcherWindow == null)
        {
            _launcherWindow = new SkyLauncherWindow(_launcherSvc, _clipboardSvc);
            var (_, ac, sec) = AppAccentThemes[_accentThemeIndex];
            _launcherWindow.ApplyTheme(ac, sec, _reduceEffectsMode);
        }
    }

    private void ToggleSkyLauncher()
    {
        EnsureLauncherWindow();
        _launcherWindow!.ToggleLauncher();
    }

    private void SyncLauncherUi()
    {
        bool on = _launcherSvc.Config.Enabled;
        BtnToggleLauncher.Content = on ? "Đang Bật" : "Đang Tắt";
        BtnToggleLauncher.Style = (Style)FindResource(on ? "PrimaryBtn" : "SecondaryBtn");
        BtnLauncherHotkey.Content = $"⌨ {_launcherSvc.HotkeyLabel}";
        BtnHeaderLauncher.ToolTip = $"Mở nhanh SkyLauncher Spotlight ({_launcherSvc.HotkeyLabel})";
        UpdateLauncherStatusUi();
    }

    private void UpdateLauncherStatusUi()
    {
        if (_launcherSvc.IsIndexing)
        {
            TxtLauncherStatus.Text = "Đang lập chỉ mục ứng dụng, tệp & bookmark...";
        }
        else
        {
            TxtLauncherStatus.Text = $"Đã lập chỉ mục {_launcherSvc.IndexedAppCount:N0} app • {_launcherSvc.IndexedFileCount:N0} tệp/thư mục • {_launcherSvc.IndexedBookmarkCount:N0} bookmark ({_launcherSvc.HotkeyLabel}).";
        }
    }

    private void BtnOpenLauncher_Click(object sender, RoutedEventArgs e) => ToggleSkyLauncher();

    private void BtnToggleLauncher_Click(object sender, RoutedEventArgs e)
    {
        _launcherSvc.SetEnabled(!_launcherSvc.Config.Enabled);
        RegisterLauncherHotkey();
        if (!_launcherSvc.Config.Enabled) _launcherWindow?.HideLauncher();
        SyncLauncherUi();
    }

    private async void BtnReindexLauncher_Click(object sender, RoutedEventArgs e)
    {
        TxtLauncherStatus.Text = "Đang quét lại toàn bộ chỉ mục...";
        await _launcherSvc.RebuildIndexAsync();
        UpdateLauncherStatusUi();
    }

    private void BtnLauncherHotkey_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new Window
        {
            Title = "Đổi phím tắt SkyLauncher",
            Width = 330,
            Height = 145,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Owner = this,
            Background = new SolidColorBrush(System.Windows.Media.Color.FromRgb(20, 22, 26)),
            Foreground = System.Windows.Media.Brushes.White,
            ResizeMode = ResizeMode.NoResize
        };
        var txt = new TextBlock
        {
            Text = $"Phím hiện tại: {_launcherSvc.HotkeyLabel}\n\nHãy nhấn tổ hợp phím mới (vd: Alt+Space, Ctrl+Space)...",
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            TextAlignment = TextAlignment.Center,
            FontSize = 12.5
        };
        dlg.Content = txt;
        dlg.PreviewKeyDown += (_, ke) =>
        {
            var key = ke.Key == Key.System ? ke.SystemKey : ke.Key;
            if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftShift or Key.RightShift or Key.LeftAlt or Key.RightAlt or Key.LWin or Key.RWin)
                return;

            uint mods = 0;
            if ((Keyboard.Modifiers & ModifierKeys.Control) != 0) mods |= 0x0002;
            if ((Keyboard.Modifiers & ModifierKeys.Alt) != 0) mods |= 0x0001;
            if ((Keyboard.Modifiers & ModifierKeys.Shift) != 0) mods |= 0x0004;
            if (mods == 0) return;

            uint vk = (uint)KeyInterop.VirtualKeyFromKey(key);
            _launcherSvc.UpdateHotkey(mods, vk);
            RegisterLauncherHotkey();
            SyncLauncherUi();
            ke.Handled = true;
            dlg.Close();
        };
        dlg.ShowDialog();
    }

    // MARK: - Adobe Camera Raw XMP Quick Save (Windows)

    private void SyncAcrXmpUi()
    {
        _suppressAcrUiEvents = true;
        try
        {
            var cfg = _acrXmpSvc.Config;
            BtnToggleAcrXmp.Content = cfg.Enabled ? "Đang Bật" : "Đang Tắt";
            BtnToggleAcrXmp.Style = (Style)FindResource(cfg.Enabled ? "PrimaryBtn" : "SecondaryBtn");
            BtnAcrHotkey.Content = $"⌨ {_acrXmpSvc.HotkeyLabel}";
            ChkAcrReminder.IsChecked = cfg.ReminderEnabled;
            ChkAcrHotkeyAll.IsChecked = cfg.HotkeySaveAll;
            ChkAcrSound.IsChecked = cfg.SoundEnabled;
            ComboAcrInterval.SelectedIndex = cfg.IntervalMinutes switch
            {
                2 => 0,
                5 => 2,
                10 => 3,
                _ => 1
            };
            bool hasBackup = !string.IsNullOrWhiteSpace(cfg.BackupFolderPath);
            BtnAcrPickBackup.Content = hasBackup ? $"📁 {Path.GetFileName(cfg.BackupFolderPath)}" : "📁 Backup .xmp…";
            BtnAcrOpenBackup.Visibility = hasBackup ? Visibility.Visible : Visibility.Collapsed;
            TxtAcrStatus.Text = _acrXmpSvc.LastStatus;
        }
        finally
        {
            _suppressAcrUiEvents = false;
        }
    }

    private void ShowAcrReminderHud(int minutesElapsed)
    {
        if (_acrReminderWindow == null)
        {
            _acrReminderWindow = new CameraRawReminderWindow();
            _acrReminderWindow.SaveAllRequested += () => _ = TriggerAcrXmpSaveAsync(true);
            _acrReminderWindow.SaveCurrentRequested += () => _ = TriggerAcrXmpSaveAsync(false);
            _acrReminderWindow.SnoozeRequested += () => _acrXmpSvc.SnoozeReminder();
        }
        _acrReminderWindow.ShowReminder(minutesElapsed, _acrXmpSvc.HotkeyLabel);
    }

    private async Task TriggerAcrXmpSaveAsync(bool selectAll)
    {
        var (outcome, msg) = await _acrXmpSvc.TriggerSaveAsync(selectAll);
        if (outcome is AcrSaveOutcome.Saved or AcrSaveOutcome.UpToDate)
            _islandWindow?.ShowBanner($"📸 {msg}");
    }

    private void BtnToggleAcrXmp_Click(object sender, RoutedEventArgs e)
    {
        _acrXmpSvc.Config.Enabled = !_acrXmpSvc.Config.Enabled;
        _acrXmpSvc.SaveConfig();
        RegisterAcrXmpHotkey();
        if (!_acrXmpSvc.Config.Enabled) _acrReminderWindow?.Hide();
        SyncAcrXmpUi();
    }

    private async void BtnAcrSaveAll_Click(object sender, RoutedEventArgs e) => await TriggerAcrXmpSaveAsync(true);
    private async void BtnAcrSaveOne_Click(object sender, RoutedEventArgs e) => await TriggerAcrXmpSaveAsync(false);

    private void ChkAcrOptions_Changed(object sender, RoutedEventArgs e)
    {
        if (_suppressAcrUiEvents || !IsLoaded) return;
        _acrXmpSvc.Config.ReminderEnabled = ChkAcrReminder.IsChecked == true;
        _acrXmpSvc.Config.HotkeySaveAll = ChkAcrHotkeyAll.IsChecked == true;
        _acrXmpSvc.Config.SoundEnabled = ChkAcrSound.IsChecked == true;
        if (!_acrXmpSvc.Config.ReminderEnabled) _acrReminderWindow?.Hide();
        _acrXmpSvc.SaveConfig();
    }

    private void ComboAcrInterval_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_suppressAcrUiEvents || !IsLoaded) return;
        if (ComboAcrInterval.SelectedItem is ComboBoxItem item && int.TryParse(item.Tag?.ToString(), out int mins))
        {
            _acrXmpSvc.Config.IntervalMinutes = mins;
            _acrXmpSvc.SaveConfig();
            _acrXmpSvc.SnoozeReminder();
        }
    }

    private async void BtnAcrCalibrate_Click(object sender, RoutedEventArgs e)
    {
        var (ok, msg) = await _acrXmpSvc.CalibrateRightRailAsync();
        if (ok) _islandWindow?.ShowBanner($"🎯 {msg}");
    }

    private void BtnAcrPickBackup_Click(object sender, RoutedEventArgs e)
    {
        using var dlg = new System.Windows.Forms.FolderBrowserDialog
        {
            Description = "Chọn thư mục ảnh RAW để tự sao lưu lịch sử .xmp (lưu tối đa 10 phiên bản trong .xmp_backup)",
            UseDescriptionForTitle = true
        };
        if (dlg.ShowDialog() == System.Windows.Forms.DialogResult.OK && !string.IsNullOrWhiteSpace(dlg.SelectedPath))
        {
            _acrXmpSvc.SetBackupFolder(dlg.SelectedPath);
            SyncAcrXmpUi();
        }
    }

    private void BtnAcrOpenBackup_Click(object sender, RoutedEventArgs e)
    {
        string folder = _acrXmpSvc.Config.BackupFolderPath;
        if (string.IsNullOrWhiteSpace(folder)) return;
        string backup = Path.Combine(folder, ".xmp_backup");
        try
        {
            Directory.CreateDirectory(backup);
            Process.Start(new ProcessStartInfo("explorer.exe", $"\"{backup}\"") { UseShellExecute = true });
        }
        catch { }
    }

    private void BtnAcrHotkey_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new Window
        {
            Title = "Đổi phím tắt lưu XMP Camera Raw",
            Width = 340,
            Height = 145,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Owner = this,
            Background = new SolidColorBrush(System.Windows.Media.Color.FromRgb(20, 22, 26)),
            Foreground = System.Windows.Media.Brushes.White,
            ResizeMode = ResizeMode.NoResize
        };
        var txt = new TextBlock
        {
            Text = $"Phím hiện tại: {_acrXmpSvc.HotkeyLabel}\n\nHãy nhấn tổ hợp phím mới (vd: Alt+Shift+S, Ctrl+Shift+S)...",
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            TextAlignment = TextAlignment.Center,
            FontSize = 12.5
        };
        dlg.Content = txt;
        dlg.PreviewKeyDown += (_, ke) =>
        {
            var key = ke.Key == Key.System ? ke.SystemKey : ke.Key;
            if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftShift or Key.RightShift or Key.LeftAlt or Key.RightAlt or Key.LWin or Key.RWin)
                return;

            uint mods = 0;
            if ((Keyboard.Modifiers & ModifierKeys.Control) != 0) mods |= 0x0002;
            if ((Keyboard.Modifiers & ModifierKeys.Alt) != 0) mods |= 0x0001;
            if ((Keyboard.Modifiers & ModifierKeys.Shift) != 0) mods |= 0x0004;
            if (mods == 0) return;

            uint vk = (uint)KeyInterop.VirtualKeyFromKey(key);
            _acrXmpSvc.UpdateHotkey(mods, vk);
            RegisterAcrXmpHotkey();
            SyncAcrXmpUi();
            ke.Handled = true;
            dlg.Close();
        };
        dlg.ShowDialog();
    }

    private void BtnHeaderMic_Click(object sender, RoutedEventArgs e) => StartupAndCleanerService.ToggleMicMuteKey();

    private void BtnCaffeinate_Click(object sender, RoutedEventArgs e)
    {
        bool next = !_sysMon.IsCaffeinateActive;
        _sysMon.SetCaffeinate(next);
        BtnCaffeinate.Content = next ? "☕ Bật" : "☕";
        BtnCaffeinate.Style = (Style)FindResource(next ? "PrimaryBtn" : "SecondaryBtn");
    }

    // MARK: - Tab 0: Displays

    private void LoadDisplayControls()
    {
        int? bright = _displaySvc.GetBrightnessPercent();
        if (bright.HasValue)
        {
            _suppressBrightnessEvent = true;
            SliderBrightness.Value = bright.Value;
            TxtBrightnessVal.Text = $"{bright.Value}%";
            _suppressBrightnessEvent = false;
        }
        else
        {
            TxtBrightnessVal.Text = "Màn rời";
            SliderBrightness.IsEnabled = false;
        }

        var modes = _displaySvc.GetCommonDisplayModes();
        ComboDisplayModes.ItemsSource = modes;
        var current = _displaySvc.GetCurrentDisplayMode();
        if (current != null)
        {
            ComboDisplayModes.SelectedItem = modes.FirstOrDefault(m => m.Label == current.Label) ?? modes.FirstOrDefault();
        }
    }

    private void SliderBrightness_ValueChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (_suppressBrightnessEvent || !IsLoaded) return;
        int val = (int)Math.Round(e.NewValue);
        TxtBrightnessVal.Text = $"{val}%";
        _displaySvc.SetBrightnessPercent(val);
    }

    private void BtnNightLight_Click(object sender, RoutedEventArgs e)
    {
        bool next = !_displaySvc.IsNightLightEnabled;
        _displaySvc.SetNightLight(next, (int)Math.Round(SliderWarmth.Value));
        BtnNightLight.Content = next ? "Đang Bật" : "Đang Tắt";
        BtnNightLight.Style = (Style)FindResource(next ? "PrimaryBtn" : "SecondaryBtn");
    }

    private void SliderWarmth_ValueChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (!IsLoaded) return;
        int val = (int)Math.Round(e.NewValue);
        TxtWarmthVal.Text = $"{val}%";
        if (_displaySvc.IsNightLightEnabled)
            _displaySvc.SetNightLight(true, val);
    }

    private void BtnApplyDisplayMode_Click(object sender, RoutedEventArgs e)
    {
        if (ComboDisplayModes.SelectedItem is DisplayModeOption opt)
        {
            bool ok = _displaySvc.ApplyDisplayMode(opt);
            if (!ok)
                System.Windows.MessageBox.Show("Không thể đổi sang chế độ màn hình này.", "SkyMyMac", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    private void BtnSnapWindow_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is string layout)
            _displaySvc.SnapLastWindow(layout);
    }

    // MARK: - Tab 1: System (Telemetry + Desktop/Laptop Power + Tasks)

    private void SampleTelemetry()
    {
        var ownHwnd = new WindowInteropHelper(this).Handle;
        _displaySvc.TrackForegroundWindow(ownHwnd);
        _acrXmpSvc.TickReminder(_acrReminderWindow?.IsVisible == true);

        var snap = _sysMon.Sample();
        TxtCpuStat.Text = $"{snap.CpuPercent:F0}%";
        TxtRamStat.Text = $"{snap.RamPercent:F0}%";
        TxtRamSub.Text = $"{snap.RamUsedGb:F1} / {snap.RamTotalGb:F0} GB";
        TxtCpuTemp.Text = snap.CpuTempCelsius.HasValue ? $"{snap.CpuTempCelsius.Value:F0}°C" : "";
        TxtPowerWatts.Text = snap.PowerWatts.HasValue ? $"{snap.PowerWatts.Value:F1} W" : "—";
        TxtNetStat.Text = $"↓ {snap.NetDownFormatted}   ↑ {snap.NetUpFormatted}";
        TxtLocalIp.Text = snap.LocalLanIp;
        _islandWindow?.UpdateSystemTelemetry(snap);

        TxtBatteryStatus.Text = snap.BatterySummary;
        if (snap.HasBattery)
        {
            TxtPowerDeviceType.Text = "🔋 Pin & Sạc (Laptop)";
            PanelLaptopBattery.Visibility = Visibility.Visible;
            PanelDesktopPower.Visibility = Visibility.Collapsed;

            if (snap.IsCharging && snap.BatteryPercent >= _batteryAlertThreshold && !_batteryAlertSentForCycle)
            {
                _batteryAlertSentForCycle = true;
                _trayIcon?.ShowBalloonTip(3500, "SkyMyMac Pin", $"Pin đã đạt ngưỡng tối ưu {snap.BatteryPercent}% (mục tiêu {_batteryAlertThreshold}%).", System.Windows.Forms.ToolTipIcon.Info);
            }
            else if (snap.BatteryPercent < _batteryAlertThreshold - 3)
            {
                _batteryAlertSentForCycle = false;
            }
        }
        else
        {
            TxtPowerDeviceType.Text = "🖥 Nguồn máy tính bàn (Desktop PC)";
            PanelLaptopBattery.Visibility = Visibility.Collapsed;
            PanelDesktopPower.Visibility = Visibility.Visible;
            TxtDesktopWattsDetail.Text = snap.PowerWatts.HasValue
                ? $"Máy tính bàn dùng nguồn trực tiếp (không có pin). Công suất cảm biến hiện tại: {snap.PowerWatts.Value:F1} W."
                : "Máy tính bàn dùng nguồn trực tiếp (không có pin). Mainboard không xuất cảm biến Watt qua WMI.";
        }
    }

    private void BtnBatteryAlertThreshold_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && int.TryParse(btn.Tag?.ToString(), out int pct))
        {
            _batteryAlertThreshold = pct;
            _batteryAlertSentForCycle = false;
            TxtBatteryThresholdNote.Text = $"Đang đặt nhắc sạc tối ưu ở {pct}% (Windows không cho phép app thứ 3 ngắt mạch sạc cứng nếu không có driver OEM).";
        }
    }

    private void BtnPowerPlan_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is string mode)
            SystemMonitorService.SetPowerPlan(mode);
    }

    private async void BtnScanBtBattery_Click(object sender, RoutedEventArgs e) => await RefreshBluetoothBatteryAsync();

    private async Task RefreshBluetoothBatteryAsync()
    {
        var items = await SystemMonitorService.GetBluetoothBatteryDevicesAsync();
        ListBtBattery.ItemsSource = items;
        TxtBtBatteryHint.Text = items.Count > 0
            ? $"Đang theo dõi {items.Count} phụ kiện Bluetooth • Cảnh báo khi ≤ 15%."
            : "Chưa thấy phụ kiện Bluetooth báo pin qua Windows PnP.";
        foreach (var dev in items)
        {
            if (dev.IsLow && _alertedLowBtDevices.Add(dev.Name))
            {
                _islandWindow?.ShowBanner($"🪫 {dev.Name} pin yếu ({dev.BatteryPercent}%)!");
            }
        }
    }

    // SkyAI Config Handlers
    private void LoadAiSettingsUi()
    {
        _skyAiSvc.LoadSettings();
        int idx = _skyAiSvc.Settings.Provider switch
        {
            "openai" => 1,
            "ollama" => 2,
            "custom" => 3,
            _ => 0
        };
        ComboAiProvider.SelectedIndex = idx;
        TxtAiApiKey.Text = _skyAiSvc.Settings.ApiKey;
        TxtAiModel.Text = _skyAiSvc.Settings.Model;
    }

    private void ComboAiProvider_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!IsLoaded || ComboAiProvider.SelectedItem is not ComboBoxItem item || item.Tag is not string prov) return;
        TxtAiModel.Text = SkyAiService.DefaultModelFor(prov);
    }

    private void BtnSaveAiSettings_Click(object sender, RoutedEventArgs e)
    {
        string prov = (ComboAiProvider.SelectedItem as ComboBoxItem)?.Tag?.ToString() ?? "gemini";
        _skyAiSvc.SaveSettings(prov, TxtAiApiKey.Text, TxtAiModel.Text, SkyAiService.DefaultEndpointFor(prov));
        _islandWindow?.ReloadAiSettings();
        TxtAiConfigStatus.Text = $"✓ Đã lưu cấu hình SkyAI ({prov.ToUpperInvariant()} / {_skyAiSvc.Settings.Model}).";
    }

    private void BtnGetFreeGeminiKey_Click(object sender, RoutedEventArgs e) => SkyAiService.OpenFreeGeminiKeyPage();

    private void BtnOpenIslandAi_Click(object sender, RoutedEventArgs e)
    {
        _islandEnabled = true;
        EnsureIslandWindowVisible();
        _islandWindow?.OpenSkyAiPanel();
    }

    private async void BtnOptimizeRam_Click(object sender, RoutedEventArgs e)
    {
        TxtOptimizerStatus.Text = "Đang tối ưu bộ nhớ RAM...";
        var (trimmed, mb) = await Task.Run(() => StartupAndCleanerService.OptimizeRamWorkingSet());
        TxtOptimizerStatus.Text = $"⚡ Đã giải phóng {mb:F0} MB RAM từ {trimmed} tiến trình!";
        _islandWindow?.ShowBanner($"⚡ Đã giải phóng {mb:F0} MB RAM");
    }

    private void BtnWingetUpgrade_Click(object sender, RoutedEventArgs e)
    {
        StartupAndCleanerService.LaunchWingetUpgradeAll();
        TxtOptimizerStatus.Text = "📦 Đã mở Winget để cập nhật toàn bộ phần mềm Windows.";
    }

    private void RefreshTasksList() => ListProcesses.ItemsSource = SystemMonitorService.GetTopProcesses(30);
    private void BtnRefreshTasks_Click(object sender, RoutedEventArgs e) => RefreshTasksList();
    private void BtnKillProcess_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is int pid)
        {
            SystemMonitorService.KillProcess(pid);
            RefreshTasksList();
        }
    }

    // MARK: - Tab 2: Productivity (Clipboard + Hotkey + Studio + AdBlock + Quick Actions + SkyLink)

    private void RefreshClipboardList()
    {
        ListClipHistory.ItemsSource = _clipboardSvc.Filter(TxtClipSearch?.Text ?? "").ToList();
    }

    private void TxtClipSearch_TextChanged(object sender, TextChangedEventArgs e) => RefreshClipboardList();

    private void BtnToggleClipMonitor_Click(object sender, RoutedEventArgs e)
    {
        _clipboardSvc.IsMonitoringEnabled = !_clipboardSvc.IsMonitoringEnabled;
        BtnToggleClipMonitor.Content = _clipboardSvc.IsMonitoringEnabled ? "Bật" : "Tắt";
        BtnToggleClipMonitor.Style = (Style)FindResource(_clipboardSvc.IsMonitoringEnabled ? "PrimaryBtn" : "SecondaryBtn");
    }

    private void BtnClipHotkey_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new Window
        {
            Title = "Đổi phím tắt Clipboard",
            Width = 320,
            Height = 140,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Owner = this,
            Background = new SolidColorBrush(System.Windows.Media.Color.FromRgb(20, 22, 26)),
            Foreground = System.Windows.Media.Brushes.White,
            ResizeMode = ResizeMode.NoResize
        };
        var txt = new TextBlock
        {
            Text = $"Phím hiện tại: {_clipboardSvc.HotkeyLabel}\n\nHãy nhấn tổ hợp phím mới (vd: Ctrl+Shift+C)...",
            HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            TextAlignment = TextAlignment.Center,
            FontSize = 12.5
        };
        dlg.Content = txt;
        dlg.PreviewKeyDown += (_, ke) =>
        {
            var key = ke.Key == Key.System ? ke.SystemKey : ke.Key;
            if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftShift or Key.RightShift or Key.LeftAlt or Key.RightAlt or Key.LWin or Key.RWin)
                return;

            uint mods = 0;
            if ((Keyboard.Modifiers & ModifierKeys.Control) != 0) mods |= 0x0002;
            if ((Keyboard.Modifiers & ModifierKeys.Alt) != 0) mods |= 0x0001;
            if ((Keyboard.Modifiers & ModifierKeys.Shift) != 0) mods |= 0x0004;
            if (mods == 0) return;

            uint vk = (uint)KeyInterop.VirtualKeyFromKey(key);
            _clipboardSvc.UpdateHotkey(mods, vk);
            RegisterClipboardHotkey();
            BtnClipHotkey.Content = $"⌨ {_clipboardSvc.HotkeyLabel}";
            ke.Handled = true;
            dlg.Close();
        };
        dlg.ShowDialog();
    }

    private void BtnCopyClipItem_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is ClipboardItemModel item)
            _clipboardSvc.CopyToSystemClipboard(item);
    }

    private void BtnPinClipItem_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is ClipboardItemModel item)
        {
            _clipboardSvc.TogglePin(item);
            RefreshClipboardList();
        }
    }

    private void ListClipHistory_MouseDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (ListClipHistory.SelectedItem is ClipboardItemModel item)
            _clipboardSvc.CopyToSystemClipboard(item);
    }

    private void BtnClearClip_Click(object sender, RoutedEventArgs e)
    {
        _clipboardSvc.ClearUnpinned();
        RefreshClipboardList();
    }

    // Studio Nhanh
    private async void LaunchScreenshotAnnotator()
    {
        bool wasVisible = IsVisible;
        if (wasVisible) Hide();
        await Task.Delay(180);
        var bmp = StudioToolsService.CaptureRegionBitmap();
        if (bmp != null)
        {
            var editor = new ScreenshotAnnotationWindow(bmp);
            editor.Show();
            editor.Activate();
            TxtStudioStatus.Text = "Đã mở trình chú thích ảnh (vẽ, mũi tên, che mờ Mosaic).";
        }
        else if (wasVisible)
        {
            Show();
            Activate();
        }
    }

    private void BtnAnnotateScreenshot_Click(object sender, RoutedEventArgs e) => LaunchScreenshotAnnotator();

    private async void BtnOcr_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        await Task.Delay(180);
        string text = await StudioToolsService.CaptureAndOcrScreenRegionAsync();
        Show();
        Activate();
        TxtStudioStatus.Text = string.IsNullOrWhiteSpace(text) ? "Đã huỷ hoặc không có chữ." : $"Đã bóc & chép OCR ({text.Length} ký tự).";
    }

    private async void BtnColorPicker_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        await Task.Delay(180);
        string? hex = StudioToolsService.PickScreenHexColor();
        Show();
        Activate();
        TxtStudioStatus.Text = hex != null ? $"Đã chép mã màu {hex}" : "Đã huỷ chấm màu.";
    }

    private void BtnCompressImg_Click(object sender, RoutedEventArgs e) => TxtStudioStatus.Text = StudioToolsService.CompressOrConvertImages(false);
    private void BtnConvertJpg_Click(object sender, RoutedEventArgs e) => TxtStudioStatus.Text = StudioToolsService.CompressOrConvertImages(true);

    // AdBlock
    private void RefreshAdBlockUI(int level)
    {
        var (active, count) = _adBlockSvc.ReadActiveState();
        BtnToggleAdBlock.Content = active ? "Đang Bật" : "Đang Tắt";
        BtnToggleAdBlock.Style = (Style)FindResource(active ? "PrimaryBtn" : "SecondaryBtn");
        BtnAdLevelBasic.Style = (Style)FindResource(level == 0 ? "PrimaryBtn" : "SecondaryBtn");
        BtnAdLevelStd.Style = (Style)FindResource(level == 1 ? "PrimaryBtn" : "SecondaryBtn");
        BtnAdLevelStrict.Style = (Style)FindResource(level == 2 ? "PrimaryBtn" : "SecondaryBtn");
        if (active && count > 0)
            TxtAdBlockSub.Text = $"Đang chặn {count:N0} tên miền quảng cáo qua tệp hosts";
        else
            TxtAdBlockSub.Text = "Chặn bằng tệp hosts hệ thống + Flush DNS";
    }

    private async void BtnToggleAdBlock_Click(object sender, RoutedEventArgs e)
    {
        var (active, _) = _adBlockSvc.ReadActiveState();
        var (ok, msg) = active
            ? await _adBlockSvc.ClearAsync()
            : await _adBlockSvc.ApplyAsync(WinAdBlockLevel.Standard);
        RefreshAdBlockUI(1);
        TxtAdBlockStatus.Text = msg;
        if (!ok && msg.Contains("Admin", StringComparison.OrdinalIgnoreCase))
            PromptElevateAdmin();
    }

    private async void BtnAdLevel_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && int.TryParse(btn.Tag?.ToString(), out int lvl))
        {
            var adLvl = (WinAdBlockLevel)Math.Clamp(lvl, 0, 2);
            var (ok, msg) = await _adBlockSvc.ApplyAsync(adLvl);
            RefreshAdBlockUI(lvl);
            TxtAdBlockStatus.Text = msg;
            if (!ok && msg.Contains("Admin", StringComparison.OrdinalIgnoreCase))
                PromptElevateAdmin();
        }
    }

    private void BtnAddWhitelist_Click(object sender, RoutedEventArgs e)
    {
        string d = TxtWhitelistDomain.Text.Trim();
        if (string.IsNullOrEmpty(d)) return;
        _adBlockSvc.AddWhitelist(d);
        TxtWhitelistDomain.Clear();
        TxtAdBlockStatus.Text = $"Đã thêm {d} vào danh sách ngoại lệ.";
    }

    private static void PromptElevateAdmin()
    {
        var res = System.Windows.MessageBox.Show(
            "Chỉnh sửa tệp hosts để chặn quảng cáo toàn máy cần quyền Administrator.\nBạn có muốn khởi động lại SkyMyMac với quyền Admin ngay không?",
            "Cần quyền Administrator", MessageBoxButton.YesNo, MessageBoxImage.Question);
        if (res == MessageBoxResult.Yes)
        {
            try
            {
                string exe = Environment.ProcessPath ?? Process.GetCurrentProcess().MainModule?.FileName ?? "";
                Process.Start(new ProcessStartInfo(exe) { UseShellExecute = true, Verb = "runas" });
                System.Windows.Application.Current.Shutdown();
            }
            catch { }
        }
    }

    // Quick Windows Actions
    private void BtnFlushDns_Click(object sender, RoutedEventArgs e)
    {
        bool ok = StartupAndCleanerService.FlushDns();
        _trayIcon?.ShowBalloonTip(2000, "SkyMyMac", ok ? "Đã làm sạch bộ nhớ đệm DNS." : "Không thể Flush DNS.", System.Windows.Forms.ToolTipIcon.Info);
    }

    private void BtnRestartExplorer_Click(object sender, RoutedEventArgs e) => StartupAndCleanerService.RestartExplorer();
    private void BtnToggleHiddenFiles_Click(object sender, RoutedEventArgs e)
    {
        bool shown = StartupAndCleanerService.ToggleHiddenFiles();
        _trayIcon?.ShowBalloonTip(2000, "SkyMyMac", shown ? "Đã bật hiện tệp ẩn (nhấn F5 trong Explorer)." : "Đã ẩn lại tệp ẩn.", System.Windows.Forms.ToolTipIcon.Info);
    }
    private void BtnSleepDisplay_Click(object sender, RoutedEventArgs e) => StartupAndCleanerService.SleepDisplay();

    // SkyLink (cuối danh sách)
    private void RefreshPeersList()
    {
        var list = _skyLinkSvc.GetPeers().Select(p => $"💻 {p.Name} ({p.Host})").ToList();
        ListPeers.ItemsSource = list.Count > 0 ? list : new List<string> { "Chưa thấy máy Mac nào cùng Wi-Fi/LAN..." };
    }

    private void BtnToggleSkyLink_Click(object sender, RoutedEventArgs e)
    {
        if (_skyLinkSvc.IsRunning)
        {
            _skyLinkSvc.Stop();
            BtnToggleSkyLink.Content = "Đang Tắt";
            BtnToggleSkyLink.Style = (Style)FindResource("SecondaryBtn");
        }
        else
        {
            _skyLinkSvc.Start();
            BtnToggleSkyLink.Content = "Đang Bật";
            BtnToggleSkyLink.Style = (Style)FindResource("PrimaryBtn");
        }
    }

    private void BtnSavePin_Click(object sender, RoutedEventArgs e)
    {
        _skyLinkSvc.SetPin(TxtSkyLinkPin.Text);
        TxtSkyLinkPin.Text = _skyLinkSvc.PairingPin;
        TxtSkyLinkStatus.Text = $"Đã lưu mã PIN {_skyLinkSvc.PairingPin}.";
    }

    private void BtnNewPin_Click(object sender, RoutedEventArgs e)
    {
        TxtSkyLinkPin.Text = _skyLinkSvc.RegeneratePin();
    }

    private void BtnToggleManualIp_Click(object sender, RoutedEventArgs e)
    {
        PanelManualIpRow.Visibility = PanelManualIpRow.Visibility == Visibility.Visible ? Visibility.Collapsed : Visibility.Visible;
    }

    private void BtnConnectManualIp_Click(object sender, RoutedEventArgs e)
    {
        _skyLinkSvc.AddManualPeer(TxtManualMacIp.Text);
        RefreshPeersList();
    }

    private async void BtnSendHandoff_Click(object sender, RoutedEventArgs e)
    {
        await _skyLinkSvc.SendHandoffUrlAsync(TxtHandoffUrl.Text);
        TxtHandoffUrl.Clear();
    }

    private async void BtnSendFileToMac_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new Microsoft.Win32.OpenFileDialog { Title = "Chọn tệp gửi sang máy Mac (≤ 15 MB)" };
        if (dlg.ShowDialog() == true)
            await _skyLinkSvc.SendFileAsync(dlg.FileName);
    }

    private void ChkEnableMobileQr_Changed(object sender, RoutedEventArgs e)
    {
        bool show = ChkEnableMobileQr.IsChecked == true;
        PanelMobileQr.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        if (show) RenderMobileQr();
    }

    private void RenderMobileQr()
    {
        TxtMobileUrl.Text = _skyLinkSvc.GetMobilePortalUrl();
        ImgMobileQr.Source = _skyLinkSvc.GenerateMobilePortalQrImage();
    }

    // MARK: - Tab 3: Startup

    private void RefreshStartupList()
    {
        bool self = SystemMonitorService.IsLaunchAtStartupEnabled();
        BtnToggleSelfStartup.Content = self ? "Đang Bật" : "Đang Tắt";
        BtnToggleSelfStartup.Style = (Style)FindResource(self ? "PrimaryBtn" : "SecondaryBtn");
        ListStartupItems.ItemsSource = StartupAndCleanerService.GetStartupItems();
    }

    private void BtnToggleSelfStartup_Click(object sender, RoutedEventArgs e)
    {
        SystemMonitorService.SetLaunchAtStartup(!SystemMonitorService.IsLaunchAtStartupEnabled());
        RefreshStartupList();
    }

    private void BtnToggleStartupEntry_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is StartupAppEntry entry)
        {
            StartupAndCleanerService.SetStartupItemEnabled(entry, !entry.IsEnabled);
            RefreshStartupList();
        }
    }

    // MARK: - Tab 4: Cleaner

    private async void BtnScanJunk_Click(object sender, RoutedEventArgs e)
    {
        TxtJunkScanSummary.Text = "Đang quét rác hệ thống, Cache lập trình, AI Models & Bộ cài cũ...";
        var (temp, browser, dev, ai, inst) = await Task.Run(() => StartupAndCleanerService.ScanExtendedJunkSize());
        double mb = 1024.0 * 1024.0;
        TxtJunkScanSummary.Text = $"Temp: {temp / mb:F1} MB • Trình duyệt: {browser / mb:F1} MB • Dev: {dev / mb:F1} MB • AI: {ai / mb:F1} MB • Bộ cài cũ: {inst / mb:F1} MB.";
    }

    private async void BtnCleanJunkNow_Click(object sender, RoutedEventArgs e)
    {
        bool cTemp = ChkCleanTemp.IsChecked == true;
        bool cBrowser = ChkCleanBrowser.IsChecked == true;
        bool cDev = ChkCleanDev.IsChecked == true;
        bool cAi = ChkCleanAi.IsChecked == true;
        bool cInst = ChkCleanInstallers.IsChecked == true;
        bool cRec = ChkCleanRecycle.IsChecked == true;
        TxtCleanResult.Text = "Đang dọn dẹp...";
        var (cnt, freed) = await Task.Run(() => StartupAndCleanerService.CleanExtendedJunk(cTemp, cBrowser, cDev, cAi, cInst, cRec));
        TxtCleanResult.Text = $"✨ Đã dọn {cnt:N0} tệp, giải phóng {freed / (1024.0 * 1024):F1} MB.";
        _islandWindow?.ShowBanner($"🧹 Đã dọn {freed / (1024.0 * 1024):F1} MB rác!");
    }

    private void BtnScanLargeFiles_Click(object sender, RoutedEventArgs e)
    {
        ListLargeFiles.ItemsSource = StartupAndCleanerService.FindLargeFiles();
    }

    private void BtnTrashLargeFile_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is string path)
        {
            if (StartupAndCleanerService.MoveToRecycleBin(path))
                ListLargeFiles.ItemsSource = StartupAndCleanerService.FindLargeFiles();
        }
    }

    // MARK: - Footer

    private void BtnDoanhMenu_Click(object sender, RoutedEventArgs e)
    {
        if (BtnDoanhMenu.ContextMenu != null)
        {
            BtnDoanhMenu.ContextMenu.PlacementTarget = BtnDoanhMenu;
            BtnDoanhMenu.ContextMenu.IsOpen = true;
        }
    }

    private void MenuZaloGroup_Click(object sender, RoutedEventArgs e) => OpenUrl("https://zalo.me/g/ds7ajncilihx3uzd1syg");
    private void MenuZaloContact_Click(object sender, RoutedEventArgs e) => OpenUrl("https://zalo.me/0868326832");
    private void MenuGitHub_Click(object sender, RoutedEventArgs e) => OpenUrl("https://github.com/fast4gvpn/SKYMYMAC/releases");

    private void BtnServicesInfo_Click(object sender, RoutedEventArgs e)
    {
        System.Windows.MessageBox.Show(
            "SkyMyMac for Windows v2.3.2 — Liquid Glass 2.0, Notch Dashboard, Auto-Update & Continuity\nTác giả: Doanh\n\n• Box Zalo Hỗ Trợ: https://zalo.me/g/ds7ajncilihx3uzd1syg\n• Zalo Tư Vấn: 08 6832 6832\n• Chuyên: Tài khoản AI, Đồ họa, Cloud, Phần mềm bản quyền.",
            "Giới thiệu & Dịch vụ TK",
            MessageBoxButton.OK,
            MessageBoxImage.Information);
    }

    private void BtnExpandWindow_Click(object sender, RoutedEventArgs e)
    {
        _isExpandedWindow = !_isExpandedWindow;
        Width = _isExpandedWindow ? 580 : 420;
        Height = _isExpandedWindow ? 680 : 640;
        BtnExpandWindow.Content = _isExpandedWindow ? "⤡ Thu gọn" : "⤢ Mở rộng";
        if (!_isExpandedWindow) PositionNearTray();
    }

    private async void BtnHeaderUpdate_Click(object sender, RoutedEventArgs e)
    {
        if (_updaterSvc.AvailableUpdate != null)
        {
            var info = _updaterSvc.AvailableUpdate;
            var res = System.Windows.MessageBox.Show(
                $"Đã có bản mới SkyMyMac Windows v{info.Version} (hiện tại: v{_updaterSvc.CurrentVersion}).\n\nTải và tự động cập nhật ngay bây giờ?",
                "Cập nhật tự động SkyMyMac",
                MessageBoxButton.YesNo,
                MessageBoxImage.Information);
            if (res == MessageBoxResult.Yes)
            {
                BtnHeaderUpdate.Content = "Đang tải...";
                bool ok = await _updaterSvc.DownloadAndInstallAsync(info);
                if (ok)
                {
                    QuitCompletely();
                }
                else
                {
                    BtnHeaderUpdate.Content = $"⬆ Cập nhật v{info.Version}";
                }
            }
            return;
        }

        BtnHeaderUpdate.Content = "Đang kiểm tra...";
        var found = await _updaterSvc.CheckForUpdatesAsync(true);
        if (found == null)
        {
            BtnHeaderUpdate.Content = $"Windows v{_updaterSvc.CurrentVersion} ✓";
            _islandWindow?.ShowBanner($"✓ Đang dùng bản mới nhất v{_updaterSvc.CurrentVersion}");
        }
    }

    private void BtnQuitApp_Click(object sender, RoutedEventArgs e) => QuitCompletely();

    private static void OpenUrl(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); } catch { }
    }
}
