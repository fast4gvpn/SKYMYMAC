using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using SkyMyWin.Services;

namespace SkyMyWin;

public sealed class ClipHudRowViewModel
{
    public ClipboardItemModel Model { get; init; } = null!;
    public string IndexOrGlyph { get; init; } = "";
    public string Title { get; init; } = "";
    public string Meta { get; init; } = "";
    public string PinMark { get; init; } = "";
    public System.Windows.Media.Brush BadgeBg { get; init; } = System.Windows.Media.Brushes.Transparent;
    public System.Windows.Media.Brush BadgeFg { get; init; } = System.Windows.Media.Brushes.White;
    public System.Windows.Media.Brush PinBtnFg { get; init; } = System.Windows.Media.Brushes.Gray;
}

public partial class ClipboardHudWindow : Window
{
    private readonly ClipboardHistoryService _clipboardSvc;
    private ClipboardFilterTab _activeTab = ClipboardFilterTab.All;
    private IntPtr _previousForegroundHwnd = IntPtr.Zero;
    private bool _reduceEffects;
    private bool _isPasting;
    private System.Windows.Media.Color _accentColor = System.Windows.Media.Color.FromRgb(10, 132, 255);
    private List<ClipHudRowViewModel> _currentRows = new();

    public event Action<string>? StatusBannerRequested;

    public ClipboardHudWindow(ClipboardHistoryService clipboardSvc)
    {
        InitializeComponent();
        _clipboardSvc = clipboardSvc;
        _clipboardSvc.Items.CollectionChanged += (_, _) =>
        {
            if (IsVisible) Dispatcher.BeginInvoke(RefreshList);
        };
        UpdateTabPillStyles();
    }

    public void ApplyTheme(System.Windows.Media.Color accent, bool reduceEffects)
    {
        _accentColor = accent;
        _reduceEffects = reduceEffects;
        ShellGlow.Color = accent;
        ShellGlow.Opacity = reduceEffects ? 0 : 0.42;
        BtnPasteSelected.Background = new SolidColorBrush(System.Windows.Media.Color.FromArgb(215, accent.R, accent.G, accent.B));
        UpdateTabPillStyles();
    }

    public void ShowOverlayNearCursor()
    {
        _previousForegroundHwnd = WindowsGlassBackdrop.CaptureForegroundWindow();
        _isPasting = false;

        PositionNearCursor();
        TxtHudSearch.Clear();
        _activeTab = ClipboardFilterTab.All;
        UpdateTabPillStyles();
        RefreshList();

        Show();
        Activate();
        TxtHudSearch.Focus();
        PlayEntranceAnimation();
    }

    public void ToggleOverlay()
    {
        if (IsVisible) Hide();
        else ShowOverlayNearCursor();
    }

    private void PositionNearCursor()
    {
        try
        {
            var pt = System.Windows.Forms.Control.MousePosition;
            var screen = System.Windows.Forms.Screen.FromPoint(pt);
            var area = screen.WorkingArea;
            double dpi = PresentationSource.FromVisual(this)?.CompositionTarget?.TransformFromDevice.M11 ?? 1.0;

            double minX = area.Left * dpi + 8;
            double minY = area.Top * dpi + 8;
            double maxX = area.Right * dpi - Width - 8;
            double maxY = area.Bottom * dpi - Height - 8;

            double desiredX = pt.X * dpi - Width * 0.42;
            double desiredY = pt.Y * dpi - 64;

            Left = Math.Clamp(desiredX, minX, Math.Max(minX, maxX));
            Top = Math.Clamp(desiredY, minY, Math.Max(minY, maxY));
        }
        catch
        {
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
        }
    }

