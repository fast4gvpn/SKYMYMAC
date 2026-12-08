using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using SkyMyWin.Services;

namespace SkyMyWin;

public partial class MainWindow : Window
{
    [DllImport("user32.dll")]
    private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll")]
    private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    private const uint MOD_CONTROL = 0x0002;
    private const uint MOD_SHIFT = 0x0004;
    private const int HK_CLIPBOARD = 9101; // Ctrl+Shift+V
    private const int HK_OCR = 9102;       // Ctrl+Shift+O
    private const int HK_COLOR = 9103;     // Ctrl+Shift+P

    private readonly SkyLinkService _skyLink = new();
    private readonly ClipboardHistoryService _clipService = new();
    private readonly WindowsAdBlockService _adBlock = new();
    private readonly SystemMonitorService _sysMon = new();
    private readonly System.Windows.Threading.DispatcherTimer _uiTimer;
    private System.Windows.Forms.NotifyIcon? _trayIcon;
    private bool _allowRealExit;

    public MainWindow()
    {
        InitializeComponent();
        SetupTrayIcon();

        TxtSkyLinkPin.Text = _skyLink.PairingPin;
        _skyLink.StatusChanged += msg => Dispatcher.Invoke(() => TxtSkyLinkStatus.Text = msg);
        _skyLink.PeersChanged += () => Dispatcher.Invoke(RefreshPeersUi);
        _skyLink.NotificationRequested += (title, body) =>
            _trayIcon?.ShowBalloonTip(2500, title, body, System.Windows.Forms.ToolTipIcon.Info);

        _skyLink.Start();
        RefreshMobileQrUi();
        RefreshClipboardUi();
        RefreshAdBlockUi();
        ChkStartup.IsChecked = SystemMonitorService.IsLaunchAtStartupEnabled();

        _clipService.Items.CollectionChanged += (_, _) => Dispatcher.Invoke(RefreshClipboardUi);

        _uiTimer = new System.Windows.Threading.DispatcherTimer
        {
            Interval = TimeSpan.FromSeconds(2)
        };
        _uiTimer.Tick += (_, _) => RefreshSystemMetricsUi();
        _uiTimer.Start();
        RefreshSystemMetricsUi();
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        var handle = new WindowInteropHelper(this).Handle;
        var source = HwndSource.FromHwnd(handle);
        source?.AddHook(WndProc);

        RegisterHotKey(handle, HK_CLIPBOARD, MOD_CONTROL | MOD_SHIFT, 0x56); // V
        RegisterHotKey(handle, HK_OCR, MOD_CONTROL | MOD_SHIFT, 0x4F);       // O
        RegisterHotKey(handle, HK_COLOR, MOD_CONTROL | MOD_SHIFT, 0x50);     // P
    }

