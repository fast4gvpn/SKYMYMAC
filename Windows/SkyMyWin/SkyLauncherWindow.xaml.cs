using System.Collections.Specialized;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using SkyMyWin.Services;

namespace SkyMyWin;

public partial class SkyLauncherWindow : Window
{
    private readonly SkyLauncherService _launcherSvc;
    private readonly ClipboardHistoryService _clipboardSvc;

    private LauncherMode _currentMode = LauncherMode.Apps;
    private CancellationTokenSource? _contentSearchCts;
    private System.Windows.Point _dragStartPoint;
    private bool _isDragging;
    private bool _suppressDeactivateHide;
    private bool _reduceEffects;
    private System.Windows.Media.Color _accentColor = System.Windows.Media.Color.FromRgb(10, 132, 255);
    private System.Windows.Media.Color _secondaryColor = System.Windows.Media.Color.FromRgb(56, 189, 248);

    public SkyLauncherWindow(SkyLauncherService launcherSvc, ClipboardHistoryService clipboardSvc)
    {
        InitializeComponent();
        _launcherSvc = launcherSvc;
        _clipboardSvc = clipboardSvc;
        _launcherSvc.IndexUpdated += OnIndexUpdated;
        Closed += (_, _) => _launcherSvc.IndexUpdated -= OnIndexUpdated;
        UpdateModePillStyles();
    }

    private void OnIndexUpdated()
    {
        try
        {
            Dispatcher.BeginInvoke(() =>
            {
                if (IsVisible) RefreshResults();
            });
        }
        catch { }
    }

    public void ApplyTheme(System.Windows.Media.Color accent, System.Windows.Media.Color secondary, bool reduceEffects)
    {
        _accentColor = accent;
        _secondaryColor = secondary;
        _reduceEffects = reduceEffects;

        RimStop1.Color = System.Windows.Media.Color.FromArgb(185, accent.R, accent.G, accent.B);
        RimStop2.Color = System.Windows.Media.Color.FromArgb(145, secondary.R, secondary.G, secondary.B);
        RimStop3.Color = System.Windows.Media.Color.FromArgb(115, accent.R, accent.G, accent.B);
        ShellGlow.Color = accent;
        ShellGlow.Opacity = reduceEffects ? 0.0 : 0.42;
        ShellGlow.BlurRadius = reduceEffects ? 0 : 26;
        TxtSearch.CaretBrush = new SolidColorBrush(secondary);
        UpdateModePillStyles();
    }

    public void ToggleLauncher()
    {
        if (IsVisible)
            HideLauncher();
        else
            ShowLauncher();
    }

    public void ShowLauncher()
    {
        PositionOnActiveScreen();
        if (!IsVisible) Show();
        WindowState = WindowState.Normal;
        Activate();
        Focus();

        TxtSearch.Focus();
        TxtSearch.SelectAll();
        RefreshResults();
        AnimateOpen();
    }

    public void HideLauncher()
    {
        CancelPendingContentSearch();
        if (!IsVisible) return;
        Hide();
    }

    private void PositionOnActiveScreen()
    {
        try
        {
            var cursor = System.Windows.Forms.Cursor.Position;
            var screen = System.Windows.Forms.Screen.FromPoint(cursor);
            var work = screen.WorkingArea;

            double dpiX = 1.0, dpiY = 1.0;
            var source = PresentationSource.FromVisual(this);
            if (source?.CompositionTarget != null)
            {
                dpiX = source.CompositionTarget.TransformToDevice.M11;
                dpiY = source.CompositionTarget.TransformToDevice.M22;
            }
            if (dpiX <= 0) dpiX = 1.0;
            if (dpiY <= 0) dpiY = 1.0;

            double workLeft = work.Left / dpiX;
            double workTop = work.Top / dpiY;
            double workWidth = work.Width / dpiX;
            double workHeight = work.Height / dpiY;

            Left = workLeft + Math.Max(0, (workWidth - Width) / 2.0);
            Top = workTop + Math.Max(28, workHeight * 0.16);
        }
        catch
        {
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
        }
    }

