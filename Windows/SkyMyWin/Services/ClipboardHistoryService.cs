using System.Collections.ObjectModel;
using System.IO;
using System.Text.Json;
using System.Windows.Media.Imaging;

namespace SkyMyWin.Services;

public sealed class ClipboardItemModel
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public string Text { get; set; } = "";
    public bool IsImage { get; set; }
    public byte[]? ImagePngBytes { get; set; }
    public bool IsPinned { get; set; }
    public DateTime CapturedAt { get; set; } = DateTime.Now;

    public string PreviewTitle => IsImage
        ? $"🖼 Ảnh chụp Clipboard ({(ImagePngBytes?.Length ?? 0) / 1024} KB)"
        : Text.Replace("\r", " ").Replace("\n", " ↵ ").Trim();

    public string TimeLabel => CapturedAt.ToString("HH:mm:ss");
}

public sealed class ClipboardHotkeyConfig
{
    public uint Modifiers { get; set; } = 0x0002 | 0x0004; // MOD_CONTROL | MOD_SHIFT
    public uint Vk { get; set; } = 0x56; // 'V'
}

/// <summary>
/// Maccy-inspired smart Clipboard History for Windows (up to 200 items, pinning, search, customizable hotkey, JSON persistence).
/// </summary>
public sealed class ClipboardHistoryService
{
    public ObservableCollection<ClipboardItemModel> Items { get; } = new();
    public int MaxItems { get; set; } = 200;
    public bool IsMonitoringEnabled { get; set; } = true;

    public uint HotkeyModifiers { get; private set; } = 0x0002 | 0x0004;
    public uint HotkeyVk { get; private set; } = 0x56;
    public string HotkeyLabel => FormatHotkey(HotkeyModifiers, HotkeyVk);

    private readonly System.Windows.Threading.DispatcherTimer _timer;
    private string _lastText = "";
    private int _lastImageByteLen = 0;

