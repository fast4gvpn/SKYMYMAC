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
using System.Windows.Media.Animation;
using SkyMyWin.Services;

namespace SkyMyWin;

public sealed class WinIslandTodoItem
{
    public string Text { get; set; } = "";
    public bool IsDone { get; set; }
}

public sealed record WinIslandTheme(
    string Id,
    string Name,
    string AccentHex,
    string SecondaryHex,
    string TertiaryHex,
    string BgStartHex,
    string BgEndHex);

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

    public static readonly string[] BorderEffectNames =
    {
        "Viền Neon Xoay",
        "Nhịp Bass",
        "Cực Quang",
        "Kính Lỏng"
    };

    public static readonly WinIslandTheme[] Themes =
    {
        new("neonPulse", "Neon Pulse", "#FF2EC4", "#14F1FF", "#9D4EDD", "#EA170826", "#E6081D2B"),
        new("auroraWave", "Aurora Wave", "#22F5A8", "#38BDF8", "#A855F7", "#EA081E1A", "#E6150B29"),
        new("cyberBass", "Cyber Bass", "#9D4EDD", "#FF2E93", "#0AF5FF", "#EC17092B", "#E807162E"),
        new("sunsetGlow", "Sunset Glow", "#FF7A2E", "#FFD639", "#FF3D8B", "#EC26100C", "#E820081C"),
        new("oceanDeep", "Ocean Deep", "#14C8FF", "#2DD4BF", "#3B82F6", "#EC071626", "#E806202B"),
        new("sakuraNight", "Sakura Night", "#FF74B8", "#FFD1E8", "#B45CFF", "#EC240C1E", "#E8140924"),
        new("starlight", "Starlight", "#BCCEFF", "#FFFFFF", "#7C83FF", "#EE0A0D20", "#EA060814"),
        new("matrixGlow", "Matrix Glow", "#22F56B", "#86EFAC", "#10B981", "#EE061A0D", "#EA040D08"),
        new("fireBeat", "Fire Beat", "#FF4229", "#FFC824", "#FF7B1C", "#EC260A07", "#E81B0709"),
        new("afterDark", "After Dark", "#7C91FF", "#D26BFF", "#38BDF8", "#F00A0C20", "#EC180E2B"),
        new("liquidGlass", "Liquid Glass", "#4CC9F0", "#E0F2FE", "#3A86FF", "#D6162232", "#CE1C2A3E"),
        new("monochromePro", "Monochrome Pro", "#F1F5F9", "#94A3B8", "#CBD5E1", "#EE12141A", "#EA1C2029")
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
    private readonly SkyAiService _aiService = new();
    private byte[]? _aiAttachedScreen;
    private string? _aiAttachedText;
    private string[] _droppedFiles = Array.Empty<string>();
    private int _themeIndex;
    private int _borderEffectIndex; // 0: Neon Orbit, 1: Bass Pulse, 2: Aurora, 3: Liquid Minimal
    private bool _reduceEffectsMode;
    private bool _isExpanded;
    private bool _isPinned;
    private bool _hasMedia;
    private string _currentTrackKey = "";
    private List<string> _lyricsLines = new();
    private int _lyricStep;
    private double _animPhase;
    private readonly double[] _smoothBars = { 5, 8, 6, 5 };
    private double _discAngle;
    private int _countdownSeconds;
    private bool _isBreakPhase;
    private bool? _lastChargingState;

    public event Action? AnnotateRequested;
    public event Action? OcrRequested;

    public int ThemeIndex => _themeIndex;
    public int BorderEffectIndex => _borderEffectIndex;

    public DynamicIslandWindow()
    {
        InitializeComponent();
        ListTodos.ItemsSource = _todos;
        LoadNotesAndTodos();

        // Silky ~30 FPS smoothly lerped visualizer & reactive glow loop
        _animTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(33) };
        _animTimer.Tick += (_, _) => TickSmoothVisualizer();

        _pollTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _pollTimer.Tick += (_, _) => TickSecond();

        _collapseTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(380) };
        _collapseTimer.Tick += (_, _) =>
        {
            _collapseTimer.Stop();
            if (!_isPinned && _droppedFiles.Length == 0 && !IsMouseOver)
                SetExpanded(false);
        };

        _bannerTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(3.6) };
        _bannerTimer.Tick += (_, _) =>
        {
            _bannerTimer.Stop();
            HideBannerAnimated();
        };

        Loaded += (_, _) =>
        {
            PositionTopCenter();
            ApplyTheme(_themeIndex);
            StartNeonBorderSpinAnimation();
            PlayIslandEntranceAnimation();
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

    private void PlayIslandEntranceAnimation()
    {
        OuterShell.Opacity = 0;
        ShellScale.ScaleX = 0.72;
        ShellScale.ScaleY = 0.55;
        var ease = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.35 };
        OuterShell.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(320)));
        ShellScale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(0.72, 1.0, TimeSpan.FromMilliseconds(420)) { EasingFunction = ease });
        ShellScale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(0.55, 1.0, TimeSpan.FromMilliseconds(420)) { EasingFunction = ease });
    }

    private void StartNeonBorderSpinAnimation()
    {
        var spin = new DoubleAnimation(0, 360, TimeSpan.FromSeconds(_borderEffectIndex == 0 ? 3.8 : 9.0))
        {
            RepeatBehavior = RepeatBehavior.Forever
        };
        if (_borderEffectIndex == 0 || _borderEffectIndex == 2)
        {
            BorderSpinTransform.BeginAnimation(RotateTransform.AngleProperty, spin);
        }
        else
        {
            BorderSpinTransform.BeginAnimation(RotateTransform.AngleProperty, null);
            BorderSpinTransform.Angle = 35;
        }
    }

    public void PositionTopCenter()
    {
        var screen = System.Windows.Forms.Screen.PrimaryScreen?.Bounds
            ?? new System.Drawing.Rectangle(0, 0, 1920, 1080);
        double dpiScale = PresentationSource.FromVisual(this)?.CompositionTarget?.TransformFromDevice.M11 ?? 1.0;
        double screenWidthDip = screen.Width * dpiScale;
        Left = (screenWidthDip - Width) / 2.0;
        Top = 2;
    }

    public void SetThemeIndex(int index)
    {
        _themeIndex = ((index % Themes.Length) + Themes.Length) % Themes.Length;
        ApplyTheme(_themeIndex);
        PulseShellPop();
    }

    public void SetBorderEffectIndex(int index)
    {
        _borderEffectIndex = ((index % BorderEffectNames.Length) + BorderEffectNames.Length) % BorderEffectNames.Length;
        ApplyTheme(_themeIndex);
        StartNeonBorderSpinAnimation();
        PulseShellPop();
    }

    public void SetReduceEffects(bool reduce)
    {
        _reduceEffectsMode = reduce;
        if (reduce)
        {
            BorderSpinTransform.BeginAnimation(RotateTransform.AngleProperty, null);
            BorderSpinTransform.Angle = 35;
            ShellGlow.Opacity = 0;
            ShellGlow.BlurRadius = 0;
            _animTimer.Stop();
            DiscSpinTransform.Angle = 0;
        }
        else
        {
            ApplyTheme(_themeIndex);
            StartNeonBorderSpinAnimation();
            _animTimer.Start();
        }
    }

    private void PulseShellPop()
    {
        var anim = new DoubleAnimation(1.035, 1.0, TimeSpan.FromMilliseconds(260))
        {
            EasingFunction = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.25 }
        };
        ShellScale.BeginAnimation(ScaleTransform.ScaleXProperty, anim);
        ShellScale.BeginAnimation(ScaleTransform.ScaleYProperty, anim);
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
        var ease = new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.28 };
        BannerBar.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(240)));
        BannerSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(-8, 0, TimeSpan.FromMilliseconds(260)) { EasingFunction = ease });
        _bannerTimer.Stop();
        _bannerTimer.Start();
    }

    private void HideBannerAnimated()
    {
        var fade = new DoubleAnimation(0, TimeSpan.FromMilliseconds(200));
        fade.Completed += (_, _) => BannerBar.Visibility = Visibility.Collapsed;
        BannerBar.BeginAnimation(OpacityProperty, fade);
    }

    private void ApplyTheme(int idx)
    {
        var t = Themes[idx];
        var c1 = ParseColor(t.AccentHex);
        var c2 = ParseColor(t.SecondaryHex);
        var c3 = ParseColor(t.TertiaryHex);

        BgStop1.Color = ParseColor(t.BgStartHex);
        BgStop2.Color = ParseColor(t.BgEndHex);

        if (_borderEffectIndex == 3) // Liquid Minimal
        {
            RimStop1.Color = System.Windows.Media.Color.FromArgb(120, 255, 255, 255);
            RimStop2.Color = System.Windows.Media.Color.FromArgb(40, 255, 255, 255);
            RimStop3.Color = System.Windows.Media.Color.FromArgb(95, c1.R, c1.G, c1.B);
            RimStop4.Color = System.Windows.Media.Color.FromArgb(120, 255, 255, 255);
            OuterShell.BorderThickness = new Thickness(1.1);
            ShellGlow.Opacity = 0.25;
            ShellGlow.BlurRadius = 12;
        }
        else
        {
            RimStop1.Color = c1;
            RimStop2.Color = c2;
            RimStop3.Color = c3;
            RimStop4.Color = c1;
            OuterShell.BorderThickness = new Thickness(_borderEffectIndex == 0 ? 1.85 : 1.5);
            ShellGlow.Color = c1;
            ShellGlow.Opacity = 0.62;
            ShellGlow.BlurRadius = 22;
        }

        var accentBrush = new SolidColorBrush(c1);
        var secBrush = new SolidColorBrush(c2);
        var playGrad = new LinearGradientBrush(c1, c2, 45);
        BtnMediaPlayPause.Background = playGrad;
        BtnCycleTheme.Content = $"🎨 {t.Name}";
        BtnCycleBorder.Content = _borderEffectIndex switch
        {
            0 => "◎ Neon",
            1 => "〰 Bass",
            2 => "✦ Aurora",
            _ => "💧 Glass"
        };

        EqL1.Background = accentBrush; EqL2.Background = secBrush; EqL3.Background = accentBrush; EqL4.Background = secBrush;
        EqR1.Background = secBrush; EqR2.Background = accentBrush; EqR3.Background = secBrush; EqR4.Background = accentBrush;
    }

    private static System.Windows.Media.Color ParseColor(string hex) =>
        (System.Windows.Media.Color)System.Windows.Media.ColorConverter.ConvertFromString(hex);

    private void SetExpanded(bool expand)
    {
        if (_isExpanded == expand) return;
        _isExpanded = expand;

        double targetWidth = expand ? 452 : 320;
        OuterShell.CornerRadius = new CornerRadius(expand ? 24 : 20);

        if (_reduceEffectsMode)
        {
            OuterShell.BeginAnimation(WidthProperty, null);
            OuterShell.Width = targetWidth;
            ExpandedPanel.BeginAnimation(OpacityProperty, null);
            ExpandedSlide.BeginAnimation(TranslateTransform.YProperty, null);
            ExpandedPanel.Opacity = expand ? 1 : 0;
            ExpandedSlide.Y = 0;
            ExpandedPanel.Visibility = expand ? Visibility.Visible : Visibility.Collapsed;
            return;
        }

        var widthAnim = new DoubleAnimation
        {
            To = targetWidth,
            Duration = TimeSpan.FromMilliseconds(expand ? 350 : 270),
            EasingFunction = expand
                ? new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.22 }
                : new CubicEase { EasingMode = EasingMode.EaseInOut }
        };
        OuterShell.BeginAnimation(WidthProperty, widthAnim);
        OuterShell.CornerRadius = new CornerRadius(expand ? 24 : 20);

        if (expand)
        {
            ExpandedPanel.Visibility = Visibility.Visible;
            var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            ExpandedPanel.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(260)) { EasingFunction = ease });
            ExpandedSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(-10, 0, TimeSpan.FromMilliseconds(300)) { EasingFunction = ease });
        }
        else
        {
            var fade = new DoubleAnimation(0, TimeSpan.FromMilliseconds(150));
            fade.Completed += (_, _) =>
            {
                if (!_isExpanded) ExpandedPanel.Visibility = Visibility.Collapsed;
            };
            ExpandedPanel.BeginAnimation(OpacityProperty, fade);
            ExpandedSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(-6, TimeSpan.FromMilliseconds(150)));
        }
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

    private void TickSmoothVisualizer()
    {
        _animPhase += _hasMedia ? 0.16 : 0.05;
        double beat = 0.5 + 0.5 * Math.Sin(_animPhase * 1.45) * Math.Cos(_animPhase * 0.65);

        for (int i = 0; i < 4; i++)
        {
            double target = _hasMedia
                ? 4.0 + (0.5 + 0.5 * Math.Sin(_animPhase * 1.8 + i * 1.25)) * (0.45 + beat * 0.55) * 13.0
                : 4.5 + Math.Sin(_animPhase + i * 0.9) * 1.5;
            _smoothBars[i] += (target - _smoothBars[i]) * 0.28;
        }

        EqL1.Height = _smoothBars[0]; EqL2.Height = _smoothBars[1]; EqL3.Height = _smoothBars[2]; EqL4.Height = _smoothBars[3];
        EqR1.Height = _smoothBars[3]; EqR2.Height = _smoothBars[2]; EqR3.Height = _smoothBars[1]; EqR4.Height = _smoothBars[0];

        // Breathing / Bass-Reactive Neon Glow Halo
        if (_borderEffectIndex != 3)
        {
            double baseBlur = _isExpanded ? 24 : 16;
            ShellGlow.BlurRadius = baseBlur + (_hasMedia ? beat * 12 : Math.Sin(_animPhase * 0.6) * 4);
            ShellGlow.Opacity = _hasMedia ? (0.52 + beat * 0.38) : (_isExpanded ? 0.55 : 0.36);
        }

        // Smooth spinning music badge while playing
        if (_hasMedia)
        {
            _discAngle = (_discAngle + 2.4) % 360.0;
            DiscSpinTransform.Angle = _discAngle;
        }
        else if (Math.Abs(_discAngle) > 0.1)
        {
            _discAngle = 0;
            DiscSpinTransform.Angle = 0;
        }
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

        if (_hasMedia && _lyricsLines.Count > 0 && DateTime.Now.Second % 4 == 0)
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
            TxtCompactIcon.Text = foundApp == "YouTube" ? "💿" : "🎵";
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

    private void BtnCycleTheme_Click(object sender, RoutedEventArgs e) => SetThemeIndex(_themeIndex + 1);

    private void BtnCycleBorder_Click(object sender, RoutedEventArgs e)
    {
        SetBorderEffectIndex(_borderEffectIndex + 1);
        ShowBanner($"✨ Hiệu ứng viền: {BorderEffectNames[_borderEffectIndex]}");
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

    public void OpenSkyAiPanel()
    {
        _aiService.LoadSettings();
        SkyAiPanel.Visibility = Visibility.Visible;
        _isPinned = true;
        BtnTogglePin.Content = "📌 Đang ghim";
        SetExpanded(true);
        TxtAiHeader.Text = _aiService.HasConfiguredAi
            ? $"✨ SkyAI ({_aiService.Settings.Provider.ToUpperInvariant()})"
            : "✨ SkyAI (Offline)";
        TxtAiPrompt.Focus();
    }

    public void ReloadAiSettings() => _aiService.LoadSettings();

    private void BtnToggleAi_Click(object sender, RoutedEventArgs e)
    {
        if (SkyAiPanel.Visibility == Visibility.Visible)
        {
            SkyAiPanel.Visibility = Visibility.Collapsed;
        }
        else
        {
            OpenSkyAiPanel();
        }
    }

    private void BtnCloseAi_Click(object sender, RoutedEventArgs e)
    {
        SkyAiPanel.Visibility = Visibility.Collapsed;
    }

    private void TxtAiPrompt_KeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key == Key.Enter) _ = SubmitAiPromptAsync();
    }

    private void BtnAiSend_Click(object sender, RoutedEventArgs e) => _ = SubmitAiPromptAsync();

    private void BtnAiAttachScreen_Click(object sender, RoutedEventArgs e)
    {
        _aiAttachedScreen = SkyAiService.CapturePrimaryScreenJpegBytes();
        if (_aiAttachedScreen != null)
        {
            TxtAiContextBadge.Text = $"📸 Đã đính kèm ảnh màn hình ({_aiAttachedScreen.Length / 1024} KB)";
            TxtAiContextBadge.Visibility = Visibility.Visible;
        }
    }

    private void BtnAiAttachClip_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            if (System.Windows.Clipboard.ContainsText())
            {
                _aiAttachedText = System.Windows.Clipboard.GetText().Trim();
                string preview = _aiAttachedText.Replace("\r", " ").Replace("\n", " ");
                if (preview.Length > 42) preview = preview[..42] + "…";
                TxtAiContextBadge.Text = $"📋 \"{preview}\"";
                TxtAiContextBadge.Visibility = Visibility.Visible;
            }
        }
        catch { }
    }

    private async void BtnAiPreset_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not System.Windows.Controls.Button b || b.Tag is not string tag) return;
        if (tag == "explain" && _aiAttachedScreen == null && string.IsNullOrWhiteSpace(_aiAttachedText))
        {
            _aiAttachedScreen = SkyAiService.CapturePrimaryScreenJpegBytes();
            if (_aiAttachedScreen != null)
            {
                TxtAiContextBadge.Text = "📸 Đã chụp màn hình hiện tại";
                TxtAiContextBadge.Visibility = Visibility.Visible;
            }
        }
        else if (string.IsNullOrWhiteSpace(_aiAttachedText) && _aiAttachedScreen == null)
        {
            BtnAiAttachClip_Click(sender, e);
        }

        TxtAiPrompt.Text = tag switch
        {
            "summarize" => "Hãy tóm tắt ngắn gọn nội dung sau bằng Tiếng Việt theo gạch đầu dòng:",
            "rewrite" => "Hãy viết lại đoạn sau cho tự nhiên, lịch sự và chuyên nghiệp hơn (chỉ trả về bản đã sửa):",
            "translate" => "Hãy dịch tự nhiên sang Tiếng Việt (hoặc sang Tiếng Anh nếu gốc là Tiếng Việt):",
            _ => "Hãy giải thích ngắn gọn bằng Tiếng Việt đây là gì và cách xử lý (nếu có):"
        };
        await SubmitAiPromptAsync();
    }

    private async Task SubmitAiPromptAsync()
    {
        _aiService.LoadSettings();
        string q = TxtAiPrompt.Text.Trim();
        if (string.IsNullOrEmpty(q) && _aiAttachedScreen == null && string.IsNullOrWhiteSpace(_aiAttachedText)) return;

        BtnAiKeyFree.Visibility = Visibility.Collapsed;
        BtnAiWebGpt.Visibility = Visibility.Collapsed;

        // Tier 1: Zero-latency local Windows command & math
        if (_aiAttachedScreen == null && string.IsNullOrWhiteSpace(_aiAttachedText))
        {
            string? local = _aiService.TryExecuteLocalCommand(q, mins =>
            {
                _isBreakPhase = false;
                _countdownSeconds = mins * 60;
            });
            if (local != null)
            {
                TxtAiReply.Text = local;
                AiReplyBox.Visibility = Visibility.Visible;
                ShowBanner(local);
                return;
            }
        }

        if (!_aiService.HasConfiguredAi)
        {
            TxtAiReply.Text = "Chưa nhập API Key AI trong Tab Tiện ích → SkyAI.\nBấm 'Key Free' (30 giây lấy Gemini miễn phí) hoặc bấm 'ChatGPT' để mở nhanh trên web!";
            AiReplyBox.Visibility = Visibility.Visible;
            BtnAiKeyFree.Visibility = Visibility.Visible;
            BtnAiWebGpt.Visibility = Visibility.Visible;
            return;
        }

        string fullPrompt = string.IsNullOrWhiteSpace(_aiAttachedText) ? q : $"{q}\n---\n{_aiAttachedText}";
        BtnAiSend.IsEnabled = false;
        TxtAiReply.Text = "✨ SkyAI đang suy nghĩ...";
        AiReplyBox.Visibility = Visibility.Visible;
        try
        {
            string reply = await _aiService.AskAsync(fullPrompt, _aiAttachedScreen);
            TxtAiReply.Text = reply;
        }
        catch (Exception ex)
        {
            TxtAiReply.Text = $"Lỗi AI: {ex.Message}";
        }
        finally
        {
            BtnAiSend.IsEnabled = true;
            _aiAttachedScreen = null;
            _aiAttachedText = null;
            TxtAiContextBadge.Visibility = Visibility.Collapsed;
        }
    }

    private void BtnAiCopy_Click(object sender, RoutedEventArgs e)
    {
        if (!string.IsNullOrEmpty(TxtAiReply.Text))
        {
            try { System.Windows.Clipboard.SetText(TxtAiReply.Text); } catch { }
            ShowBanner("✓ Đã chép câu trả lời SkyAI");
        }
    }

    private void BtnAiClear_Click(object sender, RoutedEventArgs e)
    {
        TxtAiPrompt.Clear();
        TxtAiReply.Clear();
        AiReplyBox.Visibility = Visibility.Collapsed;
        _aiAttachedImageJpeg = null;
        _aiAttachedText = null;
        TxtAiContextBadge.Visibility = Visibility.Collapsed;
    }

    private void BtnAiReplace_Click(object sender, RoutedEventArgs e)
    {
        if (!string.IsNullOrEmpty(TxtAiReply.Text))
        {
            SkyAiPanel.Visibility = Visibility.Collapsed;
            SkyAiService.PasteTextToForegroundWindow(TxtAiReply.Text);
        }
    }

    private void BtnAiFreeKey_Click(object sender, RoutedEventArgs e) => SkyAiService.OpenFreeGeminiKeyPage();
    private void BtnAiOpenWeb_Click(object sender, RoutedEventArgs e) => SkyAiService.OpenWebChatGpt(TxtAiPrompt.Text);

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
            PulseShellPop();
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
        HideBannerAnimated();
    }

    private void Island_Drop(object sender, System.Windows.DragEventArgs e)
    {
        if (e.Data.GetDataPresent(System.Windows.DataFormats.FileDrop) &&
            e.Data.GetData(System.Windows.DataFormats.FileDrop) is string[] files &&
            files.Length > 0)
        {
            _droppedFiles = files;
            bool hasVideo = files.Any(StudioToolsService.IsVideoFile);
            VideoDropActionsRow.Visibility = hasVideo ? Visibility.Visible : Visibility.Collapsed;
            TxtDropCount.Text = $"📂 Đã nhận {files.Length} tệp — Chọn thao tác:";
            DropActionBar.Visibility = Visibility.Visible;
            SetExpanded(true);
            PulseShellPop();
        }
    }

    private async void BtnDropAction_Click(object sender, RoutedEventArgs e)
    {
        if (sender is System.Windows.Controls.Button btn && btn.Tag is string mode && _droppedFiles.Length > 0)
        {
            var files = _droppedFiles;
            _droppedFiles = Array.Empty<string>();
            DropActionBar.Visibility = Visibility.Collapsed;
            VideoDropActionsRow.Visibility = Visibility.Collapsed;

            if (mode.StartsWith("vid_", StringComparison.Ordinal))
            {
                string? vid = files.FirstOrDefault(StudioToolsService.IsVideoFile);
                if (vid != null)
                {
                    ShowBanner("🎬 Đang xử lý video...");
                    string vRes = await StudioToolsService.ProcessVideoDroppedFileAsync(vid, mode);
                    ShowBanner($"✅ {vRes}");
                }
                return;
            }

            string res = StudioToolsService.ProcessDroppedFiles(files, mode);
            ShowBanner($"✅ {res}");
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