    private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        const int WM_HOTKEY = 0x0312;
        if (msg == WM_HOTKEY)
        {
            int id = wParam.ToInt32();
            if (id == HK_CLIPBOARD)
            {
                ShowFromTray();
                SwitchTab(1);
                TxtClipSearch.Focus();
                handled = true;
            }
            else if (id == HK_OCR)
            {
                BtnOcr_Click(this, new RoutedEventArgs());
                handled = true;
            }
            else if (id == HK_COLOR)
            {
                BtnColorPick_Click(this, new RoutedEventArgs());
                handled = true;
            }
        }
        return IntPtr.Zero;
    }

    protected override void OnClosing(System.ComponentModel.CancelEventArgs e)
    {
        if (!_allowRealExit)
        {
            e.Cancel = true;
            Hide();
            _trayIcon?.ShowBalloonTip(1800, "SkyMyMac vẫn đang chạy nền",
                "Đồng bộ Clipboard SkyLink & phím tắt vẫn hoạt động dưới khay hệ thống.",
                System.Windows.Forms.ToolTipIcon.Info);
            return;
        }

        var handle = new WindowInteropHelper(this).Handle;
        UnregisterHotKey(handle, HK_CLIPBOARD);
        UnregisterHotKey(handle, HK_OCR);
        UnregisterHotKey(handle, HK_COLOR);
        _uiTimer.Stop();
        _sysMon.SetCaffeinate(false);
        _skyLink.Dispose();
        if (_trayIcon != null)
        {
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
        }
        base.OnClosing(e);
    }

    private void SetupTrayIcon()
    {
        var menu = new System.Windows.Forms.ContextMenuStrip();
        menu.Items.Add("⚡ Mở SkyMyMac", null, (_, _) => Dispatcher.Invoke(ShowFromTray));
        menu.Items.Add("📋 Lịch sử Clipboard (Ctrl+Shift+V)", null, (_, _) => Dispatcher.Invoke(() => { ShowFromTray(); SwitchTab(1); }));
        menu.Items.Add("🔍 Bóc chữ OCR (Ctrl+Shift+O)", null, (_, _) => Dispatcher.Invoke(() => BtnOcr_Click(this, new RoutedEventArgs())));
        menu.Items.Add("🎨 Chấm màu #HEX (Ctrl+Shift+P)", null, (_, _) => Dispatcher.Invoke(() => BtnColorPick_Click(this, new RoutedEventArgs())));
        menu.Items.Add(new System.Windows.Forms.ToolStripSeparator());
        menu.Items.Add("⏻ Thoát hẳn SkyMyMac", null, (_, _) => Dispatcher.Invoke(ExitApplication));

        _trayIcon = new System.Windows.Forms.NotifyIcon
        {
            Icon = System.Drawing.SystemIcons.Shield,
            Visible = true,
            Text = "SkyMyMac for Windows v1.6.0",
            ContextMenuStrip = menu
        };
        _trayIcon.DoubleClick += (_, _) => Dispatcher.Invoke(ShowFromTray);
    }

    private void ShowFromTray()
    {
        Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
    }

    private void ExitApplication()
    {
        _allowRealExit = true;
        Close();
        System.Windows.Application.Current.Shutdown();
    }

    private void TabBtn_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && int.TryParse(btn.Tag?.ToString(), out int idx))
            SwitchTab(idx);
    }

    private void SwitchTab(int index)
    {
        PanelSkyLink.Visibility = index == 0 ? Visibility.Visible : Visibility.Collapsed;
        PanelClip.Visibility = index == 1 ? Visibility.Visible : Visibility.Collapsed;
        PanelAdBlock.Visibility = index == 2 ? Visibility.Visible : Visibility.Collapsed;
        PanelStudio.Visibility = index == 3 ? Visibility.Visible : Visibility.Collapsed;
        PanelSystem.Visibility = index == 4 ? Visibility.Visible : Visibility.Collapsed;

        var primary = (Style)FindResource("PrimaryBtn");
        var secondary = (Style)FindResource("SecondaryBtn");
        TabBtnSkyLink.Style = index == 0 ? primary : secondary;
        TabBtnClip.Style = index == 1 ? primary : secondary;
        TabBtnAdBlock.Style = index == 2 ? primary : secondary;
        TabBtnStudio.Style = index == 3 ? primary : secondary;
        TabBtnSystem.Style = index == 4 ? primary : secondary;
    }

    // MARK: - SkyLink Handlers

    private void RefreshPeersUi()
    {
        ListPeers.Items.Clear();
        var peers = _skyLink.GetPeers();
        if (peers.Count == 0)
        {
            ListPeers.Items.Add("Đang dò máy Mac cùng mạng Wi-Fi (hãy bật SkyLink trên máy Mac)...");
        }
        else
        {
            foreach (var p in peers)
                ListPeers.Items.Add($"💻 {p.Name} — {p.Host}:{p.Port}");
        }
    }

    private void RefreshMobileQrUi()
    {
        TxtMobileUrl.Text = _skyLink.GetMobilePortalUrl();
        try { ImgMobileQr.Source = _skyLink.GenerateMobilePortalQrImage(); } catch { }
        RefreshPeersUi();
    }

    private void BtnToggleSkyLink_Click(object sender, RoutedEventArgs e)
    {
        if (_skyLink.IsRunning)
        {
            _skyLink.Stop();
            BtnToggleSkyLink.Content = "Đang Tắt";
            BtnToggleSkyLink.Style = (Style)FindResource("SecondaryBtn");
        }
        else
        {
            _skyLink.Start();
            BtnToggleSkyLink.Content = "Đang Bật ✓";
            BtnToggleSkyLink.Style = (Style)FindResource("PrimaryBtn");
            RefreshMobileQrUi();
        }
    }

    private void BtnSavePin_Click(object sender, RoutedEventArgs e)
    {
        _skyLink.SetPin(TxtSkyLinkPin.Text);
        TxtSkyLinkPin.Text = _skyLink.PairingPin;
        RefreshMobileQrUi();
    }

    private void BtnNewPin_Click(object sender, RoutedEventArgs e)
    {
        TxtSkyLinkPin.Text = _skyLink.RegeneratePin();
        RefreshMobileQrUi();
    }

    private void BtnConnectManualIp_Click(object sender, RoutedEventArgs e)
    {
        _skyLink.AddManualPeer(TxtManualMacIp.Text);
        TxtManualMacIp.Clear();
    }

    private async void BtnSendHandoff_Click(object sender, RoutedEventArgs e)
    {
        await _skyLink.SendHandoffUrlAsync(TxtHandoffUrl.Text);
        TxtHandoffUrl.Clear();
    }

    private async void BtnSendFileToMac_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new Microsoft.Win32.OpenFileDialog { Title = "Chọn tệp gửi sang máy Mac (tối đa 15 MB)" };
        if (dlg.ShowDialog() == true)
            await _skyLink.SendFileAsync(dlg.FileName);
    }

    // MARK: - Clipboard Handlers

    private void RefreshClipboardUi()
    {
        ListClipboard.ItemsSource = _clipService.Filter(TxtClipSearch.Text).ToList();
    }

    private void TxtClipSearch_TextChanged(object sender, TextChangedEventArgs e) => RefreshClipboardUi();

    private void ListClipboard_MouseDoubleClick(object sender, System.Windows.Input.MouseButtonEventArgs e)
    {
        if (ListClipboard.SelectedItem is ClipboardItemModel item)
        {
            _clipService.CopyToSystemClipboard(item);
            RefreshClipboardUi();
        }
    }

    private void BtnCopyClipItem_Click(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement fe && fe.Tag is ClipboardItemModel item)
        {
            _clipService.CopyToSystemClipboard(item);
            RefreshClipboardUi();
        }
    }

    private void BtnPinClipItem_Click(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement fe && fe.Tag is ClipboardItemModel item)
        {
            _clipService.TogglePin(item);
            RefreshClipboardUi();
        }
    }

    private void BtnDeleteClipItem_Click(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement fe && fe.Tag is ClipboardItemModel item)
        {
            _clipService.Remove(item);
            RefreshClipboardUi();
        }
    }

    private void BtnClearClip_Click(object sender, RoutedEventArgs e)
    {
        _clipService.ClearUnpinned();
        RefreshClipboardUi();
    }

    // MARK: - AdBlock & DNS Handlers

    private void RefreshAdBlockUi()
    {
        var (enabled, count) = _adBlock.ReadActiveState();
        BtnToggleAdBlock.Content = enabled ? "Đang Bật ✓ (Tắt)" : "Bật Chặn QC";
        BtnToggleAdBlock.Style = (Style)FindResource(enabled ? "PrimaryBtn" : "SecondaryBtn");
        TxtAdBlockCount.Text = enabled
            ? $"Đang chặn {count:N0} tên miền quảng cáo trên toàn hệ thống Windows"
            : "Hiện đang tắt • Bấm 'Bật Chặn QC' để chặn quảng cáo mọi trình duyệt";
        ListWhitelist.ItemsSource = null;
        ListWhitelist.ItemsSource = _adBlock.Whitelist;
    }

    private async void BtnToggleAdBlock_Click(object sender, RoutedEventArgs e)
    {
        BtnToggleAdBlock.IsEnabled = false;
        var (enabled, _) = _adBlock.ReadActiveState();
        if (enabled)
        {
            TxtAdBlockStatus.Text = "Đang gỡ bộ lọc khỏi tệp hosts...";
            var res = await _adBlock.ClearAsync();
            TxtAdBlockStatus.Text = res.Message;
        }
        else
        {
            var lvl = (WinAdBlockLevel)Math.Clamp(CmbAdBlockLevel.SelectedIndex, 0, 2);
            TxtAdBlockStatus.Text = "Đang tải & áp dụng bộ lọc quảng cáo (xác nhận UAC nếu được hỏi)...";
            var res = await _adBlock.ApplyAsync(lvl, forceDownload: false);
            TxtAdBlockStatus.Text = res.Message;
        }
        BtnToggleAdBlock.IsEnabled = true;
        RefreshAdBlockUi();
    }

    private async void BtnUpdateAdBlock_Click(object sender, RoutedEventArgs e)
    {
        var lvl = (WinAdBlockLevel)Math.Clamp(CmbAdBlockLevel.SelectedIndex, 0, 2);
        TxtAdBlockStatus.Text = "Đang tải danh sách bộ lọc mới nhất từ máy chủ...";
        var res = await _adBlock.ApplyAsync(lvl, forceDownload: true);
        TxtAdBlockStatus.Text = res.Message;
        RefreshAdBlockUi();
    }

    private void BtnFlushDns_Click(object sender, RoutedEventArgs e)
    {
        WindowsAdBlockService.FlushDns();
        TxtAdBlockStatus.Text = "Đã xả sạch bộ nhớ đệm DNS Windows (ipconfig /flushdns)!";
    }

    private async void BtnSetDns_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && int.TryParse(btn.Tag?.ToString(), out int m))
        {
            var res = await _adBlock.ApplyDnsAsync((WinDnsMode)m);
            TxtAdBlockStatus.Text = res.Message;
        }
    }

    private async void BtnAddWhitelist_Click(object sender, RoutedEventArgs e)
    {
        _adBlock.AddWhitelist(TxtWhitelistDomain.Text);
        TxtWhitelistDomain.Clear();
        RefreshAdBlockUi();
        if (_adBlock.ReadActiveState().Enabled)
        {
            var lvl = (WinAdBlockLevel)Math.Clamp(CmbAdBlockLevel.SelectedIndex, 0, 2);
            var res = await _adBlock.ApplyAsync(lvl);
            TxtAdBlockStatus.Text = res.Message;
        }
    }

    private async void BtnRemoveWhitelist_Click(object sender, RoutedEventArgs e)
    {
        if (ListWhitelist.SelectedItem is string domain)
        {
            _adBlock.RemoveWhitelist(domain);
            RefreshAdBlockUi();
            if (_adBlock.ReadActiveState().Enabled)
            {
                var lvl = (WinAdBlockLevel)Math.Clamp(CmbAdBlockLevel.SelectedIndex, 0, 2);
                var res = await _adBlock.ApplyAsync(lvl);
                TxtAdBlockStatus.Text = res.Message;
            }
        }
    }

    // MARK: - Studio Handlers

    private async void BtnOcr_Click(object sender, RoutedEventArgs e)
    {
        bool wasVisible = IsVisible;
        if (wasVisible) Hide();
        await Task.Delay(180);
        string text = await StudioToolsService.CaptureAndOcrScreenRegionAsync();
        ShowFromTray();
        SwitchTab(3);
        TxtStudioOutput.Text = string.IsNullOrEmpty(text)
            ? "Không nhận diện được chữ hoặc đã huỷ chọn vùng."
            : $"[Đã tự động Copy vào Clipboard]\n\n{text}";
    }

    private async void BtnColorPick_Click(object sender, RoutedEventArgs e)
    {
        bool wasVisible = IsVisible;
        if (wasVisible) Hide();
        await Task.Delay(180);
        string? hex = StudioToolsService.PickScreenHexColor();
        ShowFromTray();
        SwitchTab(3);
        if (!string.IsNullOrEmpty(hex))
            TxtStudioOutput.Text = $"🎨 Đã chấm mã màu: {hex} (Đã tự động Copy vào Clipboard!)";
    }

    private void BtnCompressImg_Click(object sender, RoutedEventArgs e)
    {
        string msg = StudioToolsService.CompressOrConvertImages(convertOnlyToJpg: false);
        if (!string.IsNullOrEmpty(msg)) TxtStudioOutput.Text = msg;
    }

    private void BtnConvertJpg_Click(object sender, RoutedEventArgs e)
    {
        string msg = StudioToolsService.CompressOrConvertImages(convertOnlyToJpg: true);
        if (!string.IsNullOrEmpty(msg)) TxtStudioOutput.Text = msg;
    }

    private void BtnCleanTemp_Click(object sender, RoutedEventArgs e)
    {
        TxtStudioOutput.Text = StudioToolsService.CleanWindowsTempJunk();
    }

    // MARK: - System & Header Handlers

    private void RefreshSystemMetricsUi()
    {
        if (!IsVisible) return;
        var s = _sysMon.Sample();
        TxtCpuVal.Text = $"{s.CpuPercent:F0}%";
        TxtRamVal.Text = $"{s.RamUsedGb:F1} / {s.RamTotalGb:F0} GB ({s.RamPercent:F0}%)";
        TxtNetVal.Text = $"↓ {s.NetDownFormatted} • ↑ {s.NetUpFormatted}";
        TxtBatVal.Text = s.BatterySummary;
        ListDrives.ItemsSource = s.Drives;
    }

    private void ListDrives_MouseDoubleClick(object sender, System.Windows.Input.MouseButtonEventArgs e)
    {
        if (ListDrives.SelectedItem is DiskVolumeStatus d)
        {
            try { Process.Start(new ProcessStartInfo(d.RootPath) { UseShellExecute = true }); } catch { }
        }
    }

    private void ChkStartup_Changed(object sender, RoutedEventArgs e)
    {
        SystemMonitorService.SetLaunchAtStartup(ChkStartup.IsChecked == true);
    }

    private void BtnCaffeinate_Click(object sender, RoutedEventArgs e)
    {
        bool next = !_sysMon.IsCaffeinateActive;
        _sysMon.SetCaffeinate(next);
        BtnCaffeinate.Content = next ? "☕ Giữ sáng: Bật ✓" : "☕ Giữ sáng: Tắt";
        BtnCaffeinate.Style = (Style)FindResource(next ? "PrimaryBtn" : "SecondaryBtn");
    }

    private void BtnMinimizeTray_Click(object sender, RoutedEventArgs e) => Hide();

    private void BtnQuitApp_Click(object sender, RoutedEventArgs e) => ExitApplication();
}