    private static readonly string HistoryFile = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "SkyMyMac", "clipboard_history.json");

    private static readonly string HotkeyFile = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "SkyMyMac", "clipboard_hotkey.json");

    public ClipboardHistoryService()
    {
        LoadHotkey();
        LoadSavedTextHistory();
        _timer = new System.Windows.Threading.DispatcherTimer
        {
            Interval = TimeSpan.FromMilliseconds(750)
        };
        _timer.Tick += (_, _) => PollClipboard();
        _timer.Start();
    }

    public IEnumerable<ClipboardItemModel> Filter(string query)
    {
        query = query.Trim();
        var ordered = Items.OrderByDescending(i => i.IsPinned).ThenByDescending(i => i.CapturedAt);
        if (string.IsNullOrEmpty(query)) return ordered;
        return ordered.Where(i => i.PreviewTitle.Contains(query, StringComparison.OrdinalIgnoreCase));
    }

    public void CopyToSystemClipboard(ClipboardItemModel item)
    {
        try
        {
            if (item.IsImage && item.ImagePngBytes != null)
            {
                using var ms = new MemoryStream(item.ImagePngBytes);
                var bmp = new BitmapImage();
                bmp.BeginInit();
                bmp.CacheOption = BitmapCacheOption.OnLoad;
                bmp.StreamSource = ms;
                bmp.EndInit();
                bmp.Freeze();
                _lastImageByteLen = item.ImagePngBytes.Length;
                System.Windows.Clipboard.SetImage(bmp);
            }
            else if (!string.IsNullOrEmpty(item.Text))
            {
                _lastText = item.Text;
                System.Windows.Clipboard.SetText(item.Text);
            }
            item.CapturedAt = DateTime.Now;
        }
        catch { }
    }

    public void TogglePin(ClipboardItemModel item)
    {
        item.IsPinned = !item.IsPinned;
        SaveTextHistory();
    }

    public void Remove(ClipboardItemModel item)
    {
        Items.Remove(item);
        SaveTextHistory();
    }

    public void ClearUnpinned()
    {
        var toRemove = Items.Where(i => !i.IsPinned).ToList();
        foreach (var item in toRemove) Items.Remove(item);
        SaveTextHistory();
    }

    private void PollClipboard()
    {
        if (!IsMonitoringEnabled) return;
        try
        {
            if (System.Windows.Clipboard.ContainsText())
            {
                string txt = System.Windows.Clipboard.GetText();
                if (!string.IsNullOrWhiteSpace(txt) && txt != _lastText)
                {
                    _lastText = txt;
                    var existing = Items.FirstOrDefault(i => !i.IsImage && i.Text == txt);
                    if (existing != null)
                    {
                        existing.CapturedAt = DateTime.Now;
                    }
                    else
                    {
                        Items.Insert(0, new ClipboardItemModel { Text = txt, CapturedAt = DateTime.Now });
                        TrimToLimit();
                    }
                    SaveTextHistory();
                }
            }
            else if (System.Windows.Clipboard.ContainsImage())
            {
                var img = System.Windows.Clipboard.GetImage();
                if (img != null)
                {
                    var enc = new PngBitmapEncoder();
                    enc.Frames.Add(BitmapFrame.Create(img));
                    using var ms = new MemoryStream();
                    enc.Save(ms);
                    byte[] bytes = ms.ToArray();
                    if (bytes.Length > 0 && bytes.Length != _lastImageByteLen && bytes.Length <= 8 * 1024 * 1024)
                    {
                        _lastImageByteLen = bytes.Length;
                        Items.Insert(0, new ClipboardItemModel
                        {
                            IsImage = true,
                            ImagePngBytes = bytes,
                            CapturedAt = DateTime.Now
                        });
                        TrimToLimit();
                    }
                }
            }
        }
        catch { }
    }

    private void TrimToLimit()
    {
        while (Items.Count > MaxItems)
        {
            var victim = Items.LastOrDefault(i => !i.IsPinned) ?? Items.Last();
            Items.Remove(victim);
        }
    }

    private void LoadSavedTextHistory()
    {
        try
        {
            if (!File.Exists(HistoryFile)) return;
            var list = JsonSerializer.Deserialize<List<ClipboardItemModel>>(File.ReadAllText(HistoryFile));
            if (list == null) return;
            foreach (var item in list.Take(MaxItems)) Items.Add(item);
        }
        catch { }
    }

    private void SaveTextHistory()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(HistoryFile)!);
            var serializable = Items.Where(i => !i.IsImage).Take(120).ToList();
            File.WriteAllText(HistoryFile, JsonSerializer.Serialize(serializable));
        }
        catch { }
    }

    public void UpdateHotkey(uint modifiers, uint vk)
    {
        HotkeyModifiers = modifiers;
        HotkeyVk = vk;
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(HotkeyFile)!);
            File.WriteAllText(HotkeyFile, JsonSerializer.Serialize(new ClipboardHotkeyConfig { Modifiers = modifiers, Vk = vk }));
        }
        catch { }
    }

    private void LoadHotkey()
    {
        try
        {
            if (!File.Exists(HotkeyFile)) return;
            var cfg = JsonSerializer.Deserialize<ClipboardHotkeyConfig>(File.ReadAllText(HotkeyFile));
            if (cfg != null && cfg.Vk != 0 && cfg.Modifiers != 0)
            {
                HotkeyModifiers = cfg.Modifiers;
                HotkeyVk = cfg.Vk;
            }
        }
        catch { }
    }

    public static string FormatHotkey(uint modifiers, uint vk)
    {
        var parts = new List<string>();
        if ((modifiers & 0x0002) != 0) parts.Add("Ctrl");
        if ((modifiers & 0x0001) != 0) parts.Add("Alt");
        if ((modifiers & 0x0004) != 0) parts.Add("Shift");
        if ((modifiers & 0x0008) != 0) parts.Add("Win");
        parts.Add(((System.Windows.Forms.Keys)vk).ToString());
        return string.Join("+", parts);
    }
}