    private void AnimateOpen()
    {
        if (_reduceEffects)
        {
            RootHost.Opacity = 1.0;
            RootSlide.Y = 0;
            return;
        }
        RootHost.Opacity = 0;
        RootSlide.Y = -12;
        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
        RootHost.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(145)) { EasingFunction = ease });
        RootSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(-12, 0, TimeSpan.FromMilliseconds(165)) { EasingFunction = ease });
    }

    private void Window_Deactivated(object? sender, EventArgs e)
    {
        if (_suppressDeactivateHide || _isDragging) return;
        HideLauncher();
    }

    // MARK: - Search & Mode Handling

    private void TxtSearch_TextChanged(object sender, TextChangedEventArgs e)
    {
        TxtPlaceholder.Visibility = string.IsNullOrEmpty(TxtSearch.Text) ? Visibility.Visible : Visibility.Collapsed;
        RefreshResults();
    }

    private void RefreshResults()
    {
        CancelPendingContentSearch();
        string query = TxtSearch.Text ?? "";

        if (SkyLauncherService.IsContentSearchQuery(query))
        {
            StartContentSearch(query);
            return;
        }

        var sw = Stopwatch.StartNew();
        var items = _launcherSvc.Search(query, _currentMode, _clipboardSvc, maxResults: 32);
        sw.Stop();

        BindResults(items);

        string idxInfo = _launcherSvc.IsIndexing
            ? "Đang quét..."
            : $"{_launcherSvc.TotalIndexedCount:N0} mục";
        TxtMetaBadge.Text = string.IsNullOrWhiteSpace(query)
            ? idxInfo
            : $"{items.Count} kết quả • {sw.Elapsed.TotalMilliseconds:F1} ms";
    }

    private void StartContentSearch(string query)
    {
        var cts = new CancellationTokenSource();
        _contentSearchCts = cts;
        var token = cts.Token;

        TxtMetaBadge.Text = "Đang tìm nội dung...";
        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(180, token);
                var sw = Stopwatch.StartNew();
                var matches = await _launcherSvc.SearchFileContentsAsync(query, token);
                sw.Stop();
                if (token.IsCancellationRequested) return;

                Dispatcher.Invoke(() =>
                {
                    if (token.IsCancellationRequested) return;
                    BindResults(matches);
                    TxtMetaBadge.Text = $"{matches.Count} khớp nội dung • {sw.ElapsedMilliseconds} ms";
                });
            }
            catch (OperationCanceledException) { }
            catch { }
        }, token);
    }

    private void CancelPendingContentSearch()
    {
        try
        {
            _contentSearchCts?.Cancel();
            _contentSearchCts?.Dispose();
        }
        catch { }
        _contentSearchCts = null;
    }

    private void BindResults(List<LauncherResultItem> items)
    {
        ListResults.ItemsSource = items;
        if (items.Count > 0)
        {
            ListResults.SelectedIndex = 0;
            ListResults.ScrollIntoView(items[0]);
            TxtEmptyHint.Visibility = Visibility.Collapsed;
        }
        else
        {
            TxtEmptyHint.Visibility = Visibility.Visible;
        }
    }

    private void SetMode(LauncherMode mode)
    {
        _currentMode = mode;
        UpdateModePillStyles();
        RefreshResults();
        TxtSearch.Focus();
    }

    private void UpdateModePillStyles()
    {
        var activeBg = new SolidColorBrush(System.Windows.Media.Color.FromArgb(88, _accentColor.R, _accentColor.G, _accentColor.B));
        var activeBorder = new SolidColorBrush(System.Windows.Media.Color.FromArgb(160, _secondaryColor.R, _secondaryColor.G, _secondaryColor.B));
        var inactiveBg = new SolidColorBrush(System.Windows.Media.Color.FromArgb(20, 255, 255, 255));
        var inactiveBorder = new SolidColorBrush(System.Windows.Media.Color.FromArgb(30, 255, 255, 255));
        var activeFg = System.Windows.Media.Brushes.White;
        var inactiveFg = new SolidColorBrush(System.Windows.Media.Color.FromRgb(180, 192, 208));

        System.Windows.Controls.Button[] btns = { BtnModeApps, BtnModeRecent, BtnModeActions, BtnModeClip };
        for (int i = 0; i < btns.Length; i++)
        {
            bool active = (int)_currentMode == i;
            btns[i].Background = active ? activeBg : inactiveBg;
            btns[i].BorderBrush = active ? activeBorder : inactiveBorder;
            btns[i].Foreground = active ? activeFg : inactiveFg;
        }
    }

    private void BtnMode_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && int.TryParse(btn.Tag?.ToString(), out int m))
            SetMode((LauncherMode)Math.Clamp(m, 0, 3));
    }

    private async void BtnReindex_Click(object sender, RoutedEventArgs e)
    {
        TxtMetaBadge.Text = "Đang quét lại...";
        await _launcherSvc.RebuildIndexAsync();
        RefreshResults();
    }

    // MARK: - Keyboard Navigation & Shortcuts

    private void Window_PreviewKeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        bool ctrl = (Keyboard.Modifiers & ModifierKeys.Control) != 0;
        bool shift = (Keyboard.Modifiers & ModifierKeys.Shift) != 0;

        // Quick mode switching: Ctrl+1..4
        if (ctrl && !shift)
        {
            if (e.Key == Key.D1) { SetMode(LauncherMode.Apps); e.Handled = true; return; }
            if (e.Key == Key.D2) { SetMode(LauncherMode.RecentFiles); e.Handled = true; return; }
            if (e.Key == Key.D3) { SetMode(LauncherMode.Actions); e.Handled = true; return; }
            if (e.Key == Key.D4) { SetMode(LauncherMode.Clipboard); e.Handled = true; return; }
        }

        if (e.Key == Key.Escape)
        {
            if (!string.IsNullOrEmpty(TxtSearch.Text))
            {
                TxtSearch.Clear();
                TxtSearch.Focus();
            }
            else
            {
                HideLauncher();
            }
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Down)
        {
            MoveSelection(1);
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Up)
        {
            MoveSelection(-1);
            e.Handled = true;
            return;
        }

        if (e.Key == Key.PageDown)
        {
            MoveSelection(6);
            e.Handled = true;
            return;
        }

        if (e.Key == Key.PageUp)
        {
            MoveSelection(-6);
            e.Handled = true;
            return;
        }

        if (e.Key == Key.Enter)
        {
            if (ListResults.SelectedItem is LauncherResultItem item)
            {
                if (ctrl && shift)
                {
                    if (item.CanRunAsAdmin)
                    {
                        HideLauncher();
                        SkyLauncherService.RunAsAdmin(item);
                    }
                }
                else if (ctrl)
                {
                    if (item.CanRevealInExplorer)
                    {
                        HideLauncher();
                        SkyLauncherService.RevealInExplorer(item);
                    }
                }
                else
                {
                    ExecuteSelected(item);
                }
                e.Handled = true;
            }
            return;
        }

        // Ctrl+Shift+C -> Copy full path
        if (ctrl && shift && e.Key == Key.C)
        {
            if (ListResults.SelectedItem is LauncherResultItem item)
            {
                _launcherSvc.CopyPathToClipboard(item);
                HideLauncher();
                e.Handled = true;
            }
            return;
        }

        // Ctrl+C -> Copy selected item when search box has no text selection
        if (ctrl && !shift && e.Key == Key.C)
        {
            if (TxtSearch.SelectionLength == 0 && ListResults.SelectedItem is LauncherResultItem item)
            {
                _launcherSvc.CopyItemToClipboard(item, _clipboardSvc);
                HideLauncher();
                e.Handled = true;
            }
        }
    }

    private void MoveSelection(int delta)
    {
        int count = ListResults.Items.Count;
        if (count == 0) return;
        int next = ListResults.SelectedIndex + delta;
        if (next < 0) next = count - 1;
        else if (next >= count) next = 0;
        ListResults.SelectedIndex = next;
        ListResults.ScrollIntoView(ListResults.SelectedItem);
    }

    private void ExecuteSelected(LauncherResultItem item)
    {
        string query = TxtSearch.Text ?? "";
        // If it's a dangerous action, suppress Deactivated while MessageBox is open
        if (item.IsDangerous)
        {
            _suppressDeactivateHide = true;
            bool ran = _launcherSvc.ExecuteItem(item, query, _clipboardSvc);
            _suppressDeactivateHide = false;
            if (ran) HideLauncher();
            return;
        }

        HideLauncher();
        _launcherSvc.ExecuteItem(item, query, _clipboardSvc);
    }

    // MARK: - Mouse Double-Click, Context Menu & Drag-Out File Support

    private void ListResults_MouseDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (ListResults.SelectedItem is LauncherResultItem item)
            ExecuteSelected(item);
    }

    private void ListResults_PreviewMouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        _dragStartPoint = e.GetPosition(null);
    }

    private void ListResults_PreviewMouseMove(object sender, System.Windows.Input.MouseEventArgs e)
    {
        if (e.LeftButton != MouseButtonState.Pressed || _isDragging) return;
        var pos = e.GetPosition(null);
        var diff = _dragStartPoint - pos;
        if (Math.Abs(diff.X) < SystemParameters.MinimumHorizontalDragDistance &&
            Math.Abs(diff.Y) < SystemParameters.MinimumVerticalDragDistance)
            return;

        if (ListResults.SelectedItem is not LauncherResultItem item || !item.CanDragFile)
            return;

        _isDragging = true;
        try
        {
            var data = new System.Windows.DataObject();
            var list = new StringCollection { item.PathOrTarget };
            data.SetFileDropList(list);

            // Fade launcher nearly invisible so the user can clearly see the target app underneath
            Opacity = 0.02;
            System.Windows.DragDrop.DoDragDrop(ListResults, data, System.Windows.DragDropEffects.Copy | System.Windows.DragDropEffects.Move);
        }
        catch { }
        finally
        {
            Opacity = 1.0;
            _isDragging = false;
            HideLauncher();
        }
    }

    private void ListResults_ContextMenuOpening(object sender, ContextMenuEventArgs e)
    {
        if (ListResults.SelectedItem is not LauncherResultItem item)
        {
            e.Handled = true;
            return;
        }
        MenuReveal.IsEnabled = item.CanRevealInExplorer;
        MenuRunAdmin.IsEnabled = item.CanRunAsAdmin;
    }

    private void MenuOpen_Click(object sender, RoutedEventArgs e)
    {
        if (ListResults.SelectedItem is LauncherResultItem item) ExecuteSelected(item);
    }

    private void MenuReveal_Click(object sender, RoutedEventArgs e)
    {
        if (ListResults.SelectedItem is LauncherResultItem item)
        {
            HideLauncher();
            SkyLauncherService.RevealInExplorer(item);
        }
    }

    private void MenuRunAdmin_Click(object sender, RoutedEventArgs e)
    {
        if (ListResults.SelectedItem is LauncherResultItem item)
        {
            HideLauncher();
            SkyLauncherService.RunAsAdmin(item);
        }
    }

    private void MenuCopyItem_Click(object sender, RoutedEventArgs e)
    {
        if (ListResults.SelectedItem is LauncherResultItem item)
        {
            _launcherSvc.CopyItemToClipboard(item, _clipboardSvc);
            HideLauncher();
        }
    }

    private void MenuCopyPath_Click(object sender, RoutedEventArgs e)
    {
        if (ListResults.SelectedItem is LauncherResultItem item)
        {
            _launcherSvc.CopyPathToClipboard(item);
            HideLauncher();
        }
    }
}
