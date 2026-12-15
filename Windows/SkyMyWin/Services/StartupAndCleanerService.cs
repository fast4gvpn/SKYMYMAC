using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace SkyMyWin.Services;

public sealed class StartupAppEntry
{
    public string Name { get; set; } = "";
    public string Command { get; set; } = "";
    public bool IsEnabled { get; set; }
    public string Source { get; set; } = "HKCU Run";
}

public sealed class LargeFileEntry
{
    public string Name { get; set; } = "";
    public string FullPath { get; set; } = "";
    public long SizeBytes { get; set; }
    public string SizeLabel => SizeBytes >= 1024L * 1024 * 1024
        ? $"{SizeBytes / (1024.0 * 1024 * 1024):F2} GB"
        : $"{SizeBytes / (1024.0 * 1024):F1} MB";
}

public static class StartupAndCleanerService
{
    private const string RunKeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string DisabledRunKeyPath = @"Software\SkyMyMac\DisabledStartup";

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SHEmptyRecycleBin(IntPtr hwnd, string? pszRootPath, uint dwFlags);

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    [DllImport("psapi.dll")]
    private static extern bool EmptyWorkingSet(IntPtr hProcess);

    private const uint SHERB_NOCONFIRMATION = 0x00000001;
    private const uint SHERB_NOPROGRESSUI = 0x00000002;
    private const uint SHERB_NOSOUND = 0x00000004;

    public static List<StartupAppEntry> GetStartupItems()
    {
        var list = new List<StartupAppEntry>();
        try
        {
            using var runKey = Registry.CurrentUser.OpenSubKey(RunKeyPath, false);
            if (runKey != null)
            {
                foreach (string name in runKey.GetValueNames())
                {
                    string cmd = runKey.GetValue(name)?.ToString() ?? "";
                    list.Add(new StartupAppEntry { Name = name, Command = cmd, IsEnabled = true, Source = "HKCU Run" });
                }
            }
            using var disKey = Registry.CurrentUser.OpenSubKey(DisabledRunKeyPath, false);
            if (disKey != null)
            {
                foreach (string name in disKey.GetValueNames())
                {
                    string cmd = disKey.GetValue(name)?.ToString() ?? "";
                    list.Add(new StartupAppEntry { Name = name, Command = cmd, IsEnabled = false, Source = "Đã tắt (HKCU)" });
                }
            }
        }
        catch { }
        return list.OrderBy(i => i.Name).ToList();
    }

    public static bool SetStartupItemEnabled(StartupAppEntry entry, bool enable)
    {
        try
        {
            using var runKey = Registry.CurrentUser.CreateSubKey(RunKeyPath, true);
            using var disKey = Registry.CurrentUser.CreateSubKey(DisabledRunKeyPath, true);
            if (enable)
            {
                string cmd = disKey?.GetValue(entry.Name)?.ToString() ?? entry.Command;
                if (!string.IsNullOrEmpty(cmd))
                    runKey?.SetValue(entry.Name, cmd);
                disKey?.DeleteValue(entry.Name, false);
            }
            else
            {
                string cmd = runKey?.GetValue(entry.Name)?.ToString() ?? entry.Command;
                if (!string.IsNullOrEmpty(cmd))
                    disKey?.SetValue(entry.Name, cmd);
                runKey?.DeleteValue(entry.Name, false);
            }
            entry.IsEnabled = enable;
            return true;
        }
        catch { return false; }
    }

    public static (long TempBytes, long BrowserCacheBytes, long DevCacheBytes, long AiModelBytes, long OldInstallerBytes) ScanExtendedJunkSize()
    {
        var (temp, browser) = ScanJunkSize();
        long dev = 0;
        foreach (string p in GetDevCachePaths()) dev += DirSize(p);

        long ai = 0;
        foreach (string p in GetAiModelCachePaths()) ai += DirSize(p);

        long installers = GetOldInstallerFiles().Sum(f => { try { return new FileInfo(f).Length; } catch { return 0L; } });
        return (temp, browser, dev, ai, installers);
    }

