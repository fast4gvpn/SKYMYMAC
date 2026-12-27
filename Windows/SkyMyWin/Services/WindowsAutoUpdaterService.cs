using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Reflection;
using System.Text;
using System.Text.Json;

namespace SkyMyWin.Services;

public sealed record WinUpdateReleaseInfo(
    string Version,
    string DownloadUrl,
    string AssetName,
    string ReleaseNotes);

/// <summary>
/// Automatic GitHub Releases updater for SkyMyMac Windows (matches macOS AppUpdaterManager):
/// - Checks fast4gvpn/SKYMYMAC latest release on launch and every 6 hours
/// - Validates trusted HTTPS GitHub hosts only (no prereleases)
/// - Downloads SkyMyMac-Windows-x64.exe safely, creates .bak rollback, swaps & relaunches
/// </summary>
public sealed class WindowsAutoUpdaterService
{
    public const string LatestApiUrl = "https://api.github.com/repos/fast4gvpn/SKYMYMAC/releases/latest";
    public const string ReleasesPageUrl = "https://github.com/fast4gvpn/SKYMYMAC/releases";

    private static readonly HashSet<string> TrustedHosts = new(StringComparer.OrdinalIgnoreCase)
    {
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    };

    private static readonly HttpClient Http = CreateHttpClient();

