using System.Collections.ObjectModel;
using System.IO;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using SkyMyWin.Services;

namespace SkyMyWin;

public sealed class WinIslandTodoItem
{
    public string Text { get; set; } = "";
    public bool IsDone { get; set; }
}

public sealed record WinIslandTheme(string Id, string Name, string AccentHex, string SecondaryHex, string BgHex, string GlowHex);

public partial class DynamicIslandWindow : Window
{
    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

    [DllImport("user32.dll")]
    private static extern int GetWindowTextLength(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    private const byte VK_MEDIA_NEXT_TRACK = 0xB0;
    private const byte VK_MEDIA_PREV_TRACK = 0xB1;
    private const byte VK_MEDIA_PLAY_PAUSE = 0xB3;
    private const uint KEYEVENTF_KEYUP = 0x0002;

    public static readonly WinIslandTheme[] Themes =
    {
        new("neonPulse", "Neon Pulse", "#0A84FF", "#7CD4FD", "#E8101319", "#0A84FF"),
        new("auroraWave", "Aurora Wave", "#32D583", "#38BDF8", "#E80B1A18", "#32D583"),
        new("cyberBass", "Cyber Bass", "#EC4899", "#8B5CF6", "#EA170E22", "#EC4899"),
        new("sunsetGlow", "Sunset Glow", "#F97316", "#FACC15", "#EA1E140E", "#F97316"),
        new("oceanDeep", "Ocean Deep", "#0EA5E9", "#2DD4BF", "#EB0B1722", "#0EA5E9"),
        new("sakuraNight", "Sakura Night", "#F472B6", "#FBCFE8", "#EA1D111A", "#F472B6"),
        new("starlight", "Starlight", "#A78BFA", "#E0E7FF", "#EB111324", "#A78BFA"),
        new("matrixGlow", "Matrix Glow", "#22C55E", "#86EFAC", "#EE09160D", "#22C55E"),
        new("fireBeat", "Fire Beat", "#EF4444", "#FB923C", "#EB1E0F0F", "#EF4444"),
        new("afterDark", "After Dark", "#6366F1", "#C084FC", "#F0090B16", "#6366F1"),
        new("liquidGlass", "Liquid Glass", "#38BDF8", "#E0F2FE", "#CC1B2432", "#38BDF8"),
        new("monochromePro", "Monochrome Pro", "#E4E7EC", "#98A2B3", "#EE14161A", "#98A2B3")
    };

    private static readonly HttpClient SharedHttp = new() { Timeout = TimeSpan.FromSeconds(4) };
    private static readonly string NotesStorePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "SkyMyMac", "island_notes.json");

    private readonly System.Windows.Threading.DispatcherTimer _animTimer;
    private readonly System.Windows.Threading.DispatcherTimer _pollTimer;
    private readonly System.Windows.Threading.DispatcherTimer _collapseTimer;
    private readonly System.Windows.Threading.DispatcherTimer _bannerTimer;

    private readonly ObservableCollection<WinIslandTodoItem> _todos = new();
    private string[] _droppedFiles = Array.Empty<string>();
    private int _themeIndex;
    private bool _isExpanded;
    private bool _isPinned;
    private bool _hasMedia;
    private string _currentTrackKey = "";
    private List<string> _lyricsLines = new();
    private int _lyricStep;
    private int _animTick;
    private int _countdownSeconds;
    private bool _isBreakPhase;
    private bool? _lastChargingState;

    public event Action? AnnotateRequested;
    public event Action? OcrRequested;

    public int ThemeIndex => _themeIndex;

    public DynamicIslandWindow()
    {
        InitializeComponent();
        ListTodos.ItemsSource = _todos;
        LoadNotesAndTodos();

        _animTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(180) };
        _animTimer.Tick += (_, _) => TickVisualizer();

        _pollTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _pollTimer.Tick += (_, _) => TickSecond();

