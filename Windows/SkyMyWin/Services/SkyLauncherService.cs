using System.Collections.Concurrent;
using System.Collections.Specialized;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using Microsoft.Win32;

namespace SkyMyWin.Services;

public enum LauncherMode
{
    Apps = 0,
    RecentFiles = 1,
    Actions = 2,
    Clipboard = 3
}

public enum LauncherResultKind
{
    App,
    File,
    Folder,
    Bookmark,
    Action,
    Calculator,
    Web,
    Clipboard
}

public sealed class LauncherResultItem
{
    public string Id { get; init; } = "";
    public string Title { get; init; } = "";
    public string Subtitle { get; init; } = "";
    public string PathOrTarget { get; init; } = "";
    public string IconGlyph { get; init; } = "📄";
    public string BadgeText { get; init; } = "";
    public LauncherResultKind Kind { get; init; }
    public double Score { get; set; }
    public string? CopyValue { get; init; }
    public ClipboardItemModel? ClipboardItem { get; init; }
    public Action? CustomAction { get; init; }
    public bool IsDangerous { get; init; }
    public bool CanRevealInExplorer => Kind is LauncherResultKind.File or LauncherResultKind.Folder or LauncherResultKind.App
        && !string.IsNullOrWhiteSpace(PathOrTarget)
        && (File.Exists(PathOrTarget) || Directory.Exists(PathOrTarget));
    public bool CanRunAsAdmin => Kind is LauncherResultKind.App or LauncherResultKind.File
        && !string.IsNullOrWhiteSpace(PathOrTarget)
        && File.Exists(PathOrTarget);
    public bool CanDragFile => Kind is LauncherResultKind.File or LauncherResultKind.Folder
        && !string.IsNullOrWhiteSpace(PathOrTarget)
        && (File.Exists(PathOrTarget) || Directory.Exists(PathOrTarget));
}

public sealed class LauncherConfig
{
    public bool Enabled { get; set; } = true;
    public uint Modifiers { get; set; } = 0x0001; // MOD_ALT
    public uint Vk { get; set; } = 0x20;        // VK_SPACE
    public bool ConfirmDangerousActions { get; set; } = true;
}

internal sealed class IndexedEntry
{
    public string Name { get; init; } = "";
    public string FoldedName { get; init; } = "";
    public string Initials { get; init; } = "";
    public string FullPath { get; init; } = "";
    public string FoldedPath { get; init; } = "";
    public string Extension { get; init; } = "";
    public string Subtitle { get; init; } = "";
    public string IconGlyph { get; init; } = "📄";
    public LauncherResultKind Kind { get; init; }
    public DateTime LastModifiedUtc { get; init; }
}

internal sealed class LauncherUsageData
{
    public Dictionary<string, int> GlobalCounts { get; set; } = new(StringComparer.OrdinalIgnoreCase);
    public Dictionary<string, Dictionary<string, int>> QueryCounts { get; set; } = new(StringComparer.OrdinalIgnoreCase);
}

/// <summary>
/// Fast Spotlight / Command Palette engine for Windows (inspired by Gonavo UX).
/// Supports Vietnamese accent-insensitive fuzzy & initials search, apps/files/bookmarks indexing,
/// real-time FileSystemWatcher updates, on-demand document content search (txt/code/docx/xlsx/pptx),
/// math/unit/base calculator, direct path navigation, web keywords, and Windows system commands.
/// </summary>
public sealed class SkyLauncherService : IDisposable
{
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern uint SHEmptyRecycleBin(IntPtr hwnd, string? pszRootPath, uint dwFlags);

    [DllImport("powrprof.dll", SetLastError = true)]
    private static extern bool SetSuspendState(bool hibernate, bool forceCritical, bool disableWakeEvent);

    private const uint SHERB_NOCONFIRMATION = 0x00000001;
    private const uint SHERB_NOPROGRESSUI = 0x00000002;
    private const uint SHERB_NOSOUND = 0x00000004;

    private static readonly string AppDataDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SkyMyMac");
    private static readonly string ConfigFile = Path.Combine(AppDataDir, "launcher_config.json");
    private static readonly string UsageFile = Path.Combine(AppDataDir, "launcher_usage.json");