    private static HttpClient CreateHttpClient()
    {
        var client = new HttpClient { Timeout = TimeSpan.FromSeconds(25) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("SkyMyMac-Windows-Updater/2.3");
        client.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
        return client;
    }

    public string CurrentVersion { get; }
    public WinUpdateReleaseInfo? AvailableUpdate { get; private set; }
    public bool IsBusy { get; private set; }

    public event Action<string>? StatusChanged;
    public event Action<WinUpdateReleaseInfo>? UpdateAvailable;

    public WindowsAutoUpdaterService()
    {
        var ver = Assembly.GetExecutingAssembly().GetName().Version;
        CurrentVersion = ver != null ? $"{ver.Major}.{ver.Minor}.{Math.Max(0, ver.Build)}" : "2.3.2";
    }

    public static bool IsNewerVersion(string remote, string current)
    {
        var r = ParseSemVer(remote);
        var c = ParseSemVer(current);
        for (int i = 0; i < 3; i++)
        {
            if (r[i] != c[i]) return r[i] > c[i];
        }
        return false;
    }

    private static int[] ParseSemVer(string raw)
    {
        string clean = (raw ?? "").Trim().TrimStart('v', 'V');
        int dash = clean.IndexOf('-');
        if (dash >= 0) clean = clean[..dash];
        var parts = clean.Split('.', StringSplitOptions.RemoveEmptyEntries);
        int[] nums = { 0, 0, 0 };
        for (int i = 0; i < Math.Min(3, parts.Length); i++)
        {
            if (int.TryParse(parts[i], out int n)) nums[i] = n;
        }
        return nums;
    }

    public static bool IsTrustedDownloadUrl(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri)) return false;
        if (!string.Equals(uri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase)) return false;
        return TrustedHosts.Contains(uri.Host);
    }

    public async Task<WinUpdateReleaseInfo?> CheckForUpdatesAsync(bool notifyIfUpToDate = false)
    {
        if (IsBusy) return AvailableUpdate;
        IsBusy = true;
        try
        {
            StatusChanged?.Invoke("Đang kiểm tra bản cập nhật...");
            string json = await Http.GetStringAsync(LatestApiUrl);
            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;

            if (root.TryGetProperty("draft", out var dEl) && dEl.GetBoolean()) return null;
            if (root.TryGetProperty("prerelease", out var pEl) && pEl.GetBoolean()) return null;

            string tag = root.TryGetProperty("tag_name", out var tEl) ? (tEl.GetString() ?? "") : "";
            string remoteVer = tag.Trim().TrimStart('v', 'V');
            if (string.IsNullOrEmpty(remoteVer)) return null;

            if (!IsNewerVersion(remoteVer, CurrentVersion))
            {
                AvailableUpdate = null;
                if (notifyIfUpToDate)
                    StatusChanged?.Invoke($"Đã là bản mới nhất (v{CurrentVersion})");
                return null;
            }

            string? dlUrl = null;
            string assetName = "SkyMyMac-Windows-x64.exe";
            if (root.TryGetProperty("assets", out var assets) && assets.ValueKind == JsonValueKind.Array)
            {
                foreach (var asset in assets.EnumerateArray())
                {
                    string name = asset.TryGetProperty("name", out var nEl) ? (nEl.GetString() ?? "") : "";
                    string url = asset.TryGetProperty("browser_download_url", out var uEl) ? (uEl.GetString() ?? "") : "";
                    if (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && IsTrustedDownloadUrl(url))
                    {
                        dlUrl = url;
                        assetName = name;
                        break;
                    }
                }
            }

            if (string.IsNullOrEmpty(dlUrl))
            {
                StatusChanged?.Invoke($"Có bản mới v{remoteVer} trên GitHub Releases");
                return null;
            }

            string notes = root.TryGetProperty("body", out var bEl) ? (bEl.GetString() ?? "") : "";
            var info = new WinUpdateReleaseInfo(remoteVer, dlUrl, assetName, notes);
            AvailableUpdate = info;
            StatusChanged?.Invoke($"Có bản mới v{remoteVer} — bấm để cập nhật tự động");
            UpdateAvailable?.Invoke(info);
            return info;
        }
        catch (Exception ex)
        {
            if (notifyIfUpToDate)
                StatusChanged?.Invoke($"Không kiểm tra được cập nhật: {ex.Message}");
            return null;
        }
        finally
        {
            IsBusy = false;
        }
    }

    public async Task<bool> DownloadAndInstallAsync(WinUpdateReleaseInfo info)
    {
        if (IsBusy || !IsTrustedDownloadUrl(info.DownloadUrl)) return false;
        IsBusy = true;
        try
        {
            string? currentExe = Environment.ProcessPath;
            if (string.IsNullOrWhiteSpace(currentExe) || !File.Exists(currentExe))
            {
                StatusChanged?.Invoke("Không xác định được đường dẫn .exe hiện tại");
                return false;
            }

            string updateDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "SkyMyMac", "update");
            Directory.CreateDirectory(updateDir);

            string stagedExe = Path.Combine(updateDir, $"SkyMyMac-v{info.Version}.exe");
            StatusChanged?.Invoke($"Đang tải v{info.Version}...");

            using var resp = await Http.GetAsync(info.DownloadUrl, HttpCompletionOption.ResponseHeadersRead);
            resp.EnsureSuccessStatusCode();
            long totalBytes = resp.Content.Headers.ContentLength ?? -1;

            await using (var remote = await resp.Content.ReadAsStreamAsync())
            await using (var local = File.Create(stagedExe))
            {
                byte[] buf = new byte[65536];
                long readTotal = 0;
                int lastPct = -1;
                int n;
                while ((n = await remote.ReadAsync(buf)) > 0)
                {
                    await local.WriteAsync(buf.AsMemory(0, n));
                    readTotal += n;
                    if (totalBytes > 0)
                    {
                        int pct = (int)(readTotal * 100 / totalBytes);
                        if (pct >= lastPct + 10)
                        {
                            lastPct = pct;
                            StatusChanged?.Invoke($"Đang tải v{info.Version} ({pct}%)...");
                        }
                    }
                }
            }

            // Basic PE executable header ("MZ") sanity check before swapping
            byte[] hdr = new byte[2];
            using (var fs = File.OpenRead(stagedExe))
            {
                if (fs.Read(hdr, 0, 2) < 2 || hdr[0] != 0x4D || hdr[1] != 0x5A)
                {
                    File.Delete(stagedExe);
                    StatusChanged?.Invoke("Tệp tải về không hợp lệ (không phải .exe)");
                    return false;
                }
            }

            string scriptPath = Path.Combine(updateDir, "apply_update.cmd");
            int pid = Environment.ProcessId;
            string backupExe = currentExe + ".bak";

            // Safe swap with backup + automatic rollback if copy fails
            var sb = new StringBuilder();
            sb.AppendLine("@echo off");
            sb.AppendLine("setlocal");
            sb.AppendLine(":waitloop");
            sb.AppendLine($"tasklist /FI \"PID eq {pid}\" 2>NUL | find /I \"{pid}\" >NUL");
            sb.AppendLine("if \"%ERRORLEVEL%\"==\"0\" (");
            sb.AppendLine("  timeout /t 1 /nobreak >NUL");
            sb.AppendLine("  goto waitloop");
            sb.AppendLine(")");
            sb.AppendLine($"copy /Y \"{currentExe}\" \"{backupExe}\" >NUL 2>&1");
            sb.AppendLine($"copy /Y \"{stagedExe}\" \"{currentExe}\" >NUL 2>&1");
            sb.AppendLine("if errorlevel 1 (");
            sb.AppendLine($"  copy /Y \"{backupExe}\" \"{currentExe}\" >NUL 2>&1");
            sb.AppendLine(")");
            sb.AppendLine($"start \"\" \"{currentExe}\"");
            sb.AppendLine($"del /F /Q \"{stagedExe}\" >NUL 2>&1");
            sb.AppendLine("del /F /Q \"%~f0\" >NUL 2>&1");
            File.WriteAllText(scriptPath, sb.ToString(), new UTF8Encoding(false));

            StatusChanged?.Invoke($"Đang cài đặt v{info.Version} & khởi động lại...");
            Process.Start(new ProcessStartInfo
            {
                FileName = "cmd.exe",
                Arguments = $"/C \"{scriptPath}\"",
                CreateNoWindow = true,
                UseShellExecute = false
            });
            return true;
        }
        catch (Exception ex)
        {
            StatusChanged?.Invoke($"Lỗi cập nhật: {ex.Message}");
            return false;
        }
        finally
        {
            IsBusy = false;
        }
    }
}