    public static (int FilesDeleted, long BytesFreed) CleanExtendedJunk(
        bool cleanTemp,
        bool cleanBrowserCache,
        bool cleanDevCache,
        bool cleanAiModels,
        bool cleanOldInstallers,
        bool emptyRecycleBin)
    {
        var (count, freed) = CleanJunk(cleanTemp, cleanBrowserCache, emptyRecycleBin);
        if (cleanDevCache)
        {
            foreach (string p in GetDevCachePaths())
            {
                var (c, b) = CleanDirectorySafe(p);
                count += c; freed += b;
            }
        }
        if (cleanAiModels)
        {
            foreach (string p in GetAiModelCachePaths())
            {
                var (c, b) = CleanDirectorySafe(p);
                count += c; freed += b;
            }
        }
        if (cleanOldInstallers)
        {
            foreach (string f in GetOldInstallerFiles())
            {
                try
                {
                    long sz = new FileInfo(f).Length;
                    if (MoveToRecycleBin(f)) { count++; freed += sz; }
                }
                catch { }
            }
        }
        return (count, freed);
    }

    private static string[] GetDevCachePaths()
    {
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        string roaming = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        return new[]
        {
            Path.Combine(local, "npm-cache"),
            Path.Combine(roaming, "npm-cache"),
            Path.Combine(local, @"pip\Cache"),
            Path.Combine(local, @"uv\cache"),
            Path.Combine(home, @".cargo\registry\cache"),
            Path.Combine(home, @".gradle\caches\transforms-3"),
            Path.Combine(local, @"Yarn\Cache")
        };
    }

    private static string[] GetAiModelCachePaths()
    {
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        return new[]
        {
            Path.Combine(home, @".cache\huggingface\hub"),
            Path.Combine(home, @".ollama\models\blobs")
        };
    }

    private static List<string> GetOldInstallerFiles()
    {
        var list = new List<string>();
        string downloads = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
        if (!Directory.Exists(downloads)) return list;
        string[] exts = { ".exe", ".msi", ".msix", ".cab" };
        DateTime cutoff = DateTime.UtcNow.AddDays(-30);
        try
        {
            foreach (string f in Directory.EnumerateFiles(downloads, "*", SearchOption.TopDirectoryOnly))
            {
                try
                {
                    string ext = Path.GetExtension(f).ToLowerInvariant();
                    if (!exts.Contains(ext)) continue;
                    var fi = new FileInfo(f);
                    if (fi.LastWriteTimeUtc < cutoff) list.Add(f);
                }
                catch { }
            }
        }
        catch { }
        return list;
    }

    /// <summary>
    /// Trims working sets of accessible processes to reclaim standby/unused RAM immediately.
    /// </summary>
    public static (int TrimmedProcesses, double ReclaimedMb) OptimizeRamWorkingSet()
    {
        long before = GC.GetTotalMemory(false);
        long procBefore = 0, procAfter = 0;
        int trimmed = 0;
        foreach (var proc in Process.GetProcesses())
        {
            try
            {
                long ws = proc.WorkingSet64;
                if (ws < 20L * 1024 * 1024) continue;
                procBefore += ws;
                if (EmptyWorkingSet(proc.Handle))
                {
                    proc.Refresh();
                    procAfter += proc.WorkingSet64;
                    trimmed++;
                }
                else
                {
                    procAfter += ws;
                }
            }
            catch { }
            finally { proc.Dispose(); }
        }
        GC.Collect();
        long saved = Math.Max(0, procBefore - procAfter) + Math.Max(0, before - GC.GetTotalMemory(false));
        return (trimmed, saved / (1024.0 * 1024.0));
    }

    public static void LaunchWingetUpgradeAll()
    {
        try
        {
            Process.Start(new ProcessStartInfo("cmd.exe", "/k winget upgrade --all --accept-source-agreements --accept-package-agreements")
            {
                UseShellExecute = true
            });
        }
        catch { }
    }

    public static (long TempBytes, long BrowserCacheBytes) ScanJunkSize()
    {
        long temp = DirSize(Path.GetTempPath());
        long browser = 0;
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        string[] cachePaths =
        {
            Path.Combine(local, @"Google\Chrome\User Data\Default\Cache\Cache_Data"),
            Path.Combine(local, @"Microsoft\Edge\User Data\Default\Cache\Cache_Data")
        };
        foreach (string cp in cachePaths)
            browser += DirSize(cp);
        return (temp, browser);
    }