    private static readonly HashSet<string> SkippedDirectoryNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "Windows", "$Recycle.Bin", "System Volume Information", "ProgramData", "AppData",
        "node_modules", ".git", ".svn", ".hg", ".vs", ".vscode", ".idea", "bin", "obj",
        "__pycache__", ".venv", "venv", ".cache", "Temp", "tmp", "Recovery", "PerfLogs",
        "MSOCache", "Packages", "WinSxS", "WindowsApps", "DriverStore", "Config.Msi"
    };

    private static readonly HashSet<string> PlainTextExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".txt", ".md", ".markdown", ".json", ".xml", ".csv", ".tsv", ".log", ".ini", ".cfg",
        ".yaml", ".yml", ".toml", ".env", ".sql", ".cs", ".swift", ".js", ".jsx", ".ts", ".tsx",
        ".py", ".java", ".kt", ".go", ".rs", ".c", ".cpp", ".h", ".hpp", ".html", ".htm", ".css",
        ".scss", ".php", ".rb", ".sh", ".bat", ".cmd", ".ps1", ".reg", ".rtf"
    };

    private static readonly HashSet<string> OfficeXmlExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".docx", ".xlsx", ".pptx"
    };

    private readonly object _indexLock = new();
    private List<IndexedEntry> _apps = new();
    private List<IndexedEntry> _files = new();
    private List<IndexedEntry> _bookmarks = new();
    private List<LauncherResultItem> _systemActions = new();
    private readonly List<FileSystemWatcher> _watchers = new();
    private readonly ConcurrentDictionary<string, IndexedEntry> _liveFiles = new(StringComparer.OrdinalIgnoreCase);

    private LauncherUsageData _usage = new();
    private int _indexingFlag;
    private bool _disposed;

    public LauncherConfig Config { get; private set; } = new();
    public string HotkeyLabel => ClipboardHistoryService.FormatHotkey(Config.Modifiers, Config.Vk);
    public bool IsIndexing => Volatile.Read(ref _indexingFlag) == 1;
    public int IndexedAppCount { get { lock (_indexLock) return _apps.Count; } }
    public int IndexedFileCount { get { lock (_indexLock) return _files.Count + _liveFiles.Count; } }
    public int IndexedBookmarkCount { get { lock (_indexLock) return _bookmarks.Count; } }
    public int TotalIndexedCount => IndexedAppCount + IndexedFileCount + IndexedBookmarkCount;

    public event Action? IndexUpdated;

    public Action? OpenScreenshotAnnotatorCallback { get; set; }
    public Action? OpenSkyAiCallback { get; set; }
    public Action? OpenMainWindowCallback { get; set; }
    public Action? SaveCameraRawXmpCallback { get; set; }
    public Action<string>? NotifyBannerCallback { get; set; }

    public SkyLauncherService()
    {
        LoadConfig();
        LoadUsage();
        BuildSystemActions();
    }

    // MARK: - Config & Usage Persistence

    public void LoadConfig()
    {
        try
        {
            if (File.Exists(ConfigFile))
            {
                var loaded = JsonSerializer.Deserialize<LauncherConfig>(File.ReadAllText(ConfigFile));
                if (loaded != null && loaded.Vk != 0 && loaded.Modifiers != 0)
                    Config = loaded;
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

    public void SetEnabled(bool enabled)
    {
        Config.Enabled = enabled;
        SaveConfig();
    }

    private void LoadUsage()
    {
        try
        {
            if (File.Exists(UsageFile))
            {
                var data = JsonSerializer.Deserialize<LauncherUsageData>(File.ReadAllText(UsageFile));
                if (data != null) _usage = data;
            }
        }
        catch { }
    }

    public void RecordUsage(string query, LauncherResultItem item)
    {
        if (string.IsNullOrWhiteSpace(item.Id)) return;
        lock (_usage)
        {
            _usage.GlobalCounts[item.Id] = _usage.GlobalCounts.GetValueOrDefault(item.Id) + 1;
            string qKey = FoldVietnamese(query).Trim();
            if (qKey.Length >= 1 && qKey.Length <= 40)
            {
                if (!_usage.QueryCounts.TryGetValue(qKey, out var map))
                {
                    map = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
                    _usage.QueryCounts[qKey] = map;
                }
                map[item.Id] = map.GetValueOrDefault(item.Id) + 1;
            }
            if (_usage.QueryCounts.Count > 500)
            {
                var oldest = _usage.QueryCounts.Keys.Take(100).ToList();
                foreach (var k in oldest) _usage.QueryCounts.Remove(k);
            }
        }

        _ = Task.Run(() =>
        {
            try
            {
                Directory.CreateDirectory(AppDataDir);
                string json;
                lock (_usage) json = JsonSerializer.Serialize(_usage);
                File.WriteAllText(UsageFile, json);
            }
            catch { }
        });
    }

    private double GetUsageBoost(string foldedQuery, string itemId)
    {
        if (string.IsNullOrEmpty(itemId)) return 0;
        lock (_usage)
        {
            double boost = 0;
            if (_usage.GlobalCounts.TryGetValue(itemId, out int gCount))
                boost += Math.Min(45, Math.Log2(gCount + 1) * 12);

            if (!string.IsNullOrEmpty(foldedQuery) &&
                _usage.QueryCounts.TryGetValue(foldedQuery, out var map) &&
                map.TryGetValue(itemId, out int qCount))
            {
                boost += Math.Min(90, qCount * 22);
            }
            return boost;
        }
    }

    // MARK: - Indexing & Live FileSystemWatcher

    public Task StartIndexingAsync() => RebuildIndexAsync();

    public Task RebuildIndexAsync()
    {
        if (Interlocked.Exchange(ref _indexingFlag, 1) == 1)
            return Task.CompletedTask;

        return Task.Run(() =>
        {
            try
            {
                var apps = ScanInstalledApps();
                var bookmarks = ScanBrowserBookmarks();
                lock (_indexLock)
                {
                    _apps = apps;
                    _bookmarks = bookmarks;
                }
                IndexUpdated?.Invoke();

                var files = ScanFilesAndFolders(maxItems: 65000);
                lock (_indexLock)
                {
                    _files = files;
                    _liveFiles.Clear();
                }
                SetupFileWatchers();
                IndexUpdated?.Invoke();
            }
            catch { }
            finally
            {
                Interlocked.Exchange(ref _indexingFlag, 0);
            }
        });
    }

    private static List<IndexedEntry> ScanInstalledApps()
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var list = new List<IndexedEntry>();

        string[] startDirs =
        {
            Environment.GetFolderPath(Environment.SpecialFolder.CommonStartMenu),
            Environment.GetFolderPath(Environment.SpecialFolder.StartMenu),
            Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
            Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory)
        };

        foreach (string dir in startDirs.Where(d => !string.IsNullOrWhiteSpace(d) && Directory.Exists(d)))
        {
            try
            {
                foreach (string file in SafeEnumerateFiles(dir, maxDepth: 4))
                {
                    string ext = Path.GetExtension(file);
                    if (!ext.Equals(".lnk", StringComparison.OrdinalIgnoreCase) &&
                        !ext.Equals(".url", StringComparison.OrdinalIgnoreCase))
                        continue;

                    string name = Path.GetFileNameWithoutExtension(file);
                    if (string.IsNullOrWhiteSpace(name) ||
                        name.Contains("Uninstall", StringComparison.OrdinalIgnoreCase) ||
                        name.Contains("Gỡ cài đặt", StringComparison.OrdinalIgnoreCase))
                        continue;

                    if (!seen.Add(name)) continue;
                    list.Add(CreateIndexedEntry(name, file, LauncherResultKind.App, "Ứng dụng Windows", "🚀", DateTime.UtcNow));
                }
            }
            catch { }
        }

        // Scan Registry App Paths (HKLM & HKCU)
        ReadRegistryAppPaths(Registry.LocalMachine, seen, list);
        ReadRegistryAppPaths(Registry.CurrentUser, seen, list);

        return list.OrderBy(a => a.Name, StringComparer.OrdinalIgnoreCase).ToList();
    }

    private static void ReadRegistryAppPaths(RegistryKey root, HashSet<string> seen, List<IndexedEntry> list)
    {
        try
        {
            using var key = root.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths");
            if (key == null) return;
            foreach (string subName in key.GetSubKeyNames())
            {
                try
                {
                    using var sub = key.OpenSubKey(subName);
                    string? rawPath = sub?.GetValue("") as string;
                    if (string.IsNullOrWhiteSpace(rawPath)) continue;
                    string cleanPath = Environment.ExpandEnvironmentVariables(rawPath.Trim().Trim('"'));
                    if (!File.Exists(cleanPath)) continue;
                    string display = Path.GetFileNameWithoutExtension(subName);
                    if (string.IsNullOrWhiteSpace(display) || !seen.Add(display)) continue;
                    list.Add(CreateIndexedEntry(display, cleanPath, LauncherResultKind.App, cleanPath, "🚀", DateTime.UtcNow));
                }
                catch { }
            }
        }
        catch { }
    }

    private static List<IndexedEntry> ScanFilesAndFolders(int maxItems)
    {
        var results = new List<IndexedEntry>(4096);
        var visited = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        // Priority 1: User personal directories (deep scan)
        var userRoots = new[]
        {
            Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
            Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads"),
            Environment.GetFolderPath(Environment.SpecialFolder.MyPictures),
            Environment.GetFolderPath(Environment.SpecialFolder.MyVideos),
            Environment.GetFolderPath(Environment.SpecialFolder.MyMusic)
        };

        foreach (string root in userRoots)
        {
            if (string.IsNullOrWhiteSpace(root) || !Directory.Exists(root)) continue;
            ScanDirectoryBreadthFirst(root, maxDepth: 6, maxItems, visited, results);
            if (results.Count >= maxItems) return results;
        }

        // Priority 2: Top-level non-system folders on fixed drives (e.g., D:\Projects, E:\Work)
        try
        {
            foreach (var drive in DriveInfo.GetDrives())
            {
                if (!drive.IsReady || drive.DriveType != DriveType.Fixed) continue;
                string rootPath = drive.RootDirectory.FullName;
                bool isSystemDrive = rootPath.Equals(Path.GetPathRoot(Environment.SystemDirectory), StringComparison.OrdinalIgnoreCase);
                ScanDirectoryBreadthFirst(rootPath, maxDepth: isSystemDrive ? 2 : 4, maxItems, visited, results);
                if (results.Count >= maxItems) break;
            }
        }
        catch { }

        return results;
    }

    private static void ScanDirectoryBreadthFirst(
        string root, int maxDepth, int maxItems, HashSet<string> visited, List<IndexedEntry> results)
    {
        var queue = new Queue<(string Dir, int Depth)>();
        queue.Enqueue((root, 0));

        while (queue.Count > 0 && results.Count < maxItems)
        {
            var (dir, depth) = queue.Dequeue();
            if (!visited.Add(dir)) continue;

            IEnumerable<string> entries;
            try
            {
                entries = Directory.EnumerateFileSystemEntries(dir);
            }
            catch
            {
                continue;
            }

            foreach (string entry in entries)
            {
                if (results.Count >= maxItems) break;
                string name = Path.GetFileName(entry);
                if (string.IsNullOrEmpty(name) || name.StartsWith('.')) continue;

                try
                {
                    var attrs = File.GetAttributes(entry);
                    if ((attrs & FileAttributes.System) != 0) continue;
                    bool isDir = (attrs & FileAttributes.Directory) != 0;

                    if (isDir)
                    {
                        if (SkippedDirectoryNames.Contains(name)) continue;
                        if ((attrs & FileAttributes.ReparsePoint) != 0) continue;

                        results.Add(CreateIndexedEntry(
                            name, entry, LauncherResultKind.Folder,
                            Path.GetDirectoryName(entry) ?? entry, "📁",
                            Directory.GetLastWriteTimeUtc(entry)));

                        if (depth < maxDepth)
                            queue.Enqueue((entry, depth + 1));
                    }
                    else
                    {
                        if (name.Equals("desktop.ini", StringComparison.OrdinalIgnoreCase) ||
                            name.Equals("thumbs.db", StringComparison.OrdinalIgnoreCase))
                            continue;

                        results.Add(CreateIndexedEntry(
                            name, entry, LauncherResultKind.File,
                            Path.GetDirectoryName(entry) ?? entry,
                            IconForExtension(Path.GetExtension(entry)),
                            File.GetLastWriteTimeUtc(entry)));
                    }
                }
                catch { }
            }
        }
    }

    private static IEnumerable<string> SafeEnumerateFiles(string root, int maxDepth)
    {
        var stack = new Stack<(string Dir, int Depth)>();
        stack.Push((root, 0));
        while (stack.Count > 0)
        {
            var (dir, depth) = stack.Pop();
            string[] files;
            try { files = Directory.GetFiles(dir); } catch { continue; }
            foreach (var f in files) yield return f;

            if (depth >= maxDepth) continue;
            string[] subDirs;
            try { subDirs = Directory.GetDirectories(dir); } catch { continue; }
            foreach (var sd in subDirs)
            {
                if (!SkippedDirectoryNames.Contains(Path.GetFileName(sd)))
                    stack.Push((sd, depth + 1));
            }
        }
    }

    private static List<IndexedEntry> ScanBrowserBookmarks()
    {
        var results = new List<IndexedEntry>();
        var seenUrls = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);

        var browserRoots = new (string Label, string BasePath)[]
        {
            ("Edge", Path.Combine(localAppData, "Microsoft", "Edge", "User Data")),
            ("Chrome", Path.Combine(localAppData, "Google", "Chrome", "User Data")),
            ("Cốc Cốc", Path.Combine(localAppData, "CocCoc", "Browser", "User Data")),
            ("Brave", Path.Combine(localAppData, "BraveSoftware", "Brave-Browser", "User Data")),
            ("Vivaldi", Path.Combine(localAppData, "Vivaldi", "User Data"))
        };

        foreach (var (browserLabel, baseDir) in browserRoots)
        {
            if (!Directory.Exists(baseDir)) continue;
            var profileDirs = new List<string>();
            string defDir = Path.Combine(baseDir, "Default");
            if (Directory.Exists(defDir)) profileDirs.Add(defDir);
            try
            {
                profileDirs.AddRange(Directory.GetDirectories(baseDir, "Profile *"));
            }
            catch { }

            foreach (string profileDir in profileDirs)
            {
                string bookmarkFile = Path.Combine(profileDir, "Bookmarks");
                if (!File.Exists(bookmarkFile)) continue;
                try
                {
                    using var doc = JsonDocument.Parse(File.ReadAllText(bookmarkFile));
                    if (!doc.RootElement.TryGetProperty("roots", out var roots)) continue;
                    foreach (var prop in roots.EnumerateObject())
                    {
                        TraverseBookmarkNode(prop.Value, browserLabel, seenUrls, results);
                    }
                }
                catch { }
            }
        }

        return results;
    }

    private static void TraverseBookmarkNode(JsonElement node, string browserLabel, HashSet<string> seenUrls, List<IndexedEntry> results)
    {
        if (node.ValueKind != JsonValueKind.Object) return;
        string? type = node.TryGetProperty("type", out var tProp) ? tProp.GetString() : null;

        if (string.Equals(type, "url", StringComparison.OrdinalIgnoreCase))
        {
            string? name = node.TryGetProperty("name", out var nProp) ? nProp.GetString() : null;
            string? url = node.TryGetProperty("url", out var uProp) ? uProp.GetString() : null;
            if (!string.IsNullOrWhiteSpace(name) && !string.IsNullOrWhiteSpace(url) &&
                (url.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || url.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) &&
                seenUrls.Add(url))
            {
                results.Add(CreateIndexedEntry(
                    name.Trim(), url, LauncherResultKind.Bookmark,
                    $"{browserLabel} • {url}", "🔖", DateTime.UtcNow));
            }
        }

        if (node.TryGetProperty("children", out var children) && children.ValueKind == JsonValueKind.Array)
        {
            foreach (var child in children.EnumerateArray())
                TraverseBookmarkNode(child, browserLabel, seenUrls, results);
        }
    }

    private void SetupFileWatchers()
    {
        DisposeWatchers();
        string[] watchDirs =
        {
            Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
            Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads"),
            Environment.GetFolderPath(Environment.SpecialFolder.MyPictures),
            Environment.GetFolderPath(Environment.SpecialFolder.MyVideos)
        };

        foreach (string dir in watchDirs.Where(d => !string.IsNullOrWhiteSpace(d) && Directory.Exists(d)))
        {
            try
            {
                var fsw = new FileSystemWatcher(dir)
                {
                    IncludeSubdirectories = true,
                    NotifyFilter = NotifyFilters.FileName | NotifyFilters.DirectoryName,
                    EnableRaisingEvents = true
                };
                fsw.Created += (s, e) => OnFsAdded(e.FullPath);
                fsw.Deleted += (s, e) => _liveFiles.TryRemove(e.FullPath, out _);
                fsw.Renamed += (s, e) =>
                {
                    _liveFiles.TryRemove(e.OldFullPath, out _);
                    OnFsAdded(e.FullPath);
                };
                _watchers.Add(fsw);
            }
            catch { }
        }
    }

    private void OnFsAdded(string fullPath)
    {
        try
        {
            string name = Path.GetFileName(fullPath);
            if (string.IsNullOrEmpty(name) || name.StartsWith('.')) return;
            bool isDir = Directory.Exists(fullPath);
            if (!isDir && !File.Exists(fullPath)) return;
            if (isDir && SkippedDirectoryNames.Contains(name)) return;

            var entry = CreateIndexedEntry(
                name, fullPath,
                isDir ? LauncherResultKind.Folder : LauncherResultKind.File,
                Path.GetDirectoryName(fullPath) ?? fullPath,
                isDir ? "📁" : IconForExtension(Path.GetExtension(fullPath)),
                DateTime.UtcNow);
            _liveFiles[fullPath] = entry;
        }
        catch { }
    }

    private static IndexedEntry CreateIndexedEntry(
        string name, string fullPath, LauncherResultKind kind, string subtitle, string glyph, DateTime modifiedUtc)
    {
        string folded = FoldVietnamese(name);
        return new IndexedEntry
        {
            Name = name,
            FoldedName = folded,
            Initials = ExtractInitials(folded),
            FullPath = fullPath,
            FoldedPath = FoldVietnamese(fullPath),
            Extension = kind == LauncherResultKind.File ? Path.GetExtension(fullPath).ToLowerInvariant() : "",
            Subtitle = subtitle,
            IconGlyph = glyph,
            Kind = kind,
            LastModifiedUtc = modifiedUtc
        };
    }

    // MARK: - Built-in System Actions & Windows Settings

    private void BuildSystemActions()
    {
        _systemActions = new List<LauncherResultItem>
        {
            MakeAction("act_lock", "Khóa màn hình (Lock)", "Khóa máy Windows ngay lập tức", "🔒", false,
                () => RunProcess("rundll32.exe", "user32.dll,LockWorkStation")),
            MakeAction("act_sleep_disp", "Tắt màn hình (Sleep Display)", "Tắt màn hình tiết kiệm điện, máy vẫn chạy", "🌙", false,
                () => StartupAndCleanerService.SleepDisplay()),
            MakeAction("act_sleep", "Ngủ máy (Sleep)", "Đưa Windows vào chế độ Sleep", "💤", true,
                () => SetSuspendState(false, false, false)),
            MakeAction("act_restart", "Khởi động lại (Restart)", "Khởi động lại Windows", "🔄", true,
                () => RunProcess("shutdown.exe", "/r /t 0")),
            MakeAction("act_shutdown", "Tắt máy (Shut Down)", "Tắt nguồn Windows hoàn toàn", "⏻", true,
                () => RunProcess("shutdown.exe", "/s /t 0")),
            MakeAction("act_signout", "Đăng xuất (Sign Out)", "Đăng xuất tài khoản Windows hiện tại", "🚪", true,
                () => RunProcess("shutdown.exe", "/l")),
            MakeAction("act_recycle", "Dọn sạch Thùng rác (Empty Recycle Bin)", "Xóa vĩnh viễn toàn bộ tệp trong Recycle Bin", "🗑", true,
                () => SHEmptyRecycleBin(IntPtr.Zero, null, SHERB_NOCONFIRMATION | SHERB_NOPROGRESSUI | SHERB_NOSOUND)),

            MakeAction("act_annotate", "Chụp màn hình & Vẽ chú thích (Screenshot Annotate)", "Mở công cụ chụp vùng & vẽ/che mờ của SkyMyMac", "📸", false,
                () => OpenScreenshotAnnotatorCallback?.Invoke()),
            MakeAction("act_acr_xmp", "Lưu XMP Camera Raw (Không cần Done)", "Ctrl+A → Export Settings to XMP → Ctrl+Shift+A cho Adobe Camera Raw", "📷", false,
                () => SaveCameraRawXmpCallback?.Invoke()),
            MakeAction("act_skyai", "Mở trợ lý SkyAI (Dynamic Island)", "Hỏi AI, nhìn màn hình, tóm tắt & dịch nhanh", "✨", false,
                () => OpenSkyAiCallback?.Invoke()),
            MakeAction("act_skymymac", "Mở bảng điều khiển SkyMyMac", "Hiện cửa sổ chính SkyMyMac for Windows", "⚡", false,
                () => OpenMainWindowCallback?.Invoke()),

            MakeAction("act_flushdns", "Làm sạch DNS (Flush DNS)", "ipconfig /flushdns — sửa lỗi mạng & áp dụng AdBlock", "🌐", false,
                () => { StartupAndCleanerService.FlushDns(); NotifyBannerCallback?.Invoke("🌐 Đã làm sạch bộ nhớ đệm DNS"); }),
            MakeAction("act_explorer", "Khởi động lại Explorer (Restart Explorer)", "Làm mới thanh Taskbar và File Explorer", "↻", false,
                () => StartupAndCleanerService.RestartExplorer()),
            MakeAction("act_hidden", "Hiện / Ẩn tệp ẩn hệ thống (Toggle Hidden Files)", "Chuyển đổi hiển thị file ẩn trong File Explorer", "👁", false,
                () => { bool shown = StartupAndCleanerService.ToggleHiddenFiles(); NotifyBannerCallback?.Invoke(shown ? "👁 Đã bật hiện tệp ẩn" : "👁 Đã ẩn lại tệp ẩn"); }),
            MakeAction("act_ram", "Tối ưu & Giải phóng RAM (Optimize Memory)", "Dọn Working Set các tiến trình đang chạy", "⚡", false,
                () => { var (_, mb) = StartupAndCleanerService.OptimizeRamWorkingSet(); NotifyBannerCallback?.Invoke($"⚡ Đã giải phóng {mb:F0} MB RAM"); }),

            MakeAction("act_taskmgr", "Trình quản lý tác vụ (Task Manager)", "taskmgr — xem CPU, RAM, GPU, tiến trình", "📊", false,
                () => ShellOpen("taskmgr.exe")),
            MakeAction("act_cmd", "Mở Command Prompt (cmd)", "Cửa sổ dòng lệnh Windows", "⌨", false,
                () => ShellOpen("cmd.exe")),
            MakeAction("act_pwsh", "Mở Windows PowerShell", "Cửa sổ PowerShell", "💻", false,
                () => ShellOpen("powershell.exe")),
            MakeAction("act_control", "Bảng điều khiển (Control Panel)", "Mở Windows Control Panel cổ điển", "🛠", false,
                () => ShellOpen("control.exe")),

            // Windows Settings shortcuts (ms-settings:)
            MakeAction("set_display", "Cài đặt Màn hình (Display Settings)", "ms-settings:display — độ phân giải, tần số quét, HDR", "🖥", false,
                () => ShellOpen("ms-settings:display")),
            MakeAction("set_wifi", "Cài đặt Wi-Fi & Mạng (Network Settings)", "ms-settings:network-wifi", "📶", false,
                () => ShellOpen("ms-settings:network-wifi")),
            MakeAction("set_bt", "Cài đặt Bluetooth & Thiết bị", "ms-settings:bluetooth", "🎧", false,
                () => ShellOpen("ms-settings:bluetooth")),
            MakeAction("set_sound", "Cài đặt Âm thanh (Sound Settings)", "ms-settings:sound", "🔊", false,
                () => ShellOpen("ms-settings:sound")),
            MakeAction("set_apps", "Quản lý Ứng dụng đã cài (Installed Apps)", "ms-settings:appsfeatures", "📦", false,
                () => ShellOpen("ms-settings:appsfeatures")),
            MakeAction("set_update", "Windows Update", "ms-settings:windowsupdate", "⬇", false,
                () => ShellOpen("ms-settings:windowsupdate")),
            MakeAction("set_storage", "Quản lý Bộ nhớ (Storage Settings)", "ms-settings:storagesense", "💾", false,
                () => ShellOpen("ms-settings:storagesense")),
            MakeAction("set_startup", "Ứng dụng Khởi động (Startup Apps)", "ms-settings:startupapps", "🚀", false,
                () => ShellOpen("ms-settings:startupapps")),
            MakeAction("set_privacy", "Quyền riêng tư & Bảo mật (Privacy & Security)", "ms-settings:privacy", "🛡", false,
                () => ShellOpen("ms-settings:privacy")),
            MakeAction("set_battery", "Pin & Nguồn (Power & Battery)", "ms-settings:powersleep", "🔋", false,
                () => ShellOpen("ms-settings:powersleep"))
        };
    }

    private static LauncherResultItem MakeAction(string id, string title, string sub, string glyph, bool dangerous, Action act) => new()
    {
        Id = id,
        Title = title,
        Subtitle = sub,
        PathOrTarget = id,
        IconGlyph = glyph,
        BadgeText = dangerous ? "Hệ thống • Xác nhận" : "Lệnh nhanh",
        Kind = LauncherResultKind.Action,
        IsDangerous = dangerous,
        CustomAction = act
    };

    // MARK: - Search Entrypoint

    public static bool IsContentSearchQuery(string rawQuery)
    {
        string q = rawQuery.TrimStart();
        return q.StartsWith("in:", StringComparison.OrdinalIgnoreCase)
            || q.StartsWith("nd:", StringComparison.OrdinalIgnoreCase)
            || q.StartsWith("text:", StringComparison.OrdinalIgnoreCase)
            || q.StartsWith("content:", StringComparison.OrdinalIgnoreCase);
    }

    public List<LauncherResultItem> Search(
        string rawQuery, LauncherMode mode, ClipboardHistoryService clipboardSvc, int maxResults = 30)
    {
        string trimmed = rawQuery.Trim();

        // Empty query -> show selected quick mode
        if (string.IsNullOrEmpty(trimmed))
            return GetEmptyModeResults(mode, clipboardSvc, maxResults);

        var results = new List<LauncherResultItem>();

        // 1. Direct Path Navigation (C:\, D:\Projects, %appdata%, ~\Downloads)
        if (TryBrowseDirectPath(trimmed, out var pathResults))
            return pathResults;

        // 2. Web Search Keywords (yt, gg/g, maps, wiki, gh, tr, gpt, npm)
        if (TryMatchWebKeyword(trimmed, out var webItem))
            results.Add(webItem);

        // 3. Direct URL (https://..., www.example.com, domain.com/...)
        if (TryMatchDirectUrl(trimmed, out var urlItem))
            results.Add(urlItem);

        // 4. Built-in Base Converter / Unit Converter / Math Calculator
        if (TryEvaluateBaseConversion(trimmed, out var baseItems))
            results.AddRange(baseItems);
        else if (TryEvaluateUnitConversion(trimmed, out var unitItem))
            results.Add(unitItem);
        else if (TryEvaluateMath(trimmed, out var mathItem))
            results.Add(mathItem);

        // 5. Clipboard mode filter if user explicitly chose Clipboard mode
        if (mode == LauncherMode.Clipboard)
        {
            var clips = SearchClipboard(trimmed, clipboardSvc, 12);
            results.AddRange(clips);
        }

        // 6. Extract dotted extension filters (e.g., "report .pdf", ".docx .xlsx")
        var (cleanQuery, extFilters) = ExtractExtensionFilters(trimmed);
        string foldedQuery = FoldVietnamese(cleanQuery);
        string[] tokens = foldedQuery.Split(' ', StringSplitOptions.RemoveEmptyEntries);

        // 7. Score System Actions, Apps, Bookmarks, Files/Folders
        if (extFilters.Count == 0 && tokens.Length > 0)
        {
            foreach (var act in _systemActions)
            {
                double s = ScoreText(FoldVietnamese(act.Title), ExtractInitials(FoldVietnamese(act.Title)), FoldVietnamese(act.Subtitle), foldedQuery, tokens);
                if (s > 0)
                {
                    results.Add(new LauncherResultItem
                    {
                        Id = act.Id,
                        Title = act.Title,
                        Subtitle = act.Subtitle,
                        PathOrTarget = act.PathOrTarget,
                        IconGlyph = act.IconGlyph,
                        BadgeText = act.BadgeText,
                        Kind = act.Kind,
                        IsDangerous = act.IsDangerous,
                        CustomAction = act.CustomAction,
                        Score = s + 25 + GetUsageBoost(foldedQuery, act.Id)
                    });
                }
            }
        }

        List<IndexedEntry> appsSnap;
        List<IndexedEntry> filesSnap;
        List<IndexedEntry> bookmarksSnap;
        lock (_indexLock)
        {
            appsSnap = _apps;
            filesSnap = _files;
            bookmarksSnap = _bookmarks;
        }

        if (extFilters.Count == 0 && tokens.Length > 0)
        {
            foreach (var app in appsSnap)
            {
                double s = ScoreEntry(app, foldedQuery, tokens);
                if (s > 0)
                {
                    results.Add(ToResultItem(app, s + 40 + GetUsageBoost(foldedQuery, app.FullPath), "Ứng dụng"));
                }
            }

            foreach (var bm in bookmarksSnap)
            {
                double s = ScoreEntry(bm, foldedQuery, tokens);
                if (s > 0)
                {
                    results.Add(ToResultItem(bm, s + 10 + GetUsageBoost(foldedQuery, bm.FullPath), "Bookmark"));
                }
            }
        }

        // Files & folders (supports pure extension search like ".pdf" as well as "report .pdf")
        if (tokens.Length > 0 || extFilters.Count > 0)
        {
            void ScoreFileList(IEnumerable<IndexedEntry> source)
            {
                foreach (var entry in source)
                {
                    if (extFilters.Count > 0)
                    {
                        if (entry.Kind != LauncherResultKind.File || !extFilters.Contains(entry.Extension))
                            continue;
                    }

                    double s;
                    if (tokens.Length == 0)
                    {
                        // Extension-only query -> rank by recency
                        double ageDays = Math.Max(0, (DateTime.UtcNow - entry.LastModifiedUtc).TotalDays);
                        s = 80.0 / (1.0 + ageDays * 0.15);
                    }
                    else
                    {
                        s = ScoreEntry(entry, foldedQuery, tokens);
                    }

                    if (s > 0)
                    {
                        string badge = entry.Kind == LauncherResultKind.Folder
                            ? "Thư mục"
                            : (string.IsNullOrEmpty(entry.Extension) ? "Tệp" : entry.Extension.TrimStart('.').ToUpperInvariant());
                        results.Add(ToResultItem(entry, s + GetUsageBoost(foldedQuery, entry.FullPath), badge));
                    }
                }
            }

            ScoreFileList(_liveFiles.Values);
            ScoreFileList(filesSnap);
        }

        var ordered = results
            .OrderByDescending(r => r.Score)
            .GroupBy(r => r.Id, StringComparer.OrdinalIgnoreCase)
            .Select(g => g.First())
            .Take(maxResults)
            .ToList();

        // Fallback Google web search at the bottom when query isn't already a web shortcut
        if (ordered.All(r => r.Kind != LauncherResultKind.Web) && trimmed.Length >= 2)
        {
            ordered.Add(new LauncherResultItem
            {
                Id = "web_google_fallback:" + trimmed,
                Title = $"Tìm \"{trimmed}\" trên Google",
                Subtitle = "Mở trình duyệt mặc định với Google Search",
                PathOrTarget = "https://www.google.com/search?q=" + Uri.EscapeDataString(trimmed),
                CopyValue = "https://www.google.com/search?q=" + Uri.EscapeDataString(trimmed),
                IconGlyph = "🌐",
                BadgeText = "Web",
                Kind = LauncherResultKind.Web,
                Score = 1
            });
        }

        return ordered;
    }

    // MARK: - On-Demand Content Search (in: / nd: / text: / content:)

    public Task<List<LauncherResultItem>> SearchFileContentsAsync(string rawQuery, CancellationToken ct)
    {
        return Task.Run(() =>
        {
            var results = new List<LauncherResultItem>();
            string q = rawQuery.Trim();
            int colonIdx = q.IndexOf(':');
            if (colonIdx < 0) return results;
            string body = q[(colonIdx + 1)..].Trim();
            if (body.Length < 2) return results;

            // Optional folder filter: "--in <folder>"
            string? customFolder = null;
            int inFlag = body.IndexOf("--in ", StringComparison.OrdinalIgnoreCase);
            if (inFlag >= 0)
            {
                string folderPart = body[(inFlag + 5)..].Trim().Trim('"');
                body = body[..inFlag].Trim();
                string expanded = ExpandUserPath(folderPart);
                if (Directory.Exists(expanded)) customFolder = expanded;
            }

            if (body.Length < 2) return results;
            string needleFolded = FoldVietnamese(body);

            var roots = customFolder != null
                ? new[] { customFolder }
                : new[]
                {
                    Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
                    Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                    Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads")
                };

            var sw = Stopwatch.StartNew();
            const int maxMatches = 20;
            const long maxBytes = 8 * 1024 * 1024; // 8 MB

            foreach (string root in roots.Where(r => !string.IsNullOrWhiteSpace(r) && Directory.Exists(r)))
            {
                foreach (string file in SafeEnumerateFiles(root, maxDepth: 5))
                {
                    if (ct.IsCancellationRequested || sw.ElapsedMilliseconds > 2500 || results.Count >= maxMatches)
                        return results;

                    string ext = Path.GetExtension(file);
                    bool isPlain = PlainTextExtensions.Contains(ext);
                    bool isOffice = OfficeXmlExtensions.Contains(ext);
                    if (!isPlain && !isOffice) continue;

                    try
                    {
                        var fi = new FileInfo(file);
                        if (fi.Length == 0 || fi.Length > maxBytes) continue;

                        string? snippet = isPlain
                            ? FindSnippetInTextFile(file, needleFolded)
                            : FindSnippetInOfficeFile(file, needleFolded);

                        if (snippet != null)
                        {
                            results.Add(new LauncherResultItem
                            {
                                Id = file,
                                Title = Path.GetFileName(file),
                                Subtitle = $"{snippet}  •  {Path.GetDirectoryName(file)}",
                                PathOrTarget = file,
                                CopyValue = file,
                                IconGlyph = IconForExtension(ext),
                                BadgeText = $"Nội dung {ext.TrimStart('.').ToUpperInvariant()}",
                                Kind = LauncherResultKind.File,
                                Score = 200
                            });
                        }
                    }
                    catch { }
                }
            }

            return results;
        }, ct);
    }

    private static string? FindSnippetInTextFile(string filePath, string needleFolded)
    {
        using var sr = new StreamReader(filePath, Encoding.UTF8, detectEncodingFromByteOrderMarks: true);
        int lineNum = 0;
        string? line;
        while ((line = sr.ReadLine()) != null && lineNum < 4000)
        {
            lineNum++;
            if (line.Length == 0) continue;
            string folded = FoldVietnamese(line);
            if (folded.Contains(needleFolded, StringComparison.Ordinal))
            {
                string clean = line.Trim();
                if (clean.Length > 90) clean = clean[..90] + "…";
                return $"Dòng {lineNum}: {clean}";
            }
        }
        return null;
    }

    private static string? FindSnippetInOfficeFile(string filePath, string needleFolded)
    {
        using var zip = ZipFile.OpenRead(filePath);
        foreach (var entry in zip.Entries)
        {
            string fullName = entry.FullName.ToLowerInvariant();
            bool relevant = fullName == "word/document.xml"
                || fullName == "xl/sharedstrings.xml"
                || (fullName.StartsWith("ppt/slides/slide") && fullName.EndsWith(".xml"));
            if (!relevant || entry.Length > 6 * 1024 * 1024) continue;

            using var stream = entry.Open();
            var xdoc = XDocument.Load(stream);
            string text = string.Concat(xdoc.DescendantNodes().OfType<XText>().Select(t => t.Value + " "));
            string folded = FoldVietnamese(text);
            int idx = folded.IndexOf(needleFolded, StringComparison.Ordinal);
            if (idx >= 0)
            {
                int start = Math.Max(0, idx - 25);
                int len = Math.Min(text.Length - start, 95);
                string snippet = text.Substring(start, Math.Max(0, len)).Replace('\r', ' ').Replace('\n', ' ').Trim();
                return $"…{snippet}…";
            }
        }
        return null;
    }

    // MARK: - Empty Modes (Ctrl+1..4)

    private List<LauncherResultItem> GetEmptyModeResults(LauncherMode mode, ClipboardHistoryService clipboardSvc, int maxResults)
    {
        switch (mode)
        {
            case LauncherMode.Apps:
            {
                List<IndexedEntry> appsSnap;
                lock (_indexLock) appsSnap = _apps;
                return appsSnap
                    .Select(a => ToResultItem(a, 100 + GetUsageBoost("", a.FullPath), "Ứng dụng"))
                    .OrderByDescending(r => r.Score)
                    .ThenBy(r => r.Title, StringComparer.OrdinalIgnoreCase)
                    .Take(maxResults)
                    .ToList();
            }

            case LauncherMode.RecentFiles:
                return GetRecentWindowsFiles(maxResults);

            case LauncherMode.Actions:
                return _systemActions
                    .Select(a => new LauncherResultItem
                    {
                        Id = a.Id,
                        Title = a.Title,
                        Subtitle = a.Subtitle,
                        PathOrTarget = a.PathOrTarget,
                        IconGlyph = a.IconGlyph,
                        BadgeText = a.BadgeText,
                        Kind = a.Kind,
                        IsDangerous = a.IsDangerous,
                        CustomAction = a.CustomAction,
                        Score = 100 + GetUsageBoost("", a.Id)
                    })
                    .OrderByDescending(r => r.Score)
                    .Take(maxResults)
                    .ToList();

            case LauncherMode.Clipboard:
                return SearchClipboard("", clipboardSvc, maxResults);

            default:
                return new List<LauncherResultItem>();
        }
    }

    private static List<LauncherResultItem> GetRecentWindowsFiles(int maxResults)
    {
        var list = new List<LauncherResultItem>();
        string recentDir = Environment.GetFolderPath(Environment.SpecialFolder.Recent);
        if (string.IsNullOrWhiteSpace(recentDir) || !Directory.Exists(recentDir)) return list;

        try
        {
            var files = new DirectoryInfo(recentDir)
                .EnumerateFiles("*.lnk")
                .OrderByDescending(f => f.LastWriteTimeUtc)
                .Take(maxResults * 2);

            foreach (var f in files)
            {
                if (list.Count >= maxResults) break;
                string displayName = Path.GetFileNameWithoutExtension(f.Name);
                if (string.IsNullOrWhiteSpace(displayName)) continue;
                string ext = Path.GetExtension(displayName);
                list.Add(new LauncherResultItem
                {
                    Id = f.FullName,
                    Title = displayName,
                    Subtitle = $"Mở gần đây • {f.LastWriteTime:dd/MM HH:mm}",
                    PathOrTarget = f.FullName,
                    CopyValue = f.FullName,
                    IconGlyph = string.IsNullOrEmpty(ext) ? "📁" : IconForExtension(ext),
                    BadgeText = "Gần đây",
                    Kind = LauncherResultKind.File,
                    Score = 100
                });
            }
        }
        catch { }

        return list;
    }

    private static List<LauncherResultItem> SearchClipboard(string query, ClipboardHistoryService clipboardSvc, int maxResults)
    {
        return clipboardSvc.Filter(query).Take(maxResults).Select(item => new LauncherResultItem
        {
            Id = "clip:" + item.Id,
            Title = item.PreviewTitle,
            Subtitle = $"{(item.IsPinned ? "📌 Đã ghim • " : "")}Lưu lúc {item.TimeLabel} — Enter để dán/chép lại",
            PathOrTarget = item.Text,
            CopyValue = item.Text,
            IconGlyph = item.IsImage ? "🖼" : (item.IsPinned ? "📌" : "📋"),
            BadgeText = item.IsImage ? "Ảnh" : "Clipboard",
            Kind = LauncherResultKind.Clipboard,
            ClipboardItem = item,
            Score = item.IsPinned ? 140 : 110
        }).ToList();
    }

    // MARK: - Direct Path Navigation

    private static bool TryBrowseDirectPath(string input, out List<LauncherResultItem> results)
    {
        results = new List<LauncherResultItem>();
        bool looksLikePath =
            (input.Length >= 2 && char.IsLetter(input[0]) && input[1] == ':')
            || input.StartsWith(@"\\", StringComparison.Ordinal)
            || input.StartsWith("~", StringComparison.Ordinal)
            || (input.StartsWith("%", StringComparison.Ordinal) && input.IndexOf('%', 1) > 1);

        if (!looksLikePath) return false;

        string expanded = ExpandUserPath(input);
        string dirToList;
        string filterPrefix = "";

        if (Directory.Exists(expanded))
        {
            dirToList = expanded;
        }
        else
        {
            string? parent = Path.GetDirectoryName(expanded);
            if (string.IsNullOrWhiteSpace(parent) || !Directory.Exists(parent))
                return false;
            dirToList = parent;
            filterPrefix = FoldVietnamese(Path.GetFileName(expanded));
        }

        // First item: open this folder itself
        if (string.IsNullOrEmpty(filterPrefix))
        {
            results.Add(new LauncherResultItem
            {
                Id = "open_dir:" + dirToList,
                Title = $"Mở thư mục {dirToList}",
                Subtitle = "Enter để mở trong File Explorer",
                PathOrTarget = dirToList,
                CopyValue = dirToList,
                IconGlyph = "📂",
                BadgeText = "Thư mục",
                Kind = LauncherResultKind.Folder,
                Score = 500
            });
        }

        try
        {
            foreach (string entry in Directory.EnumerateFileSystemEntries(dirToList))
            {
                string name = Path.GetFileName(entry);
                if (!string.IsNullOrEmpty(filterPrefix) &&
                    !FoldVietnamese(name).Contains(filterPrefix, StringComparison.Ordinal))
                    continue;

                bool isDir = Directory.Exists(entry);
                results.Add(new LauncherResultItem
                {
                    Id = entry,
                    Title = name,
                    Subtitle = entry,
                    PathOrTarget = entry,
                    CopyValue = entry,
                    IconGlyph = isDir ? "📁" : IconForExtension(Path.GetExtension(entry)),
                    BadgeText = isDir ? "Thư mục" : Path.GetExtension(entry).TrimStart('.').ToUpperInvariant(),
                    Kind = isDir ? LauncherResultKind.Folder : LauncherResultKind.File,
                    Score = isDir ? 300 : 250
                });
                if (results.Count >= 40) break;
            }
        }
        catch { }

        return true;
    }

    private static string ExpandUserPath(string raw)
    {
        string p = raw.Trim().Trim('"');
        if (p.StartsWith("~", StringComparison.Ordinal))
        {
            string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            p = p.Length == 1 ? home : Path.Combine(home, p[1..].TrimStart('\\', '/'));
        }
        p = Environment.ExpandEnvironmentVariables(p);
        if (p.Length == 2 && p[1] == ':') p += @"\";
        return p.Replace('/', '\\');
    }

    // MARK: - Web Keywords & Direct URL

    private static bool TryMatchWebKeyword(string input, out LauncherResultItem item)
    {
        item = null!;
        int sp = input.IndexOf(' ');
        if (sp <= 0 || sp >= input.Length - 1) return false;
        string kw = input[..sp].ToLowerInvariant();
        string q = input[(sp + 1)..].Trim();
        if (string.IsNullOrEmpty(q)) return false;

        (string Name, string Glyph, string Url)? spec = kw switch
        {
            "yt" or "youtube" => ("YouTube", "▶", "https://www.youtube.com/results?search_query=" + Uri.EscapeDataString(q)),
            "g" or "gg" or "google" => ("Google", "🔍", "https://www.google.com/search?q=" + Uri.EscapeDataString(q)),
            "maps" or "map" => ("Google Maps", "🗺", "https://www.google.com/maps/search/" + Uri.EscapeDataString(q)),
            "wiki" => ("Wikipedia", "📚", "https://vi.wikipedia.org/w/index.php?search=" + Uri.EscapeDataString(q)),
            "gh" or "github" => ("GitHub", "🐙", "https://github.com/search?q=" + Uri.EscapeDataString(q)),
            "tr" or "dich" => ("Google Dịch", "🌐", "https://translate.google.com/?sl=auto&tl=vi&text=" + Uri.EscapeDataString(q)),
            "gpt" => ("ChatGPT", "🤖", "https://chatgpt.com/?q=" + Uri.EscapeDataString(q)),
            "npm" => ("NPM", "📦", "https://www.npmjs.com/search?q=" + Uri.EscapeDataString(q)),
            _ => null
        };

        if (spec == null) return false;

        item = new LauncherResultItem
        {
            Id = $"web_{kw}:{q}",
            Title = $"Tìm \"{q}\" trên {spec.Value.Name}",
            Subtitle = spec.Value.Url,
            PathOrTarget = spec.Value.Url,
            CopyValue = spec.Value.Url,
            IconGlyph = spec.Value.Glyph,
            BadgeText = spec.Value.Name,
            Kind = LauncherResultKind.Web,
            Score = 950
        };
        return true;
    }

    private static readonly Regex DirectUrlRegex = new(
        @"^(https?://\S+|www\.[a-zA-Z0-9\-]+\.[a-zA-Z]{2,}(\/\S*)?|[a-zA-Z0-9\-]+\.(com|net|org|vn|io|dev|ai|app|edu|gov|co|me)(\/\S*)?)$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static bool TryMatchDirectUrl(string input, out LauncherResultItem item)
    {
        item = null!;
        if (input.Contains(' ') || !DirectUrlRegex.IsMatch(input)) return false;
        string url = input.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                     input.StartsWith("https://", StringComparison.OrdinalIgnoreCase)
            ? input
            : "https://" + input;

        item = new LauncherResultItem
        {
            Id = "url:" + url,
            Title = $"Mở trang web {input}",
            Subtitle = url,
            PathOrTarget = url,
            CopyValue = url,
            IconGlyph = "🌐",
            BadgeText = "URL",
            Kind = LauncherResultKind.Web,
            Score = 920
        };
        return true;
    }

    // MARK: - Calculator, Unit Converter & Number Base Converter

    private static readonly Regex BaseConvertRegex = new(
        @"^\s*(0x[0-9a-f]+|0b[01]+|0o[0-7]+|\d+)\s+(?:to|in|sang|->)\s+(hex|bin|oct|dec)\s*$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static bool TryEvaluateBaseConversion(string input, out List<LauncherResultItem> items)
    {
        items = new List<LauncherResultItem>();
        string s = input.Trim();

        // Explicit conversion: "255 to hex", "0xff to bin"
        var m = BaseConvertRegex.Match(s);
        if (m.Success && TryParseIntegerLiteral(m.Groups[1].Value, out long val))
        {
            string target = m.Groups[2].Value.ToLowerInvariant();
            string formatted = target switch
            {
                "hex" => "0x" + Convert.ToString(val, 16).ToUpperInvariant(),
                "bin" => "0b" + Convert.ToString(val, 2),
                "oct" => "0o" + Convert.ToString(val, 8),
                _ => val.ToString(CultureInfo.InvariantCulture)
            };
            items.Add(MakeCalcItem($"= {formatted}", $"Chuyển đổi hệ cơ số ({s}) — Enter để copy kết quả", formatted, "Hệ số"));
            return true;
        }

        // Literal prefix: "0xff", "0b101010", "0o755"
        if ((s.StartsWith("0x", StringComparison.OrdinalIgnoreCase) ||
             s.StartsWith("0b", StringComparison.OrdinalIgnoreCase) ||
             s.StartsWith("0o", StringComparison.OrdinalIgnoreCase)) &&
            TryParseIntegerLiteral(s, out long litVal))
        {
            string dec = litVal.ToString(CultureInfo.InvariantCulture);
            string hex = "0x" + Convert.ToString(litVal, 16).ToUpperInvariant();
            string bin = "0b" + Convert.ToString(litVal, 2);
            items.Add(MakeCalcItem($"= {dec}", $"DEC: {dec}  •  HEX: {hex}  •  BIN: {bin} — Enter để copy", dec, "Hệ số"));
            return true;
        }

        return false;
    }

    private static bool TryParseIntegerLiteral(string raw, out long value)
    {
        value = 0;
        try
        {
            if (raw.StartsWith("0x", StringComparison.OrdinalIgnoreCase))
            {
                value = Convert.ToInt64(raw[2..], 16);
                return true;
            }
            if (raw.StartsWith("0b", StringComparison.OrdinalIgnoreCase))
            {
                value = Convert.ToInt64(raw[2..], 2);
                return true;
            }
            if (raw.StartsWith("0o", StringComparison.OrdinalIgnoreCase))
            {
                value = Convert.ToInt64(raw[2..], 8);
                return true;
            }
            return long.TryParse(raw, NumberStyles.Integer, CultureInfo.InvariantCulture, out value);
        }
        catch { return false; }
    }

    private static readonly Regex UnitConvertRegex = new(
        @"^\s*([+-]?\d+(?:[.,]\d+)?)\s*([a-zA-Z°]+)\s+(?:to|in|sang|->)\s+([a-zA-Z°]+)\s*$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static bool TryEvaluateUnitConversion(string input, out LauncherResultItem item)
    {
        item = null!;
        var m = UnitConvertRegex.Match(input);
        if (!m.Success) return false;
        if (!double.TryParse(m.Groups[1].Value.Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out double amount))
            return false;

        string from = m.Groups[2].Value.TrimStart('°').ToLowerInvariant();
        string to = m.Groups[3].Value.TrimStart('°').ToLowerInvariant();

        if (!TryConvertUnit(amount, from, to, out double converted, out string prettyUnit))
            return false;

        string formattedNum = Math.Abs(converted - Math.Round(converted)) < 1e-9
            ? Math.Round(converted).ToString("N0", CultureInfo.InvariantCulture)
            : converted.ToString("0.####", CultureInfo.InvariantCulture);

        string fullAnswer = $"{formattedNum} {prettyUnit}";
        item = MakeCalcItem($"= {fullAnswer}", $"Đổi đơn vị: {amount} {from} → {fullAnswer} — Enter để copy", fullAnswer, "Đổi đơn vị");
        return true;
    }

    private static bool TryConvertUnit(double val, string from, string to, out double result, out string unitLabel)
    {
        result = 0;
        unitLabel = to;

        // Temperature
        if (from is "c" or "f" or "k" && to is "c" or "f" or "k")
        {
            double c = from switch
            {
                "f" => (val - 32.0) * 5.0 / 9.0,
                "k" => val - 273.15,
                _ => val
            };
            result = to switch
            {
                "f" => c * 9.0 / 5.0 + 32.0,
                "k" => c + 273.15,
                _ => c
            };
            unitLabel = to == "k" ? "K" : $"°{to.ToUpperInvariant()}";
            return true;
        }

        // Factor-based tables (unit -> multiplier to base unit)
        var tables = new Dictionary<string, double>[]
        {
            // Data (base: Byte, binary 1024)
            new(StringComparer.OrdinalIgnoreCase)
            {
                ["b"] = 1, ["kb"] = 1024, ["mb"] = 1024d * 1024, ["gb"] = 1024d * 1024 * 1024, ["tb"] = 1024d * 1024 * 1024 * 1024
            },
            // Length (base: meter)
            new(StringComparer.OrdinalIgnoreCase)
            {
                ["mm"] = 0.001, ["cm"] = 0.01, ["m"] = 1, ["km"] = 1000,
                ["in"] = 0.0254, ["ft"] = 0.3048, ["yd"] = 0.9144, ["mi"] = 1609.344
            },
            // Mass (base: gram)
            new(StringComparer.OrdinalIgnoreCase)
            {
                ["mg"] = 0.001, ["g"] = 1, ["kg"] = 1000, ["t"] = 1_000_000,
                ["oz"] = 28.349523125, ["lb"] = 453.59237, ["lbs"] = 453.59237
            },
            // Time (base: second)
            new(StringComparer.OrdinalIgnoreCase)
            {
                ["ms"] = 0.001, ["s"] = 1, ["sec"] = 1, ["min"] = 60, ["m"] = 60, ["h"] = 3600, ["hr"] = 3600, ["d"] = 86400, ["w"] = 604800
            }
        };

        foreach (var table in tables)
        {
            if (table.TryGetValue(from, out double fMul) && table.TryGetValue(to, out double tMul))
            {
                result = val * fMul / tMul;
                unitLabel = to.Length <= 2 ? to.ToUpperInvariant() : to;
                return true;
            }
        }
        return false;
    }

    private static bool TryEvaluateMath(string input, out LauncherResultItem item)
    {
        item = null!;
        string expr = input.Trim();
        if (expr.Length < 2) return false;
        // Must contain an operator or math function (avoid evaluating plain numbers like "2026")
        bool hasMathSignal = expr.IndexOfAny(new[] { '+', '-', '*', '/', '^', '%', '(' }) >= 0
            || expr.StartsWith("sqrt", StringComparison.OrdinalIgnoreCase)
            || expr.StartsWith("sin", StringComparison.OrdinalIgnoreCase)
            || expr.StartsWith("cos", StringComparison.OrdinalIgnoreCase)
            || expr.StartsWith("tan", StringComparison.OrdinalIgnoreCase)
            || expr.StartsWith("log", StringComparison.OrdinalIgnoreCase)
            || expr.StartsWith("abs", StringComparison.OrdinalIgnoreCase);

        if (!hasMathSignal) return false;

        // Preprocess "A + B%" -> "A + (A * B / 100)" and standalone "B%" -> "(B / 100)"
        string normalized = Regex.Replace(expr, @"(\d+(?:\.\d+)?)\s*([+\-])\s*(\d+(?:\.\d+)?)%",
            m => $"({m.Groups[1].Value}{m.Groups[2].Value}({m.Groups[1].Value}*{m.Groups[3].Value}/100))");
        normalized = Regex.Replace(normalized, @"(\d+(?:\.\d+)?)%", m => $"({m.Groups[1].Value}/100)");

        var parser = new SafeMathParser(normalized);
        if (!parser.TryEvaluate(out double value) || double.IsNaN(value) || double.IsInfinity(value))
            return false;

        string rawCopy = Math.Abs(value - Math.Round(value)) < 1e-10
            ? Math.Round(value).ToString(CultureInfo.InvariantCulture)
            : value.ToString("0.######", CultureInfo.InvariantCulture);

        string display = Math.Abs(value - Math.Round(value)) < 1e-10
            ? Math.Round(value).ToString("N0", CultureInfo.InvariantCulture)
            : value.ToString("N6", CultureInfo.InvariantCulture).TrimEnd('0').TrimEnd('.');

        item = MakeCalcItem($"= {display}", $"Máy tính: {expr} — Enter để copy kết quả", rawCopy, "Máy tính");
        return true;
    }

    private static LauncherResultItem MakeCalcItem(string title, string sub, string copyVal, string badge) => new()
    {
        Id = "calc:" + copyVal,
        Title = title,
        Subtitle = sub,
        PathOrTarget = copyVal,
        CopyValue = copyVal,
        IconGlyph = "🧮",
        BadgeText = badge,
        Kind = LauncherResultKind.Calculator,
        Score = 1000
    };

    // MARK: - Fuzzy / Vietnamese Accent-Insensitive Scoring

    private static (string CleanQuery, HashSet<string> Extensions) ExtractExtensionFilters(string input)
    {
        var exts = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var remain = new List<string>();
        foreach (string part in input.Split(' ', StringSplitOptions.RemoveEmptyEntries))
        {
            if (part.Length >= 2 && part[0] == '.' && part.Skip(1).All(char.IsLetterOrDigit))
                exts.Add(part.ToLowerInvariant());
            else
                remain.Add(part);
        }
        return (string.Join(' ', remain), exts);
    }

    private static double ScoreEntry(IndexedEntry entry, string foldedQuery, string[] tokens)
    {
        double s = ScoreText(entry.FoldedName, entry.Initials, entry.FoldedPath, foldedQuery, tokens);
        if (s <= 0) return 0;

        // Slight recency boost for recently modified files
        if (entry.Kind is LauncherResultKind.File or LauncherResultKind.Folder)
        {
            double days = Math.Max(0, (DateTime.UtcNow - entry.LastModifiedUtc).TotalDays);
            if (days < 7) s += (7 - days) * 1.5;
        }
        return s;
    }

    private static double ScoreText(string foldedTitle, string initials, string foldedSub, string foldedQuery, string[] tokens)
    {
        if (string.IsNullOrEmpty(foldedQuery)) return 0;

        if (foldedTitle.Equals(foldedQuery, StringComparison.Ordinal))
            return 220;
        if (foldedTitle.StartsWith(foldedQuery, StringComparison.Ordinal))
            return 170 - Math.Min(30, foldedTitle.Length * 0.3);
        if (!string.IsNullOrEmpty(initials) && initials.StartsWith(foldedQuery, StringComparison.Ordinal))
            return 145;
        if (foldedTitle.Contains(foldedQuery, StringComparison.Ordinal))
            return 120 - Math.Min(25, foldedTitle.IndexOf(foldedQuery, StringComparison.Ordinal) * 0.5);

        // Multi-token match across title & subtitle/path
        if (tokens.Length > 1)
        {
            bool allInTitle = true;
            bool allInAny = true;
            foreach (var tok in tokens)
            {
                bool inTitle = foldedTitle.Contains(tok, StringComparison.Ordinal);
                if (!inTitle) allInTitle = false;
                if (!inTitle && !foldedSub.Contains(tok, StringComparison.Ordinal))
                {
                    allInAny = false;
                    break;
                }
            }
            if (allInTitle) return 110;
            if (allInAny) return 75;
        }

        // Subsequence fuzzy match (e.g. "vsc" -> "visual studio code", "sp" -> "spotify")
        if (foldedQuery.Length >= 2 && foldedQuery.Length <= 16)
        {
            int qi = 0;
            int gaps = 0;
            for (int ti = 0; ti < foldedTitle.Length && qi < foldedQuery.Length; ti++)
            {
                if (foldedTitle[ti] == foldedQuery[qi]) qi++;
                else if (qi > 0) gaps++;
            }
            if (qi == foldedQuery.Length)
                return Math.Max(30, 88 - gaps * 1.8);
        }

        // Subtitle/path fallback
        if (tokens.Length == 1 && foldedQuery.Length >= 3 && foldedSub.Contains(foldedQuery, StringComparison.Ordinal))
            return 42;

        return 0;
    }

    public static string FoldVietnamese(string text)
    {
        if (string.IsNullOrEmpty(text)) return "";
        string formD = text.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(formD.Length);
        foreach (char c in formD)
        {
            if (CharUnicodeInfo.GetUnicodeCategory(c) == UnicodeCategory.NonSpacingMark)
                continue;
            if (c == 'đ' || c == 'Đ') sb.Append('d');
            else sb.Append(char.ToLowerInvariant(c));
        }
        return sb.ToString();
    }

    private static string ExtractInitials(string folded)
    {
        if (string.IsNullOrEmpty(folded)) return "";
        var sb = new StringBuilder(12);
        bool takeNext = true;
        foreach (char c in folded)
        {
            if (char.IsLetterOrDigit(c))
            {
                if (takeNext)
                {
                    sb.Append(c);
                    takeNext = false;
                }
            }
            else
            {
                takeNext = true;
            }
        }
        return sb.ToString();
    }

    private static LauncherResultItem ToResultItem(IndexedEntry entry, double score, string badge) => new()
    {
        Id = entry.FullPath,
        Title = entry.Name,
        Subtitle = entry.Subtitle,
        PathOrTarget = entry.FullPath,
        CopyValue = entry.FullPath,
        IconGlyph = entry.IconGlyph,
        BadgeText = badge,
        Kind = entry.Kind,
        Score = score
    };

    private static string IconForExtension(string ext) => ext.ToLowerInvariant() switch
    {
        ".pdf" => "📕",
        ".doc" or ".docx" or ".rtf" => "📘",
        ".xls" or ".xlsx" or ".csv" => "📗",
        ".ppt" or ".pptx" => "📙",
        ".png" or ".jpg" or ".jpeg" or ".gif" or ".webp" or ".svg" or ".bmp" or ".ico" => "🖼",
        ".mp4" or ".mkv" or ".mov" or ".avi" or ".webm" => "🎬",
        ".mp3" or ".wav" or ".flac" or ".m4a" or ".ogg" => "🎵",
        ".zip" or ".rar" or ".7z" or ".tar" or ".gz" => "🗜",
        ".exe" or ".msi" or ".lnk" => "🚀",
        ".cs" or ".swift" or ".js" or ".ts" or ".py" or ".json" or ".xml" or ".html" or ".css" => "💻",
        ".txt" or ".md" or ".log" => "📝",
        _ => "📄"
    };

    // MARK: - Execution & Clipboard Helpers

    public bool ExecuteItem(LauncherResultItem item, string currentQuery, ClipboardHistoryService clipboardSvc)
    {
        RecordUsage(currentQuery, item);

        switch (item.Kind)
        {
            case LauncherResultKind.Calculator:
                if (!string.IsNullOrEmpty(item.CopyValue))
                {
                    try { System.Windows.Clipboard.SetText(item.CopyValue); } catch { }
                    NotifyBannerCallback?.Invoke($"🧮 Đã chép kết quả: {item.CopyValue}");
                }
                return true;

            case LauncherResultKind.Clipboard:
                if (item.ClipboardItem != null)
                {
                    clipboardSvc.CopyToSystemClipboard(item.ClipboardItem);
                    NotifyBannerCallback?.Invoke("📋 Đã chép lại vào Clipboard");
                }
                return true;

            case LauncherResultKind.Action:
                if (item.IsDangerous && Config.ConfirmDangerousActions)
                {
                    var res = System.Windows.MessageBox.Show(
                        $"Bạn có chắc chắn muốn thực hiện lệnh:\n\"{item.Title}\"?",
                        "SkyLauncher — Xác nhận lệnh hệ thống",
                        System.Windows.MessageBoxButton.YesNo,
                        System.Windows.MessageBoxImage.Warning);
                    if (res != System.Windows.MessageBoxResult.Yes) return false;
                }
                try { item.CustomAction?.Invoke(); } catch { }
                return true;

            case LauncherResultKind.Bookmark:
            case LauncherResultKind.Web:
            case LauncherResultKind.App:
            case LauncherResultKind.File:
            case LauncherResultKind.Folder:
                ShellOpen(item.PathOrTarget);
                return true;

            default:
                return false;
        }
    }

    public static void RevealInExplorer(LauncherResultItem item)
    {
        if (!item.CanRevealInExplorer) return;
        try
        {
            Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{item.PathOrTarget}\"")
            {
                UseShellExecute = true
            });
        }
        catch { }
    }

    public static void RunAsAdmin(LauncherResultItem item)
    {
        if (!item.CanRunAsAdmin) return;
        try
        {
            Process.Start(new ProcessStartInfo(item.PathOrTarget)
            {
                UseShellExecute = true,
                Verb = "runas"
            });
        }
        catch { }
    }

    public void CopyItemToClipboard(LauncherResultItem item, ClipboardHistoryService clipboardSvc)
    {
        try
        {
            if (item.Kind == LauncherResultKind.Clipboard && item.ClipboardItem != null)
            {
                clipboardSvc.CopyToSystemClipboard(item.ClipboardItem);
            }
            else if (item.CanDragFile)
            {
                var files = new StringCollection { item.PathOrTarget };
                System.Windows.Clipboard.SetFileDropList(files);
                NotifyBannerCallback?.Invoke($"📋 Đã copy tệp: {item.Title}");
            }
            else if (!string.IsNullOrWhiteSpace(item.CopyValue ?? item.PathOrTarget))
            {
                System.Windows.Clipboard.SetText(item.CopyValue ?? item.PathOrTarget);
                NotifyBannerCallback?.Invoke($"📋 Đã chép: {item.Title}");
            }
        }
        catch { }
    }

    public void CopyPathToClipboard(LauncherResultItem item)
    {
        string? text = !string.IsNullOrWhiteSpace(item.PathOrTarget) ? item.PathOrTarget : item.CopyValue;
        if (string.IsNullOrWhiteSpace(text)) return;
        try
        {
            System.Windows.Clipboard.SetText(text);
            NotifyBannerCallback?.Invoke($"📋 Đã chép đường dẫn: {Path.GetFileName(text)}");
        }
        catch { }
    }

    private static void ShellOpen(string target)
    {
        if (string.IsNullOrWhiteSpace(target)) return;
        try
        {
            Process.Start(new ProcessStartInfo(target) { UseShellExecute = true });
        }
        catch { }
    }

    private static void RunProcess(string file, string args)
    {
        try
        {
            Process.Start(new ProcessStartInfo(file, args) { UseShellExecute = false, CreateNoWindow = true });
        }
        catch { }
    }

    private void DisposeWatchers()
    {
        foreach (var w in _watchers)
        {
            try { w.EnableRaisingEvents = false; w.Dispose(); } catch { }
        }
        _watchers.Clear();
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        DisposeWatchers();
    }

    // MARK: - Safe Recursive-Descent Math Expression Parser

    private sealed class SafeMathParser
    {
        private readonly string _src;
        private int _pos;

        public SafeMathParser(string src) => _src = src;

        public bool TryEvaluate(out double value)
        {
            value = 0;
            try
            {
                value = ParseExpression();
                SkipWhitespace();
                return _pos == _src.Length;
            }
            catch { return false; }
        }

        private void SkipWhitespace()
        {
            while (_pos < _src.Length && char.IsWhiteSpace(_src[_pos])) _pos++;
        }

        private double ParseExpression()
        {
            double left = ParseTerm();
            while (true)
            {
                SkipWhitespace();
                if (_pos < _src.Length && _src[_pos] == '+') { _pos++; left += ParseTerm(); }
                else if (_pos < _src.Length && _src[_pos] == '-') { _pos++; left -= ParseTerm(); }
                else break;
            }
            return left;
        }

        private double ParseTerm()
        {
            double left = ParsePower();
            while (true)
            {
                SkipWhitespace();
                if (_pos < _src.Length && (_src[_pos] == '*' || _src[_pos] == 'x' || _src[_pos] == '×')) { _pos++; left *= ParsePower(); }
                else if (_pos < _src.Length && (_src[_pos] == '/' || _src[_pos] == '÷'))
                {
                    _pos++;
                    double r = ParsePower();
                    if (Math.Abs(r) < 1e-15) throw new DivideByZeroException();
                    left /= r;
                }
                else if (_pos < _src.Length && _src[_pos] == '%') { _pos++; left %= ParsePower(); }
                else break;
            }
            return left;
        }

        private double ParsePower()
        {
            double left = ParseUnary();
            SkipWhitespace();
            if (_pos < _src.Length && _src[_pos] == '^')
            {
                _pos++;
                double right = ParsePower();
                return Math.Pow(left, right);
            }
            return left;
        }

        private double ParseUnary()
        {
            SkipWhitespace();
            if (_pos < _src.Length && _src[_pos] == '+') { _pos++; return ParseUnary(); }
            if (_pos < _src.Length && _src[_pos] == '-') { _pos++; return -ParseUnary(); }
            return ParsePrimary();
        }

        private double ParsePrimary()
        {
            SkipWhitespace();
            if (_pos >= _src.Length) throw new FormatException();

            if (_src[_pos] == '(')
            {
                _pos++;
                double inner = ParseExpression();
                SkipWhitespace();
                if (_pos >= _src.Length || _src[_pos] != ')') throw new FormatException();
                _pos++;
                return inner;
            }

            if (char.IsLetter(_src[_pos]))
            {
                int start = _pos;
                while (_pos < _src.Length && char.IsLetter(_src[_pos])) _pos++;
                string ident = _src[start.._pos].ToLowerInvariant();
                if (ident == "pi") return Math.PI;
                if (ident == "e") return Math.E;

                SkipWhitespace();
                if (_pos >= _src.Length || _src[_pos] != '(') throw new FormatException();
                _pos++;
                double arg = ParseExpression();
                SkipWhitespace();
                if (_pos >= _src.Length || _src[_pos] != ')') throw new FormatException();
                _pos++;

                return ident switch
                {
                    "sqrt" => Math.Sqrt(arg),
                    "abs" => Math.Abs(arg),
                    "sin" => Math.Sin(arg * Math.PI / 180.0),
                    "cos" => Math.Cos(arg * Math.PI / 180.0),
                    "tan" => Math.Tan(arg * Math.PI / 180.0),
                    "log" => Math.Log10(arg),
                    "ln" => Math.Log(arg),
                    "round" => Math.Round(arg),
                    "floor" => Math.Floor(arg),
                    "ceil" => Math.Ceiling(arg),
                    _ => throw new FormatException()
                };
            }

            int numStart = _pos;
            bool seenDot = false;
            while (_pos < _src.Length && (char.IsDigit(_src[_pos]) || (_src[_pos] == '.' && !seenDot)))
            {
                if (_src[_pos] == '.') seenDot = true;
                _pos++;
            }
            if (_pos == numStart) throw new FormatException();
            return double.Parse(_src[numStart.._pos], CultureInfo.InvariantCulture);
        }
    }
}