        _collapseTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(420) };
        _collapseTimer.Tick += (_, _) =>
        {
            _collapseTimer.Stop();
            if (!_isPinned && _droppedFiles.Length == 0 && !IsMouseOver)
                SetExpanded(false);
        };

        _bannerTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(3.5) };
        _bannerTimer.Tick += (_, _) =>
        {
            _bannerTimer.Stop();
            BannerBar.Visibility = Visibility.Collapsed;
        };

        Loaded += (_, _) =>
        {
            PositionTopCenter();
            ApplyTheme(_themeIndex);
            _animTimer.Start();
            _pollTimer.Start();
        };

        Closing += (_, _) =>
        {
            _animTimer.Stop();
            _pollTimer.Stop();
            _collapseTimer.Stop();
            _bannerTimer.Stop();
        };
    }

    public void PositionTopCenter()
    {
        var screen = System.Windows.Forms.Screen.PrimaryScreen?.Bounds
            ?? new System.Drawing.Rectangle(0, 0, 1920, 1080);
        double dpiScale = PresentationSource.FromVisual(this)?.CompositionTarget?.TransformFromDevice.M11 ?? 1.0;
        double screenWidthDip = screen.Width * dpiScale;
        Left = (screenWidthDip - Width) / 2.0;
        Top = 4;
    }

    public void SetThemeIndex(int index)
    {
        _themeIndex = ((index % Themes.Length) + Themes.Length) % Themes.Length;
        ApplyTheme(_themeIndex);
    }

    public void UpdateSystemTelemetry(SystemSnapshot snap)
    {
        string batPart = snap.HasBattery ? $" • 🔋 {snap.BatteryPercent}%" : "";
        TxtExpandedStats.Text = $"CPU {snap.CpuPercent:F0}% • RAM {snap.RamPercent:F0}%{batPart}";

        if (snap.HasBattery)
        {
            if (_lastChargingState.HasValue && _lastChargingState.Value != snap.IsCharging)
            {
                ShowBanner(snap.IsCharging
                    ? $"⚡ Đã cắm sạc • Pin {snap.BatteryPercent}%"
                    : $"🔋 Đã rút sạc • Pin {snap.BatteryPercent}%");
            }
            _lastChargingState = snap.IsCharging;
        }
    }

    public void ShowBanner(string message)
    {
        TxtBanner.Text = message;
        BannerBar.Visibility = Visibility.Visible;
        _bannerTimer.Stop();
        _bannerTimer.Start();
    }

    private void ApplyTheme(int idx)
    {
        var t = Themes[idx];
        var accent = ParseBrush(t.AccentHex);
        var sec = ParseBrush(t.SecondaryHex);
        var bg = ParseBrush(t.BgHex);

        OuterShell.Background = bg;
        OuterShell.BorderBrush = new SolidColorBrush(System.Windows.Media.Color.FromArgb(145, accent.Color.R, accent.Color.G, accent.Color.B));
        ShellGlow.Color = accent.Color;
        BtnMediaPlayPause.Background = accent;
        BtnCycleTheme.Content = $"🎨 {t.Name}";

        EqL1.Background = accent; EqL2.Background = sec; EqL3.Background = accent; EqL4.Background = sec;
        EqR1.Background = sec; EqR2.Background = accent; EqR3.Background = sec; EqR4.Background = accent;
    }

    private static SolidColorBrush ParseBrush(string hex)
    {
        var c = (System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString(hex);
        return new SolidColorBrush(c);
    }

    private void SetExpanded(bool expand)
    {
        _isExpanded = expand;
        OuterShell.Width = expand ? 432 : 316;
        OuterShell.CornerRadius = new CornerRadius(expand ? 22 : 20);
        ExpandedPanel.Visibility = expand ? Visibility.Visible : Visibility.Collapsed;
    }

    private void Island_MouseEnter(object sender, System.Windows.Input.MouseEventArgs e)
    {
        _collapseTimer.Stop();
        SetExpanded(true);
    }

    private void Island_MouseLeave(object sender, System.Windows.Input.MouseEventArgs e)
    {
        if (!_isPinned && _droppedFiles.Length == 0)
        {
            _collapseTimer.Stop();
            _collapseTimer.Start();
        }
    }

    private void TickVisualizer()
    {
        _animTick++;
        double[] leftBars = new double[4];
        for (int i = 0; i < 4; i++)
        {
            if (_hasMedia)
            {
                double wave = Math.Sin(_animTick * 0.55 + i * 1.15) * 0.5 + 0.5;
                double drop = Math.Cos(_animTick * 0.28 + i * 0.7) * 0.35 + 0.65;
                leftBars[i] = 4 + (wave * drop) * 12;
            }
            else
            {
                leftBars[i] = 4 + (i % 2 == 0 ? 1.5 : 3.0);
            }
        }
        EqL1.Height = leftBars[0]; EqL2.Height = leftBars[1]; EqL3.Height = leftBars[2]; EqL4.Height = leftBars[3];
        EqR1.Height = leftBars[3]; EqR2.Height = leftBars[2]; EqR3.Height = leftBars[1]; EqR4.Height = leftBars[0];
    }

    private void TickSecond()
    {
        if (_countdownSeconds > 0)
        {
            _countdownSeconds--;
            string clock = $"{_countdownSeconds / 60:D2}:{_countdownSeconds % 60:D2}";
            TxtCompactRight.Text = (_isBreakPhase ? "☕ " : "⏱ ") + clock;
            BtnResetTimer.Visibility = Visibility.Visible;
            if (_countdownSeconds == 0)
            {
                if (!_isBreakPhase)
                {
                    _isBreakPhase = true;
                    _countdownSeconds = 5 * 60;
                    ShowBanner("🍅 Xong phiên tập trung! Nghỉ giải lao 5 phút.");
                }
                else
                {
                    _isBreakPhase = false;
                    BtnResetTimer.Visibility = Visibility.Collapsed;
                    ShowBanner("✨ Hết giờ nghỉ — Sẵn sàng phiên tiếp theo!");
                }
            }
        }
        else
        {
            TxtCompactRight.Text = DateTime.Now.ToString("HH:mm");
            BtnResetTimer.Visibility = Visibility.Collapsed;
        }

        PollActiveMediaWindow();

        if (_hasMedia && _lyricsLines.Count > 0 && _animTick % 16 == 0)
        {
            _lyricStep = (_lyricStep + 1) % _lyricsLines.Count;
            TxtLyricLine.Text = "♪ " + _lyricsLines[_lyricStep];
            LyricsBox.Visibility = Visibility.Visible;
        }
    }

    private void PollActiveMediaWindow()
    {
        string? foundTitle = null;
        string? foundArtist = null;
        string? foundApp = null;

        EnumWindows((hWnd, _) =>
        {
            if (!IsWindowVisible(hWnd)) return true;
            int len = GetWindowTextLength(hWnd);
            if (len < 3 || len > 240) return true;
            var sb = new StringBuilder(len + 1);
            GetWindowText(hWnd, sb, sb.Capacity);
            string title = sb.ToString().Trim();

            if (title.Contains(" - YouTube", StringComparison.OrdinalIgnoreCase))
            {
                int idx = title.IndexOf(" - YouTube", StringComparison.OrdinalIgnoreCase);
                string clean = title[..idx].Trim();
                if (!string.IsNullOrEmpty(clean) && !clean.Equals("YouTube", StringComparison.OrdinalIgnoreCase))
                {
                    foundTitle = clean;
                    foundArtist = "YouTube";
                    foundApp = "YouTube";
                    return false;
                }
            }
            if (title.Contains(" - Spotify", StringComparison.OrdinalIgnoreCase))
            {
                string clean = title.Replace(" - Spotify", "", StringComparison.OrdinalIgnoreCase).Trim();
                var parts = clean.Split(" - ", 2, StringSplitOptions.TrimEntries);
                foundArtist = parts.Length == 2 ? parts[0] : "Spotify";
                foundTitle = parts.Length == 2 ? parts[1] : clean;
                foundApp = "Spotify";
                return false;
            }
            if (title.Contains(" • Spotify", StringComparison.OrdinalIgnoreCase))
            {
                string clean = title.Replace(" • Spotify", "", StringComparison.OrdinalIgnoreCase).Trim();
                foundTitle = clean;
                foundArtist = "Spotify Web";
                foundApp = "Spotify";
                return false;
            }
            return true;
        }, IntPtr.Zero);

        if (!string.IsNullOrEmpty(foundTitle))
        {
            _hasMedia = true;
            TxtCompactIcon.Text = foundApp == "YouTube" ? "▶" : "🎵";
            TxtCompactTitle.Text = foundTitle;
            TxtMediaTitle.Text = foundTitle;
            TxtMediaArtist.Text = foundArtist ?? foundApp ?? "Đang phát";

            string key = $"{foundArtist}|{foundTitle}";
            if (key != _currentTrackKey)
            {
                _currentTrackKey = key;
                _lyricsLines.Clear();
                _lyricStep = 0;
                LyricsBox.Visibility = Visibility.Collapsed;
                _ = FetchLyricsAsync(foundTitle, foundArtist ?? "");
            }
        }
        else
        {
            _hasMedia = false;
            TxtCompactIcon.Text = "✨";
            TxtCompactTitle.Text = "SkyIsland • Windows";
            TxtMediaTitle.Text = "Chưa phát nhạc";
            TxtMediaArtist.Text = "Mở Spotify / YouTube trên Chrome, Edge";
            LyricsBox.Visibility = Visibility.Collapsed;
        }
    }

    private async Task FetchLyricsAsync(string title, string artist)
    {
        try
        {
            string q = Uri.EscapeDataString($"{title} {(artist == "YouTube" ? "" : artist)}".Trim());
            string json = await SharedHttp.GetStringAsync($"https://lrclib.net/api/search?q={q}");
            using var doc = JsonDocument.Parse(json);
            if (doc.RootElement.ValueKind != JsonValueKind.Array || doc.RootElement.GetArrayLength() == 0) return;
            var first = doc.RootElement[0];
            string? raw = first.TryGetProperty("plainLyrics", out var pl) && pl.ValueKind == JsonValueKind.String
                ? pl.GetString()
                : null;
            if (string.IsNullOrWhiteSpace(raw)) return;
            var lines = raw.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                           .Where(l => l.Length > 2)
                           .Take(40)
                           .ToList();
            if (lines.Count > 0)
            {
                Dispatcher.Invoke(() =>
                {
                    _lyricsLines = lines;
                    _lyricStep = 0;
                    TxtLyricLine.Text = "♪ " + lines[0];
                    LyricsBox.Visibility = Visibility.Visible;
                });
            }
        }
        catch { }
    }

    private static void PressMediaKey(byte vk)
    {
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        keybd_event(vk, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
    }

    private void BtnCycleTheme_Click(object sender, RoutedEventArgs e)
    {
        _themeIndex = (_themeIndex + 1) % Themes.Length;
        ApplyTheme(_themeIndex);
    }

    private void BtnStartTimer_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button b && int.TryParse(b.Tag?.ToString(), out int mins))
        {
            _isBreakPhase = false;
            _countdownSeconds = mins * 60;
            ShowBanner($"⏱ Bắt đầu đếm ngược {mins} phút");
        }
    }

    private void BtnResetTimer_Click(object sender, RoutedEventArgs e)
    {
        _countdownSeconds = 0;
        _isBreakPhase = false;
        BtnResetTimer.Visibility = Visibility.Collapsed;
    }

    private void BtnMediaPrev_Click(object sender, RoutedEventArgs e) => PressMediaKey(VK_MEDIA_PREV_TRACK);
    private void BtnMediaPlayPause_Click(object sender, RoutedEventArgs e) => PressMediaKey(VK_MEDIA_PLAY_PAUSE);
    private void BtnMediaNext_Click(object sender, RoutedEventArgs e) => PressMediaKey(VK_MEDIA_NEXT_TRACK);

    private void BtnToggleNotes_Click(object sender, RoutedEventArgs e)
    {
        bool show = NotesPanel.Visibility != Visibility.Visible;
        NotesPanel.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        if (show) _isPinned = true;
        BtnTogglePin.Content = _isPinned ? "📌 Đang ghim" : "📌 Ghim";
    }

    private void BtnTogglePin_Click(object sender, RoutedEventArgs e)
    {
        _isPinned = !_isPinned;
        BtnTogglePin.Content = _isPinned ? "📌 Đang ghim" : "📌 Ghim";
    }

    private void BtnQuickAnnotate_Click(object sender, RoutedEventArgs e) => AnnotateRequested?.Invoke();
    private void BtnQuickOcr_Click(object sender, RoutedEventArgs e) => OcrRequested?.Invoke();

    // Drag & Drop File Convert / Compress
    private void Island_DragEnter(object sender, System.Windows.DragEventArgs e)
    {
        if (e.Data.GetDataPresent(System.Windows.DataFormats.FileDrop))
        {
            e.Effects = System.Windows.DragDropEffects.Copy;
            SetExpanded(true);
            ShowBanner("📂 Thả tệp vào đây để Đổi đuôi / Nén tức thì!");
        }
        else
        {
            e.Effects = System.Windows.DragDropEffects.None;
        }
        e.Handled = true;
    }

    private void Island_DragLeave(object sender, System.Windows.DragEventArgs e)
    {
        BannerBar.Visibility = Visibility.Collapsed;
    }

    private void Island_Drop(object sender, System.Windows.DragEventArgs e)
    {
        if (e.Data.GetDataPresent(System.Windows.DataFormats.FileDrop) &&
            e.Data.GetData(System.Windows.DataFormats.FileDrop) is string[] files &&
            files.Length > 0)
        {
            _droppedFiles = files;
            TxtDropCount.Text = $"📂 Đã nhận {files.Length} tệp — Chọn thao tác:";
            DropActionBar.Visibility = Visibility.Visible;
            SetExpanded(true);
        }
    }

    private void BtnDropAction_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is string mode && _droppedFiles.Length > 0)
        {
            string res = StudioToolsService.ProcessDroppedFiles(_droppedFiles, mode);
            ShowBanner($"✅ {res}");
            _droppedFiles = Array.Empty<string>();
            DropActionBar.Visibility = Visibility.Collapsed;
        }
    }

    private void BtnClearDrop_Click(object sender, RoutedEventArgs e)
    {
        _droppedFiles = Array.Empty<string>();
        DropActionBar.Visibility = Visibility.Collapsed;
    }

    // Notes & To-Do persistence
    private sealed class NotesPayload
    {
        public string Note { get; set; } = "";
        public List<WinIslandTodoItem> Todos { get; set; } = new();
    }

    private void LoadNotesAndTodos()
    {
        try
        {
            if (!File.Exists(NotesStorePath)) return;
            var payload = JsonSerializer.Deserialize<NotesPayload>(File.ReadAllText(NotesStorePath));
            if (payload == null) return;
            TxtQuickNotes.Text = payload.Note ?? "";
            _todos.Clear();
            foreach (var t in payload.Todos) _todos.Add(t);
        }
        catch { }
    }

    private void SaveNotesAndTodos()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(NotesStorePath)!);
            var payload = new NotesPayload { Note = TxtQuickNotes.Text, Todos = _todos.ToList() };
            File.WriteAllText(NotesStorePath, JsonSerializer.Serialize(payload));
        }
        catch { }
    }

    private void TxtQuickNotes_TextChanged(object sender, TextChangedEventArgs e)
    {
        if (IsLoaded) SaveNotesAndTodos();
    }

    private void BtnAddTodo_Click(object sender, RoutedEventArgs e) => AddTodoFromBox();

    private void TxtNewTodo_KeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key == Key.Enter) AddTodoFromBox();
    }

    private void AddTodoFromBox()
    {
        string text = TxtNewTodo.Text.Trim();
        if (string.IsNullOrEmpty(text)) return;
        _todos.Add(new WinIslandTodoItem { Text = text, IsDone = false });
        TxtNewTodo.Clear();
        SaveNotesAndTodos();
    }

    private void BtnRemoveTodo_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button b && b.Tag is WinIslandTodoItem item)
        {
            _todos.Remove(item);
            SaveNotesAndTodos();
        }
    }

    private void TodoCheck_Changed(object sender, RoutedEventArgs e) => SaveNotesAndTodos();
}