    public static (int FilesDeleted, long BytesFreed) CleanJunk(bool cleanTemp, bool cleanBrowserCache, bool emptyRecycleBin)
    {
        int count = 0;
        long freed = 0;
        if (cleanTemp)
        {
            var (c, b) = CleanDirectorySafe(Path.GetTempPath());
            count += c; freed += b;
        }
        if (cleanBrowserCache)
        {
            string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string[] cachePaths =
            {
                Path.Combine(local, @"Google\Chrome\User Data\Default\Cache\Cache_Data"),
                Path.Combine(local, @"Microsoft\Edge\User Data\Default\Cache\Cache_Data")
            };
            foreach (string cp in cachePaths)
            {
                var (c, b) = CleanDirectorySafe(cp);
                count += c; freed += b;
            }
        }
        if (emptyRecycleBin)
        {
            try { SHEmptyRecycleBin(IntPtr.Zero, null, SHERB_NOCONFIRMATION | SHERB_NOPROGRESSUI | SHERB_NOSOUND); } catch { }
        }
        return (count, freed);
    }

    public static List<LargeFileEntry> FindLargeFiles(long minBytes = 100L * 1024 * 1024)
    {
        var results = new List<LargeFileEntry>();
        string[] roots =
        {
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads"),
            Environment.GetFolderPath(Environment.SpecialFolder.Desktop),
            Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments)
        };
        foreach (string root in roots.Distinct())
        {
            if (!Directory.Exists(root)) continue;
            try
            {
                foreach (string file in Directory.EnumerateFiles(root, "*", new EnumerationOptions
                {
                    RecurseSubdirectories = true,
                    IgnoreInaccessible = true,
                    MaxRecursionDepth = 4
                }))
                {
                    try
                    {
                        var fi = new FileInfo(file);
                        if (fi.Length >= minBytes)
                        {
                            results.Add(new LargeFileEntry
                            {
                                Name = fi.Name,
                                FullPath = fi.FullName,
                                SizeBytes = fi.Length
                            });
                        }
                    }
                    catch { }
                }
            }
            catch { }
        }
        return results.OrderByDescending(r => r.SizeBytes).Take(30).ToList();
    }

    public static bool MoveToRecycleBin(string path)
    {
        try
        {
            if (!File.Exists(path)) return false;
            Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile(
                path,
                Microsoft.VisualBasic.FileIO.UIOption.OnlyErrorDialogs,
                Microsoft.VisualBasic.FileIO.RecycleOption.SendToRecycleBin);
            return true;
        }
        catch { return false; }
    }

    // Quick Windows Actions
    public static bool FlushDns()
    {
        try
        {
            using var p = Process.Start(new ProcessStartInfo("ipconfig", "/flushdns") { CreateNoWindow = true, UseShellExecute = false });
            p?.WaitForExit(3000);
            return p?.ExitCode == 0;
        }
        catch { return false; }
    }

    public static void RestartExplorer()
    {
        try
        {
            foreach (var p in Process.GetProcessesByName("explorer"))
            {
                try { p.Kill(); } catch { }
            }
            Process.Start("explorer.exe");
        }
        catch { }
    }

    public static bool AreHiddenFilesVisible()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced", false);
            return Convert.ToInt32(key?.GetValue("Hidden", 2)) == 1;
        }
        catch { return false; }
    }

    public static bool ToggleHiddenFiles()
    {
        try
        {
            bool next = !AreHiddenFilesVisible();
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced", true);
            key?.SetValue("Hidden", next ? 1 : 2, RegistryValueKind.DWord);
            return next;
        }
        catch { return false; }
    }

    public static void SleepDisplay()
    {
        // WM_SYSCOMMAND (0x0112), SC_MONITORPOWER (0xF170), 2 (off)
        SendMessage(new IntPtr(0xFFFF), 0x0112, new IntPtr(0xF170), new IntPtr(2));
    }

    public static void ToggleMicMuteKey()
    {
        // VK_VOLUME_MUTE = 0xAD (system audio mute fallback)
        keybd_event(0xAD, 0, 0, UIntPtr.Zero);
        keybd_event(0xAD, 0, 2, UIntPtr.Zero);
    }

    private static long DirSize(string path)
    {
        if (!Directory.Exists(path)) return 0;
        long total = 0;
        try
        {
            foreach (string f in Directory.EnumerateFiles(path, "*", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true }))
            {
                try { total += new FileInfo(f).Length; } catch { }
            }
        }
        catch { }
        return total;
    }

    private static (int, long) CleanDirectorySafe(string path)
    {
        if (!Directory.Exists(path)) return (0, 0);
        int count = 0;
        long freed = 0;
        foreach (string f in Directory.EnumerateFiles(path, "*", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true }))
        {
            try
            {
                long sz = new FileInfo(f).Length;
                File.Delete(f);
                count++;
                freed += sz;
            }
            catch { }
        }
        return (count, freed);
    }
}