    private void PlayEntranceAnimation()
    {
        if (_reduceEffects)
        {
            RootHost.Opacity = 1;
            RootSlide.Y = 0;
            RootScale.ScaleX = 1;
            RootScale.ScaleY = 1;
            return;
        }

        RootHost.Opacity = 0;
        RootSlide.Y = -12;
        RootScale.ScaleX = 0.94;
        RootScale.ScaleY = 0.94;

        var cubic = new CubicEase { EasingMode = EasingMode.EaseOut };
        var spring = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.18 };
        RootHost.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(180)) { EasingFunction = cubic });
        RootSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(-12, 0, TimeSpan.FromMilliseconds(220)) { EasingFunction = cubic });
        RootScale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(0.94, 1.0, TimeSpan.FromMilliseconds(230)) { EasingFunction = spring });
        RootScale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(0.94, 1.0, TimeSpan.FromMilliseconds(230)) { EasingFunction = spring });
    }

    private void RefreshList()
    {
        string q = TxtHudSearch.Text ?? "";
        TxtSearchHint.Visibility = string.IsNullOrEmpty(q) ? Visibility.Visible : Visibility.Collapsed;
        BtnClearSearch.Visibility = string.IsNullOrEmpty(q) ? Visibility.Collapsed : Visibility.Visible;

        var filtered = _clipboardSvc.Filter(q, _activeTab).Take(80).ToList();
        TxtCountSummary.Text = $"{filtered.Count} mục";

        _currentRows = new List<ClipHudRowViewModel>(filtered.Count);
        for (int i = 0; i < filtered.Count; i++)
        {
            var item = filtered[i];
            System.Windows.Media.Brush badgeBg;
            System.Windows.Media.Brush badgeFg = System.Windows.Media.Brushes.White;
            string badgeText = i < 9 ? (i + 1).ToString() : item.KindGlyph;

            if (item.IsColorHex && TryParseColor(item.Text.Trim(), out var parsedColor))
            {
                badgeBg = new SolidColorBrush(parsedColor);
                badgeText = "";
            }
            else if (item.IsPinned)
            {
                badgeBg = new SolidColorBrush(System.Windows.Media.Color.FromArgb(65, 251, 191, 36));
                badgeFg = new SolidColorBrush(System.Windows.Media.Color.FromRgb(253, 224, 71));
            }
            else if (i < 9)
            {
                badgeBg = new SolidColorBrush(System.Windows.Media.Color.FromArgb(60, _accentColor.R, _accentColor.G, _accentColor.B));
                badgeFg = new SolidColorBrush(System.Windows.Media.Color.FromRgb(186, 230, 253));
            }
            else
            {
                badgeBg = new SolidColorBrush(System.Windows.Media.Color.FromArgb(30, 255, 255, 255));
            }

            _currentRows.Add(new ClipHudRowViewModel
            {
                Model = item,
                IndexOrGlyph = badgeText,
                Title = item.PreviewTitle,
                Meta = $"{item.KindLabel} • {item.MetaLabel}",
                PinMark = item.IsPinned ? "📌 Đã ghim •" : "",
                BadgeBg = badgeBg,
                BadgeFg = badgeFg,
                PinBtnFg = item.IsPinned
                    ? new SolidColorBrush(System.Windows.Media.Color.FromRgb(251, 191, 36))
                    : new SolidColorBrush(System.Windows.Media.Color.FromRgb(148, 163, 184))
            });
        }

        ListHudItems.ItemsSource = _currentRows;
        EmptyStateBox.Visibility = _currentRows.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        if (_currentRows.Count > 0)
        {
            ListHudItems.SelectedIndex = 0;
        }
        else
        {
            UpdatePreview(null);
        }
    }

    private void UpdatePreview(ClipboardItemModel? item)
    {
        if (item == null)
        {
            TxtPreviewKind.Text = "Trống";
            TxtPreviewMeta.Text = "Chưa có mục nào được chọn";
            TxtPreviewBody.Text = "";
            PreviewTextScroll.Visibility = Visibility.Visible;
            PreviewColorCard.Visibility = Visibility.Collapsed;
            ImgPreview.Visibility = Visibility.Collapsed;
            return;
        }

        TxtPreviewKind.Text = $"{item.KindGlyph} {item.KindLabel}";
        TxtPreviewMeta.Text = item.MetaLabel;
        BtnPreviewPin.Content = item.IsPinned ? "📌 Bỏ ghim (Alt+P)" : "📌 Ghim (Alt+P)";

        if (item.IsImage)
        {
            PreviewTextScroll.Visibility = Visibility.Collapsed;
            PreviewColorCard.Visibility = Visibility.Collapsed;
            ImgPreview.Visibility = Visibility.Visible;
            ImgPreview.Source = item.CreatePreviewBitmap(360);
        }
        else if (item.IsColorHex && TryParseColor(item.Text.Trim(), out var col))
        {
            PreviewTextScroll.Visibility = Visibility.Collapsed;
            ImgPreview.Visibility = Visibility.Collapsed;
            PreviewColorCard.Visibility = Visibility.Visible;
            PreviewColorCard.Background = new SolidColorBrush(col);
            TxtPreviewColorHex.Text = $"{item.Text.Trim().ToUpperInvariant()}  •  RGB({col.R},{col.G},{col.B})";
        }
        else
        {
            ImgPreview.Visibility = Visibility.Collapsed;
            PreviewColorCard.Visibility = Visibility.Collapsed;
            PreviewTextScroll.Visibility = Visibility.Visible;
            TxtPreviewBody.Text = item.Text.Length > 4000 ? item.Text[..4000] + "\n…" : item.Text;
        }
    }

    private async Task PasteItemAsync(ClipboardItemModel item, bool plainTextOnly = false)
    {
        if (_isPasting) return;
        _isPasting = true;
        _clipboardSvc.CopyToSystemClipboard(item, plainTextOnly);
        Hide();
        await WindowsGlassBackdrop.RestoreFocusAndPasteAsync(_previousForegroundHwnd);
        StatusBannerRequested?.Invoke(plainTextOnly ? "📄 Đã dán văn bản thuần" : "📋 Đã dán từ lịch sử Copy");
        _isPasting = false;
    }

    private void UpdateTabPillStyles()
    {
        System.Windows.Controls.Button[] pills =
        {
            TabClipAll, TabClipText, TabClipLink, TabClipColor, TabClipImage, TabClipPinned
        };
        var activeBg = new SolidColorBrush(System.Windows.Media.Color.FromArgb(190, _accentColor.R, _accentColor.G, _accentColor.B));
        var activeBorder = new SolidColorBrush(System.Windows.Media.Color.FromArgb(200, 255, 255, 255));
        var idleBg = new SolidColorBrush(System.Windows.Media.Color.FromArgb(20, 255, 255, 255));
        var idleBorder = new SolidColorBrush(System.Windows.Media.Color.FromArgb(32, 255, 255, 255));
        var idleFg = new SolidColorBrush(System.Windows.Media.Color.FromRgb(180, 192, 208));

        for (int i = 0; i < pills.Length; i++)
        {
            bool sel = (int)_activeTab == i;
            pills[i].Background = sel ? activeBg : idleBg;
            pills[i].BorderBrush = sel ? activeBorder : idleBorder;
            pills[i].Foreground = sel ? System.Windows.Media.Brushes.White : idleFg;
        }
    }

    private static bool TryParseColor(string hex, out System.Windows.Media.Color color)
    {
        try
        {
            color = (System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString(hex);
            return true;
        }
        catch
        {
            color = Colors.Transparent;
            return false;
        }
    }

    private void Window_MouseMove(object sender, System.Windows.Input.MouseEventArgs e)
    {
        if (_reduceEffects) return;
        var pos = e.GetPosition(OuterShell);
        double w = Math.Max(1.0, OuterShell.ActualWidth);
        double h = Math.Max(1.0, OuterShell.ActualHeight);
        double nx = Math.Clamp(pos.X / w, 0.04, 0.96);
        double ny = Math.Clamp(pos.Y / h, 0.04, 0.96);
        var pt = new System.Windows.Point(nx, ny);
        HudCausticBrush.Center = pt;
        HudCausticBrush.GradientOrigin = pt;
        HudRimRotate.Angle = Math.Atan2(ny - 0.5, nx - 0.5) * 180.0 / Math.PI;
    }

    private void Header_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.LeftButton == MouseButtonState.Pressed && e.OriginalSource is not System.Windows.Controls.TextBox)
        {
            try { DragMove(); } catch { }
        }
    }

    private void Window_Deactivated(object? sender, EventArgs e)
    {
        if (!_isPasting && IsVisible) Hide();
    }

    private void Window_PreviewKeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key == Key.Escape)
        {
            Hide();
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Tab)
        {
            int next = ((int)_activeTab + (Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) ? 5 : 1)) % 6;
            _activeTab = (ClipboardFilterTab)next;
            UpdateTabPillStyles();
            RefreshList();
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Down && _currentRows.Count > 0)
        {
            int next = Math.Min(_currentRows.Count - 1, ListHudItems.SelectedIndex + 1);
            ListHudItems.SelectedIndex = next;
            ListHudItems.ScrollIntoView(ListHudItems.SelectedItem);
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Up && _currentRows.Count > 0)
        {
            int prev = Math.Max(0, ListHudItems.SelectedIndex - 1);
            ListHudItems.SelectedIndex = prev;
            ListHudItems.ScrollIntoView(ListHudItems.SelectedItem);
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Enter && ListHudItems.SelectedItem is ClipHudRowViewModel selRow)
        {
            _ = PasteItemAsync(selRow.Model, Keyboard.Modifiers.HasFlag(ModifierKeys.Shift));
            e.Handled = true;
            return;
        }

        if (Keyboard.Modifiers.HasFlag(ModifierKeys.Alt) && e.SystemKey == Key.P &&
            ListHudItems.SelectedItem is ClipHudRowViewModel pinRow)
        {
            _clipboardSvc.TogglePin(pinRow.Model);
            RefreshList();
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Delete && !TxtHudSearch.IsFocused &&
            ListHudItems.SelectedItem is ClipHudRowViewModel delRow)
        {
            _clipboardSvc.Remove(delRow.Model);
            RefreshList();
            e.Handled = true;
            return;
        }

        // Quick 1-9 paste when search box is empty or Alt+1..9
        if (string.IsNullOrEmpty(TxtHudSearch.Text) || Keyboard.Modifiers.HasFlag(ModifierKeys.Alt))
        {
            Key k = e.Key == Key.System ? e.SystemKey : e.Key;
            if (k >= Key.D1 && k <= Key.D9)
            {
                int idx = k - Key.D1;
                if (idx >= 0 && idx < _currentRows.Count)
                {
                    _ = PasteItemAsync(_currentRows[idx].Model);
                    e.Handled = true;
                }
            }
        }
    }

    private void TxtHudSearch_TextChanged(object sender, TextChangedEventArgs e) => RefreshList();
    private void BtnClearSearch_Click(object sender, RoutedEventArgs e) => TxtHudSearch.Clear();
    private void BtnClose_Click(object sender, RoutedEventArgs e) => Hide();

    private void FilterTab_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button b && int.TryParse(b.Tag?.ToString(), out int raw) &&
            Enum.IsDefined(typeof(ClipboardFilterTab), raw))
        {
            _activeTab = (ClipboardFilterTab)raw;
            UpdateTabPillStyles();
            RefreshList();
        }
    }

    private void ListHudItems_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ListHudItems.SelectedItem is ClipHudRowViewModel row)
            UpdatePreview(row.Model);
        else
            UpdatePreview(null);
    }

    private void ListHudItems_MouseDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (ListHudItems.SelectedItem is ClipHudRowViewModel row)
            _ = PasteItemAsync(row.Model);
    }

    private void BtnPasteSelected_Click(object sender, RoutedEventArgs e)
    {
        if (ListHudItems.SelectedItem is ClipHudRowViewModel row)
            _ = PasteItemAsync(row.Model, false);
    }

    private void BtnPastePlain_Click(object sender, RoutedEventArgs e)
    {
        if (ListHudItems.SelectedItem is ClipHudRowViewModel row)
            _ = PasteItemAsync(row.Model, true);
    }

    private void BtnPreviewPin_Click(object sender, RoutedEventArgs e)
    {
        if (ListHudItems.SelectedItem is ClipHudRowViewModel row)
        {
            _clipboardSvc.TogglePin(row.Model);
            RefreshList();
        }
    }

    private void BtnRowPin_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button b && b.Tag is ClipboardItemModel item)
        {
            _clipboardSvc.TogglePin(item);
            RefreshList();
        }
    }

    private void BtnRowDelete_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button b && b.Tag is ClipboardItemModel item)
        {
            _clipboardSvc.Remove(item);
            RefreshList();
        }
    }

    private void BtnClearUnpinned_Click(object sender, RoutedEventArgs e)
    {
        _clipboardSvc.ClearUnpinned();
        RefreshList();
    }
}
