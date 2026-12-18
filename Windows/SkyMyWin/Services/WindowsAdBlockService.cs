using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Net.NetworkInformation;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace SkyMyWin.Services;

public enum WinAdBlockLevel
{
    Basic = 0,
    Standard = 1,
    Strict = 2
}

public enum WinDnsMode
{
    DefaultDhcp = 0,
    AdGuard = 1,
    CloudflareSafe = 2
}

public sealed class WindowsAdBlockService
{
    public static readonly string HostsFilePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.System),
        @"drivers\etc\hosts");

    private static readonly string ConfigDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "SkyMyMac");

    private static readonly string WhitelistFile = Path.Combine(ConfigDir, "adblock_whitelist.json");
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(25) };

    public List<string> Whitelist { get; private set; } = new();

    private static readonly string[] BuiltInDomains =
    [
        "pagead2.googlesyndication.com", "tpc.googlesyndication.com", "googleads.g.doubleclick.net",
        "adservice.google.com", "adservice.google.com.vn", "ads.google.com", "www.googleadservices.com",
        "googleadservices.com", "static.doubleclick.net", "pubads.g.doubleclick.net", "securepubads.g.doubleclick.net",
        "ad.doubleclick.net", "www.google-analytics.com", "analytics.google.com", "an.facebook.com",
        "pixel.facebook.com", "ads.tiktok.com", "analytics.tiktok.com", "cdn.taboola.com", "trc.taboola.com",
        "jsc.mgid.com", "servicer.mgid.com", "widgets.outbrain.com", "static.criteo.net", "bidder.criteo.com",
        "adnxs.com", "ib.adnxs.com", "ads.pubmatic.com", "fastlane.rubiconproject.com", "popads.net",
        "popcash.net", "exoclick.com", "syndication.exoclick.com", "propellerads.com", "admaven.com",
        "lg1.logging.admicro.vn", "media1.admicro.vn", "adi.admicro.vn", "admicro1.vcmedia.vn",
        "s.eclick.vn", "eclick.vn", "delivery.ants.vn", "polyad.net", "a.polyad.net",
        "delivery.ambientplatform.vn", "static.novanet.vn", "ads.zaloapp.com", "c.yomedia.vn",
        "app-measurement.com", "app.adjust.com", "app.appsflyer.com"
    ];

    public WindowsAdBlockService()
    {
        Directory.CreateDirectory(ConfigDir);
        LoadWhitelist();
    }

    public (bool Enabled, int Count) ReadActiveState()
    {
        try
        {
            if (!File.Exists(HostsFilePath)) return (false, 0);
            bool inBlock = false;
            int count = 0;
            foreach (var line in File.ReadLines(HostsFilePath))
            {
                if (line.StartsWith("# >>> SKYMYMAC ADBLOCK START")) { inBlock = true; continue; }
                if (line.StartsWith("# <<< SKYMYMAC ADBLOCK END")) break;
                if (inBlock && line.StartsWith("0.0.0.0 ")) count++;
            }
            return (count > 0, count);
        }
        catch { return (false, 0); }
    }

    public void AddWhitelist(string raw)
    {
        var d = NormalizeDomain(raw);
        if (d == null || Whitelist.Contains(d)) return;
        Whitelist.Add(d);
        Whitelist.Sort();
        SaveWhitelist();
    }

    public void RemoveWhitelist(string domain)
    {
        Whitelist.Remove(domain);
        SaveWhitelist();
    }

    public async Task<(bool Ok, string Message)> ApplyAsync(WinAdBlockLevel level, bool forceDownload = false)
    {
        try
        {
            string rawDownloaded = "";
            if (level != WinAdBlockLevel.Basic)
            {
                string cacheFile = Path.Combine(ConfigDir, $"adblock_{(int)level}.txt");
                if (!forceDownload && File.Exists(cacheFile))
                {
                    rawDownloaded = await File.ReadAllTextAsync(cacheFile);
                }
                else
                {
                    string[] urls = level == WinAdBlockLevel.Strict
                        ? [
                            "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/hosts/pro.txt",
                            "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
                          ]
                        : ["https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"];

                    foreach (var url in urls)
                    {
                        try
                        {
                            rawDownloaded = await Http.GetStringAsync(url);
                            if (!string.IsNullOrWhiteSpace(rawDownloaded)) break;
                        }
                        catch { }
                    }
                    if (!string.IsNullOrWhiteSpace(rawDownloaded))
                        await File.WriteAllTextAsync(cacheFile, rawDownloaded);
                    else
                        return (false, "Không tải được danh sách chặn quảng cáo trực tuyến. Vui lòng kiểm tra kết nối mạng.");
                }
            }

            var domains = ParseAndFilter(rawDownloaded, new HashSet<string>(Whitelist));
            string stageFile = Path.Combine(Path.GetTempPath(), $"skymymac_win_hosts_{Guid.NewGuid():N}.txt");
            var sb = new StringBuilder(domains.Count * 28);
            foreach (var d in domains) sb.Append("0.0.0.0 ").AppendLine(d);
            byte[] stageBytes = new UTF8Encoding(false).GetBytes(sb.ToString());
            await File.WriteAllBytesAsync(stageFile, stageBytes);
            string expectedSha = Convert.ToHexString(SHA256.HashData(stageBytes)).ToLowerInvariant();
            string escapedHosts = HostsFilePath.Replace("'", "''");
            string escapedStage = stageFile.Replace("'", "''");

            // Immutable -EncodedCommand verifies SHA-256 + strict line regex + one-time backup + atomic File.Replace
            string ps = $$"""
$ErrorActionPreference = 'Stop'
$hosts = '{{escapedHosts}}'
$stage = '{{escapedStage}}'
$expectedSha = '{{expectedSha}}'
$actualSha = (Get-FileHash -Path $stage -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualSha -ne $expectedSha) { throw 'Stage hash mismatch' }
$stageLines = Get-Content -Path $stage -Encoding UTF8
foreach ($sl in $stageLines) {
  if ($sl -ne '' -and $sl -notmatch '^0\.0\.0\.0 [a-z0-9][a-z0-9._-]*\.[a-z0-9-]+$') { throw 'Invalid host entry' }
}
$backup = "$hosts.skymymac.orig"
if ((Test-Path $hosts) -and -not (Test-Path $backup)) { Copy-Item -Path $hosts -Destination $backup -Force }
$lines = if (Test-Path $hosts) { Get-Content -Path $hosts -Encoding UTF8 } else { @('127.0.0.1 localhost') }
$startCnt = ($lines | Where-Object { $_ -eq '# >>> SKYMYMAC ADBLOCK START' }).Count
$endCnt = ($lines | Where-Object { $_ -eq '# <<< SKYMYMAC ADBLOCK END' }).Count
if ($startCnt -ne $endCnt) { throw 'Unbalanced SkyMyMac AdBlock markers in hosts' }
$out = New-Object System.Collections.Generic.List[string]
$skip = $false
foreach ($l in $lines) {
  if ($l -eq '# >>> SKYMYMAC ADBLOCK START') { $skip = $true; continue }
  if ($l -eq '# <<< SKYMYMAC ADBLOCK END') { $skip = $false; continue }
  if (-not $skip) { $out.Add($l) }
}
$out.Add('# >>> SKYMYMAC ADBLOCK START')
$out.AddRange([string[]]$stageLines)
$out.Add('# <<< SKYMYMAC ADBLOCK END')
$tmp = "$hosts.skymymac.tmp"
[System.IO.File]::WriteAllLines($tmp, $out, [System.Text.UTF8Encoding]::new($false))
if (Test-Path $hosts) {
  $attr = [System.IO.File]::GetAttributes($hosts)
  if ($attr -band [System.IO.FileAttributes]::ReadOnly) { [System.IO.File]::SetAttributes($hosts, $attr -band (-bnot [System.IO.FileAttributes]::ReadOnly)) }
}
Move-Item -Path $tmp -Destination $hosts -Force
Remove-Item $stage -Force -ErrorAction SilentlyContinue
ipconfig /flushdns | Out-Null
""";
            bool ok = await RunElevatedPowerShellAsync(ps);
            try { if (File.Exists(stageFile)) File.Delete(stageFile); } catch { }
            return ok
                ? (true, $"Đang chặn {domains.Count:N0} tên miền quảng cáo toàn máy Windows!")
                : (false, "Đã huỷ cấp quyền Administrator hoặc không ghi được tệp hosts.");
        }
        catch (Exception ex)
        {
            return (false, $"Lỗi áp dụng AdBlock: {ex.Message}");
        }
    }

    public async Task<(bool Ok, string Message)> ClearAsync()
    {
        string escapedHosts = HostsFilePath.Replace("'", "''");
        string ps = $$"""
$ErrorActionPreference = 'Stop'
$hosts = '{{escapedHosts}}'
if (Test-Path $hosts) {
  $lines = Get-Content -Path $hosts -Encoding UTF8
  $startCnt = ($lines | Where-Object { $_ -eq '# >>> SKYMYMAC ADBLOCK START' }).Count
  $endCnt = ($lines | Where-Object { $_ -eq '# <<< SKYMYMAC ADBLOCK END' }).Count
  if ($startCnt -ne $endCnt) { throw 'Unbalanced SkyMyMac AdBlock markers in hosts' }
  $out = New-Object System.Collections.Generic.List[string]
  $skip = $false
  foreach ($l in $lines) {
    if ($l -eq '# >>> SKYMYMAC ADBLOCK START') { $skip = $true; continue }
    if ($l -eq '# <<< SKYMYMAC ADBLOCK END') { $skip = $false; continue }
    if (-not $skip) { $out.Add($l) }
  }
  $tmp = "$hosts.skymymac.tmp"
  [System.IO.File]::WriteAllLines($tmp, $out, [System.Text.UTF8Encoding]::new($false))
  $attr = [System.IO.File]::GetAttributes($hosts)
  if ($attr -band [System.IO.FileAttributes]::ReadOnly) { [System.IO.File]::SetAttributes($hosts, $attr -band (-bnot [System.IO.FileAttributes]::ReadOnly)) }
  Move-Item -Path $tmp -Destination $hosts -Force
}
ipconfig /flushdns | Out-Null
""";
        bool ok = await RunElevatedPowerShellAsync(ps);
        return ok
            ? (true, "Đã tắt chặn quảng cáo (tệp hosts Windows đã khôi phục sạch).")
            : (false, "Không thể cập nhật tệp hosts (cần xác nhận quyền Administrator).");
    }

    public async Task<(bool Ok, string Message)> ApplyDnsAsync(WinDnsMode mode)
    {
        var activeNic = NetworkInterface.GetAllNetworkInterfaces()
            .FirstOrDefault(n => n.OperationalStatus == OperationalStatus.Up &&
                                 n.NetworkInterfaceType != NetworkInterfaceType.Loopback &&
                                 n.GetIPProperties().GatewayAddresses.Count > 0);
        if (activeNic == null)
            return (false, "Không tìm thấy card mạng Wi-Fi / LAN đang kết nối Internet.");

        int ifIndex = activeNic.GetIPProperties().GetIPv4Properties()?.Index ?? -1;
        if (ifIndex <= 0)
            return (false, "Không đọc được chỉ số card mạng IPv4.");

        // Use numeric -InterfaceIndex (eliminates PowerShell 5.1 Unicode smart-quote injection on NIC names)
        string ps = mode switch
        {
            WinDnsMode.DefaultDhcp => $"Set-DnsClientServerAddress -InterfaceIndex {ifIndex} -ResetServerAddresses; ipconfig /flushdns | Out-Null",
            WinDnsMode.AdGuard => $"Set-DnsClientServerAddress -InterfaceIndex {ifIndex} -ServerAddresses ('94.140.14.14','94.140.15.15'); ipconfig /flushdns | Out-Null",
            WinDnsMode.CloudflareSafe => $"Set-DnsClientServerAddress -InterfaceIndex {ifIndex} -ServerAddresses ('1.1.1.2','1.0.0.2'); ipconfig /flushdns | Out-Null",
            _ => "ipconfig /flushdns | Out-Null"
        };

        bool ok = await RunElevatedPowerShellAsync(ps);
        return ok
            ? (true, $"Đã cập nhật DNS thành công cho mạng '{activeNic.Name}'!")
            : (false, "Đã huỷ cấp quyền Administrator khi đổi DNS.");
    }

    public static void FlushDns()
    {
        try
        {
            Process.Start(new ProcessStartInfo("ipconfig", "/flushdns")
            {
                CreateNoWindow = true,
                UseShellExecute = false
            })?.WaitForExit(3000);
        }
        catch { }
    }

    private static async Task<bool> RunElevatedPowerShellAsync(string script)
    {
        // Pass script via immutable -EncodedCommand (UTF-16LE Base64) — eliminates %TEMP% .ps1 UAC TOCTOU LPE!
        string encoded = Convert.ToBase64String(Encoding.Unicode.GetBytes(script));
        try
        {
            var psi = new ProcessStartInfo("powershell.exe",
                $"-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand {encoded}")
            {
                Verb = "runas",
                UseShellExecute = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };
            using var proc = Process.Start(psi);
            if (proc == null) return false;
            await proc.WaitForExitAsync();
            return proc.ExitCode == 0;
        }
        catch { return false; }
    }

    public static string? NormalizeDomain(string raw)
    {
        string s = raw.Trim().ToLowerInvariant();
        if (s.StartsWith("http://")) s = s[7..];
        if (s.StartsWith("https://")) s = s[8..];
        int slash = s.IndexOf('/');
        if (slash >= 0) s = s[..slash];
        int colon = s.IndexOf(':');
        if (colon >= 0) s = s[..colon];
        if (string.IsNullOrEmpty(s) || !s.Contains('.') || s is "localhost" or "localhost.localdomain" ||
            s.StartsWith('.') || s.EndsWith('.'))
            return null;
        return s.All(c => (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c is '.' or '-' or '_') ? s : null;
    }

    private static List<string> ParseAndFilter(string rawContent, HashSet<string> whitelist)
    {
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var result = new List<string>(8192);

        void Accept(string cand)
        {
            var d = NormalizeDomain(cand);
            if (d == null || whitelist.Contains(d)) return;
            if (whitelist.Any(w => d.EndsWith("." + w, StringComparison.Ordinal))) return;
            if (seen.Add(d)) result.Add(d);
        }

        foreach (var b in BuiltInDomains) Accept(b);

        using var sr = new StringReader(rawContent);
        string? line;
        while ((line = sr.ReadLine()) != null)
        {
            line = line.Trim();
            if (line.Length == 0 || line[0] == '#' || line[0] == '!') continue;
            int hash = line.IndexOf('#');
            if (hash >= 0) line = line[..hash].Trim();
            if (line.Length == 0) continue;
            var parts = line.Split([' ', '\t'], StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length >= 2 && (parts[0] == "0.0.0.0" || parts[0] == "127.0.0.1" || parts[0] == "::"))
                Accept(parts[1]);
            else if (parts.Length == 1)
                Accept(parts[0]);
        }
        return result;
    }

    private void LoadWhitelist()
    {
        try
        {
            if (File.Exists(WhitelistFile))
                Whitelist = JsonSerializer.Deserialize<List<string>>(File.ReadAllText(WhitelistFile)) ?? new();
        }
        catch { }
    }

    private void SaveWhitelist()
    {
        try { File.WriteAllText(WhitelistFile, JsonSerializer.Serialize(Whitelist)); }
        catch { }
    }
}
